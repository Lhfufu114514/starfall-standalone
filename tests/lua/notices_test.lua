local mode, reference = ...
package.path = "runtime/?.lua"
local notices = require("StandaloneNotices")
local function offline() error("unexpected notice HTTP call") end
local pending
LeanTween = {delayedCall = function(delay, callback)
  assert(delay > 0 and not pending)
  pending = callback
  return {setIgnoreTimeScale = function(_, value) assert(value) end}
end}
local function nextFrame()
  local callback = assert(pending)
  pending = nil
  callback()
end

if mode == "fixture" then
  -- Source-only CI has no TextAssets. Check the real module export convention,
  -- including a missing service and reinstallation after it becomes available.
  LoginMgr = {GetLandNotice = offline}
  local reason
  assert(not notices.install(function(msg) reason = msg end) and reason)
  assert(LoginMgr.GetLandNotice ~= offline)
  StringUtil = {enc = function(text) return "encoded:" .. text end}
  local rows
  package.preload.NoticeService = function()
    NoticeService = {GetAllNoticesReq = offline, GetAllMailsRsp = function(data, tips, jump, silent)
      assert(tips == false and jump == nil and silent == true)
      assert(#data.normals == 2 and #data.drafts == 0)
      assert(data.normals[1].content:find("^encoded:"))
      rows = data.normals
    end}
  end
  assert(notices.install() and notices.install())
  NoticeService.GetAllNoticesReq(false, nil, true)
  nextFrame()
  rows[1].title = ""
  NoticeService.GetAllNoticesReq(false, nil, true)
  nextFrame()
  assert(rows[1].title ~= "")
  print("NOTICES_OK fixture")
  return
end

assert(mode == "client")
package.path = package.path .. ";" .. reference .. "/?.lua"
for _, name in ipairs({"Land_LandByName", "Land_LandTestByName", "Home_HomeWindowByName",
    "Notice_NoticeWindowByName", "MsgWaiter"}) do
  package.loaded[name] = true
end
local function noop() end
CS = {HttpManager = {Singleton = {GetWebRequest = offline}},
  VideoManager = {Singleton = {ResumeCurVideo = noop}}, SDKManager = {Instance = {UseSDK = false}}}
LoginData = {GetClientServiceUrl = offline, GetCurServerTime = function() return 4200000000 end}
Json, StringUtil = require("StandaloneJson"), require("StringUtil")
require("LoadModule")
require("LoginMgr")
local login = require("LoginWindow")
assert(notices.install(error) and require("NoticeService") == true)
assert(NoticeService and not NoticeData and not package.loaded.NoticeScriptList)

-- Bind the D415 button handlers to small FairyGUI stand-ins.
local function widget()
  local click = {}
  function click:Set(fn) self.callback = fn end
  click.Add = click.Set
  function click:Call() return self.callback() end
  return setmetatable({onClick = click, GetChild = function(self, key) return self[key] end},
    {__index = function(self, key)
      local child = widget()
      self[key] = child
      return child
    end})
end
local function initButtons(window)
  local ui = widget()
  assert(debug.setupvalue(window.InitBtn, 1, ui) == "uis")
  window.InitBtn()
  return ui
end
local function textList()
  local list = {numItems = 0, scrollPane = {ScrollTop = noop}}
  function list:RemoveChildrenToPool() self.numItems, self.child = 0, nil end
  list.RemoveChildAt = list.RemoveChildrenToPool
  function list:AddChild(item) self.numItems, self.child = 1, item end
  return list
end
UIUtil, SOUND_EVENT_ENUM = {SetBtnText = noop}, {}
T, ChangeUIController, PlayUITrans = tostring, noop, noop
function string.isEmptyOrNil(text) return not text or text == "" end
function table.contain(list, value)
  for _, uid in ipairs(list) do if uid == value then return true end end
  return false
end
WinResConfig = {LoginWindow = {name = "Login"}, NoticeWindow = {name = "Notice"}}
WindowMsgEnum = {LoginWindow = {UPDATE_NOTICE = 1}, NoticeWindow = {REFRESH_NOTICE = 2},
  Common = {E_MSG_SERVER_TIME_CHANGE = 3}}
UIMgr = {ShowBlur = noop}
function UIMgr:CreateObject(group, name)
  assert(group == "Land" and name == "NoticeWord" or group == "Notice" and name == "ContentWord")
  local item = widget()
  item.WordTxt.onClickLink = {Add = noop}
  return item
end
function UIMgr:SendWindowMessage(name, msg, data)
  assert(name == "Login" and msg == 1)
  login.HandleMessage(msg, data)
end
local pref = "0"
PLAYER_PREF_ENUM = {NOTICE_NEW = "NOTICE_NEW", TEMP_ACCOUNT = "user", TEMP_PASSWORD = "pass"}
PlayerPrefsUtil = {
  GetString = function(key, default) return key == "NOTICE_NEW" and pref or default end,
  SetString = function(key, value) assert(key == "NOTICE_NEW"); pref = value end,
}
login.ShowAccountPanel = noop
local land = initButtons(login)
local tabs = land.TabRegionScreen.TabRegion.TabList
tabs.RemoveChildrenToPool = noop
local buttons = {}
function tabs:AddItemFromPool()
  local item = widget()
  buttons[#buttons + 1] = item
  return item
end
local popup = land.Popup.popup
popup.WordList = textList()
land.SetBtn.onClick:Call()
buttons[1].onClick:Call()
assert(land.c1Ctr.selectedIndex == 3 and land.Popup.c1Ctr.selectedIndex == 2)
assert(popup.TitleTxt.text == "星落单机版")
local welcome = popup.WordList.child.WordTxt.text
assert(welcome:find("星落单机版") and welcome:find("存档"))
popup.CloseBtn.onClick:Call()
assert(land.c1Ctr.selectedIndex == 0 and not NoticeData)

-- First load after login, including the silent queue path used by HomeWindow.
require("RedDot_Notice")
local ends, updates, opened, jumps, refreshes = 0, 0, false, 0, 0
FunctionQueueUtil = require("FunctionQueueUtil")
local finish = FunctionQueueUtil.SetFunEnd
function FunctionQueueUtil.SetFunEnd(name)
  assert(name == "Notice")
  ends = ends + 1
  finish(name)
end
RED_DOT_DATA_TYPE = {NOTICE = 7}
RedDotMgr = {AddNode = noop, RemoveNode = noop, UpdateNode = function(kind)
  assert(kind == 7)
  updates = updates + 1
end}
WinResConfig.HomeWindow = {name = "Home"}
WindowMsgEnum.HomeWindow = {SET_HOME_TOUCHABLE = 4}
local unlocked = false
function UIMgr:SendWindowMessage(name, msg)
  assert(name == "Home" and msg == 4)
  unlocked = true
end
FunctionQueueUtil.Add("Notice", function()
  ld("Notice", function() NoticeService.GetAllNoticesReq(false, nil, true) end)
end, 1, true)
FunctionQueueUtil.Start()
FunctionQueueUtil.Update()
FunctionQueueUtil.Update()
assert(not FunctionQueueUtil.CheckHomeIsEnd())
if pending then nextFrame() end
FunctionQueueUtil.Update()
assert(unlocked and FunctionQueueUtil.CheckHomeIsEnd(), "silent notice blocked the home queue")
assert(ends == 1 and updates == 1 and RedDot_Notice.ShowHome())
local initial = NoticeData.notice
assert(#initial == 2 and initial[1].uid ~= initial[2].uid)

local window, panel = require("NoticeWindow"), widget()
local view = panel.Main.NoticeUI
local top, left = view.TopTabRegion.TopTabList, view.LeftTabRegion.LeftTabList
view.ContentList = textList()
function GetNotice_NoticeWindowUis() return panel end
function UIMgr:IsWindowOpen(name) assert(name == "Notice"); return opened end
function UIMgr:SendWindowMessage(name, msg)
  assert(name == "Notice" and msg == 2 and opened)
  refreshes = refreshes + 1
  window.HandleMessage(msg)
end
function UIMgr:CloseWindow(name)
  assert(name == "Notice" and opened)
  window.OnClose()
  opened = false
end
function OpenWindow(name)
  assert(name == "Notice" and not opened)
  opened = true
  window.OnInit({SetViewAsync = function(_, _, _, ready) ready({Center = noop}) end})
end
function JumpToWindow(name) jumps = jumps + 1; OpenWindow(name) end
function BlockInTestPackage() return false end
CheckUpdateManager = {Singleton = {isIosReview = false}}
local home = require("HomeWindow")
home.ShowSchedule = noop
home.CheckActivityDungeonState, home.CheckPlayerReturnActivityState = noop, noop
home.CheckGuildWarState, home.CheckWorldBossState = noop, noop
local main = initButtons(home)
main.Main.AssetsTipsGroup.NoticeBtn.onClick:Call()
assert(opened and jumps == 0 and ends == 1 and updates == 2)
assert(NoticeData.notice[1] ~= initial[1] and not window.CheckNoticeTime())
assert(top.numItems == 1)
top.itemRenderer(0, widget())
assert(left.numItems == 2)
local first, second = widget(), widget()
left.itemRenderer(0, first)
assert(first.LeftTabBtn.NameTxt.text == "星落单机版" and view.ContentList.child.WordTxt.text == welcome)
left.itemRenderer(1, second)
assert(second.LeftTabBtn.Red.visible and RedDot_Notice.ShowHome())
second.LeftTabBtn.onClick:Call()
assert(view.ContentList.child.WordTxt.text:find("存档") and not RedDot_Notice.ShowHome())
assert(#Json.decode(pref) == 2)
window.HandleMessage(WindowMsgEnum.Common.E_MSG_SERVER_TIME_CHANGE)
assert(refreshes == 0)
NoticeService.GetAllNoticesReq(true, true)
assert(refreshes == 1 and jumps == 0 and ends == 1)
view.CloseBtn.onClick:Call()
assert(not opened and ends == 2)
NoticeService.GetAllNoticesReq(true, true)
assert(opened and jumps == 1 and not RedDot_Notice.ShowHome())
panel.Main.TouchScreenBtn.onClick:Call()
assert(not opened and ends == 3)
print("NOTICES_OK client")
