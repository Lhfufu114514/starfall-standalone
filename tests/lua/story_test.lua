if ... == "packed" then
  local _, case, loginWindow, menu, drain, path, read, waiter = ...
  require("RedDot_Story")
  require("TeamData")
  require("TeamService")
  MusicPlaybackMgr = require("MusicPlaybackMgr")
  SoundUtil = require("SoundUtil")
  local windows, open = 0, OpenWindow
  GetItemTips = require("GetItemTips")
  WinResConfig.GetItemTipsWindow = {name="GetItemTipsWindow"}
  function OpenWindow(name, layer, list, ...)
    if name ~= WinResConfig.GetItemTipsWindow.name then return open(name, layer, list, ...) end
    windows = windows + 1
    assert(#list == 1 and list[1].tupleType == ProtoEnum.TUPLE_TYPE.ITEM)
    assert(list[1].itemId == 21000001 and list[1].uid == 101 and list[1].count == 80)
    assert(ActorData.GetItemCount(21000001) == 1580)
  end
  loginWindow.OnShowAnimationEnd()
  menu.choose()
  drain()
  assert(ActorMgr.necessaryInfoSuccess, read(path .. "diagnostics/lua.log"))
  -- Reopen the preset from the original service after every refresh. The
  -- saved team only contains card IDs, never a snapshot of a member's stats.
  local function checkTeam(fashion, bonus)
    local preset = assert(TeamData.GetTeamInfoById(8))
    local rows = CardData.GetCardListByTeam(preset)
    assert(#rows == 2 and rows[1].cardId == 10000101 and rows[2].cardId == 10000104)
    local book = ActorData.GetActorInfo().activeHandBookGrowId
    local attack = ProtoEnum.ATTR_ID.ATK
    for _, row in ipairs(rows) do
      local detail = assert(CardData.GetCardDataById(row.cardId))
      local stats = CardData.CalculatorCardAttr(row, {handBookGrowId=book})
      assert(row.fashionId == detail.fashionId and row.power == detail.power)
      assert(stats[attack] == detail.attributes[attack] + bonus)
    end
    assert(rows[1].fashionId == fashion)
  end
  if case == "packed-story" then
    checkTeam(12001011, 0)
    CardService.ChangeCardFashionReq(10000101, 12001012)
    drain()
    checkTeam(12001012, 0)
    local cards = ActorData.GetCardList()
    assert(RedDotStory.CanCradBookReward() and RedDotStory.CanCradStarUp())
    assert(RedDotStory.MonsterOneLock(70181001) and RedDotStory.MusicOneShowByChapterId(70160001))
    local claimSequence = Net.msgSequence
    CardService.FetchHandBookRewardReq(function()
      -- Match StoryWindow's callback, including its missing sync key.
      for _, card in ipairs(cards) do card.handBookReward = true end
      ActorData.UpdateCard({addCardList=cards})
    end)
    drain()
    assert(windows == 1 and ActorData.GetCardSyncKey(), read(path .. "diagnostics/lua.log"))
    local paid = read(path .. "profile.json")
    Net.Send("FetchHandBookRewardReq", {}, nil, nil, claimSequence, true)
    drain()
    assert(windows == 1 and read(path .. "profile.json") == paid and ActorData.GetItemCount(21000001) == 1580)
    CardService.ActivateHandBookGrowReq(24040101)
    StoryMgr.SaveEventNewReq({70160001, 70160003, 70181001})
    MusicPlaybackMgr.AddToOrRemoveFromFavorites(70160001, true)
    MusicPlaybackMgr.AddToOrRemoveFromPlaylist(70160001, true)
    MusicPlaybackMgr.AddToOrRemoveFromPlaylist(70160003, true)
    MusicPlaybackMgr.ChangeMusicOrderInPlaylist(70160003, true)
    drain()
  end
  local log = read(path .. "diagnostics/lua.log")
  assert(windows == (case == "packed-story" and 1 or 0))
  assert(not log:find("dispatch-error") and not log:find("refresh-error") and not log:find("encode-error"), log)
  assert(#waiter.waitMsgTable == 0 and ActorData.GetItemCount(21000001) == 1580)
  assert(ActorData.GetActorInfo().activeHandBookGrowId == 24040101, log)
  checkTeam(12001012, 2)
  for _, card in ipairs(ActorData.GetCardList()) do
    local attack = ProtoEnum.ATTR_ID.ATK
    local base = CardData.CalculatorCardAttr(card, {})
    -- BadgeWindow adds the handbook to CardInfo.attributes at display time.
    -- Power and the original battle calculator also need it exactly once.
    local growth = ActorData.GetActorInfo().activeHandBookGrowId
    local book = CardData.GetAllHandBookAttrList(growth)
    local stats = CardData.CalculatorCardAttr(card, {handBookGrowId=growth})
    assert(card.handBookReward and book[attack] == 2)
    assert(card.attributes[attack] + book[attack] == base[attack] + 2)
    assert(stats[attack] == card.attributes[attack] + book[attack])
    local total, weights = 0, TableData.GetTable("BaseAttribute")
    for id, value in pairs(stats) do total = total + value * weights[id].power end
    assert(card.power == total // 10000)
  end
  assert(StoryMgr.CheckNew(70181001) and StoryMgr.CheckNew(70160001))
  assert(not RedDotStory.CanCradBookReward() and not RedDotStory.CanCradStarUp())
  assert(not RedDotStory.HomeTaskRed())
  assert(MusicPlaybackData.GetFavorites()[1] == 70160001)
  assert(MusicPlaybackData.GetPlaylist()[1] == 70160003 and MusicPlaybackData.GetPlaylist()[2] == 70160001)
  -- Stop at the Unity audio bridge. Exercise original path lookup, elapsed
  -- time callback, play index and wraparound without requiring sound hardware.
  local played, advance = {}, nil
  SoundManager = {
    PlayMusicSound=function(_, event, bank)
      played[#played+1] = {event=event, bank=bank}
      return {getTimelinePosition=function() return true, 250 end}
    end,
    StopSoundEvent=function() end,
    GetDuration=function() return 6250 end,
  }
  TimerUtil = {setTimeout=function(delay, callback)
    assert(delay == 6)
    advance = callback
    return {stop=function() end}
  end}
  SoundUtil.PlayHomeMusic(true)
  advance()
  advance()
  for i, id in ipairs({70160003, 70160001, 70160003}) do
    local sound = TableData.GetConfig(id, "BaseSound")
    assert(played[i].event == sound.path and played[i].bank == sound.bank)
  end
  return
end

local reference, root, scenario, phase, python = table.unpack(arg)
package.path = "runtime/?.lua;" .. reference .. "/?.lua;" .. package.path
if package.config:sub(1, 1) == "\\" then
  os.rename = function(source, dest)
    return os.execute(('""%s" "tests/test_packed_store.py" --replace "%s" "%s""'):format(python, source, dest))
  end
end

local json, Story = require("StandaloneJson"), require("StandaloneStory")
local Bootstrap, Store = require("StandaloneBootstrap"), require("PackedStore")
local Clock = require("StandaloneClock")
local shared = {wallet=require("StandaloneWallet"), items=require("StandaloneItems"),
  energy=require("StandaloneEnergy"), clock=Clock.new(), clockModule=Clock, limits={}}
local file = assert(io.open("config/local-seed.json", "rb"))
local seed = json.decode(file:read("a"))
file:close()
local now, sequence = 1797000000, 0
local slots = require("StandaloneSlots").new(function(slot)
  return Store.new(root, json, seed, nil, Story.valid, Bootstrap.migrateLegacy, slot)
end)
local function login(slot)
  local store = assert(slots:open(slot))
  assert(slots:beginSession(store:load().revision, now))
end
local function profile()
  return assert(slots.session:read()).profile
end
local function setup(fn)
  assert(slots.session:transact(nil, {}, function(draft, allocate)
    fn(draft, allocate)
    return {}
  end))
end
local function call(name, request, retry)
  local replies = {}
  Bootstrap.bind(replies, assert(slots.session:read()), json, {Story}, shared)
  if not retry then sequence = sequence + 1 end
  return replies[name](request, {session=slots.session, sequence=retry or sequence, now=now})
end
local function reject(name, request, code)
  local revision = slots.session:revision()
  local result, reason = call(name, request)
  assert(result == nil and reason == code, name .. ": " .. tostring(reason))
  assert(slots.session:revision() == revision)
end

-- Only replace the transport and Unity views. The original services build
-- requests, deserialize the response schema and update their real caches.
local pb, protoc = dofile("tests/lua/music_host_pb.lua")(require("Protoc").new())
package.loaded.pb, package.loaded.Protoc = pb, protoc
Proto, TableData = require("Proto"), require("TableData")
pb.option("use_default_values")
assert(protoc:load(Proto.Schema))
local listeners, rewardShown, skipped = {}, {}, 0
Net = {}
function Net.AddListener(name, callback)
  listeners[name] = listeners[name] or {}
  table.insert(listeners[name], callback)
end
function Net.Send(name, request, callback)
  local result, reason, after = call(name, request)
  assert(result, reason)
  local response = Proto.MsgNameByID[Proto.MsgIdByName[name]+100000]
  local message = pb.decode(response, pb.encode(response, result))
  for _, listener in ipairs(assert(listeners[response], response)) do listener(message) end
  if callback then callback(message) end
  if after then after() end
end
function Split(text)
  local tokens = {}
  for token in (text or ""):gmatch("[^:]+") do table.insert(tokens, token) end
  return tokens
end
function table.contain(list, target)
  for _, value in ipairs(list) do if value == target then return true end end
  return false
end
ActorMgr = {ShowUin=function() end}
RedDotMgr, RED_DOT_DATA_TYPE = {UpdateNode=function() end}, {STORY=1}
GetItemTips = require("GetItemTips")
WinResConfig = {GetItemTipsWindow={name="GetItemTipsWindow"}}
function OpenWindow(name, _, list)
  assert(name == WinResConfig.GetItemTipsWindow.name)
  rewardShown = list
end
AdventureData = {GetSceneData=function() return profile().scenes[1] end}
PlotPlayMgr = {PlayPlotEnd=function(skip) assert(skip) skipped = skipped + 1 end}
for _, name in ipairs({"ActorData", "ActorService", "CardService", "StoryMgr", "StoryService",
    "PlotPlayData", "PlotPlayService"}) do require(name) end
MusicPlaybackData = require("MusicPlaybackData")
MusicPlaybackService = require("MusicPlaybackService")

if phase == "play" then assert(slots:create()) end
login(1)
ActorData.SaveActorData(profile().actor)
local function count(item)
  return shared.items.count(profile().items, item)
end
local function equal(list, expected)
  assert(#list == #expected)
  for i, value in ipairs(expected) do assert(list[i] == value) end
end

if scenario == "handbook" then
  local first, second, all = 24040101, 24040102, 24040201
  local claim, grow = "FetchHandBookRewardReq", "ActivateHandBookGrowReq"
  if phase == "play" then
    reject(grow, {handBookGrowId=first}, "INVALID_HANDBOOK")
    reject(claim, {rewards={}}, "INVALID_HANDBOOK")
    shared.limits[21000001] = function() return 1550 end
    reject(claim, {}, "ITEM_OVERFLOW")
    assert(count(21000001) == 1500 and not profile().cards[1].handBookReward)
    shared.limits[21000001] = nil
    -- Synthetic payout in the private host table fits inventory int64 but
    -- cannot be represented by the merged ItemTuple.count (signed int32).
    local handbook = TableData.GetConfig(10000101, "BaseCardHandBook")
    local original = handbook.first_reward
    handbook.first_reward = {"1:21000001:2147483647"}
    reject(claim, {}, "ITEM_OVERFLOW")
    handbook.first_reward = original
    assert(count(21000001) == 1500 and not profile().cards[1].handBookReward)
    CardService.FetchHandBookRewardReq()
    assert(#rewardShown == 1 and rewardShown[1].uid == 101 and rewardShown[1].count == 80)
    local revision = slots.session:revision()
    local replay = assert(call(claim, {}, sequence)).rewards
    assert(#replay == 1 and replay[1].count == 80 and replay[1].uid == 101)
    assert(slots.session:revision() == revision and count(21000001) == 1580)
    setup(function(draft) draft.cards[1].grade, draft.cards[2].grade = 3, 3 end)
    reject(grow, {handBookGrowId=second}, "INVALID_HANDBOOK")
    CardService.ActivateHandBookGrowReq(first)
    assert(ActorData.GetActorInfo().activeHandBookGrowId == first)
    reject(grow, {handBookGrowId=first}, "INVALID_HANDBOOK")
    CardService.ActivateHandBookGrowReq(0)
    local invalid = profile()
    invalid.actor.activeHandBookGrowId = 24040202
    assert(not Story.valid(invalid, json))
    invalid.actor.activeHandBookGrowId = 24040106
    assert(not Story.valid(invalid, json))
  end
  assert(count(21000001) == 1580)
  for _, card in ipairs(profile().cards) do assert(card.handBookReward) end
  assert(ActorData.GetActorInfo().activeHandBookGrowId == all)
  reject(claim, {}, "NO_HANDBOOK_REWARD")
  reject(grow, {handBookGrowId=0}, "INVALID_HANDBOOK")
  reject(grow, {handBookGrowId=24040202}, "INVALID_HANDBOOK")
  if phase == "restart" then
    setup(function(draft, allocate)
      local cards = {}
      for _, card in ipairs(draft.cards) do cards[card.cardId] = card end
      for cardId in pairs(TableData.GetTable("BaseCardHandBook")) do
        local card = cards[cardId] or assert(require("StandaloneMembers").acquire(draft, cardId, allocate))
        card.grade = TableData.GetConfig(cardId, "BaseCard").grade_max
      end
    end)
    CardService.ActivateHandBookGrowReq(0)
    assert(ActorData.GetActorInfo().activeHandBookGrowId == 24050005)
    reject(grow, {handBookGrowId=0}, "INVALID_HANDBOOK")
    CardService.FetchHandBookRewardReq()
    assert(#profile().cards == 109 and #rewardShown == 1 and rewardShown[1].count == (107 - 4) * 20)
    assert(count(21000001) == 1500 + 107 * 20)
    for _, card in ipairs(profile().cards) do
      local hidden = card.cardId == 10000199 or card.cardId == 10000200
      assert((card.handBookReward == true) == not hidden and Story.rewardFlag(card))
    end
    reject(claim, {}, "NO_HANDBOOK_REWARD")
  end
elseif scenario == "gallery" then
  local first, default, third = 70160001, 70160002, 70160003
  local monster, cg, collection = 70181001, 70140021, 21151001
  local play, star, read = "OperateSoundPlayListReq", "OperateStarSoundReq", "ClickStoryEventReportReq"
  local music = MusicPlaybackService
  if phase == "play" then
    ActorService.GetStoryListReq(0)
    assert(next(ActorData.GetStoryList()) == nil)
    reject(star, {opType=1, soundId=first}, "INVALID_PLAYLIST")
    reject(play, {opType=1, soundId=first}, "INVALID_PLAYLIST")
    reject(read, {eventIds={default}}, "INVALID_STORY")
    music.PlaylistOperationReq(default, 1)
    reject(play, {opType=2, soundId=default}, "INVALID_PLAYLIST")
    setup(function(draft, allocate)
      for _, value in ipairs({first, third}) do assert(Story.unlock(draft, 6, value)) end
      assert(Story.unlock(draft, 7, monster))
      assert(not select(2, Story.unlock(draft, 7, monster)))
      assert(not Story.unlock(draft, 7, first))
      assert(not Story.unlock(draft, 5, first))
      assert(shared.items.grant(draft.items, collection, 1, draft.actor.uin, allocate))
      draft.scenes[1].currentStage = 50110106
    end)
    assert(not table.contain(call("GetStoryListReq", {}).storyList, cg))
    setup(function(draft) draft.scenes[1].currentStage = 50110107 end)
    reject(read, {eventIds={monster, 21000001}}, "INVALID_STORY")
    assert(not profile().clickedStoryEventId)
    StoryService.GetStoryMonsterListReq()
    StoryMgr.SaveEventNewReq({first, monster, cg, collection})
    assert(StoryMgr.CheckNew(monster))
    music.FavoritesOperationReq(first, 1)
    music.FavoritesOperationReq(first, 2)
    assert(json.isArray(profile().staredSoundLst) and #profile().staredSoundLst == 0)
    music.FavoritesOperationReq(first, 1)
    music.FavoritesOperationReq(third, 1)
    music.FavoritesOperationReq(third, 1)
    music.PlaylistOperationReq(first, 1)
    music.PlaylistOperationReq(third, 1)
    music.PlaylistOperationReq(third, 3)
    music.PlaylistOperationReq(default, 4)
    equal(MusicPlaybackData.GetPlaylist(), {third, default, first})
    music.PlaylistOperationReq(first, 2)
    music.PlaylistOperationReq(third, 3)
    reject(play, {opType=3, soundId=first}, "INVALID_PLAYLIST")
    reject(star, {opType=3, soundId=first}, "INVALID_PLAYLIST")
    local corrupt = profile()
    corrupt.soundPlaylist[2] = third
    assert(not Story.valid(corrupt, json))
  end
  ActorService.GetStoryListReq(0)
  StoryService.GetStoryMonsterListReq()
  ActorData.SaveItemData({items=profile().items})
  StoryMgr.InitData()
  assert(StoryMgr.cgData.mainLock[cg] and StoryMgr.CheckNewStoryList(70200101))
  assert(StoryMgr.GetCollections()[1] and ActorData.GetItemCount(collection) == 1)
  assert(StoryMgr.CheckNew(monster) and StoryMgr.CheckNew(first) and StoryMgr.CheckNew(collection))
  equal(StoryMgr.monsterIds, {monster})
  equal(MusicPlaybackData.GetPlaylist(), {third, default})
  equal(MusicPlaybackData.GetFavorites(), {first, third})
  if phase == "restart" then
    slots:close()
    assert(slots:create())
    login(2)
    StoryService.GetStoryMonsterListReq()
    ActorService.GetStoryListReq(0)
    assert(not StoryMgr.CheckNew(monster) and #StoryMgr.monsterIds == 0)
    assert(not StoryMgr.CheckNewStoryList(first) and not StoryMgr.CheckNewStoryList(cg))
    equal(MusicPlaybackData.GetPlaylist(), {})
    equal(MusicPlaybackData.GetFavorites(), {})
  end
elseif scenario == "plots" then
  local finish, step, part = "FinishPlotReq", 1040603007, 10406
  if phase == "play" then
    reject(finish, {plotId=10102}, "INVALID_PLOT")
    reject(finish, {stepIds={step}}, "INVALID_PLOT")
    PlotPlayService.StoryOperateReportReq(1, 10101, 1010101001, 0)
    PlotPlayService.StoryOperateReportReq(1, 10101, 1010101001, 1)
    assert(profile().plotSkipRequests[1] == 10101 and not profile().plotIdLst)
    PlotPlayService.FinishPlotReq(10101)
    PlotPlayService.FinishPlotReq(10102)
    assert(PlotPlayData.IsPlotFinished(10102))
    setup(function(draft)
      draft.scenes[1].currentStage, draft.scenes[1].currentChapter = 50110412, 50000104
    end)
    reject(finish, {stepIds={step, step}}, "INVALID_PLOT")
    reject(finish, {stepIds={step, 1060201033}}, "INVALID_PLOT")
    reject(finish, {plotId=part, stepIds={step}}, "INVALID_PLOT")
    local config = TableData.GetConfig(step, "BasePlotReward")
    local original = config.reward
    config.reward = {original[1], "1:21000003:3", "1:21000001:2", "1:21000003:7"}
    PlotPlayService.FinishPlotReq(nil, {step}, true)
    config.reward = original
    local replay = assert(call(finish, {stepIds={step}, skip=true}, sequence)).rewards
    assert(#replay == 3 and replay[1].itemId == 21150001 and replay[1].count == 1)
    assert(replay[2].itemId == 21000003 and replay[2].count == 10 and replay[2].uid == 102)
    assert(replay[3].itemId == 21000001 and replay[3].count == 2)
    assert(skipped == 1 and count(21150001) == 1 and not PlotPlayData.IsPlotFinished(part))
    assert(#assert(call(finish, {stepIds={step}})).rewards == 0)
    StoryService.ClickStoryEventReportReq({21150001})
  else
    PlotPlayService.GetAllFinishedPlotsReq()
    assert(PlotPlayData.IsPlotFinished(10101) and not PlotPlayData.IsPlotFinished(part))
    assert(#assert(call(finish, {stepIds={step}})).rewards == 0)
    PlotPlayService.FinishPlotReq(part)
    assert(PlotPlayData.IsPlotFinished(part))
    local revision = slots.session:revision()
    PlotPlayMgr.forcePlay = true
    PlotPlayService.FinishPlotReq(nil, {step})
    PlotPlayService.FinishPlotReq(part)
    assert(slots.session:revision() == revision)
  end
  assert(count(21150001) == 1 and profile().scenes[1].currentStage == 50110412)
  assert(count(21000001) == 1502 and count(21000003) == 5010)
  assert(profile().clickedStoryEventId[1] == 21150001)
end
print("STORY_OK " .. scenario .. " " .. phase)
