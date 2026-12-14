local root = arg[1]
package.path = root .. "/runtime/?.lua;" .. package.path

-- Runtime config stubs: the real values come from the client's tables, so the
-- test pins the same numbers the extraction found.
local NOW = 1797000000
local REAL_TIME = os.time
os.time = function() return NOW end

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
        [70010041] = {array_value = {"1:21110001:1", "1:21110004:1"}},
        [70010042] = {array_value = {"1:21110002:1"}},
      }
      return rows[id]
    end
    if name == "BaseItem" then
      local rows = {
        [21110001] = {view_item = {"1:21000004:30"}},
        [21110002] = {view_item = {"1:21000004:120"}},
        [21110004] = {view_item = {"1:21000004:60"}},
        [21000001] = {},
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
        cost = "1:21000001:" .. (40 + index * 20), reward = "1:21000004:100"}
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

local function copy(items)
  local draft = {}
  for index, entry in ipairs(items) do
    draft[index] = {itemUid = entry.itemUid, uin = entry.uin, itemId = entry.itemId,
      count = entry.count, expireStamp = entry.expireStamp}
  end
  return draft
end

local function harness(profile)
  local replies, pushed = {}, {}
  local shared = {items = Items, push = function(name, payload) pushed[#pushed + 1] = {name, payload} end}
  local uid = 900
  local function write(name, apply, after)
    replies[name] = function(request)
      local draft = {profile = profile, actor = profile.actor, items = copy(profile.items)}
      local result, code, changed = apply(draft, request, nil, function()
        uid = uid + 1
        return uid
      end)
      if result == nil then return nil, code end
      profile.items = draft.items
      profile.actor = draft.actor
      if after then after(profile, request, changed) end
      return result
    end
  end
  Energy.bind(replies, profile, write, {}, shared)
  return replies, pushed
end

-- 1. A fresh save starts empty, one tick short of the level cap timer.
local fresh = {actor = {uin = 10001, level = 3}, items = {}}
local replies, pushed = harness(fresh)
local info = replies.GetEnergyRecoverInfoReq({})
equal(info.curEnergy, 0, "fresh energy")
equal(info.energyRecoverLimit, 90, "fresh limit")
equal(info.nextRecoverStamp, NOW + 360, "fresh next")
equal(info.recoverDoneStamp, NOW + 360 * 90, "fresh done")
equal(fresh.actor.energy.nextRecoverStamp, NOW + 360, "fresh state")
equal(#pushed, 0, "fresh no push")

-- 2. At the cap no timer is reported.
local full = {actor = {uin = 10001, level = 3}, items = {row(1, 21000004, 90)}}
local fullReplies, fullPush = harness(full)
info = fullReplies.GetEnergyRecoverInfoReq({})
equal(info.curEnergy, 90, "full energy")
equal(info.nextRecoverStamp, 0, "full next")
equal(info.recoverDoneStamp, 0, "full done")
equal(#fullPush, 0, "full no push")

-- 3. Overdue ticks materialise and notify the item cache once.
local stale = {actor = {uin = 10001, level = 3, energy = {nextRecoverStamp = NOW - 3600}},
  items = {row(2, 21000004, 10)}}
local staleReplies, stalePush = harness(stale)
info = staleReplies.GetEnergyRecoverInfoReq({})
equal(info.curEnergy, 21, "recovered 11 ticks")
equal(stale.actor.energy.nextRecoverStamp, NOW - 3600 + 11 * 360, "recovered anchor")
equal(#stalePush, 1, "recovered push")
equal(stalePush[1][2].items[1].count, 21, "recovered pushed count")

-- 4. A later read without elapsed time changes nothing and pushes nothing.
local idlePush = 0
local idleCount = stalePush[1][2].items[1].count
local before = #stalePush
info = staleReplies.GetEnergyRecoverInfoReq({})
equal(info.curEnergy, idleCount, "idle unchanged")
equal(#stalePush, before, "idle no push")
idlePush = idlePush + 0

-- 5. Exchange converts only candidate items at the table rate.
local wallet = {actor = {uin = 10001, level = 3}, items = {row(3, 21110001, 2), row(4, 21000005, 1)}}
local exchangeReplies, exchangePush = harness(wallet)
local result, code = exchangeReplies.ExchangeEnergyReq({items = {[3] = 1}})
assert(result, "exchange result " .. tostring(code))
equal(Items.count(wallet.items, 21000004), 30, "exchange rate")
equal(Items.count(wallet.items, 21110001), 1, "exchange spent")
equal(#exchangePush, 1, "exchange push")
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
local bought = shopReplies.BuyCountResourceReq({timesType = 1, count = 2})
assert(bought, "buy result")
equal(bought.timesType, 1, "buy timesType")
equal(bought.cntResources[21000004], 200, "buy reward")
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

-- 9. Purchased energy is clamped by the overflow table, not the level cap.
local topping = {actor = {uin = 10001, level = 3}, items = {row(8, 21000004, 90), row(9, 21000001, 500)}}
local toppingReplies = harness(topping)
assert(toppingReplies.BuyCountResourceReq({timesType = 1, count = 1}), "topping buy")
equal(Items.count(topping.items, 21000004), 190, "topping passes level cap")

os.time = REAL_TIME
print("ENERGY_OK")
