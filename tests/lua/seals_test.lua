local case, login, menu, drain, root, read, waiter = ...
local level, phase = case:match("packed%-seals%-(%d+)%-(%a+)")
level = tonumber(level)
local path = root.."profile.json"
local function flush()
  drain()
  local log = read(root.."diagnostics/lua.log")
  assert(#waiter.waitMsgTable == 0 and not log:find("dispatch%-error") and not log:find("encode%-error")
    and not log:find("refresh%-error") and not log:find("push%-unknown"), log)
end
local function reject(name, params)
  local bytes, failed = read(path), false
  Net.Send(name,params,nil,function() failed=true end)
  flush()
  assert(failed and bytes == read(path), name)
end
local function row(job) return assert(SealData.GetEquippedSealsInfoByJob(job or 2)) end
local function count(item) return ActorData.GetItemCount(item) end
local function power(id) return CardData.GetCardDataById(id).power end
local function ids(...)
  local equipped = row().sealIds
  assert(#equipped == select("#",...), table.concat(equipped,","))
  for i,id in ipairs({...}) do assert(equipped[i]==id) end
end
local base, better, def, hp = 21172101, 21172102, 21172201, 21172301
local a,b,other = 10000101,10000106,10000118
local function checkFinal()
  ids(better,def)
  assert(count(base)==3 and count(better)==2 and count(def)==1 and count(hp)==1)
  if level==40 then
    assert(row().bigSealQuality==1 and row().bigSealLevel==16)
    assert(count(21000512)==0 and count(21000521)==0)
  else
    assert(row().bigSealQuality==0 and row().bigSealLevel==0)
  end
end
-- This unrelated service joins the original login queue on high-level slots.
DailyTaskService={GetCommonTaskInfoReq=function()
  Net.Send("GetCommonTaskInfoReq",{refreshStamp=0})
end}
Net.AddListener("GetCommonTaskInfoRsp",function(msg) assert(#msg.taskList==0) end)
login.OnShowAnimationEnd()
if phase=="play" and level==40 then menu.create("Other") end
menu.click("slot-1")
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess,read(root.."diagnostics/lua.log"))
if phase == "restart" then checkFinal() return end
for _,job in ipairs({1,2,4,5}) do
  assert(row(job).job==job and #row(job).sealIds==0)
  assert(row(job).bigSealLevel==(level==40 and 1 or 0) and row(job).bigSealAddUpLevel==0)
end
reject("SealBigAddUpReq",{job=2})
reject("SealBigQualityUpReq",{job=2})
if level<40 then reject("SealBigLevelupReq",{job=2,toLevel=2}) end
if level<30 then
  reject("WearSealReq",{job=2,sealIds={base}})
  reject("CompositeSealReq",{sealId=base,count=2})
  return
end

local pa, pb, pc = power(a),power(b),power(other)
for _,invalid in ipairs({{job=3,sealIds={base}}, {job=2,sealIds={base,better}},
    {job=2,sealIds={21171101}}, {job=2,sealIds={base,base}}, {job=2,sealIds={21000003}},
    {job=2,sealIds={base},bigSealLevel=50}, {job=2,sealIds={21172109}}}) do
  reject("WearSealReq",invalid)
end
local updated = false
SealMgr.EquipSeal(2,base,function(msg)
  assert(msg.wearInfo.job==2 and count(base)==6 and SealMgr.IsEquipped(2,1)==base)
  assert(power(a)>pa and power(b)>pb and power(other)==pc)
  updated = true
end)
flush()
assert(updated)
ids(base)
-- SealMgr modifies its cached list optimistically, before the wallet can reject.
local bytes = read(path)
SealMgr.EquipSeal(2,21172109)
flush()
assert(bytes==read(path))
ids(base)
-- Two actions queued in one frame both use the same mutable client list.
SealMgr.EquipSeal(2,hp)
SealMgr.EquipSeal(2,def)
flush()
ids(base,def,hp)
assert(count(hp)==0 and count(def)==1)
SealMgr.EquipSeal(2,better)
flush()
ids(better,def,hp)
assert(count(base)==7 and count(better)==0)
reject("TakeoffSealReq",{job=2,sealId=base})
SealService.TakeoffSealReq(2,hp)
flush()
ids(better,def)
assert(count(hp)==1)
SealService.TakeoffSealReq(2,0)
flush()
ids()
assert(count(better)==1 and count(def)==2 and power(a)==pa and power(b)==pb)
local sequence = Net.msgSequence
SealService.EquipSealReq(2,{better,def})
flush()
local prev = read(path)
Net.Send("WearSealReq",{job=2,sealIds={better,def}},nil,nil,sequence,true)
flush()
assert(prev==read(path) and count(better)==0)
reject("CompositeSealReq",{sealId=better,count=2})
reject("CompositeSealReq",{sealId=base,count=1})
local shown = false
SealService.CompositeSealReq(base,4,false,function(msg)
  local item=msg.gainItems[1]
  assert(#msg.gainItems==1 and item.itemId==better and item.count==2 and count(better)==2)
  shown=true
end)
flush()
assert(shown and count(base)==3 and count(21000003)==498000)
SealService.CompositeSealReq(21172106,4,true)
flush()
assert(count(21000023)==0 and count(21172107)==2 and count(21000003)==496000)
if level==40 then
  reject("SealBigLevelupReq",{job=2,toLevel=16})
  reject("SealBigLevelupReq",{job=2,toLevel=0})
  reject("SealBigLevelupReq",{job=2,toLevel=1})
  reject("SealBigLevelupReq",{job=1,toLevel=2})
  SealService.MainSealLevelUpReq(2,2)
  flush()
  assert(row().bigSealLevel==2 and count(21000502)==24500)
  local expense=0
  for i=1,14 do
    local cost=SealData.GetMainSealLevelUpConfig(2,i).cost
    expense=expense+tonumber(cost[1]:match(":(%d+)$"))
  end
  SealService.MainSealLevelUpReq(2,15)
  flush()
  assert(row().bigSealLevel==15 and count(21000502)==25000-expense)
  assert(count(21000003)==496000-expense)
  reject("SealBigLevelupReq",{job=2,toLevel=16})
  SealService.MainSealBreakthroughReq(2)
  flush()
  assert(row().bigSealLevel==15 and row().bigSealQuality==1)
  assert(count(21000003)==446000-expense)
  reject("SealBigQualityUpReq",{job=2})
  SealService.MainSealLevelUpReq(2,16)
  flush()
  assert(count(21000502)==25000-expense-750)
end
checkFinal()
if level==40 then
  local committed = read(path)
  menu.attach()
  menu.click("manage-saves")
  menu.click("slot-2")
  menu.choose()
  menu.click("confirm")
  login.OnShowAnimationEnd()
  flush()
  ids()
  assert(read(path)==committed and row().bigSealLevel==0 and count(base)==0)
  assert(not next(SealData.GetAllSeals() or {}))
end
