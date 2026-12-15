-- Called by the packed login fixture. The original windows register their
-- callbacks against host controls. Responses go through Net and D415 protobuf.
local case, login, menu, drain, path, read, waiter, warnings, updates = ...
local first = case == "packed-mail"
local now = first and 1797000000 or 1797000010
os.time = function() return now end
local json, mail = require("StandaloneJson"), require("StandaloneMail")
local main, second = path .. "profile.json", path .. "slots/2/profile.json"
local function profile(file) return json.decode(read(file or main)).profile end
local function log() return read(path .. "diagnostics/lua.log") end
local function check()
  drain()
  local trace = log()
  assert(not trace:find("dispatch-error", 1, true) and not trace:find("encode-error", 1, true)
    and not trace:find("refresh-error", 1, true) and not trace:find("recovery-error", 1, true), trace)
  assert(#waiter.waitMsgTable == 0, trace)
end

-- First send to a slot saved before T19. On restart send to the second
-- slot, which was created by the menu using the unmodified production seed.
do
  local store = require("PackedStore").new(arg[3], json, nil, nil, mail.valid,
    require("StandaloneBootstrap").migrateLegacy, first and 1 or 2)
  local snapshot = assert(store:load())
  if first then assert(snapshot.profile.mail == nil) end
  assert(store:transact(snapshot.revision, nil, {}, function(draft)
    local function send(uid, reward, expires, canDelete)
      local id, reason = mail.send(draft, {title="Letter " .. uid, content="Text " .. uid,
        attachment=reward, expireStamp=expires, canDelete=canDelete}, now - 100 + uid, json)
      assert(id == uid, reason)
    end
    if first then
      send(1, "1:21000001:20|1:21000003:30")
      send(2, "1:21000001:40", nil, false)
      send(3, "")
      send(4, "1:21000003:999", now)
      send(5, "1:21000001:10")
      send(6, "")
      send(7, "1:21000003:99", now+10)
    else
      send(1, "1:21000003:100", now+10)
    end
    return {}
  end))
end

-- Use D415's text and item tuple readers without replacing unrelated globals
-- in the login fixture or loading Unity's CS.System.Text.StringBuilder.
local util = setmetatable({CS=false}, {__index=_G})
for _, key in ipairs({"string", "table", "math"}) do
  util[key] = setmetatable({}, {__index=_G[key]})
end
assert(loadfile(arg[2] .. "/Util.lua", "bt", util))()
string.isEmptyOrNil, string.trim = util.string.isEmptyOrNil, util.string.trim
Split, GetConfigItemList = util.Split, util.GetConfigItemList
RED_DOT_DATA_TYPE.MAIL = 19
WindowMsgEnum.Mail = {REFRESH_LIST=1, DELETE=2}
for _, name in ipairs({"MailWindow", "CodeWindow", "PlayerWindow", "GetItemTipsWindow"}) do
  WinResConfig[name] = {name=name}
end
require("MailData")
require("MailService")
require("MailMgr")
require("RedDot_Mail")
GetItemTips = require("GetItemTips")
package.loaded.Mail_MailWindowByName, package.loaded.Message_CodeWindowByName = true, true
local inbox, codes = require("MailWindow"), require("CodeWindow")
local function noop() end
local function event()
  local function set(self, fn) self.Call = fn end
  return {Add=set, Set=set}
end
local view = {SetViewAsync=function(_, _, _, init) init({Center=noop}) end}
local function button() return {onClick=event()} end

-- PlayerWindow stays open behind CodeWindow. Its material rows are a snapshot
-- until the original UpdateResources renders them again, even after item sync.
package.loaded.PlayerInfo_PlayerWindowByName = true
local player, playerOpen, shown, renders = require("PlayerWindow"), false, {}, 0
local constants = setmetatable({}, {__index=_G})
assert(loadfile(arg[2] .. "/GlobalConst.lua", "bt", constants))()
COMMON_ITEM_ID = constants.COMMON_ITEM_ID
CheckUpdateManager = {Singleton={isIosReview=false}}
SoundUtil = {GetCurMusic=noop}
local translate = T
function T(id, ...)
  if id == 352 then return string.format("%d/%d", ...) end
  return translate(id, ...)
end
function UIUtil.SetIconById(loader, id) loader.id = id end
function UIUtil.SetText(row, value, name)
  assert(name == "NumberTxt")
  shown[row.loader.id] = value
end
local materials = setmetatable({}, {__newindex=function(list, key, value)
  if key ~= "numItems" then return rawset(list, key, value) end
  renders = renders + 1
  for i=0,value-1 do
    list.itemRenderer(i, {loader={}, GetChild=function(self, name)
      assert(name == "ItemLoader")
      return self.loader
    end})
  end
end})
local panel = {BackGround={BackGroundLoader={}}, Right={MaterialList=materials},
  Left={Level={CopyBtn=button()}, Birthday={SetBtn=button()}}, CloseBtn=button(), CodeBtn=button()}
function GetPlayerInfo_PlayerWindowUis() return {Main=panel} end
player.UpdateAccount = player.UpdateResources -- Omit unrelated birthday, guild and card widgets.
local function showPlayer()
  playerOpen, shown, renders = true, {}, 0
  player.OnInit({argTable={{}}, SetViewAsync=view.SetViewAsync})
end

local input, confirm, codeOpen = {onChanged=event()}
local opened = false
function GetMessage_CodeWindowUis()
  return {Main={Code1={NameInTxt=input}, Popup_B={BtnGroup={root={}}}, TouchScreenBtn={onClick=event()}}}
end
function UIUtil.SetPopupBtnGroup(_, ok) confirm = ok.touchCallback end
local isOpen, close = UIMgr.IsWindowOpen, UIMgr.CloseWindow
function UIMgr:IsWindowOpen(name)
  if name == "CodeWindow" then return codeOpen end
  if name == "PlayerWindow" then return playerOpen end
  if name == "MailWindow" then return opened end
  return isOpen(self, name)
end
function UIMgr:CloseWindow(name)
  if name == "CodeWindow" then codeOpen = false; codes.OnClose(); return end
  if name == "PlayerWindow" then playerOpen = false; player.OnClose(); return end
  return close(self, name)
end
local function submit(text)
  if playerOpen then panel.CodeBtn.onClick.Call() else OpenWindow("CodeWindow") end
  assert(codeOpen)
  input.text = text
  input.onChanged.Call()
  assert(input.text == text:upper())
  confirm()
  check()
end

-- Only substitute view construction, animation and item frame drawing.
local text = {onClickLink=event()}
local word = {GetChild=function() return text end}
local ui = {BackGround={BackGroundLoader={}}, Title={TitleTxt={},TimeTxt={}},
  Tips={WordTxt={}}, Number={WordTxt={}, NumberTxt={}}, GetTips={NameTxt={},SubtitleTxt={}},
  AllGetBtn=button(), DeleteBtn=button(), GetBtn=button(), c1Ctr={}, c2Ctr={},
  ChoiceList={RemoveChildAt=noop}, WordList={numItems=1, GetChildAt=function() return word end},
  Item={ItemList={numItems=0, AddChild=noop}}}
function GetMail_MailWindowUis() return {Main=ui} end
UIUtil.GetBackgroundUrl, UIUtil.GetResUrl, UIUtil.SetBtnText = noop, noop, noop
CurrencyReturnWindow = {SetCurrencyReturn=noop}
TimerUtil = {new=function() return {start=noop, stop=noop} end}
TimeUtil = {FormatDate=noop}
ChangeUIController, PlayUITrans = noop, noop
local preview, buttons = {}, {}
function UIMgr:CreateObject(packageName, name)
  assert(packageName == "CommonResource" and name == "ItemFrame")
  return {}
end
function UIUtil.ShowItemFrame(id, _, quantity) preview[id] = quantity end
-- FairyGUI renders rows when numItems changes. The first row's original
-- handler selects it and requests MarkMailRead automatically.
setmetatable(ui.ChoiceList, {
  __index=function(list, key) if key == "numItems" then return list.size end end,
  __newindex=function(list, key, value)
    if key ~= "numItems" then return rawset(list, key, value) end
    list.size, buttons = value, {}
    for i = 1, value do
      local row, title, time = button(), {}, {}
      local children = {TitleTxt=title, SenderTxt={}, Time={GetChild=function() return time end}}
      function row:GetChild(name) return children[name] end
      list.itemRenderer(i-1, {GetChild=function() return row end})
      local info = MailData.mails[i]
      assert(title.text == info.title)
      if info.expireStamp == 0 then assert(time.text == T(347)) end
      buttons[info.mailUid] = row.onClick.Call
    end
  end,
})
local function letter(uid) return MailData.GetMailInfoByUid(uid) end
local function selectLetter(uid)
  buttons[uid]()
  check()
  assert(ui.Title.TitleTxt.text == "Letter " .. uid and text.text == "Text " .. uid)
end
local red, rewards, active = nil, {}, main
function RedDotMgr.UpdateNode(node)
  if node == RED_DOT_DATA_TYPE.MAIL then red = RedDot_Mail.ShowHome() end
end
local open = OpenWindow
function OpenWindow(name, layer, list, ...)
  if name == "MailWindow" then
    opened = true
    inbox.OnInit(view)
  elseif name == "CodeWindow" then
    codeOpen = true
    codes.OnInit(view)
  elseif name == "GetItemTipsWindow" then
    -- Verify the original item sync happened before the reward reached the UI.
    local items = profile(active).items
    rewards[#rewards + 1] = list
    for _, item in ipairs(list) do
      assert(item.tupleType == ProtoEnum.TUPLE_TYPE.ITEM)
      assert(ActorData.GetItemCount(item.itemId) == require("StandaloneItems").count(items, item.itemId))
    end
  else
    return open(name, layer, list, ...)
  end
end
local message = UIMgr.SendWindowMessage
function UIMgr:SendWindowMessage(name, kind, body)
  if name == "MailWindow" and opened then return inbox.HandleMessage(kind, body) end
  return message(self, name, kind, body)
end
local function reward(index, ...)
  local list = assert(rewards[index], log())
  assert(#rewards == index and #list == select("#", ...))
  for i, expected in ipairs({...}) do
    local row = list[i]
    assert(row.uid == expected[1] and row.itemId == expected[2] and row.count == expected[3])
  end
end
local function rejected(action, reason)
  local before, popups, tips, offset = read(active), #rewards, #warnings, #log()
  action()
  check()
  assert(#warnings == tips + 1 and log():find(reason, offset + 1, true), log())
  assert(#rewards == popups and read(active) == before)
end

login.OnShowAnimationEnd()
if first then menu.create("Other") end
menu.click("slot-1")
menu.choose()
check()
assert(ActorMgr.necessaryInfoSuccess and ActorData.GetUin() == 10001, log())
MailMgr.UpdateByHomeWindow()
check()
local count = ActorData.GetItemCount
if first then
  assert(count(21000001) == 1500 and count(21000003) == 5000)
  assert(#MailData.mails == 6 and not letter(4) and not letter(5).read)
  assert(red and RedDot_Mail.CanGetItem() and letter(5).expireStamp == 0)
  MailService.GetAllMailsReq(0, function() MailMgr.OpenMailWindow() end)
  check()
  assert(opened and ui.ChoiceList.numItems == 6 and letter(7).read and ui.AllGetBtn.visible)
  assert(ui.Title.TitleTxt.text == "Letter 7")
  local discard, cancel
  MessageBox = {Show=function(prompt, ok, no)
    assert(prompt == T(343))
    discard, cancel = ok.touchCallback, no.touchCallback
  end}
  local before = read(main)
  ui.DeleteBtn.onClick.Call()
  assert(discard)
  if cancel then cancel() end
  check()
  assert(read(main) == before and not MailData.deleteTempId and ui.GetBtn.enabled and letter(7))
  -- Expiring a selected letter must hide its stale detail controls. Otherwise
  -- the next delete tries to index the removed mail in the original window.
  now = now + 10
  ActorService.SyncItemsReq()
  check()
  assert(not letter(7) and not buttons[7] and ui.ChoiceList.numItems == 5)
  assert(ui.c1Ctr.selectedIndex == 0 and red and RedDot_Mail.ShowHome())
  selectLetter(3)
  assert(letter(3).read and not letter(3).fetched and ui.c1Ctr.selectedIndex == 1)
  rejected(function() MailService.FetchMailAttachmentReq(3) end, "MAIL_NO_ATTACHMENT")
  rejected(function() MailService.FetchMailAttachmentReq(4) end, "MAIL_EXPIRED")
  selectLetter(5)
  assert(preview[21000001] == 10 and ui.GetBtn.enabled and ui.DeleteBtn.visible)
  discard = nil
  ui.DeleteBtn.onClick.Call()
  rejected(assert(discard), "MAIL_NOT_FETCHED")
  local sequence = Net.msgSequence
  ui.GetBtn.onClick.Call()
  check()
  reward(1, {101, 21000001, 10})
  assert(count(21000001) == 1510 and letter(5).fetched and not ui.GetBtn.enabled)
  assert(red and ui.AllGetBtn.visible)
  rejected(function() MailService.FetchMailAttachmentReq(5) end, "MAIL_ALREADY_FETCHED")
  ui.DeleteBtn.onClick.Call()
  check()
  assert(not letter(5) and ui.ChoiceList.numItems == 4)
  local paid = read(main)
  Net.Send("FetchMailAttachmentReq", {mailUid=5}, nil, nil, sequence, true)
  check()
  assert(#rewards == 1 and read(main) == paid and not letter(5))

  -- Interrupt main publication after preparing the batch. No partial delivery.
  local rename, interrupted = os.rename, false
  os.rename = function(source, destination)
    if destination == main then interrupted = true; return nil, "interrupted", 5 end
    return rename(source, destination)
  end
  rejected(ui.AllGetBtn.onClick.Call, "STORAGE_ERROR")
  os.rename = rename
  assert(interrupted and red and not letter(1).fetched and not letter(2).fetched)
  assert(count(21000001) == 1510 and count(21000003) == 5000)
  -- Two clicks can be queued while the first response is outstanding.
  ui.AllGetBtn.onClick.Call()
  ui.AllGetBtn.onClick.Call()
  check()
  reward(2, {101, 21000001, 60}, {102, 21000003, 30})
  assert(not red and not ui.AllGetBtn.visible and not RedDot_Mail.ShowHome())
  assert(letter(1).read and letter(2).read and not letter(6).read)
  assert(count(21000001) == 1570 and count(21000003) == 5030)
  rejected(function() MailService.DeleteMailReq(2) end, "MAIL_CANNOT_DELETE")
  inbox.OnClose()
  opened = false
  showPlayer()
  assert(shown[21000001] == 1570 and shown[21000003] == 5030)
  local codeSequence = Net.msgSequence
  submit("starfall")
  reward(3, {101, 21000001, 1500})
  assert(not codeOpen and playerOpen and count(21000001) == 3070)
  assert(shown[21000001] == 3070, "PlayerWindow still shows " .. tostring(shown[21000001]))
  paid = read(main)
  Net.Send("UseExchangeCodeReq", {code="STARFALL"}, nil, nil, codeSequence, true)
  check()
  assert(#rewards == 3 and read(main) == paid and renders == 2)
  panel.CloseBtn.onClick.Call()
end

MailService.GetAllMailsReq(0)
check()
assert(not red and not RedDot_Mail.ShowHome() and #MailData.mails == 4)
assert(letter(1).read and letter(1).fetched and letter(2).read and letter(2).fetched)
assert(letter(3).read and not letter(3).fetched and not letter(6).read)
assert(not letter(4) and not letter(5) and not letter(7))
assert(count(21000001) == 3070 and count(21000003) == 5030)
rejected(function() submit("STARFALL") end, "EXCHANGE_CODE_USED")
assert(codeOpen and warnings[#warnings] == "兑换码已使用")
codes.TouchClose()

local saved = read(main)
menu.attach()
menu.click("manage-saves")
menu.click("slot-2")
menu.choose()
menu.click("confirm")
assert(not Net.IsConnect() and #MailData.mails == 0 and MailData.deleteTempId == nil)
active = second
login.OnShowAnimationEnd()
check()
MailMgr.UpdateByHomeWindow()
check()
assert(ActorData.GetUin() == 10001)
if first then
  assert(#MailData.mails == 0 and not RedDot_Mail.ShowHome())
  assert(count(21000001) == 1500)
  submit("starfall")
  reward(4, {101, 21000001, 1500})
  assert(not codeOpen)
else
  assert(#MailData.mails == 1 and red and not letter(1).read)
  MailMgr.OpenMailWindow()
  check()
  assert(opened and ui.GetBtn.enabled and ui.AllGetBtn.visible)
  now = now + 10
  for update in pairs(updates) do
    if update ~= LoginMgr.HeartBeatCheckLoop then update() end
  end
  check()
  assert(#MailData.mails == 0 and not red and not RedDot_Mail.ShowHome())
  assert(ui.ChoiceList.numItems == 0 and not ui.AllGetBtn.visible and ui.c1Ctr.selectedIndex == 0)
  now = now - 10
  MailService.GetAllMailsReq(0)
  check()
  assert(#MailData.mails == 0 and not red)
  rejected(function() MailService.FetchMailAttachmentReq(1) end, "MAIL_EXPIRED")
  inbox.OnClose()
  opened = false
end
assert(count(21000001) == 3000 and count(21000003) == 5000 and read(main) == saved)
assert(profile(second).mail.usedCodes[1] == "STARFALL")
if not first then
  showPlayer()
  assert(shown[21000003] == 5000 and shown[21000004] == "80/90")
  rejected(function() submit("unknown") end, "EXCHANGE_CODE_INVALID")
  assert(codeOpen and warnings[#warnings] == "兑换码无效")
  assert(shown[21000003] == 5000 and renders == 1)
  codes.TouchClose()
  submit("girlcafe")
  reward(1, {102, 21000003, 5000})
  assert(not codeOpen and count(21000003) == 10000 and count(21000004) == 80)
  assert(playerOpen and shown[21000003] == 10000 and shown[21000004] == "80/90")
  submit("cafe2026")
  reward(2, {104, 21000004, 60})
  assert(not codeOpen and count(21000004) == 140 and read(main) == saved)
  assert(playerOpen and shown[21000004] == "140/90" and shown[21000003] == 10000)
  panel.CloseBtn.onClick.Call()
  assert(#profile(second).mail.usedCodes == 3)
end
