-- BadgeInfo is the sole source of equipment ownership. Map keys are decimal
-- strings on disk and integers only at the protocol boundary.
local Badges = {}

local function positive(n)
  return math.type(n) == "integer" and n > 0
end

local function dense(list)
  if type(list) ~= "table" then return false end
  local n = 0
  for key in pairs(list) do
    if not positive(key) or key > #list then return false end
    n = n + 1
  end
  return n == #list
end

local function config(id, name)
  return TableData.GetConfig(id, name, true)
end

local function fixed(id)
  return config(id, "BaseFixed")
end

local function growth(base, level)
  return config(base.grow_model_id * 1000 + level, "BaseBadgeLevelUp")
end

local function parseCandidate(text)
  local id, weight = text:match("^(%d+):(%d+)$")
  return tonumber(id), tonumber(weight)
end

local function candidate(pool, id)
  for _, text in ipairs(pool) do
    if parseCandidate(text) == id then return true end
  end
  return false
end

local function parseTuple(text)
  local kind, id, value = text:match("^(%d+):(%d+):(%-?%d+)$")
  return tonumber(kind), tonumber(id), tonumber(value)
end

local function canReset(base, b)
  return positive(base.reset_type) and b.level == base.level_max
end

local function validLevels(levels, expected, count, upgrades)
  local size = 0
  for key, value in pairs(levels) do
    if not expected[key] or math.type(value) ~= "integer" or value < 0 or value > upgrades then return false end
    size, upgrades = size + 1, upgrades - value
  end
  return size == count and upgrades == 0
end

local function validAttributes(b, base, json)
  if not json.isObject(b.attributeLevels) or not json.isObject(b.resetViceAttributeLevels)
      or not json.isArray(b.viceAttributes) or not positive(b.mainAttribute)
      or not candidate(base.main_attribute, b.mainAttribute) then return false end
  local n, upgrades = base.vice_initial_num, 0
  for level = 1, b.level do
    local kind = growth(base, level).vice_type
    if kind == 1 then n = n + 1
    elseif kind == 2 then upgrades = upgrades + 1
    elseif kind ~= 0 then return false end
  end
  if #b.viceAttributes ~= n then return false end
  local expected = {}
  for _, id in ipairs(b.viceAttributes) do
    if not positive(id) or expected[tostring(id)] or not candidate(base.vice_attribute, id) then return false end
    expected[tostring(id)] = true
  end
  local pending = b.resetViceAttributeLevels
  if next(pending) and (not canReset(base, b) or not validLevels(pending, expected, n, upgrades)) then
    return false
  end
  local key = tostring(b.mainAttribute)
  expected[key] = true
  return b.attributeLevels[key] == b.level and validLevels(b.attributeLevels, expected, n + 1, upgrades + b.level)
end

function Badges.valid(profile, json)
  if not json.isArray(profile.badges) then return false end
  if #profile.badges == 0 then return true end
  if #profile.badges > fixed(70010032).int_value then return false end
  local occupied, seen = {}, {}
  for _, card in ipairs(profile.cards) do
    occupied[card.cardId] = {}
    seen[card.cardUid] = true
  end
  for _, item in ipairs(profile.items) do seen[item.itemUid] = true end
  for _, b in ipairs(profile.badges) do
    if not json.isObject(b) or b.uin ~= profile.actor.uin or not positive(b.badgeUid) or seen[b.badgeUid]
        or not positive(b.badgeId) or math.type(b.wearCardId) ~= "integer" or type(b.locked) ~= "boolean"
        or type(b.isNew) ~= "boolean" or math.type(b.level) ~= "integer" or b.level < 0
        or math.type(b.exp) ~= "integer" or b.exp < 0 or math.type(b.costGold) ~= "integer"
        or b.costGold < 0 or b.costGold > 2147483647 then return false end
    local base = config(b.badgeId, "BaseBadge")
    if not base or b.level > base.level_max or not validAttributes(b, base, json) then return false end
    if b.level == base.level_max then
      if b.exp ~= 0 then return false end
    elseif b.exp >= growth(base, b.level).next_exp then return false end
    seen[b.badgeUid] = true
    if b.wearCardId ~= 0 then
      local slots = occupied[b.wearCardId]
      if not slots or slots[base.type] then return false end
      slots[base.type] = true
    end
  end
  return true
end

local function wire(b)
  local info = {}
  for k, v in pairs(b) do info[k] = v end
  info.viceAttributes = {table.unpack(b.viceAttributes)}
  for _, name in ipairs({"attributeLevels", "resetViceAttributeLevels"}) do
    info[name] = {}
    for id, level in pairs(b[name]) do info[name][tonumber(id)] = level end
  end
  return info
end

function Badges.list(profile, start)
  local list = {}
  for i = start or 1, #profile.badges do list[#list + 1] = wire(profile.badges[i]) end
  return list
end

-- The client applies each percentage to the unmodified base value, then
-- adds flat amounts. Group the same target before the single rounding step.
function Badges.project(profile, card)
  local slots, suits, sums = {}, {}, {}
  card.wearBadgeUids, card.badgeSuitIds, card.badgeAttributes, card.badgeId2Levels = {}, {}, {}, {}
  local function add(text, increment)
    local kind, id, amount = parseTuple(text)
    assert(kind == 1 or kind == 2, "invalid badge stat")
    sums[id] = sums[id] or {0, 0}
    sums[id][kind] = sums[id][kind] + amount + (increment or 0)
  end
  for _, b in ipairs(profile.badges) do
    if b.wearCardId == card.cardId then
      local base = config(b.badgeId, "BaseBadge")
      slots[base.type] = b.badgeUid
      card.badgeId2Levels[b.badgeId] = b.level
      for key, level in pairs(b.attributeLevels) do
        local attr = config(tonumber(key), "BaseBadgeAttribute")
        add(attr.value, level * (attr.value_add or 0))
      end
      local group = config(base.suit_group_id, "BaseBadgeSuitGroup")
      for _, id in ipairs(group.suit_id) do
        local suit = config(id, "BaseBadgeSuit")
        for _, member in ipairs(suit.badge_ids) do
          if member == b.badgeId then
            suits[id] = (suits[id] or 0) + 1
            if suits[id] == suit.equip_num then
              table.insert(card.badgeSuitIds, id)
              for _, text in ipairs(suit.add_attr or {}) do add(text) end
            end
            break
          end
        end
      end
    end
  end
  for part = 1, 3 do
    if slots[part] then table.insert(card.wearBadgeUids, slots[part]) end
  end
  for id, values in pairs(sums) do
    table.insert(card.badgeAttributes, string.format("%d:%d:%d", id, values[1], values[2]))
  end
  table.sort(card.badgeAttributes)
  table.sort(card.badgeSuitIds)
  return card
end

-- Explicit offline policy. The fixed client gives candidate lists and
-- growth nodes, but does not specify server sampling or equality handling.
local function sample(pool, excluded)
  local total = 0
  for _, text in ipairs(pool) do
    local id, weight = parseCandidate(text)
    if not excluded[tostring(id)] then total = total + weight end
  end
  local ticket = math.random(total)
  for _, text in ipairs(pool) do
    local id, weight = parseCandidate(text)
    if not excluded[tostring(id)] then
      ticket = ticket - weight
      if ticket <= 0 then return id end
    end
  end
end

Badges.localRules = {
  select = sample,
  reinforce = function(vice) return vice[math.random(#vice)] end,
  excludeMain = true,
  atThreshold = true,
  returnExcess = true,
}

-- Different attribute IDs can refer to the same fixed or percentage
-- modifier. Compare the operation and target, never the displayed number.
local function statKey(id)
  return assert(config(id, "BaseBadgeAttribute").value:match("^(%d+:%d+):"))
end

local function addVice(b, base, rules)
  local excluded = {}
  for key in pairs(b.attributeLevels) do excluded[key] = true end
  if rules.excludeMain then
    local main = statKey(b.mainAttribute)
    for _, text in ipairs(base.vice_attribute) do
      local id = parseCandidate(text)
      if statKey(id) == main then excluded[tostring(id)] = true end
    end
  end
  local id = rules.select(base.vice_attribute, excluded)
  table.insert(b.viceAttributes, id)
  b.attributeLevels[tostring(id)] = 0
end

local function eligibleVice(b, rules)
  if not rules.excludeMain then return b.viceAttributes end
  local eligible, main = {}, statKey(b.mainAttribute)
  for _, id in ipairs(b.viceAttributes) do
    if statKey(id) ~= main then table.insert(eligible, id) end
  end
  return eligible
end

local function reinforce(eligible, levels, rules)
  local key = tostring(rules.reinforce(eligible))
  levels[key] = levels[key] + 1
end

-- Called only by trusted reward sources in their existing transaction.
function Badges.grant(draft, badgeId, count, allocate, json, rules)
  local base = positive(badgeId) and config(badgeId, "BaseBadge")
  if not base or not positive(count) then return nil, "INVALID_BADGE" end
  if count > fixed(70010032).int_value - #draft.badges then return nil, "BADGE_FULL" end
  rules = rules or Badges.localRules
  local added = json.array()
  for i = 1, count do
    local uid = allocate()
    if not positive(uid) then return nil, "COUNTER_EXHAUSTED" end
    local main = rules.select(base.main_attribute, {})
    local b = {uin=draft.actor.uin, badgeUid=uid, badgeId=badgeId, isNew=true, locked=false,
      wearCardId=0, level=0, exp=0, costGold=0, mainAttribute=main, viceAttributes=json.array(),
      attributeLevels={[tostring(main)]=0}, resetViceAttributeLevels={}}
    for _ = 1, base.vice_initial_num do addVice(b, base, rules) end
    added[i] = b
  end
  for _, b in ipairs(added) do table.insert(draft.badges, b) end
  return added
end

local function find(profile, uid)
  if positive(uid) then
    for _, b in ipairs(profile.badges) do if b.badgeUid == uid then return b end end
  end
end

local function selected(profile, list)
  if not dense(list) or #list == 0 or #list > #profile.badges then return end
  local byUid, rows, seen = {}, {}, {}
  for _, b in ipairs(profile.badges) do byUid[b.badgeUid] = b end
  for i, uid in ipairs(list) do
    if not positive(uid) or not byUid[uid] or seen[uid] then return end
    rows[i], seen[uid] = byUid[uid], true
  end
  return rows, seen
end

local function slots(profile, id)
  if not positive(id) then return end
  for _, card in ipairs(profile.cards) do
    if card.cardId == id then
      local equipped = {}
      for _, b in ipairs(profile.badges) do
        if b.wearCardId == id then equipped[config(b.badgeId, "BaseBadge").type] = b end
      end
      return equipped
    end
  end
end

local function equip(draft, request, remove)
  local id = request.cardId
  local equipped, seen, changed = slots(draft, id), {}, {}
  local rows = selected(draft, request.badgeUidLst)
  if not equipped or not rows then return nil, "INVALID_BADGE" end
  for _, b in ipairs(rows) do
    local part = config(b.badgeId, "BaseBadge").type
    if seen[part] then return nil, "INVALID_BADGE" end
    seen[part] = true
    if remove then
      if b.wearCardId ~= id then return nil, "BADGE_NOT_WEAR" end
      b.wearCardId = 0
    else
      -- Auto-equip may include an already worn piece on the same card.
      if b.wearCardId ~= 0 and b.wearCardId ~= id then return nil, "BADGE_HAS_WEAR" end
      local old = equipped[part]
      if old and old ~= b then
        old.wearCardId = 0
        table.insert(changed, old)
      end
      b.wearCardId = id
    end
    table.insert(changed, b)
  end
  if remove then return {badgeInfo=changed, cardId=id} end
  return {badgeInfos=changed, cardIds={id}}
end

local function switch(draft, request)
  local first, second = request.cardId1, request.cardId2
  local left, right = slots(draft, first), slots(draft, second)
  local parts = request.badgeTypes
  if first == second or not left or not right or not dense(parts) or #parts == 0 then
    return nil, "INVALID_BADGE"
  end
  local changed, seen = {}, {}
  for _, part in ipairs(parts) do
    if not positive(part) or seen[part] or not (left[part] or right[part]) then return nil, "INVALID_BADGE" end
    seen[part] = true
    if left[part] then
      left[part].wearCardId = second
      table.insert(changed, left[part])
    end
    if right[part] then
      right[part].wearCardId = first
      table.insert(changed, right[part])
    end
  end
  return {badgeInfos=changed, cardIds={first, second}}
end

local function tuple(id, count, uid)
  return {tupleType=ProtoEnum.TUPLE_TYPE.ITEM, itemId=id, count=count, uid=uid}
end

-- T03's general item router can call this only for badge-only packages.
-- Validate every candidate before considering the user's one-based choice.
function Badges.useItem(draft, request, shared, allocate, now, json)
  if not positive(request.itemUid) or not positive(request.count) then return nil, "INVALID_ITEM" end
  local row = shared.items.find(draft.items, request.itemUid)
  if not row then return nil, "ITEM_NOT_EXIST" end
  local base = config(row.itemId, "BaseItem")
  local types = ProtoEnum.ITEM_TYPE
  if not base or (base.type ~= types.CHOSEN_PACKAGE and base.type ~= types.REGULAR_PACKAGE)
      or type(base.effect_value) ~= "string" or draft.actor.level < (base.useLevel or 0) then
    return nil, "INVALID_ITEM"
  end
  local rewards = {}
  for text in (base.effect_value .. "|"):gmatch("([^|]*)|") do
    local kind, id, amount = parseTuple(text)
    if kind ~= ProtoEnum.TUPLE_TYPE.BADGE or not positive(amount) or not config(id, "BaseBadge") then
      return nil, "INVALID_ITEM"
    end
    table.insert(rewards, {id=id, amount=amount})
  end
  if base.type == types.CHOSEN_PACKAGE then
    local index = type(request.params) == "string" and tonumber(request.params)
    if not positive(index) or tostring(index) ~= request.params or not rewards[index] then
      return nil, "INVALID_ITEM"
    end
    rewards = {rewards[index]}
  elseif request.params ~= nil and request.params ~= "nil" and request.params ~= "" then
    return nil, "INVALID_ITEM"
  end
  local space = fixed(70010032).int_value - #draft.badges
  for _, grant in ipairs(rewards) do
    if request.count > space // grant.amount then return nil, "BADGE_FULL" end
    space = space - grant.amount * request.count
  end
  local cost = tuple(row.itemId, request.count, row.itemUid)
  local paid, reason = shared.wallet.apply(draft, {cost}, {}, shared, allocate, now)
  if not paid then return nil, reason end
  local drops = json.array()
  for _, grant in ipairs(rewards) do
    local rows, code = Badges.grant(draft, grant.id, grant.amount * request.count, allocate, json, shared.badgeRules)
    if not rows then return nil, code end
    for _, b in ipairs(rows) do
      local item = {tupleType=ProtoEnum.TUPLE_TYPE.BADGE, itemId=b.badgeId, count=1, uid=b.badgeUid}
      table.insert(drops, {item=item, changeItem=json.array(), isNew=true})
    end
  end
  return {items=drops}
end

local function materialValue(id)
  return tonumber(config(id, "BaseItem").effect_value)
end

local function convertExp(amount, rewards)
  for text in fixed(70010031).array_value:gmatch("%d+") do
    local id = tonumber(text)
    local value = materialValue(id)
    rewards[id] = (rewards[id] or 0) + amount // value
    amount = amount % value
  end
end

local function asTuples(rewards)
  local result = {}
  for id, count in pairs(rewards) do
    if count > 0 then table.insert(result, tuple(id, count)) end
  end
  table.sort(result, function(a, b) return a.itemId < b.itemId end)
  return result
end

local function decompose(draft, request, shared, allocate, now, json)
  -- Even the UI's "all" action sends the explicit list it previewed.
  local rows, deleted = selected(draft, request.badgeUidLst)
  if not rows or (request.all ~= nil and type(request.all) ~= "boolean") then return nil, "BADGE_NO_DECOMPOSE" end
  local rewards, exp = {}, 0
  for _, b in ipairs(rows) do
    if b.locked or b.wearCardId ~= 0 then return nil, "BADGE_NO_DECOMPOSE" end
    if next(b.resetViceAttributeLevels) then return nil, "BADGE_RESET_PENDING" end
    local base = config(b.badgeId, "BaseBadge")
    for _, entry in ipairs(base.change_item) do
      local kind, id, count = parseTuple(entry)
      if kind ~= ProtoEnum.TUPLE_TYPE.ITEM then return nil, "INVALID_BADGE" end
      rewards[id] = (rewards[id] or 0) + count
    end
    exp = exp + b.exp
    for lv = 0, b.level - 1 do exp = exp + growth(base, lv).next_exp end
  end
  local coin = COMMON_ITEM_ID.GAME_COIN
  rewards[coin] = (rewards[coin] or 0) + exp * fixed(70010038).int_value // 100
  convertExp(exp * fixed(70010030).int_value // 100, rewards)
  local grants = asTuples(rewards)
  local result, reason = shared.wallet.apply(draft, {}, grants, shared, allocate, now)
  if not result then return nil, reason end
  local gain, failure = shared.wallet.rewardTuples(result)
  if not gain then return nil, failure end
  local kept = json.array()
  for _, b in ipairs(draft.badges) do
    if not deleted[b.badgeUid] then table.insert(kept, b) end
  end
  draft.badges = kept
  return {delBadgeUidLst=request.badgeUidLst, gainItems=gain}
end

local function materials(draft, requested, shared)
  if type(requested) ~= "table" or not next(requested) then return end
  local allowed, seen, costs, exp = {}, {}, {}, 0
  for text in fixed(70010036).array_value:gmatch("%d+") do allowed[tonumber(text)] = true end
  for key, count in pairs(requested) do
    local uid = type(key) == "string" and tonumber(key) or key
    if not positive(uid) or tostring(uid) ~= tostring(key) or seen[uid]
        or math.type(count) ~= "integer" or count < 0 then return end
    local item = shared.items.find(draft.items, uid)
    if not item or not allowed[item.itemId] then return end
    seen[uid] = true
    local value = materialValue(item.itemId)
    if count > (2147483647 - exp) // value then return end
    exp = exp + value * count
    -- The original minus button leaves a zero in spendItemData. Only
    -- submit selected stacks to the wallet, never an empty payment.
    if count > 0 then table.insert(costs, tuple(item.itemId, count, uid)) end
  end
  if #costs == 0 then return end
  return costs, exp
end

local function levelup(draft, request, shared, allocate, now, rules)
  local b = find(draft, request.badgeUid)
  if not b then return nil, "INVALID_BADGE" end
  local base = config(b.badgeId, "BaseBadge")
  if b.level >= base.level_max then return nil, "BADGE_LEVEL_MAX" end
  local costs, exp = materials(draft, request.itemUid2Count, shared)
  if not costs then return nil, "INVALID_ITEM" end
  local row = growth(base, b.level)
  local rate = row.cost_money
  local left = exp + b.exp
  while b.level < base.level_max do
    if left < row.next_exp then break end
    if left == row.next_exp and not rules.atThreshold then return nil, "BADGE_RULE_REQUIRED" end
    left, b.level = left - row.next_exp, b.level + 1
    row = growth(base, b.level)
    if row.vice_type == 1 then addVice(b, base, rules)
    elseif row.vice_type == 2 then reinforce(eligibleVice(b, rules), b.attributeLevels, rules)
    elseif row.vice_type ~= 0 then return nil, "INVALID_BADGE" end
  end
  local refunds = {}
  if b.level == base.level_max then
    if left > 0 and not rules.returnExcess then return nil, "BADGE_RULE_REQUIRED" end
    convertExp(left, refunds)
    exp, left = exp - left, 0
  end
  local gold = exp * rate
  table.insert(costs, tuple(COMMON_ITEM_ID.GAME_COIN, gold))
  local result, code = shared.wallet.apply(draft, costs, asTuples(refunds), shared, allocate, now)
  if not result then return nil, code end
  b.exp, b.costGold = left, b.costGold + gold
  b.attributeLevels[tostring(b.mainAttribute)] = b.level
  return {badgeInfo=b, cardId=b.wearCardId}
end

local function reset(draft, request, shared, allocate, now, rules)
  local b = find(draft, request.badgeUid)
  if not b or not canReset(config(b.badgeId, "BaseBadge"), b) then return nil, "INVALID_BADGE" end
  if next(b.resetViceAttributeLevels) then return nil, "BADGE_RESET_PENDING" end
  local kind, id, count = parseTuple(fixed(70010049).array_value)
  if kind ~= ProtoEnum.TUPLE_TYPE.ITEM then return nil, "INVALID_ITEM" end
  local result, code = shared.wallet.apply(draft, {tuple(id, count)}, {}, shared, allocate, now)
  if not result then return nil, code end
  -- Retain conflicting legacy rolls and their points unchanged. A new
  -- preview only redistributes points among the eligible attributes.
  local points, eligible = 0, eligibleVice(b, rules)
  for _, vice in ipairs(b.viceAttributes) do
    b.resetViceAttributeLevels[tostring(vice)] = b.attributeLevels[tostring(vice)]
  end
  for _, vice in ipairs(eligible) do
    local key = tostring(vice)
    b.resetViceAttributeLevels[key] = 0
    points = points + b.attributeLevels[key]
  end
  for _ = 1, points do reinforce(eligible, b.resetViceAttributeLevels, rules) end
  return {info=b}
end

local function confirm(draft, request)
  local b = find(draft, request.badgeUid)
  if not b or not next(b.resetViceAttributeLevels) or type(request.replace) ~= "boolean" then
    return nil, "INVALID_BADGE"
  end
  if request.replace then
    for id, level in pairs(b.resetViceAttributeLevels) do b.attributeLevels[id] = level end
  end
  b.resetViceAttributeLevels = {}
  return {badgeInfo=b, cardId=b.wearCardId}
end

-- The receipt preserves the original roll. A delayed first delivery after
-- another commit must not resurrect a dismantled piece, undo a lock, or
-- restore a preview the player has since confirmed.
local function response(result, profile, request, shared, saved)
  local stale = saved.replayed and saved.revision > saved.receipt.revision
  local function current(row)
    if stale then return find(profile, row.badgeUid) end
    return row
  end
  if result.badgeUid then
    local lock = current(result)
    if not lock then return nil, "INVALID_BADGE" end
    return {badgeUid=lock.badgeUid, locked=lock.locked}
  end
  if result.info then
    local preview = current(result.info)
    if not preview then return nil, "INVALID_BADGE" end
    return {info=wire(preview)}
  end
  local out = {}
  local rows = result.badgeInfos or result.badgeInfo
  if rows.badgeUid then
    local b = current(rows)
    if not b then return nil, "INVALID_BADGE" end
    out.badgeInfo = wire(b)
    if b.wearCardId ~= 0 then out.cardInfo = shared.card(profile, b.wearCardId) end
    return out
  end
  local infos = {}
  for i, row in ipairs(rows) do
    local b = current(row)
    if not b then return nil, "INVALID_BADGE" end
    infos[i] = wire(b)
  end
  if result.cardIds then
    out.cardInfos, out.badgeInfos = {}, infos
    for i, id in ipairs(result.cardIds) do out.cardInfos[i] = shared.card(profile, id) end
  else
    out.badgeInfo, out.cardInfo = infos, shared.card(profile, result.cardId)
  end
  return out
end

function Badges.bind(replies, profile, write, json, shared)
  local rules = shared.badgeRules or Badges.localRules
  write("UseItemReq", function(draft, request, session, allocate, now)
    return Badges.useItem(draft, request, shared, allocate, now, json)
  end)
  replies.GetAllBadgesReq = function()
    return {badges=Badges.list(profile), syncKey=shared.badgeSyncKey or 1}
  end
  local function action(name, handler, project)
    write(name, function(draft, request, session, allocate, now)
      if draft.actor.level < config(10109, "BaseFeature").level then return nil, "INVALID_BADGE" end
      return handler(draft, request, shared, allocate, now, rules)
    end, nil, project)
  end
  action("WearBadgeReq", function(d, r) return equip(d, r, false) end, response)
  action("TakeoffBadgeReq", function(d, r) return equip(d, r, true) end, response)
  action("SwitchBadgeReq", switch, response)
  action("LevelupBadgeReq", levelup, response)
  action("ResetBadgeReq", reset, response)
  action("ConfirmResetBadgeReq", confirm, response)
  action("DecomposeBadgeReq", function(d, r, s, allocate, now)
    return decompose(d, r, s, allocate, now, json)
  end)
  write("SetBadgeLockStateReq", function(draft, request)
    local b = find(draft, request.badgeUid)
    if not b or type(request.locked) ~= "boolean" then return nil, "INVALID_BADGE" end
    b.locked = request.locked
    return {badgeUid=b.badgeUid, locked=b.locked}
  end, nil, response)
  write("ClearBadgeNewTagReq", function(draft, request)
    if request.clearAll ~= nil and type(request.clearAll) ~= "boolean" then return nil, "INVALID_BADGE" end
    local rows = selected(draft, request.badgeUidLst)
    if request.clearAll and (request.badgeUidLst == nil or (dense(request.badgeUidLst) and #request.badgeUidLst == 0)) then
      rows = draft.badges
    end
    if not rows then return nil, "INVALID_BADGE" end
    local uids = json.array()
    for i, b in ipairs(rows) do b.isNew, uids[i] = false, b.badgeUid end
    return {badgeUidLst=uids, clearAll=request.clearAll or false}
  end)
end

return Badges
