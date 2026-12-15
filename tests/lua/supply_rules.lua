-- Minimal offline fixture for CI without the resource submodule.
package.path="runtime/?.lua;"..package.path
local json=require("StandaloneJson")
local supply=require("StandaloneDailySupply")
local clock=require("StandaloneClock").new()
local energy=require("StandaloneEnergy")
local shared={json=json,clock=clock,energy=energy,items=require("StandaloneItems"),
  rewards=require("StandaloneRewards"),wallet=require("StandaloneWallet"),limits={[21000004]=energy.overflow}}
local first=70073101
local meals={}
for i,h in ipairs({7,12,18,21}) do
  meals[first+i-1]={time={string.format("%02d00:2400",h),"0000:0500"},reward={"1:21000004:60"}}
end
local config={BaseActivity={[70060605]={type=10125}},BaseFeature={[10125]={level=3}},
  BaseItem={[21000004]={}},BaseFixed={[70010003]={int_value=1650}},BaseActivityVitGet=meals}
TableData={GetTable=function(key)return config[key] end,GetConfig=function(id,key)return config[key][id] end}
ProtoEnum={TUPLE_TYPE={ITEM=1}}
local start=clock:dayStartForKey(21000)
local now=start
local function slot(count)
  local data={clock={day=21000},actor={uin=10001,level=3},
    items={{itemUid=3,itemId=21000004,uin=10001,count=count,expireStamp=0}}}
  local replies={}
  supply.bind(replies,data,function(name,apply,after,project)
    replies[name]=function(request)
      local r,f=apply(data,request,nil,nil,now)
      if not r then return nil,f end
      local result=project(r,data)
      after(data)
      return result
    end
  end,json,shared)
  return data,function(id)
    local before=json.encode(data)
    local r,f=replies.RewardSupplyReq({rewardId=id})
    if not r then assert(before==json.encode(data)) end
    assert(supply.valid(json.decode(json.encode(data)),json))
    return r or f
  end
end

local a,claim=slot(1591)
local b,other=slot(1410)
assert(claim(first)=="SUPPLY_UNAVAILABLE")
now=start+7200
assert(claim(first)=="ENERGY_OVERFLOW" and a.supply==nil)
a.items[1].count=1590
assert(claim(first).reward[1].item.count==60 and a.items[1].count==1650)
assert(claim(first)=="SUPPLY_CLAIMED" and not b.supply)
now=start+16*3600
b.items[1].count=1411
assert(other(0)=="ENERGY_OVERFLOW" and not b.supply and b.items[1].count==1411)
b.items[1].count=1410
assert(#other(0).rewarded==4 and b.items[1].count==1650)
assert(#a.supply.claimed==1)
local old=json.decode(json.encode(b))
old.supply.claimed[2]=first
assert(not supply.valid(old,json))
now=start-1
assert(other(0)=="SUPPLY_CLOCK")
