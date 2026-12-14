-- Energy (T22): one balance, stored as the original energy item.
--
-- The client reads energy from two places that must never disagree:
--   * the home screen and every stage gate count item 21000004 in ActorData,
--   * EnergyWindow asks GetEnergyRecoverInfoReq for the same number.
-- So the item row is the balance. Recovery is lazy: the first read after a
-- recovery tick materialises the new count inside a session transaction and
-- pushes SyncItemsRsp, which keeps the cached item count in step.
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

-- BaseFixed/BaseBuyTime keep their payload as "tupleType:itemId:count" text.
local function tuple(text)
  if type(text) ~= "string" then return nil end
  local kind, itemId, count = text:match("^(%d+):(%d+):(%d+)$")
  if not kind then return nil end
  return {tupleType = tonumber(kind), itemId = tonumber(itemId), count = tonumber(count)}
end

local function interval()
  local row = config(RECOVER_BASE, "BaseFixed")
  local value = row and row.int_value
  return integer(value) and value > 0 and value or 360
end

local function overflow()
  local row = config(70010003, "BaseFixed")
  local value = row and row.int_value
  return integer(value) and value > 0 and value or STAMINA_CAP
end

local function levelCap(level)
  local row = config(level, "BasePlayerLevelUp")
  local value = row and row.max_energy
  return integer(value) and value > 0 and value or 90
end

-- BaseItem.view_item names the item an energy copy turns into, e.g.
-- "1:21000004:60" for one 莹草精华.
local function rateOf(itemId)
  local row = config(itemId, "BaseItem")
  local view = row and row.view_item
  if type(view) ~= "table" then return nil end
  for _, entry in ipairs(view) do
    local value = tuple(entry)
    if value and value.itemId == ENERGY_ITEM then return value.count end
  end
  return nil
end

local function candidates()
  local allowed = {}
  for _, base in ipairs({PRICE_BASE, PRICE_EXTRA}) do
    local row = config(base, "BaseFixed")
    for _, entry in ipairs(row and row.array_value or {}) do
      local value = tuple(entry)
      if value and rateOf(value.itemId) then allowed[value.itemId] = true end
    end
  end
  return allowed
end

-- Applies every recovery tick that has come due to the draft item row.
-- Returns the response message plus whether the committed balance changed.
local function settle(draft, items, now, allocate)
  local actor = draft.actor
  local state = actor.energy or {}
  local cap = levelCap(actor.level)
  local step = interval()
  local stack = items.stack(draft.items, ENERGY_ITEM)
  local base = stack and (stack.count or 0) or 0
  local anchor = state.nextRecoverStamp
  local ticks = 0
  if base < cap then
    if not integer(anchor) or anchor <= 0 then
      anchor = now + step
    elseif now >= anchor then
      ticks = math.min(cap - base, (now - anchor) // step + 1)
      base = base + ticks
      stack = stack or items.grant(draft.items, ENERGY_ITEM, base, actor.uin, allocate)
      if not stack then return nil, "ITEM_UID_EXHAUSTED" end
      stack.count = base
      anchor = base >= cap and 0 or (anchor + ticks * step)
    end
  else
    anchor = 0
  end
  state.nextRecoverStamp = anchor
  state.recoverDoneStamp = base >= cap and 0 or (anchor + (cap - base - 1) * step)
  state.curBuyTimes = integer(state.curBuyTimes) and state.curBuyTimes or 0
  state.maxBuyTimes = integer(state.maxBuyTimes) and state.maxBuyTimes or 8
  actor.energy = state
  return {
    curEnergy = base,
    energyRecoverLimit = cap,
    curBuyTimes = state.curBuyTimes,
    maxBuyTimes = state.maxBuyTimes,
    nextRecoverStamp = state.nextRecoverStamp,
    recoverDoneStamp = state.recoverDoneStamp,
  }, ticks > 0
end

-- Adds a fixed amount and clamps it to the same overflow the original
-- GetEnergyMax uses for purchased or exchanged energy.
local function recharge(draft, items, amount, now, allocate)
  local actor = draft.actor
  local cap = overflow()
  local stack = items.stack(draft.items, ENERGY_ITEM)
  local base = stack and (stack.count or 0) or 0
  local granted = math.max(0, math.min(cap - base, amount))
  if granted == 0 then return base end
  stack = stack or items.grant(draft.items, ENERGY_ITEM, granted, actor.uin, allocate)
  if not stack then return nil, "ITEM_UID_EXHAUSTED" end
  stack.count = base + granted
  local state = actor.energy or {}
  if not integer(state.nextRecoverStamp) or state.nextRecoverStamp <= 0 then
    state.nextRecoverStamp = now + interval()
  end
  actor.energy = state
  return stack.count
end

local function exchange(draft, request, items, now, allocate)
  local entries = request.items
  if type(entries) ~= "table" then return nil, "INVALID_ENERGY_EXCHANGE" end
  local allowed = candidates()
  local total, spend = 0, {}
  for uid, count in pairs(entries) do
    if not integer(uid) or not integer(count) or count <= 0 then return nil, "INVALID_ENERGY_EXCHANGE" end
    local row = items.find(draft.items, uid)
    if not row then return nil, "ITEM_NOT_EXIST" end
    local itemId = items.id(row)
    local rate = allowed[itemId] and rateOf(itemId)
    if not rate then return nil, "ENERGY_EXCHANGE_UNAVAILABLE" end
    if (row.count or 0) < count then return nil, "ITEM_NOT_ENOUGH" end
    total = total + rate * count
    spend[#spend + 1] = {uid = uid, count = count}
  end
  if #spend == 0 then return nil, "INVALID_ENERGY_EXCHANGE" end
  for _, entry in ipairs(spend) do
    local row, code = items.take(draft.items, entry.uid, entry.count)
    if not row then return nil, code end
  end
  local grown, code = recharge(draft, items, total, now, allocate)
  if grown == nil then return nil, code end
  return {}
end

-- BuyCountResourceReq(timesType=1) buys energy copies. BaseBuyTime type=1 rows
-- carry the cost and the reward for each purchase number.
local function buyRow(times)
  local table_ = TableData.GetTable("BaseBuyTime")
  for _, row in pairs(table_ or {}) do
    if row.type == 1 and times >= (row.start or 0) and times <= (row.finish or 0) then return row end
  end
  return nil
end

local function buy(draft, request, items, now, allocate)
  if request.timesType ~= 1 then return nil, "INVALID_TIMES_TYPE" end
  local count = request.count
  if not integer(count) or count <= 0 or count > 8 then return nil, "INVALID_BUY_TIMES" end
  local state = draft.actor.energy or {}
  local bought = integer(state.curBuyTimes) and state.curBuyTimes or 0
  local cost, reward = 0, 0
  for index = 1, count do
    local row = buyRow(bought + index)
    if not row then return nil, "INVALID_BUY_TIMES" end
    local price, gain = tuple(row.cost), tuple(row.reward)
    if not price or not gain then return nil, "INVALID_BUY_CONFIG" end
    if price.itemId ~= BUY_ITEM then return nil, "INVALID_BUY_CONFIG" end
    cost = cost + price.count
    reward = reward + gain.count
  end
  local currency = items.stack(draft.items, BUY_ITEM)
  if not currency or (currency.count or 0) < cost then return nil, "ITEM_NOT_ENOUGH" end
  local row, code = items.take(draft.items, items.uid(currency), cost)
  if not row then return nil, code end
  local grown, code = recharge(draft, items, reward, now, allocate)
  if grown == nil then return nil, code end
  state.curBuyTimes = bought + count
  draft.actor.energy = state
  return {timesType = 1, cntResources = {[ENERGY_ITEM] = reward}}
end

local function notify(shared, profile, items)
  if not shared or not shared.push then return end
  local row = items.stack(profile.items, ENERGY_ITEM)
  shared.push("SyncItemsRsp", {items = row and {row} or {}, delItemUidLst = {}, syncKey = 1,
    cliReq = false})
end

function Energy.bind(replies, profile, write, json, shared)
  local items = shared.items

  -- A getter that also settles recovery: the transaction is what lets the
  -- fresh count reach the item cache, so home and window cannot drift.
  write("GetEnergyRecoverInfoReq", function(draft, request, session, allocate)
    local info, detail = settle(draft, items, os.time(), allocate)
    if not info then return nil, detail end
    return info, nil, detail
  end, function(saved, request, changed)
    if changed then notify(shared, saved, items) end
  end)

  write("ExchangeEnergyReq", function(draft, request, session, allocate)
    return exchange(draft, request, items, os.time(), allocate)
  end, function(saved)
    notify(shared, saved, items)
  end)

  write("BuyCountResourceReq", function(draft, request, session, allocate)
    return buy(draft, request, items, os.time(), allocate)
  end, function(saved)
    notify(shared, saved, items)
  end)

  return {
    ENERGY_ITEM = ENERGY_ITEM,
  }
end

Energy.ENERGY_ITEM = ENERGY_ITEM
Energy.rateOf = rateOf
Energy.levelCap = levelCap
Energy.interval = interval
Energy.overflow = overflow

return Energy
