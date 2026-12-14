-- Shared inventory helpers for the local runtime.
--
-- Items live in profile.items as protobuf ItemInfo rows, so the original home,
-- bag and energy windows read exactly the records the server answers with.
-- Every helper works on a draft table: callers either hold the committed read
-- snapshot or the copy a session transaction handed to them.
local Items = {}

local function integer(value)
  return math.type(value) == "integer"
end

local function positive(value)
  return integer(value) and value > 0
end

-- ItemInfo: itemUid is field 1 and itemId field 4. A decoded message may carry
-- positional keys, so both spellings are accepted here.
function Items.id(row)
  if type(row) ~= "table" then return nil end
  local id = row.itemId or row[4]
  if integer(id) and id > 0 then return id end
  return nil
end

function Items.uid(row)
  if type(row) ~= "table" then return nil end
  local uid = row.itemUid or row[1]
  if integer(uid) and uid > 0 then return uid end
  return nil
end

function Items.find(items, uid)
  for _, row in ipairs(items) do
    if Items.uid(row) == uid then return row end
  end
  return nil
end

-- Stackable records carry no expiry. A merged grant only reuses those, so
-- time limited copies of the same item never change each other.
function Items.stack(items, itemId)
  for _, row in ipairs(items) do
    if Items.id(row) == itemId and (row.expireStamp or row[5] or 0) == 0 then return row end
  end
  return nil
end

function Items.count(items, itemId)
  local total = 0
  for _, row in ipairs(items) do
    if Items.id(row) == itemId then total = total + (row.count or row[3] or 0) end
  end
  return total
end

function Items.grant(items, itemId, count, uin, allocate, expireStamp)
  if not positive(itemId) or not integer(count) or count < 0 then return nil, "INVALID_ITEM" end
  if count == 0 then return Items.stack(items, itemId) end
  local row = Items.stack(items, itemId)
  if row then
    row.count = (row.count or row[3] or 0) + count
    return row
  end
  local uid = allocate and allocate() or nil
  if not positive(uid) then return nil, "ITEM_UID_EXHAUSTED" end
  row = {itemUid = uid, uin = uin, itemId = itemId, count = count, expireStamp = expireStamp or 0}
  items[#items + 1] = row
  return row
end

-- Deducts from the record the caller named. Returns the row and its remaining
-- count; a record that reaches zero is removed and reported as deleted.
function Items.take(items, uid, count)
  if not positive(uid) or not integer(count) or count < 1 then return nil, "INVALID_ITEM" end
  for index, row in ipairs(items) do
    if Items.uid(row) == uid then
      local have = row.count or row[3] or 0
      if have < count then return nil, "ITEM_NOT_ENOUGH" end
      row.count = have - count
      if row.count == 0 then
        table.remove(items, index)
        return row, 0
      end
      return row, row.count
    end
  end
  return nil, "ITEM_NOT_EXIST"
end

function Items.valid(profile, json)
  if not json.isArray(profile.items) then return false end
  local seen = {}
  for _, row in ipairs(profile.items) do
    if not json.isObject(row) then return false end
    local uid, id = Items.uid(row), Items.id(row)
    if not positive(uid) or not positive(id) or seen[uid] then return false end
    local count = row.count or row[3]
    local expire = row.expireStamp or row[5] or 0
    if not integer(count) or count < 1 or not integer(expire) or expire < 0 then return false end
    seen[uid] = true
  end
  return true
end

return Items
