-- T19: D415 uses two HTTP callbacks, neither of which is a Net message.
local Notices = {}

local function notice(uid, title, subTitle, text)
  -- Both original windows call StringUtil.dec on the body only.
  return {
    uid = uid, shelfArea = 1, sortValue = uid, modelType = 1, endStamp = -1,
    title = title, subTitle = subTitle, content = StringUtil.enc(text),
  }
end

local function welcome()
  return notice(1, "星落单机版", "本地公告",
    "欢迎来到星落单机版！\n游戏可离线运行，进度保存在本机。\n首次游玩请新建存档，继续游戏请选择已有存档。")
end

local function getLandNotice()
  UIMgr:SendWindowMessage(WinResConfig.LoginWindow.name, WindowMsgEnum.LoginWindow.UPDATE_NOTICE, welcome())
end

local function getAllNotices(showTips, jump, notOpenWindow)
  -- GetAllMailsRsp sorts and retains the list. Give it fresh rows each time.
  local data = {normals = {
    welcome(),
    notice(2, "存档与邮件", "使用说明",
      "在主页点「存档 · 管理」可新建、切换或重命名存档。\n各存档的邮件和兑换记录相互独立。"),
  }, drafts = {}}
  local function deliver()
    NoticeService.GetAllMailsRsp(data, showTips, jump, notOpenWindow)
  end
  -- FunctionQueueUtil marks the job as playing only after its callback
  -- returns. A synchronous silent response would lose SetFunEnd("Notice").
  -- Visible notices finish later, when the user closes the original window.
  if notOpenWindow then
    LeanTween.delayedCall(0.001, deliver):setIgnoreTimeScale(true)
  else
    deliver()
  end
end

function Notices.install(trace)
  LoginMgr.GetLandNotice = getLandNotice
  -- D415 exports a global and returns true. The service's Init is empty.
  -- Leave NoticeData to ld("Notice") after login: it reads player preferences.
  local ok = pcall(require, "NoticeService")
  if not ok or type(NoticeService) ~= "table" or type(NoticeService.GetAllMailsRsp) ~= "function" then
    if trace then trace("notice-service-unavailable") end
    return false
  end
  NoticeService.GetAllNoticesReq = getAllNotices
  return true
end

return Notices
