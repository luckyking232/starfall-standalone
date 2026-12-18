local case,login,menu,drain,path,read,waiter=...
local json=require("StandaloneJson")
local filename=path.."profile.json"
local now=1797195600
os.time=function()return now end
local function state()return json.decode(read(filename)).profile end
local function count(id)return ActorData.GetItemCount(id) end
local function flush()
  drain()
  local log=read(path.."diagnostics/lua.log")
  assert(#waiter.waitMsgTable==0 and not log:find("dispatch%-error") and not log:find("encode%-error")
      and not log:find("refresh%-error") and not log:find("push%-unknown"),log:sub(-1000))
end
login.OnShowAnimationEnd()
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess,read(path.."diagnostics/lua.log"):sub(1,400))
if case=="packed-packages-restart" then
  assert(#ActorData.GetCardList()==6 and CardData.GetCardDataById(10000115))
  assert(count(21090005)==2 and count(21090002)==0 and count(21070109)==5)
  assert(count(21172105)==2 and count(21172205)==2 and count(21172305)==2)
  assert(#state().badges==3 and count(21090055)==0 and count(21090059)==0)
  assert(count(21100004)==5 and count(21090304)==0)
  return
end
local function use(uid,n,index)
  local drops
  BagService.UseItemReq(uid,n,index,function(msg) drops=msg.items end)
  flush()
  return assert(drops,read(path.."diagnostics/lua.log"):sub(-450))
end
local function reject(uid,n,index)
  local frozen=read(filename)
  local code
  Net.Send("UseItemReq",{itemUid=uid,count=n,params=index},nil,function(err)code=err end)
  flush()
  assert(code and frozen==read(filename),"rejected use modified state")
end
require("BagService")
for _,index in ipairs({"","nil","0","01","2.0","8","-1"}) do reject(501,1,index) end
reject(501,2,"1")
reject(501,1,1)
reject(501,-1,"1")
reject(503,4,"1")
reject(503,1,"5")
reject(503,0,"1")
local seq=Net.msgSequence
local first=use(501,1,1)
assert(#first==1 and first[1].isNew and first[1].item.itemId==10000115)
assert(first[1].item.uid==CardData.GetCardDataById(10000115).cardUid)
assert(#ActorData.GetCardList()==5 and ActorData.GetItemInfoByUid(501).count==1)
assert(ActorData.GetItemInfoByUid(508).count==2)
local frozen=read(filename)
Net.Send("UseItemReq",{itemUid=501,count=1,params="1"},nil,nil,seq,true)
flush()
assert(read(filename)==frozen)
local duplicate=use(501,1,1)[1]
assert(duplicate.item.itemId==10000115 and not duplicate.isNew and #duplicate.changeItem>0)
assert(not ActorData.GetItemInfoByUid(501) and #ActorData.GetCardList()==5)
for _,v in ipairs(duplicate.changeItem) do assert(count(v.itemId)>=v.count) end
local before=count(21000202)
local exchange=TableData.GetConfig(21070109,"BaseItem").effect_value
local rate=tonumber(exchange:match("1:21000202:(%d+)$"))
local tokens=use(502,8,1)
assert(rate==4 and #tokens==2 and count(21070109)==5 and count(21000202)==before+rate*3)
local seals=use(503,2,2)
for i,v in ipairs({21172105,21172205,21172305}) do
  assert(seals[i].item.itemId==v and seals[i].item.count==2 and count(v)==2)
end
assert(count(21090102)==1 and count(21171105)==0)
local outer=use(504,1,1)
assert(#outer==1 and outer[1].item.itemId==21090055 and #state().badges==0)
local result=use(outer[1].item.uid,1,nil)
assert(#result==3 and #state().badges==3)
local gold=count(21000003)
local pack=use(505,2,1)
assert(#pack==5 and count(21000003)==gold+300000)
local nested=use(506,1,1)
assert(nested[1].item.itemId==21090304 and count(21090304)==1)
local inner=nested[1].item.uid
reject(inner,1,"1")
local innerSequence=Net.msgSequence
local roll=use(inner,1,nil)
assert(#roll==1 and roll[1].isNew and CardData.GetCardDataById(roll[1].item.itemId))
assert(#ActorData.GetCardList()==6 and count(21090304)==0)
local rolled=read(filename)
Net.Send("UseItemReq",{itemUid=inner,count=1,params="nil"},nil,nil,innerSequence,true)
flush()
assert(read(filename)==rolled)
local tickets=use(507,5,1)
assert(#tickets==1 and tickets[1].item.count==5 and count(21100004)==5)
