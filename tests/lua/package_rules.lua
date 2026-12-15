-- CI checks include no resource bundle or extracted tables.
package.path="runtime/?.lua;"..package.path
local packages=require("StandalonePackages")
local json=require("StandaloneJson")
local shared={json=json,items=require("StandaloneItems"),wallet=require("StandaloneWallet"),
  rewards=require("StandaloneRewards"),members=require("StandaloneMembers")}
ProtoEnum={TUPLE_TYPE={ITEM=1,CARD=2,BADGE=3},
  ITEM_TYPE={CHOSEN_PACKAGE=202,PROFESSION_PACKAGE=205,SAME_NAME_CARD=104,
             REGULAR_PACKAGE=203,RANDOM_PACKAGE=201,FIX_COUNT_PACKAGE=204}}
local box={id=1,type=202,effect_value="1:2:2|1:3:1",view_item={"1:2:2","1:3:1"},useLevel=3}
local config={BaseItem={[1]=box,[2]={type=1},[3]={type=104,effect_value="7|1:4:4"},[4]={type=1}},
  BaseCard={[7]={convert_item=3,grade_max=5}}}
TableData={GetConfig=function(id,name)return config[name][id] end}
local n=10
local function allocate()n=n+1;return n end
local draft={actor={uin=10001,level=3},cards={{cardId=7,grade=3}},items={
  {itemId=1,itemUid=1,count=8},{itemId=1,itemUid=2,count=2,expireStamp=100},
  {itemId=3,itemUid=3,count=1}}}
local function use(qty,option,uid)
  local req={itemUid=uid or 1,count=qty,params=option}
  return packages.useItem(draft,req,shared,allocate,100,json)
end
local function reject(code,...)
  local before=json.encode(draft)
  local result,reason=use(...)
  assert(not result and reason==code and json.encode(draft)==before,tostring(reason))
end
local function count(id)return shared.items.count(draft.items,id,100) end
for _,value in ipairs({"0","3","1.0"," 1","01","-1","",1,false}) do reject("INVALID_ITEM",1,value) end
reject("INVALID_ITEM",1,nil)
reject("ITEM_NOT_EXIST",1,"1",2)
reject("ITEM_NOT_EXIST",1,"1",99)
reject("ITEM_NOT_ENOUGH",9,"1")
reject("ITEM_OVERFLOW",0x40000000,"1")
draft.actor.level=2
reject("INVALID_ITEM",1,"1")
draft.actor.level=3
box.view_item[1]="1:4:2"
reject("INVALID_ITEM",1,"1")
box.view_item[1]="1:2:2"
assert(use(2,"1").items[1].item.count==4 and count(1)==6 and count(2)==4)
local result=use(3,"2")
assert(#result.items==2 and count(1)==3 and count(3)==2 and count(4)==8)
box.type=205
for _,bad in ipairs({"1:2:1&","1:2:1||1:4:2","1:2:1&1:999:3","2:7:1","1:2:0"}) do
  box.effect_value=bad
  reject("INVALID_ITEM",1,"1")
end
box.effect_value="1:2:1&1:4:3|1:2:4"
shared.limits={[2]=function()return 5 end}
reject("ITEM_OVERFLOW",1,"2")
shared.limits=nil
assert(#use(3,"2").items==2 and count(1)==0 and count(4)==17 and count(2)==16)
assert(shared.items.find(draft.items,2).count==2)
