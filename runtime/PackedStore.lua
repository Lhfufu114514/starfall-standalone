local PackedStore = {}
local schema = 1
local missingFile = 2 -- ENOENT on Android
local busy = false -- All slots share the same synchronous writer, including path aliases.

local function isCounter(value)
  return math.type(value) == "integer" and value >= 0
end

local function newer(value)
  return type(value) == "number" and value > schema
end

-- A newer writer may use integers or nesting beyond this codec's limits.
-- On decode failure inspect only the three version fields, without decoding
-- values or accepting any part of the unreadable document as business data.
local function hasNewerHeader(json, bytes)
  local nextObject = bytes:find("%S")
  local scope, depth, pos = {}, 0, 1
  while true do
    local start = bytes:find('[{}%[%]"]', pos)
    if not start then return false end
    local token = bytes:sub(start, start)
    pos = start + 1
    if token == "{" or token == "[" then
      depth = depth + 1
      if depth <= 3 then scope[depth] = token == "{" and start == nextObject end
    elseif token == "}" or token == "]" then
      if depth == 0 then return false end
      depth = depth - 1
    else
      while true do
        local stop = bytes:find('["\\]', pos)
        if not stop then return false end
        pos = stop + 1
        if bytes:sub(stop, stop) == '"' then break end
        pos = pos + 1
      end
      local value = scope[depth] and bytes:match("^%s*:%s*()", pos)
      if value then
        local ok, name = pcall(json.decode, bytes:sub(start, pos - 1))
        if ok and name == "schema" and newer(tonumber(bytes:match("^([%d%.eE+%-]+)", value) or "")) then
          return true
        end
        if ok and ((depth == 1 and name == "profile") or (depth == 2 and name == "_store")) then
          nextObject = value
        end
      end
    end
  end
end

local function highestCardUid(profile)
  local highest = 0
  if type(profile.cards) == "table" then
    for _, card in ipairs(profile.cards) do
      if type(card) == "table" and isCounter(card.cardUid) then
        highest = math.max(highest, card.cardUid)
      end
    end
  end
  return highest
end

local function highestUid(profile)
  local highest = highestCardUid(profile)
  if type(profile.badges) == "table" then
    for _, badge in ipairs(profile.badges) do
      if type(badge) == "table" and isCounter(badge.badgeUid) then
        highest = math.max(highest, badge.badgeUid)
      end
    end
  end
  if type(profile.items) == "table" then
    for _, item in ipairs(profile.items) do
      if type(item) == "table" then
        local uid = item.itemUid or item.uid
        if isCounter(uid) then highest = math.max(highest, uid) end
      end
    end
  end
  return highest
end

local function newLedger()
  return {schema = schema, lastUid = 0, lastAction = 0, receipts = {}}
end

local function validLedger(json, ledger, revision)
  if not json.isObject(ledger) or math.type(ledger.schema) ~= "integer" or ledger.schema ~= schema
      or not isCounter(ledger.lastUid) or not isCounter(ledger.lastAction)
      or not json.isObject(ledger.receipts) then return false end
  local count, seen = 0, {}
  for key, entry in pairs(ledger.receipts) do
    if key == "" or not json.isObject(entry) or entry.key ~= key
        or not isCounter(entry.revision) or entry.revision == 0 or entry.revision > revision
        or seen[entry.revision] or not json.isObject(entry.params)
        or not json.isObject(entry.result) then return false end
    seen[entry.revision] = true
    if key:sub(1, 6) == "local:" then
      local id = tonumber(key:match("^local:([1-9]%d*)$") or "")
      if not isCounter(id) or id > ledger.lastAction then return false end
      count = count + 1
    end
  end
  return count == ledger.lastAction
end

local function decodeSnapshot(json, content, validateProfile, migrateLegacy)
  local ok, envelope = pcall(json.decode, content)
  if not ok and hasNewerHeader(json, content) then return nil, "STORAGE_NEWER_VERSION" end
  if not ok or not json.isObject(envelope) then return nil end
  local profile = envelope.profile
  -- Check versions before interpreting the shape of a newer document.
  if newer(envelope.schema) or (json.isObject(profile) and (newer(profile.schema)
      or (json.isObject(profile._store) and newer(profile._store.schema)))) then
    return nil, "STORAGE_NEWER_VERSION"
  end
  if math.type(envelope.schema) ~= "integer"
      or envelope.schema ~= schema or not isCounter(envelope.revision)
      or not isCounter(envelope.session) or not json.isObject(profile) then
    return nil
  end
  -- Legacy v1 documents are upgraded in memory. Publish only on a successful write.
  local ledger = profile._store
  if ledger == nil then
    if migrateLegacy then
      local migrated, valid = pcall(migrateLegacy, profile, json)
      if not migrated or valid ~= true then return nil, "STORAGE_MIGRATION_FAILED" end
    end
    ledger = newLedger()
  elseif not validLedger(json, ledger, envelope.revision) or ledger.lastUid < highestCardUid(profile) then
    return nil
  end
  profile._store = nil
  if validateProfile ~= nil then
    local checked, valid = pcall(validateProfile, profile, json)
    if not checked or valid ~= true then return nil end
  end
  -- Older ledgers only tracked cards. Reserve any existing item IDs in
  -- memory before allocation and publish the new floor on the next commit.
  ledger.lastUid = math.max(ledger.lastUid, highestUid(profile))
  return {revision = envelope.revision, session = envelope.session, profile = profile,
    slotName = ledger.slotName, lastPlayed = ledger.lastPlayed}, nil, ledger
end

local function readSnapshot(json, path, validateProfile, migrateLegacy)
  local file, _, errno = io.open(path, "rb")
  if not file then return nil, errno == missingFile and "missing" or "io" end
  local content = file:read("a")
  local closed = file:close()
  if not content or not closed then return nil, "io" end
  local snapshot, reason, ledger = decodeSnapshot(json, content, validateProfile, migrateLegacy)
  if not snapshot then return nil, reason or "invalid" end
  return snapshot, nil, content, ledger
end

local function publish(path, content)
  local pending = path .. ".pending"
  local file = io.open(pending, "wb")
  if not file then return nil end
  local written = file:write(content)
  local flushed = written and file:flush()
  local closed = file:close()
  if not flushed or not closed then return nil end
  -- Both paths are in the same directory. Android rename replaces atomically.
  return os.rename(pending, path)
end

local function copyObject(json, value)
  local copy = json.decode(json.encode(value))
  if json.isObject(copy) then return copy end
end

function PackedStore.new(root, json, seed, makeDirectory, validateProfile, migrateLegacy, slot)
  json = json or require("StandaloneJson")
  local store = {}
  local directory = root .. "/StarfallStandalone"
  if slot ~= nil then
    assert(isCounter(slot) and slot > 0, "invalid slot")
    if slot > 1 then directory = directory .. "/slots/" .. slot end
  end
  local mainPath = directory .. "/profile.json"
  local backupPath = directory .. "/profile.backup.json"
  local marker = directory .. "/deleted"

  local function deletionState()
    local file, _, errno = io.open(marker, "rb")
    if not file then
      if errno == missingFile then return "live" end
      return nil, "STORAGE_ERROR"
    end
    local state = file:read("a")
    if not file:close() or (state ~= "deleted" and state ~= "purging") then
      return nil, "STORAGE_ERROR"
    end
    return state
  end

  local function serialized(operation, management)
    return function(_, ...)
      if busy then return nil, "STORAGE_BUSY" end
      busy = true
      local ok, value, failure = pcall(function(...)
        if not management then
          local state, reason = deletionState()
          if not state then return nil, reason end
          if state ~= "live" then return nil, "SLOT_DELETED" end
        end
        return operation(...)
      end, ...)
      busy = false
      if not ok then return nil, "STORAGE_ERROR" end
      return value, failure
    end
  end

  local function readCurrent()
    local current, mainFailure, mainBytes, ledger = readSnapshot(json, mainPath, validateProfile, migrateLegacy)
    if mainFailure == "STORAGE_NEWER_VERSION" or mainFailure == "STORAGE_MIGRATION_FAILED" then
      return nil, mainFailure
    end
    if mainFailure == "io" then return nil, "STORAGE_ERROR" end
    -- Even a healthy main must not rotate over an incompatible backup.
    local backup, backupFailure, _, previous = readSnapshot(json, backupPath, validateProfile, migrateLegacy)
    if backupFailure == "STORAGE_NEWER_VERSION" or backupFailure == "STORAGE_MIGRATION_FAILED" then
      return nil, backupFailure
    end
    if backupFailure == "io" then return nil, "STORAGE_ERROR" end
    if current then return current, nil, mainBytes, ledger end
    if backup then
      backup.recovered = true
      return backup, nil, nil, previous
    end
    if mainFailure == "missing" and backupFailure == "missing" then
      return nil, "PROFILE_UNINITIALIZED"
    end
    return nil, "STORAGE_INVALID_PROFILE"
  end

  local function commit(revision, session, profile, ledger, previousMain, invalidCode, initialize)
    if type(profile) ~= "table" or profile._store ~= nil then return nil, invalidCode end
    local ok, content = pcall(function()
      local persisted = assert(copyObject(json, profile))
      ledger.lastUid = math.max(ledger.lastUid, highestUid(persisted))
      persisted._store = ledger
      return json.encode({schema = schema, revision = revision, session = session, profile = persisted})
    end)
    if not ok then return nil, invalidCode end
    local snapshot = decodeSnapshot(json, content, validateProfile)
    if not snapshot then return nil, invalidCode end
    if initialize and makeDirectory then
      local made, available = pcall(makeDirectory, directory)
      if not made or not available then return nil, "STORAGE_ERROR" end
    end
    -- A previous main is eligible for rotation only after it was validated.
    -- Recovery from backup leaves that copy in place through main publication.
    if previousMain and not publish(backupPath, previousMain) then return nil, "STORAGE_ERROR" end
    if not publish(mainPath, content) then return nil, "STORAGE_ERROR" end
    return snapshot
  end

  store.load = serialized(function(isCurrent)
    if isCurrent and not isCurrent() then return nil, "BRIDGE_READY_CANCELLED" end
    local current, failure = readCurrent()
    if failure == "PROFILE_UNINITIALIZED" and slot == nil then
      return commit(1, 0, seed, newLedger(), nil, "SEED_INVALID", true)
    end
    return current, failure
  end)

  -- Scanning the chooser must not initialize or repair any files.
  store.inspect = serialized(function()
    local state, reason = deletionState()
    if not state then return nil, reason end
    local current, failure = readCurrent()
    local row = {deleted = state ~= "live", purging = state == "purging", error = failure}
    if current then
      row.revision, row.session = current.revision, current.session
      row.name, row.lastPlayed = current.slotName, current.lastPlayed
      row.recovered = current.recovered
      local actor = current.profile.actor or {}
      row.player, row.level, row.created = actor.name, actor.level, actor.createStamp
      row.members = #(current.profile.cards or {})
    end
    return row
  end, true)

  store.create = serialized(function(name)
    local _, failure = readCurrent()
    if failure ~= "PROFILE_UNINITIALIZED" then return nil, failure or "SLOT_EXISTS" end
    local ledger = newLedger()
    ledger.slotName = name
    return commit(1, 0, seed, ledger, nil, "SEED_INVALID", true)
  end)

  store.rename = serialized(function(name, expectedRevision)
    local current, failure, previousMain, ledger = readCurrent()
    if not current then return nil, failure end
    if current.recovered then return nil, "RECOVER_FIRST" end
    if current.revision ~= expectedRevision then return nil, "REVISION_CONFLICT" end
    if current.revision == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
    ledger.slotName = name
    return commit(current.revision + 1, current.session, current.profile, ledger, previousMain, "INVALID_PROFILE")
  end)

  store.changeDeletion = serialized(function(action, expected)
    local state, reason = deletionState()
    if not state then return nil, reason end
    if (state ~= "live") ~= expected.deleted or (state == "purging") ~= expected.purging then
      return nil, "SLOT_CHANGED"
    end
    local current, failure = readCurrent()
    if failure and failure ~= "STORAGE_INVALID_PROFILE" then return nil, failure end
    if (current and current.revision) ~= expected.revision or failure ~= expected.error
        or (current and current.recovered) ~= expected.recovered then return nil, "SLOT_CHANGED" end
    if action == "trash" and state == "live" then
      if not publish(marker, "deleted") then return nil, "STORAGE_ERROR" end
    elseif action == "restore" and state == "deleted" then
      if not os.remove(marker) then return nil, "STORAGE_ERROR" end
    elseif action == "purge" and state ~= "live" then
      -- A stopped purge may be resumed, but never restored as a partial slot.
      if state ~= "purging" and not publish(marker, "purging") then return nil, "STORAGE_ERROR" end
      for _, path in ipairs({backupPath .. ".pending", mainPath .. ".pending",
          marker .. ".pending", backupPath, mainPath}) do
        local removed, _, errno = os.remove(path)
        if not removed and errno ~= missingFile then return nil, "STORAGE_ERROR" end
      end
    else
      return nil, "SLOT_CHANGED"
    end
    return true
  end, true)

  -- Compatibility path for initial login and navigation migration only.
  store.save = serialized(function(profile, expectedRevision)
    if type(profile) ~= "table" or not isCounter(expectedRevision) then return nil, "INVALID_PROFILE" end
    local current, failure, previousMain, ledger = readCurrent()
    if not current then return nil, failure end
    if current.revision ~= expectedRevision then return nil, "REVISION_CONFLICT" end
    if current.revision == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
    return commit(current.revision + 1, current.session, profile, ledger, previousMain, "INVALID_PROFILE")
  end)

  -- Both login settlement and ordinary transactions receive a private draft.
  -- Neither can suspend a writer, or commit after an exhausted allocation.
  local function mutate(profile, ledger, apply)
    local exhausted = false
    local function allocate()
      if ledger.lastUid == math.maxinteger then
        exhausted = true
        error("uid exhausted")
      end
      ledger.lastUid = ledger.lastUid + 1
      return ledger.lastUid
    end
    local worker = coroutine.create(apply)
    local done, result, reason = coroutine.resume(worker, profile, allocate)
    if exhausted then return nil, "COUNTER_EXHAUSTED" end
    if not done or coroutine.status(worker) ~= "dead" then return nil, "OPERATION_FAILED" end
    if result == nil then return nil, type(reason) == "string" and reason or "OPERATION_REJECTED" end
    return result
  end

  store.beginSession = serialized(function(expectedRevision, playedAt, prepare)
    local current, failure, previousMain, ledger = readCurrent()
    if not current then return nil, failure end
    if expectedRevision ~= nil and (not isCounter(expectedRevision) or current.revision ~= expectedRevision) then
      return nil, "REVISION_CONFLICT"
    end
    if current.revision == math.maxinteger or current.session == math.maxinteger then
      return nil, "COUNTER_EXHAUSTED"
    end
    if prepare then
      local ok, reason = mutate(current.profile, ledger, prepare)
      if not ok then return nil, reason end
    end
    if isCounter(playedAt) then ledger.lastPlayed = playedAt end
    return commit(current.revision + 1, current.session + 1, current.profile, ledger, previousMain, "STORAGE_INVALID_PROFILE")
  end)

  store.receipt = serialized(function(key)
    local current, failure, _, ledger = readCurrent()
    if not current then return nil, failure end
    if key == nil then key = "local:" .. ledger.lastAction end
    local receipt = ledger.receipts[key]
    if not receipt then return nil, "RECEIPT_NOT_FOUND" end
    return receipt
  end)

  store.transact = serialized(function(expectedRevision, key, params, apply, expectedSession)
    if not isCounter(expectedRevision) or type(apply) ~= "function"
        or (key ~= nil and (type(key) ~= "string" or key == "")) then
      return nil, "INVALID_OPERATION"
    end
    local valid, request = pcall(copyObject, json, params)
    if not valid or not request then return nil, "INVALID_OPERATION" end
    local current, failure, previousMain, ledger = readCurrent()
    if not current then return nil, failure end
    -- The live slot supplies its latest revision, even on a retry. Do not
    -- silently resume on a backup, another login, or an unrelated writer.
    if expectedSession ~= nil and (current.recovered or current.session ~= expectedSession
        or current.revision ~= expectedRevision) then return nil, "REVISION_CONFLICT" end
    -- A lost reply can be retried after later commits. Never return an old profile.
    local prior = ledger.receipts[key]
    if prior then
      if json.encode(prior.params) ~= json.encode(request) then return nil, "OPERATION_CONFLICT" end
      current.receipt, current.replayed = prior, true
      return current
    end
    if key and key:sub(1, 6) == "local:" then return nil, "INVALID_OPERATION" end
    if current.revision ~= expectedRevision then return nil, "REVISION_CONFLICT" end
    if current.revision == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
    if not key then
      if ledger.lastAction == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
      ledger.lastAction = ledger.lastAction + 1
      key = "local:" .. ledger.lastAction
    end
    local result, reason = mutate(current.profile, ledger, apply)
    if result == nil then return nil, reason end
    local encoded, reply = pcall(copyObject, json, result)
    if not encoded or not reply then return nil, "INVALID_RESULT" end
    local entry = {key = key, revision = current.revision + 1, params = request, result = reply}
    ledger.receipts[key] = entry
    local saved, err = commit(entry.revision, current.session, current.profile, ledger, previousMain, "INVALID_PROFILE")
    if not saved then return nil, err end
    saved.receipt, saved.replayed = entry, false
    return saved
  end)

  return store
end

return PackedStore
