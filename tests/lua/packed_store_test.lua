local root, case = arg[1], arg[2]
local directory = root .. "/StarfallStandalone"
local main, backup = directory .. "/profile.json", directory .. "/profile.backup.json"

if package.config:sub(1, 1) == "\\" then
  -- Model Android's atomic rename replacement using the real host filesystem.
  local python = assert(os.getenv("PACKED_STORE_TEST_PYTHON"))
  os.rename = function(source, destination)
    return os.execute(('""%s" "tests/test_packed_store.py" --replace "%s" "%s""'):format(
      python, source, destination))
  end
end

package.path = "runtime/?.lua;" .. package.path
local json = require("StandaloneJson")
local PackedStore = require("PackedStore")
local seed = {actor = {createStamp = 0}, large = math.maxinteger, small = math.mininteger}

local function read(path)
  local file = assert(io.open(path, "rb"))
  local content = assert(file:read("a"))
  assert(file:close())
  return content
end

local function write(path, content)
  local file = assert(io.open(path, "wb"))
  assert(file:write(content))
  assert(file:close())
end

local function expectError(expected, result, reason)
  assert(result == nil and reason == expected, tostring(reason) .. " (expected " .. expected .. ")")
end

local function validateActor(profile)
  return type(profile.actor) == "table" and math.type(profile.actor.createStamp) == "integer"
end

local function store()
  return PackedStore.new(root, json, seed, nil, validateActor)
end

local function saved()
  local current = store()
  local initialized = assert(current:load())
  initialized.profile.actor.createStamp = 111
  assert(current:save(initialized.profile, initialized.revision))
  assert(current:beginSession())
  return current
end

local tests = {}

tests["first-login"] = function()
  local current = store()
  expectError("PROFILE_UNINITIALIZED", current:save(seed, 1))
  expectError("PROFILE_UNINITIALIZED", current:beginSession())
  expectError("BRIDGE_READY_CANCELLED", current:load(function() return false end))
  assert(not io.open(main, "rb") and not io.open(backup, "rb"))
  local initial = assert(current:load(function() return true end))
  assert(initial.revision == 1 and initial.session == 0 and initial.profile.actor.createStamp == 0)
  assert(initial.profile ~= seed and initial.profile.actor ~= seed.actor)
  initial.profile.actor.createStamp = 12345
  assert(seed.actor.createStamp == 0 and assert(current:load()).profile.actor.createStamp == 0)
  local stored = assert(current:save(initial.profile, initial.revision))
  assert(stored.revision == 2 and stored.session == 0 and stored.profile.actor.createStamp == 12345)
  local loggedIn = assert(current:beginSession())
  assert(loggedIn.revision == 3 and loggedIn.session == 1 and loggedIn.profile.actor.createStamp == 12345)
end

tests.restart = function()
  local current = PackedStore.new(root, json, {actor = {createStamp = 1}})
  local state = assert(current:load())
  assert(state.revision == 3 and state.session == 1 and state.profile.actor.createStamp == 12345)
  assert(math.type(state.profile.small) == "integer" and state.profile.small == math.mininteger)
  assert(math.type(state.profile.large) == "integer" and state.profile.large == math.maxinteger)
  assert(read(main):find('"large":9223372036854775807', 1, true))
  assert(read(main):find('"small":-9223372036854775808', 1, true))
  local session = assert(current:beginSession())
  assert(session.revision == 4 and session.session == 2)
end

tests["compare-and-swap"] = function()
  local current, rival = saved(), store()
  local initial = assert(current:load())
  assert(rival:beginSession())
  local mainBefore, backupBefore = read(main), read(backup)
  initial.profile.actor.createStamp = 42
  expectError("REVISION_CONFLICT", current:save(initial.profile, initial.revision))
  assert(read(main) == mainBefore and read(backup) == backupBefore)
  local state = assert(current:load())
  assert(state.revision == 4 and state.session == 2 and state.profile.actor.createStamp == 111)
end

tests["invalid-profile"] = function()
  local current = saved()
  local mainBefore, backupBefore = read(main), read(backup)
  local cycle = {}
  cycle.self = cycle
  for _, invalid in ipairs({json.decode("[]"), json.null, cycle, {math.huge}}) do
    expectError("INVALID_PROFILE", current:save(invalid, 3))
  end
  expectError("INVALID_PROFILE", current:save(seed, 3.0))
  assert(read(main) == mainBefore and read(backup) == backupBefore)
end

tests["invalid-storage"] = function()
  local current = store()
  for _, invalid in ipairs({"partial",
    '{"schema":1,"revision":1.0,"session":0,"profile":{}}',
    '{"schema":1,"revision":1,"session":-1,"profile":{}}',
    '{"schema":1,"revision":9223372036854775808,"session":0,"profile":{}}',
    '{"schema":1,"revision":1,"session":0,"profile":[]}'}) do
    write(main, invalid)
    write(backup, invalid)
    expectError("STORAGE_INVALID_PROFILE", current:load())
    expectError("STORAGE_INVALID_PROFILE", current:beginSession())
    assert(read(main) == invalid and read(backup) == invalid)
  end
  assert(os.remove(backup))
  expectError("STORAGE_INVALID_PROFILE", current:load())
end

tests["business-invalid-storage"] = function()
  local current = saved()
  local unusable = '{"schema":1,"revision":3,"session":1,"profile":{"actor":{"createStamp":"wrong"}}}'
  write(main, unusable)
  local recovered = assert(current:load())
  assert(recovered.revision == 2 and recovered.session == 0 and recovered.profile.actor.createStamp == 111)
  write(backup, unusable)
  expectError("STORAGE_INVALID_PROFILE", current:load())
  assert(read(main) == unusable and read(backup) == unusable)
end

tests["business-invalid-save"] = function()
  saved()
  local mainBefore, backupBefore = read(main), read(backup)
  local current = PackedStore.new(root, json, seed, nil, function(profile)
    if profile.actor == "raise" then error("validator failure") end
    if profile.actor == "truthy" then return "true" end
    return validateActor(profile)
  end)
  for _, invalid in ipairs({{}, {actor = "raise"}, {actor = "truthy"}}) do
    expectError("INVALID_PROFILE", current:save(invalid, 3))
    assert(read(main) == mainBefore and read(backup) == backupBefore)
  end
end

tests["business-invalid-seed"] = function()
  local current = PackedStore.new(root, json, {}, nil, validateActor)
  expectError("SEED_INVALID", current:load())
  assert(not io.open(main, "rb") and not io.open(backup, "rb"))
end

tests["counter-exhausted"] = function()
  local current = store()
  local maximum = json.encode({schema = 1, revision = math.maxinteger, session = 0, profile = seed})
  write(main, maximum)
  expectError("COUNTER_EXHAUSTED", current:save(seed, math.maxinteger))
  expectError("COUNTER_EXHAUSTED", current:beginSession())
  assert(read(main) == maximum)
  maximum = json.encode({schema = 1, revision = 1, session = math.maxinteger, profile = seed})
  write(main, maximum)
  expectError("COUNTER_EXHAUSTED", current:beginSession())
  assert(read(main) == maximum)
end

tests["main-missing"] = function()
  local current = saved()
  assert(os.remove(main))
  local restored = assert(current:load())
  assert(restored.revision == 2 and restored.session == 0 and restored.profile.actor.createStamp == 111)
end

tests["interrupt-after-recovery"] = function()
  local current = saved()
  write(main, "corrupt")
  local recovered = assert(current:load())
  assert(recovered.revision == 2 and recovered.session == 0 and recovered.profile.actor.createStamp == 111)
  local backupBefore = read(backup)
  local rename = os.rename
  os.rename = function(source, destination)
    if destination == main then return nil, "interrupted", 5 end
    return rename(source, destination)
  end
  recovered.profile.actor.createStamp = 222
  expectError("STORAGE_ERROR", current:save(recovered.profile, recovered.revision))
  assert(read(backup) == backupBefore)
end

tests["recover-after-restart"] = function()
  local current = store()
  local recovered = assert(current:load())
  assert(recovered.revision == 2 and recovered.session == 0 and recovered.profile.actor.createStamp == 111)
  recovered.profile.actor.createStamp = 333
  assert(current:save(recovered.profile, recovered.revision))
end

tests["reopen-after-repair"] = function()
  local state = assert(store():load())
  assert(state.revision == 3 and state.session == 0 and state.profile.actor.createStamp == 333)
end

tests["backup-rename-failure"] = function()
  local current = saved()
  local mainBefore, backupBefore = read(main), read(backup)
  local rename = os.rename
  os.rename = function(source, destination)
    if destination == backup then return nil, "permission denied", 13 end
    return rename(source, destination)
  end
  expectError("STORAGE_ERROR", current:beginSession())
  assert(read(main) == mainBefore and read(backup) == backupBefore)
end

local function interruptedWrite(operation)
  local current = saved()
  local mainBefore, backupBefore = read(main), read(backup)
  local open = io.open
  io.open = function(path, mode)
    if mode ~= "wb" then return open(path, mode) end
    local file = assert(open(path, mode))
    return {
      write = function(_, content)
        if operation == "write" then
          assert(file:write(content:sub(1, 4)))
          return nil, "short write", 5
        end
        return file:write(content)
      end,
      flush = function()
        if operation == "flush" then return nil, "flush failed", 5 end
        return file:flush()
      end,
      close = function()
        local closed = file:close()
        if operation == "close" then return nil, "close failed", 5 end
        return closed
      end,
    }
  end
  expectError("STORAGE_ERROR", current:beginSession())
  assert(read(main) == mainBefore and read(backup) == backupBefore)
end

tests["write-failure"] = function() interruptedWrite("write") end
tests["flush-failure"] = function() interruptedWrite("flush") end
tests["close-failure"] = function() interruptedWrite("close") end

tests["main-open-failure"] = function()
  local current = saved()
  local mainBefore, backupBefore = read(main), read(backup)
  local open = io.open
  io.open = function(path, mode)
    if path == main then return nil, "permission denied", 13 end
    return open(path, mode)
  end
  expectError("STORAGE_ERROR", current:load())
  expectError("STORAGE_ERROR", current:beginSession())
  io.open = open
  assert(read(main) == mainBefore and read(backup) == backupBefore)
end

tests["read-failure"] = function()
  local current = saved()
  local open = io.open
  io.open = function(path, mode)
    if path ~= main or mode ~= "rb" then return open(path, mode) end
    local file = assert(open(path, mode))
    return {
      read = function() return nil, "read error", 5 end,
      close = function() return file:close() end,
    }
  end
  expectError("STORAGE_ERROR", current:load())
end

tests["create-directory"] = function()
  expectError("STORAGE_ERROR", store():load())
  local calls = 0
  local current = PackedStore.new(root, json, seed, function(path)
    assert(path == directory)
    calls = calls + 1
    return os.rename(root .. "/directory-for-store", path)
  end)
  assert(current:load())
  assert(current:load() and calls == 1)
end

local function protectFuture(kind)
  local current = saved()
  local higher = json.decode(read(main))
  if kind == "profile" then
    higher.profile.schema = 2
  elseif kind == "ledger" then
    higher.profile._store = {schema = 2}
  else
    higher.schema = 2
  end
  if kind == "only" then assert(os.remove(backup)) end
  write(kind == "backup" and backup or main, json.encode(higher))
  local before = read(main)
  local second = kind ~= "only" and read(backup)
  for _, invoke in ipairs({
    function() return current:load() end,
    function() return current:beginSession() end,
    function() return current:save(seed, 2) end,
    function() return current:transact(2, "test", {}, function() error("must not run") end) end,
  }) do
    expectError("STORAGE_NEWER_VERSION", invoke())
    assert(read(main) == before)
    if second then assert(read(backup) == second) else assert(not io.open(backup, "rb")) end
  end
end
for _, kind in ipairs({"envelope", "profile", "ledger", "backup", "only"}) do
  tests["future-" .. kind] = function() protectFuture(kind) end
end

tests["recovery-flag"] = function()
  local current = saved()
  assert(not current:load().recovered)
  write(main, "broken")
  local copy = read(backup)
  assert(current:load().recovered == true)
  assert(current:beginSession(2))
  assert(read(backup) == copy and not current:load().recovered)
end

tests["stale-session"] = function()
  local current = saved()
  local before, other = read(main), read(backup)
  expectError("REVISION_CONFLICT", current:beginSession(2))
  assert(read(main) == before and read(backup) == other)
end

tests["legacy-migration"] = function()
  local old = json.decode([[{"schema":1,"revision":80,"session":10,"profile":{"schema":1,
    "actor":{"createStamp":123},"cards":[{"cardUid":9007199254740993}],
    "unknown":{"1":[],"01":{},"int":-9223372036854775808}}}]])
  local bytes = json.encode(old)
  write(main, bytes)
  local current = store()
  local starting = assert(current:load())
  assert(read(main) == bytes and starting.revision == 80)
  local resumed = assert(current:beginSession(80))
  local upgraded = json.decode(read(main))
  assert(upgraded.profile._store, "missing transaction metadata")
  assert(upgraded.profile._store.schema == 1 and upgraded.profile._store.lastUid == 9007199254740993)
  assert(upgraded.revision == 81 and upgraded.session == 11 and read(backup) == bytes)
  assert(json.encode(resumed.profile) == json.encode(old.profile))
  assert(json.encode(assert(store():beginSession(81)).profile) == json.encode(old.profile))
  assert(json.encode(json.decode(read(main)).profile._store) == json.encode(upgraded.profile._store))
end

local function writable()
  local current = store()
  assert(type(current.transact) == "function" and type(current.receipt) == "function",
         "missing shared transaction and receipt API")
  local initial = assert(current:load())
  initial.profile.stock, initial.profile.level, initial.profile.progress = 10, 1, 0
  return current, assert(current:save(initial.profile, initial.revision))
end

local function upgrade(draft)
  if draft.stock < 3 then return nil, "INSUFFICIENT" end
  draft.stock = draft.stock - 3
  draft.level, draft.progress = draft.level + 1, draft.progress + 1
  return {level = draft.level, remaining = draft.stock}
end

tests["atomic-change"] = function()
  local current, start = writable()
  local key = "test:period:42"
  local params = {cost = 3, id = math.maxinteger}
  local changed = assert(current:transact(start.revision, key, params, upgrade))
  assert(changed.revision == 3 and not changed.replayed and changed.receipt.key == key)
  assert(changed.profile.level == 2 and changed.profile.stock == 7 and changed.profile.progress == 1)
  assert(changed.receipt.result.remaining == 7 and changed.receipt.revision == 3)
  local later = assert(current:beginSession(3))
  local before, other = read(main), read(backup)
  local replay = assert(current:transact(2, key, {id = math.maxinteger, cost = 3}, error))
  assert(replay.replayed and replay.revision == later.revision and replay.receipt.revision == 3)
  assert(replay.receipt.result.level == 2 and replay.profile.progress == 1)
  expectError("OPERATION_CONFLICT", current:transact(4, key, {id = math.maxinteger, cost = 4}, upgrade))
  expectError("REVISION_CONFLICT", current:transact(2, "test:other", {}, upgrade))
  assert(read(main) == before and read(backup) == other)
end

tests["reject-change"] = function()
  local current, start = writable()
  local before, other = read(main), read(backup)
  local function rejected(draft, allocate)
    draft.stock = 0
    assert(allocate() == 1)
    return nil, "INSUFFICIENT"
  end
  expectError("INSUFFICIENT", current:transact(start.revision, "op", {}, rejected))
  expectError("OPERATION_FAILED", current:transact(2, "op", {}, function(draft)
    draft.stock = 0
    error("callback failed")
  end))
  expectError("OPERATION_FAILED", current:transact(2, "op", {}, coroutine.yield))
  expectError("INVALID_PROFILE", current:transact(2, "op", {}, function(p)
    p.actor.createStamp = "bad"
    return {}
  end))
  expectError("RECEIPT_NOT_FOUND", current:receipt("op"))
  assert(read(main) == before and read(backup) == other)
  local savedChange = assert(current:transact(2, "op", {}, function(p, allocate)
    assert(allocate() == 1)
    return upgrade(p)
  end))
  assert(savedChange.profile.stock == 7)
end

tests["reentrant"] = function()
  local current = writable()
  local function nested(draft)
    expectError("STORAGE_BUSY", store():save(draft, 2))
    expectError("STORAGE_BUSY", current:beginSession())
    expectError("STORAGE_BUSY", current:transact(2, "inner", {}, upgrade))
    return upgrade(draft)
  end
  local once = assert(current:transact(2, "outer", {}, nested))
  assert(once.revision == 3 and once.profile.stock == 7)
end

tests["invalid-operation"] = function()
  local current = writable()
  local before, other = read(main), read(backup)
  local cycle = {}
  cycle.cycle = cycle
  for _, params in ipairs({json.null, json.decode("[]"), cycle, {value = math.huge}}) do
    expectError("INVALID_OPERATION", current:transact(2, "op", params, upgrade))
  end
  for _, key in ipairs({"", 42, "local:1"}) do
    expectError("INVALID_OPERATION", current:transact(2, key, {}, upgrade))
  end
  expectError("INVALID_RESULT", current:transact(2, "op", {}, function() return cycle end))
  expectError("INVALID_PROFILE", current:transact(2, "op", {}, function(p) p._store = {}; return {} end))
  assert(read(main) == before and read(backup) == other)
end

tests["id-allocation"] = function()
  local current, start = writable()
  start.profile.cards = {{cardUid = math.maxinteger - 1}}
  assert(current:save(start.profile, 2))
  local allocated = assert(current:transact(3, "allocate", {}, function(_, allocate)
    return {uid = allocate()}
  end))
  assert(allocated.receipt.result.uid == math.maxinteger)
  local before = read(main)
  expectError("COUNTER_EXHAUSTED", store():transact(4, "overflow", {}, function(_, allocate)
    return {uid = allocate()}
  end))
  assert(read(main) == before)
end

tests["interrupted-change"] = function()
  local current = writable()
  local before = read(main)
  local rename = os.rename
  os.rename = function(source, destination)
    if destination == main then return nil, "interrupted", 5 end
    return rename(source, destination)
  end
  expectError("STORAGE_ERROR", current:transact(2, "op", {}, upgrade))
  os.rename = rename
  assert(read(main) == before and store():load().profile.stock == 10)
  expectError("RECEIPT_NOT_FOUND", current:receipt("op"))
  assert(current:transact(2, "op", {}, upgrade).profile.stock == 7)
end

tests["invalid-receipts"] = function()
  local current = writable()
  assert(current:transact(2, "op", {}, upgrade))
  local value = json.decode(read(main))
  value.profile._store.receipts.op.revision = 4
  write(main, json.encode(value))
  write(backup, json.encode(value))
  expectError("STORAGE_INVALID_PROFILE", current:load())
end

tests["commit-before-reply"] = function()
  local current = writable()
  assert(current:transact(2, nil, {cost = 3}, upgrade))
  -- Process exits with no in-memory operation id carried into the next run.
end

tests["resume-result"] = function()
  local current = store()
  assert(type(current.receipt) == "function", "missing receipt recovery")
  local receipt = assert(current:receipt())
  assert(receipt.key == "local:1" and receipt.result.remaining == 7)
  local first = assert(current:transact(2, receipt.key, {cost = 3}, error))
  assert(first.replayed and first.profile.stock == 7)
  local nextClick = assert(current:transact(first.revision, nil, {cost = 3}, upgrade))
  assert(nextClick.receipt.key == "local:2" and nextClick.profile.stock == 4)
  assert(current:receipt().result.remaining == 4)
  assert(current:receipt(receipt.key).result.remaining == 7)
end

local function production()
  ProtoEnum = {SCENE_TYPE = {MAIN_LINE = 1}}
  local profile = json.decode(read("config/local-seed.json"))
  local bootstrap = require("StandaloneBootstrap")
  return PackedStore.new(root, json, profile, nil, bootstrap.validProfile, bootstrap.migrateLegacy)
end

tests["wallet-legacy"] = function()
  local current = production()
  assert(current:load())
  local doc = json.decode(read(main))
  doc.profile.cards = {doc.profile.cards[1]}
  doc.profile.cards[1].cardUid = 505
  doc.profile.items = {{itemUid=510, uin=10001, itemId=21000004, count=80, expireStamp=0}}
  doc.profile._store.lastUid = 505
  local original = json.encode(doc)
  write(main,original)
  write(backup,original)
  local opened = assert(current:load())
  assert(not opened.recovered and read(main)==original and read(backup)==original)
  local saved = assert(current:transact(opened.revision,"grant",{},function(p, allocate)
    return {uid=allocate()}
  end))
  assert(saved.receipt.result.uid==511 and read(backup)==original)
  doc.profile._store.lastUid=504
  write(main,json.encode(doc))
  assert(current:load().recovered, "card UID corruption must still be rejected")
end

tests["legacy-empty-lists"] = function()
  local current = production()
  local old = assert(current:load())
  old.profile.actor.exp = 100
  for _, name in ipairs({"items", "teams", "badges", "storyList"}) do old.profile[name] = {} end
  write(backup, read(main))
  local bytes = json.encode({schema = 1, revision = 7, session = 3, profile = old.profile})
  write(main, bytes)
  local fresh = assert(current:load())
  assert(fresh.revision == 7 and not fresh.recovered and fresh.profile.actor.exp == 100)
  assert(read(main) == bytes)
  local upgraded = assert(current:beginSession(7))
  assert(upgraded.profile.actor.exp == 100 and read(backup) == bytes)
  for _, name in ipairs({"items", "teams", "badges", "storyList"}) do
    assert(json.isArray(upgraded.profile[name]) and #upgraded.profile[name] == 0)
  end
end

tests["production-shape"] = function()
  local current = production()
  assert(current:load())
  local before = read(main)
  for _, mutate in ipairs({
    function(p) p.items = {} end,
    function(p) p.badges = json.null end,
    function(p) p.teams = {["1"] = 42} end,
    function(p) p.cards[2] = p.cards[1] end,
    function(p) p.cards[1].level = 1.0 end,
    function(p) p.actor.exp = -1 end,
    function(p) p.scenes[1].currentStage = "bad" end,
  }) do
    expectError("INVALID_PROFILE", current:transact(1, "shape", {}, function(p)
      mutate(p)
      return {}
    end))
    assert(read(main) == before)
  end
end

tests["array-shape"] = function()
  assert(type(json.array) == "function" and type(json.isArray) == "function", "missing JSON list API")
  local list = json.array()
  assert(json.isArray(list) and json.encode(list) == "[]" and not json.isArray(json.decode("{}")))
  list[2] = 1
  assert(not pcall(json.encode, list), "sparse array became an object")
end

tests["profile-schema"] = function()
  local current = production()
  local initial = assert(current:load())
  initial.profile.schema = 1.0
  expectError("INVALID_PROFILE", current:save(initial.profile, 1))
end

tests["request-isolation"] = function()
  local current = writable()
  local input = {ids = json.decode("[]"), value = "prior"}
  local first = assert(current:transact(2, "key", input, function(p)
    input.value = "later"
    return upgrade(p)
  end))
  assert(first.receipt.params.value == "prior")
  first.receipt.result.remaining, first.profile.stock = -1, -1
  local resumed = assert(current:load())
  assert(resumed.profile.stock == 7 and current:receipt("key").result.remaining == 7)
  expectError("OPERATION_CONFLICT", current:transact(3, "key", {ids = {}, value = "prior"}, error))
  assert(current:save(resumed.profile, resumed.revision))
  assert(current:receipt("key").revision == 3)
end

tests["future-payload"] = function()
  local current = saved()
  local second = read(backup)
  local deep = string.rep("[", 90) .. "0" .. string.rep("]", 90)
  for _, bytes in ipairs({
    '{"extra":9223372036854775808,"schema":2}',
    '{"profile":{"unknown":' .. deep .. ',"sch\\u0065ma":3},"schema":1}',
    '{"profile":{"_store":{"opaque":1e400,"schema":4}},"schema":1}',
    '{"schema":9223372036854775808,"profile":{}}',
    '{"schema":1e1,"profile":{"id":18446744073709551615}}',
    '{"profile":{"schema":0.25E+2,"data":1e400}}',
  }) do
    write(main, bytes)
    expectError("STORAGE_NEWER_VERSION", current:beginSession())
    assert(read(main) == bytes and read(backup) == second)
  end
end

tests["no-false-version"] = function()
  local current = saved()
  write(main, [[{"other":{"schema":2},"profile":{"x":{"schema":9},"data":"} \"schema\":5"},
                 "invalid":9223372036854775808,"schema":1}]])
  assert(current:load().recovered)
end

tests["migration-error"] = function()
  saved()
  local prev = read(backup)
  local legacy = json.encode({schema = 1, revision = 100, session = 2, profile = seed})
  write(main, legacy)
  local current = PackedStore.new(root, json, seed, nil, validateActor,
    function(draft)
      draft.actor.createStamp = 12
      error("interrupted migration")
    end)
  expectError("STORAGE_MIGRATION_FAILED", current:beginSession())
  assert(read(main) == legacy and read(backup) == prev)
end

tests["alias-lock"] = function()
  local current = writable()
  local rival = PackedStore.new(root .. "/.", json, seed, nil, validateActor)
  local nestedFailure
  local function nested(draft)
    local _, failure = rival:transact(2, "inner", {}, upgrade)
    nestedFailure = failure
    return upgrade(draft)
  end
  local changed = assert(current:transact(2, "outer", {}, nested))
  assert(nestedFailure == "STORAGE_BUSY", "another store committed inside the draft")
  assert(changed.revision == 3 and current:receipt("outer"))
end

local function library()
  assert(type(store().inspect) == "function", "slot listing must not initialize the account")
  local module = require("StandaloneSlots")
  local function factory(id)
    return PackedStore.new(root, json, seed, nil, validateActor, nil, id)
  end
  return module.new(factory)
end

tests["slot-empty"] = function()
  local slots = library()
  assert(#slots:list() == 0 and not io.open(main, "rb"))
  expectError("INVALID_SLOT", slots:open("../"))
  expectError("INVALID_SLOT", slots:open(-1))
  expectError("PROFILE_UNINITIALIZED", slots:open(1))
  expectError("INVALID_SLOT_NAME", slots:create("  "))
  expectError("INVALID_SLOT_NAME", slots:create("过长的文字过长的文字过长的文字"))
  assert(not io.open(main, "rb"))
  local first = assert(slots:create("  测试一  "))
  assert(first.name == "测试一" and first.id == 1 and first.session == 0)
  local old = read(main)
  local picked = assert(slots:open(1))
  assert(picked:load().revision == 1 and read(main) == old)
  assert(picked:beginSession(1, 1797000000))
  assert(slots:list()[1].lastPlayed == 1797000000)
  assert(not pcall(PackedStore.new, root, json, seed, nil, nil, nil, "../other"))
end

local function login(slots, id)
  local store = assert(slots:open(id))
  assert(slots.beginSession, "slot manager must own the logged-in session")
  local first = assert(slots:beginSession(store:load().revision, 1797000000))
  local session = assert(slots.session)
  assert(session:read().revision == first.revision)
  return session, first
end

-- Two consumers both preflight the same last balance. Use real slots and
-- real files so a second consumer and a new process must see the commit.
local function walletStore()
  local items = require("StandaloneItems")
  local wallet = require("StandaloneWallet")
  ProtoEnum = {TUPLE_TYPE={ITEM=1}, SCENE_TYPE={MAIN_LINE=1}}
  local ids = {[21000001]={},[21000003]={},[21110004]={}}
  TableData = {GetConfig=function(id, name) assert(name=="BaseItem") return ids[id] end}
  local bootstrap = require("StandaloneBootstrap")
  local profile = json.decode(read("config/local-seed.json"))
  local slots = require("StandaloneSlots").new(function(id)
    return PackedStore.new(root,json,profile,nil,function(p)
      return bootstrap.validProfile(p,json) and items.valid(p,json)
    end,bootstrap.migrateLegacy,id)
  end)
  local shared = {items=items,clock={now=function() return 1797000000 end}}
  local costs = {{tupleType=1,itemId=21000001,count=1500},{tupleType=1,itemId=21000003,count=50}}
  local grants = {{tupleType=1,itemId=21110004,count=2},{tupleType=1,itemId=21000003,count=10}}
  local function trade(draft, allocate)
    local change, reason = wallet.apply(draft,costs,grants,shared,allocate)
    if not change then return nil, reason end
    draft.claimed = true
    draft.remaining = (draft.remaining or 2)-1
    return change
  end
  return slots, items, trade, function(p) return wallet.check(p,costs,shared) end
end

tests["wallet-commit"] = function()
  local slots, items, trade, canPay = walletStore()
  assert(slots:create("wallet"))
  local session, first = login(slots,1)
  local before=read(main)
  local nextUid=json.decode(before).profile._store.lastUid+1
  assert(canPay(first.profile))
  local function checkRolledBack()
    assert(read(main)==before and session:revision()==first.revision)
    expectError("RECEIPT_NOT_FOUND",store():receipt("claim"))
  end
  -- A later domain rejecting a valid payment must not leave the grant,
  -- consumed materials, marker or allocated UID behind.
  expectError("DOMAIN_REJECTED",session:transact("claim",{offer=1},function(p,allocate)
    assert(trade(p,allocate).granted[1].uid==nextUid and p.claimed)
    return nil,"DOMAIN_REJECTED"
  end))
  checkRolledBack()
  local rename=os.rename
  os.rename=function(source, destination)
    if destination==main then return nil,"interrupted",5 end
    return rename(source,destination)
  end
  expectError("STORAGE_ERROR",session:transact("claim",{offer=1},trade))
  os.rename=rename
  checkRolledBack()
  local saved=assert(session:transact("claim",{offer=1},trade))
  assert(saved.receipt.result.granted[1].uid==nextUid and saved.profile.remaining==1)
  assert(canPay(first.profile) and not canPay(saved.profile))
  local bytes=read(main)
  expectError("ITEM_NOT_ENOUGH",session:transact("other",{offer=2},trade))
  expectError("OPERATION_CONFLICT",session:transact("claim",{offer=2},trade))
  assert(read(main)==bytes and items.count(saved.profile.items,21000003)==4960)
end

tests["wallet-resume"] = function()
  local slots, items = walletStore()
  local session=login(slots,1)
  local bytes=read(main)
  local saved=assert(session:transact("claim",{offer=1},error))
  assert(saved.replayed and read(main)==bytes)
  local p, result=saved.profile,saved.receipt.result
  assert(p.claimed and p.remaining==1 and #result.spent==2 and #result.granted==2)
  assert(items.count(p.items,21000001)==0 and items.count(p.items,21000003)==4960)
  assert(items.count(p.items,21110004)==2 and items.find(p.items,result.granted[1].uid).count==2)
end

local function countVisit(draft)
  draft.visits = (draft.visits or 0) + 1
  return {visits = draft.visits}
end

tests["slot-session"] = function()
  local slots = library()
  assert(slots:create("one") and slots:create("two"))
  local session, first = login(slots, 1)
  local rows = slots:list()
  assert(slots:rename(rows[2], "other"))
  expectError("INVALID_SLOT_NAME", slots:rename(rows[1], "  "))
  assert(session:read().revision == first.revision)
  assert(slots:rename(rows[1], "renamed"))
  expectError("REVISION_CONFLICT", slots:rename(rows[1], "too late"))
  local renamed = assert(session:read())
  assert(renamed.slotName == "renamed" and renamed.revision == first.revision + 1)
  renamed.profile.visits = 100
  local saved = assert(session:transact("a", {}, countVisit))
  assert(saved.receipt.result.visits == 1 and saved.revision == first.revision + 2)
  assert(saved.slotName == "renamed" and saved.session == first.session)
  assert(slots:rename(slots:list()[1], "again"))
  local latest = assert(session:transact("b", {}, countVisit))
  local bytes = read(main)
  local replay = assert(session:transact("a", {}, function() error("repeated") end))
  assert(replay.replayed and replay.receipt.result.visits == 1 and replay.profile.visits == 2)
  assert(replay.revision == latest.revision and read(main) == bytes)
  expectError("OPERATION_CONFLICT", session:transact("a", {other = 1}, countVisit))
  assert(session:transact(nil, {}, countVisit).profile.visits == 3)
end

tests["slot-session-close"] = function()
  local slots = library()
  assert(slots:create("one") and slots:create("two"))
  local old = login(slots, 1)
  slots:close()
  expectError("SESSION_CLOSED", old:read())
  local other = login(slots, 2)
  local second = directory .. "/slots/2/profile.json"
  local a, b = read(main), read(second)
  expectError("SESSION_CLOSED", old:transact(nil, {}, countVisit))
  assert(read(main) == a and read(second) == b)
  assert(other:transact("a", {}, countVisit))
  slots:close()
  local fresh = login(slots, 1)
  a, b = read(main), read(second)
  expectError("SESSION_CLOSED", old:transact(nil, {}, countVisit))
  expectError("SESSION_CLOSED", other:read())
  assert(read(main) == a and read(second) == b and not fresh:read().profile.visits)
end

tests["slot-session-fault"] = function()
  local slots = library()
  local entry = assert(slots:create("one"))
  assert(slots:open(1))
  assert(slots.beginSession, "slot manager must own the logged-in session")
  expectError("REVISION_CONFLICT", slots:beginSession(entry.revision + 1))
  assert(not slots.session)
  local session, first = login(slots, 1)
  local row = slots:list()[1]
  local bytes, rename = read(main), os.rename
  os.rename = function(src, dst)
    if dst == main then return nil, "disk failure" end
    return rename(src, dst)
  end
  expectError("STORAGE_ERROR", slots:rename(row, "blocked"))
  expectError("STORAGE_ERROR", session:transact(nil, {}, countVisit))
  os.rename = rename
  assert(read(main) == bytes and session:read().revision == first.revision)
  assert(session:transact("a", {}, countVisit))
  -- Another writer must not be silently adopted by reopening the menu.
  local other = assert(store():beginSession(session:read().revision))
  local before = read(main)
  expectError("REVISION_CONFLICT", session:read())
  expectError("REVISION_CONFLICT", slots:rename(slots:list()[1], "stale"))
  expectError("REVISION_CONFLICT", session:transact("b", {}, countVisit))
  expectError("REVISION_CONFLICT", session:transact("a", {}, countVisit))
  assert(read(main) == before and other.profile.visits == 1)
end

tests["slot-session-recovery"] = function()
  local slots = library()
  assert(slots:create("one"))
  local session = login(slots, 1)
  -- If publishing the new main failed after rotation, the backup can still
  -- have the exact revision this session expects. Recovery needs a new login.
  local good = read(main)
  write(backup, good)
  write(main, "broken")
  expectError("REVISION_CONFLICT", session:read())
  expectError("REVISION_CONFLICT", session:transact(nil, {}, countVisit))
  assert(read(backup) == good and read(main) == "broken")
end

tests["slot-distinct"] = function()
  local old, start = writable()
  assert(old:transact(start.revision, "once", {}, upgrade))
  local a, b = read(main), read(backup)
  local slots = library()
  assert(slots:list()[1].id == 1 and read(main) == a and read(backup) == b)
  local second = assert(slots:create("二号"))
  assert(second.id == 2)
  local other = assert(slots:open(2))
  local row = assert(other:load())
  assert(row.profile.stock == nil and row.revision == 1 and row.session == 0)
  expectError("RECEIPT_NOT_FOUND", other:receipt("once"))
  assert(other:transact(1, "once", {}, function(p)
    p.stock = 77
    return {remaining = 77}
  end))
  expectError("ACTIVE_SLOT", slots:trash(second))
  slots:close()
  expectError("REVISION_CONFLICT", slots:rename(second, "stale"))
  assert(slots:rename(slots:list()[2], "另一个存档"))
  local again = library()
  local rows = assert(again:list())
  assert(#rows == 2 and rows[2].name == "另一个存档")
  assert(again:open(2):receipt("once").result.remaining == 77)
  again:close()
  assert(again:open(1):receipt("once").result.remaining == 7)
  assert(read(main) == a and read(backup) == b)
end

tests["slot-recycle"] = function()
  local slots = library()
  local entry = assert(slots:create("主档"))
  local original = read(main)
  local other = assert(slots:create("保留"))
  assert(slots:trash(entry))
  assert(read(main) == original)
  expectError("SLOT_DELETED", slots:open(1))
  local trash = library():list()
  assert(trash[1].deleted and trash[2].id == other.id)
  assert(slots:restore(trash[1]))
  assert(read(main) == original)
  expectError("SLOT_CHANGED", slots:purge(trash[1]))
  write(directory .. "/untouched.txt", "keep")
  assert(slots:trash(slots:list()[1]))
  assert(slots:purge(slots:list()[1]))
  assert(not io.open(main, "rb") and not io.open(backup, "rb"))
  assert(read(directory .. "/untouched.txt") == "keep")
  local after = library()
  assert(#after:list() == 1 and after:list()[1].id == other.id)
  assert(after:create("third").id == 3)
end

tests["slot-recover"] = function()
  saved()
  local before = read(backup)
  write(main, "broken")
  local slots = library()
  local entry = slots:list()[1]
  assert(entry.recovered and read(main) == "broken" and read(backup) == before)
  expectError("RECOVER_FIRST", slots:rename(entry, "changed"))
  local future = '{"schema":3}'
  write(main, future)
  local row = slots:list()[1]
  assert(row.error == "STORAGE_NEWER_VERSION")
  expectError("STORAGE_NEWER_VERSION", slots:open(1))
  expectError("STORAGE_NEWER_VERSION", slots:trash(row))
  assert(slots:create("另开").id == 2)
  assert(read(main) == future and read(backup) == before)
end

tests["slot-fault"] = function()
  local slots = library()
  local entry = slots:create("sample")
  local before = read(main)
  local rename = os.rename
  os.rename = function() return nil, "interrupted", 5 end
  expectError("STORAGE_ERROR", slots:trash(entry))
  os.rename = rename
  assert(not library():list()[1].deleted and read(main) == before)
  assert(slots:trash(entry))
  local remove = os.remove
  os.remove = function(path) if path == main then return nil, "busy", 5 end; return remove(path) end
  expectError("STORAGE_ERROR", slots:purge(slots:list()[1]))
  os.remove = remove
  local partial = library():list()[1]
  assert(partial.deleted and partial.purging)
  expectError("SLOT_CHANGED", slots:restore(partial))
  assert(slots:purge(partial) and #slots:list() == 0)
end

local function slotMenu()
  CS = {UnityEngine = {Application = {}}, System = {IO = {Directory = {}}}}
  local ui = dofile("tests/lua/menu_fixture.lua")(directory .. "/")
  FloatTipsUtil = {ShowWarnTips = function(message) error(message) end}
  local slots = library()
  local view = require("StandaloneSaveView")
  local menu = require("StandaloneSaveMenu").new(slots, view, function() end)
  local opened
  menu:bind(function(id) opened = id end)
  return menu, ui, function() return opened end
end

tests["slot-menu"] = function()
  local menu, ui, selected = slotMenu()
  menu:show()
  assert(ui.get("empty-action") and not io.open(main, "rb"))
  ui.create("")
  assert(ui.get("slot-1") and not selected())
  local before = read(main)
  ui.create("二")
  ui.click("delete")
  local stale = ui.get("confirm").onClick.handler
  ui.click("cancel")
  stale()
  assert(ui.get("slot-2") and not ui.get("confirm"))
  ui.click("delete")
  ui.click("confirm")
  ui.click("bin")
  ui.click("restore")
  ui.click("confirm")
  ui.choose()
  assert(selected() == 2 and read(main) == before)
end

tests["slot-read-error"] = function()
  local menu, ui = slotMenu()
  local open = io.open
  io.open = function(path, mode)
    if path == main then return nil, "io error", 5 end
    return open(path, mode)
  end
  menu:show()
  assert(ui.get("slot-error") and ui.get("retry") and not ui.get("create"))
  assert(not ui.get("empty-action") and not ui.get("play"))
  io.open = open
  ui.click("retry")
  assert(ui.get("create") and not ui.get("slot-error") and not io.open(main,"rb"))
end

if case == "members" or case == "teams" or case == "formation" then
  seed = json.decode(read("config/local-seed.json"))
  -- Grant the second member inside the test even when new games start with four.
  seed.cards = {seed.cards[1]}
  seed.cards[1].cardUid = 9007199254740993
  tests[case] = function()
    dofile("tests/lua/members_teams_test.lua")(case, library(), login, function() return read(main) end)
  end
end
assert(tests[case], case)()
print("PACKED_STORE_OK " .. case)
