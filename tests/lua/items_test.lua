local root = arg[1]
package.path = root .. "/runtime/?.lua;" .. package.path

local Items = require("StandaloneItems")

local function equal(actual, expected, message)
  if actual ~= expected then
    error((message or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

local function row(uid, itemId, count, expire)
  return {itemUid = uid, uin = 10001, itemId = itemId, count = count, expireStamp = expire or 0}
end

-- 1. Named and positional ItemInfo fields are both understood.
local named = {itemUid = 7, itemId = 21000003, count = 3}
local positional = {[1] = 8, [4] = 21000004, [3] = 9}
equal(Items.uid(named), 7, "named uid")
equal(Items.id(named), 21000003, "named id")
equal(Items.uid(positional), 8, "positional uid")
equal(Items.id(positional), 21000004, "positional id")
equal(Items.uid({}), nil, "missing uid")

-- 2. Counts add up across time-limited and permanent copies.
local items = {row(1, 21000003, 100), row(2, 21000003, 50, 1800000000), row(3, 21000004, 80)}
equal(Items.count(items, 21000003), 150, "count sums copies")
equal(Items.count(items, 21000005), 0, "count missing")

-- 3. Stack only reuses permanent rows, so expiring copies stay separate.
equal(Items.stack(items, 21000003), items[1], "stack permanent")
equal(Items.stack(items, 21000004), items[3], "stack energy")
equal(Items.stack(items, 21000005), nil, "stack missing")

-- 4. Grant merges into the permanent row, or asks the ledger for a new uid.
local allocate = 0
local function nextUid() allocate = allocate + 1; return 100 + allocate end
assert(Items.grant(items, 21000003, 25, 10001, nextUid))
equal(Items.count(items, 21000003), 175, "grant merged")
assert(Items.grant(items, 21000005, 4, 10001, nextUid))
equal(Items.count(items, 21000005), 4, "grant created")
equal(Items.uid(items[#items]), 101, "grant uid")
local created, code = Items.grant({}, 21000006, 1, 10001, function() return nil end)
equal(created, nil, "grant without uid")
equal(code, "ITEM_UID_EXHAUSTED", "grant uid code")

-- 5. Take deducts the named row and removes it at zero.
local taken, left = Items.take(items, Items.uid(items[3]), 80)
assert(taken, "take energy")
equal(left, 0, "take reports zero")
equal(#items, 3, "take removed row")
local missing, missingCode = Items.take(items, 999, 1)
equal(missing, nil, "take missing")
equal(missingCode, "ITEM_NOT_EXIST", "take missing code")
local poor, poorCode = Items.take(items, Items.uid(items[1]), 100000)
equal(poor, nil, "take too many")
equal(poorCode, "ITEM_NOT_ENOUGH", "take too many code")

-- 6. Validation rejects duplicate uids, bad counts and negative expiry.
local json = {
  isArray = function(value) return type(value) == "table" end,
  isObject = function(value) return type(value) == "table" end,
}
assert(not Items.valid({items = {row(1, 21000003, 1), row(1, 21000004, 1)}}, json), "duplicate uid")
assert(not Items.valid({items = {row(1, 21000003, 0)}}, json), "zero count")
assert(not Items.valid({items = {row(1, 21000003, 1, -1)}}, json), "negative expiry")
assert(Items.valid({items = {row(1, 21000003, 1)}}, json), "valid row")

local copies = {row(10, 21110004, 2)}
assert(Items.grant(copies,21110004,1,10001,nextUid,1800000000))
assert(#copies==2 and copies[1].count==2 and copies[2].expireStamp==1800000000)
assert(not Items.grant(copies,21110004,math.maxinteger,10001,nextUid))
assert(copies[1].count==2)
print("ITEMS_OK")
