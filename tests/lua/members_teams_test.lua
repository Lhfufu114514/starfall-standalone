-- Exercise the real slot/session, ledger and on-disk JSON without requiring the game bundle in CI.
return function(case, slots, login, bytes)
  local json = require("StandaloneJson")
  local Bootstrap = require("StandaloneBootstrap")
  local Members, Teams = require("StandaloneMembers"), require("StandaloneTeams")
  local first, other, uid = 10000101, 10000104, 9007199254740993
  local configs = {
    BaseCard = {
      [first] = {type=2, fashion_id=12001011, story_ids={"80111011:0", "80111012:1"}, sound_ids={85021011}},
      [other] = {type=5, fashion_id=12001041},
    },
    BaseFashion = {[12001011]={card_id=first}, [12001041]={card_id=other}},
    BaseCardSound = {[85021011]={grade_level=1}},
    BasePlayerLevelUp = {[3]={arrange_num=2}},
    BaseStage = {[50110102]={map_id=42,chapter_type=1}, [50110108]={map_id=42,chapter_type=1}},
    BaseMap = {[42]={role_site={101,103,304}, role_site_type={30,30,30}}},
  }
  TableData = {GetConfig=function(id, name) return configs[name][id] end}
  TeamData = {maxTeamIndex=8, GetTeamCardLimitNum=function() return 2 end}
  T = function(id, index) assert(id==10043) return "编队"..index end
  ProtoEnum = {SCENE_TYPE={MAIN_LINE=1, PREPARE_STORE_COMMON=10000}}
  assert(slots:create("one") and slots:create("two"))
  local session = login(slots, 1)
  local function give(draft, allocate)
    local card, acquired = Members.acquire(draft, other, allocate)
    assert(acquired and card and card.level==1 and card.grade==0 and card.quality==0)
    local duplicate, fresh = Members.acquire(draft, other, allocate)
    assert(duplicate==card and fresh==false and #draft.cards==2)
    assert(not Members.acquire(draft, 999, allocate))
    return {uid=card.cardUid}
  end
  local uid2 = assert(session:transact("fixture", {}, give)).receipt.result.uid
  assert(uid2~=uid and uid2~=other)
  local sequence = 0
  local function send(name, msg, seq)
    local replies = {}
    Bootstrap.bind(replies, assert(session:read()), json, {Members, Teams})
    sequence = sequence+1
    return assert(replies[name], name)(msg or {}, {session=session,sequence=seq or sequence})
  end
  local function reject(name, args)
    local before = bytes()
    local reply, reason = send(name, args)
    assert(not reply and reason and reason~="OPERATION_FAILED", name.." "..tostring(reason))
    assert(bytes()==before, "rejection replaced a good profile")
  end
  local function reload()
    slots:close()
    session = login(slots, 2)
    local p = session:read().profile
    assert(#p.cards==1 and not p.cards[1].focus and #p.teams==0 and not p.commonFormation)
    assert(#send("GetCardClickedStoryEventsReq").infos==0)
    slots:close()
    session = login(slots, 1)
    local restored = session:read().profile
    assert(restored.cards[2].cardUid==uid2)
    assert(Members.valid(restored,json) and Teams.valid(restored,json))
    restored.cards[1].focus = 1
    assert(not Members.valid(restored,json))
    if case=="teams" then
      restored.teams[1].cardIds[1] = uid
      assert(not Teams.valid(restored,json))
    elseif case=="formation" then
      restored.commonFormation.cardUid2Pos[tostring(uid)] = 304
      assert(not Teams.valid(restored,json))
    end
  end
  if case=="members" then
    local focus = {cardId=first,focus=true}
    assert(send("SetCardFocusReq",focus,88).focus)
    assert(slots:rename(slots:list()[1],"renamed"))
    local before = bytes()
    assert(send("SetCardFocusReq",focus,88).cardId==first and before==bytes())
    reject("SetCardFocusReq",{cardId=uid,focus=true})
    reject("SetCardFocusReq",{cardId=0,focus=true})
    reject("SetCardFocusReq",{cardId=other,focus=1})
    local report = "ClickCardStoryEventReportReq"
    for _, id in ipairs({12001041,85010002,85021011,999}) do
      reject(report,{infos={{cardId=first,eventIds={12001011,id}}}})
    end
    reject(report,{infos={{cardId=first,eventIds={12001011}},{cardId=77,eventIds={1}}}})
    assert(#send("GetCardClickedStoryEventsReq").infos==0)
    local batch = {infos={{cardId=first,eventIds={12001011,85010001,12001011}},
      {cardId=other,eventIds={12001041}}}}
    assert(send(report,batch) and send(report,batch))
    reload()
    local events = send("GetCardClickedStoryEventsReq").infos
    assert(#events==2 and events[1].uin==10001 and #events[1].eventIds==2 and events[2].cardId==other)
    assert(session:read().profile.cards[1].focus)
    assert(send("SetCardFocusReq",{cardId=0,focus=false}))
    assert(not session:read().profile.cards[1].focus)
  elseif case=="teams" then
    local set, rename = "SetCardTeamReq", "ChangeCardTeamNameReq"
    local team = assert(send(set,{teamId=1,name="编队1",cardIds={other,first}})).teamInfo
    assert(team.cardIds[1]==other and team.uin==10001)
    assert(send(rename,{teamId=1,name="甲"}).teamInfo.cardIds[2]==first)
    assert(send(set,{teamId=2,name="乙",cardIds={first}}))
    for _, ids in ipairs({{first,first},{uid},{99},{0},{first,other,99},{[2]=other}}) do
      reject(set,{teamId=1,name="甲",cardIds=ids})
    end
    for _, name in ipairs({"乙","编队8","","a b","a\n"}) do reject(rename,{teamId=1,name=name}) end
    reject(rename,{teamId=9,name="九"})
    reload()
    local teams = send("GetCardAllTeamReq").teams
    assert(#teams==2 and teams[1].name=="甲" and teams[1].cardIds[2]==first and teams[2].cardIds[1]==first)
    assert(send(set,{teamId=1,name="甲",cardIds={}}))
    assert(json.isArray(session:read().profile.teams[1].cardIds))
  else
    local get, save = "GetStagePrepareInfoReq", "SaveStagePrepareInfoReq"
    local stage = {sceneType=1,stageId=50110102,prepareStoreSceneType=10000}
    local function valid()
      return {prepareStoreSceneType=10000,cardUid2Pos={[uid]=103,[uid2]=304},
        leaderCardId=first,buildUid2Pos={},burstOrderSetting={{job=2,cardList={uid}}}}
    end
    assert(send(get,stage).info==nil)
    assert(send(save,valid()))
    for k,value in pairs({leaderCardId=uid,buildUid2Pos={[11]=103},prepareStoreSceneType=5,
                          burstOrderSetting={{job=3,cardList={uid}}}}) do
      local bad=valid()
      bad[k]=value
      reject(save,bad)
    end
    for _,positions in ipairs({{[uid]=103,[uid2]=103},{[uid]=999},{[first]=103},{[uid2]=304}}) do
      local bad=valid()
      bad.cardUid2Pos=positions
      reject(save,bad)
    end
    assert(send("ExitStagePrepareReq",{sceneType=1}))
    reject(save,valid())
    reload()
    stage.stageId=50110108
    local info = assert(send(get,stage).info)
    assert(info.stageId==50110108 and info.cardUid2Pos[uid]==103 and info.cardUid2Pos[uid2]==304)
    assert(info.leaderCardId==first and info.burstOrderSetting[1].cardList[1]==uid)
    reject(get,{sceneType=5,stageId=50110102,prepareStoreSceneType=5})
  end
end
