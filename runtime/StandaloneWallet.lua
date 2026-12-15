-- Cost checks and debits use exactly the same stack reservations. Explicit
-- UIDs are reserved first, then the earliest expiring eligible copies.
local Wallet = {}

local function integer(value)
  return math.type(value) == "integer"
end

-- Tuple lists are arrays, not maps. In particular, ipairs alone would skip
-- everything after the first hole, potentially making a payment free.
local function validList(list, grant, now)
  if type(list) ~= "table" then return false end
  local size = 0
  for key, tuple in pairs(list) do
    if not integer(key) or key < 1 or key > #list or type(tuple) ~= "table" then return false end
    local uid, expiry = tuple.uid, tuple.expireStamp
    if tuple.tupleType ~= ProtoEnum.TUPLE_TYPE.ITEM or not integer(tuple.itemId) or tuple.itemId < 1
        or not integer(tuple.count) or tuple.count < 1 or tuple.itemUid ~= nil
        or (uid ~= nil and (not integer(uid) or uid < 0 or (grant and uid ~= 0)))
        or (expiry ~= nil and (not integer(expiry) or (expiry ~= 0 and (not grant or expiry <= now))))
        or not TableData.GetConfig(tuple.itemId, "BaseItem", true) then return false end
    size = size + 1
  end
  return size == #list
end

local function reserve(rows, costs, items, now)
  if not validList(costs, false, now) then return nil, "INVALID_ITEM" end
  local explicit, generic = {}, {}
  for _, tuple in ipairs(costs) do
    local id, count = tuple.itemId, tuple.count
    local uid = tuple.uid or 0
    if uid ~= 0 then
      local row = items.find(rows, uid)
      if not row or row.itemId ~= id or not items.available(row, now) then return nil, "ITEM_NOT_EXIST" end
      if row.count - (explicit[uid] or 0) < count then return nil, "ITEM_NOT_ENOUGH" end
      explicit[uid] = (explicit[uid] or 0) + count
    else
      if math.maxinteger - (generic[id] or 0) < count then return nil, "ITEM_NOT_ENOUGH" end
      generic[id] = (generic[id] or 0) + count
    end
  end
  local eligible = {}
  for _, row in ipairs(rows) do
    if generic[row.itemId] and items.available(row, now) then eligible[#eligible+1] = row end
  end
  table.sort(eligible, function(a, b)
    local left, right = a.expireStamp or 0, b.expireStamp or 0
    if left == right then return a.itemUid < b.itemUid end
    return right == 0 or (left > 0 and left < right)
  end)
  for _, row in ipairs(eligible) do
    local id, uid = row.itemId, row.itemUid
    local reserved = explicit[uid] or 0
    local amount = math.min(row.count - reserved, generic[id])
    if amount > 0 then
      generic[id] = generic[id] - amount
      explicit[uid] = reserved + amount
    end
  end
  for _, left in pairs(generic) do if left ~= 0 then return nil, "ITEM_NOT_ENOUGH" end end
  return explicit
end

function Wallet.check(profile, costs, shared, now)
  if type(costs) ~= "table" or #costs == 0 then return false end
  return reserve(profile.items, costs, shared.items, now or shared.clock:now()) ~= nil
end

-- Internal API only. Run inside a single session transaction, derive grants
-- from trusted business rules and propagate any failure to the caller.
function Wallet.apply(draft, costs, grants, shared, allocate, now)
  local items, rows = shared.items, draft.items
  now = now or shared.clock:now()
  local plan, code = reserve(rows, costs, items, now)
  if not plan then return nil, code end
  if not validList(grants, true, now) or (#costs == 0 and #grants == 0) then return nil, "INVALID_ITEM" end

  -- Work on a private list and copy only rows we might change. A late
  -- overflow or allocation failure must leave even the caller's draft intact.
  local touched = {}
  -- Preserve [] even after depleting the last row or returning no costs.
  local function list() return setmetatable({}, getmetatable(rows)) end
  local staged, spent, granted = list(), list(), list()
  for _, grant in ipairs(grants) do touched[grant.itemId] = true end
  for i, row in ipairs(rows) do
    local amount = plan[row.itemUid]
    if amount or touched[row.itemId] then
      local copy = {}
      for k, v in pairs(row) do copy[k] = v end
      staged[i] = copy
    else
      staged[i] = row
    end
    if amount then
      spent[#spent+1] = {uid=row.itemUid, itemId=row.itemId, count=amount}
    end
  end
  for _, debit in ipairs(spent) do
    local row, reason = items.take(staged, debit.uid, debit.count)
    if not row then return nil, reason end
  end
  local function newUid()
    local uid = allocate and allocate()
    if uid and not items.find(rows, uid) then return uid end
  end
  for i, grant in ipairs(grants) do
    local cap = shared.limits and shared.limits[grant.itemId]
    local limit = cap and cap()
    if cap and not integer(limit) then return nil, "INVALID_ITEM" end
    local row, reason = items.grant(staged, grant.itemId, grant.count, draft.actor.uin, newUid, grant.expireStamp, limit)
    if not row then return nil, reason end
    granted[i] = {uid=row.itemUid, itemId=row.itemId, count=grant.count, expireStamp=row.expireStamp}
  end
  draft.items = staged
  if shared.guild and shared.guild.onSpend and draft.guild and #spent > 0 then
    shared.guild.onSpend(draft, spent, now, shared.clock)
  end
  return {spent=spent, granted=granted}
end

-- Build ItemTuple replies from one successful Wallet.apply, before returning
-- from the transaction. Only permanent grants to the same actual stack merge.
-- ItemInfo.count is int64, but an ItemTuple count must fit signed int32.
function Wallet.rewardTuples(batch)
  local rewards, stacks = setmetatable({}, getmetatable(batch.granted)), {}
  local kind = ProtoEnum.TUPLE_TYPE.ITEM
  for _, grant in ipairs(batch.granted) do
    local uid, item, count = grant.uid, grant.itemId, grant.count
    if not integer(uid) or uid <= 0 or not integer(item) or item <= 0
        or not integer(count) or count <= 0 or (grant.tupleType and grant.tupleType ~= kind) then
      return nil, "INVALID_ITEM"
    end
    local permanent = (grant.expireStamp or 0) == 0
    local tuple = permanent and stacks[uid]
    if not tuple then
      tuple = {tupleType=kind, itemId=item, uid=uid, count=0}
      rewards[#rewards+1] = tuple
      if permanent then stacks[uid] = tuple end
    elseif tuple.itemId ~= item then
      return nil, "INVALID_ITEM"
    end
    if count > 0x7fffffff - tuple.count then return nil, "ITEM_OVERFLOW" end
    tuple.count = tuple.count + count
  end
  return rewards
end

function Wallet.bind(replies, profile, write, json, shared)
  replies.GetItemsReq = function()
    return {items=profile.items, syncKey=shared.syncKey or 1}
  end
  replies.CheckItemEnoughReq = function(request, context)
    return {enough = Wallet.check(profile, request.items, shared, context and context.now)}
  end
  replies.SyncItemsReq = function(request)
    local delta = shared.items.delta(ActorData.GetItems(), profile.items)
    return {items=profile.items, delItemUidLst=delta and delta.delItemUidLst or {},
      syncKey=shared.syncKey or 1, cliReq=true, lastSyncKey=request.syncKey or 0}
  end
  write("ConsumeItemReq", function(draft, request, session, allocate, now)
    local result, code = Wallet.apply(draft, request.items, {}, shared, allocate, now)
    if not result then return nil, code end
    return {}
  end)
end

return Wallet
