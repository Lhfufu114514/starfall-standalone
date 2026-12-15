-- The original Unity battle scene owns simulation and presentation. This bridge
-- supplies guild-only start data, validates the live scene and stores its result.
local Battle = {}
local INVALID = "GUILD_BATTLE_INVALID"

local function positive(n)
  return math.type(n) == "integer" and n > 0
end

local function supported(scene)
  return scene == 32 or (positive(scene) and scene >= 51 and scene <= 54)
end

local function copy(t)
  local out = {}
  for key, value in pairs(t) do out[key] = value end
  return out
end

-- D415 treats UIDs below 10000 as grids and allocates monsters and summons
-- from 10000 and 110000. The roster is sorted by position before saving.
-- Only the live and replay projections use this per-battle namespace. The
-- saved formation, borrowed cards, practice records and bonus keep card UIDs.
local function sceneUid(actor, unit, index)
  if unit.uin ~= actor.uin then return unit.uid end
  return 1000000 + index
end

local function sceneActor(actor)
  local out, uids = copy(actor), {}
  out.unitList, out.burstOrderSetting = {}, {}
  for i, unit in ipairs(actor.unitList) do
    local id = sceneUid(actor, unit, i)
    uids[unit.uid], out.unitList[i] = id, copy(unit)
    out.unitList[i].uid = id
  end
  for i, group in ipairs(actor.burstOrderSetting or {}) do
    local cards = {}
    for j, uid in ipairs(group.cardList) do cards[j] = uids[uid] end
    out.burstOrderSetting[i] = {job=group.job, cardList=cards}
  end
  return out
end

-- A replay needs exactly the same random tape as the first run. Store its
-- sequence id once instead of writing thousands of numbers into each receipt.
local function expand(init)
  local out = copy(init)
  out.actorLeft = sceneActor(init.actorLeft)
  local state, seeds = init.seqId & 0x7fffffff, {}
  for i = 1, 4096 do
    state = (1664525 * state + 1013904223) & 0xffffffff
    seeds[i] = 1 + ((state >> 8) % 10000)
  end
  out.randomSeeds = seeds
  return out
end

local function units(p, rows, positions, shared, json)
  local roster = json.array()
  for _, row in ipairs(rows) do
    local pos = positions[tostring(row.cardUid)]
    if pos then
      local owner = row.uin and row.uin ~= p.actor.uin and shared.guild.loanProfile(row) or p
      local card, stats = shared.card(owner, row.cardId)
      if not card or row.cardUid ~= card.cardUid then return end
      -- BattleUnit reads actorLeft bonuses for the player's own UIN only.
      -- A borrowed NPC has its own level-one profile and no equipment.
      local hp = stats[ProtoEnum.ATTR_ID.MAX_HP]
      if not positive(hp) then return end
      local skills = json.array()
      for id, level in pairs(card.skill2Level) do
        skills[#skills+1] = {skillId=tonumber(id), level=level}
      end
      table.sort(skills, function(a,b) return a.skillId < b.skillId end)
      roster[#roster+1] = {uid=row.cardUid, id=row.cardId, uin=owner.actor.uin, pos=pos, level=card.level,
        quality=card.quality, grade=card.grade, fashionId=card.fashionId, skillLevels=skills,
        hp=hp, maxHp=hp, badgeSuitIds=card.badgeSuitIds, badgeAttributes=card.badgeAttributes}
    end
  end
  table.sort(roster, function(a,b) return a.pos < b.pos end)
  return roster
end

local function prepareWar(init, req, data, view, json)
  if not view.inGuild or view.schedule.state ~= 2 or view.schedule.seasonId ~= data.season then return end
  local boss, player = view.progress.allBoss[data.index], view.actorGuildWar
  local war = req.guildWarData
  local bonus = data.bonus
  if not boss or boss.locked or boss.stageId ~= req.stageId or not war or war.round ~= boss.round
      or (war.compensateUid or 0) ~= (bonus and bonus.compensateUid or 0) then return end
  local borrowed = json.array()
  for _, unit in ipairs(init.actorLeft.unitList) do
    if unit.uin ~= init.actorLeft.uin then
      borrowed[#borrowed+1] = {cardId=unit.id,cardUid=unit.uid,uin=unit.uin}
    end
  end
  if #borrowed > TableData.GetConfig(70011410,"BaseFixed").int_value or #borrowed == #init.actorLeft.unitList then return end
  if bonus then
    if #bonus.cardInfos ~= #init.actorLeft.unitList then return end
    local required = {}
    for _, card in ipairs(bonus.cardInfos) do required[card.cardUid]=true end
    for _, unit in ipairs(init.actorLeft.unitList) do if not required[unit.uid] then return end end
  elseif not init.simulate then
    if player.fightCount >= TableData.GetConfig(70011405,"BaseFixed").int_value then return end
    for _, unit in ipairs(init.actorLeft.unitList) do
      local used = unit.uin == init.actorLeft.uin and player.usedSelfCardIds or player.usedAssistCardIds
      for _, id in ipairs(used) do if unit.id == id then return end end
    end
  end
  local skills, seen = json.array(), {}
  for _, row in ipairs(war.guildWarSkills or {}) do
    local level = player.skill2Level[row.skillId]
    if not level or level ~= row.level or seen[row.skillId] or #skills >= 3 then return end
    skills[#skills+1], seen[row.skillId] = {skillId=row.skillId, level=level}, true
  end
  init.guildWarData = {round=boss.round, guildWarSkills=skills, assistCardInfos=borrowed,
    compensateUid=bonus and bonus.compensateUid or 0,compensateTime=bonus and bonus.compensateTime or 0}
  for i, state in ipairs(boss.bossStates) do
    if not state.id or not state.position then return end
    init.actorRight.unitList[i] = {id=state.id, pos=state.position, hp=state.hp, maxHp=state.maxHp}
  end
  return true
end

local function start(p, req, session, allocate, now, shared, json, view)
  local data = session.guildPrepare
  local stage = data and TableData.GetConfig(data.stage, "BaseStage", true)
  if not data or not stage or req.stageId ~= data.stage or req.sceneType ~= data.scene
      or data.guild ~= shared.guild.identity(p) or stage.chapter_type ~= data.scene
      or data.simulate ~= (req.simulate == true) or req.quickBattle or next(stage.cost or {})
      or not stage.monster_group_list or #stage.monster_group_list ~= 1 or not positive(stage.limit_frame)
      or (p.clock and now < p.clock.seen) then return nil, INVALID end
  local war = data.scene == 32
  local common = ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON
  if req.prepareStoreSceneType ~= (war and 32 or common) then return nil, "INVALID_FORMATION" end
  if data.bonus then
    local valid = false
    if p.guild.war and shared.clock:key("day",now)==data.day then
      for _, b in ipairs(p.guild.war.extra or {}) do
        if data.bonus.compensateUid==b.compensateUid then valid=true end
      end
    end
    if not valid then return nil, INVALID end
  end
  local form, input = war and shared.guild.roster(p) or {cards=p.cards, actor=p.actor}, copy(req)
  input.prepareStoreSceneType = common
  local valid, code = shared.teams.formation(form, input, {prepareMap=data.map}, json)
  if not valid then return nil, code end
  local saved = form.commonFormation
  local own = units(p, form.cards, saved.cardUid2Pos, shared, json)
  if not own or #own == 0 then return nil, INVALID end
  local init = {seqId=allocate(), stageId=stage.id, sceneType=data.scene, limitFrame=stage.limit_frame,
    mapId=stage.map_id, quickBattle=false, simulate=data.simulate, specialBattleIndex=0,
    actorLeft={uin=p.actor.uin, unitList=own, leaderCardId=saved.leaderCardId,
      attrItemIds=p.actor.attrItemIds, handBookGrowId=p.actor.activeHandBookGrowId or 0,
      burstOrderSetting=saved.burstOrderSetting},
    actorRight={uin=0, monsterGroupId=stage.monster_group_list[1], unitList=json.array()}}
  if shared.seals then
    init.actorLeft.allSealIds, init.actorLeft.sealBigAttrs = shared.seals.combat(p)
  end
  if war and not prepareWar(init, req, data, view({}, {now=now}), json) then return nil, INVALID end
  if war then p.guild.formation=saved else p.commonFormation=saved end
  -- Simulated runs finish entirely in BattleMgr. Starting a new run retires
  -- any unfinished one without creating a record, score, reward or victory.
  p.guild.activeBattle = not init.simulate and {
    init=init, guildUid=data.guild, seasonId=data.season, stamp=now} or nil
  return {initData=init}
end

-- BattleControl sends this message once after stopping frame updates. Inspect
-- the frozen live objects, never a reported score, item list or a claimed win.
local function resolve(active, req, json)
  local init = active.init
  local finish = req.battleData
  if not BattleData or not BattleScene or not BattleControl or not BattleMgr or BattleMgr.isPlayback
      or BattleData.simulate or not finish or not finish.initData or finish.initData ~= BattleData.savedInitData
      or BattleData.battleUid ~= init.seqId or BattleData.stageType ~= init.sceneType
      or BattleData.stageId ~= init.stageId or finish.initData.seqId ~= init.seqId
      or finish.totalFrame ~= BattleControl.curFixedFrame or (not req.abort and not positive(finish.totalFrame))
      or (not req.abort and not BattleScene.IsBattleOver()) then return end
  local won = not req.abort and BattleScene.IsBattleWin() == true
  if not req.abort and won ~= req.win then return end
  local result = {guildUid=active.guildUid, seasonId=active.seasonId, battleUid=init.seqId,
    stageId=init.stageId, leaderCardId=init.actorLeft.leaderCardId, units=json.array(),
    cardIds=json.array(), bossStates=json.array(), damageHp=0}
  local left, right = {}, {}
  for i, unit in ipairs(init.actorLeft.unitList) do
    left[sceneUid(init.actorLeft, unit, i)] = unit
  end
  for _, row in ipairs(init.actorRight.unitList) do right[row.pos]=row end
  local n = 0
  for _, unit in ipairs(BattleScene.GetAllUnit()) do
    if unit.summonId == nil and unit.camp == BATTLE_CAMP_FLAG.LEFT and not unit.isBuilding then
      local entry = left[unit.uid]
      if not entry or unit.originId ~= entry.id then return end
      left[unit.uid], n = nil, n+1
      result.units[n] = {cardUid=entry.uid, pos=entry.pos, damage=math.tointeger(unit.damageRecord)}
      if entry.uin == init.actorLeft.uin then
        result.cardIds[#result.cardIds+1] = entry.id
      else
        result.borrowed=result.borrowed or json.array()
        result.borrowed[#result.borrowed+1]=entry.id
      end
    elseif unit.summonId == nil and unit.camp == BATTLE_CAMP_FLAG.RIGHT and init.sceneType == 32 then
      local max = math.tointeger(unit:GetAttr(ATTR_ENUM.max_hp))
      local hp = math.tointeger(unit:GetHp())
      local pos = unit.positionIndex
      if not hp or not positive(max) or not positive(pos) or not positive(unit.originId) then return end
      hp = math.max(0,math.min(hp,max))
      local old = right[pos]
      if old and old.id ~= unit.originId then return end
      result.damageHp = result.damageHp + (old and old.hp or max) - hp
      right[pos] = nil
      result.bossStates[#result.bossStates+1] = {uid=unit.uid,id=unit.originId,position=pos,hp=hp,maxHp=max}
    end
  end
  if next(left) then return end
  for _, old in pairs(right) do
    if old.hp ~= 0 then return end
    result.bossStates[#result.bossStates+1] = {id=old.id,position=old.pos,hp=0,maxHp=old.maxHp}
  end
  if init.sceneType == 32 then
    local cfg = TableData.GetConfig(init.stageId, "BaseStage")
    result.damageHp = math.max(0,result.damageHp) // (cfg.share_hp_count or 1)
    result.usedBonus = init.guildWarData.compensateUid
    if won and result.usedBonus==0 and init.limitFrame>finish.totalFrame then
      local cards = json.array()
      for i,unit in ipairs(init.actorLeft.unitList) do
        cards[i]={cardUid=unit.uid,uin=unit.uin,cardId=unit.id,level=unit.level,grade=unit.grade,
          quality=unit.quality,fashionId=unit.fashionId,position=unit.pos}
      end
      result.bonus={compensateUid=init.stageId,compensateTime=(init.limitFrame-finish.totalFrame+29)//30,
        uin=init.actorLeft.uin,cardInfos=cards,leaderCardId=init.actorLeft.leaderCardId,
        burstOrderSetting=init.actorLeft.burstOrderSetting}
    end
  end
  return result, won
end

local function complete(snapshot)
  local battleData = copy(snapshot.data)
  battleData.initData = expand(snapshot.init)
  return battleData
end

function Battle.bind(replies, p, write, json, shared)
  local previousStart, previousFinish, previousRecord = replies.PrepareBattleReq, replies.ChallengeStageReq, replies.GetBattleRecordReq
  local view = replies.GetGuildWarAllInfoReq
  write("PrepareBattleReq", function(draft, req, session, allocate, now)
    return start(draft, req, session, allocate, now, shared, json, view)
  end, nil, function(r) return {initData=expand(r.initData), initMd5=""} end)
  local prepare = replies.PrepareBattleReq
  replies.PrepareBattleReq = function(req, ctx)
    if supported(req.sceneType) then
      local response, code, after, saved = prepare(req, ctx)
      if response and not saved.replayed then ctx.session.guildBattleSeq = response.initData.seqId end
      return response, code, after, saved
    end
    if previousStart then return previousStart(req, ctx) end
    return nil, "BATTLE_UNAVAILABLE"
  end

  -- The unchanged dispatcher calls these handlers synchronously. Use the
  -- request's stable battle identity for the receipt, keeping random tapes,
  -- native object references and protobuf bytes out of the JSON parameters.
  local incoming
  write("ChallengeStageReq", function(draft, key, session, _, now)
    local g = draft.guild
    local active = g and g.activeBattle
    if not active or active.guildUid ~= g.current or active.stamp > now or key.seqId ~= session.guildBattleSeq
        or active.init.seqId ~= key.seqId or active.init.stageId ~= key.stageId
        or active.init.sceneType ~= key.sceneType then return nil, INVALID end
    local result, won = resolve(active, incoming, json)
    if not result then return nil, INVALID end
    local data = copy(incoming.battleData)
    data.initData = nil
    local row = {init=active.init, data=data, win=won, stamp=now}
    if not key.abort then
      local record, reason = shared.guild.recordBattle(draft, result, now, shared, json)
      if not record then return nil, reason end
      if key.sceneType == 32 then
        row.extraTime=record.extraTime
        g.replays = g.replays or {}
        g.replays[tostring(key.seqId)] = row
      end
    end
    g.activeBattle=nil
    return row
  end, nil, function(r, profile)
    return {sceneType=r.init.sceneType, stageId=r.init.stageId, win=r.win, firstPass=false,
      level=profile.actor.level, exp=profile.actor.exp, battleData=complete(r),
      FirstItemDrops={}, itemDrops={}, activityDrops={}, extData=r.extraTime and
        require("pb").encode("GuildWarBattleResult",{compensateTime=r.extraTime,bossDeadBefore=false}) or ""}
  end)
  local finish = replies.ChallengeStageReq
  replies.ChallengeStageReq = function(req, ctx)
    if not supported(req.sceneType) then
      if previousFinish then return previousFinish(req, ctx) end
      return nil, "BATTLE_UNAVAILABLE"
    end
    if req.abort ~= nil and type(req.abort) ~= "boolean" then return nil, INVALID end
    incoming=req
    local response, code, after, saved = finish({seqId=req.seqId,sceneType=req.sceneType,
      stageId=req.stageId,abort=req.abort == true}, ctx)
    incoming=nil
    return response, code, after, saved
  end
  replies.GetBattleRecordReq = function(req, ctx)
    local row = p.guild and p.guild.replays and p.guild.replays[tostring(req.battleUid)]
    if not row or row.init.seqId ~= req.battleUid or p.guild.current == 0 then
      if previousRecord then return previousRecord(req, ctx) end
      return nil, "GUILD_NO_RECORD"
    end
    local data = require("pb").encode("BattleCompleteData", complete(row))
    if not data then return nil, INVALID end
    return {record={battleUid=req.battleUid, battleSeqId=req.battleUid, uin=p.actor.uin,
      targetId=row.init.stageId, sceneType=row.init.sceneType, win=row.win, stamp=row.stamp, data=data}}
  end
end

local function validInit(t, json)
  return json.isObject(t) and positive(t.seqId) and supported(t.sceneType) and positive(t.stageId)
    and positive(t.mapId) and positive(t.limitFrame) and json.isObject(t.actorLeft)
    and json.isArray(t.actorLeft.unitList) and #t.actorLeft.unitList > 0 and json.isObject(t.actorRight)
    and json.isArray(t.actorRight.unitList) and positive(t.actorRight.monsterGroupId)
end

function Battle.valid(p, json)
  local g = p.guild
  if g == nil then return true end
  if not json.isObject(g) then return false end
  local b = g.activeBattle
  if b ~= nil and (not json.isObject(b) or not positive(b.guildUid) or not positive(b.stamp)
      or not validInit(b.init,json) or b.init.simulate ~= false) then return false end
  if g.replays ~= nil then
    if not json.isObject(g.replays) then return false end
    for key, row in pairs(g.replays) do
      if not json.isObject(row) or not positive(row.stamp) or type(row.win) ~= "boolean"
          or not validInit(row.init,json) or row.init.sceneType ~= 32 or not json.isObject(row.init.guildWarData)
          or key ~= tostring(row.init.seqId)
          or not json.isObject(row.data) or not positive(row.data.totalFrame) then return false end
    end
  end
  return true
end

return Battle
