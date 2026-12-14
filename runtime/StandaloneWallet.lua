-- Inventory writes (T03): the save-scoped item table served as protobuf
-- ItemInfo rows, shared with the energy module so both read the same balance.
--
-- Reads answer from the committed snapshot the caller passed in. Every write
-- runs inside the session transaction handed over as `write`, so a stale
-- request can never spend a balance it did not read.
local Wallet = {}

local function integer(value)
  return math.type(value) == "integer"
end

local function tupleOf(entry, items)
  if type(entry) ~= "table" then return nil end
  local kind = entry.tupleType or entry[1]
  local itemId = entry.itemId or entry[2]
  local count = entry.count or entry[3]
  if kind ~= ProtoEnum.TUPLE_TYPE.ITEM then return nil end
  if not integer(itemId) or itemId <= 0 or not integer(count) or count <= 0 then return nil end
  return {tupleType = kind, itemId = itemId, count = count}
end

local function tuples(list)
  local parsed = {}
  for _, entry in ipairs(list or {}) do
    local tuple = tupleOf(entry)
    if not tuple then return nil end
    parsed[#parsed + 1] = tuple
  end
  return parsed
end

-- The original client keeps its own item cache and only merges what a
-- notification names, so every committed change is pushed back as the same
-- SyncItemsRsp the online server would send. Otherwise the home screen keeps
-- showing the balance it read at login.
local function notify(shared, profile, items, itemIds)
  if not shared or not shared.push then return end
  local rows = {}
  for _, itemId in ipairs(itemIds) do
    local row = items.stack(profile.items, itemId)
    if row then rows[#rows + 1] = row end
  end
  shared.push("SyncItemsRsp", {items = rows, delItemUidLst = {}, syncKey = 1, cliReq = false})
end

local function consume(draft, request, items)
  local parsed = tuples(request.items)
  if not parsed or #parsed == 0 then return nil, "INVALID_ITEM" end
  for _, tuple in ipairs(parsed) do
    local row = items.stack(draft.items, tuple.itemId)
    if not row or (row.count or 0) < tuple.count then return nil, "ITEM_NOT_ENOUGH" end
  end
  for _, tuple in ipairs(parsed) do
    local row = items.stack(draft.items, tuple.itemId)
    row.count = row.count - tuple.count
    if row.count == 0 then
      for index, candidate in ipairs(draft.items) do
        if candidate == row then table.remove(draft.items, index) break end
      end
    end
  end
  return {}
end

local function consumedIds(request)
  local ids, seen = {}, {}
  for _, entry in ipairs(request.items or {}) do
    local tuple = tupleOf(entry)
    if tuple and not seen[tuple.itemId] then
      seen[tuple.itemId] = true
      ids[#ids + 1] = tuple.itemId
    end
  end
  return ids
end

function Wallet.bind(replies, profile, write, json, shared)
  local items = shared.items

  replies.CheckItemEnoughReq = function(request)
    local parsed = tuples(request.items)
    if not parsed then return {enough = false} end
    for _, tuple in ipairs(parsed) do
      if items.count(profile.items, tuple.itemId) < tuple.count then return {enough = false} end
    end
    return {enough = true}
  end

  -- A full re-sync request from the original client: answer with the current
  -- rows so a notification that arrived out of order cannot leave it stale.
  replies.SyncItemsReq = function(request)
    return {items = profile.items, delItemUidLst = {}, syncKey = 1, cliReq = true,
      lastSyncKey = request ~= nil and request.syncKey or 0}
  end

  write("ConsumeItemReq", function(draft, request)
    return consume(draft, request, items)
  end, function(saved, request)
    notify(shared, saved, items, consumedIds(request or {}))
  end)
end

return Wallet
