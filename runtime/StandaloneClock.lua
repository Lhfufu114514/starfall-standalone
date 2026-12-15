-- Local clock and period keys for the standalone runtime.
--
-- Each system that resets on a schedule needs the same three things: a time
-- source it does not own, a key that changes exactly once per period, and a
-- record of the last seen instant so a rollback cannot mint extra resets.
-- The original heartbeat formula is only one consumer of this module, not the
-- rule every system has to follow.
--
-- Nothing here reads the wall clock by itself: the caller passes `now` (a
-- function returning Unix seconds) and the UTC offset to use, so the whole
-- module is deterministic under test.

local Clock = {}
Clock.__index = Clock

local KINDS = {"day", "week", "month"}
Clock.KINDS = KINDS

-- Defaults match the Chinese client: the game day turns over at 05:00 Beijing
-- time, weeks start on Monday and months on the 1st, all at the same hour.
local DEFAULT_TZ = 28800
local DEFAULT_DAY_START = 18000
local MAX_OFFSET = 93600

local function isInteger(value)
  return math.type(value) == "integer"
end

local function isNumber(value)
  return math.type(value) == "integer" or math.type(value) == "float"
end

local function floorDiv(a, b)
  return a // b
end

-- Days since the Unix epoch in the configured zone, shifted so that a game day
-- starts at `dayStart` rather than at midnight.
local function localDay(timestamp, timezone, dayStart)
  return floorDiv(timestamp + timezone - dayStart, 86400)
end

-- 1970-01-01 was a Thursday; shift by four so 0 is a Monday.
local function weekday(day)
  return (day + 3) % 7
end

Clock.weekday = weekday

local function civilFromDays(day)
  -- Howard Hinnant's days-from-civil inverse, kept integer-only.
  local z = day + 719468
  local era = floorDiv(z, 146097)
  local doe = z - era * 146097
  local yoe = floorDiv(doe - floorDiv(doe, 1460) + floorDiv(doe, 36524) - floorDiv(doe, 146096), 365)
  local y = yoe + era * 400
  local doy = doe - (365 * yoe + floorDiv(yoe, 4) - floorDiv(yoe, 100))
  local mp = floorDiv(5 * doy + 2, 153)
  local d = doy - floorDiv(153 * mp + 2, 5) + 1
  local m = mp < 10 and mp + 3 or mp - 9
  if m <= 2 then y = y + 1 end
  return y, m, d
end

local function daysFromCivil(y, m, d)
  if m <= 2 then y = y - 1 end
  local era = floorDiv(y, 400)
  local yoe = y - era * 400
  local mp = m > 2 and m - 3 or m + 9
  local doy = floorDiv(153 * mp + 2, 5) + d - 1
  local doe = yoe * 365 + floorDiv(yoe, 4) - floorDiv(yoe, 100) + doy
  return era * 146097 + doe - 719468
end

Clock.civilFromDays = civilFromDays
Clock.daysFromCivil = daysFromCivil

function Clock.new(options)
  options = options or {}
  local timezone = options.timezone == nil and DEFAULT_TZ or options.timezone
  local dayStart = options.dayStart == nil and DEFAULT_DAY_START or options.dayStart
  local now = options.now
  if not isInteger(timezone) or timezone < -MAX_OFFSET or timezone > MAX_OFFSET then
    error("invalid timezone", 2)
  end
  if not isInteger(dayStart) or dayStart < 0 or dayStart >= 86400 then
    error("invalid day start", 2)
  end
  if now ~= nil and type(now) ~= "function" then error("invalid time source", 2) end
  return setmetatable({
    timezone = timezone,
    dayStart = dayStart,
    source = now or function() return os.time() end,
  }, Clock)
end

function Clock:now()
  local value = self.source()
  if not isInteger(value) then error("time source must return Unix seconds", 2) end
  return value
end

function Clock:day(day)
  return localDay(day, self.timezone, self.dayStart)
end

function Clock:dayStartForKey(key)
  return key * 86400 + self.dayStart - self.timezone
end

-- Start of the containing period, as a Unix timestamp.
function Clock:start(kind, timestamp)
  if kind == "day" then
    return self:dayStartForKey(self:day(timestamp))
  elseif kind == "week" then
    local day = localDay(timestamp, self.timezone, self.dayStart)
    local shift = weekday(day)
    return self:dayStartForKey(day - shift)
  elseif kind == "month" then
    local day = localDay(timestamp, self.timezone, self.dayStart)
    local y, m = civilFromDays(day)
    local first = daysFromCivil(y, m, 1)
    return self:dayStartForKey(first)
  end
  error("unknown period '" .. tostring(kind) .. "'", 2)
end

-- Start of the next period after `timestamp`, as a Unix timestamp. The client
-- consumes this as "time until the next daily refresh" (HeartBeat.nextRreshDaySec,
-- LoginData.refreshDaySec), so it must agree with the same day/week/month keys
-- the settlement path uses.
function Clock:nextBoundary(kind, timestamp)
  timestamp = timestamp == nil and self:now() or timestamp
  if not isInteger(timestamp) then error("timestamp must be Unix seconds", 2) end
  if kind == "day" then
    return self:start("day", timestamp) + 86400
  elseif kind == "week" then
    return self:start("week", timestamp) + 604800
  elseif kind == "month" then
    local y, m = civilFromDays(localDay(timestamp, self.timezone, self.dayStart))
    local first = daysFromCivil(m == 12 and y + 1 or y, m == 12 and 1 or m + 1, 1)
    return self:dayStartForKey(first)
  end
  error("unknown period '" .. tostring(kind) .. "'", 2)
end

-- A key that changes exactly once per period and never repeats.
function Clock:key(kind, timestamp)
  timestamp = timestamp == nil and self:now() or timestamp
  if not isInteger(timestamp) then error("timestamp must be Unix seconds", 2) end
  if kind == "day" then
    return localDay(timestamp, self.timezone, self.dayStart)
  elseif kind == "week" then
    local day = localDay(timestamp, self.timezone, self.dayStart)
    return (day - weekday(day)) // 7
  elseif kind == "month" then
    local y, m = civilFromDays(localDay(timestamp, self.timezone, self.dayStart))
    return y * 12 + (m - 1)
  end
  error("unknown period '" .. tostring(kind) .. "'", 2)
end

function Clock:keys(timestamp)
  timestamp = timestamp == nil and self:now() or timestamp
  local keys = {}
  for _, kind in ipairs(KINDS) do keys[kind] = self:key(kind, timestamp) end
  return keys
end

-- Elapsed seconds between two stamps. A backwards jump reports zero usable
-- time instead of a negative duration, and never rewinds the record.
function Clock:elapsed(from, to)
  if not isInteger(from) or not isInteger(to) then error("timestamps must be Unix seconds", 2) end
  if to < from then return 0, {rollback = true, backwards = from - to} end
  return to - from, {}
end

function Clock.empty()
  return {seen = 0, day = 0, week = 0, month = 0, timezone = DEFAULT_TZ}
end

function Clock.validState(state)
  if type(state) ~= "table" then return false end
  for _, field in ipairs({"seen", "day", "week", "month"}) do
    if not isInteger(state[field]) then return false end
  end
  -- Keys are period counters since 1970; a real save never reaches these
  -- bounds, but they keep a corrupted save from poisoning the comparison.
  if state.seen < 0 or state.day < -100000 or state.week < -100000 or state.month < -100000 then
    return false
  end
  if state.timezone ~= nil and (not isInteger(state.timezone)
      or state.timezone < -MAX_OFFSET or state.timezone > MAX_OFFSET) then return false end
  return true
end

local function copyState(state)
  local copy = {}
  for field, value in pairs(state) do copy[field] = value end
  return copy
end

-- Advance the stored clock and report what crossed. The state is only moved
-- forward: a backwards jump (manual clock change, timezone change, restore of
-- an older save) reports `rollback` and leaves the keys where they were, so
-- no system re-grants a daily or weekly reward.
function Clock:migrate(state, timestamp)
  if not Clock.validState(state) then return nil, "INVALID_STATE" end
  timestamp = timestamp == nil and self:now() or timestamp
  if not isInteger(timestamp) then return nil, "INVALID_TIMESTAMP" end
  local next = copyState(state)
  local events = {}
  if timestamp < state.seen then
    events.rollback = true
    events.backwards = state.seen - timestamp
    return next, events
  end
  if state.timezone ~= self.timezone then
    events.timezone = self.timezone
    next.timezone = self.timezone
  end
  local keys = self:keys(timestamp)
  -- A save that has never been armed owes one initialisation per kind, not
  -- one per period since 1970: the keys are absolute counters, the events are
  -- what the owning system has to settle.
  local fresh = next.seen == 0
  for _, kind in ipairs(KINDS) do
    if keys[kind] > next[kind] then
      events[kind] = fresh and 1 or (keys[kind] - next[kind])
      next[kind] = keys[kind]
    elseif keys[kind] < next[kind] then
      -- The new zone or a corrected clock maps the instant to an earlier
      -- period than the one already paid out. Keep the later key.
      events.anomaly = true
    end
  end
  next.seen = timestamp
  return next, events
end

-- An older save may know the last purchase day but not the exact time.
-- Reconstruct the earliest possible instant on that day before handling
-- rollback. The restored periods do not represent newly earned resets.
function Clock.settle(profile, clock, timestamp, minimumDay)
  timestamp = timestamp == nil and clock:now() or timestamp
  local state = profile.clock
  if not Clock.validState(state) then state = Clock.empty() end
  if minimumDay and minimumDay > state.day and minimumDay > clock:key("day", timestamp) then
    local restored, reason = clock:migrate(state, clock:dayStartForKey(minimumDay))
    if not restored then return nil, reason end
    state = restored
  end
  local next, events = clock:migrate(state, timestamp)
  if not next then return nil, events end
  profile.clock = next
  return events, next
end

-- Activity windows are data, not clock state: a window is any pair of stamps
-- plus its own id, so a running event and a rotating shop share one check.
function Clock:within(startStamp, endStamp, timestamp)
  if not isInteger(startStamp) or not isInteger(endStamp) then
    error("window bounds must be Unix seconds", 2)
  end
  timestamp = timestamp == nil and self:now() or timestamp
  return timestamp >= startStamp and timestamp < endStamp
end

-- Whole periods a window covers, used to pre-compute how many refreshes a
-- cold start owes before the first frame.
function Clock:periods(kind, startStamp, endStamp)
  local first = self:key(kind, startStamp)
  local last = self:key(kind, math.max(startStamp, endStamp - 1))
  if last < first then return 0 end
  return last - first + 1
end

return Clock
