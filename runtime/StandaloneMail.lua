-- T19. Writes run on the slot's transaction draft. The wallet delta is
-- published by Bootstrap before the original mail/code handlers run.
local Mail = {}

-- Opt-in, local to each slot. No mail or extra currency is seeded at login.
local CODES = {
  STARFALL = "1:21000001:1500",
  GIRLCAFE = "1:21000003:5000",
  CAFE2026 = "1:21000004:60",
}

local function integer(value, minimum)
  return math.type(value) == "integer" and value >= minimum
end

local function mailbox(draft, codec)
  if not draft.mail then
    draft.mail = codec.decode('{"schema":1,"mailSeq":0,"nextUid":1,"mails":[],"usedCodes":[]}')
  end
  return draft.mail
end

-- A grant must have exactly the same interpretation as the attachment preview.
-- In particular, never skip an empty token or accept partial lists.
local function attachments(text)
  if type(text) ~= "string" then return end
  local list = {}
  if text == "" then return list end
  for token in (text .. "|"):gmatch("([^|]*)|") do
    local id, count = token:match("^1:(%d+):(%d+)$")
    id, count = tonumber(id), tonumber(count)
    if not integer(id, 1) or id > 0x7fffffff or not integer(count, 1) then return end
    if count > 0x7fffffff then return nil, "ITEM_OVERFLOW" end
    list[#list+1] = {tupleType=ProtoEnum.TUPLE_TYPE.ITEM, itemId=id, count=count}
  end
  return list
end

local strings = {"identify", "title", "senderName", "content", "attachment", "extra"}
local flags = {"canDelete", "fetched", "read", "cliParse", "canPrior"}
local arrays = {"senderParams", "titleParams", "contentParams"}

local function validFields(row, codec)
  for _, key in ipairs(strings) do
    if row[key] ~= nil and type(row[key]) ~= "string" then return false end
  end
  for _, key in ipairs(flags) do
    if row[key] ~= nil and type(row[key]) ~= "boolean" then return false end
  end
  for _, key in ipairs(arrays) do
    if row[key] ~= nil then
      if not codec.isArray(row[key]) then return false end
      for _, value in ipairs(row[key]) do if type(value) ~= "string" then return false end end
    end
  end
  return true
end

function Mail.valid(profile, codec)
  local state = profile.mail
  if state == nil then return true end
  if not codec.isObject(state) or state.schema ~= 1 or not integer(state.mailSeq, 0)
      or not integer(state.nextUid, 1) or not codec.isArray(state.mails)
      or not codec.isArray(state.usedCodes) then return false end
  local seen = {}
  for _, row in ipairs(state.mails) do
    if not codec.isObject(row) or not validFields(row, codec)
        or not integer(row.mailUid, 1) or row.mailUid >= state.nextUid or seen[row.mailUid]
        or not integer(row.globalSeq, 0) or row.globalSeq > state.mailSeq
        or not integer(row.sendStamp, 0) or not integer(row.expireStamp, 0)
        or type(row.attachment) ~= "string" or type(row.read) ~= "boolean"
        or type(row.fetched) ~= "boolean" or type(row.canDelete) ~= "boolean" then return false end
    seen[row.mailUid] = true
  end
  for _, code in ipairs(state.usedCodes) do
    -- A retired code remains spent if a later version brings it back.
    if type(code) ~= "string" or code == "" or code ~= code:upper() or seen[code] then return false end
    seen[code] = true
  end
  return true
end

-- For other local producers. Call inside a transaction and propagate failures.
-- The packed runtime supplies its JSON codec in the enclosing scope.
function Mail.send(draft, fields, now, codec)
  codec = codec or json or require("StandaloneJson")
  if type(fields) ~= "table" or not validFields(fields, codec) or not integer(now, 0) then
    return nil, "INVALID_MAIL"
  end
  local sent, expires = fields.sendStamp, fields.expireStamp
  if sent == nil then sent = now end
  if expires == nil then expires = 0 end
  if not integer(sent, 0) or not integer(expires, 0) or (expires ~= 0 and expires <= sent) then
    return nil, "INVALID_MAIL"
  end
  local text = fields.attachment or ""
  local list, code = attachments(text)
  if not list then return nil, code or "INVALID_MAIL" end
  for _, grant in ipairs(list) do
    if not TableData.GetConfig(grant.itemId, "BaseItem", true) then return nil, "INVALID_ITEM" end
  end
  local state = mailbox(draft, codec)
  local uid = state.nextUid
  if not integer(uid, 1) or uid == math.maxinteger then return nil, "MAIL_UID_EXHAUSTED" end
  if state.mailSeq == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
  state.mailSeq, state.nextUid = state.mailSeq+1, uid+1
  local row = {
    mailUid=uid, globalSeq=state.mailSeq, sendStamp=sent, expireStamp=expires,
    identify=fields.identify or "", title=fields.title or "系统邮件",
    senderName=fields.senderName or "星落单机版", content=fields.content or "",
    attachment=text, extra=fields.extra or "", canDelete=fields.canDelete ~= false,
    fetched=false, read=false, cliParse=fields.cliParse == true, canPrior=fields.canPrior == true,
  }
  for _, key in ipairs(arrays) do row[key] = fields[key] end
  -- Keep the row independent of mutable caller-owned parameter lists.
  state.mails[#state.mails+1] = codec.decode(codec.encode(row))
  return uid
end

local function grant(draft, list, shared, allocate, now, codec)
  local batch, code = shared.wallet.apply(draft, {}, list, shared, allocate, now)
  if not batch then return nil, code end
  local rewards, reason = shared.wallet.rewardTuples(batch)
  if not rewards then return nil, reason end
  local drops = codec.array()
  for i, tuple in ipairs(rewards) do
    drops[i] = {item=tuple, changeItem=codec.array(), isNew=false}
  end
  return drops
end

-- A previously settled expiry cannot be undone by moving the device clock back.
local function effective(profile, now)
  return math.max(now, profile.clock and profile.clock.seen or 0)
end

local function live(row, now)
  return row.expireStamp == 0 or row.expireStamp > now
end

function Mail.deadline(profile)
  local due, seen = math.maxinteger, effective(profile, 0)
  if profile.mail then
    for _, row in ipairs(profile.mail.mails) do
      if row.expireStamp > seen then due = math.min(due, row.expireStamp) end
    end
  end
  return due
end

local function find(draft, uid, now)
  if not integer(uid, 1) then return nil, "INVALID_MAIL" end
  for index, row in ipairs(draft.mail and draft.mail.mails or {}) do
    if row.mailUid == uid then
      if not live(row, effective(draft, now)) then return nil, "MAIL_EXPIRED" end
      return row, nil, index
    end
  end
  return nil, "MAIL_NOT_EXIST"
end

function Mail.bind(replies, profile, write, codec, shared)
  -- D415 replaces MailData.mails on each response, including after a slot switch.
  replies.GetAllMailsReq = function(_, context)
    local state, list = profile.mail, codec.array()
    local now = effective(profile, context and context.now or shared.clock:now())
    if state then
      for _, row in ipairs(state.mails) do
        if live(row, now) then list[#list+1] = row end
      end
    end
    return {mailSeq=state and state.mailSeq or 0, mails=list}
  end

  write("MarkMailReadReq", function(draft, request, _, _, now)
    local row, code = find(draft, request.mailUid, now)
    if not row then return nil, code end
    if not row.read then
      if draft.mail.mailSeq == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
      draft.mail.mailSeq = draft.mail.mailSeq+1
      row.read, row.globalSeq = true, draft.mail.mailSeq
    end
    return {}
  end)

  write("FetchMailAttachmentReq", function(draft, request, _, allocate, now)
    local state, uid, targets = draft.mail, request.mailUid, {}
    if not integer(uid, 0) then return nil, "INVALID_MAIL" end
    if uid > 0 then
      local row, code = find(draft, uid, now)
      if not row then return nil, code end
      if row.fetched then return nil, "MAIL_ALREADY_FETCHED" end
      if row.attachment == "" then return nil, "MAIL_NO_ATTACHMENT" end
      targets[1] = row
    elseif state then
      for _, row in ipairs(state.mails) do
        if not row.fetched and row.attachment ~= "" and live(row, effective(draft, now)) then
          targets[#targets+1] = row
        end
      end
    end
    if #targets == 0 then return {fetchedUidLst=codec.array(), items=codec.array()} end
    if state.mailSeq > math.maxinteger-#targets then return nil, "COUNTER_EXHAUSTED" end
    local grants = {}
    for _, row in ipairs(targets) do
      local list, code = attachments(row.attachment)
      if not list then return nil, code or "INVALID_MAIL" end
      for _, tuple in ipairs(list) do grants[#grants+1] = tuple end
    end
    local drops, code = grant(draft, grants, shared, allocate, now, codec)
    if not drops then return nil, code end
    local uids = codec.array()
    for i, row in ipairs(targets) do
      state.mailSeq = state.mailSeq+1
      row.read, row.fetched, row.globalSeq = true, true, state.mailSeq
      uids[i] = row.mailUid
    end
    return {fetchedUidLst=uids, items=drops}
  end)

  write("DeleteMailReq", function(draft, request, _, _, now)
    local row, code, index = find(draft, request.mailUid, now)
    if not row then return nil, code end
    if not row.canDelete then return nil, "MAIL_CANNOT_DELETE" end
    if not row.fetched and row.attachment ~= "" then return nil, "MAIL_NOT_FETCHED" end
    if draft.mail.mailSeq == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
    table.remove(draft.mail.mails, index)
    draft.mail.mailSeq = draft.mail.mailSeq+1
    return {}
  end)

  write("UseExchangeCodeReq", function(draft, request, _, allocate, now)
    local code = type(request.code) == "string" and request.code:upper() or ""
    local text = CODES[code]
    if not text then return nil, "EXCHANGE_CODE_INVALID" end
    local state = mailbox(draft, codec)
    for _, used in ipairs(state.usedCodes) do
      if used == code then return nil, "EXCHANGE_CODE_USED" end
    end
    local drops, failure = grant(draft, attachments(text), shared, allocate, now, codec)
    if not drops then return nil, failure end
    state.usedCodes[#state.usedCodes+1] = code
    return {code=code, rewards=drops}
  end, function(_, _, saved)
    -- The original profile material list only redraws on open and on an
    -- energy timer. Refresh it after SyncItemsRsp and the redemption reply.
    local player = WinResConfig and WinResConfig.PlayerWindow
    if player and not saved.replayed and UIMgr:IsWindowOpen(player.name) then
      require("PlayerWindow").UpdateResources()
    end
  end)
end

function Mail.refresh(replies, now, push)
  if not MailData or not MailService then return end
  push("GetAllMailsRsp", replies.GetAllMailsReq(nil, {now=now}))
  local window = WinResConfig.MailWindow
  if window and UIMgr:IsWindowOpen(window.name) then
    -- GetAllMailsRsp replaces the model only. The original DELETE event also
    -- rebuilds the rows and releases the detail view for an expired letter.
    MailData.deleteTempId = nil
    UIMgr:SendWindowMessage(window.name, WindowMsgEnum.Mail.DELETE, nil)
  end
end

function Mail.install(trace)
  -- D415 displays zero as permanent, yet checks only expiry > current time
  -- for the home indicator. Keep the native check for finite letters.
  local ok = pcall(require, "RedDot_Mail")
  if not ok or not RedDot_Mail or not RedDot_Mail.CanGetItem then
    if trace then trace("mail-indicator-unavailable") end
    return
  end
  local original = RedDot_Mail.CanGetItem
  RedDot_Mail.CanGetItem = function()
    if not MailData then return false end
    if original() then return true end
    for _, row in ipairs(MailData.mails or {}) do
      if row.expireStamp == 0 and not row.fetched and row.attachment and row.attachment ~= "" then return true end
    end
    return false
  end
end

return Mail
