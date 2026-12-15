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
local invites,boxes,groups,options,unknown=0,0,0,0,0
local function open(id,index,expected)
  local uid=10
  local function allocate()uid=uid+1;return uid end
  local draft={actor={uin=10001,level=3},cards={},items={{itemUid=1,itemId=id,count=1}}}
  local req={itemUid=1,count=1,params=tostring(index)}
  local result,code=packages.useItem(draft,req,shared,allocate,100,json)
  if not expected then
    assert(not result and code=="PACKAGE_DROP_UNKNOWN" and draft.items[1].count==1,id)
    return
  end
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
    open(id,1,nil)
    unknown=unknown+1
  end
end
assert(invites==8 and boxes==7 and groups==6 and unknown==27 and options==287)
print("BAG_OPTIONS",options)
