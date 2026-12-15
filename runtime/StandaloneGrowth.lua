-- Persist choices and paid upgrades. All client-facing combat fields are
-- derived again from the same record on login, mutation and receipt replay.
local Growth = {}

local function positive(n)
  return math.type(n) == "integer" and n > 0
end

local function cfg(name, id)
  return TableData.GetConfig(id, name, true)
end

local function find(profile, id)
  if not positive(id) then return end
  for _, member in ipairs(profile.cards) do
    if member.cardId == id then return member end
  end
end

local function decimalMap(value, json)
  if value == nil then return true end
  if not json.isObject(value) then return false end
  for key, n in pairs(value) do
    local id = tonumber(key)
    if not positive(id) or tostring(id) ~= key or not positive(n) then return false end
  end
  return true
end

function Growth.valid(profile, json)
  local seen = {}
  for _, row in ipairs(profile.cards or {}) do
    if seen[row.cardId] or (row.fashionId ~= nil and not positive(row.fashionId))
        or not decimalMap(row.skill2Level, json) or not decimalMap(row.ownFashionIds, json)
        or (row.handBookReward ~= nil and type(row.handBookReward) ~= "boolean") then return false end
    seen[row.cardId] = true
  end
  return true
end

local function skills(row, base)
  local levels, bonus = {}, {}
  -- Grade passives have max_level 0 in BaseSkill but use the level-1 row.
  for _, id in ipairs({base.normal_skill, base.special_skill, base.burst_skill}) do
    if positive(id) then levels[id] = 1 end
  end
  if positive(base.leader_skill) then
    local leader = cfg("BaseSkill", base.leader_skill)
    if leader and leader.unlock_quality_level and row.quality >= leader.unlock_quality_level then
      levels[base.leader_skill] = 1
    end
  end
  for grade = 1, row.grade do
    local unlock = assert(cfg("BaseCardGradeUp", row.cardId * 1000 + grade))
    local id = unlock.unlock_skill_id
    if positive(id) then
      levels[id] = 1
      local effect = assert(cfg("BaseSkillLevelUp", id * 1000 + 1))
      for _, text in ipairs(effect.set_skill_level or {}) do
        local key, extra = text:match("^(%d+):(%d+)$")
        key, extra = tonumber(key), tonumber(extra)
        bonus[key] = math.max(bonus[key] or 0, extra)
      end
    end
  end
  for key, lv in pairs(row.skill2Level or {}) do levels[tonumber(key)] = lv end
  return levels, bonus
end

local function outfits(row, profile, base)
  local owned = {[base.fashion_id]=profile.actor.createStamp}
  for k, stamp in pairs(row.ownFashionIds or {}) do owned[tonumber(k)] = stamp end
  return owned
end

local function combatParams(profile, shared)
  local params = {handBookGrowId=profile.actor.activeHandBookGrowId or 0,
    attrItemIds=profile.actor.attrItemIds}
  -- NPC loan projections have no account level or personal seal slots.
  if shared.seals and profile.actor.level then
    params.allSealIds, params.sealBigAttrs = shared.seals.combat(profile)
  end
  return params
end

local function projectOne(profile, row, shared, params)
  local base = assert(cfg("BaseCard", row.cardId))
  assert(row.grade <= base.grade_max and row.quality <= base.quality_max)
  local owned = outfits(row, profile, base)
  local face = row.fashionId or base.fashion_id
  assert(owned[face] and cfg("BaseFashion", face).card_id == row.cardId)
  local card = {
    uin=profile.actor.uin, cardUid=row.cardUid, cardId=row.cardId,
    level=row.level, grade=row.grade, quality=row.quality, exp=row.exp,
    focus=row.focus == true, handBookReward=row.handBookReward == true,
    fashionId=face, ownFashionIds=owned, skillUpFinishStamp={},
  }
  if shared.story and shared.story.rewardFlag then card.handBookReward = shared.story.rewardFlag(row) end
  card.skill2Level, card.gradeUpSkills = skills(row, base)
  -- D415 windows add seal, handbook, item and badge modifiers to this base.
  -- Compute the complete result separately for power and the battle scene.
  card.attributes = CardData.CalculatorCardAttr(card, {})
  assert(card.attributes[ProtoEnum.ATTR_ID.MAX_HP] > 0)
  shared.badges.project(profile, card)
  local modified = #card.badgeAttributes > 0 or params.handBookGrowId > 0 or next(params.attrItemIds or {})
    or next(params.allSealIds or {}) or next(params.sealBigAttrs or {})
  local stats = modified and CardData.CalculatorCardAttr(card, params) or card.attributes
  local weights, total = TableData.GetTable("BaseAttribute"), 0
  for id, value in pairs(stats) do total = total + value * weights[id].power end
  card.power = math.floor(total / 10000)
  return card, stats
end

function Growth.card(profile, id, shared)
  local row = find(profile, id)
  if row then return projectOne(profile, row, shared, combatParams(profile, shared)) end
end

function Growth.project(profile, shared)
  local cards, all = {}, {}
  local params = combatParams(profile, shared)
  for i, row in ipairs(profile.cards) do
    local card = projectOne(profile, row, shared, params)
    cards[i] = card
    for id, stamp in pairs(card.ownFashionIds) do all[id] = stamp end
  end
  return cards, all
end

local function indexBy(rows, key)
  local result = {}
  for _, row in ipairs(rows) do result[row[key]] = row end
  return result
end

function Growth.start(shared, saved, cards, fashions)
  shared.lastCards = indexBy(cards, "cardUid")
  shared.lastBadges = indexBy(saved.profile.badges, "badgeUid")
  shared.lastSeals = saved.profile.seals
  shared.lastFashions = fashions
  shared.badgeSyncKey = saved.revision
end

local function same(a,b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  for k,v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

function Growth.sync(saved, cards, fashions, shared, push)
  local updated, deleted, list = {}, {}, indexBy(cards, "cardUid")
  -- Seal bonuses live outside CardInfo. A changed job must refresh every
  -- member of that job even if integer power rounds to the same value.
  local previous, seals = shared.lastSeals or {}, saved.profile.seals or {}
  local changedJobs = {}
  for job, row in pairs(previous) do if not same(row, seals[job]) then changedJobs[job] = true end end
  for job in pairs(seals) do if not previous[job] then changedJobs[job] = true end end
  for _, card in ipairs(cards) do
    local old = shared.lastCards[card.cardUid]
    -- The stock focus button toggles its own card reference on success.
    if old then old.focus = card.focus end
    if not same(card, old) or (next(changedJobs) and changedJobs[tostring(cfg("BaseCard", card.cardId).type)]) then
      updated[#updated+1] = card
    end
  end
  for uid in pairs(shared.lastCards) do if not list[uid] then deleted[#deleted+1] = uid end end
  local additions = {}
  for _, badge in ipairs(saved.profile.badges) do
    if not shared.lastBadges[badge.badgeUid] then additions[#additions+1] = badge end
  end
  local changedFashions = not same(fashions, shared.lastFashions)
  Growth.start(shared, saved, cards, fashions)
  if #additions > 0 then
    push("NewBadgeNotify", {badges=shared.badges.list({badges=additions}), syncKey=saved.revision})
  end
  if changedFashions then push("GetAllCardFashionRsp", {ownFashions=fashions}) end
  if #updated > 0 or #deleted > 0 then
    for _, card in ipairs(updated) do
      if CardMgr and CardMgr.cardInfoData and CardMgr.cardInfoData.cardUid == card.cardUid then
        CardMgr.cardInfoData = card
      end
    end
    push("CardUpdateNotify", {addCardList=updated, delCardUidList=deleted, syncKey=saved.revision})
  end
end

local function tuple(id, count, uid)
  return {tupleType=ProtoEnum.TUPLE_TYPE.ITEM, itemId=id, count=count, uid=uid}
end

local function parseCosts(cost)
  if type(cost) ~= "table" or #cost == 0 then return end
  local result = {}
  for i, text in ipairs(cost) do
    local id, count = text:match("^1:(%d+):(%d+)$")
    if not positive(tonumber(id)) or not positive(tonumber(count)) then return end
    result[i] = tuple(tonumber(id), tonumber(count))
  end
  return result
end

local function debit(profile, costs, shared, allocate, now)
  if not costs then return nil, "INVALID_GROWTH" end
  return shared.wallet.apply(profile, costs, {}, shared, allocate, now)
end

local function level(d, r, row, base, shared, allocate, now)
  -- A tap chooses the next exact cost. A hold sends the total for several
  -- levels. Never accept a partial step or let a batch cross a quality cap.
  local offered = r.itemUid2Count
  if type(offered) ~= "table" then return nil, "INVALID_GROWTH" end
  local uid, amount = next(offered)
  if not positive(uid) or not positive(amount) or next(offered, uid) then return nil, "INVALID_GROWTH" end
  local stack = shared.items.find(d.items, uid)
  if not stack then return nil, "ITEM_NOT_EXIST" end
  local fixed = cfg("BaseFixed",70010006)
  local coin, item = fixed.array_value:match("^(%d+)|(%d+)$")
  coin, item = tonumber(coin), tonumber(item)
  if stack.itemId ~= item then return nil, "INVALID_GROWTH" end
  local per = tonumber(cfg("BaseItem",item).effect_value)
  if not positive(per) then return nil, "INVALID_GROWTH" end
  local cap = cfg("BaseCardQualityUp", row.cardId*1000 + row.quality).card_level_max
  local left, money, lv, xp = amount, 0, row.level, row.exp
  while left > 0 do
    if lv >= cap then return nil, "MEMBER_CAP" end
    local step = cfg("BaseCardLevelUpCost", base.grow_cost_model_id*1000 + lv)
    if not step or step.next_exp <= xp or not positive(step.cost_money) then return nil, "INVALID_GROWTH" end
    local need = (step.next_exp - xp + per - 1) // per
    if left < need then return nil, "INVALID_GROWTH" end
    money, left = money + need*step.cost_money, left-need
    lv, xp = lv+1, xp+need*per-step.next_exp
  end
  local ok, err = debit(d,{tuple(item,amount,uid),tuple(coin,money)},shared,allocate,now)
  if not ok then return nil,err end
  row.level, row.exp = lv, xp
  return true
end

local function breach(d, r, row, base, shared, allocate, now)
  if row.quality >= base.quality_max then return nil,"MEMBER_CAP" end
  local index = row.cardId*1000+row.quality
  local current, target = cfg("BaseCardQualityUp", index), cfg("BaseCardQualityUp", index+1)
  if not target or row.level ~= current.card_level_max then return nil,"INVALID_GROWTH" end
  -- The next quality starts at displayed level 1. Boundary rows have
  -- next_exp=0 and cannot be advanced by spending experience items.
  local nextLevel = cfg("BaseCardLevelUp", base.grow_model_id*1000+row.level+1)
  if not nextLevel or nextLevel.level_show ~= 1 then return nil,"INVALID_GROWTH" end
  local ok, err = debit(d,parseCosts(current.cost),shared,allocate,now)
  if not ok then return nil, err end
  row.quality, row.level, row.exp = row.quality+1, row.level+1, 0
  local id = target.unlock_fashion_id
  if positive(id) and id ~= base.fashion_id then
    if cfg("BaseFashion",id).card_id ~= row.cardId then return nil,"INVALID_FASHION" end
    row.ownFashionIds = row.ownFashionIds or {}
    row.ownFashionIds[tostring(id)] = row.ownFashionIds[tostring(id)] or now
  end
  return true
end

local function skill(d, r, row, base, shared, allocate, now)
  local id = r.skillId
  if not positive(id) then return nil,"INVALID_SKILL" end
  local allowed = id == base.normal_skill or id == base.special_skill or id == base.burst_skill
  for _, extra in ipairs(base.grow_skill_ids or {}) do if extra == id then allowed=true end end
  if not allowed then return nil,"INVALID_SKILL" end
  local config = cfg("BaseSkill", id)
  local current = skills(row,base)[id] or 0
  if not config or current >= config.max_level then return nil,"INVALID_SKILL" end
  local step = cfg("BaseSkillLevelUp", id*1000+current+1)
  if not step or row.quality < math.max(step.need_quality_level or 0,config.unlock_quality_level or 0) then
    return nil,"INVALID_SKILL"
  end
  local ok, err = debit(d,parseCosts(step.cost),shared,allocate,now)
  if not ok then return nil,err end
  row.skill2Level = row.skill2Level or {}
  row.skill2Level[tostring(id)] = current+1
  return true
end

local function gradeCosts(d, base, row, shared, now)
  local config = cfg("BaseCardGradeUp",row.cardId*1000+row.grade)
  local plan = config and parseCosts(config.cost)
  if not plan then return end
  local costs = {}
  for _, cost in ipairs(plan) do
    local source = cfg("BaseItem",cost.itemId)
    if not source then return end
    if source.type ~= 104 then
      costs[#costs+1] = cost
    else
      if cost.itemId ~= base.convert_item then return end
      local need = cost.count
      local own = math.min(need,shared.items.count(d.items,cost.itemId,now))
      if own > 0 then costs[#costs+1] = tuple(cost.itemId, own) end
      need = need - own
      if need > 0 then
        local ids = {}
        for _, item in ipairs(d.items) do
          local attr = cfg("BaseItem", item.itemId)
          if attr and attr.type == 103 then
            for star in (attr.effect_value or ""):gmatch("[^|]+") do
              if tonumber(star) == base.star then ids[item.itemId] = true end
            end
          end
        end
        local sorted = {}
        for id in pairs(ids) do sorted[#sorted+1] = id end
        table.sort(sorted)
        for _, id in ipairs(sorted) do
          local used = math.min(need,shared.items.count(d.items,id,now))
          if used > 0 then costs[#costs+1] = tuple(id, used) end
          need = need-used
        end
        if need > 0 then return nil,"ITEM_NOT_ENOUGH" end
      end
    end
  end
  return costs
end

local function awaken(multi)
  return function(d, r, row, base, shared, allocate, now)
    if row.grade >= base.grade_max then return nil,"MEMBER_CAP" end
    local start = row.grade
    repeat
      local costs, err = gradeCosts(d,base,row,shared,now)
      if costs then
        local paid
        paid, err = debit(d,costs,shared,allocate,now)
        if not paid and not err then return nil,"INVALID_GROWTH" end
      elseif not err then return nil,"INVALID_GROWTH" end
      if err then
        if err == "ITEM_NOT_ENOUGH" and row.grade > start then break end
        return nil,err
      end
      row.grade = row.grade + 1
    until not multi or row.grade == base.grade_max
    return true
  end
end

local function changeFashion(d,r,row,base)
  if not positive(r.fashionId) or not outfits(row,d,base)[r.fashionId] then return nil,"INVALID_FASHION" end
  local clothing = cfg("BaseFashion",r.fashionId)
  if not clothing or clothing.card_id ~= row.cardId then return nil,"INVALID_FASHION" end
  row.fashionId = r.fashionId
  return true
end

local function update(result, profile, request, shared, saved)
  local card = shared.card(profile,result.cardId)
  local info = {cardId=card.cardId, basic={[1]=card.level,[2]=card.quality,[5]=card.grade,
      [6]=card.power,[7]=card.exp,[8]=card.fashionId}, attributes=card.attributes,
      skill2Level=card.skill2Level, gradeUpSkills=card.gradeUpSkills, ownFashionIds=card.ownFashionIds,
      syncKey=saved.revision}
  return {updateInfo=info}
end

function Growth.bind(replies, profile, write, json, shared)
  local function register(name, featureId, change)
    write(name, function(draft, req, session, allocate, now)
      local row = find(draft,req.cardId)
      local feature = cfg("BaseFeature",featureId)
      if not row or not feature or draft.actor.level < (feature.level or 1) then return nil,"INVALID_MEMBER" end
      local base = cfg("BaseCard",row.cardId)
      if not base then return nil,"INVALID_MEMBER" end
      local ok,err = change(draft,req,row,base,shared,allocate,now)
      if not ok then return nil,err end
      -- Check the projection before the transaction is made durable.
      projectOne(draft,row,shared,combatParams(draft,shared))
      return {cardId=row.cardId}
    end,nil,update)
  end
  register("LevelupCardReq",10201,level)
  register("QualityUpCardReq",10203,breach)
  register("GradeUpCardReq",10202,awaken(false))
  register("MultiGradeUpCardReq",10202,awaken(true))
  register("LevelupCardSkillReq",10204,skill)
  register("ChangeCardFashionReq",10206,changeFashion)
  replies.GetAllShowFashionReq = function()
    local ids = {}
    for _, row in ipairs(profile.cards) do
      local base = cfg("BaseCard",row.cardId)
      for id in pairs(outfits(row,profile,base)) do ids[#ids+1] = id end
    end
    table.sort(ids)
    return {fashionIds=ids}
  end
  write("SetCardFashionShowReq",function(draft,req)
    local list = req.showFashionIds
    if type(list) ~= "table" or #list < 1 or #list > 5 then return nil,"INVALID_FASHION" end
    local seen, validated = {}, json.array()
    for index,id in pairs(list) do
      if not positive(index) or index > #list or not positive(id) or seen[id] then return nil,"INVALID_FASHION" end
      local config = cfg("BaseFashion",id)
      local row = config and find(draft,config.card_id)
      if not row or not outfits(row,draft,cfg("BaseCard",row.cardId))[id] then return nil,"INVALID_FASHION" end
      seen[id], validated[index] = true, id
    end
    draft.actor.showFashionIds = validated
    draft.actor.showFashionIndex = math.min(draft.actor.showFashionIndex or 1,#list)
    return {changed=true}
  end,nil,function(_,p) return {actor=p.actor} end)
end

return Growth
