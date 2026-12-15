local Teams = {}

local function positive(value)
  return math.type(value) == "integer" and value > 0
end

local function dense(list)
  if type(list) ~= "table" then return false end
  local count = 0
  for key in pairs(list) do
    if not positive(key) then return false end
    count = count + 1
  end
  return count == #list
end

local function validName(name)
  return type(name) == "string" and name ~= "" and utf8.len(name) and not name:find("[%s%c]")
end

local function owned(profile)
  local byId, byUid = {}, {}
  for _, card in ipairs(profile.cards) do
    byId[card.cardId], byUid[card.cardUid] = card, card
  end
  return byId, byUid
end

local function validIds(ids, byId)
  if not dense(ids) then return false end
  local seen = {}
  for _, id in ipairs(ids) do
    if not positive(id) or seen[id] or not byId[id] then return false end
    seen[id] = true
  end
  return true
end

-- A team is an ordered filter over BaseCard IDs. Selecting a tab is local to
-- TeamWindow. The client asks for an empty array when clearing a preset.
local function update(draft, request, rename, json)
  local id, name = request.teamId, request.name
  if not positive(id) or id > TeamData.maxTeamIndex or not validName(name) then
    return nil, "INVALID_TEAM"
  end
  local teams = {}
  for _, row in ipairs(draft.teams) do teams[row.teamId] = row end
  for index = 1, TeamData.maxTeamIndex do
    if index ~= id and name == (teams[index] and teams[index].name or T(10043, index)) then
      return nil, "INVALID_TEAM"
    end
  end
  local team = teams[id] or {teamId=id, uin=draft.actor.uin, cardIds=json.array()}
  if not rename then
    local ids = request.cardIds
    if not validIds(ids, owned(draft)) or #ids > TeamData.GetTeamCardLimitNum() then
      return nil, "INVALID_TEAM"
    end
    team.cardIds = #ids > 0 and ids or json.array()
  end
  if not teams[id] then draft.teams[#draft.teams + 1] = team end
  team.name = name
  return {teamInfo=team}
end

local function allowed(map, pos, job)
  for i, site in ipairs(map.role_site or {}) do
    if site == pos then return (map.role_site_type[i] & (1 << (job - 1))) ~= 0 end
  end
  return false
end

-- Only ordinary stages are handled here. Buildings are arena items, and
-- special arrays and borrowed members have different ownership rules.
local function formation(draft, request, session, json)
  local common = ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON
  local map = session.prepareMap and TableData.GetConfig(session.prepareMap, "BaseMap", true)
  local level = TableData.GetConfig(draft.actor.level, "BasePlayerLevelUp", true)
  local positions = request.cardUid2Pos
  if request.prepareStoreSceneType ~= common or not map or not level or type(positions) ~= "table"
      or (request.buildUid2Pos ~= nil and (type(request.buildUid2Pos) ~= "table" or next(request.buildUid2Pos)))
      or request.specialArray ~= nil then return nil, "INVALID_FORMATION" end
  local _, byUid = owned(draft)
  local used, deployed, jobs, count = {}, {}, {}, 0
  local result = {cardUid2Pos={}, leaderCardId=request.leaderCardId or 0, burstOrderSetting=json.array()}
  for uid, pos in pairs(positions) do
    local card = positive(uid) and byUid[uid]
    local base = card and TableData.GetConfig(card.cardId, "BaseCard", true)
    if not base or not positive(pos) or used[pos] or deployed[card.cardId]
        or not allowed(map, pos, base.type) then return nil, "INVALID_FORMATION" end
    count = count + 1
    used[pos], deployed[card.cardId], jobs[uid] = true, true, base.type
    -- JSON object keys are decimal strings, even when an int64 UID is 1.
    result.cardUid2Pos[tostring(uid)] = pos
  end
  if count == 0 or count > level.arrange_num
      or (result.leaderCardId ~= 0 and not deployed[result.leaderCardId]) then
    return nil, "INVALID_FORMATION"
  end
  local orders = request.burstOrderSetting or {}
  if not dense(orders) then return nil, "INVALID_FORMATION" end
  local ordered, groups = {}, {}
  for _, group in ipairs(orders) do
    if type(group) ~= "table" or not positive(group.job) or groups[group.job]
        or not dense(group.cardList) then return nil, "INVALID_FORMATION" end
    groups[group.job] = true
    for _, uid in ipairs(group.cardList) do
      if ordered[uid] or jobs[uid] ~= group.job then return nil, "INVALID_FORMATION" end
      ordered[uid] = true
    end
    if #group.cardList > 0 then
      table.insert(result.burstOrderSetting, {job=group.job, cardList=group.cardList})
    end
  end
  draft.commonFormation = result
  return {}
end

local function prepare(profile, request, session)
  local scene = ProtoEnum.SCENE_TYPE
  local stage = positive(request.stageId) and TableData.GetConfig(request.stageId, "BaseStage", true)
  if not session or request.prepareStoreSceneType ~= scene.PREPARE_STORE_COMMON
      or request.sceneType ~= scene.MAIN_LINE or not stage or not stage.map_id
      or stage.chapter_type ~= request.sceneType then return nil, "INVALID_FORMATION" end
  session.prepareMap = stage.map_id
  local saved = profile.commonFormation
  if not saved then return {} end
  local info = {uin=profile.actor.uin, sceneType=request.sceneType, stageId=request.stageId,
    cardUid2Pos={}, buildUid2Pos={}, leaderCardId=saved.leaderCardId, burstOrderSetting=saved.burstOrderSetting}
  for uid, pos in pairs(saved.cardUid2Pos) do info.cardUid2Pos[tonumber(uid)] = pos end
  return {info=info}
end

function Teams.valid(profile, json)
  if not profile.teams then return true end
  local byId, byUid = owned(profile)
  local seen = {}
  for _, team in ipairs(profile.teams) do
    if not json.isObject(team) or not positive(team.teamId) or seen[team.teamId]
        or team.uin ~= profile.actor.uin or not validName(team.name)
        or not json.isArray(team.cardIds) or not validIds(team.cardIds, byId) then return false end
    seen[team.teamId] = true
  end
  local saved = profile.commonFormation
  if saved == nil then return true end
  if not json.isObject(saved) or not json.isObject(saved.cardUid2Pos)
      or not json.isArray(saved.burstOrderSetting) then return false end
  local used, deployed = {}, {}
  for key, pos in pairs(saved.cardUid2Pos) do
    local uid = tonumber(key)
    if not positive(uid) or tostring(uid) ~= key or not byUid[uid] or not positive(pos)
        or used[pos] or deployed[byUid[uid].cardId] then return false end
    deployed[byUid[uid].cardId], used[pos] = true, true
  end
  for _, group in ipairs(saved.burstOrderSetting) do
    if not json.isObject(group) or not positive(group.job) or not json.isArray(group.cardList) then return false end
    for _, uid in ipairs(group.cardList) do
      if not positive(uid) or not saved.cardUid2Pos[tostring(uid)] then return false end
    end
  end
  return next(used) ~= nil and (saved.leaderCardId == 0 or deployed[saved.leaderCardId] == true)
end

function Teams.bind(replies, profile, write, json)
  replies.GetCardAllTeamReq = function() return {teams=profile.teams} end
  write("SetCardTeamReq", function(draft, request) return update(draft, request, false, json) end)
  write("ChangeCardTeamNameReq", function(draft, request) return update(draft, request, true, json) end)
  replies.GetStagePrepareInfoReq = function(request, context)
    return prepare(profile, request, context.session)
  end
  write("SaveStagePrepareInfoReq", function(draft, request, session)
    return formation(draft, request, session, json)
  end)
  replies.ExitStagePrepareReq = function(request, context)
    if request.sceneType ~= ProtoEnum.SCENE_TYPE.MAIN_LINE then return nil, "INVALID_FORMATION" end
    context.session.prepareMap = nil
    return {}
  end
end

Teams.formation = formation
return Teams
