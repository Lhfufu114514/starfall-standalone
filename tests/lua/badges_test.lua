local reference, root, case = table.unpack(arg)
package.path = "runtime/?.lua;" .. reference .. "/?.lua;" .. package.path
if package.config:sub(1, 1) == "\\" then
  local python = assert(os.getenv("PACKED_STORE_TEST_PYTHON"))
  os.rename = function(source, destination)
    return os.execute(('""%s" "tests/test_packed_store.py" --replace "%s" "%s""'):format(
      python, source, destination))
  end
end
local Json = require("StandaloneJson")
local Badges = require("StandaloneBadges")
local Bootstrap = require("StandaloneBootstrap")
local Items = require("StandaloneItems")
local Wallet = require("StandaloneWallet")
local Store = require("PackedStore")
TableData = require("TableData")
Proto = require("Proto")
local pb, protoc = dofile("tests/lua/music_host_pb.lua")(require("Protoc").new())
protoc:load(Proto.Schema)
pb.option("use_default_values")
local function roundtrip(name, result)
  return pb.decode(name, pb.encode(name, result))
end
COMMON_ITEM_ID = {GAME_COIN=21000003}
math.randomseed(37)

local function read(path)
  local file = assert(io.open(path, "rb"))
  local bytes = assert(file:read("a"))
  assert(file:close())
  return bytes
end
local seed = Json.decode(read("config/local-seed.json"))
seed.actor.level = 15
local first, second = seed.cards[1].cardId, seed.cards[2].cardId
local high = 9007199254740993
if case == "boxes" then
  for i, id in ipairs({21090007,21090055,21090005,21090055}) do
    table.insert(seed.items, {uin=seed.actor.uin, itemUid=200+i, itemId=id,
      count=3, expireStamp=i==4 and 9000 or 0})
  end
end
seed.items[2].count = 400000
for index, id in ipairs({21010104, 21000063, 21010101, 21010102}) do
  table.insert(seed.items, {uin=seed.actor.uin, itemUid=high+index, itemId=id,
    count=index == 2 and 2 or 300, expireStamp=0})
end
local store = Store.new(root, Json, seed, nil, Badges.valid)
local snap = assert(store:load())

local function amount(id)
  return Items.count(snap.profile.items, id)
end
local function copy(t)
  return Json.decode(Json.encode(t))
end
local function sum(values)
  local n = 0
  for _, level in pairs(values) do n = n + level end
  return n
end

local function distinct(b)
  local function key(id)
    return TableData.GetConfig(id,"BaseBadgeAttribute").value:match("^(%d+:%d+):")
  end
  for _, id in ipairs(b.viceAttributes) do assert(key(id)~=key(b.mainAttribute)) end
end

if case == "config" then
  local strings = {"40000103:1:1200", "", "40000316:-18:0"}
  local card = roundtrip("CardInfo", {badgeAttributes=strings})
  assert(table.concat(card.badgeAttributes, "|")==table.concat(strings, "|"))
  local counts = {0,0,0}
  local draft = copy(seed)
  local function weight(pool)
    local total = 0
    for _, text in ipairs(pool) do
      local key, value = text:match("^(%d+):(%d+)$")
      assert(TableData.GetConfig(tonumber(key), "BaseBadgeAttribute"))
      total = total + tonumber(value)
    end
    return total
  end
  for id, base in pairs(TableData.GetTable("BaseBadge")) do
    assert(weight(base.main_attribute) == (base.type == 3 and 90 or 100))
    assert(weight(base.vice_attribute) == 910 and #base.vice_attribute == 12)
    counts[base.type] = counts[base.type] + 1
    local row = assert(Badges.grant(draft, id, 1, function() return high + 10 + #draft.badges end, Json))[1]
    assert(#row.viceAttributes == base.vice_initial_num and row.isNew and not row.locked)
    distinct(row)
    row.wearCardId = first
    assert(#Badges.project(draft, {cardId=first}).badgeAttributes > 0)
    row.wearCardId = 0
  end
  assert(counts[1] == 48 and counts[2] == 48 and counts[3] == 48 and Badges.valid(copy(draft), Json))
  local rules = {excludeMain=true,select=function(pool, excluded)
    if #pool==1 then return 40005601 end
    assert(excluded["40005701"])
    for _, id in ipairs({40005704,40005702,40005703,40005705}) do
      if not excluded[tostring(id)] then return id end
    end
  end}
  local attack = assert(Badges.grant(draft,21080041,1,function() return high+200 end,Json,rules))[1]
  assert(attack.viceAttributes[1]==40005704)
  assert(not Badges.grant(draft, 21080041, 1500, error, Json))
  assert(not Badges.grant(draft, 1, 1, error, Json))
  local shared = {wallet=Wallet, items=Items}
  local chosen, fixed = 0, 0
  local watermark = high+300
  local function allocate() watermark=watermark+1 return watermark end
  for id, definition in pairs(TableData.GetTable("BaseItem")) do
    if type(definition.effect_value)=="string" and definition.effect_value:match("^3:2108") then
      local request = {itemUid=allocate(), count=1}
      local n
      if definition.type==ProtoEnum.ITEM_TYPE.CHOSEN_PACKAGE then
        request.params, chosen, n = "2", chosen+1, 1
      else
        fixed, n = fixed+1, 3
      end
      table.insert(draft.items,{itemId=id,itemUid=request.itemUid,uin=seed.actor.uin,count=1})
      local response = assert(Badges.useItem(draft,request,shared,allocate,12345,Json))
      assert(#response.items==n)
    end
  end
  assert(chosen==48 and fixed==13 and Badges.valid(copy(draft),Json))
  print("BADGES_OK " .. case)
  return
end

local defs = {21080041,21080042,21080043,21080231,21080011}
if case ~= "resume" and case ~= "confirm" then
  snap = assert(store:transact(snap.revision, "reward", {}, function(draft, allocate)
    for _, id in ipairs(defs) do assert(Badges.grant(draft, id, 1, allocate, Json)) end
    return {first=1}
  end))
  assert(snap.profile.badges[1].badgeUid == high+5)
end
local a, b, c, d, e = high+5, high+6, high+7, high+8, high+9

-- The service, cached actor and filter code are original fixed references.
-- The window toolkit and the dispatcher boundary are host fixtures.
local listeners = {}
Net = {AddListener=function(name, callback) listeners[name] = callback end}
local broadcasts = 0
UIMgr = {SendWindowMessage=function() end, IsWindowOpen=function() return false end,
  SendBroadcastMessage=function() broadcasts = broadcasts + 1 end}
WinResConfig = {BadgeWindow={name="badges"}, BadgeDecomposeWindow={name="recycle"}}
WindowMsgEnum = {BadgeWindow={},Common={E_MSG_BADGE_UPDATE=85}}
RedDotMgr = {UpdateNode=function() end}
RED_DOT_DATA_TYPE = {}
local popup
GetItemTips = require("GetItemTips")
WinResConfig.GetItemTipsWindow = {name="GetItemTipsWindow"}
function OpenWindow(name, _, list, notSort, done)
  assert(name==WinResConfig.GetItemTipsWindow.name and #list>0)
  popup = list
  if done then done() end
end
table.getLen = function(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
table.contain = function(t, id) for i,v in ipairs(t) do if v == id then return true,i end end end
function MergeTable(target, source)
  for k,v in pairs(source) do target[k] = v end
end
function SimpleCopy(value)
  local target = {}
  MergeTable(target, value)
  return target
end
function Split(value, separator)
  local t = {}
  for part in value:gmatch("[^"..separator.."]+") do t[#t+1] = part end
  return t
end
GetAddAttrList = dofile("tests/lua/host_attributes.lua")
require("ActorData")
require("ActorService")
require("CardData")
require("BadgeData")
require("BadgeService")
require("BagService")
local Growth = require("StandaloneGrowth")
local shared = {wallet=Wallet,items=Items,badges=Badges,energy={settle=function() return true end}}
shared.card = function(p, id) return Growth.card(p, id, shared) end
Growth.start(shared, snap, Growth.project(snap.profile, shared))
local session = {}
function session:transact(key, params, apply)
  local saved, reason = store:transact(snap.revision, key, params, apply, snap.session)
  if saved then snap = saved end
  return saved, reason
end
local function bind()
  local replies = {}
  Bootstrap.bind(replies, snap, Json, {Badges}, shared)
  return replies
end
ActorData.SaveBadgeData(roundtrip("GetAllBadgesRsp", bind().GetAllBadgesReq()))
local function main()
  return read(root .. "/StarfallStandalone/profile.json")
end
local seq = 0
local function send(action, params, expected, sequence, lost)
  seq = seq + 1
  local before = main()
  local result, code, _, saved = bind()[action.."Req"](params, {session=session, sequence=sequence or seq, now=12345})
  if expected then
    assert(not result and code == expected and main() == before, action.." error: "..tostring(code))
    return
  end
  assert(result and not code, action.." failed: "..tostring(code))
  if saved.replayed then assert(main() == before) end
  if action == "UseItem" then
    local cards, fashions = Growth.project(snap.profile, shared)
    Growth.sync(snap, cards, fashions, shared, function(name, payload)
      assert(name == "NewBadgeNotify")
      listeners[name](roundtrip(name, payload))
    end)
  end
  result = roundtrip(action.."Rsp", result)
  if not lost then listeners[action.."Rsp"](result) end
  return result
end
local function info(uid)
  return assert(ActorData.GetBadgeInfoByUid(uid))
end
local function grantExp(uid, materialUid, count, expected, sequence)
  return send("LevelupBadge", {badgeUid=uid,itemUid2Count={[materialUid]=count}}, expected, sequence)
end
local function wear(cardId, uids, expected)
  return send("WearBadge", {cardId=cardId,badgeUidLst=uids}, expected)
end

if case == "stages" then
  -- Exercise every configured destination, including exact XP and the
  -- weakest and strongest materials. The transaction tests below also
  -- cover disk and receipt behavior, so this loop uses private drafts.
  local actions = {}
  Badges.bind({},snap.profile,function(name,apply) actions[name] = apply end, Json,shared)
  local uid = high+100
  local function allocate() uid=uid+1 return uid end
  local stages = 0
  for _, id in ipairs({21080011,21080021,21080031,21080041}) do
    local draft = copy(seed)
    local base = TableData.GetConfig(id,"BaseBadge")
    local badge = assert(Badges.grant(draft,id,1,allocate,Json))[1]
    badge.wearCardId = first
    Items.find(draft.items,high+3).count = 1000
    local count, upgrades = base.vice_initial_num, 0
    local power = shared.card(draft,first).power
    for lv = 1,base.level_max do
      local step = base.grow_model_id*1000+lv
      local needed = TableData.GetConfig(step-1,"BaseBadgeLevelUp").next_exp-badge.exp
      local req = {badgeUid=badge.badgeUid,itemUid2Count={[high+3]=(needed+99)//100}}
      assert(actions.LevelupBadgeReq(draft,req,nil,allocate,12345))
      local kind = TableData.GetConfig(step,"BaseBadgeLevelUp").vice_type
      if kind==1 then count=count+1 elseif kind==2 then upgrades=upgrades+1 end
      distinct(badge)
      assert(badge.level==lv and #badge.viceAttributes==count and sum(badge.attributeLevels)==lv+upgrades)
      assert(Badges.valid(copy(draft),Json))
      local projection = shared.card(draft,first)
      assert(projection.power>power and projection.badgeId2Levels[id]==lv)
      power, stages = projection.power, stages+1
    end
  end
  assert(stages==36)
  local draft = copy(seed)
  local old = assert(Badges.grant(draft,21080041,1,allocate,Json))[1]
  old.viceAttributes[1] = 40005701
  old.attributeLevels = {[tostring(old.mainAttribute)]=0}
  for _, id in ipairs(old.viceAttributes) do old.attributeLevels[tostring(id)]=0 end
  assert(Badges.valid(copy(draft),Json))
  local req = {badgeUid=old.badgeUid,itemUid2Count={[high+1]=73}}
  assert(actions.LevelupBadgeReq(draft,req,nil,allocate,12345))
  assert(old.attributeLevels["40005701"]==0)
  -- Simulate a conflict with a previously earned point.
  for k,v in pairs(old.attributeLevels) do
    if k~=tostring(old.mainAttribute) and v>0 then
      old.attributeLevels[k],old.attributeLevels["40005701"]=v-1,1
      break
    end
  end
  assert(Badges.valid(copy(draft),Json))
  assert(actions.ResetBadgeReq(draft,{badgeUid=old.badgeUid},nil,allocate,12345))
  assert(old.resetViceAttributeLevels["40005701"]==1 and Badges.valid(copy(draft),Json))
  assert(actions.ConfirmResetBadgeReq(draft,{badgeUid=old.badgeUid,replace=true}))
  assert(old.attributeLevels["40005701"]==1 and old.viceAttributes[1]==40005701)
elseif case == "boxes" then
  local function open(uid, count, index, err, sequence)
    local sent
    Net.Send = function(name, request)
      assert(name == "UseItemReq")
      sent = send("UseItem",request,err,sequence)
    end
    BagService.UseItemReq(uid,count,index)
    return sent
  end
  open(201,1,4,"INVALID_ITEM")
  open(201,1,"01","INVALID_ITEM")
  open(203,1,1,"INVALID_ITEM")
  open(204,1,nil,"ITEM_NOT_EXIST")
  open(202,1,1,"INVALID_ITEM")
  open(202,4,nil,"ITEM_NOT_ENOUGH")
  open(202,500,nil,"BADGE_FULL")
  local chosen = open(201,2,3,nil,51)
  local one, another = chosen.items[1].item, chosen.items[2].item
  assert(#chosen.items==2 and one.itemId==21080043 and one.uid~=another.uid and one.count==1)
  assert(one.tupleType==3 and info(one.uid).isNew and amount(21090007)==1)
  GetItemTips.Show(chosen.items)
  assert(#popup==2 and popup[1].uid~=popup[2].uid and popup[1].count==1 and popup[2].count==1)
  local replay = open(201,2,3,nil,51)
  assert(replay.items[1].item.uid==one.uid and #snap.profile.badges==7 and broadcasts==1)
  local fixed = open(202,1,nil)
  assert(#fixed.items==3 and #snap.profile.badges==10 and broadcasts==2)
  local uids = {}
  for i, reward in ipairs(fixed.items) do
    uids[i] = reward.item.uid
    assert(info(uids[i]).badgeId==21080230+i)
  end
  assert(ActorData.GetBadgeSyncKey()==snap.revision)
  assert(#wear(first,uids).cardInfos[1].badgeSuitIds==2)
elseif case == "equip" then
  BadgeData.InitScreeningData()
  BadgeData.InitSortData()
  BadgeData.SuitId = {40008001}
  BadgeData.StarNum[4] = true
  BadgeData.MainAttribute = {TableData.GetConfig(info(a).mainAttribute, "BaseBadgeAttribute").type}
  BadgeData.ViceAttribute = {TableData.GetConfig(info(a).viceAttributes[1], "BaseBadgeAttribute").type}
  assert(#BadgeData.GetDefaultScreeningResult(1) == 1)
  send("ClearBadgeNewTag",{badgeUidLst={a},clearAll=false})
  assert(not info(a).isNew and info(b).isNew)
  send("ClearBadgeNewTag",{clearAll=true})
  assert(not info(b).isNew)
  local bare = shared.card(snap.profile,first)
  do
    local sample = copy(snap.profile)
    sample.badges[1].wearCardId = first
    sample.actor.activeHandBookGrowId = 24040101
    local wearing, combat = shared.card(sample, first)
    local atk = ProtoEnum.ATTR_ID.ATK
    local book = CardData.GetAllHandBookAttrList(sample.actor.activeHandBookGrowId)
    assert(wearing.attributes[atk] == bare.attributes[atk] and book[atk] == 2)
    local before = CardData.CalculatorCardAttr(wearing, {})
    local stats = CardData.CalculatorCardAttr(wearing, {handBookGrowId=24040101})
    assert(stats[atk] == before[atk] + 2 and combat[atk] == stats[atk])
    sample.badges[1].wearCardId = 0
    local unarmed, plainCombat = shared.card(sample, first)
    assert(plainCombat[atk] == unarmed.attributes[atk] + 2)
  end
  local two = wear(first,{a,b}).cardInfos[1]
  assert(two.power > bare.power)
  local total, weights = 0, TableData.GetTable("BaseAttribute")
  for id, value in pairs(CardData.CalculatorCardAttr(two, {})) do total=total+value*weights[id].power end
  assert(two.power==total//10000)
  assert(two.badgeSuitIds[1] == 40007001 and not two.badgeSuitIds[2])
  local three = wear(first,{a,b,c}).cardInfos[1]
  assert(three.badgeSuitIds[2] == 40007002 and three.badgeId2Levels[21080041] == 0)
  assert(#BadgeData.GetDefaultScreeningResult(1,nil,false,true) == 0)
  assert(#ActorData.GetCardList()[1].wearBadgeUids == 3)
  wear(second,{a},"BADGE_HAS_WEAR")
  wear(second,{d,e},"INVALID_BADGE")
  wear(second,{d,d},"INVALID_BADGE")
  wear(777,{d},"INVALID_BADGE")
  wear(second,{e})
  local switch = {cardId1=first,cardId2=second,badgeTypes={1,3}}
  local rsp = send("SwitchBadge",switch)
  assert(#rsp.cardInfos == 2 and #rsp.badgeInfos == 3)
  assert(info(a).wearCardId == second and info(c).wearCardId == second and info(e).wearCardId == first)
  send("SwitchBadge",{cardId1=first,cardId2=second,badgeTypes={1,1}},"INVALID_BADGE")
  assert(#wear(first,{d}).badgeInfos == 2 and info(e).wearCardId == 0)
  send("TakeoffBadge",{cardId=second,badgeUidLst={d}},"BADGE_NOT_WEAR")
  assert(#send("TakeoffBadge",{cardId=first,badgeUidLst={d,b}}).cardInfo.wearBadgeUids == 0)
  assert(info(b).wearCardId == 0 and info(d).wearCardId == 0)
elseif case == "recycle" then
  send("SetBadgeLockState",{badgeUid=d,locked=true},nil,60,true)
  send("DecomposeBadge",{badgeUidLst={a,d}},"BADGE_NO_DECOMPOSE")
  wear(first,{d})
  send("SetBadgeLockState",{badgeUid=d,locked=false})
  send("SetBadgeLockState",{badgeUid=d,locked=true},nil,60)
  assert(not info(d).locked)
  send("DecomposeBadge",{badgeUidLst={a,d}},"BADGE_NO_DECOMPOSE")
  grantExp(d,102,1,"INVALID_ITEM")
  grantExp(d,high+1,301,"ITEM_NOT_ENOUGH")
  grantExp(d,high+1,math.maxinteger,"INVALID_ITEM")
  local raised = grantExp(d,high+1,3,nil,70)
  assert(raised.cardInfo.badgeId2Levels[21080231] == 4)
  assert(info(d).exp == 440 and #info(d).viceAttributes == 4 and info(d).costGold == 3000)
  distinct(info(d))
  assert(sum(info(d).attributeLevels) == 5 and info(d).attributeLevels[info(d).mainAttribute] == 4)
  grantExp(d,high+1,3,nil,70)
  grantExp(d,high+1,2,"OPERATION_CONFLICT",70)
  assert(amount(21000003)==397000 and amount(21010104)==297)
  send("TakeoffBadge",{cardId=first,badgeUidLst={d}})
  send("DecomposeBadge",{all=true},"BADGE_NO_DECOMPOSE")
  send("DecomposeBadge",{badgeUidLst={d,d}},"BADGE_NO_DECOMPOSE")
  local params = {all=true,badgeUidLst={d}}
  local gain = send("DecomposeBadge",params,nil,71)
  assert(#gain.delBadgeUidLst==1 and not ActorData.GetBadgeInfoByUid(d))
  assert(#popup==#gain.gainItems)
  local seen = {}
  for _, item in ipairs(gain.gainItems) do
    assert(item.tupleType==1 and not seen[item.uid])
    assert(Items.find(snap.profile.items, item.uid).itemId==item.itemId)
    seen[item.uid] = true
  end
  assert(next(seen))
  assert(amount(21000003)==399400 and #snap.profile.badges==4)
  assert(amount(21010104)==299 and amount(21010101)==301)
  send("DecomposeBadge",params,nil,71)
  send("DecomposeBadge",params,"BADGE_NO_DECOMPOSE")
  send("SetBadgeLockState",{badgeUid=d,locked=true},"INVALID_BADGE",60)
  grantExp(d,high+1,3,"INVALID_BADGE",70)
  assert(not ActorData.GetBadgeInfoByUid(d) and #snap.profile.badges==4)
  assert(amount(21000003)==399400)
elseif case == "validation" then
  local function invalid(change)
    local profile = copy(snap.profile)
    change(profile.badges)
    assert(not Badges.valid(profile, Json))
  end
  invalid(function(list) list[1].badgeUid = b end)
  invalid(function(list) list[1].badgeUid = high+1 end)
  invalid(function(list) list[1].wearCardId = 999 end)
  invalid(function(list) list[1].wearCardId, list[4].wearCardId = first,first end)
  invalid(function(list) list[1].viceAttributes[2] = list[1].viceAttributes[1] end)
  invalid(function(list) list[1].attributeLevels["999"] = 0 end)
  invalid(function(list) list[1].attributeLevels[tostring(list[1].mainAttribute)] = 9 end)
  invalid(function(list) list[1].resetViceAttributeLevels["1"] = 0 end)
  send("ResetBadge",{badgeUid=a},"INVALID_BADGE")
  send("ConfirmResetBadge",{badgeUid=a,replace=true},"INVALID_BADGE")
  grantExp(e,high+3,0,"INVALID_ITEM")
  grantExp(e,high+3,-1,"INVALID_ITEM")
  send("LevelupBadge",{badgeUid=e,itemUid2Count={[high+3]=1,[high+4]=0}})
  assert(info(e).level==0 and info(e).exp==100 and amount(21010102)==300)
  grantExp(e,high+1,4)
  assert(info(e).level==6 and #info(e).viceAttributes==4)
  distinct(info(e))
  send("ResetBadge",{badgeUid=e},"INVALID_BADGE")
  snap = assert(store:transact(snap.revision,nil,{},function(draft) draft.actor.level=14 return {} end))
  wear(first,{a},"INVALID_BADGE")
elseif case == "preview" then
  wear(first,{a})
  grantExp(a,high+1,73)
  assert(info(a).level==12 and sum(info(a).attributeLevels)==18)
  assert(info(a).exp==0 and amount(21000003)==400000-info(a).costGold)
  grantExp(a,high+1,1,"BADGE_LEVEL_MAX")
  local preview = send("ResetBadge",{badgeUid=a},nil,99,true)
  distinct(preview.info)
  assert(sum(preview.info.resetViceAttributeLevels)==6 and amount(21000063)==1)
  assert(not next(info(a).resetViceAttributeLevels))
elseif case == "resume" then
  local pending = info(a)
  assert(sum(pending.resetViceAttributeLevels)==6)
  local response = send("ResetBadge",{badgeUid=a},nil,99)
  assert(snap.replayed and amount(21000063)==1)
  for id,v in pairs(response.info.resetViceAttributeLevels) do assert(pending.resetViceAttributeLevels[id]==v) end
  send("ResetBadge",{badgeUid=a},"BADGE_RESET_PENDING")
  send("ConfirmResetBadge",{badgeUid=a,replace=false})
  assert(not next(info(a).resetViceAttributeLevels) and amount(21000063)==1)
  for id,v in pairs(pending.attributeLevels) do assert(info(a).attributeLevels[id]==v) end
  send("ResetBadge",{badgeUid=a},nil,100)
  assert(amount(21000063)==0)
elseif case == "confirm" then
  local pending = info(a)
  local response = send("ConfirmResetBadge",{badgeUid=a,replace=true},nil,101)
  assert(response.cardInfo.cardId == first and not next(info(a).resetViceAttributeLevels))
  for id,v in pairs(pending.resetViceAttributeLevels) do assert(info(a).attributeLevels[id]==v) end
  send("ConfirmResetBadge",{badgeUid=a,replace=true},nil,101)
  send("ResetBadge",{badgeUid=a},nil,100)
  assert(not next(info(a).resetViceAttributeLevels))
  send("ConfirmResetBadge",{badgeUid=a,replace=true},"INVALID_BADGE",102)
  send("ResetBadge",{badgeUid=a},"ITEM_NOT_ENOUGH",103)
else error(case) end
assert(Badges.valid(snap.profile, Json))
print("BADGES_OK " .. case)
