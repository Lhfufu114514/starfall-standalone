package.path = "runtime/?.lua;" .. package.path
local json = require("StandaloneJson")
local file = assert(io.open("config/local-seed.json", "rb"))
local profile = json.decode(file:read("a"))
file:close()
local a, b = profile.cards[1], profile.cards[2]
local pb
if arg[1] == "original" then
  package.path = ".local/reference/?.lua;" .. package.path
  local parser = require("Protoc")
  pb, package.loaded.Protoc = dofile("tests/lua/music_host_pb.lua")(parser.new())
  package.loaded.pb = pb
  Proto = require("Proto")
  package.loaded.Protoc:load(Proto.Schema)
  pb.option("use_default_values")
  TableData = require("TableData")
  require("CardData")
  GetAddAttrList = dofile("tests/lua/host_attributes.lua")
  function Split(text, separator)
    local out = {}
    for part in text:gmatch("[^"..separator.."]+") do out[#out+1] = part end
    return out
  end
  function SimpleCopy(obj)
    local out = {}
    for k,v in pairs(obj) do out[k] = v end
    return out
  end
  function MergeTable(t, src)
    for k,v in pairs(src) do
      if t[k] then
        t[k].value = t[k].value + v.value
        t[k].valuePer = t[k].valuePer + v.valuePer
      else t[k] = v end
    end
  end
else
  assert(arg[1] == "isolated")
  ProtoEnum = {ATTR_ID={MAX_HP=1}, SCENE_TYPE={MAIN_LINE=1,DAILY_COIN=11,PREPARE_STORE_COMMON=10000}}
  local tables = {
    BaseStage={
      [50110102]={chapter_type=1,map_id=10402,monster_group_list={50210101}},
      [50130105]={chapter_type=11,map_id=10807,monster_group_list={50230405}}},
    BaseMap={
      [10402]={role_site={101,303},role_site_type={30,15}},
      [10807]={role_site={101,603},role_site_type={30,7}}},
    BasePlayerLevelUp={[3]={arrange_num=5}}, BaseFeature={}, BaseAttribute={[1]={power=10}},
    BaseCard={}, BaseFashion={},
  }
  for i, job in ipairs({2,5}) do
    local id = profile.cards[i].cardId
    tables.BaseCard[id] = {type=job,grade_max=5,quality_max=5,fashion_id=i,normal_skill=100+i}
    tables.BaseFashion[i] = {card_id=id}
  end
  TableData = {GetConfig=function(id, name) return tables[name][id] end,
    GetTable=function(name) return tables[name] end}
  CardData = {CalculatorCardAttr=function(card) return {[1]=977+card.level} end}
end

local function wire(name, data)
  if not pb then return data end
  return pb.decode(name, pb.encode(name, data))
end

local Battle = require("tools.battle_replies")
local replies = Battle.buildReplies(profile)
local before = json.encode(profile)
local function start()
  return {stageId=50110102, sceneType=1, cardUid2Pos={[a.cardUid]=303},
    leaderCardId=a.cardId, prepareStoreSceneType=10000}
end
local function request(init, win, abort)
  return {stageId=init.stageId, sceneType=init.sceneType, seqId=init.seqId, win=win, abort=abort}
end
local function reject(name, req, key)
  local out, reason = replies[name](wire(name, req), {sequence=key})
  assert(out == nil and type(reason) == "string", name)
end
local function prepare(req, key, retry)
  local input = wire("PrepareBattleReq", req)
  assert(input.seqId == nil)
  local out = assert(replies.PrepareBattleReq(input, {sequence=key, resend=retry}))
  assert(type(out) == "table" and out.initData.actorLeft.unitList[1].cardId == nil)
  return wire("PrepareBattleRsp", out).initData
end
local function settle(req, key, expected, retry)
  local input = wire("ChallengeStageReq", req)
  input.itemDrops = {{itemId=21000001, count=900}}
  local out = assert(replies.ChallengeStageReq(input, {sequence=key, resend=retry}))
  assert(type(out) == "table" and out.win == expected)
  local result = wire("ChallengeStageRsp", out)
  assert(result.stageId == req.stageId and result.sceneType == req.sceneType and result.win == expected)
  assert(result.info.uin == profile.actor.uin and result.level == profile.actor.level and not result.firstPass)
  assert(#result.FirstItemDrops == 0 and #result.itemDrops == 0 and #result.activityDrops == 0)
  return result
end

reject("ChallengeStageReq", request({seqId=1,stageId=50110102,sceneType=1}, true), 1)
local single = prepare(start(), 2)
local left = single.actorLeft
assert(single.stageId == 50110102 and single.sceneType == 1 and single.seqId > 0)
assert(single.mapId == 10402 and single.actorRight.monsterGroupId == 50210101)
assert(left.uin == profile.actor.uin and left.leaderCardId == a.cardId and #left.unitList == 1)
local unit = left.unitList[1]
assert(unit.id == a.cardId and unit.pos == 303 and unit.uid == 1000001 and unit.uin == left.uin)
assert(unit.level == a.level and unit.hp == 978 and unit.maxHp == unit.hp)
assert(unit.fashionId == TableData.GetConfig(a.cardId, "BaseCard").fashion_id)
assert(#unit.skillLevels > 0 and unit.skillLevels[1].skillId > 0 and unit.skillLevels[1].level == 1)
assert(#single.randomSeeds == 4096)
local firstSeed = single.randomSeeds[1]
single.randomSeeds[1], unit.id = -1, 0
local replay = prepare(start(), 2, true)
assert(replay.seqId == single.seqId and replay.randomSeeds[1] == firstSeed)
assert(replay.actorLeft.unitList[1].id == a.cardId)
for _, changes in ipairs({
  {cardUid2Pos={}}, {cardUid2Pos={[900]=303}}, {cardUid2Pos={[a.cardUid]=603}},
  {cardUid2Pos={[a.cardUid]=101,[b.cardUid]=101}}, {leaderCardId=b.cardId},
  {stageId=50110103}, {sceneType=11}, {burstOrderSetting={{job=5,cardList={a.cardUid}}}},
}) do
  local req = start()
  for k,v in pairs(changes) do req[k] = v end
  reject("PrepareBattleReq", req, 3)
end

local pair = {stageId=50130105, sceneType=11, cardUid2Pos={[a.cardUid]=603,[b.cardUid]=101},
  leaderCardId=a.cardId, burstOrderSetting={{job=2,cardList={a.cardUid}}, {job=5,cardList={b.cardUid}}}}
reject("PrepareBattleReq", pair, 2)
local nextInit = prepare(pair, 4)
assert(nextInit.seqId ~= single.seqId and nextInit.mapId == 10807 and nextInit.actorRight.monsterGroupId == 50230405)
left = nextInit.actorLeft
local first, second = left.unitList[1], left.unitList[2]
assert(#left.unitList == 2 and first.id == b.cardId and second.id == a.cardId and left.leaderCardId == second.id)
assert(first.pos == 101 and second.pos == 603 and first.uid == 1000001 and second.uid == 1000002)
assert(left.burstOrderSetting[1].cardList[1] == second.uid and left.burstOrderSetting[2].cardList[1] == first.uid)
assert(pair.burstOrderSetting[1].cardList[1] == a.cardUid)
assert(prepare(start(), 2, true).seqId == single.seqId)
reject("ChallengeStageReq", request(single, true), 5)
for _, name in ipairs({"seqId","stageId","sceneType"}) do
  local mismatch = request(nextInit, true)
  mismatch[name] = single[name]
  reject("ChallengeStageReq", mismatch, 6)
end
local loss = request(nextInit, false)
settle(loss, 7, false)
settle(loss, 7, false, true)
reject("ChallengeStageReq", request(nextInit, true), 7)
reject("ChallengeStageReq", loss, 8)
local aborted = prepare(pair, 9)
assert(aborted.seqId ~= nextInit.seqId)
settle(request(aborted, true, true), 10, false)
reject("ChallengeStageReq", request(aborted, true), 11)
local win = prepare(start(), 12)
settle(request(win, true), 13, true)
reject("ChallengeStageReq", request(win, true), 14)
assert(json.encode(profile) == before)

-- Existing routes retain the request, context and multiple return values.
local function guild(req, ctx) return req, nil, ctx, "guild" end
local existing = {PrepareBattleReq=guild, ChallengeStageReq=guild}
Battle.bind(existing, profile)
for _, scene in ipairs({32,51,52,53,54}) do
  local req, ctx = {sceneType=scene}, {sequence=1}
  for _, handler in pairs(existing) do
    local result, err, after, saved = handler(req, ctx)
    assert(result == req and err == nil and after == ctx and saved == "guild")
  end
end
print("BATTLE_REPLIES_OK " .. arg[1])
