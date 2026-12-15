local root, step, reference = table.unpack(arg)
package.path = "runtime/?.lua;" .. package.path
local json = require("StandaloneJson")
local Clock = require("StandaloneClock")
local Guild = require("StandaloneGuild")
local GuildBattle = require("StandaloneGuildBattle")
local Teams = require("StandaloneTeams")
local Bootstrap = require("StandaloneBootstrap")
local Store = require("PackedStore")
local shared = {clock=Clock.new(), clockModule=Clock, guild=Guild, teams=Teams,
  wallet=require("StandaloneWallet"), items=require("StandaloneItems"), energy={settle=function() return true end}}
local first, battle, practice = 1724360400, 1724983200, 50160011
local seedfile = assert(io.open("config/local-seed.json", "rb"))
local seed = json.decode(seedfile:read("a"))
seedfile:close()
seed.actor.level, seed.actor.createStamp = 12, first-86400*20
local pb, handlers, popup = nil, {}, nil
if reference ~= "" then
  package.path = reference .. "/?.lua;" .. package.path
  local parser = require("Protoc")
  pb, package.loaded.Protoc = dofile("tests/lua/music_host_pb.lua")(parser.new())
  package.loaded.pb = pb
  Proto = require("Proto")
  package.loaded.Protoc:load(Proto.Schema)
  pb.option("use_default_values")
  TableData = require("TableData")
  Net = {AddListener=function(name, handler) handlers[name]=handler end}
  WinResConfig = {ActorInfoWindow={name="ActorInfoWindow"}, GuildSupplyWindow={name="guild-supply"},
    GuildWarLevelSelectedWindow={}, GuildWarLevelDetailInfoWindow={}}
  WindowMsgEnum = {Common={}, GuildWindow={}, GuildWar={}}
  RedDotMgr = {UpdateNode=function() end}
  RED_DOT_DATA_TYPE = {GUILD=1, GUILD_WAR=2}
  UIMgr = {SendBroadcastMessage=function() end, SendWindowMessage=function() end}
  GetItemTips = require("GetItemTips")
  WinResConfig.GetItemTipsWindow = {name="GetItemTipsWindow"}
  function OpenWindow(name, _, list)
    assert(name==WinResConfig.GetItemTipsWindow.name)
    popup = list
  end
  require("GuildData")
  require("GuildService")
  GuildWarData = require("GuildWarData")
  require("GuildWarService")
  require("CardData")
  require("BattleData")
  require("BattleService")
  BATTLE_CAMP_FLAG = {LEFT=1, RIGHT=2}
  BATTLE_CONFIG_ENUM = {FIXED_FPS=30}
  ATTR_ENUM = {max_hp=ProtoEnum.ATTR_ID.MAX_HP}
  AbyssExploreMgr, AbyssExploreMsgEnum = {Dispatch=function() end}, {}
  function SimpleCopy(obj)
    local out = {}
    for k,v in pairs(obj) do out[k]=v end
    return out
  end
  function Split(text,separator)
    local out={}
    for part in text:gmatch("[^"..separator.."]+") do out[#out+1]=part end
    return out
  end
  GetAddAttrList = dofile("tests/lua/host_attributes.lua")
  -- The original helper adds common keys. Level and quality both contribute
  -- to the same main-seal attributes, including at quality zero.
  function MergeTable(t,src)
    for k,v in pairs(src) do
      if t[k] then
        t[k].value = t[k].value + v.value
        t[k].valuePer = t[k].valuePer + v.valuePer
      else t[k]=v end
    end
  end
  BattleMgr={isBattleServer=true, InitBattle=function(msg)
    BattleData.InitBattleData=msg
    BattleData.InitData()
  end}
  local growth = require("StandaloneGrowth")
  shared.badges = require("StandaloneBadges")
  shared.seals = require("StandaloneSeals")
  seed.actor.level, seed.actor.activeHandBookGrowId = 40, 24040103
  seed.seals = {
    ["2"]={sealIds={21172301}, bigSealLevel=10, bigSealQuality=0, bigSealAddUpLevel=0},
    ["5"]={sealIds={21174301}, bigSealLevel=1, bigSealQuality=0, bigSealAddUpLevel=0},
  }
  shared.card = function(profile,id) return growth.card(profile,id,shared) end
else
  ProtoEnum = {TUPLE_TYPE={ITEM=1}, SCENE_TYPE={MAIN_LINE=1, PREPARE_STORE_COMMON=1000}}
  local fixture = {
    BaseFixed={[70010301]={array_value="1:21000001:200"}, [70010303]={int_value=86400}, [70010311]={array_value="1:21000001:500"},
      [70010309]={int_value=259200}, [70010312]={int_value=70070201}, [70010314]={int_value=50},
      [70010317]={array_value="51|52|53|54"}, [70011405]={int_value=3}, [70011407]={int_value=4}},
    BaseFeature={[10105]={level=12}}, BaseItem=setmetatable({}, {__index=function() return {} end}),
    BaseGuildLevelUp={[70070101]={max_member=20,next_exp=1000,max_exp=2000},
      [70070102]={max_member=21,next_exp=2100,max_exp=2100}}, BaseGuildPolicy={[70070003]={}},
    BaseGuildHeadIcon={[70070202]={}, [70070206]={unlock_tag=1}},
    BaseActivitySignIn={[70060101]={index=1, reward={"1:21000003:2000","1:21010001:50","1:21000003:20",
      "1:21000201:40","1:21000003:40","1:21010001:80","1:21000202:2"}}},
    BaseGuildWar={[51400001]={id=51400001, phase=1, notice_begin=first, notice_end=battle-1,
      challenge_begin=battle, challenge_end=battle+500000, skill_id={41060001,41060002,41060003,41060004},
      chapter_id={50020101}, task_id={70470101}}},
    BaseChapter={[50020101]={stages={51501011,51501012,51501013,51501014,51501015}},[99]={stages={practice}}},
    BaseStage={[practice]={chapter_id=99,chapter_type=51,map_id=10611},
      [51501011]={chapter_type=32,map_id=10611,boss_score_ratio=10000}},
    BaseSkillLevelUp={[41060001002]={cost={"1:21000021:10"}}},
    BaseTask={[70470101]={task_condition=263,task_parameter={1600000},
      reward={"1:21000003:2000","1:21010001:50","1:21000003:8000"}}},
    BaseCard={[10000101]={fashion_id=12001011,type=1}},
    BaseMap={[10611]={role_site={101},role_site_type={1}}},
    BasePlayerLevelUp={[12]={arrange_num=4}}
  }
  TableData = {GetConfig=function(id, name) return fixture[name][id] end, GetTable=function(name) return fixture[name] end}
end
-- Windows rename does not replace existing files. Preserve each predecessor
-- under a unique name inside pytest's own isolated directory.
if package.config:sub(1,1) == "\\" then
  local rename, seq = os.rename, 0
  os.rename = function(src, dst)
    if rename(src, dst) then return true end
    seq = seq+1
    assert(rename(dst, root .. "/" .. step .. seq))
    return rename(src, dst)
  end
end
local store = Store.new(root, json, seed, nil, function(p, codec)
  return Guild.valid(p,codec) and GuildBattle.valid(p,codec)
end)
local snapshot = assert(store:load())
first = first - 86400*6
local now, sequence = first-1, 0
local session = {}
function session:transact(key, params, fn)
  return store:transact(snapshot.revision, key, params, fn, snapshot.session)
end
local function update(fn)
  snapshot = assert(session:transact(nil, {}, function(p, allocate)
    assert(Clock.settle(p, shared.clock, now))
    Guild.settle(p, now)
    if fn then return fn(p, allocate) end
    return {}
  end))
end
local function call(name, req, failure, retry)
  sequence = sequence+1
  local replies = {GetSelfDetailInfoReq=function() return {keep=true} end}
  Bootstrap.bind(replies, snapshot, json, {Teams,Guild,GuildBattle}, shared)
  assert(not replies.SaveGuildPracticeRecordReq)
  local old = snapshot.revision
  local r, why, after, saved = assert(replies[name], name)(req or {}, {session=session, now=now, sequence=retry or sequence})
  if failure then
    assert(not r and why == failure, name .. " expected " .. failure .. " got " .. tostring(why))
    assert(store:load().revision == old)
    return
  end
  assert(r, name .. " failed: " .. tostring(why))
  if saved then snapshot = saved end
  if retry then assert(saved.replayed and old == snapshot.revision) end
  if pb then
    local id = assert(rawget(Proto.MsgIdByName, name), name)
    local response = assert(rawget(Proto.MsgNameByID, id+100000), name)
    local decoded = pb.decode(response, pb.encode(response, r))
    local handle = handlers[response]
    if handle and (name=="GetMyGuildInfoReq" or name=="GetMyGuildSimpleInfoReq" or name=="GetActorSignInReq"
        or name=="ActorSignInReq" or name=="GetGuildWarAllInfoReq" or name=="SetGuildWarAssistCardReq"
        or name=="PrepareBattleReq" or name=="RewardGuildWarTaskReq") then handle(decoded) end
  end
  if after then after() end
  return r
end

local function balance(id) return shared.items.stack(snapshot.profile.items, id).count end
local function verifySeals(actor)
  local hp=ATTR_ENUM.max_hp
  local bonus=CardData.GetAllSealAttrList(actor.allSealIds,2,actor.sealBigAttrs)
  assert(bonus[hp]==320+165+110 and actor.handBookGrowId==24040103)
  for _,unit in ipairs(actor.unitList) do
    local base=CardData.CalculatorCardAttr(unit,{})[hp]
    -- D415's left-team branch uses the unit's own modifiers on an NPC loan.
    local params=unit.uin==actor.uin and actor or unit
    assert(unit.maxHp==CardData.CalculatorCardAttr(unit,params)[hp] and unit.hp==unit.maxHp)
    assert(unit.maxHp==base+(unit.uin==actor.uin and (595+8) or 0))
  end
end
if step == "reopen" then
  now = battle+20
  assert(call("GetMyGuildInfoReq").info.name == "新队")
  assert(call("GetActorSignInReq").allDay == 8)
  assert(#call("GetGuildWarBattleRecordReq").records == 1)
  local data = call("GetGuildWarAllInfoReq")
  assert(data.tasks[1].state == 2 and data.actorGuildWar.fightCount == 1)
  if pb then
    local replay = call("GetBattleRecordReq", {battleUid=call("GetGuildWarBattleRecordReq").records[1].battleUid})
    local decoded = pb.decode("BattleCompleteData",replay.record.data)
    assert(decoded.totalFrame==4200 and #decoded.initData.randomSeeds==4096)
    verifySeals(decoded.initData.actorLeft)
    local recommendations = call("GetGuildWarRecommendFormationReq",{stageId=51501011})
    assert(recommendations.formations[1].cardInfos[1].cardId==10000101)
  end
  call("RewardGuildWarTaskReq", {taskUid=data.tasks[1].uid}, "GUILD_TASK_UNAVAILABLE")
  now=1798578000
  local repeatStart=call("GetGuildWarScheduleReq").schedule
  assert(repeatStart.phase==1 and repeatStart.state==1 and repeatStart.seasonId~=51400001)
  now=now+(1724983200-1724360400)
  local repeated = call("GetGuildWarAllInfoReq")
  assert(repeated.schedule.state==2 and repeated.tasks[1].uid~=data.tasks[1].uid and repeated.progress.score==0)
  assert(repeated.schedule.endStamp-repeated.schedule.startStamp==TableData.GetConfig(51400001,"BaseGuildWar").challenge_end-battle+1)
  if pb then
    local prep = {stageId=51501011,sceneType=32,prepareStoreSceneType=32}
    local loan = call("GetStagePrepareInfoReq",prep).guildWarAssistCardInfos[2]
    assert(loan.uin~=10001 and call("GetOtherCardInfoReq",{cardUid=loan.cardUid,targetUin=loan.uin}).cardInfo.cardId==loan.cardId)
    local map=TableData.GetConfig(TableData.GetConfig(prep.stageId,"BaseStage").map_id,"BaseMap")
    local positions = {}
    for _, card in ipairs({snapshot.profile.cards[1],loan}) do
      for i,position in ipairs(map.role_site) do
        if position~=positions[1] and map.role_site_type[i] & (1 << (TableData.GetConfig(card.cardId,"BaseCard").type-1)) ~= 0 then
          positions[card.cardUid]=position
          break
        end
      end
    end
    assert(positions[loan.cardUid])
    local req={stageId=prep.stageId,sceneType=32,prepareStoreSceneType=32,cardUid2Pos=positions,
      leaderCardId=10000101,guildWarData={round=1}}
    local init=call("PrepareBattleReq",req).initData
    assert(#init.actorLeft.unitList==2 and #init.guildWarData.assistCardInfos==1)
    verifySeals(BattleData.savedInitData.actorLeft)
    assert(init.guildWarData.assistCardInfos[1].cardUid==loan.cardUid)
    for _, unit in ipairs(init.actorLeft.unitList) do
      assert(unit.uid>=10000 and (unit.uin==10001 or unit.uid==loan.cardUid))
    end
    local function outcome(win)
      local team=BattleData.GetAllUnitData()
      local boss=team[3]
      local state={uid=10001,id=boss.id,position=boss.pos,hp=win and 0 or 100,maxHp=1000}
      BattleControl={curFixedFrame=600}
      BattleScene={IsBattleOver=function() return true end,IsBattleWin=function() return win end,
        GetAllUnit=function() return {
          {uid=team[1].uid,camp=1,originId=team[1].id,damageRecord=100},
          {uid=team[2].uid,camp=1,originId=team[2].id,damageRecord=900},
          {uid=state.uid,camp=2,originId=state.id,positionIndex=state.position,
            GetHp=function() return state.hp end,GetAttr=function() return state.maxHp end}}
        end}
      return call("ChallengeStageReq",{seqId=init.seqId,stageId=prep.stageId,sceneType=32,win=win,abort=false,
        battleData={initData=BattleData.savedInitData,totalFrame=600,teamState2={cardStates={state}}}})
    end
    assert(outcome(true).extData~="")
    local extra = call("GetGuildWarCompensateFormationReq").formations[1]
    assert(extra.compensateTime==120 and #extra.cardInfos==2)
    for _, card in ipairs(extra.cardInfos) do assert(positions[card.cardUid]==card.position) end
    assert(call("GetGuildWarAllInfoReq").actorGuildWar.usedAssistCardIds[1]==loan.cardId)
    prep.guildWarCompensateUid=extra.compensateUid
    prep.stageId,req.stageId=51501012,51501012
    req.guildWarData.compensateUid=extra.compensateUid
    assert(call("GetStagePrepareInfoReq",prep).guildWarCompensateTime==120)
    init=call("PrepareBattleReq",req).initData
    assert(BattleData.totalFixedFrames==3600)
    outcome(false)
    assert(#call("GetGuildWarCompensateFormationReq").formations==0)
    assert(call("GetGuildWarAllInfoReq").actorGuildWar.fightCount==1)
    call("GetStagePrepareInfoReq",prep,"INVALID_FORMATION")
  end
  print("GUILD_OK " .. step)
  return
end
snapshot = assert(store:beginSession())
assert(not call("GetMyGuildInfoReq").info)
local list = call("GetRecommendGuildReq").infos
assert(#list == 2 and list[1].name:find("NPC") and not snapshot.profile.guild)
assert(#call("SearchGuildByConditionsReq", {joinCondition=2, name="晨风"}).infos == 1)
assert(#call("SearchGuildByConditionsReq", {guildWarRankOpt=1}).infos == 0)
call("ActorSignInReq", {}, "GUILD_NOT_IN")
call("CreateGuildReq", {name="   "}, "INVALID_GUILD")
call("CreateGuildReq", {name=list[1].name}, "GUILD_NAME_OCCUPIED")
assert(not call("ApplyJoinGuildReq", {guildUid=2}).hasIn)
assert(call("GetAppliedGuildsReq").guildInfos[1].applyTimeout == 1)
call("CancelJoinGuildReq", {guildUid=2})
call("ApplyJoinGuildReq", {guildUid=2})
now = first
update()
assert(call("GetMyGuildInfoReq").roleType == 3)
call("ChangeGuildNoticeReq", {notice="x"}, "GUILD_NO_PERMISSION")
call("ExitGuildReq")
assert(call("GetMyGuildInfoReq").joinCdStamp==now+86400)
call("QuickJoinGuildReq", {}, "GUILD_JOIN_CD")
call("CreateGuildReq", {name="本地"}, "GUILD_JOIN_CD")
now, first = now+86400, first+86400
Guild.useExitCooldown = false
call("QuickJoinGuildReq")
-- Isolated economy probe. Refills, rejected debits and reading an old
-- receipt must not award a second set of contributions.
do
  local active = assert(call("GetMyGuildInfoReq").info)
  local current = json.decode(json.encode(snapshot.profile))
  local energy = assert(shared.items.stack(current.items,21000004))
  energy.count = 3000
  local deficit = {{tupleType=1,itemId=21000004,count=3001}}
  assert(not shared.wallet.apply(current,deficit,{},shared,nil,now))
  local row = current.guild.directory[1]
  assert(row.id==active.guildUid and row.level==nil)
  local costs = {{tupleType=1,itemId=21000004,count=1050}}
  assert(shared.wallet.apply(current,costs,{},shared,nil,now))
  assert(row.level==2 and row.exp==50 and row.dayExp==1050)
  costs[1].count=1250
  assert(shared.wallet.apply(current,costs,{},shared,nil,now))
  assert(row.level==2 and row.exp==1000 and row.dayExp==2000 and row.activity==2300)
  assert(Guild.valid(json.decode(json.encode(current)),json))
  assert(Clock.settle(current,shared.clock,now+86400))
  Guild.settle(current,now+86400)
  assert(row.beginLevel==2 and row.exp==1000 and row.activity==0 and row.dayExp==0)
end
call("StartImpeachGuildLeaderReq")
assert(call("GetImpeachInfoReq").impeaching)
call("VoteImpeachGuildLeaderReq", {approve=false})
call("VoteImpeachGuildLeaderReq", {approve=true}, "GUILD_NO_PERMISSION")
now = first+86400
update()
assert(not call("GetImpeachInfoReq").impeaching)
call("ExitGuildReq")
assert(call("ApplyJoinGuildReq", {guildUid=1}).hasIn)
call("ExitGuildReq")
local m = call("CreateGuildReq", {name=" 本 地 "})
assert(m.info.name == "本地" and balance(21000001)==1300)
call("CreateGuildReq", {name=" 本 地 "}, nil, sequence)
assert(balance(21000001)==1300)
call("ChangeGuildNameReq", {name="新队"})
assert(balance(21000001)==800 and call("GetSelfDetailInfoReq").guildName=="新队")
call("ChangeGuildIconReq", {iconId=70070206}, "GUILD_NO_PERMISSION")
call("ChangeGuildIconReq", {iconId=70070202})
call("SetGuildPolicyReq", {policy=70070003})
call("ChangeGuildNoticeReq", {notice="开会"})
assert(call("GetMyGuildSimpleInfoReq").notice=="开会")
call("SetGuildLevelLimitReq", {levelLimit=55}, "INVALID_GUILD")
call("SetGuildLevelLimitReq", {levelLimit=12})
local apps = call("GetGuildMembersReq").applicants
call("ProcessGuildJoinApplyReq", {applicantUin=apps[3].uin, agree=false})
call("ProcessGuildJoinApplyReq", {applicantUin=0, agree=true})
assert(#call("GetGuildMembersReq").members == 3)
call("OperateGuildViceLeaderReq", {targetUin=apps[1].uin, promote=true})
call("OperateGuildViceLeaderReq", {targetUin=apps[2].uin, promote=true},"GUILD_VICE_LEADER_MAX")
assert(call("GetOtherDetailInfoReq", {targetUin=apps[1].uin}).info.name:find("NPC"))
call("KickOutGuildMemberReq", {targetUin=apps[2].uin})
call("TransferGuildLeaderReq", {targetUin=apps[1].uin})
call("DismissGuildReq", {}, "GUILD_NO_PERMISSION")
call("ExitGuildReq")
assert(not call("GetSelfDetailInfoReq").inGuild)
call("CreateGuildReq", {name="测试"})
call("DismissGuildReq")
call("CreateGuildReq", {name="新队"}, "GUILD_NAME_OCCUPIED")
call("ApplyJoinGuildReq", {guildUid=m.info.guildUid})
now = first+86400*2
update()
assert(call("GetMyGuildInfoReq").info.name == "新队")

for index=1,8 do
  now = first+86400*(1+index)
  local view = call("GetActorSignInReq")
  assert(not view.isTodaySignIn and view.signStat == 10000+(index-1)%7)
  local claimed = call("ActorSignInReq", {reward={itemId=21000001, count=9999}})
  assert(claimed.allDay==index and claimed.isTodaySignIn and claimed.signStat == view.signStat+1)
  if index == 1 then
    assert(claimed.reward.count==2000 and balance(21000003)==7000)
    call("ActorSignInReq", {reward={itemId=21000001, count=9999}}, nil, sequence)
    assert(balance(21000003)==7000)
  end
  call("ActorSignInReq", {}, "GUILD_SIGNED")
end
now = now-86400
call("ActorSignInReq", {}, "GUILD_CLOCK")
now = now+86400
assert(call("GetGuildWarScheduleReq").schedule.state==1)
assert(#call("GetGuildPracticeRankReq", {stageId=practice}).rankDataLst==0)
local prep = {stageId=practice, sceneType=51, prepareStoreSceneType=ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON}
call("GetStagePrepareInfoReq", prep)
local function legalPosition(stageId)
  local base = TableData.GetConfig(TableData.GetConfig(stageId,"BaseStage").map_id,"BaseMap")
  for i, id in ipairs(base.role_site) do
    if (base.role_site_type[i] & (1 << (TableData.GetConfig(10000101, "BaseCard").type-1))) ~= 0 then return id end
  end
end
if pb then
  local req = {stageId=practice, sceneType=51, prepareStoreSceneType=prep.prepareStoreSceneType,
    cardUid2Pos={[1]=assert(legalPosition(practice))},leaderCardId=10000101,
    burstOrderSetting={{job=TableData.GetConfig(10000101,"BaseCard").type,cardList={1}}}}
  local init = call("PrepareBattleReq", req).initData
  assert(BattleData.stageType==51 and BattleData.totalFixedFrames==2700 and #init.randomSeeds==4096)
  verifySeals(BattleData.savedInitData.actorLeft)
  local team = BattleData.GetAllUnitData()
  assert(#team==2 and team[1].id==10000101 and team[2].id==38000101)
  -- D415 BattleScene.GetUnitByUid resolves small UIDs as grid cells. A
  -- stand-in that echoes card UID 1 masks real bullet and targeting failures.
  assert(team[1].uid>=10000 and team[1].uid~=team[2].uid)
  assert(init.actorLeft.burstOrderSetting[1].cardList[1]==team[1].uid)
  assert(snapshot.profile.commonFormation.burstOrderSetting[1].cardList[1]==1)
  require("BattleScene")
  BATTLE_BUILDING_TYPE = {TRAP_TRIGGER=1}
  BattleUnit = {NewUnit=function(row)
    return {uid=row.uid,camp=row.camp,originId=row.id,damageRecord=321}
  end}
  local deployed = BattleScene.AddUnit(team[1], true)
  assert(BattleScene.GetUnitByUid(deployed.uid)==deployed)
  assert(BattleScene.GetUnitByUid(1)~=deployed)
  call("ChallengeStageReq", {seqId=init.seqId,sceneType=51,stageId=practice,win=true,battleData={}},
    "GUILD_BATTLE_INVALID")
  BattleControl={curFixedFrame=40}
  local msg = {seqId=init.seqId,sceneType=51,stageId=practice,win=false,abort=true,
    battleData={initData=BattleData.savedInitData,totalFrame=40}}
  assert(not call("ChallengeStageReq",msg).win)
  assert(#call("GetGuildPracticeRankReq", {stageId=practice}).rankDataLst==0)
  msg.seqId=call("PrepareBattleReq",req).initData.seqId
  BattleControl.curFixedFrame=2700
  BattleScene.IsBattleOver=function() return true end
  BattleScene.IsBattleWin=function() return false end
  msg.battleData={initData=BattleData.savedInitData,totalFrame=2700}
  msg.abort=false
  assert(not call("ChallengeStageReq",msg).win)
  assert(call("GetGuildPracticeRankReq",{stageId=practice}).rankDataLst[1].totalDamage==321)
end
call("ExitStagePrepareReq", {sceneType=51})
local record = {battleUid=10001, guildUid=m.info.guildUid, stageId=practice, leaderCardId=10000101,
  units={{cardUid=1, pos=101, damage=37}}}
update(function(p) return Guild.recordBattle(p, record, now, shared, json) end)
assert(call("GetGuildPracticeRankReq", {stageId=practice}).rankDataLst[1].totalDamage==(pb and 321 or 37))
assert(call("GetGuildPracticeRecordReq", {stageId=practice,targetUin=10001}).record.cardUid2Damages[1]==(pb and 321 or 37))
assert(call("GetGuildWarAllInfoReq").actorGuildWar.fightCount==0)
call("SetGuildWarAssistCardReq", {cardIds={10000101,10000101}}, "INVALID_MEMBER")
assert(call("SetGuildWarAssistCardReq", {cardIds={10000101}}).assistCardId2Count[10000101]==0)
call("SetGuildWarSkillTeamReq", {team={teamId=2,skillIds={41060001,41060001},used=true}}, "INVALID_TEAM")
call("SetGuildWarSkillTeamReq", {team={teamId=2,skillIds={41060001,41060002},used=true}})
call("LevelupGuildWarSkillReq", {skillId=41060001}, "ITEM_NOT_ENOUGH")
update(function(p, allocate)
  return shared.wallet.apply(p, {}, {{tupleType=1,itemId=21000021,count=10}}, shared, allocate, now)
end)
assert(call("LevelupGuildWarSkillReq", {skillId=41060001}).level==2)
now = battle
call("ExitGuildReq", {}, "GUILD_WAR_LOCKED")
local all = call("GetGuildWarAllInfoReq")
assert(#all.progress.allBoss==5 and all.schedule.state==2 and all.actorGuildWar.skillTeams[2].used)
local warPrep = {stageId=51501011, sceneType=32, prepareStoreSceneType=32}
call("GetStagePrepareInfoReq", warPrep)
local pos = legalPosition(51501011)
call("SaveStagePrepareInfoReq", {prepareStoreSceneType=32, cardUid2Pos={[1]=assert(pos)}, leaderCardId=10000101})
assert(call("GetStagePrepareInfoReq", warPrep).info.cardUid2Pos[1]==pos)
assert((snapshot.profile.commonFormation~=nil)==(pb~=nil))
local claim = {taskUid=all.tasks[1].uid}
call("RewardGuildWarTaskReq", claim, "GUILD_TASK_UNAVAILABLE")
local event = {battleUid=9007199254740993, stageId=51501011, seasonId=all.schedule.seasonId,
  guildUid=m.info.guildUid, cardIds={10000101}, damageHp=1600000, simulate=true,
  bossStates={{hp=400000,maxHp=2000000}}}
assert(not Guild.recordBattle(snapshot.profile,event,now,shared,json))
event.simulate = false
if pb then
  -- A controlled end-state fixture tests the bridge; no Unity frame renderer runs here.
  local req = {stageId=51501011, sceneType=32, prepareStoreSceneType=32,cardUid2Pos={[1]=pos},leaderCardId=10000101,
    guildWarData={round=1,guildWarSkills={{skillId=41060001,level=2}}}}
  req.simulate, warPrep.simulate = true,true
  call("GetStagePrepareInfoReq",warPrep)
  assert(call("PrepareBattleReq",req).initData.simulate and not snapshot.profile.guild.activeBattle)
  assert(call("GetGuildWarAllInfoReq").actorGuildWar.fightCount==0)
  req.simulate,warPrep.simulate = false,false
  call("GetStagePrepareInfoReq",warPrep)
  local init = call("PrepareBattleReq", req).initData
  event.battleUid = init.seqId
  local team = BattleData.GetAllUnitData()
  assert(#team==2 and team[2].id==52010101 and BattleData.totalFixedFrames==4200)
  verifySeals(BattleData.savedInitData.actorLeft)
  local state={uid=10001,id=team[2].id,position=team[2].pos,hp=400000,maxHp=2000000}
  local outcome = {initData=BattleData.savedInitData,totalFrame=4200,teamState2={cardStates={state}},
    unitDamage={{uid=team[1].uid, camp=1, damage=1600000}}}
  local msg = {seqId=init.seqId,stageId=51501011,sceneType=32,win=true,battleData=outcome,abort=false}
  BattleControl={curFixedFrame=4200}
  BattleScene={IsBattleOver=function() return true end,IsBattleWin=function() return false end,
    GetAllUnit=function() return {
      {uid=team[1].uid,camp=1,originId=team[1].id,damageRecord=1600000},
      {uid=state.uid,camp=2,originId=state.id,positionIndex=state.position,
        GetHp=function() return state.hp end,GetAttr=function() return state.maxHp end}}
    end}
  call("ChallengeStageReq",msg,"GUILD_BATTLE_INVALID")
  msg.win=false
  assert(not call("ChallengeStageReq",msg).win)
  call("ChallengeStageReq",msg,nil,sequence)
  call("ChallengeStageReq",msg,"GUILD_BATTLE_INVALID")
else
  update(function(p) return Guild.recordBattle(p,event,now,shared,json) end)
end
call("ExitStagePrepareReq", {sceneType=32,guildWarBossIndex=1})
assert(not Guild.recordBattle(snapshot.profile,event,now,shared,json))
local points = call("GetGuildWarAllInfoReq")
assert(points.progress.score==1600000 and points.progress.allBoss[1].leftHpPercent==20)
assert(points.tasks[1].state==1 and points.actorGuildWar.fightCount==1)
assert(call("GetGuildWarRankReq").mineGuild.score==1600000)
assert(call("GetGuildWarBattleRecordReq").records[1].battleUid==event.battleUid)
local coins, stones = balance(21000003), balance(21010001)
local reward = call("RewardGuildWarTaskReq",claim)
assert(reward.task.state==2 and #reward.goods==(pb and 1 or 2))
local coin = reward.goods[1].item
assert(coin.itemId==21000003 and coin.count==10000 and coin.uid==102)
if pb then
  assert(#popup==1 and popup[1].uid==coin.uid and popup[1].count==10000)
else
  assert(reward.goods[2].item.itemId==21010001 and reward.goods[2].item.count==50)
end
local replay = call("RewardGuildWarTaskReq",claim,nil,sequence)
assert(#replay.goods==#reward.goods and replay.goods[1].item.count==10000)
assert(balance(21010001)==stones+(pb and 0 or 50))
assert(balance(21000003)==coins+10000)
call("RewardGuildWarTaskReq",claim,"GUILD_TASK_UNAVAILABLE")
assert(balance(21000003)==coins+10000)
if pb then
  assert(GuildData.signInInfo.allDay==8 and GuildWarData.GetGuildTaskInfo()[1].state==2)
end
local damaged=json.decode(json.encode(snapshot.profile))
damaged.guild.current=932
assert(not Guild.valid(damaged,json))
print("GUILD_OK " .. step)
