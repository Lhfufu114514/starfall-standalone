local Bootstrap = {}
local clientVersion = "2.0.0"
local function refreshBoundary(timestamp)
  return ((timestamp + 10800) // 86400 + 1) * 86400 - 10800
end

local function integer(value, minimum)
  return math.type(value) == "integer" and value >= minimum
end

local function validCard(card, seen)
  if type(card) ~= "table" or not integer(card.cardUid, 1) or seen[card.cardUid]
      or not integer(card.cardId, 1) or not integer(card.level, 1) or not integer(card.grade, 0)
      or not integer(card.quality, 0) or not integer(card.exp, 0) then return false end
  seen[card.cardUid] = true
  return true
end

local function validProfile(profile, json)
  if math.type(profile.schema) ~= "integer" or profile.schema ~= 1
      or type(profile.actor) ~= "table" or type(profile.settings) ~= "string" then
    return false
  end
  local actor = profile.actor
  -- PackedStore passes the codec that decoded this document. The historical
  -- host bridge uses a separate Lua module instance with different metatables.
  if json then
    if not json.isObject(actor) or not json.isObject(actor.actorHead)
        or not integer(actor.exp, 0) or not integer(actor.createStamp, 0) then return false end
    for _, field in ipairs({"cards", "items", "badges", "teams", "storyList", "scenes"}) do
      if not json.isArray(profile[field]) then return false end
    end
    local seen = {}
    for _, card in ipairs(profile.cards) do
      if not validCard(card, seen) then return false end
    end
    for _, scene in ipairs(profile.scenes) do
      if not json.isObject(scene) or not integer(scene.sceneType, 1)
          or not integer(scene.currentStage, 0) or not integer(scene.currentChapter, 0) then return false end
    end
  end
  return math.type(actor.uin) == "integer" and actor.uin == 10001 and actor.openId == "standalone-local"
    and type(actor.name) == "string" and #actor.name > 0 and math.type(actor.createStamp) == "integer"
    and type(actor.actorHead) == "table" and math.type(actor.level) == "integer" and actor.level > 0
    and type(profile.cards) == "table" and #profile.cards > 0 and type(profile.items) == "table"
    and type(profile.badges) == "table" and type(profile.teams) == "table" and type(profile.storyList) == "table"
    and type(profile.scenes) == "table" and type(profile.scenes[1]) == "table"
    and profile.scenes[1].sceneType == ProtoEnum.SCENE_TYPE.MAIN_LINE
end
Bootstrap.validProfile = validProfile

function Bootstrap.migrateLegacy(profile, json)
  -- Empty Lua tables could be serialized as {} by the old writer. Only
  -- normalize known list fields, leaving maps and extension fields intact.
  if profile.schema == 1 then
    for _, name in ipairs({"items", "badges", "teams", "storyList"}) do
      if json.isObject(profile[name]) and next(profile[name]) == nil then
        profile[name] = json.array()
      end
    end
  end
  return true
end

local function navigationStartLevel()
  local level = 1
  for _, name in ipairs({"JUMP_HOME", "JUMP_DETAIL", "JUMP_BACK"}) do
    local id = FEATURE_ENUM[name]
    local feature = id and TableData.GetConfig(id, "BaseFeature", true)
    if not feature or math.type(feature.level) ~= "integer" or feature.level < 1
        or feature.stageId or feature.quality then
      return nil
    end
    level = math.max(level, feature.level)
  end
  return level
end

local function makeCards(profile)
  local cards, fashions, seen = {}, {}, {}
  local attributeConfig = TableData.GetTable("BaseAttribute")
  for index, initial in ipairs(profile.cards) do
    assert(validCard(initial, seen), "invalid card seed")
    local config = assert(TableData.GetConfig(initial.cardId, "BaseCard", true), "missing card config")
    local face = config.fashion_id
    assert(TableData.GetConfig(face, "BaseFashion", true), "missing default fashion")
    local card = {
      cardUid = initial.cardUid, uin = profile.actor.uin, cardId = initial.cardId,
      level = initial.level, grade = initial.grade, quality = initial.quality, exp = initial.exp,
      fashionId = face, ownFashionIds = {[face] = profile.actor.createStamp},
      gradeUpSkills = {}, wearBadgeUids = {}, badgeSuitIds = {}, badgeAttributes = {}, badgeId2Levels = {},
      focus = initial.focus == true, handBookReward = false,
    }
    card.skill2Level = CardData.GetCardSkillFromConfig(card.cardId, card.quality, card.grade)
    card.attributes = CardData.CalculatorCardAttr(card, {})
    assert(card.attributes[ProtoEnum.ATTR_ID.MAX_HP] > 0, "invalid configured card attributes")
    local total = 0
    for id, value in pairs(card.attributes) do
      total = total + value * attributeConfig[id].power
    end
    card.power = math.floor(total / 10000)
    fashions[face] = profile.actor.createStamp
    cards[index] = card
  end
  return cards, fashions
end

local function buildReplies(profile, cards, fashions, dayBoundary, sharedClock)
  dayBoundary = dayBoundary or refreshBoundary
  local function currentTime()
    return sharedClock and sharedClock:now() or os.time()
  end
  local actor = profile.actor
  local replies = {
    EnterGameReq = function()
      return {actorExist = true, actor = actor, sysStamp = currentTime(), svrVersion = clientVersion,
        settings = profile.settings, openSvrTime = actor.createStamp}
    end,
    GetActorInfoReq = function() return {actor = actor} end,
    GetItemsReq = function() return {items = profile.items, syncKey = 1} end,
    GetAllCardsReq = function() return {cardList = cards, syncKey = 1} end,
    GetAllBadgesReq = function() return {badges = profile.badges, syncKey = 1} end,
    GetCardAllTeamReq = function() return {teams = profile.teams} end,
    GetStoryListReq = function() return {storyList = profile.storyList, staredSoundLst = {}, soundPlaylist = {}} end,
    GetSceneInfoReq = function(request)
      local scenes, wanted = {}, {}
      for _, kind in ipairs(request.sceneTypes or {}) do wanted[kind] = true end
      for _, scene in ipairs(profile.scenes) do
        if wanted[scene.sceneType] then scenes[#scenes + 1] = scene end
      end
      return {sceneInfos = scenes}
    end,
    CheckFeatureOpenReq = function(request)
      -- The initial local state has no stage completions. The normal client
      -- still opens features whose requirements depend only on local level.
      return {featureIds = request.featureIds or {}, openFeatureIds = {}}
    end,
    HeartBeatReq = function()
      local now = currentTime()
      return {maxResId = 0, sysStamp = now, resVersion = 415, debug = false,
      loginDays = actor.loginDays, nextRreshDaySec = dayBoundary(now)}
    end,
    GetAllCardFashionReq = function() return {ownFashions = fashions} end,
    GetSelfDetailInfoReq = function()
      return {currentStage = profile.scenes[1].currentStage, winCount = 0, killMobCount = 0,
        hideResource = false, totalCardCount = #cards, displayCards = {cards[1].cardId},
        inGuild = false, guildName = "", city = ""}
    end,
    GetWorldBossAllInfoReq = function()
      return {schedule = {state = ProtoEnum.WorldBossState.WBS_NONE}}
    end,
  }

  -- These are empty local collections as consumed by the original home UI.
  -- Each response is explicitly associated with a read operation.
  local emptyReads = {
    GetGuideProgressReq = {finishedGuides = {}},
    GetCardClickedStoryEventsReq = {infos = {}},
    GetAllFinishedPlotsReq = {plotIdLst = {}},
    GetCommonTaskInfoReq = {taskList = {}, dailyRewards = {}, totalRewards = {}, refreshStamp = 0},
    GetSupplyInfoReq = {rewarded = {}},
    GetActivityAllReq = {signInAct = {}, stageAct = {}, searchAct = {}, turnAct = {}, dropAct = {}},
    GetStoryMonsterListReq = {storyMonsterIds = {}, clickedStoryEventId = {}},
    GetSealWearInfoReq = {wearInfos = {}},
    GetCarnivalInfoReq = {stageList = {}, rewardTragets = {}, closedStamp = 0, refreshStamp = 0},
    GetPlantInfoReq = {plantList = {}, refreshStamp = 0},
    GetGachaInfoReq = {openList = {}, poolList = {}, dailyGachaCount = {}, totalGachaCount = {}, dailyFreeCount = {}},
    GetGiftInfoReq = {gifts = {}, canRewards = {}},
    GetAgreementInfoReq = {curDay = 0, datas = {}},
    GetOperateRecordReq = {records = {}},
    GetFriendsReq = {relations = {}, targetInfos = {}},
    GetChannelNewestMessageReq = {msgList = {}, senderInfos = {}, mutedChannels = {}, unReadTargetUinLst = {}, unionUnRead = false},
    GetBattlePassInfoReq = {info = {}},
    PurchaseGetReq = {limitRecord = {}, monthCardDay = {}, monthCardReward = {}, isBought = false},
    GetTaskRefreshStampReq = {refreshStamp = {}},
    GetAllMailsReq = {mails = {}},
    GetAllNoticesReq = {normals = {}, drafts = {}},
  }
  for name, response in pairs(emptyReads) do
    replies[name] = function() return response end
  end
  return replies
end

-- Rebind reads to the latest snapshot. Writes always inspect the fresh draft,
-- including when two requests were queued before the first one committed.
function Bootstrap.bind(replies, snapshot, json, modules, shared)
  -- T04: period keys are settled inside the same transaction (and revision)
  -- that persists the change that crossed them, so recording the calendar
  -- costs no extra write and a rollback can never mint a second reset.
  local clock = shared and shared.clock
  local Calendar = shared and shared.clockModule
  local function write(name, apply, after)
    replies[name] = function(request, context)
      if not context.session or not integer(context.sequence, 0) then return nil, "SESSION_CLOSED" end
      local key = table.concat({name, snapshot.session, context.sequence}, ":")
      local saved, reason = context.session:transact(key, request, function(draft, allocate)
        local result, code = apply(draft, request, context.session, allocate)
        if result and shared then
          -- One reading per settlement: the period keys and the energy state
          -- must agree on which instant it is, even right at the 05:00 boundary.
          local now = clock and clock:now() or os.time()
          if Calendar and clock then
            local events, failure = Calendar.settle(draft, clock, now)
            if not events then return nil, failure end
          end
          local settled, failure = shared.energy.settle(draft, shared, allocate, now)
          if not settled then return nil, failure end
        end
        return result, code
      end)
      if not saved then return nil, reason end
      return saved.receipt.result, nil, after and function() after(saved.profile, request) end, saved
    end
  end
  for _, module in ipairs(modules) do module.bind(replies, snapshot.profile, write, json, shared) end
end

function Bootstrap.install(store, trace, menu, json, modules, shared)
  local net, pb = require("Net"), require("pb")
  if net.standalone then return end
  -- Build 23 names both sides CheckItemEnoughReq in the generated lookup
  -- tables. Restore the schema's response name for the offline dispatcher.
  if shared and rawget(Proto.MsgNameByID, 1307) == "CheckItemEnoughReq"
      and rawget(Proto.MsgNameByID, 101307) == "CheckItemEnoughReq" then
    Proto.MsgIdByName.CheckItemEnoughReq = 1307
    Proto.MsgIdByName.CheckItemEnoughRsp = 101307
    Proto.MsgNameByID[101307] = "CheckItemEnoughRsp"
    Proto.MsgName.CheckItemEnoughRsp = "CheckItemEnoughRsp"
  end
  local loginWindow = require("LoginWindow")
  local waiter = require("MsgWaiter")
  local codes = ProtoEnum.RET_CODE
  local replies, generation, starting, skipAutoLogin = nil, 0, false, false
  local loginWorker, retryGeneration, pendingSlot, projectedRevision
  local tick, due, purchaseDay
  -- T04: every day boundary in this runtime comes from the same calendar.
  local clock = shared and shared.clock
  local function dayBoundary(timestamp)
    if clock then return clock:nextBoundary("day", timestamp) end
    return refreshBoundary(timestamp)
  end

  local function warn(reason)
    trace(reason)
    FloatTipsUtil.ShowWarnTips("单机版暂不可用：" .. reason)
  end

  local function discardAttempt()
    if tick then UpdateManager.RemoveUpdateHandler(tick) end
    due, purchaseDay = nil, nil
    generation = generation + 1
    replies, projectedRevision, starting = nil, nil, false
    retryGeneration = nil
    net.isConnect = false
    if menu then
      menu:close()
      menu.slots:close()
    end
  end

  local function abortStartup(reason)
    skipAutoLogin = true
    discardAttempt()
    ActorMgr.loadProgressTable, ActorMgr.msgCompleteCallBack = nil, nil
    ActorMgr.necessaryInfoSuccess = false
    net.reconnectEnable, net.resendEnable = false, false
    net.isReconnect, net.isReconnectOk = false, false
    UpdateManager.RemoveUpdateHandler(LoginMgr.HeartBeatCheckLoop)
    waiter.Destroy()
    local reopened, failure = xpcall(LoginMgr.ReturnToLogin, debug.traceback, true)
    net.reconnectEnable = false
    if not reopened then
      trace("return-to-login-error " .. tostring(failure))
      if not UIMgr:IsWindowOpen(WinResConfig.LoginWindow.name) then
        OpenWindow(WinResConfig.LoginWindow.name, nil, true, true)
      end
    end
    LoginMgr.canTouch = true
    warn(reason)
  end

  local function dispatch(responseId, responseName, envelope, current)
    local finish = starting and ActorMgr.msgCompleteCallBack
    local ready = false
    local function captureReady() ready = true end
    -- The original waiter releases the callback before the last consumer runs.
    -- Commit the original home transition only after dispatch returns intact.
    if finish then ActorMgr.msgCompleteCallBack = captureReady end
    local delivered, failure = xpcall(net.LuaMsgDispatcher, debug.traceback, responseId, envelope)
    if current ~= generation then return end
    if ActorMgr.msgCompleteCallBack == captureReady then ActorMgr.msgCompleteCallBack = finish end
    if delivered and ready then
      delivered, failure = xpcall(finish, debug.traceback)
      if current ~= generation then return end
    end
    if not delivered then
      trace("dispatch-error " .. responseName .. " " .. tostring(failure))
      local reason = responseName .. " (客户端处理失败)"
      if starting then abortStartup(reason) else warn(reason) end
    elseif ready then
      starting = false
      if tick then UpdateManager.AddUpdateHandler(tick) end
      trace("home-initialized")
    end
  end

  local function refuse(name, id, sequence, code, reason, fallback)
    local onError = fallback
    if id then
      local already, _, registered = waiter.ReceiveMsg(id, sequence, code)
      if already then return end
      onError = registered or fallback
    end
    warn(tostring(name) .. " (" .. reason .. ")")
    if onError then onError(code) end
  end

  -- Unsolicited responses (item sync after a commit) travel the same dispatcher
  -- the online server's replies use. The client keeps its own item cache, so a
  -- commit that only changes the save would stay invisible until relogin.
  local function push(name, payload)
    local current = generation
    local responseId = rawget(Proto.MsgIdByName, name)
    if not responseId or rawget(Proto.MsgNameByID, responseId) ~= name then
      trace("push-unknown " .. tostring(name))
      return
    end
    local ok, envelope = pcall(function()
      local body = pb.encode(name, payload)
      assert(type(body) == "string", "protobuf push encoding failed")
      local packet = pb.encode("Msg", {head = {cmd = responseId, sequence = net.msgSequence,
        retCode = codes.RC_OK, resend = false}, body = body})
      assert(type(packet) == "string", "protobuf envelope encoding failed")
      return packet
    end)
    if not ok then
      trace("push-encode-error " .. tostring(name))
      return
    end
    net.msgSequence = net.msgSequence + 1
    dispatch(responseId, name, envelope, current)
  end
  local function project(snapshot, cards, fashions)
    if not cards then cards, fashions = makeCards(snapshot.profile) end
    replies = buildReplies(snapshot.profile, cards, fashions, dayBoundary, clock)
    if modules then Bootstrap.bind(replies, snapshot, json, modules, shared) end
    if shared then
      due = shared.energy.deadline(snapshot.profile, shared.clock)
      purchaseDay = snapshot.profile.actor.energy.buyDay
    end
    projectedRevision = snapshot.revision
  end

  local function prepare(draft, allocate)
    -- Login and the timer share this settlement. It advances the period keys
    -- with the same instant the energy state sees, inside the session's
    -- existing commit, so the first home screen and every cross-day tick keep
    -- the calendar current without waiting for a purchase.
    local now = clock and clock:now() or os.time()
    if shared.clockModule and clock then
      local events, failure = shared.clockModule.settle(draft, clock, now)
      if not events then return nil, failure end
    end
    return shared.energy.settle(draft, shared, allocate, now)
  end

  -- The original purchase and exchange handlers read ActorData immediately.
  -- Send the committed item changes before delivering either success response.
  local function publish(saved)
    project(saved)
    local change = shared.items.delta(ActorData.GetItems(), saved.profile.items)
    if change then
      change.cliReq = false
      change.lastSyncKey = ActorData.GetItemSyncKey()
      shared.syncKey = saved.revision
      change.syncKey = shared.syncKey
      push("SyncItemsRsp", change)
    end
  end

  local function advance(session)
    local now = shared.clock:now()
    if not due or now < due then return true end
    local oldDay = purchaseDay
    local saved, reason = session:transact(nil, {kind="recovery", deadline=due}, prepare)
    if not saved then return nil, reason end
    publish(saved)
    if session:isCurrent() and EnergyData and EnergyData.info and WinResConfig.EnergyWindow
        and UIMgr:IsWindowOpen(WinResConfig.EnergyWindow.name) then
      push("GetEnergyRecoverInfoRsp", replies.GetEnergyRecoverInfoReq())
      -- UPDATE_TIME only redraws timers. Redraw today's purchase counter
      -- after a day change even when a full balance produced no item delta.
      if oldDay ~= purchaseDay then
        UIMgr:SendWindowMessage(WinResConfig.EnergyWindow.name, WindowMsgEnum.Common.E_MSG_ITEM_CHANGE)
      end
    end
    return true
  end

  if shared then
    local lastCheck
    tick = function()
      if starting or not due or not menu.slots.session then return end
      local now = shared.clock:now()
      if now == lastCheck then return end
      lastCheck = now
      if now < due then return end
      local ok, saved, failure = pcall(advance, menu.slots.session)
      if not ok or not saved then trace("recovery-error " .. tostring(failure or saved)) end
    end
  end

  local storageMessages = {
    STORAGE_NEWER_VERSION = "存档版本较高，请更新应用",
    STORAGE_MIGRATION_FAILED = "存档升级失败，已保留原件",
    STORAGE_INVALID_PROFILE = "存档和备份不可用，已保留原件",
    STORAGE_ERROR = "存档读写失败，请检查可用空间",
    REVISION_CONFLICT = "存档已更新，请重新进入",
    COUNTER_EXHAUSTED = "存档计数已达上限，无法保存",
    INVALID_MEMBER = "请检查当前存档的成员和已解锁内容",
    INVALID_TEAM = "请检查编队名称和成员",
    INVALID_FORMATION = "请检查当前关卡的站位、队长和总攻顺序",
    INVALID_ITEM = "物品不可用",
    ITEM_NOT_EXIST = "物品不存在",
    ITEM_NOT_ENOUGH = "物品数量不足",
    ENERGY_EXCHANGE_UNAVAILABLE = "该物品不能兑换理性",
    INVALID_ENERGY_EXCHANGE = "兑换数量不正确",
    INVALID_TIMES_TYPE = "购买类型不支持",
    INVALID_BUY_TIMES = "购买次数超出范围",
    INVALID_BUY_CONFIG = "购买配置缺失",
    ITEM_UID_EXHAUSTED = "物品编号已达上限",
    ITEM_OVERFLOW = "物品数量超出上限",
    ENERGY_OVERFLOW = "补充后将超出理性存储上限",
  }

  local function localSend(name, request, onResponse, onError, sequence, resend)
    local current = generation
    local session = menu and menu.slots.session
    local function active()
      return current == generation and (not menu or session == menu.slots.session)
    end
    local command = rawget(Proto.MsgIdByName, name)
    local responseName = command and rawget(Proto.MsgNameByID, command + 100000)
    local responseId = responseName and command + 100000
    if sequence == nil then
      sequence = net.msgSequence
      net.msgSequence = sequence + 1
    end
    if responseName and name ~= "HeartBeatReq" and name ~= "ClientAbnormalReportReq" then
      MsgWaiter(responseName, name, function()
        if not active() then return end
        localSend(name, request, onResponse, onError, sequence, true)
      end, sequence, onResponse, onError)
    end
    LeanTween.delayedCall(0.001, function()
      if not active() then return end
      if not (responseName and replies and replies[name]) then
        refuse(name, responseId, sequence, codes.RC_NO_MSG_HANDLER, "当前版本未实现此功能", onError)
        return
      end
      local ok, envelope, rejection, after, committed = pcall(function()
        -- Resolve at delivery time. An earlier request in this queue may have
        -- committed after both requests were registered with MsgWaiter.
        if session and projectedRevision ~= session:revision() then
          local latest, reason = session:read()
          if not latest then return nil, reason end
          project(latest)
        end
        if shared and not starting then
          local settled, reason = advance(session)
          if not settled then return nil, reason end
          if not active() then return nil, "SESSION_CLOSED" end
        end
        local result, reason, complete, saved = replies[name](request or {}, {
          session = session, sequence = sequence, resend = resend,
        })
        if result == nil then return nil, reason end
        local body = pb.encode(responseName, result)
        assert(type(body) == "string", "protobuf response encoding failed")
        local packet = pb.encode("Msg", {head = {cmd = responseId, sequence = sequence,
          retCode = codes.RC_OK, resend = resend}, body = body})
        assert(type(packet) == "string", "protobuf envelope encoding failed")
        return packet, nil, complete, saved
      end)
      if not active() then return end
      if ok and not envelope then
        trace("request-rejected " .. name .. " " .. tostring(rejection))
        local message = storageMessages[rejection] or "操作未完成，请重试"
        if starting then abortStartup(message)
        else refuse(name, responseId, sequence, codes.RC_INTERNAL_DATA_ERROR, message, onError) end
        return
      end
      if not ok then
        trace("encode-error " .. responseName)
        if starting then
          abortStartup(responseName .. " (本地数据格式错误)")
        else
          refuse(name, responseId, sequence, codes.RC_PB_ERROR, "本地数据格式错误", onError)
        end
        return
      end
      if shared and committed and not pcall(publish, committed) then
        trace("refresh-error " .. name)
        refuse(name, responseId, sequence, codes.RC_INTERNAL_DATA_ERROR, "存档已提交，请重新进入刷新", onError)
        return
      end
      if not active() then return end
      dispatch(responseId, responseName, envelope, current)
      if after and active() and not pcall(after) then trace("refresh-error " .. name) end
    end)
  end

  local function failLogin(reason)
    skipAutoLogin = true
    waiter.HideWaitingWindow()
    LoginMgr.canTouch = true
    if menu then menu.slots:close() end
    if storageMessages[reason] then
      trace(reason)
      FloatTipsUtil.ShowWarnTips(storageMessages[reason])
    else
      warn(reason)
    end
  end

  local function beginLogin(current)
    local snapshot, failure = store:load(function() return current == generation end)
    if current ~= generation then return end
    if not snapshot then return failLogin(failure) end
    if not validProfile(snapshot.profile) then return failLogin("INVALID_PROFILE") end
    local recovered = snapshot.recovered
    local actor = snapshot.profile.actor
    local firstLogin = actor.createStamp == 0
    -- Direct entry skips the tutorial that ordinarily unlocks the navigation bar.
    local startLevel = navigationStartLevel()
    if not startLevel then return failLogin("INVALID_NAVIGATION_CONFIG") end
    local needsNavigationMigration = actor.level < startLevel
    if needsNavigationMigration then
      actor.level = startLevel
    end
    if firstLogin then
      actor.createStamp = clock and clock:now() or os.time()
    end
    local configured, cards, fashions = pcall(makeCards, snapshot.profile)
    if not configured then
      trace("card-config-error " .. tostring(cards))
      return failLogin("INVALID_CARD_CONFIG")
    end
    if recovered then
      -- A navigation migration may repair the main file before beginSession.
      -- Warn first, so cancellation leaves both files intact and a subsequent
      -- write failure cannot silently hide the rollback from the next login.
      waiter.HideWaitingWindow()
      FloatTipsUtil.ShowWarnTips("已读取备份，进度可能回退")
      trace("storage-backup-loaded")
      coroutine.yield(2)
      if current ~= generation then return end
      waiter.ShowWaitingWindow()
    end
    if firstLogin or needsNavigationMigration then
      local expectedRevision = snapshot.revision
      snapshot, failure = store:save(snapshot.profile, expectedRevision)
      if current ~= generation then return end
      if not snapshot then return failLogin(failure) end
      if snapshot.revision ~= expectedRevision + 1 then return failLogin("REVISION_CONFLICT") end
    end
    local previousRevision = snapshot.revision
    if menu then
      if shared then shared.syncKey = 1 end
      snapshot, failure = menu.slots:beginSession(previousRevision, clock and clock:now() or os.time(), shared and prepare)
    else
      snapshot, failure = store:beginSession(previousRevision)
    end
    if current ~= generation then return end
    if not snapshot then return failLogin(failure) end
    if snapshot.revision ~= previousRevision + 1 then return failLogin("REVISION_CONFLICT") end
    if not validProfile(snapshot.profile) then return failLogin("INVALID_PROFILE") end
    if recovered then trace("storage-recovered") end
    project(snapshot, cards, fashions)
    starting = true
    net.reconnectEnable = true
    trace("local-session " .. tostring(snapshot.session) .. (menu and (" slot=" .. menu.slots.active) or ""))
    local timestamp = clock and clock:now() or os.time()
    LoginData.ClearData()
    LoginData.SetSeverTime(timestamp)
    LoginData.SetSeverVersion(clientVersion)
    LoginData.SetTimeScale(1)
    LoginData.SetRefreshDaySec(dayBoundary(timestamp))
    LoginData.SaveTimezoneOffset(0)
    LoginData.SaveLoginData({openId = snapshot.profile.actor.openId, token = "standalone-session"})
    GuideMgr.jumpNewHand = true
    LoginMgr.InitLoginStatus()
    waiter.HideWaitingWindow()
    local connected, connectFailure = xpcall(net.OnConnected, debug.traceback)
    if not connected then
      trace("connect-error " .. tostring(connectFailure))
      abortStartup("本地登录初始化失败")
    end
  end

  local function startLogin(manual)
    if net.IsConnect() then return end
    if menu and not menu.slots.active then return menu:show() end
    if loginWorker then
      if manual == true and loginWorker.generation ~= generation then retryGeneration = generation end
      return
    end
    skipAutoLogin = false
    waiter.ShowWaitingWindow()
    local current = generation
    local worker = coroutine.create(function() beginLogin(current) end)
    local active = {thread = worker, generation = current}
    loginWorker = active
    local function advance()
      if loginWorker ~= active then return end
      local ok, delay = coroutine.resume(active.thread)
      if ok and coroutine.status(active.thread) ~= "dead" then
        LeanTween.delayedCall(delay, advance):setIgnoreTimeScale(true)
        return
      end
      loginWorker = nil
      if not ok then
        trace("login-worker-error " .. debug.traceback(active.thread, tostring(delay)))
        if current == generation then
          if starting then abortStartup("本地登录初始化失败") else failLogin("本地档案读取失败") end
        end
      end
      local shouldRetry = retryGeneration == generation
      retryGeneration = nil
      if shouldRetry then startLogin(true) end
    end
    advance()
  end

  local function manualLogin()
    if menu then
      if not net.IsConnect() and (not loginWorker or loginWorker.generation ~= generation) then
        menu:show()
      end
    else
      startLogin(true)
    end
  end

  local function enterSlot(id)
    local selected, reason = menu.slots:open(id)
    if not selected then
      failLogin(reason)
      return menu:show(reason)
    end
    store = selected
    startLogin(true)
  end

  if menu then
    menu:bind(function(id)
      if net.IsConnect() then
        -- Tear down the old consumers and pending replies before another
        -- store is allowed to provide the next login snapshot.
        pendingSlot = id
        LoginData.ClearData()
        LoginMgr.ReturnToLogin(true)
      elseif id then
        enterSlot(id)
      end
    end)
  end

  local transitionIn = UIUtil.ChangeLoginScreenEffectIn
  function UIUtil.ChangeLoginScreenEffectIn(callback, ...)
    if not starting or not callback then return transitionIn(callback, ...) end
    local current = generation
    return transitionIn(function(...)
      if current ~= generation then return end
      local ok, failure = xpcall(callback, debug.traceback, ...)
      if not ok then
        trace("login-transition-error " .. tostring(failure))
        abortStartup("本地登录画面初始化失败")
      end
    end, ...)
  end

  local originalClose = net.Close
  function net.Close(...)
    discardAttempt()
    return originalClose(...)
  end
  net.standalone = true
  net.Send = localSend
  net.Connect = startLogin
  LoginMgr.ConnectLoginServer = startLogin
  LoginMgr.ConnectSDKAuth = startLogin
  LoginMgr.GetLandNotice = function() warn("单机版无在线公告") end
  LoginMgr.Register = function() warn("单机版已内置本地账号") end
  LoginMgr.OpenBugReport = function() warn("单机版无在线反馈服务") end
  LoginMgr.OpenUserCenter = function() warn("单机版无在线用户中心") end
  loginWindow.UpdateLogin = manualLogin
  loginWindow.ClickEnterGame = manualLogin
  loginWindow.OnShowAnimationEnd = function()
    LoginMgr.canTouch = true
    if menu then
      local requested = pendingSlot
      pendingSlot = nil
      if requested then enterSlot(requested) else manualLogin() end
    elseif not skipAutoLogin then
      startLogin()
    end
  end
  trace("installed")
end

return Bootstrap
