-- Fixtures for the local clock. Plain Lua 5.4, no framework: run with
--   lua tests/lua/clock_test.lua <repository root>
-- The anchor stamp 946684800 is 2000-01-01T00:00:00Z, a Saturday.

package.path = "runtime/?.lua;" .. package.path

local Clock = require("StandaloneClock")

local NEW_YEAR_2000 = 946684800
local passed, failed = 0, 0

local function check(name, condition, detail)
  if condition then
    passed = passed + 1
  else
    failed = failed + 1
    io.write(string.format("FAIL %s%s\n", name, detail and (" — " .. tostring(detail)) or ""))
  end
end

local function raises(name, fn)
  local ok = pcall(fn)
  check(name, not ok, "expected an error")
end

-- 2000-01-01 05:00 Beijing is the day boundary that contains the anchor.
local function clockAt(timestamp, options)
  options = options or {}
  options.now = function() return timestamp end
  return Clock.new(options)
end

-- module surface

local clock = clockAt(NEW_YEAR_2000)
check("now", clock:now() == NEW_YEAR_2000, clock:now())
check("day key", clock:key("day", NEW_YEAR_2000) == 10957, clock:key("day", NEW_YEAR_2000))
check("week key", clock:key("week", NEW_YEAR_2000) == 1564, clock:key("week", NEW_YEAR_2000))
check("month key", clock:key("month", NEW_YEAR_2000) == 24000, clock:key("month", NEW_YEAR_2000))
check("day start", clock:start("day", NEW_YEAR_2000) == 946674000, clock:start("day", NEW_YEAR_2000))
check("day start is 05:00 Beijing", clock:start("day", NEW_YEAR_2000) + 28800 - 18000 == 946684800)
check("week start is a Monday", (clock:key("day", clock:start("week", NEW_YEAR_2000)) + 3) % 7 == 0)
local monthY, monthM, monthD = Clock.civilFromDays(clock:key("day", clock:start("month", NEW_YEAR_2000)))
check("month start is the 1st", monthY == 2000 and monthM == 1 and monthD == 1,
  string.format("%04d-%02d-%02d", monthY, monthM, monthD))
raises("unknown period", function() return clock:key("hour", NEW_YEAR_2000) end)

local keys = clock:keys(NEW_YEAR_2000)
check("keys has three kinds", keys.day == 10957 and keys.week == 1564 and keys.month == 24000)

-- boundaries

local dayStart = clock:start("day", NEW_YEAR_2000)
check("just before the day turns over", clock:key("day", dayStart - 1) == 10956)
check("at the day boundary", clock:key("day", dayStart) == 10957)
check("day key is stable inside the day", clock:key("day", dayStart + 86399) == 10957)

local weekStart = clock:start("week", NEW_YEAR_2000)
check("week key changes on Monday", clock:key("week", weekStart - 1) ~= clock:key("week", weekStart))
check("week key stable for seven days",
  clock:key("week", weekStart + 7 * 86400 - 1) == clock:key("week", weekStart))

local monthStart = clock:start("month", NEW_YEAR_2000)
check("month key changes on the 1st", clock:key("month", monthStart - 1) ~= clock:key("month", monthStart))
check("February follows January",
  clock:key("month", Clock.daysFromCivil(2026, 2, 1) * 86400 + 5 * 3600 - 28800)
  == clock:key("month", Clock.daysFromCivil(2026, 1, 15) * 86400 + 5 * 3600 - 28800) + 1)

-- elapsed and rollback

local elapsed, notes = clock:elapsed(100, 460)
check("elapsed", elapsed == 360, elapsed)
check("elapsed has no notes", next(notes) == nil)
local rewind, rewindNotes = clock:elapsed(460, 100)
check("rollback elapsed clamps to zero", rewind == 0, rewind)
check("rollback is reported", rewindNotes.rollback == true and rewindNotes.backwards == 360)
raises("elapsed needs integers", function() return clock:elapsed(1.5, 2) end)

-- migration

local empty = Clock.empty()
check("empty validates", Clock.validState(empty))
local first, firstEvents = clock:migrate(empty, NEW_YEAR_2000)
check("first migrate arms the keys", first and first.day == 10957 and first.week == 1564 and first.month == 24000)
check("first migrate counts a period each",
  firstEvents.day == 1 and firstEvents.week == 1 and firstEvents.month == 1)
check("first migrate records the instant", first.seen == NEW_YEAR_2000)
check("first migrate has no rollback", firstEvents.rollback == nil)

local same, sameEvents = clock:migrate(first, NEW_YEAR_2000)
check("same instant is idempotent", same.day == first.day and same.week == first.week and same.month == first.month)
check("same instant reports nothing", next(sameEvents) == nil)

local later, laterEvents = clock:migrate(first, dayStart + 86400 * 3 + 30)
check("three days later bumps the day", later.day == 10960, later.day)
check("three days later reports three days", laterEvents.day == 3, laterEvents.day)
check("three days later does not touch the month", laterEvents.month == nil)

local rolled, rolledEvents = clock:migrate(first, NEW_YEAR_2000 - 3600)
check("rollback keeps the keys", rolled.day == first.day and rolled.seen == first.seen)
check("rollback is reported", rolledEvents.rollback == true)

-- cross-period cold start keeps the later key
local ahead = {seen = NEW_YEAR_2000, day = 11000, week = 1600, month = 24000, timezone = 28800}
local behind, behindEvents = clock:migrate(ahead, NEW_YEAR_2000)
check("an earlier key never wins", behind.day == 11000 and behind.week == 1600)
check("an earlier key is flagged", behindEvents.anomaly == true)

-- timezone changes

local utc = Clock.new({now = function() return NEW_YEAR_2000 end, timezone = 0})
local moved, movedEvents = utc:migrate(first, NEW_YEAR_2000)
check("timezone change is reported", movedEvents.timezone == 0 and moved.timezone == 0)
check("timezone change keeps the later keys",
  moved.day == first.day and moved.week == first.week and moved.month == first.month)
check("timezone change flags the lost day", movedEvents.anomaly == true)

-- activity windows

check("inside the window", clock:within(100, 200, 150))
check("window start is inclusive", clock:within(100, 200, 100))
check("window end is exclusive", not clock:within(100, 200, 200))
check("outside the window", not clock:within(100, 200, 99))
check("window with a later end counts periods", clock:periods("day", NEW_YEAR_2000, dayStart + 86400 * 3) == 3)

-- validation

check("garbage state", not Clock.validState(nil))
check("missing fields", not Clock.validState({seen = 0}))
check("float field", not Clock.validState({seen = 0, day = 1.5, week = 0, month = 0}))
check("absurd key", not Clock.validState({seen = 0, day = -200000, week = 0, month = 0}))
check("absurd timezone", not Clock.validState({seen = 0, day = 0, week = 0, month = 0, timezone = 200000}))
local bad, badCode = clock:migrate({seen = 0}, NEW_YEAR_2000)
check("migrate rejects a bad state", bad == nil and badCode == "INVALID_STATE")
local oddStamp, oddStampCode = clock:migrate(Clock.empty(), 1.5)
check("migrate refuses a fractional stamp", oddStamp == nil and oddStampCode == "INVALID_TIMESTAMP")

-- constructor guards

raises("bad timezone", function() return Clock.new({timezone = 200000}) end)
raises("bad day start", function() return Clock.new({dayStart = 86400}) end)
raises("bad time source", function() return Clock.new({now = 5}) end)
check("default timezone is Beijing", Clock.new().timezone == 28800)

-- civil round trip

for _, date in ipairs({{1970, 1, 1}, {2000, 2, 29}, {2026, 12, 12}, {1999, 12, 31}}) do
  local y, m, d = Clock.civilFromDays(Clock.daysFromCivil(date[1], date[2], date[3]))
  check(string.format("round trip %04d-%02d-%02d", date[1], date[2], date[3]),
    y == date[1] and m == date[2] and d == date[3], string.format("%04d-%02d-%02d", y, m, d))
end

-- next boundary (T04: the client's daily refresh countdown)

local boundaryClock = clockAt(NEW_YEAR_2000)
check("day boundary is the next 05:00 Beijing",
  boundaryClock:nextBoundary("day", NEW_YEAR_2000) == NEW_YEAR_2000 + 75600,
  boundaryClock:nextBoundary("day", NEW_YEAR_2000))
check("week boundary is the next Monday 05:00",
  boundaryClock:nextBoundary("week", NEW_YEAR_2000) == NEW_YEAR_2000 + 75600 + 86400,
  boundaryClock:nextBoundary("week", NEW_YEAR_2000))
check("month boundary is the next 1st 05:00",
  boundaryClock:nextBoundary("month", NEW_YEAR_2000) == NEW_YEAR_2000 - 10800 + 31 * 86400,
  boundaryClock:nextBoundary("month", NEW_YEAR_2000))
check("next boundary is later than the instant",
  boundaryClock:nextBoundary("day", NEW_YEAR_2000) > NEW_YEAR_2000)
check("period start is not later than the instant",
  boundaryClock:start("day", NEW_YEAR_2000) <= NEW_YEAR_2000)
check("month boundary of December crosses the year",
  boundaryClock:nextBoundary("month", NEW_YEAR_2000 - 10800 + 365 * 86400) == NEW_YEAR_2000 - 10800 + 366 * 86400)
raises("unknown boundary kind", function() return boundaryClock:nextBoundary("year", NEW_YEAR_2000) end)

-- settle: persist the period keys with a monotonic guarantee

local profile = {}
local events = Clock.settle(profile, boundaryClock, NEW_YEAR_2000)
check("settle arms a fresh save",
  events and events.day == 1 and events.week == 1 and events.month == 1)
check("settle records the instant", profile.clock.seen == NEW_YEAR_2000)
check("settle records the keys", profile.clock.day == boundaryClock:key("day", NEW_YEAR_2000))

local again = Clock.settle(profile, boundaryClock, NEW_YEAR_2000)
check("settle is idempotent",
  again and again.day == nil and again.week == nil and again.month == nil)

local nextDay = Clock.settle(profile, boundaryClock, NEW_YEAR_2000 + 86400)
check("one day later crosses only the day",
  nextDay.day == 1 and nextDay.week == nil and nextDay.month == nil)
check("day key advanced", profile.clock.day == boundaryClock:key("day", NEW_YEAR_2000 + 86400))

local rolled = Clock.settle(profile, boundaryClock, NEW_YEAR_2000 - 86400)
check("rollback is reported", rolled and rolled.rollback == true)
check("rollback keeps the keys",
  profile.clock.day == boundaryClock:key("day", NEW_YEAR_2000 + 86400))
check("rollback keeps the instant", profile.clock.seen == NEW_YEAR_2000 + 86400)

local shifted = Clock.settle(profile, clockAt(NEW_YEAR_2000 + 86400, {timezone = 0}), NEW_YEAR_2000 + 86400)
check("timezone change is reported", shifted and shifted.timezone == 0)
check("timezone is persisted", profile.clock.timezone == 0)

local rebuilt = {clock = {seen = 1.5}}
local armed = Clock.settle(rebuilt, boundaryClock, NEW_YEAR_2000)
check("a malformed record is rebuilt", armed and armed.day == 1 and rebuilt.clock.seen == NEW_YEAR_2000)

-- A legacy save can already have a purchase on the next recorded day.
-- Monday 2027-02-01 05:00 UTC+8 also starts a week and a month.
local start = 1801429200
local migrated = {}
local rollback = Clock.settle(migrated, boundaryClock, start - 1, 20850)
check("legacy day is a lower bound", migrated.clock.day == 20850 and migrated.clock.seen == start)
check("retain the corresponding week and month", migrated.clock.week == 2978 and migrated.clock.month == 24325)
check("migration never grants another period", rollback.rollback and not rollback.day and not rollback.week and not rollback.month)
local reached = Clock.settle(migrated, boundaryClock, start, 20850)
check("catching up to the old day grants nothing", not reached.day and not reached.week and not reached.month)
local advanced = Clock.settle(migrated, boundaryClock, start + 86400, 20850)
check("later dates advance normally", advanced.day == 1 and migrated.clock.day == 20851)
Clock.settle(migrated, boundaryClock, start - 1, 20850)
check("a lower bound cannot rewind a newer calendar", migrated.clock.seen == start + 86400)

io.write(string.format("clock tests: %d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
io.write("CLOCK_OK\n")
