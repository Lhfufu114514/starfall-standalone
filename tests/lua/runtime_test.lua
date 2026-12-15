local root, reference, persistent, case = table.unpack(arg)
package.path = root .. "/runtime/?.lua;" .. reference .. "/?.lua;" .. package.path

local function read(path)
  local file = assert(io.open(path, "rb"))
  local content = file:read("a")
  file:close()
  return content
end

local function write(path, content)
  local file = assert(io.open(path, "wb"))
  assert(file:write(content))
  file:close()
end

local status = io.open(root .. "/runtime/StandaloneJson.lua", "rb")
assert(status, "standalone runtime is missing")
status:close()
local Json = require("StandaloneJson")

if case == "json" then
  local original = [[{"map":{"9007199254740993":9223372036854775807,"1":-9223372036854775808,"01":null},"empty":[],"object":{},"name":"\u5355\u673a\ud83d\ude80"}]]
  local decoded = Json.decode(original)
  assert(decoded.map["9007199254740993"] == math.maxinteger)
  assert(decoded.map["1"] == math.mininteger and decoded.map["01"] == Json.null)
  assert(decoded.name == "单机🚀")
  local roundtrip = Json.encode(decoded)
  assert(roundtrip:find('"empty":[]', 1, true) and roundtrip:find('"object":{}', 1, true))
  assert(Json.decode(roundtrip).map["9007199254740993"] == math.maxinteger)
  assert(Json.decode(Json.encode({[1] = 5, [9007199254740993] = 6}))["9007199254740993"] == 6)
  assert(not pcall(Json.decode, "9223372036854775808"))
  assert(not pcall(Json.decode, '{"1":0,"1":1}'))
  print("RUNTIME_OK " .. case)
  return
end

-- The isolated fixture replaces only the Java/SQLite side of the file contract.
local seed = Json.decode(read(root .. "/config/local-seed.json"))
local revision, session, storageError, dispatches = 1, 0, nil, {}
local stored = Json.decode(Json.encode(seed))
local navigation = case:match("^navigation%-") ~= nil
local restart = case == "restart" or case == "navigation-restart"
if navigation and case ~= "navigation-first" and not restart then
  stored.actor.createStamp, stored.actor.exp = 1796983346, 7
  stored.actor.level = case == "navigation-higher" and 5 or 1
  stored.settings = '{"localOption":true}'
  stored.extra = {keep = "profile extension", id = 9007199254740993}
  if case == "navigation-invalid-schema" then stored.schema = 2 end
end
local preLoginProfile = Json.encode(stored)
local bridgePath = persistent .. "/StarfallStandalone/"
local requestPath = bridgePath .. "bridge-request.json"
local ackPath = bridgePath .. "bridge-ack.json"
local readyPath = bridgePath .. "bridge-ready.json"
local responsePath = bridgePath .. "bridge-response.json"
local processStatPath = persistent .. "/fixture-proc-self-stat"
local fixtureState = persistent .. "/fixture-state.json"
local inRecovery = case:match("^recovery%-") ~= nil
local process = {pid = restart and 18347 or 18346, processStart = "9007199254740993"}
-- Linux's comm can include spaces and several unmatched parentheses.
write(processStatPath, process.pid .. " (Unity ) ( render) thread) S " .. string.rep("0 ", 18)
  .. process.processStart .. " 0\n")
local function publishReady(pid, start)
  write(readyPath, Json.encode({pid = pid or process.pid, processStart = start or process.processStart}))
end
if case == "recovery-old-pid" then
  publishReady(process.pid - 1)
elseif case == "recovery-old-start" then
  publishReady(nil, "9007199254740992")
elseif case == "recovery-float-pid" then
  write(readyPath, ('{"pid":%d.0,"processStart":"%s"}'):format(process.pid, process.processStart))
elseif not inRecovery then
  publishReady()
end
local previousCreateStamp, previousRequestId
if restart then
  local saved = Json.decode(read(fixtureState))
  revision, session, stored = saved.revision, saved.session, saved.profile
  assert(session == 1)
  previousCreateStamp = stored.actor.createStamp
  previousRequestId = saved.lastRequestId
end
local function dispatch(req)
  dispatches[#dispatches + 1] = req.op
  local failure = storageError
  if case == "navigation-conflict" and req.op == "save" then failure = "REVISION_CONFLICT" end
  if not failure then
    if req.op == "beginSession" then
      revision, session = revision + 1, session + 1
    elseif req.op == "save" then
      if req.expectedRevision == revision then
        stored = req.profile
        revision = revision + 1
      else
        failure = "REVISION_CONFLICT"
      end
    else
      assert(req.op == "load")
    end
  end
  local rsp = failure and {id = req.id, ok = false, error = failure}
    or {id = req.id, ok = true, revision = revision, session = session, profile = stored}
  return rsp
end

local clock, ticks, lastRequestId, pending = 0, 0, previousRequestId, nil
local bootstrapOpens, readyScheduled = 0, false
local realOpen = io.open
local crossedAckDeadline = false
function io.open(path, mode)
  local file, failure, code = realOpen(path == "/proc/self/stat" and processStatPath or path, mode)
  if file and case == "store-ack-read-crossed" and path == ackPath and mode == "rb" and not crossedAckDeadline then
    return {
      read = function(_, format)
        local data = file:read(format)
        clock = clock + 6
        crossedAckDeadline = true
        return data
      end,
      close = function() return file:close() end,
    }
  end
  return file, failure, code
end
local firstNonce
local function hostTick(delay)
  assert(delay > 0, "the bridge must wait between polls")
  clock, ticks = clock + delay, ticks + 1
  if inRecovery and not readyScheduled then
    assert(not io.open(requestPath, "rb"), "the bridge published a request before current-process readiness")
    assert(not io.open(bridgePath .. "bridge-request.pending", "rb"), "the bridge staged a request before readiness")
    if case == "recovery-timeout" then
      clock = clock + 30
    elseif case == "recovery-missing" and ticks == 1 then
      clock = clock + 100
    elseif bootstrapOpens == 1 and ticks >= 4 then
      publishReady()
      readyScheduled = true
    end
  end
  if pending and (case ~= "cancel-bridge" or #dispatches > 1 or ticks >= 5) then
    local id = pending.id
    if case == "store-commit" then write(responsePath, Json.encode(pending)) end
    if case == "store-ack-error" then
      write(ackPath, Json.encode({id = id, ok = false, error = "FIXTURE_ROLLBACK"}))
    elseif case == "store-ack-mismatch" then
      write(ackPath, Json.encode({id = "stale-request", ok = true}))
    elseif case ~= "store-ack-timeout" then
      write(ackPath, Json.encode({id = id, ok = true}))
    end
    pending = nil
  end
  local request = io.open(requestPath, "rb")
  if not request then return end
  local payload = request:read("a")
  request:close()
  local parsed = Json.decode(payload)
  if parsed.id == lastRequestId then return end
  local nonce = assert(parsed.id:match("^(.+)%-%d+$"), "the request needs a startup nonce and sequence")
  if firstNonce then assert(nonce == firstNonce) end
  firstNonce = nonce
  if previousRequestId then assert(nonce ~= previousRequestId:match("^(.+)%-%d+$")) end
  lastRequestId = parsed.id
  pending = dispatch(parsed)
  if case == "store-response-mismatch" then
    write(responsePath, Json.encode({id = "stale-request", ok = true, profile = stored, revision = revision, session = session}))
  elseif case == "store-commit" then
    local uncommitted = Json.decode(Json.encode(pending))
    uncommitted.profile.actor.name = "pre-commit fixture data"
    write(responsePath, Json.encode(uncommitted))
  else
    write(responsePath, Json.encode(pending))
  end
end

local userWarnings = {}
CS = {
  UnityEngine = {
    Application = {persistentDataPath = persistent, OpenURL = function(uri)
      assert(uri == "dev.fallstar.standalone://bootstrap")
      bootstrapOpens = bootstrapOpens + 1
      assert(bootstrapOpens == 1, "the same process opened the bootstrap again")
    end},
    Time = setmetatable({}, {__index = function(_, name)
      assert(name == "realtimeSinceStartup")
      return clock
    end}),
    AndroidJavaClass = function() error("the child host classloader is inaccessible to xLua") end,
  },
  SDKManager = {Instance = {UseSDK = true}},
  xasset = {Assets = {Updatable = true}},
  LuaSocketManager = {Singleton = {
    InitLua = function() end,
    Connect = function() error("socket connect attempted") end,
    Send = function() error("socket send attempted") end,
    Close = function() end,
  }},
  VideoManager = {Singleton = {}},
}

local function startStore(pause)
  return require("StandaloneStore").new(persistent, Json, pause or hostTick)
end

if case == "store" then
  local store, rival = startStore(), startStore()
  assert(store:load().profile.actor.uin == 10001)
  assert(store:beginSession().session == 1 and rival:beginSession().session == 2)
  stored.map = {[1] = math.mininteger, [9007199254740993] = math.maxinteger}
  local snapshot = rival:load()
  local oldProfile = store:load()
  snapshot.profile.settings = "{\"musicOn\":true}"
  assert(rival:save(snapshot.profile, snapshot.revision).profile.settings == snapshot.profile.settings)
  local result, err = store:save(oldProfile.profile, oldProfile.revision)
  assert(result == nil and err == "REVISION_CONFLICT")
  local roundTrip = store:load().profile.map
  assert(roundTrip["1"] == math.mininteger and roundTrip["9007199254740993"] == math.maxinteger)
  print("RUNTIME_OK " .. case)
  return
elseif case:match("^store%-") then
  local store = startStore()
  if case == "store-commit" then
    write(ackPath, '{"id":"previous-process","ok":true}')
    local result, err = store:load()
    assert(result, "file bridge must wait for a committed response; got " .. tostring(err))
    assert(result.profile.actor.name == "单机玩家" and ticks == 2)
  elseif case == "store-in-flight" then
    local rival = startStore()
    local guarded = startStore(function(delay)
      local result, err = rival:load()
      assert(result == nil and err == "BRIDGE_BUSY", "another request was allowed in flight")
      hostTick(delay)
    end)
    local result, err = guarded:load()
    assert(result and result.profile.actor.uin == 10001, tostring(err))
    assert(#dispatches == 1 and ticks == 2)
  elseif case == "store-late-ack" or case == "store-ack-read-crossed" then
    local late = startStore(function(delay)
      hostTick(delay)
      if case == "store-late-ack" and ticks == 2 then clock = clock + 6 end
    end)
    local result, err = late:load()
    assert(Json.decode(read(ackPath)).id == lastRequestId, "the late acknowledgment was not published")
    assert(result == nil and err == "BRIDGE_ACK_TIMEOUT", "a matching acknowledgment arrived after the deadline")
  else
    local expected = ({["store-ack-error"] = "FIXTURE_ROLLBACK", ["store-ack-timeout"] = "BRIDGE_ACK_TIMEOUT",
      ["store-ack-mismatch"] = "BRIDGE_ACK_MISMATCH", ["store-response-mismatch"] = "BRIDGE_RESPONSE_INVALID",
      ["store-request-io"] = "BRIDGE_REQUEST_IO", ["store-ack-io"] = "BRIDGE_ACK_IO"})[case]
    local result, err = store:load()
    assert(result == nil and err == expected, "expected " .. expected .. ", got " .. tostring(err))
    if case == "store-ack-timeout" or case == "store-ack-mismatch" then
      assert(ticks > 2 and ticks < 400 and clock >= 3 and clock < 10, "out-of-bounds acknowledgment wait")
      assert(Json.decode(read(responsePath)).id == lastRequestId, "the early response was not published")
    elseif case == "store-request-io" or case == "store-ack-io" then
      assert(ticks == 0 and #dispatches == 0)
    else
      assert(ticks == 2)
    end
  end
  print("RUNTIME_OK " .. case)
  return
end

local originalRequire = require
-- The existing host wire codec uses the original Protoc parser and schema.
-- The released runtime uses the native pb module from Unity.
local parser = require("Protoc")
local pb, protoc = dofile(root .. "/tests/lua/music_host_pb.lua")(parser.new())
package.loaded.pb = pb
package.loaded.Protoc = protoc
Proto = require("Proto")

local beginHome, queue, waiting, loginVisible = 0, {}, false, true
local activeUpdates = {}
local closedWindow, closedToWindow
local windows = {LoginWindow = {name = "LoginWindow"}, HomeWindow = {name = "HomeWindow"},
  NetCheckWindow = {name = "NetCheckWindow"}, AdventureWindow = {name = "AdventureWindow"},
  MultipleWindow = {name = "MultipleWindow"}, BattleUIWindow = {name = "BattleUIWindow"},
  MiniGameBattleUIWindow = {name = "MiniGameBattleUIWindow"}}
WinResConfig = windows
UILayer = {MainUI = 1, NetCheck = 2}
WindowMsgEnum = {Common = {E_MSG_ITEM_CHANGE = 1}, Adventure = {REFRESH_MAP = 2},
  NetCheckWindow = {E_MSG_FORCE_SHOW = 1}, SignWindow = {UPDATE_MULTIPLE = 1}, HomeWindow = {START_GUIDE = 1}}
function OpenWindow(name)
  if name == "NetCheckWindow" then waiting = true end
  if name == "HomeWindow" then beginHome = beginHome + 1 end
  if name == "LoginWindow" then loginVisible = true end
end
UIMgr = {
  IsWindowOpen = function(_, name)
    return name == "NetCheckWindow" and waiting or name == "LoginWindow" and loginVisible
  end,
  IsWindowInList = function(_, name) return navigation and name == "HomeWindow" and beginHome ~= 0 end,
  CloseWindow = function(_, name)
    if name == "LoginWindow" then loginVisible = false end
    closedWindow = name
  end,
  CloseToWindow = function(_, name) closedToWindow = name end,
  CloseAllWindow = function() waiting, loginVisible = false, false end,
  ReloadPackages = function() end,
  HideWindow = function(_, name) if name == "NetCheckWindow" then waiting = false end end,
  GetLayerRoot = function() end,
  SendBroadcastMessage = function() end,
  SendWindowMessage = function() end,
}
UIUtil = {ChangeLoginScreenEffectIn = function(callback)
  if case == "dispatch-after-deferred" then
    queue[#queue + 1] = callback
  else
    callback()
  end
end}
Time = {realtimeSinceStartup = 0, timeScale = 1}
Application, RuntimePlatform = {platform = 1}, {Android = 1, IPhonePlayer = 2}
SystemInfo = {graphicsDeviceID = 0, graphicsDeviceVendorID = 0}
LuaUtil = {GetDeviceId = function() return "host-fixture" end, GetChannel = function() return "host-fixture" end}
LeanTween = {delayedCall = function(delay, callback)
  queue[#queue + 1] = function()
    hostTick(delay)
    Time.realtimeSinceStartup = clock
    callback()
  end
  return {setIgnoreTimeScale = function(_, ignore) assert(ignore == true) end}
end}
UpdateManager = {AddRegularUpdateWithParams = function() end, AddRegularUpdate = function() end,
  AddUpdateHandler = function(callback) activeUpdates[callback] = true end,
  RemoveUpdateHandler = function(callback) activeUpdates[callback] = nil end}
FloatTipsUtil = {ShowWarnTips = function(reason) userWarnings[#userWarnings + 1] = reason end}
SettingUtil = {ParseSetting = function() end, UpdateFPS = function() end}
RedDotData = {Init = function() end, Clear = function() end}
RedDotMgr = {UpdateNode = function() end}
RED_DOT_DATA_TYPE = {CARD = 1, ADVENTURE = 2}
GuideMgr = {Init = function() end, ClearData = function() end}
function T(id) return tostring(id) end
function PrintTable() end
function printError() end
function printWarning() end
function SimpleCopy(source)
  local result = {}
  for key, value in pairs(source) do result[key] = value end
  return result
end
function MergeTable(target, source)
  for key, value in pairs(source) do
    local found = target[key]
    if found then
      found.value = found.value + value.value
      found.valuePer = found.valuePer + value.valuePer
    else target[key] = value end
  end
end
function table.getLen(tbl)
  local n = 0
  for _ in pairs(tbl) do n=n+1 end
  return n
end
function Split(value, separator)
  local result = {}
  for part in (value .. separator):gmatch("(.-)" .. separator) do result[#result + 1] = part end
  return result
end
GetAddAttrList = dofile("tests/lua/host_attributes.lua")
function table.contain(list, value)
  for _, candidate in pairs(list) do if candidate == value then return true end end
  return false
end
local originalConstants = setmetatable({}, {__index = _G})
assert(loadfile(reference .. "/GlobalConst.lua", "bt", originalConstants))()
local originalFeatures = originalConstants.FEATURE_ENUM
FEATURE_ENUM = {DAILY_TASK = originalFeatures.DAILY_TASK, ADVENTURE_RAID = -2, HOME_EXPLORE = -3,
  TIME_LIMITED_TOWER = -4, HOME_STORY = originalFeatures.HOME_STORY, JUMP_HOME = originalFeatures.JUMP_HOME,
  JUMP_DETAIL = originalFeatures.JUMP_DETAIL, JUMP_BACK = originalFeatures.JUMP_BACK}
OprRecordUtil = {Clear = function() end}
FriendData = {InitFriendData = function() end}
AbyssExploreData = {SetManorInfo = function() end}
DailyTaskData = {InitTaskData = function() end}
function table.clear(t) for k in pairs(t) do t[k]=nil end end
function table.keyof(t, value, field)
  for k, v in pairs(t) do
    if (field and v[field] or v) == value then return k end
  end
end
SealData = originalRequire("SealData")
SealMgr = originalRequire("SealMgr")
function ld(_, callback) if callback then callback() end end
for _, name in ipairs({"LoadSensitiveWord", "Land_LandByName", "Land_LandTestByName"}) do
  package.loaded[name] = true
end
TableData = require("TableData")
EnterClampUtil = require("EnterClampUtil")
Net = require("Net")
for _, name in ipairs({"ActorData", "ActorService", "ActorMgr", "AdventureData", "AdventureService", "CardData",
    "CardService", "CardMgr", "PlotPlayData", "PlotPlayService", "SignData", "SignService", "StoryMgr", "StoryService"}) do
  originalRequire(name)
end
MusicPlaybackData = originalRequire("MusicPlaybackData")
MusicPlaybackService = originalRequire("MusicPlaybackService")
DailySupplyData = originalRequire("DailySupplyData")
DailySupplyService = originalRequire("DailySupplyService")
DailySupplyService.Init()
SealService = originalRequire("SealService")
local waiter = originalRequire("MsgWaiter")
local function drain()
  local step = 0
  while #queue > 0 do
    step = step + 1
    assert(step <= 100, "response loop did not settle")
    table.remove(queue, 1)()
  end
end

local function checkOriginalNavigation()
  local environment = setmetatable({FEATURE_ENUM = originalFeatures,
    SOUND_EVENT_ENUM = {COMMON_BACK = "back"}, GuideData = {CanShowCaption = function() return false end}},
    {__index = _G})
  local toolbar = assert(loadfile(reference .. "/CurrencyReturnWindow.lua", "bt", environment))()
  local function button()
    return {visible = true, onClick = {Set = function(self, fn) self.click = fn end}}
  end
  local function bind(window, feature, back)
    local ui = {ReturnBtn = button(), FunctionMainBtn = button(), FunctionJumpBtn = button(),
      FunctionDetailsBtn = button(), CurrencyIndex2 = {root = {visible = false}}}
    toolbar.SetCurrencyReturn(window, ui, feature, back)
    assert(ui.ReturnBtn.visible and ui.FunctionMainBtn.visible and ui.FunctionJumpBtn.visible,
      "original navigation is hidden in " .. window .. " at account level " .. ActorData.GetLevel())
    return ui
  end
  local detailBack = false
  local list = bind("CardListWindow", originalFeatures.CARD_LIST)
  local detail = bind("CardDetailsWindow", originalFeatures.CARD_DETAILS, function() detailBack = true end)
  list.ReturnBtn.onClick.click()
  detail.ReturnBtn.onClick.click()
  detail.FunctionMainBtn.onClick.click()
  assert(closedWindow == "CardListWindow" and detailBack and closedToWindow == "HomeWindow")
end

local packed = case:match("^packed%-") ~= nil
local menu
if packed then
  CS.System = {IO = {Directory = {CreateDirectory = function() return {} end}}}
  menu = dofile(root .. "/tests/lua/menu_fixture.lua")(bridgePath)
  if package.config:sub(1, 1) == "\\" then
    os.rename = function(source, destination)
      return os.execute(('""%s" "tests/test_packed_store.py" --replace "%s" "%s""'):format(
        arg[5], source, destination))
    end
  end
end
dofile(persistent .. "/o")

local failedDispatch = case == "dispatch-before" or case == "dispatch-after" or case == "dispatch-after-deferred"
    or case == "last-dispatch-after"
local failedLogin = failedDispatch or case == "encode-enter" or case == "last-initial-reply"
local didFault = false
if case == "encode-enter" then
  local encode = pb.encode
  function pb.encode(name, body)
    if not didFault and name == "EnterGameRsp" then
      didFault = true
      return nil, "fixture rejected the login body"
    end
    return encode(name, body)
  end
elseif failedDispatch then
  local originalDispatch = Net.LuaMsgDispatcher
  local id = case == "last-dispatch-after" and Proto.MsgIdByName.GetStoryMonsterListRsp or Proto.MsgIdByName.EnterGameRsp
  function Net.LuaMsgDispatcher(message, data)
    if didFault or message ~= id then return originalDispatch(message, data) end
    didFault = true
    if case == "dispatch-before" then error("fixture before the original dispatcher") end
    originalDispatch(message, data)
    error("fixture after the original dispatcher")
  end
elseif case == "last-initial-reply" then
  local saveStoryId = StoryMgr.SaveStoryId
  function StoryMgr.SaveStoryId(ids)
    if not didFault and ActorMgr.necessaryInfoSuccess then
      didFault = true
      error("fixture in the final original consumer after waiter resolution")
    end
    return saveStoryId(ids)
  end
end

local loginWindow = originalRequire("LoginWindow")
if case == "packed-wallet" or case == "packed-wallet-restart" then
  -- Exercise the actual service, config tables, response envelopes and item cache.
  local first = case == "packed-wallet"
  local now = 1797000000 + (first and 0 or 90000)
  os.time = function() return now end
  EnergyData = {}
  windows.EnergyWindow = {name="EnergyWindow"}
  WindowMsgEnum.EnergyWindow = {UPDATE_TIME=4,BUY_ENERGY=2,USE_ENERGY=3}
  originalRequire("EnergyService")
  local path = bridgePath .. "profile.json"
  local function state() return Json.decode(read(path)).profile end
  local function count(id) return ActorData.GetItemCount(id) end
  local function query(expected, bought)
    EnergyService.GetEnergyRecoverInfoReq()
    drain()
    assert(EnergyData.info, "missing GetEnergyRecoverInfoRsp.info")
    assert(EnergyData.info.curEnergy==expected and EnergyData.info.energyRecoverLimit==90)
    assert(EnergyData.info.maxBuyTimes==8 and EnergyData.info.curBuyTimes==bought)
    assert(count(21000004)==expected and #waiter.waitMsgTable==0 and not waiting)
  end
  loginWindow.OnShowAnimationEnd()
  if first then
    menu.create("QA")
    local doc = Json.decode(read(path))
    local p = doc.profile
    local expected = {}
    for tuple in TableData.GetConfig(70010001, "BaseFixed").array_value:gmatch("[^|]+") do
      expected[tuple] = true
    end
    for _, item in ipairs(p.items) do
      local tuple = "1:"..item.itemId..":"..item.count
      assert(expected[tuple],tuple)
      expected[tuple] = nil
    end
    for _, card in ipairs(p.cards) do
      local tuple = "2:"..card.cardId..":1"
      assert(expected[tuple],tuple)
      expected[tuple] = nil
    end
    assert(next(expected)==nil)
    local energy = require("StandaloneEnergy")
    for i, value in ipairs({30,120,30,60,120,300}) do assert(energy.rateOf(21110000+i)==value) end
    assert(not energy.rateOf(21000024))
    -- Legacy ledger counted cards only. Items already exist above lastUid.
    p._store.lastUid = 4
    for _, row in ipairs(p.items) do if row.itemId==21000004 then row.count=20 end end
    p.items[#p.items+1] = {itemId=21110004,itemUid=501,uin=10001,count=1,expireStamp=now+7200}
    p.actor.energy={nextRecoverStamp=now-361}
    write(path, Json.encode(doc))
  else
    menu.click("slot-1")
  end
  menu.choose()
  drain()
  assert(ActorMgr.necessaryInfoSuccess and beginHome==1, "old slot did not load")
  assert(state()._store.lastUid>=501)
  if first then
    assert(count(21000004)==22, "offline ticks must be visible at home")
    local before = read(path)
    query(22,0)
    query(22,0)
    assert(before==read(path), "opening the window repeatedly must not grow receipts")
    menu.attach()
    menu.click("manage-saves")
    menu.click("rename")
    menu.get("label-input").text="Medicine"
    menu.click("confirm")
    menu.click("close")
    local deliveries = {}
    function UIMgr:SendWindowMessage(window, event)
      if window=="EnergyWindow" then
        deliveries[event]={count(21000004),count(21000001),count(21110004)}
      end
    end
    EnergyService.ExchangeEnergyReq({[501]=1})
    drain()
    assert(deliveries[3] and deliveries[3][1]==82 and deliveries[3][3]==0)
    assert(not ActorData.GetItemInfoByUid(501))
    assert(state()._store.slotName=="Medicine")
    now=now+359
    for callback in pairs(activeUpdates) do
      if callback~=LoginMgr.HeartBeatCheckLoop then callback() end
    end
    drain()
    assert(count(21000004)==83, "idle recovery must reach the original item cache")
    query(83,0)
    local purchaseSequence = Net.msgSequence
    EnergyService.BuyCountResourceReq(1)
    drain()
    assert(deliveries[2] and deliveries[2][1]==183 and deliveries[2][2]==1440)
    assert(EnergyData.info.curBuyTimes==1, "buy response must index timesType")
    query(183,1)
    local balance = read(path)
    Net.Send("BuyCountResourceReq",{timesType=1,count=1},nil,nil,purchaseSequence,true)
    drain()
    assert(read(path)==balance and count(21000001)==1440 and count(21000004)==183)
    local exact = {{tupleType=1,itemId=21000001,count=1440}}
    local enough
    Net.Send("CheckItemEnoughReq",{items=exact},function(r) enough = r.enough end)
    drain()
    assert(enough==true)
    local invalid = {{tupleType=1,itemId=21000001,count=800},{tupleType=1,itemId=21000001,count=800}}
    enough = nil
    Net.Send("CheckItemEnoughReq",{items=invalid},function(r) enough = r.enough end)
    drain()
    assert(enough==false, "item preflight must resolve its callback for a combined shortfall")
    Net.Send("ConsumeItemReq",{items=invalid})
    drain()
    assert(read(path)==balance and count(21000001)==1440)
    Net.Send("ConsumeItemReq",{items={{tupleType=1,itemId=21000003,count=5000}}})
    drain()
    assert(count(21000003)==0 and count(21000001)==1440)
    ActorService.SyncItemsReq()
    drain()
    assert(count(21000003)==0 and count(21000001)==1440 and count(21110004)==0)
    menu.click("manage-saves")
    menu.create("Fresh")
    menu.choose()
    menu.click("confirm")
    loginWindow.OnShowAnimationEnd()
    drain()
    assert(#ActorData.GetItems()==20 and #ActorData.GetCardList()==4)
    query(80,0)
    assert(count(21000001)==1500 and count(21000003)==5000)
  else
    if state()._store.slotName~="Medicine" then error("wrong save") end
    query(183,0)
    assert(count(21000001)==1440 and count(21000003)==0 and count(21110004)==0)
    EnergyService.BuyCountResourceReq(1)
    drain()
    assert(count(21000001)==1380)
    now=now-90000
    query(283,1)
    local switchedDay, clockRefresh = false, false
    local isOpen = UIMgr.IsWindowOpen
    UIMgr.IsWindowOpen = function(self, name)
      if name=="EnergyWindow" then return true end
      return isOpen(self, name)
    end
    function UIMgr:SendWindowMessage(window, event)
      if window=="EnergyWindow" then
        if event==WindowMsgEnum.EnergyWindow.UPDATE_TIME then clockRefresh=true end
        if event==WindowMsgEnum.Common.E_MSG_ITEM_CHANGE then switchedDay=true end
      end
    end
    now=now+3*86400
    for callback in pairs(activeUpdates) do
      if callback~=LoginMgr.HeartBeatCheckLoop then callback() end
    end
    drain()
    assert(clockRefresh and switchedDay and EnergyData.info.curBuyTimes==0)
    assert(count(21000004)==283 and count(21000001)==1380)
    -- Queue two different requests before either is delivered. Both would
    -- independently pass against the old balance. Only the first can commit.
    local revision = Json.decode(read(path)).revision
    EnergyService.BuyCountResourceReq(1)
    Net.Send("ConsumeItemReq",{items={{tupleType=1,itemId=21000001,count=1380}}})
    drain()
    assert(Json.decode(read(path)).revision==revision+1)
    assert(count(21000001)==1320 and count(21000004)==383)
    query(383,1)
    ActorService.SyncItemsReq()
    drain()
    assert(count(21000001)==1320 and count(21000004)==383)
  end
  local log = read(bridgePath .. "diagnostics/lua.log")
  assert(not log:find("dispatch-error") and not log:find("push-") and not log:find("encode-error"),log)
elseif case == "packed-calendar" or case == "packed-calendar-restart" then
  -- T04 follow-up (#35): the calendar is armed by the login settlement and
  -- advanced by the same timer commit that settles energy. The composed
  -- entry, the original callbacks and the real profile.json are exercised.
  local first = case == "packed-calendar"
  local Clock = require("StandaloneClock")
  local probe = Clock.new()
  local now = first and 1797000000 or 1797090000
  os.time = function() return now end
  local path = bridgePath .. "profile.json"
  local function doc() return Json.decode(read(path)) end
  local function state() return doc().profile end
  local function pulse()
    for callback in pairs(activeUpdates) do
      if callback ~= LoginMgr.HeartBeatCheckLoop then callback() end
    end
    drain()
  end
  local keys = probe:keys(now)
  loginWindow.OnShowAnimationEnd()
  if first then
    menu.create("Calendar")
    local created = doc()
    assert(created.profile.clock == nil, "a fresh slot must not carry a calendar before login")
    menu.choose()
    drain()
    assert(beginHome == 1 and ActorMgr.necessaryInfoSuccess, "first entry did not reach home")
    local p = state()
    assert(p.clock and p.clock.day == keys.day and p.clock.week == keys.week and p.clock.month == keys.month,
      "first home must already expose day/week/month keys")
    assert(p.clock.seen == now, "first home must record the settlement instant")
    assert(p.actor.energy.buyDay == keys.day, "energy calendar and period keys must agree")
    assert(doc().revision == created.revision + 2, "only createStamp save and login may write")
  else
    menu.click("slot-1")
    local before = doc()
    menu.choose()
    drain()
    assert(beginHome == 1 and ActorMgr.necessaryInfoSuccess, "restart did not reach home")
    local p = state()
    assert(p.clock.day == keys.day and p.clock.week == keys.week and p.clock.month == keys.month,
      "next-day cold start must advance the keys during login")
    assert(p.clock.seen == now)
    local armedSeen = p.clock.seen
    assert(p.actor.energy.buyDay == keys.day)
    assert(p.actor.energy.curBuyTimes == 0, "no purchase should be needed to advance the day")
    assert(doc().revision == before.revision + 1, "cold-start settlement must be the login commit itself")
    -- Roll the wall clock back 90,000 seconds; a write must not rewind the keys.
    now = now - 90000
    assert(probe:key("day", now) < keys.day)
    local settled = doc().revision
    Net.Send("BuyCountResourceReq", {timesType=1, count=1})
    drain()
    local after = state()
    assert(doc().revision == settled + 1)
    assert(after.clock.day == keys.day and after.clock.week == keys.week and after.clock.month == keys.month,
      "a backwards clock change must not rewind the calendar")
    assert(after.clock.seen == armedSeen, string.format("a rollback must not move seen: %s -> %s (now %s)",
      tostring(armedSeen), tostring(after.clock.seen), tostring(now)))
    assert(after.actor.energy.buyDay == keys.day)
    -- Online crossing: three more days, then the existing timer callback.
    now = now + 3 * 86400
    local later = probe:keys(now)
    local beforeTick = doc().revision
    pulse()
    local ticked = state()
    assert(ticked.clock.day == later.day and ticked.clock.week == later.week and ticked.clock.month == later.month,
      "online crossing must settle the calendar through the timer")
    assert(ticked.clock.seen == now)
    assert(ticked.actor.energy.buyDay == later.day)
    assert(doc().revision == beforeTick + 1, "the timer settlement must be exactly one commit")
    local settledBytes = read(path)
    pulse()
    pulse()
    assert(read(path) == settledBytes, "repeated refresh must not settle twice")
    Net.Send("GetEnergyRecoverInfoReq", {})
    drain()
    assert(read(path) == settledBytes, "reading energy must not write a settlement")
    -- The next ordinary write reuses the same clock without moving the keys.
    Net.Send("BuyCountResourceReq", {timesType=1, count=1})
    drain()
    local bought = state()
    assert(doc().revision == beforeTick + 2)
    assert(bought.clock.day == later.day and bought.clock.seen == now)
    assert(bought.actor.energy.curBuyTimes == 1, "a purchase after the crossing belongs to the new day")
    -- Heartbeat is answered by the same clock. The original Net.Send has no
    -- waiter for this response, so read the envelope as the dispatcher sees it.
    local beats = {}
    local previousDispatch = Net.LuaMsgDispatcher
    Net.LuaMsgDispatcher = function(message, data)
      if message == Proto.MsgIdByName.HeartBeatRsp then
        local packet = pb.decode("Msg", data)
        beats[#beats + 1] = pb.decode("HeartBeatRsp", packet.body)
      end
      return previousDispatch(message, data)
    end
    Net.Send("HeartBeatReq", {})
    drain()
    Net.LuaMsgDispatcher = previousDispatch
    local beat = beats[1]
    assert(beat and beat.sysStamp == now and beat.nextRreshDaySec == probe:nextBoundary("day", now),
      "heartbeat must read the shared clock")
  end
elseif case == "packed-calendar-cutover" or case == "packed-calendar-legacy" then
  -- Monday 2027-02-01 05:00 UTC+8 is a day, week and month boundary.
  local boundary = 1801429200
  local now = boundary - 1
  os.time = function() return now end
  local path = bridgePath .. "profile.json"
  local function doc() return Json.decode(read(path)) end
  local function coins() return ActorData.GetItemCount(21000001) end
  EnergyData = {}
  windows.EnergyWindow = {name="EnergyWindow"}
  WindowMsgEnum.EnergyWindow = {UPDATE_TIME=4,BUY_ENERGY=2,USE_ENERGY=3}
  originalRequire("EnergyService")
  loginWindow.OnShowAnimationEnd()
  menu.create("Reset")
  local legacy = case == "packed-calendar-legacy"
  if legacy then
    -- An older build has already charged the first purchase on Monday.
    -- The clock was moved back before the first login with this build.
    local old = doc()
    local p = old.profile
    assert(p.clock == nil)
    p.actor.createStamp = boundary - 86400
    p.actor.energy = {buyDay=20850,curBuyTimes=1,maxBuyTimes=8,nextRecoverStamp=0,recoverDoneStamp=0}
    for _, row in ipairs(p.items) do
      if row.itemId == 21000001 then row.count = 1440 end
      if row.itemId == 21000004 then row.count = 180 end
    end
    write(path, Json.encode(old))
  end
  menu.choose()
  drain()
  assert(beginHome == 1 and ActorMgr.necessaryInfoSuccess)
  EnergyService.GetEnergyRecoverInfoReq()
  drain()
  if legacy then
    local p = doc().profile
    assert(p.clock.day == 20850 and p.clock.week == 2978 and p.clock.month == 24325,
      "legacy calendar must respect the latest recorded purchase day")
    assert(p.clock.day == p.actor.energy.buyDay and p.clock.seen == boundary)
    assert(coins() == 1440 and EnergyData.info.curBuyTimes == 1)
    local before = read(path)
    now = boundary
    for callback in pairs(activeUpdates) do
      if callback ~= LoginMgr.HeartBeatCheckLoop then callback() end
    end
    drain()
    assert(read(path) == before, "returning to the recorded day must not reset purchases twice")
    EnergyService.BuyCountResourceReq(1)
    drain()
    assert(coins() == 1360 and doc().profile.actor.energy.curBuyTimes == 2)
  else
    EnergyService.BuyCountResourceReq(1)
    drain()
    assert(coins() == 1440 and EnergyData.info.curBuyTimes == 1)
    local revision = doc().revision
    -- The first read is before reset. Any subsequent read sees the new day.
    local reads = 0
    os.time = function()
      reads = reads + 1
      return reads == 1 and boundary - 1 or boundary
    end
    local purchaseSequence = Net.msgSequence
    EnergyService.BuyCountResourceReq(1)
    drain()
    local paid = doc()
    assert(coins() == 1360 and EnergyData.info.curBuyTimes == 2)
    assert(paid.profile.actor.energy.curBuyTimes == EnergyData.info.curBuyTimes,
      "purchase response and committed counter disagree across 05:00")
    assert(paid.profile.clock.day == 20849 and paid.profile.actor.energy.buyDay == 20849)
    assert(paid.revision == revision + 1 and reads == 1)
    -- Only the next request sees the new period, even if it is a read.
    now = boundary
    os.time = function() return now end
    EnergyService.GetEnergyRecoverInfoReq()
    drain()
    local reset = doc()
    assert(reset.profile.clock.day == 20850 and reset.profile.actor.energy.buyDay == 20850)
    assert(reset.revision == paid.revision + 1 and EnergyData.info.curBuyTimes == 0)
    -- A late response to yesterday's request must not overwrite today's
    -- counter. The original receipt remains available without another debit.
    local beforeReplay = read(path)
    Net.Send("BuyCountResourceReq",{timesType=1,count=1},nil,nil,purchaseSequence,true)
    drain()
    assert(read(path) == beforeReplay and coins() == 1360)
    assert(EnergyData.info.curBuyTimes == 0, "replay restored yesterday's purchase count")
    EnergyService.BuyCountResourceReq(1)
    drain()
    assert(coins() == 1300 and doc().profile.actor.energy.curBuyTimes == 1)
  end
elseif case:match("^packed%-seals") then
  assert(loadfile(root .. "/tests/lua/seals_test.lua"))(case, loginWindow, menu, drain, bridgePath, read, waiter, windows)
elseif case:match("^packed%-growth") then
  assert(loadfile(root .. "/tests/lua/growth_test.lua"))(case, loginWindow, menu, drain, bridgePath, read, waiter, windows)
elseif case == "packed-mail" or case == "packed-mail-restart" then
  assert(loadfile(root .. "/tests/lua/mail_client_test.lua"))(
    case, loginWindow, menu, drain, bridgePath, read, waiter, userWarnings, activeUpdates)
elseif case == "packed-story" or case == "packed-story-restart" then
  assert(loadfile(root .. "/tests/lua/story_test.lua"))("packed", case, loginWindow, menu, drain, bridgePath, read, waiter)
elseif case == "packed-roster" or case == "packed-roster-restart" then
  local first = case == "packed-roster"
  for _, name in ipairs({"TeamData", "TeamService", "FormationData", "FormationService", "BattleService"}) do
    originalRequire(name)
  end
  for _, name in ipairs({"TeamWindow", "TeamRenameWindow", "TeamEditWindow"}) do windows[name] = {name=name} end
  WindowMsgEnum.Team = {TEAM_UPDATE=1, RENAME=2}
  FormationMgr = {GetPrepareSceneType=function() return ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON end}
  loginWindow.OnShowAnimationEnd()
  if first then menu.create("Roster") end
  menu.choose()
  drain()
  local card = assert(CardData.GetCardDataById(10000101))
  local main = bridgePath .. "profile.json"
  local scene = ProtoEnum.SCENE_TYPE.MAIN_LINE
  assert(TeamData.GetTeamCardLimitNum()==20 and TeamData.maxTeamIndex==8)
  assert(TableData.GetConfig(originalFeatures.FORMATION_TIPS, "BaseFeature").stageId==50110106)
  if first then
    assert(not card.focus and not TeamData.GetTeamInfoById(1))
    menu.attach()
    menu.click("manage-saves")
    menu.click("rename")
    menu.get("label-input").text = "New name"
    menu.click("confirm")
    menu.click("close")
    CardService.SetCardFocusReq(card.cardId, true, function() card.focus = not card.focus end)
    CardMgr.SaveEventNewReq({card.cardId}, {card.fashionId})
    TeamService.SetCardTeamReq(1, {card.cardId}, "one")
    TeamService.ChangeCardTeamNameReq(1, "party")
    drain()
    assert(Json.decode(read(main)).profile._store.slotName=="New name")
    local last = read(main)
    local failed = false
    Net.Send("SetCardTeamReq",{teamId=1,name="party",cardIds={card.cardUid}},nil,function() failed=true end)
    drain()
    assert(failed and read(main)==last)
    FormationService.GetStagePrepareInfoReq(scene, 50110102)
    drain()
    assert(not FormationData.GetStagePrepareInfo(scene, 50110102))
    BattleService.SaveStagePrepareInfoReq(scene, {[card.cardUid]=103}, {}, card.cardId,
      {{job=CardData.GetBaseConfig(card.cardId).type, cardList={card.cardUid}}})
    drain()
  end
  assert(card.focus and CardMgr.CheckClicked(card.cardId, card.fashionId))
  assert(TeamData.GetTeamNameById(1)=="party" and TeamData.IsCardInTeam(card.cardId,1))
  FormationService.GetStagePrepareInfoReq(scene, 50110108)
  drain()
  local info = assert(FormationData.GetStagePrepareInfo(scene, 50110108))
  assert(info.cardUid2Pos[card.cardUid]==103 and info.leaderCardId==card.cardId)
  assert(info.burstOrderSetting[1].cardList[1]==card.cardUid)
  assert(not waiting and #waiter.waitMsgTable==0)
  local log = read(bridgePath .. "diagnostics/lua.log")
  assert(not log:find("dispatch-error") and not log:find("refresh-error"),log)
elseif case == "packed-session-read" then
  loginWindow.OnShowAnimationEnd()
  menu.create("Original")
  menu.choose()
  drain()
  menu.attach()
  menu.click("manage-saves")
  menu.click("rename")
  menu.get("label-input").text = "Renamed"
  menu.click("confirm")
  menu.click("close")
  local main = bridgePath .. "profile.json"
  local before = Json.decode(read(main))
  assert(before.profile._store.slotName == "Renamed")
  local scene = ProtoEnum.SCENE_TYPE.MAIN_LINE
  assert(AdventureData.GetSceneData(scene).currentStage == 50110101)
  local ok, failed = 0, 0
  local function success() ok = ok + 1 end
  local function failure(code)
    assert(code and code == ProtoEnum.RET_CODE.RC_INTERNAL_DATA_ERROR)
    failed = failed + 1
  end
  Net.Send("ChangeNameReq", {}, success, failure)
  Net.Send("GetSceneInfoReq", {sceneTypes = {scene}})
  drain()
  local bytes = read(main)
  local saved = Json.decode(bytes)
  assert(saved.revision == before.revision + 1 and saved.profile.scenes[1].currentStage == 50110102,
    "post-rename transaction did not commit")
  assert(AdventureData.GetSceneData(scene).currentStage == 50110102, "first queued read used the login snapshot")
  assert(ok == 1 and failed == 0 and not waiting, "commit did not complete its waiter")
  Net.Send("ChangeNameReq", {reject = true}, success, failure)
  drain()
  assert(ok == 1 and failed == 1 and read(main) == bytes and not waiting and #waiter.waitMsgTable == 0)
  assert(read(bridgePath .. "diagnostics/lua.log"):find("REVISION_CONFLICT", 1, true))
elseif case == "packed-slot-retry" then
  loginWindow.OnShowAnimationEnd()
  menu.create("First")
  menu.create("Second")
  menu.click("slot-1")
  menu.choose()
  drain()
  menu.attach()
  local calls = 0
  Net.Send("GetActorInfoReq", {}, function() calls = calls + 1 end)
  local retry = assert(waiter.waitMsgTable[1].timeoutCallback)
  menu.click("manage-saves")
  menu.click("slot-2")
  menu.choose()
  menu.click("confirm")
  loginWindow.OnShowAnimationEnd()
  drain()
  assert(calls == 0 and beginHome == 2 and Net.IsConnect() and not waiting)
  local sequence = Net.msgSequence
  retry()
  assert(#queue == 0 and #waiter.waitMsgTable == 0 and Net.msgSequence == sequence,
    "a timeout retained from the previous slot registered a request on the new login")
  assert(calls == 0 and not waiting)
elseif case == "packed-slots" then
  local main = bridgePath .. "profile.json"
  loginWindow.OnShowAnimationEnd()
  assert(menu.get("save-manager"), "login must present save selection")
  assert(not io.open(main, "rb") and beginHome == 0)
  menu.click("close")
  assert(not menu.get("save-manager"))
  loginWindow.ClickEnterGame()
  menu.create("第一份")
  assert(menu.get("slot-1") and not Net.IsConnect())
  local first = Json.decode(read(main))
  first.profile.actor.level = 7
  write(main, Json.encode(first))
  menu.create("第二份")
  menu.click("rename")
  menu.get("label-input").text = "已改名"
  menu.click("confirm")
  local second = bridgePath .. "slots/2/profile.json"
  assert(Json.decode(read(second)).profile._store.slotName == "已改名")
  menu.click("delete")
  menu.click("cancel")
  assert(menu.get("slot-2"))
  menu.click("delete")
  menu.click("confirm")
  assert(not menu.get("slot-2"))
  menu.click("bin")
  menu.click("restore")
  menu.click("confirm")
  assert(menu.get("slot-2"))
  menu.click("slot-1")
  menu.choose()
  drain()
  assert(beginHome == 1 and Net.IsConnect() and ActorData.GetLevel() == 7)
  local firstBytes = read(main)
  menu.attach()
  menu.click("manage-saves")
  assert(not menu.get("delete"), "cannot delete active slot")
  local otherBytes = read(second)
  write(second, '{"schema":3}')
  menu.click("close")
  menu.click("manage-saves")
  menu.click("slot-2")
  menu.click("play")
  assert(menu.get("slot-error") and not menu.get("confirm") and Net.IsConnect(),
    "checking a damaged slot must stay in the current session")
  write(second, otherBytes)
  menu.click("close")
  menu.click("manage-saves")
  menu.click("slot-2")
  menu.choose()
  write(second, '{"schema":3}')
  menu.click("confirm")
  assert(Net.IsConnect() and ActorData.GetLevel() == 7 and menu.get("slot-error"),
    "the destination must still be readable at confirmation time")
  write(second, otherBytes)
  menu.click("close")
  menu.click("manage-saves")
  menu.click("slot-2")
  menu.choose()
  menu.click("confirm")
  assert(not Net.IsConnect())
  loginWindow.OnShowAnimationEnd()
  drain()
  assert(beginHome == 2 and ActorData.GetLevel() == 3 and read(main) == firstBytes)
  menu.attach()
  menu.click("manage-saves")
  menu.click("logout")
  menu.click("confirm")
  loginWindow.OnShowAnimationEnd()
  drain()
  assert(not Net.IsConnect() and not waiting and menu.get("save-manager"))
  menu.click("slot-1")
  menu.choose()
  drain()
  assert(beginHome == 3 and ActorData.GetLevel() == 7)
  menu.attach()
  menu.click("manage-saves")
  menu.click("logout")
  menu.click("confirm")
  loginWindow.OnShowAnimationEnd()
  drain()
  assert(not Net.IsConnect() and menu.get("save-manager"))
  menu.create("三")
  menu.create("四")
  assert(menu.get("slot-4"))
  menu.click("prev")
  assert(menu.get("slot-1"))
  menu.click("next")
  menu.click("slot-4")
  menu.click("delete")
  menu.click("confirm")
  menu.click("bin")
  menu.click("purge")
  menu.click("cancel")
  assert(menu.get("slot-4"))
  menu.click("purge")
  menu.click("confirm")
  assert(not menu.get("slot-4") and not io.open(bridgePath .. "slots/4/profile.json","rb"))
  menu.click("quit")
  menu.click("cancel")
  assert(not menu.quit)
  menu.click("quit")
  menu.click("confirm")
  assert(menu.quit)
elseif case == "packed-change" or case == "packed-replay" then
  local bootstrap = require("StandaloneBootstrap")
  local storage = require("PackedStore").new(persistent, Json, seed, nil,
    bootstrap.validProfile, bootstrap.migrateLegacy)
  local first = case == "packed-change"
  local state = assert(storage:load())
  if first then assert(state.revision == 1) end
  local function change(p)
    assert(first, "replayed a committed operation")
    p.actor.createStamp = 1796983346
    p.actor.level = 5
    p.example = {stock = 7, progress = 1}
    return {level = 5}
  end
  local result = assert(storage:transact(1, "test:42", {cost = 3}, change))
  assert(result.replayed == not first and result.receipt.revision == 2)
  loginWindow.OnShowAnimationEnd()
  menu.choose()
  drain()
  assert(not waiting and #dispatches == 0 and beginHome == 1 and ActorMgr.necessaryInfoSuccess)
  local latest = assert(storage:load())
  assert(latest.revision == (first and 3 or 4) and latest.session == (first and 1 or 2))
  assert(ActorData.GetLevel() == 5 and latest.profile.example.stock == 7 and latest.profile.example.progress == 1)
  assert(storage:receipt("test:42").result.level == ActorData.GetLevel())
elseif packed then
  local main, backup = bridgePath .. "profile.json", bridgePath .. "profile.backup.json"
  local recovery = case:match("^packed%-backup") ~= nil
  if case ~= "packed-restart" then
    stored.actor.createStamp, stored.actor.level = 1796983346, 1
    stored.items = {}
    stored.extra = {keep = "preserved", id = 9007199254740993}
    local old = {schema = 1, session = 4, revision = 7, profile = stored}
    write(backup, case == "packed-broken" and "bad" or Json.encode(old))
    if case == "packed-newer" then old.profile.schema = 2 end
    write(main, (recovery or case == "packed-broken") and "bad" or Json.encode(old))
  end
  local before, other = read(main), read(backup)
  if case == "packed-backup-session-failure" then
    local rename, writes = os.rename, 0
    os.rename = function(source, destination)
      if destination == main then
        writes = writes + 1
        if writes == 2 then return nil, "session publish interrupted", 5 end
      end
      return rename(source, destination)
    end
  end
  loginWindow.OnShowAnimationEnd()
  assert(read(main) == before and read(backup) == other)
  menu.choose()
  if recovery then
    assert(not waiting and #userWarnings == 1 and beginHome == 0)
    assert(userWarnings[1] == "已读取备份，进度可能回退", "warn before any migration write")
    assert(read(main) == before and read(backup) == other and #queue == 1)
    loginWindow.ClickEnterGame()
    loginWindow.ClickEnterGame()
    assert(not waiting and not Net.IsConnect() and #queue == 1 and clock == 0)
    if case == "packed-backup-cancel" or case:match("retry$") then
      LoginMgr.StopGame()
      if case:match("retry$") then
        loginWindow.ClickEnterGame()
        if menu.get("save-manager") then menu.choose() end
        loginWindow.ClickEnterGame()
        if case == "packed-backup-cancel-retry" then LoginMgr.StopGame() end
      end
    end
    assert(read(main) == before and read(backup) == other)
    table.remove(queue, 1)()
    assert(clock == 2)
  end
  drain()
  assert(not waiting and #dispatches == 0 and #waiter.waitMsgTable == 0)
  if case == "packed-backup-cancel" or case == "packed-backup-cancel-retry" then
    assert(read(main) == before and read(backup) == other)
    assert(beginHome == 0 and not Net.IsConnect() and LoginMgr.canTouch and #userWarnings == 1)
  elseif case == "packed-newer" or case == "packed-broken" then
    assert(beginHome == 0 and not Net.IsConnect() and LoginMgr.canTouch)
    assert(read(main) == before and read(backup) == other)
    -- MuMu's login toast clips long prefixed messages at both ends.
    local message = case == "packed-newer" and "存档版本较高，请更新应用" or "存档和备份不可用，已保留原件"
    assert(menu.get("slot-error") and menu.get("slot-error").text == message, "missing version or damage reason")
  else
    if case == "packed-backup-session-failure" then
      assert(#userWarnings == 2 and userWarnings[2]:find("读写失败", 1, true))
      assert(beginHome == 0 and not Net.IsConnect() and LoginMgr.canTouch)
      local partial = Json.decode(read(main))
      assert(partial.session == 4 and partial.revision == 8)
      loginWindow.ClickEnterGame()
      menu.choose()
      drain()
      assert(not waiting and #waiter.waitMsgTable == 0)
    end
    assert(beginHome == 1 and ActorMgr.necessaryInfoSuccess)
    local saved = Json.decode(read(main))
    assert(saved.profile._store.schema == 1 and saved.profile.extra.id == 9007199254740993)
    assert(Json.isArray(saved.profile.items))
    assert(ActorData.GetLevel() == 3 and ActorData.GetCreateStamp() == 1796983346)
    assert(saved.revision == (case == "packed-restart" and 10 or 9))
    assert(saved.session == (case == "packed-restart" and 6 or 5))
    if recovery then
      assert(#userWarnings == (case == "packed-backup" and 1 or 2))
      assert(clock >= 2, "the loading screen covered the recovery warning")
    else
      assert(#userWarnings == 0)
    end
  end
elseif case == "cancel-bridge" then
  loginWindow.OnShowAnimationEnd()
  table.remove(queue, 1)()
  assert(#dispatches == 1 and dispatches[1] == "load")
  LoginMgr.StopGame()
  assert(session == 0 and #dispatches == 1 and beginHome == 0 and not waiting and not Net.IsConnect())
  loginWindow.ClickEnterGame()
  LoginMgr.StopGame()
  loginWindow.ClickEnterGame()
  loginWindow.ClickEnterGame()
  assert(#dispatches == 1 and session == 0, "the new attempt published before the old request completed")
  drain()
  assert(session == 1 and beginHome == 1 and not waiting and ActorData.GetUin() == 10001)
  assert(table.concat(dispatches, ",") == "load,load,save,beginSession", "manual retry did not run exactly once")
elseif inRecovery then
  loginWindow.OnShowAnimationEnd()
  assert(bootstrapOpens == 1, "original Unity recovery must start NativeActivity when its marker is missing or stale")
  assert(not io.open(requestPath, "rb"))
  if case == "recovery-cancel" then
    table.remove(queue, 1)()
    LoginMgr.StopGame()
    drain()
    assert(session == 0 and #dispatches == 0 and beginHome == 0 and not waiting)
    loginWindow.ClickEnterGame()
  end
  drain()
  assert(bootstrapOpens == 1)
  if case == "recovery-timeout" then
    assert(clock >= 120 and session == 0 and #dispatches == 0 and beginHome == 0 and not waiting and not Net.IsConnect())
    assert(read(bridgePath .. "diagnostics/lua.log"):find("BRIDGE_READY_TIMEOUT", 1, true))
  else
    assert(session == 1 and beginHome == 1 and not waiting and ActorData.GetUin() == 10001)
    assert(table.concat(dispatches, ",") == "load,save,beginSession")
  end
elseif failedLogin then
  loginWindow.OnShowAnimationEnd()
  drain()
  assert(didFault, "the startup response fault was not triggered")
  assert(beginHome == 0, "failed startup opened the home window")
  assert(not Net.IsConnect(), "failure left the connection active")
  assert(not Net.reconnectEnable and not Net.resendEnable, "failure left retries active")
  assert(next(activeUpdates) == nil, "failed startup left the heartbeat running")
  assert(not waiting and #waiter.waitMsgTable == 0, "failed startup left a waiter")
  assert(ActorMgr.loadProgressTable == nil and ActorMgr.msgCompleteCallBack == nil and not ActorMgr.necessaryInfoSuccess)
  assert(ActorData.GetUin() == nil and loginVisible and LoginMgr.canTouch and #userWarnings > 0)
  loginWindow.OnShowAnimationEnd()
  loginWindow.OnShowAnimationEnd()
  drain()
  assert(session == 1 and beginHome == 0, "the rebuilt window automatically retried the failed login")
  loginWindow.ClickEnterGame()
  drain()
  assert(session == 2 and beginHome == 1 and ActorMgr.necessaryInfoSuccess, "manual retry did not reach home")
  assert(Net.IsConnect() and activeUpdates[LoginMgr.HeartBeatCheckLoop])
  assert(not waiting and #waiter.waitMsgTable == 0 and ActorData.GetUin() == 10001)
elseif case == "navigation-conflict" or case == "navigation-invalid-schema" then
  local conflict = case == "navigation-conflict"
  loginWindow.OnShowAnimationEnd()
  drain()
  assert(beginHome == 0 and not Net.IsConnect() and not waiting and session == 0,
    "failed navigation migration must stop before login and session increment")
  assert(revision == 1 and Json.encode(stored) == preLoginProfile)
  assert(table.concat(dispatches, ",") == (conflict and "load,save" or "load"))
  assert(read(bridgePath .. "diagnostics/lua.log"):find(conflict and "REVISION_CONFLICT" or "INVALID_PROFILE", 1, true))
elseif case == "broken-storage" or case == "broken-seed" then
  local reason = "STORE_FAILURE"
  if case == "broken-storage" then
    storageError = reason
  else
    reason = "INVALID_CARD_CONFIG"
    stored.cards[1].cardId = -1
  end
  local calls = #dispatches
  loginWindow.OnShowAnimationEnd()
  drain()
  assert(beginHome == 0 and not Net.IsConnect() and not waiting)
  assert(#dispatches == calls + 1 and session == 0 and revision == 1 and #userWarnings > 0)
  assert(read(persistent .. "/StarfallStandalone/diagnostics/lua.log"):find(reason, 1, true))
else
  loginWindow.OnShowAnimationEnd()
  assert(beginHome == 0 and #queue > 0, "delivery must follow waiter registration")
  drain()
  assert(beginHome == 1 and ActorMgr.necessaryInfoSuccess)
  assert(next(PlotPlayData.finishedPlotList) == nil and next(SignData.signInAct) == nil)
  assert(AdventureData.GetSceneData(ProtoEnum.SCENE_TYPE.MAIN_LINE).currentStage == 50110101)
  assert(ActorData.GetUin() == 10001 and ActorData.GetName() == "单机玩家")
  assert(#waiter.waitMsgTable == 0 and not waiting)
  local card = assert(CardData.GetCardDataById(10000101))
  assert(card.uin == 10001 and card.level == 1 and card.cardUid > 0)
  assert(card.attributes[ProtoEnum.ATTR_ID.MAX_HP] > 0 and next(card.skill2Level))
  assert(card.power > 0, "configured starter power must be populated")
  assert(card.attributes[ProtoEnum.ATTR_ID.MAX_HP] == CardData.CalculatorCardAttr(card, {})[ProtoEnum.ATTR_ID.MAX_HP])
  assert(CardData.GetCardDataByUid(card.cardUid) == card and #CardData.GetSortCardList(ActorData.GetCardList()) > 0)
  CardMgr.InitData(card.cardId)
  assert(CardMgr.cardInfoData == card and CardMgr.CardGradeUpData and CardMgr.cardLevelUpCostData and CardMgr.cardQualityUpData)
  assert(CS.SDKManager.Instance.UseSDK == false and CS.xasset.Assets.Updatable == false)
  assert(bootstrapOpens == 0, "same-process readiness should skip the recovery URI")
  assert(session == (restart and 2 or 1))
  if navigation then
    checkOriginalNavigation()
    assert(ActorData.GetLevel() == (case == "navigation-higher" and 5 or 3))
    assert(type(MusicPlaybackData.GetPlaylist()) == "table" and type(MusicPlaybackData.GetFavorites()) == "table")
    local saves = case == "navigation-first" or case == "navigation-legacy"
    assert(table.concat(dispatches, ",") == (saves and "load,save,beginSession" or "load,beginSession"))
    if case == "navigation-first" then
      assert(seed.actor.level == 3, "new local accounts must start with the original navigation unlocked")
    elseif not restart then
      local expected = Json.decode(preLoginProfile)
      expected.actor.level = ActorData.GetLevel()
      assert(Json.encode(stored) == Json.encode(expected), "migration changed other profile data")
    end
  end
  if case == "refusal" then
    local errors = 0
    for _, name in ipairs({"ChangeNameReq", "NeverDeclaredReq"}) do
      Net.Send(name, {name = "Cannot persist"}, function() error("unexpected success") end, function(code)
        assert(code == ProtoEnum.RET_CODE.RC_NO_MSG_HANDLER)
        errors = errors + 1
      end)
      drain()
      assert(#waiter.waitMsgTable == 0 and not waiting)
      assert(stored.actor.name == "单机玩家" and ActorData.GetName() == "单机玩家")
    end
    assert(errors == 2 and #userWarnings >= 2)
  else
    local saved = Json.decode(read(responsePath))
    assert(saved.profile.actor.uin == ActorData.GetUin())
    assert(stored.actor.name == "单机玩家")
    assert(stored.actor.createStamp > 0 and stored.actor.createStamp == ActorData.GetCreateStamp())
    if restart then
      assert(stored.actor.createStamp == previousCreateStamp)
      assert(table.concat(dispatches, ",") == "load,beginSession")
    else
      saved.lastRequestId = lastRequestId
      write(fixtureState, Json.encode(saved))
    end
  end
end

print("RUNTIME_OK " .. case)
