local reference, root, case = table.unpack(arg)
package.path = "runtime/?.lua;" .. reference .. "/?.lua;" .. package.path
local Json = require("StandaloneJson")
local Wallet = require("StandaloneWallet")
local Items = require("StandaloneItems")
local Synthesis = require("StandaloneSealSynthesis")
TableData, Proto = require("TableData"), require("Proto")
local shared = {wallet=Wallet, items=Items}
local now, high = 2400, 9007199254740993
local coin, luckyItem, source = 21000003, 21000023, 21171104
local function stack(uid, id, count, expiry)
  return {itemUid=uid, itemId=id, uin=10001, count=count, expireStamp=expiry or 0}
end
local function profile(id, count)
  local items = Json.array()
  items[1] = stack(high,id,count)
  items[2] = stack(high+1,coin,10000)
  items[3] = stack(high+2,luckyItem,50)
  return {actor={uin=10001},items=items,cards=Json.array(),badges=Json.array()}
end
local function quantity(p, id)
  return Items.count(p.items,id,now)
end
local currentUid = high+20
local function allocate()
  currentUid = currentUid+1
  return currentUid
end
local function apply(p, id, n, lucky, rules)
  shared.sealRules = rules
  return Synthesis.apply(p,{sealId=id,count=n,useLucky=lucky},shared,allocate,now,Json)
end
local function noDraw() error("unexpected draw") end
local function rolls(list)
  local index = 0
  return {roll=function()
    index=index+1
    return assert(list[index],"too many draws")
  end}
end
local function assertGains(p, gains, expected)
  for _, item in ipairs(gains) do
    local stackRow = assert(Items.find(p.items,item.uid))
    assert(item.itemId==stackRow.itemId and item.tupleType==ProtoEnum.TUPLE_TYPE.ITEM)
    assert(item.count==expected[item.itemId] and item.count>0)
    expected[item.itemId]=nil
  end
  assert(next(expected)==nil)
end

if case=="tables" then
  local levels, terminal, enhanced = 0,0,0
  for id, row in pairs(TableData.GetTable("BaseSeal")) do
    local p = profile(id,6)
    assert(TableData.GetConfig(id,"BaseItem").type==ProtoEnum.ITEM_TYPE.SEAL)
    if row.level==10 then
      local result, code = apply(p,id,2,false,{roll=noDraw})
      assert(not row.next_seal_id and result==nil and code=="SEAL_LEVEL_MAX")
      terminal=terminal+1
    else
      levels=levels+1
      assert(row.cost_seal==2 and row.pro==10000-math.max(0,row.level-3)*1000)
      local destination = row.next_seal_id
      local result = assert(apply(p,id,6,false,rolls({row.pro,1,row.pro})))
      assertGains(p,result.gainItems,{[destination]=3})
      assert(quantity(p,id)==0 and quantity(p,destination)==3 and quantity(p,coin)==7000)
      assert(quantity(p,luckyItem)==50)
      if row.cost_lucky then
        enhanced=enhanced+1
        assert(row.pro+row.add_pro==10000)
        p=profile(id,6)
        result=assert(apply(p,id,6,true,{roll=noDraw}))
        assertGains(p,result.gainItems,{[destination]=3})
        assert(quantity(p,luckyItem)==50-3*(row.level-3) and quantity(p,coin)==7000)
        p=profile(id,6)
        result=assert(apply(p,id,6,nil,rolls({row.pro+1,row.pro,10000})))
        assertGains(p,result.gainItems,{[destination]=1,[id]=2})
        assert(quantity(p,id)==2 and quantity(p,destination)==1 and quantity(p,coin)==7000)
      else
        p=profile(id,2)
        assert(apply(p,id,2,nil,{roll=noDraw}))
        assert(row.pro==10000 and not row.add_pro)
      end
    end
  end
  assert(levels==108 and terminal==12 and enhanced==72)
  -- Also exercise the default random sampler without depending on a seed.
  local p=profile(source,20)
  assert(apply(p,source,20,false))
  assert(quantity(p,source)+quantity(p,source+1)==10 and quantity(p,coin)==0)
elseif case=="invalid" then
  local p=profile(source,4)
  local function reject(id,n,lucky,expected)
    local before = Json.encode(p)
    local result,code=apply(p,id,n,lucky,{roll=noDraw})
    assert(result==nil and code==expected and Json.encode(p)==before, tostring(code))
  end
  for _, count in ipairs({0,-2,1,3,1.5,2.0,"2",true,2147483648,math.maxinteger}) do
    reject(source,count,false,"INVALID_SEAL")
  end
  reject(source,2,1,"INVALID_SEAL")
  reject(coin,2,false,"INVALID_SEAL")
  reject(21171101,2,true,"INVALID_SEAL")
  reject(source,2147483646,false,"ITEM_NOT_ENOUGH")
  reject(source,6,false,"ITEM_NOT_ENOUGH")
  p.items[3].count=1
  reject(source,4,true,"ITEM_NOT_ENOUGH")
  p.items[2].count=1999
  reject(source,4,false,"ITEM_NOT_ENOUGH")
  p.items[2].count=2000
  p.items[1].expireStamp=now
  reject(source,2,false,"ITEM_NOT_ENOUGH")
  p.items[1].expireStamp=0
  local before = Json.encode(p)
  assert(not apply(p,source,2,false,rolls({0})))
  assert(not apply(p,source,2,false,rolls({10001})))
  assert(Json.encode(p)==before)
  shared.limits={[source+1]=function() return 1 end}
  local result, reason=apply(p,source,4,false,rolls({1,1}))
  assert(not result and reason=="ITEM_OVERFLOW" and Json.encode(p)==before)
elseif case=="wallet" then
  local p=profile(source,3)
  p.items[4]=stack(high+3,source,2,now+60)
  p.items[5]=stack(high+4,source+1,1)
  p.items[6]=stack(high+5,source,3,now)
  p.items[7]=stack(high+6,luckyItem,1,now+60)
  p.items[8]=stack(high+7,coin,100,now+60)
  local result=assert(apply(p,source,4,true,{roll=noDraw}))
  assertGains(p,result.gainItems,{[source+1]=2})
  assert(result.gainItems[1].uid==high+4 and quantity(p,source+1)==3)
  assert(quantity(p,source)==1 and Items.find(p.items,high+5).count==3)
  assert(not Items.find(p.items,high+3) and not Items.find(p.items,high+6) and not Items.find(p.items,high+7))
  assert(quantity(p,coin)==8100 and quantity(p,luckyItem)==49)
  local before=Json.encode(p)
  assert(not apply(p,source,2,false,{roll=noDraw}) and Json.encode(p)==before)
  p=profile(source,4)
  shared.sealRules=rolls({9001,9000})
  local failed, reason=Synthesis.apply(p,{sealId=source,count=4},shared,function() return nil end,now,Json)
  assert(not failed and reason=="ITEM_UID_EXHAUSTED" and quantity(p,coin)==10000 and quantity(p,source)==4)
elseif case=="commit" or case=="resume" then
  if package.config:sub(1,1)=="\\" then
    local python=assert(os.getenv("PACKED_STORE_TEST_PYTHON"))
    os.rename=function(src,dest)
      return os.execute(('""%s" "tests/test_packed_store.py" --replace "%s" "%s""'):format(python,src,dest))
    end
  end
  local store=require("PackedStore").new(root,Json,profile(source,6))
  local snap=assert(store:load())
  shared.sealRules=case=="commit" and rolls({1,10000,9000}) or {roll=noDraw}
  local request={sealId=source,count=6,useLucky=false}
  local key="CompositeSealReq:1:81"
  local saved=assert(store:transact(snap.revision,key,request,function(draft,newUid)
    return Synthesis.apply(draft,request,shared,newUid,now,Json)
  end))
  assert(saved.replayed==(case=="resume") and saved.revision==2)
  assert(quantity(saved.profile,coin)==7000 and quantity(saved.profile,source)==1)
  assertGains(saved.profile,saved.receipt.result.gainItems,{[source]=1,[source+1]=2})
  request.useLucky=true
  local conflict,code=store:transact(saved.revision,key,request,noDraw)
  assert(not conflict and code=="OPERATION_CONFLICT" and store:load().revision==2)
else
  -- Execute the fixed service, both original windows and the stock item cache.
  -- Keep the host boundary at FairyGUI/animation, network and preference APIs.
  local pb,protoc=dofile("tests/lua/music_host_pb.lua")(require("Protoc").new())
  protoc:load(Proto.Schema)
  pb.option("use_default_values")
  local function wire(name,data) return pb.decode(name,pb.encode(name,data)) end
  local constants=setmetatable({},{__index=_G})
  assert(loadfile(reference.."/GlobalConst.lua","bt",constants))()
  FEATURE_ENUM,COMMON_ITEM_ID=constants.FEATURE_ENUM,constants.COMMON_ITEM_ID
  local function noop() end
  function table.clear(t) for k in pairs(t) do t[k]=nil end end
  function table.keyof(t, value, key)
    for i,v in pairs(t) do if (key and v[key] or v)==value then return i end end
  end
  function SimpleCopy(t) local out={} for k,v in pairs(t) do out[k]=v end return out end
  function Split(text,sep)
    local list={}
    for value in text:gmatch("[^"..sep.."]+") do list[#list+1]=value end
    return list
  end
  function T(id,...) return tostring(id) end
  local function widget()
    local t={numChildren=0,Center=noop,SetVirtual=noop,SetNativeObject=noop,SetActive=noop}
    function t:GetChild(name) return self[name] end
    function t:GetController(name) return self[name] end
    function t:Set(callback) self.callback=callback end
    return setmetatable(t,{__index=function(self,key)
      local child=widget()
      self[key]=child
      return child
    end})
  end
  local page,summary=widget(),widget()
  function GetExploreDevelop_SynthesisWindowUis() return page end
  function GetExploreDevelop_SynthesisItemTipsWindowUis() return summary end
  package.loaded.ExploreDevelop_SynthesisWindowByName=true
  package.loaded.ExploreDevelop_SynthesisItemTipsWindowByName=true
  WinResConfig={SealSynthesisWindow={},SealSynthesisItemTipsWindow={name="result"}}
  PlayerPrefsUtil={GetInt=function() return 0 end}
  PLAYER_PREF_ENUM={}
  SealMgr={IsProbabilityHinted=function() return true end,IsProbabilityIncreaseHinted=function() return true end}
  UIUtil={GetResUrl=tostring, SetBtnText=noop,SetText=noop,InitAssetsTips=noop,SetObjectToUI=noop,
    SetIconById=function(loader,id) loader.iconId=id end}
  ChangeUIController=noop
  CurrencyReturnWindow={SetCurrencyReturn=noop}
  ResourceManager={Instantiate=widget}
  SoundUtil={PlayUISfx=noop}
  LuaUtil={PlayEffect=noop,FindChild=widget}
  UIMgr={IsWindowOpen=function() return false end}
  local timer
  LeanTween={cancel=noop,delayedCall=function(seconds,callback) timer=callback return {id=1} end,
    value=function(_,target)
      return {id=2,setOnUpdate=function(self,cb) cb(target) return self end,
        setOnComplete=function(self,cb) cb() return self end}
    end}
  local function bridge(...)
    return {argTable={...},SetViewAsync=function(_,_,_,cb) cb(widget()) end}
  end
  local listener={}
  Net={AddListener=function(name,callback) listener[name]=callback end}
  require("ActorData")
  SealData=require("SealData")
  SealService=require("SealService")
  local synthesis=require("SealSynthesisWindow")
  local tips=require("SealSynthesisItemTipsWindow")
  local p=profile(source,7)
  local expected=case=="lucky" and 3 or case=="mixed" and 2 or 0
  local tickets=case=="lucky" and {roll=noDraw} or case=="mixed" and rolls({9000,9001,1}) or rolls({9001,9999,10000})
  ActorData.SaveItemData({items=p.items,syncKey=1})
  function Net.Send(name,params,callback)
    assert(name=="CompositeSealReq")
    local request=wire(name,params)
    assert(request.count==6 and request.sealId==source and request.useLucky==(case=="lucky"))
    local response=assert(apply(p,request.sealId,request.count,request.useLucky,tickets))
    ActorData.SaveItemData({items=p.items,syncKey=2})
    local message=wire("CompositeSealRsp",response)
    listener.CompositeSealRsp(message)
    callback(message)
  end
  local opened=false
  function OpenWindow(name,_,id,count,success)
    assert(name=="result" and id==source and count==6 and success==expected)
    opened=true
    tips.OnInit(bridge(id,count,success))
  end
  synthesis.OnInit(bridge(1))
  local right=page.Main.RightRegion
  page.Main.NumberStrip.MaxBtn.onClick.callback()
  assert(tonumber(right.Spend.Spend.NumberTxt.text)==3000 and right.ProbabilityTxt.text=="90%")
  if case=="lucky" then
    right.c1Ctr.selectedIndex=1
    right.c1Ctr.onChanged.callback()
    assert(right.ProbabilityTxt.text=="100%")
  end
  right.Spend.SureBtn.onClick.callback()
  assert(timer)()
  local panel=summary.Main.GetItemTips1
  local attempts,refund=panel.Title1.ItemList.ItemList,panel.Title2.ItemList.ItemList
  assert(opened and attempts.numItems==3 and refund.numItems==3-expected)
  for index=0,2 do
    local row=widget()
    attempts.itemRenderer(index,row)
    assert(row.PicLoader.iconId==(index<expected and source+1 or source))
  end
  for index=0,refund.numItems-1 do
    local row=widget()
    refund.itemRenderer(index,row)
    assert(row.PicLoader.iconId==source)
  end
  assert(ActorData.GetItemCount(source)==4-expected and ActorData.GetItemCount(source+1)==expected)
  assert(ActorData.GetItemCount(coin)==7000 and ActorData.GetItemCount(luckyItem)==(case=="lucky" and 47 or 50))
  tips.OnClose()
  synthesis.OnClose()
end
print("SEAL_SYNTHESIS_OK "..case)
