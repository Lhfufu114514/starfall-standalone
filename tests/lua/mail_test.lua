local root = arg[1]
package.path = root .. "/runtime/?.lua;" .. package.path

local NOW = 1797000000
ProtoEnum = {TUPLE_TYPE = {ITEM = 1}}
TableData = {GetConfig = function(id, name)
  if name == "BaseItem" and (id == 21000001 or id == 21000003 or id == 21000004) then return {} end
end}

local json = require("StandaloneJson")
local Items = require("StandaloneItems")
local Wallet = require("StandaloneWallet")
local Clock = require("StandaloneClock")
local Mail = require("StandaloneMail")

local shared = {items = Items, wallet = Wallet, mail = Mail,
  clock = Clock.new({now = function() return NOW end})}

local function equal(actual, expected, message)
  if actual ~= expected then
    error((message or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

local function mail(uid, attachment, extra)
  local params = function() return json.array() end
  local row = {mailUid = uid, identify = "t" .. uid, title = "邮件" .. uid,
    senderName = "系统", content = "正文", attachment = attachment, sendStamp = 0,
    expireStamp = 0, globalSeq = uid, canDelete = true, fetched = false, read = false,
    cliParse = false, senderParams = params(), titleParams = params(), contentParams = params(),
    canPrior = false, extra = ""}
  for key, value in pairs(extra or {}) do row[key] = value end
  return row
end

local function profile()
  -- Round-trip through the JSON codec: objects/arrays get their markers the
  -- same way a save loaded from disk does.
  local plain = {actor = {uin = 10001, level = 3}, items = {}, mail = {
    schema = 1, mailSeq = 3, nextUid = 4, usedCodes = json.array(),
    mails = {
      mail(1, "1:21000001:1500|1:21000004:80", {canDelete = false}),
      mail(2, ""),
      mail(3, "1:21000003:5000", {expireStamp = 1}),
    },
  }}
  return json.decode(json.encode(plain))
end

local function harness(p)
  local replies = {}
  local uid = 900
  local function allocate() uid = uid + 1; return uid end
  local function write(name, apply)
    replies[name] = function(request)
      local draft = json.decode(json.encode(p))
      local result, reason = apply(draft, request, nil, allocate, NOW)
      if not result then return nil, reason end
      p.items, p.mail = draft.items, draft.mail
      return result
    end
  end
  Mail.bind(replies, p, write, json, shared)
  return replies
end

-- 1. The seed mailbox is valid and hides the expired letter from the list.
local p = profile()
assert(Mail.valid(p, json), "seed mailbox validates")
local replies = harness(p)
local listing = replies.GetAllMailsReq({mailSeq = 0})
equal(#listing.mails, 2, "live mail count")
equal(listing.mails[1].mailUid, 1, "first mail")
equal(listing.mails[2].mailUid, 2, "second mail")
equal(listing.mailSeq, 3, "listing seq")

-- 2. Mark-read flips the flag once and bumps the change sequence once.
local marked = assert(replies.MarkMailReadReq({mailUid = 1}))
equal(p.mail.mails[1].read, true, "mark read")
local seqAfterRead = p.mail.mailSeq
assert(replies.MarkMailReadReq({mailUid = 1}))
equal(p.mail.mailSeq, seqAfterRead, "repeat mark read keeps seq")

-- 3. Expired mail is refused for both read and claim.
local none, reason = replies.MarkMailReadReq({mailUid = 3})
equal(none, nil, "expired read refused")
equal(reason, "MAIL_EXPIRED", "expired read code")
none, reason = replies.FetchMailAttachmentReq({mailUid = 3})
equal(reason, "MAIL_EXPIRED", "expired claim code")

-- 4. Single claim grants the attachment through the wallet and marks fetched.
local claimed = assert(replies.FetchMailAttachmentReq({mailUid = 1}))
equal(#claimed.fetchedUidLst, 1, "single fetch uid count")
equal(claimed.fetchedUidLst[1], 1, "single fetch uid")
equal(#claimed.items, 2, "two drop tuples")
equal(claimed.items[1].item.itemId, 21000001, "first drop item")
equal(claimed.items[1].item.tupleType, 1, "drop tuple type")
equal(claimed.items[1].item.count, 1500, "first drop count")
equal(Items.count(p.items, 21000001), 1500, "wallet 欧泊")
equal(Items.count(p.items, 21000004), 80, "wallet 理性")
equal(p.mail.mails[1].fetched, true, "fetched flag")

none, reason = replies.FetchMailAttachmentReq({mailUid = 1})
equal(reason, "MAIL_ALREADY_FETCHED", "double claim code")
none, reason = replies.FetchMailAttachmentReq({mailUid = 2})
equal(reason, "MAIL_NO_ATTACHMENT", "no attachment code")

-- 5. Claim-all returns only remaining claimable mails; an empty set is fine.
local all = assert(replies.FetchMailAttachmentReq({mailUid = 0}))
equal(#all.fetchedUidLst, 0, "nothing left to claim")
equal(#all.items, 0, "nothing left to drop")
local second = profile()
second.mail.mails[4] = mail(4, "1:21000003:5000")
local replies2 = harness(second)
local claimed2 = assert(replies2.FetchMailAttachmentReq({mailUid = 0}))
equal(#claimed2.fetchedUidLst, 2, "claim all count")
equal(claimed2.fetchedUidLst[1], 1, "claim all first uid")
equal(claimed2.fetchedUidLst[2], 4, "claim all second uid")
equal(Items.count(second.items, 21000003), 5000, "claim all 金币")

-- 6. Deletion rules: attachment first, canDelete respected, missing refused.
local p3 = profile()
p3.mail.mails[1].canDelete = true
local replies3 = harness(p3)
none, reason = replies3.DeleteMailReq({mailUid = 1})
equal(reason, "MAIL_NOT_FETCHED", "cannot delete unclaimed attachment")
assert(replies3.FetchMailAttachmentReq({mailUid = 1}))
assert(replies3.DeleteMailReq({mailUid = 1}))
assert(replies3.DeleteMailReq({mailUid = 2}))
equal(#p3.mail.mails, 1, "deleted from state")
none, reason = replies3.DeleteMailReq({mailUid = 2})
equal(reason, "MAIL_NOT_EXIST", "delete missing code")
local keep = profile()
local keepReplies = harness(keep)
none, reason = keepReplies.DeleteMailReq({mailUid = 1})
equal(reason, "MAIL_CANNOT_DELETE", "cannot delete flagged mail")

-- 7. Exchange codes: fixed offline set, per-slot record, case insensitive.
local p4 = profile()
local replies4 = harness(p4)
local used = assert(replies4.UseExchangeCodeReq({code = "starfall"}))
equal(used.code, "STARFALL", "echo normalised code")
equal(#used.rewards, 1, "one reward tuple")
equal(used.rewards[1].item.itemId, 21000001, "code reward item")
equal(Items.count(p4.items, 21000001), 1500, "code wallet")
equal(p4.mail.usedCodes[1], "STARFALL", "used code recorded")
none, reason = replies4.UseExchangeCodeReq({code = "STARFALL"})
equal(reason, "EXCHANGE_CODE_USED", "code reuse")
none, reason = replies4.UseExchangeCodeReq({code = "NOPE"})
equal(reason, "EXCHANGE_CODE_INVALID", "unknown code")
equal(Items.count(p4.items, 21000001), 1500, "unknown code grants nothing")

-- 8. Mail.send is the shared entry point; the new mail is then claimable.
local uid, failure = Mail.send(p4, {title = "补偿", content = "本地发放",
  attachment = "1:21000003:1000", canDelete = true}, NOW)
assert(uid, tostring(failure))
equal(uid, 4, "new mail uid")
equal(p4.mail.nextUid, 5, "next uid advanced")
local listing4 = replies4.GetAllMailsReq({})
equal(#listing4.mails, 3, "sent mail listed")
equal(listing4.mails[3].title, "补偿", "sent mail title")
local rewards = assert(replies4.FetchMailAttachmentReq({mailUid = uid}))
equal(#rewards.items, 1, "sent mail drop")
equal(Items.count(p4.items, 21000003), 1000, "sent mail wallet")
none, failure = Mail.send(p4, {attachment = "bad attachment"}, NOW)
equal(failure, "INVALID_MAIL", "invalid attachment refused")

-- 9. Validation rejects malformed state without touching the good one.
assert(Mail.valid(p4, json), "mutated state still validates")
local broken = profile()
broken.mail.mails[1].mailUid = 2
assert(not Mail.valid(broken, json), "duplicate uid rejected")
broken = profile()
broken.mail.usedCodes = "STARFALL"
assert(not Mail.valid(broken, json), "non-array codes rejected")

print("MAIL_OK")
