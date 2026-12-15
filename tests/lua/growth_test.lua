local case, login, menu, drain, path, read, waiter, windows = ...
local id, restart = 10000101, case:find("restart")
local mode = case:match("packed%-growth%-(%a+)")
local function card() return CardData.GetCardDataById(id) end
local function count(key) return ActorData.GetItemCount(key) end
local function logs() return read(path .. "diagnostics/lua.log") end
local function clean()
  local log = logs()
  assert(not log:find("dispatch%-error") and not log:find("encode%-error") and not log:find("push%-unknown")
     and not log:find("refresh%-error") and #waiter.waitMsgTable == 0, log)
end
local function flush() drain(); clean() end
local function reject(name,r)
  local before = read(path.."profile.json")
  local failed = false
  Net.Send(name,r,nil,function() failed=true end)
  flush()
  assert(failed and before == read(path.."profile.json"),name.." changed state")
end
local function gain(n)
  local coins, stock = count(21000003), count(21010001)
  CardLevelUpWindow = {RefreshLvUp=function()
    assert(count(21000003)==coins-n and count(21010001)==stock-n)
  end}
  CardService.LevelupCardReq(id, {[103]=n})
  flush()
end
windows.CardDetailsWindow={name="CardDetailsWindow"}
windows.BreachUpTipsWindow={name="BreachUpTipsWindow"}
windows.StarUpTipsWindow={name="StarUpTipsWindow"}
WindowMsgEnum.CardWindow={BREACH_UP=1,PLAY_GROW_UP_VOICE=2,CHANGE_CLOTHES=3}
BUBBLE_TYPE_ENUM={QUALITY=1,GRADE=2}
-- Higher level slots also query the unrelated daily-task collection at login.
DailyTaskService={GetCommonTaskInfoReq=function()
  Net.Send("GetCommonTaskInfoReq", {refreshStamp=0})
end}
Net.AddListener("GetCommonTaskInfoRsp",function(msg) assert(#msg.taskList==0) end)
CardStarUpWindow={ShowCheckEffect=function() end}
local preference = '{"card_hint":"1"}'
local parsed
SettingUtil.ParseSetting = function(value) parsed = value end
login.OnShowAnimationEnd()
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess,logs())
CardMgr.InitData(id)
assert(card().skill2Level[41011101] and card().skill2Level[41013101]==1)
if mode=="tap" then
  if not restart then
    ActorService.SaveSettingsReq(preference)
    flush()
    reject("SaveSettingsReq",{settings='{"card_hint":{"other":0}}'})
    local attack = card().attributes[ProtoEnum.ATTR_ID.ATK]
    gain(100)
    assert(card().level == 2 and card().attributes[ProtoEnum.ATTR_ID.ATK] >= attack)
    gain(230)
  else assert(parsed == preference) end
  assert(card().level==4 and count(21010001)==4670 and count(21000003)==4670)
elseif mode=="breach" then
  if not restart then
    reject("LevelupCardReq",{cardId=id,itemUid2Count={[103]=831}})
    gain(830)
    assert(card().level==30)
    reject("LevelupCardReq",{cardId=id,itemUid2Count={[103]=120}})
    CardService.QualityUpCardReq(id)
    flush()
    assert(card().level==31 and card().quality==1 and card().skill2Level[41019101]==1)
    assert(CardMgr.cardLevelUpData.level_show==1 and count(21030201)==0 and count(21020002)==0)
    gain(120)
    CardService.StarUpCardReq(id)
    flush()
    assert(card().grade == 1 and count(21070101)==4 and card().skill2Level[41014101]==1)
    CardService.MultiGradeUpCardReq(id)
    flush()
    CardService.LevelupCardSkillReq(id,41011101)
    flush()
    CardService.LevelupCardSkillReq(id,41001101)
    flush()
    reject("MultiGradeUpCardReq",{cardId=id})
    reject("LevelupCardSkillReq",{cardId=id,skillId=41011102})
  end
  assert(card().level==32 and card().quality==1 and card().grade==5 and count(21070101)==0)
  assert(card().gradeUpSkills[41013101]==2 and card().skill2Level[41011101]==2)
  assert(card().skill2Level[41001101]==1 and count(21040001)==0)
  assert(count(21000003)==96050 and count(21010001)==4050)
elseif mode=="fashion" then
  if not restart then
    reject("ChangeCardFashionReq",{cardId=id,fashionId=12001012})
    CardService.QualityUpCardReq(id)
    flush()
    assert(CardData.FashionIsContain(12001012))
    CardService.ChangeCardFashionReq(id,12001012)
    flush()
    ActorService.SetCardFashionShowReq({12001012})
    flush()
    reject("SetCardFashionShowReq",{showFashionIds={12001012,12001012}})
  end
  assert(card().level==71 and card().quality==2 and card().fashionId==12001012)
  assert(ActorData.GetActorInfo().showFashionIds[1]==12001012 and card().ownFashionIds[12001012])
elseif mode=="reject" then
  if not restart then
    reject("LevelupCardReq",{cardId=id,itemUid2Count={[103]=99}})
    reject("LevelupCardReq",{cardId=id,itemUid2Count={[102]=100}})
    reject("LevelupCardReq",{cardId=id,itemUid2Count={[103]=-1}})
    reject("QualityUpCardReq",{cardId=id})
    reject("GradeUpCardReq",{cardId=id})
    reject("ChangeCardFashionReq",{cardId=id,fashionId=12001041})
    reject("LevelupCardSkillReq",{cardId=id,skillId=41011101})
  end
  assert(card().level==1 and card().grade==0 and count(21000003)==5000 and count(21010001)==5000)
end
assert(card().cardUid==1 and CardMgr.cardInfoData.cardUid==1)
clean()
