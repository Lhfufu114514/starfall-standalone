-- Tests for the standalone energy model: cap, settled recovery, buy ladder,
-- grants and exchange. The numbers below are fixtures; the production cadence
-- arrives from configuration.

local root = arg[1] or "."
local Energy = assert(loadfile(root .. "/runtime/StandaloneEnergy.lua"))()
local Wallet = assert(loadfile(root .. "/runtime/StandaloneWallet.lua"))()

local passed = 0
local failed = 0

local function check(name, condition, detail)
  if condition then
    passed = passed + 1
  else
    failed = failed + 1
    io.write("FAIL ", name, detail and ("  (" .. tostring(detail) .. ")") or "", "\n")
  end
end

local T0 = 1700000000
local function config(over)
  local base = { max = 90, interval = 360, amount = 1, buyLimit = 5, buyCosts = { 30, 50, 80, 120, 200 } }
  for key, value in pairs(over or {}) do base[key] = value end
  return base
end

local function actor(energy)
  return { level = 3, energy = energy }
end

-- 1. configuration validation
do
  check("config/table", select(2, Energy.validate(nil)) == "ENERGY_INVALID_CONFIG")
  check("config/max", select(2, Energy.validate(config { max = 0 })) == "ENERGY_INVALID_CONFIG")
  check("config/interval", select(2, Energy.validate(config { interval = 0 })) == "ENERGY_INVALID_CONFIG")
  check("config/amount", select(2, Energy.validate(config { amount = 0 })) == "ENERGY_INVALID_CONFIG")
  check("config/ok", Energy.validate(config()) == true)
  local empty = actor(nil)
  local model, reason = Energy.new(empty, config(), function() return T0 end)
  check("new/ok", model ~= nil, reason)
  check("new/cap-sync", empty.energy.energyRecoverLimit == 90)
  check("new/buy-limit-sync", empty.energy.maxBuyTimes == 5)
  check("new/default-zero", empty.energy.curEnergy == 0)
end

-- 2. recovery only moves when a whole interval passed
do
  local a = actor { curEnergy = 10 }
  local model = Energy.new(a, config(), function() return T0 end)
  model:settle(T0)
  check("settle/anchor", a.energy.nextRecoverStamp == T0 + 360)
  check("settle/unchanged", a.energy.curEnergy == 10)
  model:settle(T0 + 359)
  check("settle/not-yet", a.energy.curEnergy == 10)
  model:settle(T0 + 360)
  check("settle/one-tick", a.energy.curEnergy == 11)
  check("settle/next", a.energy.nextRecoverStamp == T0 + 720)
  model:settle(T0 + 360 + 360 * 3)
  check("settle/three-more", a.energy.curEnergy == 14)
end

-- 3. long offline periods accumulate and stop at the cap
do
  local a = actor { curEnergy = 80, nextRecoverStamp = T0 }
  local model = Energy.new(a, config(), function() return T0 end)
  model:settle(T0 + 360 * 100)
  check("cap/exact", a.energy.curEnergy == 90, a.energy.curEnergy)
  check("cap/done-stamp", a.energy.recoverDoneStamp == T0 + 360 * 10, a.energy.recoverDoneStamp - T0)
  check("cap/no-anchor", a.energy.nextRecoverStamp == 0)
  local pending = Energy.pending(a.energy, config(), T0 + 360 * 100)
  check("cap/pending-zero", pending == 0)
end

-- 4. consume is all-or-nothing and reopens recovery at full
do
  local a = actor { curEnergy = 5 }
  local model = Energy.new(a, config(), function() return T0 end)
  local ok, reason = model:consume(6)
  check("consume/refuse", ok == nil and reason == "ENERGY_NOT_ENOUGH")
  check("consume/refuse-intact", a.energy.curEnergy == 5)
  local spent = model:consume(5)
  check("consume/ok", spent == true and a.energy.curEnergy == 0)
  check("consume/invalid", select(2, model:consume(0)) == "ENERGY_INVALID_COUNT")
  local full = actor { curEnergy = 90 }
  local fullModel = Energy.new(full, config(), function() return T0 end)
  fullModel:consume(10)
  check("consume/reopen", full.energy.nextRecoverStamp == T0 + 360)
  check("consume/reopen-done", full.energy.recoverDoneStamp == 0)
end

-- 5. buy ladder, refusal paths and truncation at the cap
do
  local a = actor { curEnergy = 0 }
  local model = Energy.new(a, config(), function() return T0 end)
  local ok, reason = model:buy(10)
  check("buy/ok", ok == true, reason)
  check("buy/truncate", a.energy.curEnergy == 10)
  check("buy/times", a.energy.curBuyTimes == 1)
  local refused = actor { curEnergy = 0 }
  local noCosts = config()
  noCosts.buyCosts = nil
  local refusedModel = Energy.new(refused, noCosts, function() return T0 end)
  check("buy/unavailable", select(2, refusedModel:buy(1)) == "ENERGY_BUY_UNAVAILABLE")
  local full = actor { curEnergy = 90 }
  local fullModel = Energy.new(full, config(), function() return T0 end)
  check("buy/full", select(2, fullModel:buy(1)) == "ENERGY_ALREADY_FULL")
  local limit = actor { curEnergy = 0, curBuyTimes = 5 }
  local limitModel = Energy.new(limit, config(), function() return T0 end)
  check("buy/limit", select(2, limitModel:buy(1)) == "ENERGY_BUY_LIMIT")
  local near = actor { curEnergy = 88 }
  local nearModel = Energy.new(near, config(), function() return T0 end)
  local bought, info = nearModel:buy(10)
  check("buy/truncated-cap", bought == true and near.energy.curEnergy == 90 and info.grant == 2)
  check("buy/cost-record", info.cost == 30)
end

-- 6. a refused charge leaves energy and counters untouched
do
  local a = actor { curEnergy = 1 }
  local model = Energy.new(a, config(), function() return T0 end)
  local ok, reason = model:buy(1, function() return nil, "ITEM_NOT_ENOUGH" end)
  check("buy/charge-refused", ok == nil and reason == "ITEM_NOT_ENOUGH")
  check("buy/charge-intact", a.energy.curEnergy == 1)
  check("buy/charge-times", a.energy.curBuyTimes == 0)
  local charges = {}
  local paid = model:buy(2, function(cost, granted)
    charges[#charges + 1] = tostring(cost) .. "/" .. tostring(granted)
    return true
  end)
  check("buy/charge-ok", paid == true and charges[1] == "30/2")
  check("buy/charge-applied", a.energy.curEnergy == 3)
end

-- 7. grants discard overflow instead of wrapping
do
  local a = actor { curEnergy = 85 }
  local model = Energy.new(a, config(), function() return T0 end)
  local ok, granted = model:grant(20)
  check("grant/ok", ok == true and granted == 5)
  check("grant/capped", a.energy.curEnergy == 90)
  check("grant/done", a.energy.recoverDoneStamp == T0 and a.energy.nextRecoverStamp == 0)
  check("grant/invalid", select(2, model:grant(-1)) == "ENERGY_INVALID_COUNT")
end

-- 8. exchange settles first and takes the wallet side atomically
do
  local a = actor { curEnergy = 90 }
  local model = Energy.new(a, config(), function() return T0 end)
  local items = { { itemId = 21000003, itemUid = 7, count = 100 } }
  local wallet = Wallet.new({ { itemId = 21000003, itemUid = 7, count = 500 } }, function() return 8 end)
  local ok = model:exchange(60, items, wallet)
  check("exchange/ok", ok == true and a.energy.curEnergy == 30)
  check("exchange/granted", wallet:total(21000003) == 600)
  check("exchange/reopen", a.energy.nextRecoverStamp == T0 + 360)
  local poor = actor { curEnergy = 0 }
  local poorModel = Energy.new(poor, config(), function() return T0 end)
  check("exchange/refuse", select(2, poorModel:exchange(10, nil, wallet)) == "ENERGY_NOT_ENOUGH")
  -- The wallet holds a different item, so the exchange side is legitimately refused.
  local thin = Wallet.new({ { itemId = 21000003, itemUid = 7, count = 5 } }, function() return 9 end)
  local rich = actor { curEnergy = 90 }
  local richModel = Energy.new(rich, config(), function() return T0 end)
  local exchanged, reason = richModel:exchange(10, { { itemId = 21000004, itemUid = 8, count = 1 } }, thin)
  check("exchange/wallet-refuse", exchanged == nil and reason == "ITEM_NOT_ENOUGH")
  check("exchange/energy-intact", rich.energy.curEnergy == 90)
end

-- 9. an unsettled client cannot spend points that had not recovered yet
do
  local a = actor { curEnergy = 3, nextRecoverStamp = T0 + 360 }
  local model = Energy.new(a, config(), function() return T0 end)
  local ok, reason = model:consume(10, T0)
  check("guard/not-recovered", ok == nil and reason == "ENERGY_NOT_ENOUGH")
end

-- 10. the reported state uses the protobuf field names
do
  local a = actor { curEnergy = 12 }
  local model = Energy.new(a, config(), function() return T0 end)
  model:settle(T0)
  local state = model:state(T0 + 360)
  check("state/cur", state.curEnergy == 13)
  check("state/limit", state.energyRecoverLimit == 90)
  check("state/times", state.curBuyTimes == 0 and state.maxBuyTimes == 5)
  check("state/anchor", state.nextRecoverStamp == T0 + 720)
  check("state/done", state.recoverDoneStamp == 0)
end

-- 11. items-to-energy exchange settles first and moves both sides atomically
do
  local a = actor { curEnergy = 0 }
  local items = { { itemId = 21000024, itemUid = 11, count = 3 } }
  local wallet = Wallet.new(items, function() return 12 end)
  local model = Energy.new(a, config { exchange = { [21000024] = 60 } }, function() return T0 end)
  local ok, info = model:recharge({ { itemUid = 11, count = 2 } }, wallet)
  check("recharge/ok", ok == true, info)
  check("recharge/energy", a.energy.curEnergy == 90, a.energy.curEnergy)
  check("recharge/deducted", wallet:total(21000024) == 1)
  check("recharge/points", info.points == 120 and info.granted == 90)

  local noConfig = actor { curEnergy = 0 }
  local noConfigModel = Energy.new(noConfig, config(), function() return T0 end)
  check("recharge/no-config", select(2, noConfigModel:recharge({ { itemUid = 11, count = 1 } }, wallet)) == "ENERGY_EXCHANGE_UNAVAILABLE")

  local missing = actor { curEnergy = 0 }
  local missingWallet = Wallet.new({ { itemId = 21000024, itemUid = 11, count = 1 } }, function() return 13 end)
  local missingModel = Energy.new(missing, config { exchange = { [21000024] = 60 } }, function() return T0 end)
  check("recharge/unknown-uid", select(2, missingModel:recharge({ { itemUid = 99, count = 1 } }, missingWallet)) == "INVALID_ITEM_UID")

  local poor = actor { curEnergy = 0 }
  local poorWallet = Wallet.new({ { itemId = 21000024, itemUid = 14, count = 1 } }, function() return 15 end)
  local poorModel = Energy.new(poor, config { exchange = { [21000024] = 60 } }, function() return T0 end)
  local poorOk, poorReason = poorModel:recharge({ { itemUid = 14, count = 5 } }, poorWallet)
  check("recharge/not-enough", poorOk == nil and poorReason == "ITEM_NOT_ENOUGH")
  check("recharge/not-enough-energy", poor.energy.curEnergy == 0)
  check("recharge/not-enough-items", poorWallet:total(21000024) == 1)

  local nearly = actor { curEnergy = 85 }
  local nearlyWallet = Wallet.new({ { itemId = 21000024, itemUid = 16, count = 1 } }, function() return 17 end)
  local nearlyModel = Energy.new(nearly, config { exchange = { [21000024] = 60 } }, function() return T0 end)
  local capped, cappedInfo = nearlyModel:recharge({ { itemUid = 16, count = 1 } }, nearlyWallet)
  check("recharge/cap", capped == true and nearly.energy.curEnergy == 90 and cappedInfo.granted == 5)
  check("recharge/cap-done", nearly.energy.nextRecoverStamp == 0 and nearly.energy.recoverDoneStamp == T0)

  local full = actor { curEnergy = 90 }
  local fullWallet = Wallet.new({ { itemId = 21000024, itemUid = 18, count = 1 } }, function() return 19 end)
  local fullModel = Energy.new(full, config { exchange = { [21000024] = 60 } }, function() return T0 end)
  check("recharge/full", select(2, fullModel:recharge({ { itemUid = 18, count = 1 } }, fullWallet)) == "ENERGY_ALREADY_FULL")

  local fresh = actor {}
  local freshModel = Energy.new(fresh, config {}, function() return T0 end)
  check("ensure/fresh-initialises", freshModel:ensure(T0) == true)
  check("ensure/fresh-full", freshModel:state(T0).curEnergy == 90)
  check("ensure/fresh-no-countdown", freshModel:state(T0).nextRecoverStamp == 0)
  check("ensure/second-call-false", freshModel:ensure(T0) == false)

  local drained = actor { curEnergy = 0, nextRecoverStamp = T0 + 360 }
  local drainedModel = Energy.new(drained, config {}, function() return T0 end)
  check("ensure/drained-keeps-state", drainedModel:ensure(T0) == false)
  check("ensure/drained-still-empty", drainedModel:state(T0).curEnergy == 0)
end

if failed > 0 then
  io.write("ENERGY_FAILED ", failed, " / ", passed + failed, "\n")
  os.exit(1)
end
io.write("ENERGY_OK ", passed, "\n")
