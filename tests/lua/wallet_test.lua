local root = arg[1]
package.path = root .. "/runtime/?.lua;" .. package.path

ProtoEnum = {TUPLE_TYPE = {ITEM = 1}}
local coin, gem, herb = 21000003, 21000001, 21110004
local configs = {[coin]={}, [gem]={}, [herb]={}, [21000004]={}}
TableData = {GetConfig=function(id, name) assert(name=="BaseItem") return configs[id] end}

local Items = require("StandaloneItems")
local Wallet = require("StandaloneWallet")

local function equal(actual, expected, message)
  if actual ~= expected then
    error((message or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

local function row(uid, itemId, count)
  return {itemUid = uid, uin = 10001, itemId = itemId, count = count, expireStamp = 0}
end

local function copy(items)
  local draft = {}
  for index, entry in ipairs(items) do
    draft[index] = {itemUid = entry.itemUid, uin = entry.uin, itemId = entry.itemId,
      count = entry.count, expireStamp = entry.expireStamp}
  end
  return draft
end

local function harness(profile)
  local replies, deltas = {}, {}
  local shared = {items=Items, clock=require("StandaloneClock").new()}
  local function write(name, apply)
    replies[name] = function(request)
      local draft = {items = copy(profile.items)}
      local result, code = apply(draft, request)
      if not result then return nil, code end
      local delta = Items.delta(profile.items,draft.items)
      if delta then deltas[#deltas+1] = delta end
      profile.items = draft.items
      return result
    end
  end
  Wallet.bind(replies, profile, write, nil, shared)
  return replies, deltas
end
ActorData = {GetItems=function() return {} end}

-- 1. Insufficient and sufficient answers read the committed rows.
local profile = {items = {row(1, 21000003, 100), row(2, 21000001, 60)}}
local replies = harness(profile)
local enough = replies.CheckItemEnoughReq({items = {{tupleType = 1, itemId = 21000003, count = 100}}})
equal(enough.enough, true, "enough exact")
enough = replies.CheckItemEnoughReq({items = {{tupleType = 1, itemId = 21000003, count = 101}}})
equal(enough.enough, false, "enough short")
enough = replies.CheckItemEnoughReq({items = {{tupleType = 9, itemId = 21000003, count = 1}}})
equal(enough.enough, false, "enough bad tuple")

-- 2. A full sync answers the current rows and echoes the client key.
local sync = replies.SyncItemsReq({syncKey = 4})
equal(#sync.items, 2, "sync rows")
equal(sync.cliReq, true, "sync cliReq")
equal(sync.lastSyncKey, 4, "sync key echo")
equal(sync.syncKey, 1, "sync key")

-- 3. Consuming deducts, removes empty stacks and pushes the new balance.
local consumed, pushed = harness(profile)
local result, code = consumed.ConsumeItemReq({items = {{tupleType = 1, itemId = 21000003, count = 40}}})
assert(result, "consume result " .. tostring(code))
equal(Items.count(profile.items, 21000003), 60, "consume deducted")
equal(#pushed, 1, "consume pushed once")
equal(#pushed[1].items, 1, "push rows")
equal(pushed[1].items[1].count, 60, "push count")
equal(#pushed[1].delItemUidLst, 0, "not a deletion")

local emptied, emptiedPush = harness({items = {row(3, 21000004, 10)}})
assert(emptied.ConsumeItemReq({items = {{tupleType = 1, itemId = 21000004, count = 10}}}), "consume all")
equal(#profile.items, 2, "consume all keeps others")
equal(#emptiedPush, 1, "consume all pushed")
equal(#emptiedPush[1].items, 0, "consume all push empty")
equal(emptiedPush[1].delItemUidLst[1], 3, "notify deleted uid")

-- 4. Refusals never deduct and never push.
local refused, refusedPush = harness({items = {row(4, 21000004, 5)}})
local none, reason = refused.ConsumeItemReq({items = {{tupleType = 1, itemId = 21000004, count = 6}}})
equal(none, nil, "refuse short")
equal(reason, "ITEM_NOT_ENOUGH", "refuse short code")
equal(#refusedPush, 0, "refuse short no push")
none, reason = refused.ConsumeItemReq({items = {{tupleType = 9, itemId = 21000004, count = 1}}})
equal(none, nil, "refuse tuple")
equal(reason, "INVALID_ITEM", "refuse tuple code")
none, reason = refused.ConsumeItemReq({items = {}})
equal(reason, "INVALID_ITEM", "refuse empty list")

-- 5. Consuming several stacks is all or nothing.
local multi = {items = {row(5, 21000003, 3), row(6, 21000004, 80)}}
local atomic = harness(multi)
none, reason = atomic.ConsumeItemReq({items = {
  {tupleType = 1, itemId = 21000003, count = 3},
  {tupleType = 1, itemId = 21000004, count = 81},
}})
equal(reason, "ITEM_NOT_ENOUGH", "atomic code")
equal(Items.count(multi.items, 21000003), 3, "atomic kept first stack")

local repeated = {items={{tupleType=1, itemId=21000003, count=40},{tupleType=1, itemId=21000003, count=30}}}
assert(not consumed.CheckItemEnoughReq(repeated).enough)
assert(not consumed.ConsumeItemReq(repeated))
equal(Items.count(profile.items,21000003),60,"duplicate cost rejected atomically")
local timed = {items={row(11,21000003,4),row(12,21000003,2),row(13,21000003,8)}}
timed.items[2].expireStamp=os.time()+3600
timed.items[3].expireStamp=os.time()-1
local spend = harness(timed)
local exactExpiry = timed.items[2].expireStamp
local check = {items={{tupleType=1,itemId=21000003,count=6}}}
assert(spend.CheckItemEnoughReq(check,{now=exactExpiry-1}).enough)
assert(not spend.CheckItemEnoughReq(check,{now=exactExpiry}).enough, "preflight must honor the request time")
assert(not spend.CheckItemEnoughReq({items={{tupleType=1,itemId=21000003,count=7}}}).enough)
assert(spend.ConsumeItemReq({items={{tupleType=1,itemId=21000003,count=3}}}))
assert(not Items.find(timed.items,12) and Items.find(timed.items,11).count==3)

-- The same internal entry point must handle a reward, a cost, or both.
local json = require("StandaloneJson")
local now = 12345
local shared = {items=Items, clock={now=function() return now end}}
local function item(id, n, uid, expiry)
  return {tupleType=1, itemId=id, count=n, uid=uid, expireStamp=expiry}
end
local uid = 30
local function nextUid() uid=uid+1 return uid end
local draft = {actor={uin=10001}, items={row(21,coin,10), row(22,coin,3), row(23,gem,5)}}
draft.items[2].expireStamp=now+1
local function rejected(costs, grants, expected, allocate)
  local before=json.encode(draft)
  local result, reason=Wallet.apply(draft,costs,grants,shared,allocate or nextUid)
  assert(not result and reason==expected, tostring(reason).." expected "..expected)
  assert(json.encode(draft)==before, "failed batch changed the draft")
end
-- Costs see pre-grant stock. Neither reusing one UID nor a future reward
-- may finance the purchase. Invalid entries cannot be silently skipped.
rejected({item(coin,14)},{item(coin,1)},"ITEM_NOT_ENOUGH")
rejected({item(coin,2,22),item(coin,2,22)},{},"ITEM_NOT_ENOUGH")
rejected({item(gem,1,22)},{},"ITEM_NOT_EXIST")
rejected({item(coin,1,false)},{},"INVALID_ITEM")
rejected({item(coin,1)},{item(herb,1),item(99999999,1)},"INVALID_ITEM")
rejected({item(coin,1)},{{tupleType=2,itemId=coin,count=1}},"INVALID_ITEM")
rejected({item(coin,1)},{item(herb,1,22)},"INVALID_ITEM")
rejected({item(coin,1)},{item(herb,1,nil,now)},"INVALID_ITEM")
rejected({item(coin,1)},{[2]=item(herb,1)},"INVALID_ITEM")
rejected({item(coin,1)},{item(herb,1),item(gem,math.maxinteger)},"ITEM_OVERFLOW")
rejected({item(coin,1)},{item(herb,math.maxinteger),item(herb,1)},"ITEM_OVERFLOW")
rejected({item(coin,1)},{item(herb,1),item(herb,1,nil,now+1)},"ITEM_UID_EXHAUSTED",function() return 50 end)
rejected({item(coin,3,22)},{item(herb,1)},"ITEM_UID_EXHAUSTED",function() return 22 end)
rejected({},{}, "INVALID_ITEM")
shared.limits = {[21000004]=function() return 1650 end}
rejected({item(coin,1)}, {item(21000004,1650),item(21000004,1)}, "ITEM_OVERFLOW")
for _, n in ipairs({-1,0,1.5,"1",false}) do
  rejected({item(coin,n)},{item(herb,1)},"INVALID_ITEM")
  rejected({item(coin,1)},{item(herb,n)},"INVALID_ITEM")
end
local paid = assert(Wallet.apply(draft,{item(coin,4),item(coin,2,22),item(gem,5)},
  {item(herb,1),item(herb,2,nil,now+60),item(coin,5)},shared,nextUid))
assert(Items.count(draft.items,coin)==12 and not Items.find(draft.items,22) and not Items.find(draft.items,23))
assert(#paid.spent==3 and #paid.granted==3 and paid.granted[1].uid~=paid.granted[2].uid)
assert(Items.count(draft.items,herb,now)==3 and Items.count(draft.items,herb,now+60)==1)
assert(Wallet.apply(draft,{}, {item(gem,1)},shared,nextUid))
assert(Wallet.apply(draft,{item(gem,1)}, {},shared,nextUid))
assert(Items.count(draft.items,gem)==0 and paid.granted[3].count==5)

-- A reward window shows the increase in each actual stack, in the order in
-- which it first appeared, independent of the previous balance or costs.
local high = 9007199254740993
local mixed = {actor={uin=10001},items={row(high,coin,50),row(high+1,gem,100)}}
local batch = assert(Wallet.apply(mixed,{item(coin,4)},{
  item(coin,1), item(gem,3), item(coin,2), item(herb,9,nil,now+60),
  item(herb,4), item(gem,8), item(herb,7,nil,now+60), item(herb,10),
},shared,nextUid))
local summary = assert(Wallet.rewardTuples(batch))
assert(#batch.granted==8 and #summary==5)
assert(summary[1].uid==high and summary[1].count==3 and summary[1].tupleType==1)
assert(summary[2].uid==high+1 and summary[2].count==11)
assert(summary[3].count==9 and summary[4].count==14 and summary[5].count==7)
assert(summary[3].uid~=summary[4].uid and summary[3].uid~=summary[5].uid)
assert(Items.count(mixed.items,coin)==49 and Items.count(mixed.items,gem)==111)
summary[1].count=999
assert(batch.granted[1].count==1 and Wallet.rewardTuples(batch)[1].count==3)
local wide = assert(Wallet.apply(mixed,{}, {item(coin,2147483647),item(coin,1)},shared,nextUid))
local view, failure = Wallet.rewardTuples(wide)
assert(not view and failure=="ITEM_OVERFLOW" and Items.count(mixed.items,coin)==2147483697)
local single = assert(Wallet.apply(mixed,{}, {item(gem,2147483647)},shared,nextUid))
assert(Wallet.rewardTuples(single)[1].count==2147483647)
assert(not Wallet.rewardTuples({granted={{tupleType=3,itemId=coin,count=1,uid=high}}}))

-- Exhaust small balances in both input orders. The check and the commit
-- must agree, and a generic cost may never steal a required instance.
local function checkSplit(permanent, limited, pinned, any, costs)
  local p={items={row(1,coin,permanent),row(2,coin,limited)}}
  p.items[2].expireStamp=now+1
  local expected=pinned<=limited and pinned+any<=limited+permanent
  assert(Wallet.check(p,costs,shared)==expected)
  local result=Wallet.apply(p,costs,{},shared)
  assert((result~=nil)==expected)
  local used=expected and (pinned+any) or 0
  assert(Items.count(p.items,coin,now)==permanent+limited-used)
  assert(Items.count(p.items,coin,now+1)==permanent-math.max(0,used-limited))
end
for permanent=1,5 do
  for limited=1,4 do
    for pinned=1,5 do
      for any=1,7 do
        checkSplit(permanent,limited,pinned,any,{item(coin,pinned,2),item(coin,any)})
        checkSplit(permanent,limited,pinned,any,{item(coin,any),item(coin,pinned,2)})
      end
    end
  end
end
print("WALLET_OK")
