local root = arg[1]
package.path = root .. "/runtime/?.lua;" .. package.path

ProtoEnum = {TUPLE_TYPE = {ITEM = 1}}

local Items = require("StandaloneItems")
local Wallet = require("StandaloneWallet")

local function equal(actual, expected, message)
  if actual ~= expected then
    error((message or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

local function row(uid, itemId, count)
  return {itemUid = uid, uin = 10001, itemId = itemId, count = count, expireStamp = 0}
end

local function copy(items)
  local draft = {}
  for index, entry in ipairs(items) do
    draft[index] = {itemUid = entry.itemUid, uin = entry.uin, itemId = entry.itemId,
      count = entry.count, expireStamp = entry.expireStamp}
  end
  return draft
end

-- Mirrors Bootstrap.bind: a write handler applies to a draft copy, commits it
-- on success and only then lets the notifier run.
local function harness(profile)
  local replies, pushed = {}, {}
  local shared = {items = Items, push = function(name, payload) pushed[#pushed + 1] = {name, payload} end}
  local uid = 900
  local function write(name, apply, after)
    replies[name] = function(request)
      local draft = {items = copy(profile.items)}
      local result, code = apply(draft, request, nil, function()
        uid = uid + 1
        return uid
      end)
      if result == nil then return nil, code end
      profile.items = draft.items
      if after then after(profile, request) end
      return result
    end
  end
  Wallet.bind(replies, profile, write, {isArray = function(v) return type(v) == "table" end}, shared)
  return replies, pushed
end

-- 1. Insufficient and sufficient answers read the committed rows.
local profile = {items = {row(1, 21000003, 100), row(2, 21000001, 60)}}
local replies = harness(profile)
local enough = replies.CheckItemEnoughReq({items = {{tupleType = 1, itemId = 21000003, count = 100}}})
equal(enough.enough, true, "enough exact")
enough = replies.CheckItemEnoughReq({items = {{tupleType = 1, itemId = 21000003, count = 101}}})
equal(enough.enough, false, "enough short")
enough = replies.CheckItemEnoughReq({items = {{tupleType = 9, itemId = 21000003, count = 1}}})
equal(enough.enough, false, "enough bad tuple")

-- 2. A full sync answers the current rows and echoes the client key.
local sync = replies.SyncItemsReq({syncKey = 4})
equal(#sync.items, 2, "sync rows")
equal(sync.cliReq, true, "sync cliReq")
equal(sync.lastSyncKey, 4, "sync key echo")
equal(sync.syncKey, 1, "sync key")

-- 3. Consuming deducts, removes empty stacks and pushes the new balance.
local consumed, pushed = harness(profile)
local result, code = consumed.ConsumeItemReq({items = {{tupleType = 1, itemId = 21000003, count = 40}}})
assert(result, "consume result " .. tostring(code))
equal(Items.count(profile.items, 21000003), 60, "consume deducted")
equal(#pushed, 1, "consume pushed once")
equal(pushed[1][1], "SyncItemsRsp", "push name")
equal(#pushed[1][2].items, 1, "push rows")
equal(pushed[1][2].items[1].count, 60, "push count")
equal(pushed[1][2].cliReq, false, "push cliReq")

local emptied, emptiedPush = harness({items = {row(3, 21000004, 10)}})
assert(emptied.ConsumeItemReq({items = {{tupleType = 1, itemId = 21000004, count = 10}}}), "consume all")
equal(#profile.items, 2, "consume all keeps others")
equal(#emptiedPush, 1, "consume all pushed")
equal(#emptiedPush[1][2].items, 0, "consume all push empty")

-- 4. Refusals never deduct and never push.
local refused, refusedPush = harness({items = {row(4, 21000004, 5)}})
local none, reason = refused.ConsumeItemReq({items = {{tupleType = 1, itemId = 21000004, count = 6}}})
equal(none, nil, "refuse short")
equal(reason, "ITEM_NOT_ENOUGH", "refuse short code")
equal(#refusedPush, 0, "refuse short no push")
none, reason = refused.ConsumeItemReq({items = {{tupleType = 9, itemId = 21000004, count = 1}}})
equal(none, nil, "refuse tuple")
equal(reason, "INVALID_ITEM", "refuse tuple code")
none, reason = refused.ConsumeItemReq({items = {}})
equal(reason, "INVALID_ITEM", "refuse empty list")

-- 5. Consuming several stacks is all or nothing.
local multi = {items = {row(5, 21000003, 3), row(6, 21000004, 80)}}
local atomic = harness(multi)
none, reason = atomic.ConsumeItemReq({items = {
  {tupleType = 1, itemId = 21000003, count = 3},
  {tupleType = 1, itemId = 21000004, count = 81},
}})
equal(reason, "ITEM_NOT_ENOUGH", "atomic code")
equal(Items.count(multi.items, 21000003), 3, "atomic kept first stack")

print("WALLET_OK")
