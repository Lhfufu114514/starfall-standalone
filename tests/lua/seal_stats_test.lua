-- Exercise D415's own UI and combat calculators, including its hidden
-- amplification arithmetic, without changing the feature gate or any save.
package.path = "runtime/?.lua;" .. arg[1] .. "/?.lua;" .. package.path
local json = require("StandaloneJson")
local growth = require("StandaloneGrowth")
local parser = require("Protoc")
local pb, protoc = dofile("tests/lua/music_host_pb.lua")(parser.new())
package.loaded.pb, package.loaded.Protoc = pb, protoc
Proto = require("Proto")
protoc:load(Proto.Schema)
pb.option("use_default_values")
TableData = require("TableData")
function ld() end
function Split(text, delimiter)
  local fields = {}
  for field in text:gmatch("[^"..delimiter.."]+") do fields[#fields+1]=field end
  return fields
end
GetAddAttrList = dofile("tests/lua/host_attributes.lua")
function SimpleCopy(t)
  local result = {}
  for key,value in pairs(t) do result[key]=value end
  return result
end
function MergeTable(t,src)
  for id,row in pairs(src) do
    local old=t[id]
    t[id]={value=row.value+(old and old.value or 0), valuePer=row.valuePer+(old and old.valuePer or 0)}
  end
end
local handlers = {}
Net = {AddListener=function(name, handler) handlers[name]=handler end}
require("ActorData")
require("CardData")
SealData = require("SealData")
require("SealService")
local function wire(name, body) return pb.decode(name, pb.encode(name,body)) end
local function setUI(row)
  local wear=SimpleCopy(row)
  wear.uin, wear.job = 10001, 2
  handlers.GetSealWearInfoRsp(wire("GetSealWearInfoRsp",{wearInfos={wear}}))
end
local shared = {badges=require("StandaloneBadges")}
local input = assert(io.open("config/local-seed.json","rb"))
local p = json.decode(input:read("a"))
input:close()
p.actor.level, p.actor.activeHandBookGrowId = 40, 24040103
local hp, atk, def = 40000102, 40000103, 40000104
local first, second = 10000101, 10000111
p.cards[#p.cards+1]={cardId=second,cardUid=999,level=1,quality=0,grade=0,exp=0}
assert(TableData.GetConfig(first,"BaseCard").type==2 and TableData.GetConfig(second,"BaseCard").type==2)
local badge = assert(shared.badges.grant(p,21080011,1,function() return 900 end,json))[1]
badge.wearCardId = first
local baseline = {}
for _, row in ipairs(p.cards) do
  local card, stats = growth.card(p,row.cardId,shared)
  baseline[row.cardId]={card=card,stats=stats}
end
assert(#baseline[first].card.badgeAttributes>0)
local original, fashions = growth.project(p,shared)
growth.start(shared,{profile=p,revision=1},original,fashions)
ActorData.SaveCardData(wire("GetAllCardsRsp",{cardList=original,syncKey=1}))

-- Read this fixture's combat tuples independently from the D415 SealData
-- cache so projection errors cannot be hidden by reusing a cached display.
shared.seals={combat=function(profile)
  local row=profile.seals["2"]
  return row.sealIds,{table.concat({2,row.bigSealLevel,row.bigSealQuality,row.bigSealAddUpLevel},":")}
end}
local revision=1
local function check(row, expected, changes)
  revision=revision+1
  local profile=SimpleCopy(p)
  profile.seals={["2"]=row}
  setUI(row)
  local cards, owned=growth.project(profile,shared)
  local notified={}
  growth.sync({profile=profile,revision=revision},cards,owned,shared,function(name,notice)
    assert(name=="CardUpdateNotify")
    local msg=wire(name,notice)
    assert(msg.syncKey==revision and #msg.delCardUidList==0)
    for _,card in ipairs(msg.addCardList) do
      assert(not notified[card.cardId])
      notified[card.cardId]=true
    end
    ActorData.UpdateCard(msg)
  end)
  for _,card in ipairs(cards) do
    local id=card.cardId
    local sameJob=id==first or id==second
    assert((notified[id] or false)==(sameJob and changes))
    local base=baseline[id]
    local display=CardData.GetCardDataById(id)
    local shown=CardData.GetSealAddAttribute(id)
    local _, stats=growth.card(profile,id,shared)
    local total=0
    for key,value in pairs(stats) do
      local extra=sameJob and (expected[key] or 0) or 0
      if key==ProtoEnum.ATTR_ID.HP then
        assert(value==stats[hp]) -- D415 initializes current HP from final max HP.
      else
        assert(value==base.stats[key]+extra, "wrong combat stat "..id.."/"..key)
      end
      assert((shown[key] or 0)==extra, "wrong UI stat "..id.."/"..key)
      assert(display.attributes[key]==base.card.attributes[key], "modifier leaked into base attributes")
      total=total+value*TableData.GetConfig(key,"BaseAttribute").power
    end
    assert(display.power==total//10000 and card.power==display.power)
  end
end
local function state(level, quality, amp)
  return {sealIds={21172101,21172201,21172301},bigSealLevel=level,bigSealQuality=quality,bigSealAddUpLevel=amp}
end
check(state(0,0,0),{[hp]=320,[atk]=60,[def]=20},true)
check(state(10,0,0),{[hp]=595,[atk]=102,[def]=35},true)
check(state(15,1,0),{[hp]=815,[atk]=123,[def]=47},true)
check(state(15,1,1),{[hp]=847,[atk]=129,[def]=49},true)
check(state(15,1,1),{[hp]=847,[atk]=129,[def]=49},false)
-- Same displayed stats, newly ordered slots. The current job still refreshes.
local reordered=state(15,1,1)
reordered.sealIds={21172301,21172201,21172101}
check(reordered,{[hp]=847,[atk]=129,[def]=49},true)
check({sealIds={},bigSealLevel=0,bigSealQuality=0,bigSealAddUpLevel=0},{},true)

-- Repeat the threshold checks using the actual persisted-state projection.
-- An old slot with no row opens main level 1 at 40. The disabled 999 gate
-- cannot confer amplification even when handed an invalid imported row.
shared.seals=require("StandaloneSeals")
local function actual(level, row, expectedHp, expectedAtk)
  local profile=SimpleCopy(p)
  profile.actor=SimpleCopy(p.actor)
  profile.actor.level=level
  profile.seals=row and {["2"]=row} or nil
  local card,stats=growth.card(profile,first,shared)
  assert(stats[hp]-baseline[first].stats[hp]==expectedHp)
  assert(stats[atk]-baseline[first].stats[atk]==expectedAtk)
  assert(card.attributes[hp]==baseline[first].card.attributes[hp])
end
actual(29,state(0,0,0),0,0)
actual(30,state(0,0,0),320,60)
actual(39,state(0,0,0),320,60)
actual(40,nil,110,21)
actual(40,state(0,0,0),430,81)
actual(40,state(15,1,0),815,123)
actual(40,state(15,1,1),815,123)
print("SEAL_STATS_OK")
