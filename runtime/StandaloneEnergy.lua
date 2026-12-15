-- Energy (T22): one balance, stored as the original energy item.
--
-- The client reads energy from two places that must never disagree:
--   * the home screen and every stage gate count item 21000004 in ActorData,
--   * EnergyWindow asks GetEnergyRecoverInfoReq for the same number.
-- So the item row is the balance. Settle before login reads, when a timer falls due, and
-- after wallet writes. Opening the panel itself never creates a receipt.
local Energy = {}

local ENERGY_ITEM = 21000004 -- COMMON_ITEM_ID.ENERGY
local STAMINA_CAP = 1650      -- BaseFixed[70010003]: overflow limit
local RECOVER_BASE = 70010002 -- BaseFixed: seconds per recovery tick
local PRICE_BASE = 70010041   -- BaseFixed: energy exchange candidates
local PRICE_EXTRA = 70010042
local BUY_ITEM = 21000001     -- 欧泊, the currency BaseBuyTime charges

local function integer(value)
  return math.type(value) == "integer"
end

local function config(id, name)
  return TableData.GetConfig(id, name, true)
end

local function tuple(text, expected)
  if type(text) ~= "string" then return end
  local id, n = text:match("^1:(%d+):(%d+)$")
  local count = tonumber(n)
  if tonumber(id) == expected and integer(count) and count > 0 then return count end
end

local function item(id, count, uid)
  return {tupleType=ProtoEnum.TUPLE_TYPE.ITEM, itemId=id, count=count, uid=uid}
end

local function award(draft, costs, gain, shared, allocate, now)
  return shared.wallet.apply(draft, costs, {item(ENERGY_ITEM, gain)}, shared, allocate, now)
end

local function positiveSetting(id, name, field, fallback)
  local row = config(id, name)
  local value = row and row[field]
  if integer(value) and value > 0 then return value end
  return fallback
end

local function interval()
  return positiveSetting(RECOVER_BASE, "BaseFixed", "int_value", 360)
end

local function overflow()
  return positiveSetting(70010003, "BaseFixed", "int_value", STAMINA_CAP)
end

local function levelCap(level)
  return positiveSetting(level, "BasePlayerLevelUp", "max_energy", 90)
end

local function rateOf(itemId)
  for _, id in ipairs({PRICE_BASE, PRICE_EXTRA}) do
    local row = config(id, "BaseFixed")
    -- EnergyWindow.GetCostIds splits a string of bare IDs, not tuples.
    for token in (row and row.array_value or ""):gmatch("[^|]+") do
      if tonumber(token) == itemId then
        local item = config(itemId, "BaseItem")
        return item and item.view_item and tuple(item.view_item[1], ENERGY_ITEM)
      end
    end
  end
end

local function priceTable()
  local offers = {}
  for _, row in pairs(TableData.GetTable("BaseBuyTime")) do
    if row.type == 1 then
      for index = row.start, row.finish do offers[index] = row end
    end
  end
  return offers
end

function Energy.valid(profile, json)
  local s = profile.actor.energy
  if s == nil then return true end
  if not json.isObject(s) then return false end
  for _, key in ipairs({"curBuyTimes", "nextRecoverStamp", "buyDay"}) do
    local n = s[key]
    if n ~= nil and (not integer(n) or n < 0) then return false end
  end
  return true
end

-- Advance only a private draft. An earlier clock reading cannot re-open a
-- previously spent purchase period. Keep the remaining fraction of a tick.
-- The caller may pass the instant it already read for this settlement so the
-- calendar keys and the energy state are derived from one timestamp.
function Energy.settle(draft, shared, allocate, timestamp)
  local items, clock = shared.items, shared.clock
  local now = timestamp == nil and clock:now() or timestamp
  for index = #draft.items, 1, -1 do
    if not items.available(draft.items[index], now) then table.remove(draft.items, index) end
  end
  local actor = draft.actor
  local state = actor.energy or {}
  local day = clock:key("day", now)
  if state.buyDay and day > state.buyDay then state.curBuyTimes = 0 end
  state.buyDay = math.max(day, state.buyDay or day)
  state.curBuyTimes = state.curBuyTimes or 0
  state.maxBuyTimes = #priceTable()
  local cap, step = levelCap(actor.level), interval()
  local base = items.count(draft.items, ENERGY_ITEM)
  local anchor = state.nextRecoverStamp or 0
  if base < cap then
    if anchor <= 0 then
      anchor = now + step
    elseif now >= anchor then
      local ticks = math.min(cap - base, (now - anchor) // step + 1)
      local changed, failure = award(draft, {}, ticks, shared, allocate, now)
      if not changed then return nil, failure end
      base = base + ticks
      anchor = anchor + ticks * step
    end
  end
  state.nextRecoverStamp = base < cap and anchor or 0
  state.recoverDoneStamp = base < cap and (anchor + (cap - base - 1) * step) or 0
  -- Some earlier test saves also cached these derived values.
  state.curEnergy, state.energyRecoverLimit = nil, nil
  actor.energy = state
  return {}
end

function Energy.deadline(profile, clock)
  local s = profile.actor.energy
  local due = clock:dayStartForKey(s.buyDay + 1)
  if s.nextRecoverStamp > 0 then due = math.min(due, s.nextRecoverStamp) end
  for _, item in ipairs(profile.items) do
    if (item.expireStamp or 0) > 0 then due = math.min(due, item.expireStamp) end
  end
  return due
end

local function info(profile, items)
  local s = profile.actor.energy
  return {curEnergy=items.count(profile.items, ENERGY_ITEM), energyRecoverLimit=levelCap(profile.actor.level),
    curBuyTimes=s.curBuyTimes, maxBuyTimes=s.maxBuyTimes,
    nextRecoverStamp=s.nextRecoverStamp, recoverDoneStamp=s.recoverDoneStamp}
end

local function exchange(draft, request, shared, allocate, now)
  if type(request.items) ~= "table" then return nil, "INVALID_ENERGY_EXCHANGE" end
  local items = shared.items
  now = now or shared.clock:now()
  local room = overflow() - items.count(draft.items, ENERGY_ITEM)
  local gain, costs = 0, {}
  for uid, count in pairs(request.items) do
    if not integer(uid) or uid < 1 or not integer(count) or count < 0 then
      return nil, "INVALID_ENERGY_EXCHANGE"
    end
    -- Clearing a previously selected slot leaves a zero alongside other items.
    if count > 0 then
      local row = items.find(draft.items, uid)
      if not row or not items.available(row, now) then return nil, "ITEM_NOT_EXIST" end
      local rate = rateOf(row.itemId)
      if not rate then return nil, "ENERGY_EXCHANGE_UNAVAILABLE" end
      if count > row.count then return nil, "ITEM_NOT_ENOUGH" end
      if count > (room - gain) // rate then return nil, "ENERGY_OVERFLOW" end
      gain = gain + count * rate
      costs[#costs+1] = item(row.itemId, count, uid)
    end
  end
  if gain == 0 then return nil, "INVALID_ENERGY_EXCHANGE" end
  local changed, code = award(draft, costs, gain, shared, allocate, now)
  if not changed then return nil, code end
  return {}
end

local function buy(draft, request, shared, allocate, now)
  if request.timesType ~= 1 then return nil, "INVALID_TIMES_TYPE" end
  local s, count = draft.actor.energy, request.count
  if not integer(count) or count < 1 or count > s.maxBuyTimes - s.curBuyTimes then
    return nil, "INVALID_BUY_TIMES"
  end
  local cost, gain, offers = 0, 0, priceTable()
  for i = s.curBuyTimes + 1, s.curBuyTimes + count do
    local row = offers[i]
    local price = row and row.cost and tuple(row.cost[1], BUY_ITEM)
    local reward = row and row.reward and tuple(row.reward[1], ENERGY_ITEM)
    if not price or not reward or cost > math.maxinteger - price or gain > math.maxinteger - reward then
      return nil, "INVALID_BUY_CONFIG"
    end
    cost, gain = cost + price, gain + reward
  end
  local items = shared.items
  if gain > overflow() - items.count(draft.items, ENERGY_ITEM) then return nil, "ENERGY_OVERFLOW" end
  local paid, reason = award(draft, {item(BUY_ITEM, cost)}, gain, shared, allocate, now)
  if not paid then return nil, reason end
  s.curBuyTimes = s.curBuyTimes + count
  -- The original response uses the times type as the key, not the item ID.
  return {timesType=1, cntResources={[1]=s.curBuyTimes}}
end

function Energy.bind(replies, profile, write, json, shared)
  replies.GetEnergyRecoverInfoReq = function() return {info=info(profile, shared.items)} end
  write("ExchangeEnergyReq", function(draft, request, session, allocate, now)
    return exchange(draft, request, shared, allocate, now)
  end)
  write("BuyCountResourceReq", function(draft, request, session, allocate, now)
    return buy(draft, request, shared, allocate, now)
  end)
end

Energy.ENERGY_ITEM = ENERGY_ITEM
Energy.rateOf = rateOf
Energy.levelCap = levelCap
Energy.interval = interval
Energy.overflow = overflow

return Energy
