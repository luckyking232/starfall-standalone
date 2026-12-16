-- Enumerate each D415 bag choice on a separate draft. Test the unsorted
-- preview order including members not present in a starting profile.
package.path="runtime/?.lua;"..arg[1].."/?.lua;"..package.path
Proto=require("Proto")
TableData=require("TableData")
local packages=require("StandalonePackages")
local json=require("StandaloneJson")
local shared={json=json,items=require("StandaloneItems"),wallet=require("StandaloneWallet"),
  rewards=require("StandaloneRewards"),members=require("StandaloneMembers")}
local kinds=ProtoEnum.ITEM_TYPE
local saleCount=0
local invites,boxes,groups,options,random,fixed=0,0,0,0,0,0
local function open(id,index,expected)
  local uid=10
  local function allocate()uid=uid+1;return uid end
  local draft={actor={uin=10001,level=3},cards={},items={{itemUid=1,itemId=id,count=1}}}
  local req={itemUid=1,count=1,params=tostring(index)}
  local result,code=packages.useItem(draft,req,shared,allocate,100,json)
  assert(result,id.." option "..index.." "..tostring(code))
  assert(not shared.items.find(draft.items,1))
  local i=0
  for kind,target,amount in expected:gmatch("(%d+):(%d+):(%d+)") do
    i=i+1
    local tuple=result.items[i].item
    assert(tuple.tupleType==tonumber(kind) and tuple.itemId==tonumber(target)
           and tuple.count==tonumber(amount),id)
    if kind=="2" then
      assert(#draft.cards==1 and draft.cards[1].cardId==tuple.itemId and result.items[i].isNew)
    else
      assert(shared.items.count(draft.items,tuple.itemId)==tuple.count)
    end
  end
  assert(i>0 and i==#result.items,id)
  options=options+1
end
for id,row in pairs(TableData.GetTable("BaseItem")) do
  if row.salePrice then saleCount=saleCount+1 end
  if row.type==kinds.CHOSEN_PACKAGE and not row.effect_value:match("^3:") then
    if row.effect_value:match("^2:") then invites=invites+1 else boxes=boxes+1 end
    for index,spec in ipairs(row.view_item) do open(id,index,spec) end
  elseif row.type==kinds.PROFESSION_PACKAGE then
    local index=0
    for group in row.effect_value:gmatch("[^&]+") do
      index=index+1
      open(id,index,group)
    end
    assert(index==4)
    groups=groups+1
  elseif row.type==kinds.RANDOM_PACKAGE or row.type==kinds.FIX_COUNT_PACKAGE then
    local unit=tonumber(row.effect_value:match("^(%d+)|")) or 1
    local pool=row.view_item or (id==21070004 and {"1:21070003:1"})
    if id==21090101 then
      pool={}
      for job=1,4 do
        for stat=1,3 do
          local seal=21170001+job*1000+stat*100
          assert(TableData.GetConfig(seal,"BaseSeal").level==1)
          pool[#pool+1]="1:"..seal..":1"
        end
      end
    end
    assert(pool and #pool>0)
    for i,spec in ipairs(pool) do
      local uid=10
      local function allocate() uid=uid+1; return uid end
      local draft={actor={uin=10001,level=3},cards={},items={{itemUid=1,itemId=id,count=unit}}}
      local req={itemUid=1,count=unit,params="nil"}
      local randomFn=math.random
      math.random=function(n) assert(n==#pool); return i end
      local result,reason=packages.useItem(draft,req,shared,allocate,100,json)
      math.random=randomFn
      assert(result,tostring(id).." "..tostring(reason))
      assert(not shared.items.find(draft.items,1) and #result.items==1)
      local v=result.items[1].item
      assert(table.concat({v.tupleType,v.itemId,v.count},":")==spec)
    end
    if unit==1 then random=random+1 else fixed=fixed+1 end
  end
end
assert(invites==8 and boxes==7 and groups==6 and random==23 and fixed==4 and options==287)
assert(saleCount==0)
local draft={actor={uin=10001,level=3},cards={},items={
  {itemUid=1,itemId=21070004,count=121},{itemUid=2,itemId=21110001,count=2},
  {itemUid=3,itemId=21000004,count=1620},{itemUid=4,itemId=21000401,count=100},
  {itemUid=5,itemId=21000311,count=1}}}
local uid=10
local function allocate() uid=uid+1; return uid end
local handlers={}
packages.bind({},draft,function(name,apply)
  handlers[name]=function(q) return apply(draft,q,nil,allocate,100) end
end,json,shared)
local function use(itemUid,n)
  return handlers.UseItemReq({itemUid=itemUid,count=n,params="nil"})
end
local unchanged=json.encode(draft)
assert(select(2,use(1,59))=="INVALID_ITEM" and select(2,use(1,61))=="INVALID_ITEM")
assert(select(2,use(2,2))=="ENERGY_OVERFLOW")
assert(select(2,use(4,51))=="INVALID_ITEM")
assert(select(2,handlers.SaleItemReq({itemUid=5,count=1}))=="PACKAGE_NOT_SALEABLE")
assert(json.encode(draft)==unchanged)
assert(use(1,120).items[1].item.count==2)
assert(shared.items.count(draft.items,21070004)==1 and shared.items.count(draft.items,21070003)==2)
assert(use(2,1).items[1].item.count==30 and shared.items.count(draft.items,21000004)==1650)
local oldRandom=math.random
math.random=function() return 1 end
local batch=assert(use(4,100))
math.random=oldRandom
assert(#batch.items==2 and batch.items[1].isNew and not batch.items[2].isNew)
assert(#draft.cards==1 and #batch.items[2].changeItem>0 and shared.items.count(draft.items,21000401)==0)
print("BAG_OPTIONS",options)
