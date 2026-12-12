-- Single energy model for the packed standalone runtime.
--
-- The original client never receives an energy snapshot push mid-session: it
-- asks GetEnergyRecoverInfoReq, mutates through the buy/consume operations and
-- renders whatever the last answer carried. The standalone runtime therefore
-- owns one state table on the profile (ActorState.energy) and every operation
-- first settles it against the wall clock, so a client that was closed for a
-- day sees the same numbers a client that stayed open would see.
--
-- The cap is the level table value the original client itself reads
-- (BasePlayerLevelUp.max_energy); interval, amount, buy price and the exchange
-- ratio are not part of that table, so they are explicit configuration. A
-- configuration this module cannot honour is rejected instead of silently
-- inventing a number.
--
-- Field names follow the protobuf EnergyRecoverInfo names.

local Energy = {}
Energy.__index = Energy

local MAX = math.maxinteger

local function integer(value)
  return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= MAX
end

local function positive(value)
  return integer(value) and value > 0
end

local function stateOf(actor)
  local state = actor.energy
  if type(state) ~= "table" then
    state = {}
    actor.energy = state
  end
  if not integer(state.curEnergy) then state.curEnergy = 0 end
  if not integer(state.energyRecoverLimit) then state.energyRecoverLimit = 0 end
  if not integer(state.curBuyTimes) then state.curBuyTimes = 0 end
  if not integer(state.maxBuyTimes) then state.maxBuyTimes = 0 end
  if not integer(state.nextRecoverStamp) then state.nextRecoverStamp = 0 end
  if not integer(state.recoverDoneStamp) then state.recoverDoneStamp = 0 end
  return state
end

-- A configuration is the cap, the recovery cadence and the buy ladder. Anything
-- missing means "this runtime does not know that number", and the matching
-- operation refuses rather than guessing.
function Energy.validate(config)
  if type(config) ~= "table" then return nil, "ENERGY_INVALID_CONFIG" end
  if not positive(config.max) then return nil, "ENERGY_INVALID_CONFIG" end
  if not positive(config.interval) then return nil, "ENERGY_INVALID_CONFIG" end
  if not positive(config.amount) then return nil, "ENERGY_INVALID_CONFIG" end
  if config.buyLimit ~= nil and not integer(config.buyLimit) then return nil, "ENERGY_INVALID_CONFIG" end
  if config.buyCosts ~= nil and type(config.buyCosts) ~= "table" then return nil, "ENERGY_INVALID_CONFIG" end
  return true
end

function Energy.new(actor, config, now)
  local ok, reason = Energy.validate(config)
  if not ok then return nil, reason end
  local self = setmetatable({}, Energy)
  self.actor = actor
  self.config = config
  self.now = now or os.time
  local state = stateOf(actor)
  state.energyRecoverLimit = config.max
  if config.buyLimit ~= nil then state.maxBuyTimes = config.buyLimit end
  return self
end

-- Pending recovery is derived from the wall clock, so reading does not mutate.
function Energy.pending(state, config, timestamp)
  local cap = config.max
  if state.curEnergy >= cap then return 0 end
  local anchor = state.nextRecoverStamp
  if anchor <= 0 then return 1 end
  local waiting = (cap - state.curEnergy + config.amount - 1) // config.amount
  local elapsed = (timestamp - anchor) // config.interval + 1
  if elapsed < 0 then return 0 end
  return math.min(waiting, elapsed)
end

-- Apply every recovery tick that is already due. Ticks past the cap are
-- discarded (never wrapped, never carried over) and the moment the cap was
-- reached is recorded as recoverDoneStamp.
function Energy:settle(timestamp)
  local config, state = self.config, stateOf(self.actor)
  timestamp = timestamp or self.now()
  state.energyRecoverLimit = config.max
  if state.curEnergy >= config.max then
    state.curEnergy = config.max
    state.nextRecoverStamp = 0
    if state.recoverDoneStamp == 0 then state.recoverDoneStamp = timestamp end
    return false
  end
  if state.nextRecoverStamp <= 0 then
    state.recoverDoneStamp = 0
    state.nextRecoverStamp = timestamp + config.interval
    return false
  end
  local ticks = Energy.pending(state, config, timestamp)
  if ticks <= 0 then return false end
  state.curEnergy = math.min(config.max, state.curEnergy + ticks * config.amount)
  state.nextRecoverStamp = state.nextRecoverStamp + ticks * config.interval
  if state.curEnergy >= config.max then
    state.curEnergy = config.max
    -- The last granted tick is the moment the cap was reached; the anchor that
    -- would have produced the next (discarded) point moves to zero.
    state.recoverDoneStamp = state.nextRecoverStamp
    state.nextRecoverStamp = 0
  end
  return true
end

-- A profile that never stored energy starts full: the original game hands a
-- new account its whole cap, and a zeroed state would otherwise render as an
-- empty tank the player never spent. A genuine drain always leaves a recovery
-- anchor behind, so an all-zero state can only mean "never initialised".
function Energy:ensure(timestamp)
  local config, state = self.config, stateOf(self.actor)
  if state.curEnergy > 0 or state.nextRecoverStamp > 0 or state.recoverDoneStamp > 0 then
    return false
  end
  state.curEnergy = config.max
  state.energyRecoverLimit = config.max
  state.nextRecoverStamp = 0
  state.recoverDoneStamp = timestamp or self.now()
  return true
end

function Energy:state(timestamp)
  self:settle(timestamp)
  local state = stateOf(self.actor)
  return {
    curEnergy = state.curEnergy,
    energyRecoverLimit = state.energyRecoverLimit,
    curBuyTimes = state.curBuyTimes,
    maxBuyTimes = state.maxBuyTimes,
    nextRecoverStamp = state.nextRecoverStamp,
    recoverDoneStamp = state.recoverDoneStamp,
  }
end

-- One entry point for every spend so the client cannot end up negative: the
-- whole amount is taken or nothing is.
function Energy:consume(count, timestamp)
  if not positive(count) then return nil, "ENERGY_INVALID_COUNT" end
  self:settle(timestamp)
  local state = stateOf(self.actor)
  if state.curEnergy < count then return nil, "ENERGY_NOT_ENOUGH" end
  local wasFull = state.curEnergy >= self.config.max
  state.curEnergy = state.curEnergy - count
  if wasFull then
    state.recoverDoneStamp = 0
    state.nextRecoverStamp = (timestamp or self.now()) + self.config.interval
  end
  return true
end

-- Buying truncates at the cap instead of overflowing it, and the ladder entry
-- decides the price. The charge callback owns the wallet side, so a refused
-- charge leaves the energy untouched.
function Energy:buy(count, charge, timestamp)
  if not positive(count) then return nil, "ENERGY_INVALID_COUNT" end
  local config = self.config
  self:settle(timestamp)
  local state = stateOf(self.actor)
  if config.buyCosts == nil then return nil, "ENERGY_BUY_UNAVAILABLE" end
  local limit = config.buyLimit or state.maxBuyTimes or 0
  if limit <= 0 or state.curBuyTimes >= limit then return nil, "ENERGY_BUY_LIMIT" end
  if state.curEnergy >= config.max then return nil, "ENERGY_ALREADY_FULL" end
  local cost = config.buyCosts[state.curBuyTimes + 1]
  if cost == nil then return nil, "ENERGY_BUY_UNAVAILABLE" end
  local granted = math.min(count, config.max - state.curEnergy)
  if charge ~= nil then
    local paid, reason = charge(cost, granted)
    if not paid then return nil, reason or "ENERGY_CHARGE_FAILED" end
  end
  local wasFull = state.curEnergy >= config.max
  state.curEnergy = state.curEnergy + granted
  state.curBuyTimes = state.curBuyTimes + 1
  state.maxBuyTimes = limit
  if state.curEnergy >= config.max then
    state.curEnergy = config.max
    state.recoverDoneStamp = math.floor((timestamp or self.now()))
    state.nextRecoverStamp = 0
  elseif wasFull then
    state.nextRecoverStamp = (timestamp or self.now()) + config.interval
  end
  return true, { grant = granted, cost = cost }
end

-- Grants from quests or mail discard overflow at the cap and keep the recovery
-- anchor consistent.
function Energy:grant(count, timestamp)
  if not integer(count) then return nil, "ENERGY_INVALID_COUNT" end
  if count == 0 then return true end
  self:settle(timestamp)
  local state = stateOf(self.actor)
  local before = state.curEnergy
  state.curEnergy = math.min(self.config.max, before + count)
  if state.curEnergy >= self.config.max then
    state.curEnergy = self.config.max
    state.recoverDoneStamp = math.floor((timestamp or self.now()))
    state.nextRecoverStamp = 0
  end
  return true, state.curEnergy - before
end

-- Energy-to-items exchange: settle first so a client cannot exchange points
-- that had not recovered yet, and take the wallet side in the same step.
function Energy:exchange(spend, items, wallet, timestamp)
  if not positive(spend) then return nil, "ENERGY_INVALID_COUNT" end
  self:settle(timestamp)
  local state = stateOf(self.actor)
  if state.curEnergy < spend then return nil, "ENERGY_NOT_ENOUGH" end
  if items ~= nil and wallet ~= nil then
    local enough, reason = wallet:enough(items)
    if not enough then return nil, reason or "ITEM_NOT_ENOUGH" end
    wallet:grant(items)
  end
  local wasFull = state.curEnergy >= self.config.max
  state.curEnergy = state.curEnergy - spend
  if wasFull then
    state.recoverDoneStamp = 0
    state.nextRecoverStamp = (timestamp or self.now()) + self.config.interval
  end
  return true
end

-- Items-to-energy exchange (ExchangeEnergyReq): the request names item uids, so
-- the wallet resolves them to item ids and the configuration decides how many
-- points one item is worth. Points past the cap stay discarded, never stored.
function Energy:recharge(entries, wallet, timestamp)
  if type(entries) ~= "table" or #entries == 0 then return nil, "ENERGY_INVALID_COUNT" end
  local config = self.config
  if config.exchange == nil then return nil, "ENERGY_EXCHANGE_UNAVAILABLE" end
  if wallet == nil then return nil, "READ_ONLY" end
  self:settle(timestamp)
  local state = stateOf(self.actor)
  if state.curEnergy >= config.max then return nil, "ENERGY_ALREADY_FULL" end
  local points, resolved = 0, {}
  for _, entry in ipairs(entries) do
    local count = entry.count
    if not positive(count) then return nil, "ENERGY_INVALID_COUNT" end
    local item = wallet:find(entry.itemUid)
    if item == nil then return nil, "INVALID_ITEM_UID" end
    local rate = config.exchange[item.itemId]
    if not positive(rate) then return nil, "ENERGY_EXCHANGE_UNAVAILABLE" end
    points = points + count * rate
    resolved[#resolved + 1] = { itemId = item.itemId, itemUid = entry.itemUid, count = count }
  end
  local paid, reason = wallet:deduct(resolved)
  if not paid then return nil, reason or "ITEM_NOT_ENOUGH" end
  local granted = math.min(points, config.max - state.curEnergy)
  state.curEnergy = state.curEnergy + granted
  if state.curEnergy >= config.max then
    state.curEnergy = config.max
    state.recoverDoneStamp = math.floor(timestamp or self.now())
    state.nextRecoverStamp = 0
  end
  return true, { granted = granted, points = points, items = paid }
end

return Energy
