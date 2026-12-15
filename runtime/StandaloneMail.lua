-- Mail, notices and exchange codes (T19).
--
-- The original service kept mail in a database, fetched notices from an HTTP
-- endpoint and validated redemption codes server side. None of that exists
-- offline, so every flow is answered from the save slot itself:
--   * profile.mail holds the mailbox and the list of already-spent codes,
--   * notices are one local payload handed to the original NoticeService,
--   * the valid exchange codes are the fixed set below (same for every slot).
local Mail = {}

local function integer(value)
  return math.type(value) == "integer"
end

local function string(value)
  return type(value) == "string"
end

-- Offline redemption codes. Tuples use the same "1:itemId:count" form as
-- MailInfo.attachment. There is no online service to ask, so the set is fixed
-- here and each slot records which codes it already spent in mail.usedCodes.
local CODES = {
  STARFALL = "1:21000001:1500",
  GIRLCAFE = "1:21000003:5000",
  CAFE2026 = "1:21000004:60",
}

-- The original client fetched /all_notices over HTTP and handed the decoded
-- `data` to NoticeService.GetAllMailsRsp. The standalone build answers with
-- the same shape: `normals` is the shelf, `drafts` stays empty. A new table is
-- built on every call because the response handler sorts and keeps the list.
local NOTICE_TEXT = table.concat({
  "欢迎来到星落单机版。",
  "本存档完全在本机运行，不上传任何数据。",
  "当前为社区本地化抢救版本，公告与邮件均由本机生成。",
}, "\n")

local function notice(uid, title, subTitle, content, sortValue)
  return {
    uid = uid, shelfArea = 1, sortValue = sortValue, dataType = 1,
    title = title, subTitle = subTitle, content = content, modelType = 1,
    url = "", picUrl = "", jumpTarget = "", visibleFunc = "",
    startStamp = 0, endStamp = 4102444800,
  }
end

function Mail.notices()
  return {
    normals = {
      notice(1, "星落单机版", "本地公告", NOTICE_TEXT, 2),
      notice(2, "存档与邮件", "使用说明",
        "邮件、公告与兑换码都由本存档提供。\n领取附件后物品会立即进入背包。", 1),
    },
    drafts = {},
  }
end

local INTEGER_FIELDS = {"mailUid", "sendStamp", "expireStamp", "globalSeq"}
local STRING_FIELDS = {"identify", "title", "senderName", "content", "attachment", "extra"}
local BOOLEAN_FIELDS = {"canDelete", "fetched", "read", "cliParse", "canPrior"}
local LIST_FIELDS = {"senderParams", "titleParams", "contentParams"}

function Mail.valid(profile, json)
  local state = profile.mail
  if state == nil then return true end
  if not json.isObject(state) then return false end
  if not integer(state.mailSeq) or state.mailSeq < 0 then return false end
  if not integer(state.nextUid) or state.nextUid < 1 then return false end
  if not json.isArray(state.mails) or not json.isArray(state.usedCodes) then return false end
  local seen = {}
  for _, row in ipairs(state.mails) do
    if not json.isObject(row) then return false end
    for _, key in ipairs(INTEGER_FIELDS) do
      if not integer(row[key]) or row[key] < 0 then return false end
    end
    if row.mailUid < 1 or seen[row.mailUid] then return false end
    seen[row.mailUid] = true
    for _, key in ipairs(STRING_FIELDS) do
      if row[key] ~= nil and not string(row[key]) then return false end
    end
    for _, key in ipairs(BOOLEAN_FIELDS) do
      if row[key] ~= nil and type(row[key]) ~= "boolean" then return false end
    end
    for _, key in ipairs(LIST_FIELDS) do
      if row[key] ~= nil and not json.isArray(row[key]) then return false end
    end
  end
  for _, code in ipairs(state.usedCodes) do
    if not string(code) then return false end
  end
  return true
end

-- MailInfo.attachment is a "|"-joined list of "1:itemId:count" tuples.
-- Returns nil when any token is malformed so a bad config is never silently
-- treated as a mail without attachments.
local function attachments(text)
  local list = {}
  if text == "" then return list end
  for token in text:gmatch("[^|]+") do
    local kind, id, count = token:match("^(%d+):(%d+):(%d+)$")
    local itemId, amount = tonumber(id), tonumber(count)
    if kind ~= "1" or not integer(itemId) or not integer(amount) or itemId < 1 or amount < 1 then
      return nil
    end
    list[#list + 1] = {tupleType = ProtoEnum.TUPLE_TYPE.ITEM, itemId = itemId, count = amount}
  end
  return list
end

local function drops(granted)
  local list = {}
  for _, row in ipairs(granted) do
    list[#list + 1] = {
      item = {tupleType = ProtoEnum.TUPLE_TYPE.ITEM, itemId = row.itemId, count = row.count, uid = row.uid},
      changeItem = {}, isNew = false,
    }
  end
  return list
end

-- Payload of a mail for the original MailInfo schema. Params stay empty and
-- content is plain text: the local mail has no template variables to expand.
local function entry(mail, uid, sequence, now)
  local row = {
    mailUid = uid, identify = mail.identify or "", title = mail.title or "系统邮件",
    senderName = mail.senderName or "星落单机版", content = mail.content or "",
    attachment = mail.attachment or "", sendStamp = mail.sendStamp or now or 0,
    expireStamp = mail.expireStamp or 0, globalSeq = sequence,
    canDelete = mail.canDelete ~= false, fetched = false, read = false,
    cliParse = mail.cliParse == true,
    canPrior = mail.canPrior == true, extra = mail.extra or "",
  }
  -- Optional repeated fields are only written when the sender supplied them:
  -- an empty plain Lua table would not round-trip as a JSON array.
  for _, key in ipairs({"senderParams", "titleParams", "contentParams"}) do
    if mail[key] ~= nil then row[key] = mail[key] end
  end
  return row
end

-- Shared reward-mail entry point for gameplay systems. Must be called inside a
-- write transaction (draft is the transaction's private profile). Returns the
-- new mailUid, or nil and a reason string.
function Mail.send(draft, fields, now)
  local state = draft.mail
  if type(state) ~= "table" or not integer(state.nextUid) then return nil, "INVALID_MAIL" end
  if type(fields) ~= "table" then return nil, "INVALID_MAIL" end
  local attachment = fields.attachment or ""
  if not string(attachment) or (attachment ~= "" and attachments(attachment) == nil) then
    return nil, "INVALID_MAIL"
  end
  local uid = state.nextUid
  if uid < 1 or uid == math.maxinteger then return nil, "MAIL_UID_EXHAUSTED" end
  state.mailSeq = state.mailSeq + 1
  local row = entry(fields, uid, state.mailSeq, now)
  state.mails[#state.mails + 1] = row
  state.nextUid = uid + 1
  return uid
end

local function find(state, uid, now)
  for _, row in ipairs(state.mails) do
    if row.mailUid == uid then
      if row.expireStamp ~= 0 and row.expireStamp <= now then return nil, "MAIL_EXPIRED" end
      return row
    end
  end
  return nil, "MAIL_NOT_EXIST"
end

local function claimable(row, now)
  return not row.fetched and (row.expireStamp == 0 or row.expireStamp > now) and row.attachment ~= ""
end

function Mail.bind(replies, profile, write, json, shared)
  local clock = shared.clock

  replies.GetAllMailsReq = function()
    local state = profile.mail
    if state == nil then return {mailSeq = 0, mails = {}} end
    local now = clock:now()
    local list = {}
    for _, row in ipairs(state.mails) do
      if row.expireStamp == 0 or row.expireStamp > now then list[#list + 1] = row end
    end
    -- The offline mailbox is small: always answer with the whole live list.
    return {mailSeq = state.mailSeq, mails = list}
  end

  write("MarkMailReadReq", function(draft, request, _, _, now)
    local state = draft.mail
    if state == nil then return nil, "MAIL_NOT_EXIST" end
    local row, code = find(state, request.mailUid, now)
    if not row then return nil, code end
    if not row.read then
      row.read = true
      state.mailSeq = state.mailSeq + 1
      row.globalSeq = state.mailSeq
    end
    return {}
  end)

  write("FetchMailAttachmentReq", function(draft, request, _, allocate, now)
    local state = draft.mail
    if state == nil then return nil, "MAIL_NOT_EXIST" end
    local targets = {}
    if integer(request.mailUid) and request.mailUid ~= 0 then
      local row, code = find(state, request.mailUid, now)
      if not row then return nil, code end
      if row.fetched then return nil, "MAIL_ALREADY_FETCHED" end
      if row.attachment == "" then return nil, "MAIL_NO_ATTACHMENT" end
      targets[1] = row
    else
      for _, row in ipairs(state.mails) do
        if claimable(row, now) then targets[#targets + 1] = row end
      end
      if #targets == 0 then return {fetchedUidLst = {}, items = {}} end
    end
    local grants = {}
    for _, row in ipairs(targets) do
      local list = attachments(row.attachment)
      if not list then return nil, "INVALID_MAIL" end
      for _, tuple in ipairs(list) do grants[#grants + 1] = tuple end
    end
    local result, code = shared.wallet.apply(draft, {}, grants, shared, allocate, now)
    if not result then return nil, code end
    local uids = {}
    for _, row in ipairs(targets) do
      row.fetched = true
      state.mailSeq = state.mailSeq + 1
      row.globalSeq = state.mailSeq
      uids[#uids + 1] = row.mailUid
    end
    return {fetchedUidLst = uids, items = drops(result.granted)}
  end)

  write("DeleteMailReq", function(draft, request, _, _, now)
    local state = draft.mail
    if state == nil then return nil, "MAIL_NOT_EXIST" end
    for index, row in ipairs(state.mails) do
      if row.mailUid == request.mailUid then
        if not row.canDelete then return nil, "MAIL_CANNOT_DELETE" end
        if not row.fetched and row.attachment ~= "" then return nil, "MAIL_NOT_FETCHED" end
        table.remove(state.mails, index)
        state.mailSeq = state.mailSeq + 1
        return {}
      end
    end
    return nil, "MAIL_NOT_EXIST"
  end)

  write("UseExchangeCodeReq", function(draft, request, _, allocate, now)
    local state = draft.mail
    if state == nil then return nil, "EXCHANGE_CODE_INVALID" end
    local code = string(request.code) and request.code:upper() or ""
    local text = CODES[code]
    if not text then return nil, "EXCHANGE_CODE_INVALID" end
    for _, used in ipairs(state.usedCodes) do
      if used == code then return nil, "EXCHANGE_CODE_USED" end
    end
    local result, failure = shared.wallet.apply(draft, {}, attachments(text), shared, allocate, now)
    if not result then return nil, failure end
    state.usedCodes[#state.usedCodes + 1] = code
    state.mailSeq = state.mailSeq + 1
    return {code = code, rewards = drops(result.granted)}
  end)
end

-- Replace the original HTTP notice request with one that answers locally and
-- forwards the payload to the client's normal response handler. Returns false
-- when the client module is absent (unit tests, a slimmed runtime).
function Mail.install(trace)
  if Mail.installed then return true end
  local ok, service = pcall(require, "NoticeService")
  if not ok or type(service) ~= "table" or type(service.GetAllMailsRsp) ~= "function" then
    if trace then trace("notice-unavailable") end
    return false
  end
  service.GetAllNoticesReq = function(showTips, jump, notOpenWindow)
    return service.GetAllMailsRsp(Mail.notices(), showTips, jump, notOpenWindow)
  end
  Mail.installed = true
  return true
end

return Mail
