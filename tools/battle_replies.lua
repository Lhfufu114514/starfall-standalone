-- Host reference only. One instance owns one immutable account snapshot and
-- one request sequence namespace. This module is not in the APK runtime.
local Battle = {}
local json = require("StandaloneJson")
local teams = require("StandaloneTeams")
local growth = require("StandaloneGrowth")
local shared = {badges=require("StandaloneBadges"), seals=require("StandaloneSeals")}

local function positive(n)
  return math.type(n) == "integer" and n > 0
end

-- Keep the input, saved profile and receipt separate from caller-owned tables.
local function copy(value)
  if type(value) ~= "table" then return value end
  local out = {}
  for k, v in pairs(value) do out[k] = copy(v) end
  return out
end

local function same(a, b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function actorData(profile, formation)
  local actor, units, uids, orders = profile.actor, {}, {}, {}
  for key, pos in pairs(formation.cardUid2Pos) do
    units[#units+1] = {uid=tonumber(key), pos=pos}
  end
  table.sort(units, function(a,b) return a.pos < b.pos end)
  local byUid = {}
  for _, row in ipairs(profile.cards) do byUid[row.cardUid] = row.cardId end
  for i, unit in ipairs(units) do
    local card, stats = growth.card(profile, byUid[unit.uid], shared)
    local hp = stats and stats[ProtoEnum.ATTR_ID.MAX_HP]
    if not card or card.cardUid ~= unit.uid or not positive(hp) then return end
    local skills = {}
    for id, level in pairs(card.skill2Level) do
      skills[#skills+1] = {skillId=tonumber(id), level=level}
    end
    table.sort(skills, function(a,b) return a.skillId < b.skillId end)
    -- As in StandaloneGuildBattle, low IDs are reserved for grids and mobs.
    local uid = 1000000 + i
    uids[unit.uid] = uid
    units[i] = {uid=uid, uin=actor.uin, id=card.cardId, pos=unit.pos, level=card.level,
      quality=card.quality, grade=card.grade, fashionId=card.fashionId, skillLevels=skills,
      hp=hp, maxHp=hp, badgeSuitIds=card.badgeSuitIds, badgeAttributes=card.badgeAttributes}
  end
  for i, group in ipairs(formation.burstOrderSetting) do
    local list = {}
    for j, uid in ipairs(group.cardList) do list[j] = uids[uid] end
    orders[i] = {job=group.job, cardList=list}
  end
  local seals, attrs = shared.seals.combat(profile)
  return {uin=actor.uin, unitList=units, leaderCardId=formation.leaderCardId,
    burstOrderSetting=orders, handBookGrowId=actor.activeHandBookGrowId or 0,
    attrItemIds=actor.attrItemIds, allSealIds=seals, sealBigAttrs=attrs}
end

local function prepare(profile, req, seq)
  local stage = positive(req.stageId) and TableData.GetConfig(req.stageId, "BaseStage", true)
  local groups = stage and stage.monster_group_list
  if not stage or req.sceneType ~= stage.chapter_type or not positive(stage.map_id)
      or not groups or #groups ~= 1 or not positive(groups[1])
      or req.quickBattle or req.simulate or req.guildWarData
      or (req.specialArray and (type(req.specialArray) ~= "table" or next(req.specialArray))) then
    return nil, "INVALID_STAGE"
  end
  -- D415 default decoding supplies an empty repeated specialArray. Only pass
  -- ordinary formation fields to Teams.formation, which writes its first arg.
  local common = ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON
  local store = req.prepareStoreSceneType
  local input = {cardUid2Pos=req.cardUid2Pos, buildUid2Pos=req.buildUid2Pos,
    leaderCardId=req.leaderCardId, burstOrderSetting=req.burstOrderSetting,
    prepareStoreSceneType=(not store or store == 0) and common or store}
  local draft = {cards=profile.cards, actor=profile.actor}
  local valid, reason = teams.formation(draft, input, {prepareMap=stage.map_id}, json)
  if not valid then return nil, reason end
  local actor = actorData(profile, draft.commonFormation)
  if not actor then return nil, "INVALID_UNIT" end
  return {initData={seqId=seq, sceneType=req.sceneType, stageId=req.stageId,
    mapId=stage.map_id, limitFrame=stage.limit_frame or 0, actorLeft=actor,
    actorRight={uin=0, monsterGroupId=groups[1], unitList={}}}, initMd5=""}
end

-- Expand after receipt lookup so each retry gets a fresh, identical random
-- tape. Its length and generator follow the local guild implementation.
local function response(result)
  local out = copy(result)
  if out.initData then
    local state, seeds = out.initData.seqId & 0x7fffffff, {}
    for i = 1, 4096 do
      state = (1664525 * state + 1013904223) & 0xffffffff
      seeds[i] = 1 + ((state >> 8) % 10000)
    end
    out.initData.randomSeeds = seeds
  end
  return out
end

function Battle.bind(replies, profile)
  local last, active = 0, nil
  local function route(name, apply)
    local previous, receipts = replies[name], {}
    replies[name] = function(req, context)
      if type(req) ~= "table" or not positive(req.sceneType) then return nil, "INVALID_REQUEST" end
      local scene = ProtoEnum.SCENE_TYPE
      if req.sceneType ~= scene.MAIN_LINE and req.sceneType ~= scene.DAILY_COIN then
        if previous then return previous(req, context) end
        return nil, "BATTLE_UNAVAILABLE"
      end
      local key = context and context.sequence
      if key ~= nil and (math.type(key) ~= "integer" or key < 0) then return nil, "INVALID_SEQUENCE" end
      local old = receipts[key]
      if old then
        if not same(old.request, req) then return nil, "REQUEST_CONFLICT" end
        return response(old.result)
      end
      if context and context.resend then return nil, "UNKNOWN_REQUEST" end
      local result, reason = apply(req)
      if not result then return nil, reason end
      if key ~= nil then receipts[key] = {request=copy(req), result=result} end
      return response(result)
    end
  end

  route("PrepareBattleReq", function(req)
    local result, reason = prepare(profile, req, last + 1)
    if not result then return nil, reason end
    last, active = last + 1, result.initData
    return result
  end)
  route("ChallengeStageReq", function(req)
    if not active or req.seqId ~= active.seqId or req.stageId ~= active.stageId
        or req.sceneType ~= active.sceneType or (req.win ~= nil and type(req.win) ~= "boolean")
        or (req.abort ~= nil and type(req.abort) ~= "boolean") then return nil, "INVALID_BATTLE" end
    active = nil
    return {stageId=req.stageId, sceneType=req.sceneType, win=not req.abort and req.win == true,
      info={uin=profile.actor.uin, stageId=req.stageId, sceneType=req.sceneType},
      level=profile.actor.level, exp=profile.actor.exp, firstPass=false,
      FirstItemDrops={}, itemDrops={}, activityDrops={}}
  end)
end

-- Always project from the account, even for callers of the old
-- buildReplies(profile, cards) example. CardInfo alone omits combat bonuses.
function Battle.buildReplies(profile)
  local replies = {}
  Battle.bind(replies, profile)
  return replies
end

return Battle
