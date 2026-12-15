package.path = "runtime/?.lua;"..arg[1].."/?.lua;"..package.path
local Json = require("StandaloneJson")
local Seals = require("StandaloneSeals")
local Items = require("StandaloneItems")
local Wallet = require("StandaloneWallet")
TableData = require("TableData")
Proto = require("Proto")
local shared = {wallet=Wallet,items=Items}
local function copy(p) return Json.decode(Json.encode(p)) end
local function valid(p) return Seals.valid(copy(p),Json) end
local actions, replies, levels, ranks = {}, {}, 0, 0
local function collect(name, change) actions[name]=change end
local function allocate() error("Unexpected new inventory ID") end
local function exercise(action, p, params)
  return actions[action](p,params,{},allocate,100000)
end
local function costOf(costs, raw)
  for _, text in ipairs(raw) do
    local id,n = text:match("^1:(%d+):(%d+)$")
    id,n=tonumber(id),tonumber(n)
    costs[id]=(costs[id] or 0)+n
  end
end
for _, conf in pairs(TableData.GetTable("BaseSealJob")) do
  local job = conf.job
  local p = {actor={uin=10001,level=40},items=Json.array()}
  local budget, expected = 100000000, {}
  for _,id in ipairs({21000003,21000501,21000502,21000503,21000504,21000511,21000512,21000513,21000514,21000521}) do
    p.items[#p.items+1]={itemUid=#p.items+1,uin=10001,itemId=id,count=budget,expireStamp=0}
  end
  Seals.bind(replies,p,collect,Json,shared)
  local function reject(action, req)
    local bytes=Json.encode(p)
    local result, reason=exercise(action,p,req)
    assert(not result and reason and bytes==Json.encode(p))
  end
  local function getRow() return p.seals[tostring(job)] end
  local current = 1
  for quality, max in ipairs({15,30,45,75,105,135,180,225,270}) do
    local cap=TableData.GetConfig(conf.seal_big_id*1000+quality-1,"BaseSealBigQualityUp")
    assert(max==cap.level_max)
    local partial = copy(p)
    local partialBefore
    for _, item in ipairs(partial.items) do if item.itemId==21000003 then item.count=1 end end
    partialBefore=Json.encode(partial)
    assert(not exercise("SealBigLevelupReq",partial,{job=job,toLevel=max}))
    assert(partialBefore==Json.encode(partial))
    reject("SealBigLevelupReq",{job=job,toLevel=max+1})
    for level=current,max-1 do
      costOf(expected,TableData.GetConfig(conf.seal_big_id*1000+level,"BaseSealBigLevelUp").cost)
      levels=levels+1
    end
    assert(exercise("SealBigLevelupReq",p,{job=job,toLevel=max}))
    assert(getRow().bigSealLevel==max and getRow().bigSealQuality==quality-1 and valid(p))
    if quality<9 then
      costOf(expected,cap.cost)
      assert(exercise("SealBigQualityUpReq",p,{job=job}))
      assert(getRow().bigSealLevel==max and getRow().bigSealQuality==quality and valid(p))
      ranks=ranks+1
    end
    reject("SealBigQualityUpReq",{job=job})
    current=max
    for id,n in pairs(expected) do assert(Items.count(p.items,id)==budget-n) end
  end
  for _,bad in ipairs({{bigSealLevel=271},{bigSealLevel=1},{bigSealAddUpLevel=1},
      {bigSealQuality=9},{sealIds={21000001}},{sealIds={21172101,21172101}}}) do
    local invalid = copy(p)
    for k,v in pairs(bad) do invalid.seals[tostring(job)][k]=v end
    assert(not valid(invalid))
  end
end
assert(levels==1076 and ranks==32)
print("SEAL_CURVES_OK")
