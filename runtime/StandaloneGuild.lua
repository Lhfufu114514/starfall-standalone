-- Local, per-slot NPC expedition companies. No network actors, no imported records.
local Guild = {}
-- Local interpretation of the two unlabelled 24h constants. Set this
-- switch to false to disable the post-exit delay for future exits.
Guild.useExitCooldown = true
-- Repeat the frozen calendar after the last configured season. A test build
-- can anchor the first notice of a local cycle to a specific Unix second.
Guild.repeatSeasons = true
Guild.replayFrom = nil
local LEADER, VICE, MEMBER = 1, 2, 3
local MAX_INT = 2147483647
local function int(n, min, max)
  return math.type(n) == "integer" and n >= (min or 0) and n <= (max or math.maxinteger)
end

local function config(name, id)
  if int(id, 1) then return TableData.GetConfig(id, name, true) end
end

local function fixed(id)
  return config("BaseFixed", id).int_value
end

local function minimum()
  return config("BaseFeature", 10105).level
end

local function clean(s, limit)
  if type(s) ~= "string" or #s > 4 * limit or s:find("%c") then return false end
  local length = utf8.len(s)
  return length and length <= limit
end

local function companyName(s)
  if not clean(s, 8) then return end
  s = s:gsub(" ", ""):gsub("　", "")
  if #s >= 2 then return s end
end

local function locate(rows, key, value)
  for i, row in ipairs(rows) do
    if row[key] == value then return row, i end
  end
end

local function append(list, row)
  list[#list+1] = row
end

local function unique(ids, max, allowed, json)
  if type(ids) ~= "table" or #ids > max then return end
  local out, seen = json.array(), {}
  for key in pairs(ids) do if not int(key, 1, #ids) then return end end
  for i = 1, #ids do
    local id = ids[i]
    if not int(id, 1) or seen[id] or not allowed[id] then return end
    seen[id], out[i] = true, id
  end
  return out
end

local function set(ids)
  local map = {}
  for _, id in ipairs(ids) do map[id] = true end
  return map
end

local function byCard(p)
  local cards = {}
  for _, card in ipairs(p.cards) do cards[card.cardId] = card end
  return cards
end

local function tuple(raw)
  if type(raw) ~= "string" then return end
  local id, count = raw:match("^1:(%d+):(%d+)$")
  if id then return {tupleType=1, itemId=tonumber(id), count=tonumber(count)} end
end

local function exchange(p, shared, allocate, now, rows, grant)
  if not rows or #rows == 0 then return nil, "INVALID_ITEM" end
  local list = {}
  for i, raw in ipairs(rows) do
    list[i] = tuple(raw)
    if not list[i] then return nil, "INVALID_ITEM" end
  end
  local paid, reason = shared.wallet.apply(p, grant and {} or list, grant and list or {}, shared, allocate, now)
  if not paid then return nil, reason end
  if grant then return shared.wallet.rewardTuples(paid) end
  return list
end

local function guildRow(id, name, now, limit, policy, json)
  return {id=id, name=name, created=now, limit=limit, policy=policy, icon=fixed(70010312),
    notice="本地模拟 · 队友均为 NPC", members=json.array(), applicants=json.array(), targets=json.array()}
end

local function npc(g, index, role, stamp)
  return {uin=90000000 + g.id * 100 + index, role=role, stamp=stamp}
end

-- The directory is virtual until the first successful mutation.
local function fresh(p, json)
  local state = {schema=1, nextId=3, current=0, created=false, applied=false, directory=json.array(),
    signs=0, practice={}, pending={}}
  local origin = p.actor.createStamp
  for i, label in ipairs({"本地NPC航灯", "本地NPC晨风"}) do
    local g = guildRow(i, label, origin, i == 1 and -1 or minimum(), 70070000+i, json)
    append(g.members, npc(g, 1, LEADER, origin))
    append(g.members, npc(g, 2, MEMBER, origin))
    append(state.directory, g)
  end
  return state
end

local function current(p)
  local s = p.guild
  if s and s.current ~= 0 then
    local g = locate(s.directory, "id", s.current)
    if g then return g, locate(g.members, "uin", p.actor.uin) end
  end
end

function Guild.identity(p)
  local g, me = current(p)
  if g then return g.id, g.name, me.role end
  return 0, "", 0
end

local function join(p, g, role, now)
  local s = p.guild
  s.current, s.pending = g.id, {}
  append(g.members, {uin=p.actor.uin, stamp=now, role=role})
end

local function levelRow(level)
  return config("BaseGuildLevelUp", 70070100+level)
end

local function capacity(g)
  return levelRow(g.level or 1).max_member
end

-- The fixed game defines the level curve but not the online conversion.
-- This local rule counts only a real wallet debit, never refill or replay.
Guild.progressRules = {expPerEnergy=1, activityPerEnergy=1, thresholds={11,21}}

local function rollover(g, day)
  if g.progressDay and day > g.progressDay then
    g.dayExp, g.beginLevel, g.activity, g.progressDay = 0, g.level, 0, day
  end
end

function Guild.onSpend(p, spent, now, clock)
  local g = current(p)
  if not g then return end
  local n = 0
  for _, row in ipairs(spent) do
    if row.itemId == 21000004 then n = n + row.count end
  end
  if n == 0 then return end
  local day = math.max(p.clock and p.clock.day or 0, clock:key("day",now))
  local rules = Guild.progressRules
  if not g.progressDay then
    g.level,g.exp,g.progressDay,g.dayExp,g.beginLevel,g.activity = 1,0,day,0,1,0
  end
  rollover(g,day)
  local daily = levelRow(g.beginLevel).max_exp
  local earned = math.min(math.max(0,daily-g.dayExp),n*rules.expPerEnergy)
  g.activity = math.min(MAX_INT,g.activity+n*rules.activityPerEnergy)
  g.dayExp = g.dayExp+earned
  g.exp = g.exp+earned
  while g.level < 10 and g.exp >= levelRow(g.level).next_exp do
    g.exp = g.exp-levelRow(g.level).next_exp
    g.level = g.level+1
  end
  if g.level == 10 then g.exp=math.min(g.exp,levelRow(10).next_exp) end
end

local function applications(g, now, boundary)
  g.applicants, g.review = setmetatable({}, getmetatable(g.applicants)), boundary
  if g.limit < 0 then return end
  for i = 1, 99 do
    local row = npc(g, i, MEMBER, now)
    if #g.applicants >= math.min(3, capacity(g)-#g.members) then break end
    if not locate(g.members, "uin", row.uin) then append(g.applicants, row) end
  end
end

-- Called inside the common transaction on login, timed updates and writes.
-- Pending requests to a moderated NPC company are reviewed on the next game day.
function Guild.settle(p, now)
  local s = p.guild
  if not s then return end
  local g, me = current(p)
  if p.clock then
    for _, entry in ipairs(s.directory) do rollover(entry,p.clock.day) end
  end
  if g and me.role <= VICE and g.review and now >= g.review then
    -- Keep the codec's [] marker while rotating the local NPC applicants.
    applications(g, now, g.review+((now-g.review)//86400+1)*86400)
  end
  if not g then
    for _, other in ipairs(s.directory) do
      local key = tostring(other.id)
      if s.pending[key] and now >= s.pending[key] then
        s.pending[key] = nil
        if other.limit >= 0 and p.actor.level >= other.limit and #other.members < capacity(other) then
          join(p, other, MEMBER, now)
          break
        end
      end
    end
  elseif g.vote and now >= g.vote.finish then
    if g.vote.myVote == 1 then
      local leader = locate(g.members, "role", LEADER)
      leader.role, me.role = MEMBER, LEADER
    end
    g.vote = nil
  end
end

local function person(p, row, g, now)
  local own = row.uin == p.actor.uin
  return {uin=row.uin, guildUid=g.id, joinStamp=row.stamp, roleType=row.role, activePoint=own and g.activity or 0,
    name=own and p.actor.name or ("NPC·向导" .. (row.uin % 100)), level=own and p.actor.level or minimum(),
    faceId=own and p.actor.faceId or 12001011, activeStamp=own and now or row.stamp,
    resetStamp=row.stamp, isOnline=false, autoJoin=false}
end

local function info(p, s, g, now)
  local expiry = s.pending[tostring(g.id)]
  local activity, thresholds = g.activity or 0, Guild.progressRules.thresholds
  local activeLevel = activity>=thresholds[2] and 2 or (activity>=thresholds[1] and 1 or 0)
  return {guildUid=g.id, name=g.name, createStamp=g.created, level=g.level or 1, exp=g.exp or 0, activePoint=activity,
    activeLevel=activeLevel, iconId=g.icon, levelLimit=g.limit, memberCount=#g.members, notice=g.notice,
    resetStamp=g.created, dayAverActivePointSum=0, dayExp=g.dayExp or 0, DayBeginLevel=g.beginLevel or 1, policy=g.policy,
    lastGuildWarRank=0, lastGuildWarActCnt=0, unlockedHeadIds={}, applying=expiry ~= nil,
    applyTimeout=expiry and math.max(0, expiry-now) or 0, impeaching=g.vote ~= nil,
    impeachStamp=g.vote and g.vote.start or 0,
    ownerUin=locate(g.members, "role", LEADER).uin,
    leaderName=person(p, locate(g.members, "role", LEADER), g, now).name}
end

local function voteInfo(g, now)
  local v = g and g.vote
  if v then
    -- One supporting NPC when present. The initiator casts a separate ballot.
    return {initiatorUin=v.initiator, approveCount=(#g.members > 2 and 1 or 0) + (v.myVote == 1 and 1 or 0),
      opposeCount=v.myVote == 2 and 1 or 0, myVote=v.myVote, endTimeout=math.max(0, v.finish-now)}
  end
end

local function roster(p, g, me, now)
  local result = {guildUid=g.id, memberUinLst={}, members={}, applicants={}}
  for _, row in ipairs(g.members) do
    append(result.memberUinLst, row.uin)
    append(result.members, person(p, row, g, now))
  end
  if me.role <= VICE then
    for _, row in ipairs(g.applicants) do
      local data = person(p, row, g, now)
      append(result.applicants, {uin=row.uin, name=data.name, faceId=data.faceId, level=data.level,
        activeStamp=row.stamp, expireStamp=g.review or row.stamp+86400, isOnline=false})
    end
  end
  return result
end

local function full(p, now, ext)
  local s, g, me = p.guild, current(p)
  local r = {members={}, applicants={}, extData=ext or "", roleType=0, serviceId="", joinCdStamp=s and s.joinAfter or 0,
    appliedGuild=s and s.applied or false, createdGuild=s and s.created or false}
  if g then
    local all = roster(p, g, me, now)
    r.members, r.applicants = all.members, all.applicants
    r.roleType, r.serviceId = me.role, "local-npc"
    r.info, r.impeachInfo = info(p, s, g, now), voteInfo(g, now)
  end
  return r
end

local function simple(p)
  local id, name, role = Guild.identity(p)
  local g = current(p)
  return {guildUid=id, guildName=name, roleType=role, notice=g and g.notice or ""}
end

local function sign(p, day)
  local s = p.guild
  local total = s and s.signs or 0
  local claimed = s and s.day and day <= s.day or false
  local index = total % 7
  if index == 0 and claimed then index = 7 end
  return {signStat=10000+index, allDay=total, isTodaySignIn=claimed}
end

function Guild.refresh(p, now, push)
  if current(p) then
    push("GetMyGuildInfoRsp", full(p, now))
    push("GetMyGuildSimpleInfoRsp", simple(p))
    push("GetActorSignInRsp", sign(p, p.clock.day))
  end
end

local function sync(p)
  if not GuildData then return end
  local now = p.clock.seen
  local g, me = current(p)
  GuildData.GuildInfo = g and full(p, now) or nil
  GuildData.myRoleType = me and me.role
  GuildData.simpleInfo = simple(p)
  GuildData.signInInfo = g and sign(p, p.clock.day) or nil
  if RedDotMgr and RED_DOT_DATA_TYPE then RedDotMgr.UpdateNode(RED_DOT_DATA_TYPE.GUILD) end
end

local function bindDirectory(replies, p, json)
  local oldSelf = replies.GetSelfDetailInfoReq
  if oldSelf then
    replies.GetSelfDetailInfoReq = function(req, ctx)
      local response, reason = oldSelf(req, ctx)
      if response then
        local id, name = Guild.identity(p)
        response.inGuild, response.guildName = id ~= 0, name
      end
      return response, reason
    end
  end
  replies.GetMyGuildInfoReq = function(req, ctx) return full(p, ctx.now, req.extData) end
  replies.GetMyGuildSimpleInfoReq = function() return simple(p) end
  replies.GetUserGuildUidReq = function()
    local id = Guild.identity(p)
    return {guildUid=id, svcId=id ~= 0 and "local-npc" or ""}
  end
  replies.GetGuildMembersReq = function(_, ctx)
    local g, me = current(p)
    if not g then return nil, "GUILD_NOT_IN" end
    return roster(p, g, me, ctx.now)
  end
  replies.GetImpeachInfoReq = function(_, ctx)
    local v = voteInfo(current(p), ctx.now)
    return {impeaching=v ~= nil, info=v}
  end
  replies.GetOtherGuildInfoReq = function(req, ctx)
    local s = p.guild or fresh(p, json)
    local g = locate(s.directory, "id", req.guildUid)
    if not g then return nil, "GUILD_NOT_EXIST" end
    return {info=info(p, s, g, ctx.now)}
  end
  local function search(req, ctx, pending)
    local s, rows = p.guild or fresh(p, json), {}
    local offset, name = req.offset or 0, req.name or ""
    local min, max = req.MinMemberCnt or 0, req.MaxMemberCnt or 0
    local policy, condition, rank = req.policy or 0, req.joinCondition or 0, req.guildWarRankOpt or 0
    if not int(offset) or not clean(name, 64) or not int(min) or not int(max)
        or not int(condition, 0, 2) or not int(rank, 0, 5) then return nil, "INVALID_GUILD" end
    for _, g in ipairs(s.directory) do
      if (not pending or s.pending[tostring(g.id)]) and g.name:find(name, 1, true)
          and #g.members >= min and (max == 0 or #g.members <= max)
          and (policy == 0 or policy == g.policy) and rank == 0
          and (condition == 0 or (condition == 1 and g.limit == -1) or (condition == 2 and g.limit >= 0)) then
        if offset > 0 then offset = offset-1
        elseif not pending and #rows == 20 then return {infos=rows, hasMore=true}
        else append(rows, info(p, s, g, ctx.now)) end
      end
    end
    if pending then return {guildInfos=rows} end
    return {infos=rows, hasMore=false}
  end
  local function localNotice()
    if FloatTipsUtil then FloatTipsUtil.ShowWarnTips("单机模拟 · 队友均为本地 NPC，不连接其他玩家") end
  end
  replies.GetRecommendGuildReq = function(req, ctx)
    return {infos=search({}, ctx).infos}, nil, req.firstRecommend and localNotice or nil
  end
  replies.SearchGuildByNameReq = search
  replies.SearchGuildByConditionsReq = search
  replies.GetAppliedGuildsReq = function(_, ctx) return search({}, ctx, true) end

  local other, messages = replies.GetOtherDetailInfoReq, replies.SyncMessageReq
  replies.GetOtherDetailInfoReq = function(req, ctx)
    local g = current(p)
    local row = g and locate(g.members, "uin", req.targetUin)
    if not row or row.uin == p.actor.uin then
      if other then return other(req, ctx) end
      return nil, "GUILD_NOT_MEMBER"
    end
    local data = person(p, row, g, ctx.now)
    return {info={uin=row.uin, level=data.level, name=data.name, faceId=data.faceId,
      lastLoginStamp=row.stamp, guildUid=g.id, guildName=g.name, isOnline=false,
      actorHead={fashionId=data.faceId}}, guildName=g.name, inGuild=true, hideResource=true,
      relationState=0, remark="", displayCards={}, resources={}, city="本地模拟"}
  end
  replies.SyncMessageReq = function(req, ctx)
    if req.sessionType == 2 and current(p) then
      return {sessionType=2, syncKey=0, hasMore=false, msgList={}, senderInfos={}, uin2FlushMsgTime={}}, nil, localNotice
    end
    if messages then return messages(req, ctx) end
    -- Opening the notice editor calls ChatMgr.SyncAllMessage, even when only
    -- the guild tab is visible. There is no offline world or private feed.
    if int(req.sessionType, 1, 3) then
      return {sessionType=req.sessionType, syncKey=0, hasMore=false, msgList={}, senderInfos={}, uin2FlushMsgTime={}}
    end
    return nil, "GUILD_LOCAL_ONLY"
  end
  replies.GetChatStateReq = replies.GetChatStateReq or function()
    return {mute=false, muteChannels={}, muteReason=0, durationInSec=0}
  end
  replies.GetEmojiReq = replies.GetEmojiReq or function() return {latestEmojiLst={}} end
end

local function schedule(now)
  local rows = TableData.GetTable("BaseGuildWar")
  local latest, first, last
  for _, row in pairs(rows) do
    if not first or row.notice_begin < first.notice_begin then first = row end
    if not last or row.challenge_end > last.challenge_end then last = row end
  end
  local shift, cycle = 0, 0
  if first and Guild.repeatSeasons then
    local start = Guild.replayFrom or last.challenge_end+1
    if now >= start then
      local span = last.challenge_end+1-first.notice_begin
      cycle = (now-start)//span + 1
      shift = start-first.notice_begin + (cycle-1)*span
      now = now-shift
    end
  end
  for _, row in pairs(rows) do
    if now >= row.notice_begin and (not latest or row.notice_begin > latest.notice_begin) then latest = row end
  end
  local row = latest or first
  if not row then return {seasonId=0, phase=0, state=0, startStamp=0, endStamp=0} end
  local r = {seasonId=row.id, phase=row.phase, state=5, startStamp=row.challenge_end+1, endStamp=0}
  if not latest then
    r.state, r.startStamp, r.endStamp = 0, 0, row.notice_begin
  elseif now <= row.notice_end then
    r.state, r.startStamp, r.endStamp = 1, row.notice_begin, row.notice_end+1
  elseif now >= row.challenge_begin and now <= row.challenge_end then
    r.state, r.startStamp, r.endStamp = 2, row.challenge_begin, row.challenge_end+1
  end
  if cycle > 0 then
    r.seasonId = row.id + cycle*1000
    r.startStamp = r.startStamp+shift
    if r.endStamp > 0 then r.endStamp = r.endStamp+shift end
    row = setmetatable({challenge_begin=row.challenge_begin+shift}, {__index=row})
  end
  return r, row
end

local function registration(write, json)
  return function(name, rank, act, after, project)
    write(name, function(p, req, _, allocate, now)
      if p.actor.level < minimum() then return nil, "GUILD_LOCKED" end
      if p.clock and now < p.clock.seen then return nil, "GUILD_CLOCK" end
      p.guild = p.guild or fresh(p, json)
      local g, me = current(p)
      if rank == 0 then
        if g then return nil, "GUILD_HAS_IN" end
        if now < (p.guild.joinAfter or 0) and name ~= "CancelJoinGuildReq" then return nil, "GUILD_JOIN_CD" end
      elseif not me then return nil, "GUILD_NOT_IN"
      elseif me.role > rank then return nil, "GUILD_NO_PERMISSION" end
      return act(p, req, p.guild, g, me, now, allocate)
    end, after, project)
  end
end

local function bindManagement(replies, p, register, json, shared)
  local function changeName(draft, req, s, g, me, now, allocate)
    local name = companyName(req.name)
    if not name then return nil, "INVALID_GUILD" end
    if locate(s.directory, "name", name) then return nil, "GUILD_NAME_OCCUPIED" end
    local price = config("BaseFixed", g and 70010311 or 70010301).array_value
    local paid, reason = exchange(draft, shared, allocate, now, {price}, false)
    if not paid then return nil, reason end
    if g then
      g.name = name
      return {}
    end
    g = guildRow(s.nextId, name, now, minimum(), 70070001, json)
    s.nextId, s.created = s.nextId+1, true
    append(s.directory, g)
    join(draft, g, LEADER, now)
    applications(g, now, shared.clock:nextBoundary("day", now))
    local msg = full(draft, now)
    return {info=msg.info, members=msg.members, serviceId=msg.serviceId}
  end
  register("CreateGuildReq", 0, changeName, sync)
  register("ChangeGuildNameReq", VICE, changeName, sync)

  local function apply(draft, req, s, _, _, now)
    local g = locate(s.directory, "id", req.guildUid)
    if not g then return nil, "GUILD_NOT_EXIST" end
    local key = tostring(g.id)
    if s.pending[key] or g.limit == -2 or draft.actor.level < g.limit then return nil, "GUILD_REJECT_JOIN" end
    if #g.members >= capacity(g) then return nil, "GUILD_MEMBER_MAX" end
    s.applied = true
    if g.limit == -1 then join(draft, g, MEMBER, now)
    else s.pending[key] = shared.clock:nextBoundary("day", now) end
    return {info=info(draft, s, g, now), hasIn=g.limit == -1}
  end
  register("ApplyJoinGuildReq", 0, apply, sync)
  register("QuickJoinGuildReq", 0, function(draft, _, s, _, _, now)
    for _, g in ipairs(s.directory) do
      if g.limit == -1 and #g.members < capacity(g) then
        s.applied = true
        join(draft, g, MEMBER, now)
        return {}
      end
    end
    return nil, "GUILD_REJECT_JOIN"
  end, sync)
  register("CancelJoinGuildReq", 0, function(_, req, s)
    local key = tostring(req.guildUid)
    if not int(req.guildUid, 1) or not s.pending[key] then return nil, "GUILD_APPLICANT_NOT_EXIST" end
    s.pending[key] = nil
    return {}
  end)
  register("SetGuildLevelLimitReq", VICE, function(_, req, _, g, _, now)
    local value = req.levelLimit
    if value ~= -1 and value ~= -2 and not int(value, minimum(), fixed(70010314)) then
      return nil, "INVALID_GUILD"
    end
    local old = g.limit
    g.limit = value
    if old < 0 or value < 0 then applications(g, now, shared.clock:nextBoundary("day", now)) end
    return {}
  end, sync)
  register("SetGuildPolicyReq", VICE, function(_, req, _, g)
    if req.policy ~= 0 and not config("BaseGuildPolicy", req.policy) then return nil, "INVALID_GUILD" end
    g.policy = req.policy
    return {}
  end, sync)
  register("SetGuildTargetReq", VICE, function(_, req, _, g)
    local ids = unique(req.targetIdxes, 3, {[1]=true,[2]=true,[3]=true}, json)
    if not ids then return nil, "INVALID_GUILD" end
    g.targets = ids
    return {}
  end)
  register("ChangeGuildIconReq", VICE, function(_, req, _, g)
    local icon = config("BaseGuildHeadIcon", req.iconId)
    if not icon or icon.unlock_tag then return nil, "GUILD_NO_PERMISSION" end
    g.icon = req.iconId
    return {}
  end, sync)
  register("ChangeGuildNoticeReq", VICE, function(_, req, _, g)
    if not clean(req.notice, 90) then return nil, "INVALID_GUILD" end
    g.notice = req.notice
    return {notice=g.notice}
  end, sync)
  register("ProcessGuildJoinApplyReq", VICE, function(_, req, _, g, _, now)
    if not int(req.applicantUin) or type(req.agree) ~= "boolean" or g.vote then return nil, "INVALID_GUILD" end
    local changed = false
    for i = #g.applicants, 1, -1 do
      local row = g.applicants[i]
      if req.applicantUin == 0 or row.uin == req.applicantUin then
        if req.agree then
          if #g.members >= capacity(g) then return nil, "GUILD_MEMBER_MAX" end
          row.stamp = now
          append(g.members, row)
        end
        table.remove(g.applicants, i)
        changed = true
      end
    end
    if not changed then return nil, "GUILD_APPLICANT_NOT_EXIST" end
    return {}
  end, sync)
  local function command(name, maxRole, action)
    register(name, maxRole, function(_, req, _, g, me, now)
      local target, idx = locate(g.members, "uin", req.targetUin)
      if g.vote or not target or target.role <= me.role then return nil, "GUILD_NO_PERMISSION" end
      return action(req, g, target, me, idx, now)
    end, sync)
  end
  command("OperateGuildViceLeaderReq", LEADER, function(req, g, target)
    if type(req.promote) ~= "boolean" or req.promote == (target.role == VICE) then return nil, "INVALID_GUILD" end
    if req.promote and locate(g.members, "role", VICE) then return nil, "GUILD_VICE_LEADER_MAX" end
    target.role = req.promote and VICE or MEMBER
    return {}
  end)
  command("TransferGuildLeaderReq", LEADER, function(_, _, target, me, _, now)
    me.role, target.role, target.stamp = MEMBER, LEADER, now
    return {}
  end)
  command("KickOutGuildMemberReq", VICE, function(_, g, _, _, idx, now)
    if schedule(now).state == 2 then return nil, "GUILD_WAR_LOCKED" end
    table.remove(g.members, idx)
    return {}
  end)
  register("StartImpeachGuildLeaderReq", MEMBER, function(_, _, _, g, me, now)
    local leader = locate(g.members, "role", LEADER)
    if g.vote or me == leader or now - leader.stamp <= fixed(70010309) then return nil, "GUILD_NO_PERMISSION" end
    g.vote = {initiator=me.uin, myVote=#g.members == 2 and 1 or 0, start=now,
      finish=shared.clock:nextBoundary("day", now)}
    return {impeachInfo=voteInfo(g, now)}
  end, sync)
  register("VoteImpeachGuildLeaderReq", MEMBER, function(_, req, _, g, me, now)
    if not g.vote or g.vote.myVote ~= 0 or me.role == LEADER or type(req.approve) ~= "boolean"
        or now >= g.vote.finish then return nil, "GUILD_NO_PERMISSION" end
    g.vote.myVote = req.approve and 1 or 2
    return {impeachInfo=voteInfo(g, now)}
  end, sync)
  local function leave(_, _, s, g, me, now)
    if g.vote then return nil, "GUILD_NO_PERMISSION" end
    if schedule(now).state == 2 then return nil, "GUILD_WAR_LOCKED" end
    if me.role == LEADER then
      local _, index = locate(s.directory, "id", s.current)
      table.remove(s.directory, index)
    else
      local _, index = locate(g.members, "uin", me.uin)
      table.remove(g.members, index)
      if Guild.useExitCooldown then s.joinAfter = now + fixed(70010303) end
    end
    s.current, s.activeBattle, s.formation = 0, nil, nil
    if s.war and s.war.guildUid then s.war = nil end
    return {}
  end
  register("DismissGuildReq", LEADER, leave, sync)
  register("ExitGuildReq", MEMBER, function(draft, req, s, g, me, now)
    if me.role == LEADER then return nil, "GUILD_NO_PERMISSION" end
    return leave(draft, req, s, g, me, now)
  end, sync)

  replies.GetGuildOperateStateReq = function()
    return {createdGuild=p.guild and p.guild.created or false, appliedGuild=p.guild and p.guild.applied or false}
  end
  replies.GetActorSignInReq = function(_, ctx)
    return sign(p, math.max(shared.clock:key("day", ctx.now), p.clock and p.clock.day or 0))
  end
  register("ActorSignInReq", MEMBER, function(draft, _, s, _, _, now, allocate)
    local day = shared.clock:key("day", now)
    if s.day and day <= s.day then return nil, "GUILD_SIGNED" end
    local row = config("BaseActivitySignIn", 70060101)
    local reward = row and row.index == 1 and row.reward[s.signs % 7+1]
    if not reward then return nil, "INVALID_ITEM" end
    local list, why = exchange(draft, shared, allocate, now, {reward}, true)
    if not list then return nil, why end
    s.day, s.signs = day, s.signs+1
    local result = sign(draft, day)
    result.reward = list[1]
    return result
  end)
end

-- Campaign state is created lazily on the first successful action of a season.
-- Querying a calendar, formation or scoreboard never starts a battle.
local function season(p, now, shared, json)
  local event, cfg = schedule(math.max(now, p.clock and p.clock.seen or 0))
  local g = current(p)
  if not cfg or not g then return event, cfg end
  local w = p.guild.war
  if not w or w.id ~= event.seasonId then
    w = {id=event.seasonId, count=0, score=0, last=0, day=0, daily=0, levels={}, claims={},
      teams=json.array(), assists=json.array(), spent=json.array(), records=json.array(), bosses={},
      borrowed=json.array(), extra=json.array()}
    for i = 1, 4 do append(w.teams, {teamId=i, used=i==1, skillIds=json.array()}) end
  end
  return event, cfg, w, shared.clock:key("day", now)
end

local function dayState(w, day)
  if day > w.day then return 0, {} end
  return w.daily, w.spent
end

local function taskList(p, cfg, w)
  local tasks, ids = {}, {}
  for _, id in ipairs(cfg.task_id) do
    local spec = config("BaseTask", id)
    if spec and (spec.task_condition == 262 or spec.task_condition == 263) then
      local value = spec.task_condition == 262 and (w.normal or w.count) or w.score
      local state = w.claims[tostring(id)] and 2 or (value >= spec.task_parameter[1] and 1 or 0)
      local uid = w.id * 100000000 + id
      append(tasks, {uin=p.actor.uin, uid=uid, taskId=id, value=value, state=state, startStamp=cfg.challenge_begin})
      append(ids, uid)
    end
  end
  return tasks, ids
end

local function progress(p, cfg, w)
  local out = {guildUid=p.guild.current, seasonId=w.id, score=w.score, round=#cfg.chapter_id, allBoss={}}
  for i, first in ipairs(config("BaseChapter", cfg.chapter_id[1]).stages) do
    local b = w.bosses[tostring(i)]
    local round = b and b.round or 1
    local chapter = config("BaseChapter", cfg.chapter_id[round])
    local stage = chapter and chapter.stages[i] or first
    out.round = math.min(out.round, round)
    append(out.allBoss, {index=i, round=round, stageId=stage, locked=b and b.cleared or false,
      leftHpPercent=b and b.percent or 100, bossStates=b and b.states or {}})
  end
  return out
end

local function assistMap(ids)
  local map = {}
  for _, id in ipairs(ids) do map[id] = 0 end
  return {assistCardId2Count=map}
end

local function bindWar(replies, p, register, json, shared)
  local function view(ctx)
    return season(p, ctx.now, shared, json)
  end
  replies.GetGuildWarScheduleReq = function(_, ctx)
    local event, cfg = view(ctx)
    local function notice()
      if FloatTipsUtil then FloatTipsUtil.ShowWarnTips("本地会战复现 · 第" .. event.phase .. "期 · 仅统计本机成绩") end
    end
    return {schedule=event, inGuild=current(p) ~= nil}, nil, cfg and event.seasonId ~= cfg.id and notice or nil
  end
  replies.GetGuildWarAllInfoReq = function(_, ctx)
    local event, cfg, w, day = view(ctx)
    if not w then return {schedule=event, inGuild=false, tasks={}} end
    local tasks, ids = taskList(p, cfg, w)
    local count, used = dayState(w, day)
    local actor = assistMap(w.assists)
    actor.uin, actor.seasonId, actor.skillTeams = p.actor.uin, w.id, w.teams
    actor.taskUid, actor.skill2Level, actor.fightCount = ids, {}, count
    actor.dailyResetStamp, actor.lastFightStamp = shared.clock:dayStartForKey(day), w.last
    actor.usedSelfCardIds, actor.usedAssistCardIds = used, day == w.day and w.borrowed or {}
    for _, id in ipairs(cfg.skill_id) do actor.skill2Level[id] = w.levels[tostring(id)] or 1 end
    return {inGuild=true, schedule=event, tasks=tasks, actorGuildWar=actor, progress=progress(p, cfg, w)}
  end
  replies.GetGuildWarRankReq = function(_, ctx)
    local _, cfg, w = view(ctx)
    local result = {rank=0, rankRatio=0, guildList={}, memberList={}}
    if not w then return result end
    local g = current(p)
    local mine = {guildUid=g.id, name=g.name, iconId=g.icon, level=g.level or 1, memberCount=#g.members,
      score=w.score, rank=0, actCount=0, round=progress(p, cfg, w).round}
    result.mineGuild = mine
    if w.count > 0 and w.guildUid == g.id then
      mine.rank, mine.actCount, result.rank, result.rankRatio = 1, 1, 1, 10000
      result.guildList[1] = mine
      result.memberList[1] = {uin=p.actor.uin, level=p.actor.level, name=p.actor.name,
        actorHead=p.actor.actorHead, rank=1, score=w.score}
    end
    return result
  end
  replies.GetGuildWarRankExtReq = replies.GetGuildWarRankReq
  replies.GetGuildWarBattleRecordReq = function(_, ctx)
    local _, _, w = view(ctx)
    if not w then return nil, "GUILD_NOT_IN" end
    return {records=w.records}
  end
  replies.GetGuildWarInBattleCountReq = function()
    return {index2BattleCnt={}}
  end
  replies.GetGuildWarCompensateFormationReq = function(_, ctx)
    local event, _, w, day = view(ctx)
    return {formations=w and event.state == 2 and day == w.day and w.extra or {}}
  end
  replies.GetGuildWarRecommendFormationReq = function(req, ctx)
    local _, cfg, w = view(ctx)
    if not w then return nil, "GUILD_NOT_IN" end
    local formations, replays = {}, p.guild.replays or {}
    for _, record in ipairs(w.records) do
      local replay = replays[tostring(record.battleUid)]
      if replay and req.stageId == record.stageId then
        local cards = {}
        for _, unit in ipairs(replay.init.actorLeft.unitList) do
          append(cards, {cardUid=unit.uid, uin=unit.uin, cardId=unit.id, level=unit.level, grade=unit.grade,
            quality=unit.quality, fashionId=unit.fashionId, position=unit.pos})
        end
        append(formations, {stageId=record.stageId, fighterUin=p.actor.uin, fighterName=p.actor.name,
          damageHp=record.damageHp, battleUid=record.battleUid, version=1, cardInfos=cards,
          skillLevels=replay.init.guildWarData.guildWarSkills, battleTime=(replay.data.totalFrame+29)//30})
      end
    end
    if #formations == 0 and not locate(progress(p, cfg, w).allBoss, "stageId", req.stageId) then
      return nil, "INVALID_GUILD"
    end
    return {formations=formations}
  end

  local function mutate(name, fn, project)
    register(name, MEMBER, function(draft, req, s, _, _, now, allocate)
      local event, cfg, w = season(draft, now, shared, json)
      if not w or (event.state ~= 1 and event.state ~= 2) then return nil, "GUILD_WAR_CLOSED" end
      s.war = w
      return fn(draft, req, w, cfg, event, now, allocate)
    end, nil, project)
  end
  mutate("SetGuildWarAssistCardReq", function(draft, req, w)
    local ids = unique(req.cardIds, fixed(70011407), byCard(draft), json)
    if not ids then return nil, "INVALID_MEMBER" end
    w.assists = ids
    return {ids=ids}
  end, function(result) return assistMap(result.ids) end)
  mutate("SetGuildWarSkillTeamReq", function(_, req, w, cfg)
    local team = req.team
    if type(team) ~= "table" or not int(team.teamId, 1, 4) or type(team.used) ~= "boolean" then
      return nil, "INVALID_TEAM"
    end
    local skills = unique(team.skillIds, 3, set(cfg.skill_id), json)
    if not skills then return nil, "INVALID_TEAM" end
    local target = w.teams[team.teamId]
    target.skillIds = skills
    if team.used then
      for _, row in ipairs(w.teams) do row.used = row == target end
    end
    return {skillTeams=w.teams}
  end)
  mutate("LevelupGuildWarSkillReq", function(draft, req, w, cfg, _, now, allocate)
    local id = req.skillId
    if not set(cfg.skill_id)[id] then return nil, "INVALID_GUILD" end
    local level = (w.levels[tostring(id)] or 1) + 1
    local skill = config("BaseSkillLevelUp", id*1000 + level)
    if not skill then return nil, "INVALID_GUILD" end
    local paid, reason = exchange(draft, shared, allocate, now, skill.cost, false)
    if not paid then return nil, reason end
    w.levels[tostring(id)] = level
    return {skillId=id, level=level}
  end)
  mutate("RewardGuildWarTaskReq", function(draft, req, w, cfg, event, now, allocate)
    local task = locate(taskList(draft, cfg, w), "uid", req.taskUid)
    if event.state ~= 2 or not task or task.state ~= 1 or w.guildUid ~= draft.guild.current then
      return nil, "GUILD_TASK_UNAVAILABLE"
    end
    local grants, reason = exchange(draft, shared, allocate, now, config("BaseTask", task.taskId).reward, true)
    if not grants then return nil, reason end
    local goods = json.array()
    for _, item in ipairs(grants) do append(goods, {item=item, changeItem=json.array(), isNew=false}) end
    w.claims[tostring(task.taskId)], task.state = true, 2
    return {task=task, goods=goods}
  end)
end

local function practiceStage(id)
  local stage = config("BaseStage", id)
  if not stage then return end
  for scene in config("BaseFixed", 70010317).array_value:gmatch("%d+") do
    if tonumber(scene) == stage.chapter_type and set(config("BaseChapter", stage.chapter_id).stages)[id] then
      return stage
    end
  end
end

local function bindPractice(replies, p)
  local function record(id)
    if not current(p) or not practiceStage(id) then return end
    local best = p.guild.practice[tostring(id)]
    if best and best.guildUid == p.guild.current then return best end
  end
  replies.GetGuildPracticeRankReq = function(req)
    if not current(p) or not practiceStage(req.stageId) then return nil, "INVALID_GUILD" end
    local best = record(req.stageId)
    local rows = {}
    if best then
      rows[1] = {uin=p.actor.uin, name=p.actor.name, actorHead=p.actor.actorHead, faceId=p.actor.faceId,
        totalDamage=best.totalDamage, rank=1, stamp=best.stamp}
    end
    return {stageId=req.stageId, rankDataLst=rows}
  end
  replies.GetGuildPracticeRecordReq = function(req)
    local best = record(req.stageId)
    if not best or req.targetUin ~= p.actor.uin then return nil, "GUILD_NO_RECORD" end
    local r = {uin=p.actor.uin, guildUid=best.guildUid, stageId=req.stageId, stamp=best.stamp,
      totalDamage=best.totalDamage, leaderCardId=best.leaderCardId, pos2CardInfos={}, cardUid2Damages={}}
    for _, row in ipairs(best.units) do
      r.pos2CardInfos[row.pos] = row.card
      r.cardUid2Damages[row.card.cardUid] = row.damage
    end
    return {record=r}
  end
  -- SaveGuildPracticeRecordReq is a server-only contract. No request may
  -- submit its own damage, score, task state, battle records or item grants.
end

-- NPC partners lend unupgraded copies of the slot's roster. The UID space is
-- private to guild formations. No extra card is inserted into profile.cards.
function Guild.roster(p)
  local g = current(p)
  local roster, loans = {actor=p.actor, cards={}}, {}
  for i, card in ipairs(p.cards) do roster.cards[i]=card end
  if not g then return roster, loans end
  local cap = fixed(70011407)
  for _, member in ipairs(g.members) do
    if member.uin ~= p.actor.uin then
      for i = 1, cap do
        local index = #loans+1
        local own = p.cards[index]
        if not own then break end
        local uid = 1000000000000+member.uin*100+i
        if not locate(p.cards,"cardUid",uid) then
          local card = config("BaseCard",own.cardId)
          if card and card.fashion_id then
            local row = {uin=member.uin, cardUid=uid, cardId=own.cardId, level=1,
              quality=0, grade=0, exp=0, fashionId=card.fashion_id}
            append(roster.cards,row)
            append(loans,row)
          end
        end
      end
    end
  end
  return roster, loans
end

function Guild.loanProfile(row)
  return {actor={uin=row.uin, createStamp=0, activeHandBookGrowId=0, attrItemIds={}},
    cards={row}, badges={}}
end

local function bindFormation(replies, p, write, json, shared)
  local get, exit, save = replies.GetStagePrepareInfoReq, replies.ExitStagePrepareReq, replies.SaveStagePrepareInfoReq
  if not (get and exit and save and shared.teams) then return end
  local common = ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON
  local other = replies.GetOtherCardInfoReq
  replies.GetOtherCardInfoReq = function(req, ctx)
    local _, loans = Guild.roster(p)
    local row = locate(loans,"cardUid",req.cardUid)
    if row and row.uin == req.targetUin then
      return {cardInfo=shared.card(Guild.loanProfile(row),row.cardId),badgeInfos={},allSealIds={},
        sealBigAttrs={},handBookGrowId=0,attrItemIds={}}
    end
    if other then return other(req,ctx) end
    return nil, "INVALID_MEMBER"
  end
  local function handles(scene) return scene == 32 or int(scene, 51, 56) end
  local function prepare(draft, req, now)
    if not current(draft) then return nil, "GUILD_NOT_IN" end
    local war = req.sceneType == 32
    local stage = war and config("BaseStage", req.stageId) or practiceStage(req.stageId)
    if req.prepareStoreSceneType ~= (war and 32 or common) or not stage or not stage.map_id
        or stage.chapter_type ~= req.sceneType then return nil, "INVALID_FORMATION" end
    local data = {map=stage.map_id, guild=draft.guild.current, scene=req.sceneType, stage=req.stageId,
      simulate=req.simulate == true}
    if war then
      local event, cfg, w, day = season(draft, now, shared, json)
      if event.state ~= 2 or not w then return nil, "GUILD_WAR_CLOSED" end
      local boss = locate(progress(draft, cfg, w).allBoss, "stageId", req.stageId)
      if not boss or boss.locked then return nil, "INVALID_FORMATION" end
      if (req.guildWarCompensateUid or 0) ~= 0 then
        local bonus = day == w.day and locate(w.extra or {}, "compensateUid",req.guildWarCompensateUid)
        if not bonus then return nil,"INVALID_FORMATION" end
        data.bonus, data.day = bonus, day
      elseif not req.simulate and dayState(w, day) >= fixed(70011405) then return nil, "GUILD_WAR_LIMIT" end
      data.index, data.season = boss.index, event.seasonId
    end
    return data
  end
  replies.GetStagePrepareInfoReq = function(req, ctx)
    local session = ctx.session
    if not handles(req.sceneType) then
      if session then session.guildPrepare = nil end
      return get(req, ctx)
    end
    if not session then return nil, "SESSION_CLOSED" end
    session.prepareMap, session.guildPrepare = nil, nil
    local data, code = prepare(p, req, ctx.now)
    if not data then return nil, code end
    session.guildPrepare = data
    local saved = p.commonFormation
    if data.index then saved = p.guild.formation else session.prepareMap = data.map end
    local result = {guildWarAssistCardInfos={}, guildWarCompensateUid=0, guildWarCompensateTime=0}
    if data.index then
      local _, loans = Guild.roster(p)
      result.guildWarAssistCardInfos = loans
      if data.bonus then
        local b = data.bonus
        result.guildWarCompensateUid, result.guildWarCompensateTime = b.compensateUid,b.compensateTime
        saved = {cardUid2Pos={},leaderCardId=b.leaderCardId,burstOrderSetting=b.burstOrderSetting}
        for _, row in ipairs(b.cardInfos) do saved.cardUid2Pos[tostring(row.cardUid)]=row.position end
      end
    end
    if saved then
      local form = {uin=p.actor.uin, sceneType=req.sceneType, stageId=req.stageId, cardUid2Pos={}, buildUid2Pos={},
        leaderCardId=saved.leaderCardId, burstOrderSetting=saved.burstOrderSetting}
      for uid, pos in pairs(saved.cardUid2Pos) do form.cardUid2Pos[tonumber(uid)] = pos end
      result.info = form
    end
    return result
  end
  write("SaveStagePrepareInfoReq", function(draft, req, session, _, now)
    local data = session.guildPrepare
    if not data or not draft.guild or draft.guild.current ~= data.guild then return nil, "INVALID_FORMATION" end
    if not data.index then
      return shared.teams.formation(draft, req, session, json)
    end
    local event = schedule(now)
    if req.prepareStoreSceneType ~= 32 or event.state ~= 2 or event.seasonId ~= data.season then
      return nil, "INVALID_FORMATION"
    end
    local temporary = Guild.roster(draft)
    local input = {}
    for k, value in pairs(req) do input[k] = value end
    input.prepareStoreSceneType = common
    local ok, reason = shared.teams.formation(temporary, input, {prepareMap=data.map}, json)
    if not ok then return nil, reason end
    draft.guild.formation = temporary.commonFormation
    return {}
  end)
  local store = replies.SaveStagePrepareInfoReq
  replies.SaveStagePrepareInfoReq = function(req, ctx)
    if ctx.session and ctx.session.guildPrepare then return store(req, ctx) end
    return save(req, ctx)
  end
  replies.ExitStagePrepareReq = function(req, ctx)
    if not handles(req.sceneType) then return exit(req, ctx) end
    local data = ctx.session and ctx.session.guildPrepare
    if not data or data.scene ~= req.sceneType or data.guild ~= Guild.identity(p)
        or (data.index and req.guildWarBossIndex ~= data.index) then return nil, "INVALID_FORMATION" end
    ctx.session.prepareMap, ctx.session.guildPrepare = nil, nil
    return {}
  end
end

-- Internal T08 integration only. 'battle' must come from the trusted resolver
-- in its settlement transaction, never from a client packet. The caller owns
-- battle identity, replay bytes, simulated runs and abort reconciliation.
function Guild.recordBattle(p, battle, now, shared, json)
  local g = current(p)
  if not g or battle.guildUid ~= g.id or not int(battle.battleUid, 1) or battle.abort or battle.simulate
      or (p.clock and now < p.clock.seen) then return nil, "INVALID_GUILD" end
  local s = p.guild
  if practiceStage(battle.stageId) then
    local total, used, occupied, units = 0, {}, {}, json.array()
    for _, unit in ipairs(battle.units or {}) do
      local card = locate(p.cards, "cardUid", unit.cardUid)
      if not card or used[card.cardId] or not int(unit.pos, 1) or occupied[unit.pos]
          or not int(unit.damage, 0, MAX_INT-total) then return nil, "INVALID_FORMATION" end
      used[card.cardId], occupied[unit.pos], total = true, true, total+unit.damage
      append(units, {pos=unit.pos, damage=unit.damage, card={uin=p.actor.uin, cardUid=card.cardUid,
        cardId=card.cardId, level=card.level, grade=card.grade, quality=card.quality,
        fashionId=card.fashionId or config("BaseCard", card.cardId).fashion_id}})
    end
    if #units == 0 or (battle.leaderCardId ~= 0 and not used[battle.leaderCardId]) then
      return nil, "INVALID_FORMATION"
    end
    local key = tostring(battle.stageId)
    local old = s.practice[key]
    if not old or old.guildUid ~= g.id or old.totalDamage < total then
      s.practice[key] = {guildUid=g.id, stamp=now, leaderCardId=battle.leaderCardId, units=units, totalDamage=total}
    end
    return {totalDamage=total, historyDamageMax=s.practice[key].totalDamage}
  end
  local event, cfg, w, day = season(p, now, shared, json)
  if event.state ~= 2 or not w or w.id ~= battle.seasonId or (w.guildUid and w.guildUid ~= g.id)
      or locate(w.records, "battleUid", battle.battleUid) then return nil, "INVALID_GUILD" end
  local boss = locate(progress(p, cfg, w).allBoss, "stageId", battle.stageId)
  local n, spent = dayState(w, day)
  local ids = unique(battle.cardIds, 32, byCard(p), json)
  if not ids or #ids == 0 or not boss or boss.locked then return nil, "INVALID_FORMATION" end
  local bonusIndex
  if (battle.usedBonus or 0) ~= 0 then
    local _, index = locate(w.extra or {}, "compensateUid",battle.usedBonus)
    if not index or day~=w.day then return nil, "INVALID_FORMATION" end
    bonusIndex=index
  else
    if n>=fixed(70011405) then return nil, "GUILD_WAR_LIMIT" end
    local used, borrowed = set(spent), set(day==w.day and w.borrowed or {})
    for _, id in ipairs(ids) do if used[id] then return nil, "INVALID_FORMATION" end end
    for _, id in ipairs(battle.borrowed or {}) do if borrowed[id] then return nil, "INVALID_FORMATION" end end
  end
  local ratio = config("BaseStage", battle.stageId).boss_score_ratio
  if not int(ratio, 1) or not int(battle.damageHp, 0, math.maxinteger // ratio) then return nil, "INVALID_GUILD" end
  local points = battle.damageHp * ratio // 10000
  if points > MAX_INT-w.score then return nil, "INVALID_GUILD" end
  local states, hp, maximum = json.array(), 0, 0
  for _, row in ipairs(battle.bossStates or {}) do
    if not int(row.maxHp, 1, math.maxinteger // 100 - maximum) or not int(row.hp, 0, row.maxHp) then
      return nil, "INVALID_GUILD"
    end
    hp, maximum = hp+row.hp, maximum+row.maxHp
    append(states, {uid=row.uid,id=row.id,position=row.position,hp=row.hp,maxHp=row.maxHp})
  end
  if maximum == 0 then return nil, "INVALID_GUILD" end
  local nextBoss = {round=boss.round, percent=hp*100//maximum, states=states}
  if hp == 0 then
    if boss.round < #cfg.chapter_id then
      nextBoss = {round=boss.round+1, percent=100, states=json.array()}
    else nextBoss.cleared = true end
  end
  w.bosses[tostring(boss.index)] = nextBoss
  if day > w.day then w.spent, w.borrowed, w.extra = json.array(),json.array(),json.array() end
  if bonusIndex then
    table.remove(w.extra,bonusIndex)
  else
    n=n+1
    w.normal=(w.normal or w.count)+1
    for _, id in ipairs(ids) do append(w.spent, id) end
    for _, id in ipairs(battle.borrowed or {}) do append(w.borrowed, id) end
  end
  w.guildUid, w.day, w.daily, w.count, w.score, w.last = g.id, day, n, w.count+1, w.score+points, now
  local result = {stageId=battle.stageId, round=boss.round, damageHp=battle.damageHp, battleUid=battle.battleUid,
    stamp=now, version=1}
  append(w.records, result)
  if hp==0 and not bonusIndex and battle.bonus then
    append(w.extra,battle.bonus)
    result={extraTime=battle.bonus.compensateTime}
  end
  s.war = w
  return result
end

local function validWar(w, p, json)
  if not json.isObject(w) or not int(w.id, 1) or not int(w.count) or not int(w.score, 0, MAX_INT)
      or not int(w.day) or not int(w.daily, 0, w.count) or not int(w.last)
      or not json.isObject(w.levels) or not json.isObject(w.claims) or not json.isObject(w.bosses)
      or not json.isArray(w.records) or #w.records ~= w.count
      or not json.isArray(w.teams) or #w.teams ~= 4 then return false end
  local cards = byCard(p)
  if w.normal and not int(w.normal,0,w.count) then return false end
  if w.extra ~= nil and not json.isArray(w.extra) then return false end
  for _, b in ipairs(w.extra or {}) do
    if not json.isObject(b) or not int(b.compensateUid,1) or not int(b.compensateTime,1)
        or not json.isArray(b.cardInfos) or #b.cardInfos==0 or b.uin~=p.actor.uin then return false end
    for _, c in ipairs(b.cardInfos) do
      if not json.isObject(c) or not int(c.cardUid,1) or not int(c.position,1)
          or not cards[c.cardId] then return false end
    end
  end
  for _, ids in ipairs({w.assists or false, w.spent or false,w.borrowed or json.array()}) do
    if not json.isArray(ids) or not unique(ids, 128, cards, json) then return false end
  end
  local selected = 0
  for i, team in ipairs(w.teams) do
    if not json.isObject(team) or team.teamId ~= i or type(team.used) ~= "boolean"
        or not json.isArray(team.skillIds) or #team.skillIds > 3 then return false end
    if team.used then selected = selected + 1 end
    local seen = {}
    for _, id in ipairs(team.skillIds) do
      if not int(id, 1) or seen[id] then return false end
      seen[id] = true
    end
  end
  if selected ~= 1 then return false end
  for key, level in pairs(w.levels) do
    if not int(tonumber(key), 1) or not int(level, 1) then return false end
  end
  for key, claimed in pairs(w.claims) do if not int(tonumber(key), 1) or claimed ~= true then return false end end
  for key, b in pairs(w.bosses) do
    if not int(tonumber(key), 1, 5) or not json.isObject(b) or not int(b.round, 1)
        or not int(b.percent, 0, 100) or not json.isArray(b.states) then return false end
    for _, state in ipairs(b.states) do
      if not json.isObject(state) or not int(state.maxHp, 1) or not int(state.hp, 0, state.maxHp) then return false end
    end
  end
  local seen = {}
  for _, row in ipairs(w.records) do
    if not json.isObject(row) or not int(row.stageId, 1) or not int(row.battleUid, 1) or seen[row.battleUid]
        or not int(row.round, 1) or not int(row.damageHp) or not int(row.stamp) or row.version ~= 1 then return false end
    seen[row.battleUid] = true
  end
  return w.count == 0 or int(w.guildUid, 1)
end

function Guild.valid(p, json)
  local s = p.guild
  if s == nil then return true end
  if not json.isObject(s) or s.schema ~= 1 or not json.isArray(s.directory) or not int(s.nextId, 3, MAX_INT)
      or not int(s.current, 0, s.nextId-1) or type(s.created) ~= "boolean" or type(s.applied) ~= "boolean"
      or not json.isObject(s.pending) or not json.isObject(s.practice) or not int(s.joinAfter or 0)
      or not int(s.signs, 0, MAX_INT) or (s.signs > 0 and not int(s.day)) or (s.day ~= nil and s.signs == 0)
      or (s.war ~= nil and not validWar(s.war, p, json)) then return false end
  local names, ids, own, all = {}, {}, 0, {}
  for _, g in ipairs(s.directory) do
    if not json.isObject(g) or not int(g.id, 1, s.nextId-1) or ids[g.id] or type(g.name) ~= "string"
        or companyName(g.name) ~= g.name or names[g.name] or not int(g.created) or not clean(g.notice, 90)
        or not int(g.limit, -2, 50) or not int(g.icon, 1) or not int(g.policy) or not json.isArray(g.targets)
        or (g.review ~= nil and not int(g.review, 1))
        or not int(g.level or 1, 1, 10) or not int(g.exp or 0, 0, MAX_INT)
        or not int(g.activity or 0, 0, MAX_INT) or not int(g.beginLevel or 1, 1, 10)
        or not int(g.dayExp or 0, 0, MAX_INT)
        or (g.progressDay ~= nil and (not int(g.progressDay) or not g.exp or not g.dayExp
            or not g.beginLevel or not g.level or not g.activity))
        or not json.isArray(g.members) or #g.members > capacity(g) or not json.isArray(g.applicants) then return false end
    ids[g.id], names[g.name] = true, true
    local leaders, deputies = 0, 0
    for _, rows in ipairs({g.members, g.applicants}) do
      for _, row in ipairs(rows) do
        if not json.isObject(row) or not int(row.uin, 1) or all[row.uin] or not int(row.stamp)
            or not int(row.role, 1, 3) or (rows == g.applicants and row.role ~= MEMBER) then return false end
        if row.role == LEADER then leaders = leaders+1 end
        if row.role == VICE then deputies = deputies+1 end
        if row.uin == p.actor.uin then
          if rows ~= g.members or g.id ~= s.current then return false end
          own = g.id
        elseif not int(row.uin - 90000000 - g.id*100, 1, 99) then return false end
        all[row.uin] = true
      end
    end
    if leaders ~= 1 or deputies > 1 then return false end
    local v = g.vote
    if v ~= nil and (not json.isObject(v) or s.current ~= g.id or v.initiator ~= p.actor.uin
        or not int(v.myVote, 0, 2) or not int(v.start) or not int(v.finish, v.start+1)) then return false end
  end
  if own ~= s.current then return false end
  for key, expiry in pairs(s.pending) do
    if own ~= 0 or not ids[tonumber(key)] or not int(expiry) then return false end
  end
  for key, best in pairs(s.practice) do
    if not int(tonumber(key), 1) or not json.isObject(best) or not int(best.guildUid, 1)
        or not int(best.stamp) or not int(best.totalDamage, 0, MAX_INT) or not int(best.leaderCardId)
        or not json.isArray(best.units) or #best.units == 0 then return false end
    local total = 0
    for _, unit in ipairs(best.units) do
      if not json.isObject(unit) or not int(unit.pos, 1) or not int(unit.damage, 0, MAX_INT-total)
          or not json.isObject(unit.card) or not int(unit.card.cardUid, 1) then return false end
      total = total + unit.damage
    end
    if total ~= best.totalDamage then return false end
  end
  if s.formation ~= nil then
    local f = s.formation
    if not json.isObject(f) or not json.isObject(f.cardUid2Pos) or not int(f.leaderCardId)
        or not json.isArray(f.burstOrderSetting) then return false end
    for key, pos in pairs(f.cardUid2Pos) do
      if not int(tonumber(key), 1) or not int(pos, 1) then return false end
    end
  end
  return true
end

function Guild.bind(replies, p, write, json, shared)
  local register = registration(write, json)
  bindDirectory(replies, p, json)
  bindManagement(replies, p, register, json, shared)
  bindPractice(replies, p)
  bindWar(replies, p, register, json, shared)
  bindFormation(replies, p, write, json, shared)
end

return Guild
