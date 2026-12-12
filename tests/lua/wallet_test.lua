local root = arg[1]
package.path = root .. "/runtime/?.lua;" .. package.path

local Wallet = require("StandaloneWallet")

local function equal(actual, expected, message)
  if actual ~= expected then
    error((message or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

-- Runs fn and requires a refusal with the exact code.
local function refuse(code, message, fn)
  local result, failure = fn()
  equal(result, nil, message .. " result")
  equal(failure, code, message .. " code")
end

local uid = 0

-- 1. An empty wallet answers "not enough" and refuses to deduct.
local empty = assert(Wallet.new({}, nil))
equal(empty:enough({{itemId = 21000003, count = 1}}), false, "empty enough")
refuse("ITEM_NOT_ENOUGH", "empty deduct", function() return empty:deduct({{itemId = 21000003, count = 1}}) end)
equal(empty:total(21000003), 0, "empty total")

-- 2. Grant allocates uids from the transaction ledger and merges stacks.
local wallet = assert(Wallet.new({}, function() uid = uid + 1; return uid end))
local changes = assert(wallet:grant({{itemId = 21000003, count = 100}}))
equal(#changes, 1, "grant changes")
equal(changes[1].uid, 1, "grant uid")
equal(wallet:total(21000003), 100, "grant total")
assert(wallet:grant({{itemId = 21000003, count = 50}}))
equal(wallet:total(21000003), 150, "merge total")
equal(#wallet:list(), 1, "merge stacks")
assert(wallet:grant({{itemId = 21000024, count = 212}}))
equal(#wallet:list(), 2, "two stacks")
equal(wallet:find(2).itemId, 21000024, "second uid")

-- 3. Exactly enough pays and removes the emptied stack.
assert(wallet:grant({{itemId = 21000201, count = 5}}))
assert(wallet:enough({{itemId = 21000201, count = 5}}))
local paid = assert(wallet:deduct({{itemId = 21000201, count = 5}}))
equal(#paid, 1, "exact changes")
equal(paid[1].count, -5, "exact change count")
equal(wallet:total(21000201), 0, "exact total")
equal(wallet:find(3), nil, "empty stack removed")
equal(wallet:enough({{itemId = 21000201, count = 1}}), false, "exact enough after")

-- 4. One short refuses and leaves every stack untouched.
local snapshot = {}
for index, row in ipairs(wallet:list()) do snapshot[index] = row.count end
refuse("ITEM_NOT_ENOUGH", "short deduct", function()
  return wallet:deduct({{itemId = 21000003, count = 151}})
end)
equal(#wallet:list(), #snapshot, "short stacks")
for index, row in ipairs(wallet:list()) do equal(row.count, snapshot[index], "short unchanged") end

-- 5. A repeated item in one request adds up instead of double-spending.
assert(wallet:enough({{itemId = 21000003, count = 60}, {itemId = 21000003, count = 90}}))
refuse("ITEM_NOT_ENOUGH", "repeated cost", function()
  return wallet:deduct({{itemId = 21000003, count = 76}, {itemId = 21000003, count = 75}})
end)

-- 6. int64 boundaries refuse instead of wrapping.
assert(wallet:grant({{itemId = 21000004, count = math.maxinteger - 1}}))
refuse("ITEM_OVERFLOW", "overflow grant", function()
  return wallet:grant({{itemId = 21000004, count = 2}})
end)
assert(wallet:grant({{itemId = 21000004, count = 1}}))
equal(wallet:total(21000004), math.maxinteger, "saturated total")

-- 7. Malformed input is rejected, never silently repaired.
refuse("INVALID_ITEM_COUNT", "zero count", function() return Wallet.new({{itemUid = 7, itemId = 1, count = 0}}) end)
refuse("INVALID_ITEM_COUNT", "fractional count", function()
  return Wallet.new({{itemUid = 7, itemId = 1, count = 1.5}})
end)
refuse("INVALID_ITEM_ID", "zero item id", function() return Wallet.new({{itemUid = 7, itemId = 0, count = 1}}) end)
refuse("DUPLICATE_ITEM_UID", "duplicate uid", function()
  return Wallet.new({{itemUid = 7, itemId = 1, count = 1}, {itemUid = 7, itemId = 2, count = 1}})
end)
refuse("INVALID_ITEM_COUNT", "negative grant", function() return wallet:grant({{itemId = 1, count = -1}}) end)
refuse("INVALID_ITEM", "string cost", function() return wallet:deduct("21000003") end)

-- 8. A read-only wallet cannot mint items.
local readonly = assert(Wallet.new({}, nil))
refuse("READ_ONLY", "read only grant", function() return readonly:grant({{itemId = 1, count = 1}}) end)

-- 9. Timed stacks drain before permanent ones.
local timed = assert(Wallet.new({
  {itemUid = 10, itemId = 21000003, count = 40, expireStamp = 0},
  {itemUid = 11, itemId = 21000003, count = 40, expireStamp = 5000},
}, function() uid = uid + 1; return uid end))
assert(timed:deduct({{itemId = 21000003, count = 30}}))
equal(timed:find(11).count, 10, "timed stack drained")
equal(timed:find(10).count, 40, "permanent stack kept")
assert(timed:deduct({{itemId = 21000003, count = 10}}))
equal(timed:find(11), nil, "timed stack removed")
assert(timed:deduct({{itemId = 21000003, count = 40}}))
equal(timed:find(10), nil, "permanent stack removed")

-- 10. commit writes the original ItemInfo shape and keeps the uin.
local profile = {items = {}}
local minted = 0
local commit = assert(Wallet.new({}, function() minted = minted + 1; return minted end))
assert(commit:grant({{itemId = 21000003, count = 7}}))
assert(commit:grant({{itemId = 21000024, count = 3}}))
equal(commit:commit(profile, 10001), true, "commit")
equal(#profile.items, 2, "committed rows")
equal(profile.items[1].itemUid, 1, "committed uid")
equal(profile.items[1].itemId, 21000003, "committed item")
equal(profile.items[1].count, 7, "committed count")
equal(profile.items[1].uin, 10001, "committed uin")
equal(profile.items[1].expireStamp, 0, "committed expiry")
equal(commit:commit(profile, 10001), true, "clean commit")
assert(Wallet.new(profile.items, nil))

-- 11. A decoded ItemTuple and a decoded ItemInfo are both accepted by name.
local mixed = assert(Wallet.new({{itemUid = 21, itemId = 21000003, count = 9, uin = 10001, expireStamp = 0}}))
equal(mixed:enough({{tupleType = 0, itemId = 21000003, count = 9}}), true, "tuple enough")
assert(mixed:deduct({{tupleType = 0, itemId = 21000003, count = 9}}))
equal(mixed:total(21000003), 0, "tuple deduct")

print("WALLET_OK")
