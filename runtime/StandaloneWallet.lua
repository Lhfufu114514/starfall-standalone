-- Single wallet model for the packed standalone runtime.
--
-- Every item change in this runtime goes through one object so that the
-- operations the original client expects (enough-check, consume, grant) share
-- the same accounting rules: int64 counts, uid allocation from the save ledger,
-- earliest-expiry-first deduction and an explicit refusal instead of a silent
-- partial write. The original server never sends a wallet snapshot mid-session,
-- so the standalone runtime mutates the draft profile inside a store
-- transaction and answers with the changed tuples only.
--
-- Field names follow the protobuf ItemInfo / ItemTuple names, so a decoded
-- request (named fields) and a hand-written fixture behave the same.

local Wallet = {}
Wallet.__index = Wallet

local MAX = math.maxinteger

local function integer(value)
  return type(value) == "number" and value == math.floor(value) and value >= math.mininteger and value <= MAX
end

-- ItemInfo stores itemId in field 4 and itemUid in field 1; ItemTuple stores
-- itemId in field 2 and uid in field 4. Accept the reported name first, then
-- either wire position the original protocol uses.
local function itemIdOf(source)
  local itemId = source.itemId
  if itemId == nil then itemId = source[4] end
  if itemId == nil then itemId = source[2] end
  return itemId
end

local function uidOf(source)
  local uid = source.itemUid
  if uid == nil then uid = source.uid end
  -- ItemInfo keeps the uid in field 1, ItemTuple in field 4. A decoded message
  -- carries both names, so the positional fallback only serves raw fixtures.
  if uid == nil then uid = source[4] end
  if uid == nil then uid = source[1] end
  return uid
end

local function normalise(entry)
  local uid, itemId, count = uidOf(entry), itemIdOf(entry), entry.count or entry[3]
  local expireStamp = entry.expireStamp or entry[5] or 0
  -- uin shares field 2 with the ItemTuple itemId, so it is only read by name.
  local uin = entry.uin
  if not integer(uid) or uid <= 0 then return nil, "INVALID_ITEM_UID" end
  if not integer(itemId) or itemId <= 0 or itemId > 2147483647 then return nil, "INVALID_ITEM_ID" end
  if not integer(count) or count <= 0 then return nil, "INVALID_ITEM_COUNT" end
  if not integer(expireStamp) or expireStamp < 0 or expireStamp > 4294967295 then
    return nil, "INVALID_ITEM_EXPIRY"
  end
  if uin ~= nil and not integer(uin) then return nil, "INVALID_ITEM_UIN" end
  return {uid = uid, itemId = itemId, count = count, expireStamp = expireStamp, uin = uin}
end

-- items: the profile.items array, read but never mutated until commit.
-- allocate: the transaction uid allocator; absent for a read-only wallet.
function Wallet.new(items, allocate)
  if items ~= nil and type(items) ~= "table" then return nil, "INVALID_ITEMS" end
  local self = setmetatable({entries = {}, byUid = {}, changes = {}, allocate = allocate, dirty = false}, Wallet)
  for _, entry in ipairs(items or {}) do
    if type(entry) ~= "table" then return nil, "INVALID_ITEM" end
    local row, failure = normalise(entry)
    if not row then return nil, failure end
    if self.byUid[row.uid] then return nil, "DUPLICATE_ITEM_UID" end
    self.byUid[row.uid] = row
    self.entries[#self.entries + 1] = row
  end
  return self
end

function Wallet:list()
  local rows = {}
  for index, row in ipairs(self.entries) do rows[index] = row end
  return rows
end

function Wallet:find(uid)
  if not integer(uid) or uid <= 0 then return nil end
  return self.byUid[uid]
end

-- Total count of one item id across every stack, saturating at int64 so a
-- corrupt profile cannot wrap the total into a smaller number.
function Wallet:total(itemId)
  local total = 0
  for _, row in ipairs(self.entries) do
    if row.itemId == itemId then
      if total > MAX - row.count then return MAX end
      total = total + row.count
    end
  end
  return total
end

-- Sums a cost list into itemId -> count. A repeated item is legal and adds up.
local function costs(list)
  if type(list) ~= "table" then return nil end
  local wanted = {}
  for _, cost in ipairs(list) do
    if type(cost) ~= "table" then return nil end
    local itemId, count = itemIdOf(cost), cost.count or cost[3]
    if not integer(itemId) or itemId <= 0 or not integer(count) or count <= 0 then return nil end
    local total = (wanted[itemId] or 0) + count
    if total > MAX then return nil end
    wanted[itemId] = total
  end
  return wanted
end

function Wallet:enough(list)
  local wanted = costs(list)
  if not wanted then return false end
  for itemId, count in pairs(wanted) do
    if self:total(itemId) < count then return false end
  end
  return true
end

-- Earliest-expiring stack first, then by uid, so a merge or a grant cannot keep
-- a doomed stack alive. Either every cost is paid or nothing moves.
function Wallet:deduct(list)
  local wanted = costs(list)
  if not wanted then return nil, "INVALID_ITEM" end
  if next(wanted) == nil then return {} end
  self.changes = {}
  for itemId, count in pairs(wanted) do
    if self:total(itemId) < count then return nil, "ITEM_NOT_ENOUGH" end
  end
  local order = self:list()
  table.sort(order, function(left, right)
    local leftExpiry = left.expireStamp == 0 and MAX or left.expireStamp
    local rightExpiry = right.expireStamp == 0 and MAX or right.expireStamp
    if leftExpiry ~= rightExpiry then return leftExpiry < rightExpiry end
    return left.uid < right.uid
  end)
  for _, row in ipairs(order) do
    local need = wanted[row.itemId]
    if need then
      local paid = math.min(need, row.count)
      row.count = row.count - paid
      self.dirty = true
      self.changes[#self.changes + 1] = {uid = row.uid, itemId = row.itemId, count = -paid}
      need = need - paid
      if need == 0 then wanted[row.itemId] = nil else wanted[row.itemId] = need end
      if next(wanted) == nil then break end
    end
  end
  self:collect()
  return self.changes
end

-- Grants stacks into an existing non-expiring stack of the same item; the
-- original bag shows one stack per item unless the item itself is timed.
-- The whole list is validated before anything moves, so a refused batch never
-- leaves a half-granted wallet.

local function mergeTarget(self, itemId)
  for _, row in ipairs(self.entries) do
    if row.itemId == itemId and row.expireStamp == 0 then return row end
  end
end

function Wallet:grant(list)
  if type(list) ~= "table" then return nil, "INVALID_ITEM" end
  if not self.allocate then return nil, "READ_ONLY" end
  self.changes = {}
  local pending = {}
  for _, drop in ipairs(list) do
    if type(drop) ~= "table" then return nil, "INVALID_ITEM" end
    local itemId, count = itemIdOf(drop), drop.count or drop[3]
    if not integer(itemId) or itemId <= 0 or itemId > 2147483647 then return nil, "INVALID_ITEM_ID" end
    if not integer(count) or count <= 0 then return nil, "INVALID_ITEM_COUNT" end
    local staged = 0
    for _, row in ipairs(pending) do
      if row.itemId == itemId then
        if row.count > MAX - staged then return nil, "ITEM_OVERFLOW" end
        staged = staged + row.count
      end
    end
    if count > MAX - staged then return nil, "ITEM_OVERFLOW" end
    local base = mergeTarget(self, itemId)
    base = base and base.count or 0
    if base > MAX - (staged + count) then return nil, "ITEM_OVERFLOW" end
    pending[#pending + 1] = {itemId = itemId, count = count}
  end
  for _, drop in ipairs(pending) do
    local target = mergeTarget(self, drop.itemId)
    if target then
      if target.count > MAX - drop.count then return nil, "ITEM_OVERFLOW" end
      target.count = target.count + drop.count
    else
      local ok, allocated = pcall(self.allocate)
      if not ok or not integer(allocated) or allocated <= 0 then return nil, "UID_EXHAUSTED" end
      if self.byUid[allocated] then return nil, "DUPLICATE_ITEM_UID" end
      target = {uid = allocated, itemId = drop.itemId, count = drop.count, expireStamp = 0}
      self.byUid[allocated] = target
      self.entries[#self.entries + 1] = target
    end
    self.dirty = true
    self.changes[#self.changes + 1] = {uid = target.uid, itemId = drop.itemId, count = drop.count}
  end
  return self.changes
end

-- Drops empty stacks so neither the profile nor a response carries a zero.
function Wallet:collect()
  local rows = {}
  for _, row in ipairs(self.entries) do
    if row.count > 0 then rows[#rows + 1] = row else self.byUid[row.uid] = nil end
  end
  self.entries = rows
end

-- Writes the wallet back as the persisted ItemInfo array. The caller commits
-- the draft afterwards, so an abandoned transaction leaves items untouched.
function Wallet:commit(profile, uin)
  if not self.dirty then return true end
  local order = self:list()
  table.sort(order, function(left, right) return left.uid < right.uid end)
  local rows = {}
  for _, row in ipairs(order) do
    if row.count <= 0 then return nil, "INVALID_ITEM_COUNT" end
    rows[#rows + 1] = {itemUid = row.uid, uin = row.uin or uin or 0, count = row.count,
      itemId = row.itemId, expireStamp = row.expireStamp or 0}
  end
  profile.items = rows
  self.dirty = false
  return true
end

return Wallet
