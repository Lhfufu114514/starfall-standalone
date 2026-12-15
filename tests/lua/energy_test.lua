local root = arg[1]
package.path = root .. "/runtime/?.lua;" .. package.path

-- Runtime config stubs: the real values come from the client's tables, so the
-- test pins the same numbers the extraction found.
local NOW = 1797000000
ProtoEnum = {TUPLE_TYPE = {ITEM=1}}

TableData = {
  GetConfig = function(id, name)
    if name == "BasePlayerLevelUp" then
      local rows = {[1] = {max_energy = 80}, [3] = {max_energy = 90}, [10] = {max_energy = 120}}
      return rows[id]
    end
    if name == "BaseFixed" then
      local rows = {
        [70010002] = {int_value = 360},
        [70010003] = {int_value = 1650},
        [70010041] = {array_value = "21110004|21110003|21110001"},
        [70010042] = {array_value = "21110006|21110005|21110002"},
      }
      return rows[id]
    end
    if name == "BaseItem" then
      local rows = {
        [21110001] = {view_item = {"1:21000004:30"}},
        [21110002] = {view_item = {"1:21000004:120"}},
        [21110004] = {view_item = {"1:21000004:60"}},
        [21000001] = {},
        [21000004] = {},
      }
      return rows[id]
    end
    return nil
  end,
  GetTable = function(name)
    if name ~= "BaseBuyTime" then return nil end
    local rows = {}
    for index = 1, 8 do
      rows[index] = {type = 1, start = index, finish = index,
        cost = {"1:21000001:" .. (40 + index * 20)}, reward = {"1:21000004:100"}}
    end
    rows[9] = {type = 2, start = 1, finish = 1, cost = "1:21000001:1", reward = "1:21000004:1"}
    return rows
  end,
}

local Items = require("StandaloneItems")
local Energy = require("StandaloneEnergy")

local function equal(actual, expected, message)
  if actual ~= expected then
    error((message or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

local function row(uid, itemId, count)
  return {itemUid = uid, uin = 10001, itemId = itemId, count = count, expireStamp = 0}
end

local json = require("StandaloneJson")
local shared = {items=Items, energy=Energy, wallet=require("StandaloneWallet"),
  clock=require("StandaloneClock").new({now=function() return NOW end})}
local original, batches = shared.wallet.apply, 0
shared.wallet.apply = function(...)
  batches=batches+1
  return original(...)
end

local function harness(profile)
  local replies, changes = {}, {}
  local uid = 900
  local function allocate() uid=uid+1 return uid end
  local function change(apply, request)
    local draft = json.decode(json.encode(profile))
    local result, reason = apply(draft, request, nil, allocate)
    if not result then return nil, reason end
    assert(Energy.settle(draft, shared, allocate))
    local delta = Items.delta(profile.items, draft.items)
    if delta then changes[#changes+1] = delta end
    profile.items, profile.actor = draft.items, draft.actor
    return result
  end
  assert(change(function() return {} end))
  Energy.bind(replies,profile,function(name, apply)
    replies[name]=function(request) return change(apply,request) end
  end,json,shared)
  return replies, changes
end

-- 1. A fresh save starts empty, one tick short of the level cap timer.
local fresh = {actor = {uin = 10001, level = 3}, items = {}}
local replies, pushed = harness(fresh)
local info = assert(replies.GetEnergyRecoverInfoReq({}).info, "missing info envelope")
equal(info.curEnergy, 0, "fresh energy")
equal(info.energyRecoverLimit, 90, "fresh limit")
equal(info.nextRecoverStamp, NOW + 360, "fresh next")
equal(info.recoverDoneStamp, NOW + 360 * 90, "fresh done")
equal(fresh.actor.energy.nextRecoverStamp, NOW + 360, "fresh state")
equal(#pushed, 0, "fresh no push")

-- 2. At the cap no timer is reported.
local full = {actor = {uin = 10001, level = 3}, items = {row(1, 21000004, 90)}}
local fullReplies, fullPush = harness(full)
info = fullReplies.GetEnergyRecoverInfoReq({}).info
equal(info.curEnergy, 90, "full energy")
equal(info.nextRecoverStamp, 0, "full next")
equal(info.recoverDoneStamp, 0, "full done")
equal(#fullPush, 0, "full no push")

-- 3. Overdue ticks materialise and notify the item cache once.
local stale = {actor = {uin = 10001, level = 3, energy = {nextRecoverStamp = NOW - 3600}},
  items = {row(2, 21000004, 10)}}
local staleReplies, stalePush = harness(stale)
info = staleReplies.GetEnergyRecoverInfoReq({}).info
equal(info.curEnergy, 21, "recovered 11 ticks")
equal(stale.actor.energy.nextRecoverStamp, NOW - 3600 + 11 * 360, "recovered anchor")
equal(#stalePush, 1, "recovered push")
equal(batches, 1, "natural recovery uses the common wallet")
equal(stalePush[1].items[1].count, 21, "recovered pushed count")

-- 4. A later read without elapsed time changes nothing and pushes nothing.
local idleCount = stalePush[1].items[1].count
local before = #stalePush
info = staleReplies.GetEnergyRecoverInfoReq({}).info
equal(info.curEnergy, idleCount, "idle unchanged")
equal(#stalePush, before, "idle no push")


-- 5. Exchange converts only candidate items at the table rate.
local wallet = {actor = {uin = 10001, level = 3}, items = {row(3, 21110001, 2), row(4, 21000005, 1)}}
local exchangeReplies, exchangePush = harness(wallet)
local result, code = exchangeReplies.ExchangeEnergyReq({items = {[3] = 1}})
assert(result, "exchange result " .. tostring(code))
equal(Items.count(wallet.items, 21000004), 30, "exchange rate")
equal(Items.count(wallet.items, 21110001), 1, "exchange spent")
equal(#exchangePush, 1, "exchange push")
equal(batches, 2, "exchange uses the common wallet")
local none, reason = exchangeReplies.ExchangeEnergyReq({items = {[4] = 1}})
equal(none, nil, "exchange not candidate")
equal(reason, "ENERGY_EXCHANGE_UNAVAILABLE", "exchange code")
none, reason = exchangeReplies.ExchangeEnergyReq({items = {[3] = 5}})
equal(reason, "ITEM_NOT_ENOUGH", "exchange short")
none, reason = exchangeReplies.ExchangeEnergyReq({items = {[3] = 0}})
equal(reason, "INVALID_ENERGY_EXCHANGE", "exchange zero")

-- 6. Exchange fills a missing stack within the 1650 overflow limit.
local empty = {actor = {uin = 10001, level = 3}, items = {row(5, 21110004, 1)}}
local emptyReplies = harness(empty)
assert(emptyReplies.ExchangeEnergyReq({items = {[5] = 1}}), "exchange empty")
equal(Items.count(empty.items, 21000004), 60, "exchange created stack")
equal(Items.uid(empty.items[#empty.items]), 901, "exchange uid")

-- 7. Buying charges 欧泊 per purchase number and grants energy.
local shop = {actor = {uin = 10001, level = 3}, items = {row(6, 21000001, 200)}}
local shopReplies, shopPush = harness(shop)
local beforeBuy = batches
local bought = shopReplies.BuyCountResourceReq({timesType = 1, count = 2})
equal(batches, beforeBuy+1, "purchase uses a single wallet batch")
assert(bought, "buy result")
equal(bought.timesType, 1, "buy timesType")
equal(bought.cntResources[1], 2, "purchased count from EnergyService")
equal(Items.count(shop.items, 21000001), 60, "buy cost")
equal(shop.actor.energy.curBuyTimes, 2, "buy times")
equal(#shopPush, 1, "buy push")

-- 8. Buy refusals: wrong type, too many, not enough currency.
local broke = harness({actor = {uin = 10001, level = 3}, items = {row(7, 21000001, 10)}})
local none, reason = broke.BuyCountResourceReq({timesType = 2, count = 1})
equal(reason, "INVALID_TIMES_TYPE", "buy type")
none, reason = broke.BuyCountResourceReq({timesType = 1, count = 0})
equal(reason, "INVALID_BUY_TIMES", "buy zero")
none, reason = broke.BuyCountResourceReq({timesType = 1, count = 9})
equal(reason, "INVALID_BUY_TIMES", "buy over max")
none, reason = broke.BuyCountResourceReq({timesType = 1, count = 1})
equal(reason, "ITEM_NOT_ENOUGH", "buy short")

-- 9. Purchases can exceed the natural cap, but never lose part of a paid grant.
local topping = {actor = {uin = 10001, level = 3}, items = {row(8, 21000004, 90), row(9, 21000001, 500)}}
local toppingReplies = harness(topping)
assert(toppingReplies.BuyCountResourceReq({timesType = 1, count = 1}), "topping buy")
equal(Items.count(topping.items, 21000004), 190, "topping passes level cap")

local expired = {actor={level=3,uin=10001},items={row(11,21110004,1)}}
expired.items[1].expireStamp=NOW-1
assert(not harness(expired).ExchangeEnergyReq({items={[11]=1}}))
local near = {actor={level=3,uin=10001},items={row(12,21000004,1600),row(13,21000001,120)}}
assert(not harness(near).BuyCountResourceReq({timesType=1,count=1}))
equal(Items.count(near.items,21000001),120,"over cap must not charge")
local exact = {actor={level=3,uin=10001},items={row(1,21000004,1550),row(2,21000001,60)}}
assert(harness(exact).BuyCountResourceReq({timesType=1,count=1}))
assert(Items.count(exact.items,21000004)==1650 and Items.count(exact.items,21000001)==0)
local short = {actor={level=3,uin=10001},items={row(1,21000001,59)}}
assert(not harness(short).BuyCountResourceReq({timesType=1,count=1}))
assert(Items.count(short.items,21000001)==59 and short.actor.energy.curBuyTimes==0)
local fullDay={actor={level=3,uin=10001},items={row(1,21000001,1040)}}
local all=harness(fullDay)
assert(all.BuyCountResourceReq({timesType=1,count=8}).cntResources[1]==8)
assert(Items.count(fullDay.items,21000001)==0 and Items.count(fullDay.items,21000004)==800)
assert(not all.BuyCountResourceReq({timesType=1,count=1}))
local start=shared.clock:start("day", NOW)
NOW=start+86400-1
assert(Energy.settle(fullDay,shared) and fullDay.actor.energy.curBuyTimes==8)
NOW=NOW+1
assert(Energy.settle(fullDay,shared) and fullDay.actor.energy.curBuyTimes==0)
fullDay.actor.energy.curBuyTimes=3
NOW=NOW-1
assert(Energy.settle(fullDay,shared) and fullDay.actor.energy.curBuyTimes==3)

-- The request started before reset. The host clock has since crossed it and
-- the cost would now be expired. Every handler must use the supplied time.
local function requestAtReset(name, request, cost)
  NOW = 1801429200
  local draft = {actor={uin=10001,level=3,energy={buyDay=20849,curBuyTimes=1,maxBuyTimes=8}},
    items={row(1,21000004,100),cost}}
  cost.expireStamp = NOW
  local replies, session = {}, {}
  function session:transact(key, params, apply)
    local result, reason = apply(draft, function() return 3 end)
    if not result then return nil, reason end
    return {receipt={result=result}, profile=draft}
  end
  shared.clockModule = require("StandaloneClock")
  require("StandaloneBootstrap").bind(replies, {session=1,profile=draft}, json, {shared.wallet,Energy}, shared)
  local result, reason = replies[name](request, {session=session,sequence=1,now=NOW-1})
  assert(result, name.." must use the pre-reset timestamp: "..tostring(reason))
  assert(draft.clock.day==20849 and draft.actor.energy.buyDay==20849)
  assert(not Items.find(draft.items,2))
  return result, draft
end
local response, paid = requestAtReset("BuyCountResourceReq",{timesType=1,count=1},row(2,21000001,80))
assert(paid.actor.energy.curBuyTimes==2 and response.cntResources[1]==2)
local _, redeemed = requestAtReset("ExchangeEnergyReq",{items={[2]=1}},row(2,21110004,1))
assert(Items.count(redeemed.items,21000004)==160)
local debit = {items={{tupleType=1,itemId=21000001,count=30}}}
requestAtReset("ConsumeItemReq",debit,row(2,21000001,30))
print("ENERGY_OK")
