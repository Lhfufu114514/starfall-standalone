-- Stored by job enum, not tab index. Only modified jobs need a stored row.
-- The original SealService always receives the four full rows, even on
-- an empty account, because SealData merges by job across slot switches.
local Seals = {}
local INVALID = "INVALID_SEAL"
local function positive(n)
  return math.type(n) == "integer" and n > 0
end

local function open(p, feature)
  local config = TableData.GetConfig(feature, "BaseFeature", true)
  return config and positive(config.level) and (p.actor.level or 0) >= config.level
end

local function jobs()
  local result = {}
  for _, row in pairs(TableData.GetTable("BaseSealJob")) do result[#result+1] = row end
  table.sort(result, function(a,b) return a.id < b.id end)
  return result
end

local function jobConfig(job)
  if not positive(job) then return end
  for _, config in ipairs(jobs()) do if config.job == job then return config end end
end

local function growth(config, index, name)
  return TableData.GetConfig(config.seal_big_id * 1000 + index, name, true)
end

local function info(p, job)
  local row = p.seals and p.seals[tostring(job)]
  local result = {uin=p.actor.uin, job=job, sealIds={}, bigSealLevel=0,
    bigSealQuality=0, bigSealAddUpLevel=0}
  if open(p,10212) then
    if row then
      for i, id in ipairs(row.sealIds) do result.sealIds[i] = id end
    end
    -- Level zero has no costs. At 40 the window expects a usable first
    -- level. Do not grant level or quality bonuses below that gate.
    if open(p,10213) then
      result.bigSealLevel = math.max(1, row and row.bigSealLevel or 0)
      result.bigSealQuality = row and row.bigSealQuality or 0
    end
  end
  return result
end

local function all(p)
  local rows = {}
  for _, config in ipairs(jobs()) do rows[#rows+1] = info(p, config.job) end
  return rows
end

function Seals.combat(p)
  local ids, attrs = {}, {}
  if not open(p,10212) then return ids, attrs end
  for _, row in ipairs(all(p)) do
    for _, id in ipairs(row.sealIds) do ids[#ids+1] = id end
    attrs[#attrs+1] = table.concat({row.job,row.bigSealLevel,row.bigSealQuality,row.bigSealAddUpLevel}, ":")
  end
  return ids, attrs
end

-- Return a canonical list in configured socket order. Reject sparse arrays,
-- duplicate sockets, foreign jobs and IDs that are not actual seal items.
local function slots(config, ids, json)
  if type(ids) ~= "table" or #ids > #config.holes then return end
  local count, bySlot = 0, {}
  for i, id in pairs(ids) do
    if not positive(i) or i > #ids or not positive(id) then return end
    local base = TableData.GetConfig(id,"BaseSeal",true)
    local item = base and TableData.GetConfig(id,"BaseItem",true)
    if not item or item.type ~= ProtoEnum.ITEM_TYPE.SEAL or base.job ~= config.job
        or not positive(base.attr_type) or bySlot[base.attr_type] then return end
    bySlot[base.attr_type], count = id, count+1
  end
  local sorted, has = json.array(), {}
  for _, attr in ipairs(config.holes) do
    local id = bySlot[attr]
    if id then sorted[#sorted+1], has[id] = id, true end
  end
  if #sorted == count and count == #ids then return sorted, has end
end

function Seals.valid(p, json)
  if p.seals == nil then return true end
  if not json.isObject(p.seals) then return false end
  for key, row in pairs(p.seals) do
    local config = jobConfig(tonumber(key))
    if not config or tostring(config.job) ~= key or not json.isObject(row)
        or not json.isArray(row.sealIds) or not slots(config,row.sealIds,json) then return false end
    local level, quality = row.bigSealLevel, row.bigSealQuality
    if math.type(level) ~= "integer" or level < 0 or level > 999
        or math.type(quality) ~= "integer" or quality < 0 or quality > 999
        or math.type(row.bigSealAddUpLevel) ~= "integer" or row.bigSealAddUpLevel ~= 0 then return false end
    local rank = growth(config,quality,"BaseSealBigQualityUp")
    if not rank or level > rank.level_max or not growth(config,level,"BaseSealBigLevelUp") then return false end
    if quality > 0 then
      local previous = growth(config,quality-1,"BaseSealBigQualityUp")
      if not previous or level < previous.level_max then return false end
    end
  end
  return true
end

local function save(p, row, json)
  p.seals = p.seals or {}
  local ids = json.array()
  for i, id in ipairs(row.sealIds) do ids[i] = id end
  p.seals[tostring(row.job)] = {sealIds=ids, bigSealLevel=row.bigSealLevel,
    bigSealQuality=row.bigSealQuality, bigSealAddUpLevel=0}
  return {job=row.job}
end

local function item(id, count, uid)
  return {tupleType=ProtoEnum.TUPLE_TYPE.ITEM,itemId=id,count=count,uid=uid}
end

-- WearSealReq is the entire desired list. Reserve only new sockets and
-- return only displaced stones. A worn stone cannot also fund synthesis.
local function equip(p, request, remove, shared, allocate, now, json)
  local config = jobConfig(request.job)
  if not config then return nil, INVALID end
  local row, requested = info(p,request.job), request.sealIds
  if remove then
    if request.sealId ~= 0 and not positive(request.sealId) then return nil, INVALID end
    requested = {}
    for _, id in ipairs(row.sealIds) do
      if request.sealId ~= 0 and id ~= request.sealId then requested[#requested+1] = id end
    end
    if #requested == #row.sealIds then return nil, INVALID end
  end
  local target, keep = slots(config, requested, json)
  if not target or (not remove and #target == 0) then return nil, INVALID end
  local previous, costs, refunds = {}, {}, {}
  for _, id in ipairs(row.sealIds) do
    previous[id] = true
    if not keep[id] then refunds[#refunds+1] = item(id,1) end
  end
  for _, id in ipairs(target) do
    if not previous[id] then
      -- SealWearInfo cannot retain an expiry. Only reserve permanent
      -- inventory, so equipping a timed copy cannot make it permanent.
      local stack = shared.items.stack(p.items,id)
      if not stack then return nil, "ITEM_NOT_ENOUGH" end
      costs[#costs+1] = item(id,1,stack.itemUid)
    end
  end
  if #costs + #refunds > 0 then
    local batch, reason = shared.wallet.apply(p,costs,refunds,shared,allocate,now)
    if not batch then return nil, reason end
  end
  row.sealIds = target
  return save(p,row,json)
end

local function appendCosts(costs, config)
  if not config or not config.cost or #config.cost == 0 then return false end
  for _, text in ipairs(config.cost) do
    local id, count = text:match("^1:(%d+):(%d+)$")
    id, count = tonumber(id), tonumber(count)
    if not positive(id) or not positive(count) then return false end
    costs[#costs+1] = item(id,count)
  end
  return true
end

local function improve(p, request, breakthrough, shared, allocate, now, json)
  if not open(p,10213) then return nil, "MAIN_SEAL_LOCKED" end
  local config = jobConfig(request.job)
  if not config then return nil, INVALID end
  local row, costs = info(p,request.job), {}
  local rank = growth(config,row.bigSealQuality,"BaseSealBigQualityUp")
  if not rank then return nil, INVALID end
  if breakthrough then
    if row.bigSealLevel ~= rank.level_max then return nil, "SEAL_NOT_READY" end
    if not growth(config,row.bigSealQuality+1,"BaseSealBigQualityUp") then
      return nil, "SEAL_LEVEL_MAX"
    end
    if not appendCosts(costs,rank) then return nil, INVALID end
    row.bigSealQuality = row.bigSealQuality+1
  else
    local target = request.toLevel
    if not positive(target) or target <= row.bigSealLevel then return nil, INVALID end
    if target > rank.level_max then return nil, "SEAL_LEVEL_MAX" end
    -- A long press sends one target. Each step pays the current row,
    -- including the first step after polishing at the previous level cap.
    for level = row.bigSealLevel, target-1 do
      if not appendCosts(costs,growth(config,level,"BaseSealBigLevelUp")) then return nil, INVALID end
    end
    row.bigSealLevel = target
  end
  local batch, reason = shared.wallet.apply(p,costs,{},shared,allocate,now)
  if not batch then return nil, reason end
  return save(p,row,json)
end

-- The stock EquipSeal mutates its cached list before sending the request.
-- Publish detached rows before card notifications, and restore them after
-- rejected writes. Never hand a client callback a list owned by the save.
local function refreshBag()
  if SealData and SealData.GetAllSeals and ActorData and ActorData.GetItems then
    SealData.GetAllSeals(true)
  end
end

function Seals.sync(p)
  if not SealData or not SealData.UpdateSealInfo then return end
  for _, row in ipairs(all(p)) do SealData.UpdateSealInfo(row) end
  refreshBag()
end

local requests = {
  WearSealReq={job=true,sealIds=true}, TakeoffSealReq={job=true,sealId=true},
  CompositeSealReq={sealId=true,count=true,useLucky=true},
  SealBigLevelupReq={job=true,toLevel=true}, SealBigQualityUpReq={job=true},
}

function Seals.publish(p, name, change)
  if requests[name] then Seals.sync(p)
  elseif change and open(p,10212) then refreshBag() end
end

function Seals.rejected(name, session)
  if not requests[name] then return end
  local saved = session and session:read()
  if saved then Seals.sync(saved.profile) end
  -- Neither original panel registers an error callback. Release the
  -- synthesis wait flag or reset the optimistic long-press animation.
  if not (UIMgr and UIMgr.IsWindowOpen and WinResConfig) then return end
  if name == "CompositeSealReq" then
    local window = WinResConfig.SealSynthesisWindow
    if window and UIMgr:IsWindowOpen(window.name) and SealSynthesisWindow then
      SealSynthesisWindow.UpdateInfo()
    end
  elseif name == "SealBigLevelupReq" or name == "SealBigQualityUpReq" then
    local window = WinResConfig.SealWindow
    if window and UIMgr:IsWindowOpen(window.name) and CloseWindow then CloseWindow(window.name) end
  end
end

function Seals.bind(replies, profile, write, json, shared)
  replies.GetSealWearInfoReq = function()
    refreshBag()
    return {wearInfos=all(profile)}
  end
  for name, fields in pairs(requests) do
    local project
    if name ~= "CompositeSealReq" then
      local key = (name == "WearSealReq" or name == "TakeoffSealReq") and "wearInfo" or "info"
      project = function(result, current)
        return {[key]=info(current,result.job)}
      end
    end
    write(name, function(draft, request, _, allocate, now)
      if not open(draft,10212) then return nil, "SEAL_LOCKED" end
      for field in pairs(request) do if not fields[field] then return nil, INVALID end end
      if name == "CompositeSealReq" then
        return shared.sealSynthesis.apply(draft,request,shared,allocate,now,json)
      elseif name == "WearSealReq" or name == "TakeoffSealReq" then
        return equip(draft,request,name=="TakeoffSealReq",shared,allocate,now,json)
      end
      return improve(draft,request,name=="SealBigQualityUpReq",shared,allocate,now,json)
    end,nil,project)
  end
  -- BaseFeature[10214] stays at level 999. It has no confirmed release rules.
  replies.SealBigAddUpReq = function() return nil,"SEAL_AMPLIFY_LOCKED" end
end

return Seals
