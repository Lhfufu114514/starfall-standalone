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

-- The wallet reads these rows on every item operation, so a malformed stack has
-- to stop the login instead of surfacing as a silent overflow later.
local function validItem(item, seen)
  if type(item) ~= "table" or not integer(item.itemUid, 1) or seen[item.itemUid]
      or not integer(item.itemId, 1) or item.itemId > 2147483647
      or not integer(item.count, 1) or not integer(item.expireStamp, 0)
      or item.expireStamp > 4294967295 then return false end
  if item.uin ~= nil and not integer(item.uin, 1) then return false end
  seen[item.itemUid] = true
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
    local seenItems = {}
    for _, item in ipairs(profile.items) do
      if not validItem(item, seenItems) then return false end
    end
    for _, scene in ipairs(profile.scenes) do
      if not json.isObject(scene) or not integer(scene.sceneType, 1)
          or not integer(scene.currentStage, 0) or not integer(scene.currentChapter, 0) then return false end
    end
  end
  -- Energy state is optional so profiles written before T22 still load, but a
  -- present state must be well formed or the save is rejected instead of
  -- feeding the client negative or fractional numbers.
  if actor.energy ~= nil then
    local energy = actor.energy
    if type(energy) ~= "table" then return false end
    if json and not json.isObject(energy) then return false end
    for _, field in ipairs({"curEnergy", "energyRecoverLimit", "curBuyTimes", "maxBuyTimes",
        "nextRecoverStamp", "recoverDoneStamp"}) do
      if not integer(energy[field], 0) then return false end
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
      focus = false, handBookReward = false,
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

-- Sorted, named cost rows: the same request must encode to the same string so
-- a resent consume hits its stored receipt instead of paying twice.
local function costParams(list)
  local rows = {}
  for _, cost in ipairs(list or {}) do
    if type(cost) == "table" then
      rows[#rows + 1] = {itemId = cost.itemId or cost[2] or 0, count = cost.count or cost[3] or 0}
    end
  end
  table.sort(rows, function(left, right)
    if left.itemId ~= right.itemId then return left.itemId < right.itemId end
    return left.count < right.count
  end)
  return rows
end

-- Keeps the table identity captured by the reply closures while adopting the
-- committed draft, so every later read sees the transaction result.
local function adopt(target, source)
  for key in pairs(target) do
    if source[key] == nil then target[key] = nil end
  end
  for key, value in pairs(source) do target[key] = value end
end

local function buildReplies(profile, cards, fashions, ops)
  local actor = profile.actor
  -- T22: one energy model per session, capped by the same level table the
  -- original client reads (BasePlayerLevelUp.max_energy).
  local function openEnergy(model, owner)
    if ops == nil then return nil, "READ_ONLY" end
    model = model or ops.energy
    if not model or not ops.energyConfig then return nil, "READ_ONLY" end
    local config, failure = ops.energyConfig(owner or actor)
    if not config then return nil, failure or "ENERGY_INVALID_CONFIG" end
    return model.new(owner or actor, config, os.time)
  end
  local replies = {
    EnterGameReq = function()
      return {actorExist = true, actor = actor, sysStamp = os.time(), svrVersion = clientVersion,
        settings = profile.settings, openSvrTime = actor.createStamp}
    end,
    GetActorInfoReq = function() return {actor = actor} end,
    GetItemsReq = function() return {items = profile.items, syncKey = 1} end,
    -- Answers the client-side affordability check without touching the wallet.
    CheckItemEnoughReq = function(request)
      if not (ops and ops.wallet) then return nil, "READ_ONLY" end
      local wallet, failure = ops.wallet.new(profile.items, nil)
      if not wallet then return nil, failure end
      return {enough = wallet:enough(request.items or {})}
    end,
    -- The only consumer of the wallet so far, and the reference path for the
    -- later shop, gacha and energy operations: validate, deduct, commit, and
    -- answer with an empty body exactly like the original server does.
    ConsumeItemReq = function(request, context)
      if not (ops and ops.wallet and ops.transact) then return nil, "READ_ONLY" end
      local wanted = costParams(request.items)
      local saved, failure = ops.transact(ops.key("consume", context), {items = wanted},
        function(draft, allocate)
          local wallet, reason = ops.wallet.new(draft.items, allocate)
          if not wallet then return nil, reason end
          local paid, refused = wallet:deduct(wanted)
          if not paid then return nil, refused end
          local written, why = wallet:commit(draft, actor.uin)
          if not written then return nil, why end
          return {items = paid}
        end)
      if not saved then return nil, failure end
      adopt(profile, saved.profile)
      return {}
    end,
    -- T22: the answer is the wrapper message, not the bare info record.
    GetEnergyRecoverInfoReq = function()
      local model, failure = openEnergy()
      if not model then return nil, failure end
      model:ensure(os.time())
      return {info = model:state(os.time())}
    end,
    -- T22: ExchangeEnergyReq names item uids, so the wallet turns them into
    -- item ids and the configured rate turns them into energy in the same
    -- transaction; a refused wallet leaves the energy untouched.
    ExchangeEnergyReq = function(request, context)
      if not (ops and ops.energy and ops.wallet and ops.transact) then return nil, "READ_ONLY" end
      local entries = {}
      for uid, count in pairs(request.items or {}) do
        entries[#entries + 1] = {itemUid = tonumber(uid) or uid, count = count}
      end
      if #entries == 0 then return {} end
      table.sort(entries, function(left, right) return tostring(left.itemUid) < tostring(right.itemUid) end)
      local saved, failure = ops.transact(ops.key("exchange-energy", context), {items = entries},
        function(draft, allocate)
          local wallet, reason = ops.wallet.new(draft.items, allocate)
          if not wallet then return nil, reason end
          local model, modelFailure = openEnergy(ops.energy, draft.actor)
          if not model then return nil, modelFailure end
          local done, refused = model:recharge(entries, wallet)
          if not done then return nil, refused end
          local written, why = wallet:commit(draft, draft.actor.uin)
          if not written then return nil, why end
          return {energy = model:state(os.time())}
        end)
      if not saved then return nil, failure end
      adopt(profile, saved.profile)
      return {}
    end,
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
      local now = os.time()
      return {maxResId = 0, sysStamp = now, resVersion = 415, debug = false,
        loginDays = actor.loginDays, nextRreshDaySec = refreshBoundary(now)}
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

function Bootstrap.install(store, trace, menu, Wallet, Energy)
  local net, pb = require("Net"), require("pb")
  if net.standalone then return end
  local loginWindow = require("LoginWindow")
  local waiter = require("MsgWaiter")
  local codes = ProtoEnum.RET_CODE
  local replies, generation, starting, skipAutoLogin = nil, 0, false, false
  local loginWorker, retryGeneration, pendingSlot
  local revision, sessionId

  -- Wallet refusals speak the original return codes, so the client's own
  -- "not enough" toast keeps working instead of showing a generic failure.
  local walletFailures = {
    ITEM_NOT_ENOUGH = "RC_ITEM_NOT_ENOUGH",
    ITEM_OVERFLOW = "RC_ITEM_COUNT_MAX",
    UID_EXHAUSTED = "RC_ID_EXHAUSTED",
    INVALID_ITEMS = "RC_INTERNAL_DATA_ERROR",
    DUPLICATE_ITEM_UID = "RC_INTERNAL_DATA_ERROR",
    INVALID_ITEM = "RC_PARAM_ERROR",
    INVALID_ITEM_ID = "RC_PARAM_ERROR",
    INVALID_ITEM_UID = "RC_PARAM_ERROR",
    INVALID_ITEM_COUNT = "RC_PARAM_ERROR",
    INVALID_ITEM_EXPIRY = "RC_PARAM_ERROR",
    INVALID_ITEM_UIN = "RC_PARAM_ERROR",
    READ_ONLY = "RC_INTERNAL_DATA_ERROR",
    ENERGY_NOT_ENOUGH = "RC_ITEM_NOT_ENOUGH",
    ENERGY_ALREADY_FULL = "RC_ITEM_COUNT_MAX",
    ENERGY_INVALID_COUNT = "RC_PARAM_ERROR",
    ENERGY_INVALID_CONFIG = "RC_INTERNAL_DATA_ERROR",
    ENERGY_BUY_UNAVAILABLE = "RC_INTERNAL_DATA_ERROR",
    ENERGY_BUY_LIMIT = "RC_PARAM_ERROR",
    ENERGY_CHARGE_FAILED = "RC_INTERNAL_DATA_ERROR",
    ENERGY_EXCHANGE_UNAVAILABLE = "RC_PARAM_ERROR",
  }
  local walletMessages = {
    ITEM_NOT_ENOUGH = "物品数量不足",
    ITEM_OVERFLOW = "物品数量已达上限",
    UID_EXHAUSTED = "存档计数已达上限",
    ENERGY_NOT_ENOUGH = "体力不足",
    ENERGY_ALREADY_FULL = "体力已满",
    ENERGY_INVALID_COUNT = "体力数值不合法",
    ENERGY_INVALID_CONFIG = "本地体力配置不可用",
    ENERGY_BUY_UNAVAILABLE = "本地体力购买暂不可用",
    ENERGY_BUY_LIMIT = "体力购买次数已达上限",
    ENERGY_EXCHANGE_UNAVAILABLE = "该物品不能兑换体力",
  }

  -- T22 configuration. The cap is read from the level table the original
  -- client itself consults; the cadence and the exchange rate are not in any
  -- table the packed resources expose, so they are explicit constants here and
  -- every number below is reported as a placeholder in the PR until the source
  -- table is located.
  local ENERGY_INTERVAL = 360
  local ENERGY_EXCHANGE = { [21000024] = 60 }

  local function energyConfig(actor)
    local cap = 240
    local ok, row = pcall(function()
      return TableData ~= nil and TableData.GetConfig(actor.level, "BasePlayerLevelUp", true)
    end)
    if ok and type(row) == "table" and type(row.max_energy) == "number" and row.max_energy > 0 then
      cap = row.max_energy
    end
    return { max = cap, interval = ENERGY_INTERVAL, amount = 1, exchange = ENERGY_EXCHANGE }
  end

  local function walletRefusal(failure)
    return codes[walletFailures[failure] or "RC_INTERNAL_DATA_ERROR"] or codes.RC_INTERNAL_DATA_ERROR,
      walletMessages[failure] or "本地物品数据不可用"
  end

  -- A stable key per logical operation: the same resent request maps to the
  -- same receipt, a fresh request to a new one.
  local function operationKey(kind, context)
    return kind .. ":" .. tostring(sessionId or 0) .. ":" .. tostring(context and context.sequence or 0)
  end

  local function transact(key, params, apply)
    if not store then return nil, "STORAGE_ERROR" end
    local saved, failure = store:transact(revision, key, params, apply)
    if not saved then return nil, failure end
    revision = saved.revision
    return saved
  end

  local function warn(reason)
    trace(reason)
    FloatTipsUtil.ShowWarnTips("单机版暂不可用：" .. reason)
  end

  local function discardAttempt()
    generation = generation + 1
    replies, starting = nil, false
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

  local function localSend(name, request, onResponse, onError, sequence, resend)
    local command = rawget(Proto.MsgIdByName, name)
    local responseName = command and rawget(Proto.MsgNameByID, command + 100000)
    local responseId = responseName and command + 100000
    if sequence == nil then
      sequence = net.msgSequence
      net.msgSequence = sequence + 1
    end
    if responseName and name ~= "HeartBeatReq" and name ~= "ClientAbnormalReportReq" then
      MsgWaiter(responseName, name, function()
        localSend(name, request, onResponse, onError, sequence, true)
      end, sequence, onResponse, onError)
    end
    local current = generation
    LeanTween.delayedCall(0.001, function()
      if current ~= generation then return end
      local handler = responseName and replies and replies[name]
      if not handler then
        refuse(name, responseId, sequence, codes.RC_NO_MSG_HANDLER, "当前版本未实现此功能", onError)
        return
      end
      -- A handler answers with a response table, or with nil plus a failure so
      -- a refused wallet operation keeps its original return code.
      local handled, response, failure = pcall(function()
        return handler(request or {}, {sequence = sequence, resend = resend})
      end)
      if handled and response == nil then
        local code, message = walletRefusal(failure)
        trace("refused " .. tostring(name) .. " " .. tostring(failure))
        refuse(name, responseId, sequence, code, message, onError)
        return
      end
      local ok, envelope = pcall(function()
        assert(handled, response)
        local body = pb.encode(responseName, response)
        assert(type(body) == "string", "protobuf response encoding failed")
        local packet = pb.encode("Msg", {head = {cmd = responseId, sequence = sequence,
          retCode = codes.RC_OK, resend = resend}, body = body})
        assert(type(packet) == "string", "protobuf envelope encoding failed")
        return packet
      end)
      if not ok then
        trace("encode-error " .. responseName)
        if starting then
          abortStartup(responseName .. " (本地数据格式错误)")
        else
          refuse(name, responseId, sequence, codes.RC_PB_ERROR, "本地数据格式错误", onError)
        end
        return
      end
      dispatch(responseId, responseName, envelope, current)
    end)
  end

  local storageMessages = {
    STORAGE_NEWER_VERSION = "存档版本较高，请更新应用",
    STORAGE_MIGRATION_FAILED = "存档升级失败，已保留原件",
    STORAGE_INVALID_PROFILE = "存档和备份不可用，已保留原件",
    STORAGE_ERROR = "存档读写失败，请检查可用空间",
    REVISION_CONFLICT = "存档已更新，请重新进入",
    COUNTER_EXHAUSTED = "存档计数已达上限，无法保存",
  }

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
      actor.createStamp = os.time()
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
    snapshot, failure = store:beginSession(previousRevision, menu and os.time() or nil)
    if current ~= generation then return end
    if not snapshot then return failLogin(failure) end
    if snapshot.revision ~= previousRevision + 1 then return failLogin("REVISION_CONFLICT") end
    if not validProfile(snapshot.profile) then return failLogin("INVALID_PROFILE") end
    if recovered then trace("storage-recovered") end
    revision, sessionId = snapshot.revision, snapshot.session
    replies = buildReplies(snapshot.profile, cards, fashions,
      {wallet = Wallet, transact = transact, key = operationKey,
        energy = Energy, energyConfig = energyConfig})
    starting = true
    net.reconnectEnable = true
    trace("local-session " .. tostring(snapshot.session) .. (menu and (" slot=" .. menu.slots.active) or ""))
    local timestamp = os.time()
    LoginData.ClearData()
    LoginData.SetSeverTime(timestamp)
    LoginData.SetSeverVersion(clientVersion)
    LoginData.SetTimeScale(1)
    LoginData.SetRefreshDaySec(refreshBoundary(timestamp))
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
