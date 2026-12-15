local case,login,menu,drain,path,read,waiter,updates=...
local json=require("StandaloneJson")
local restart=case=="packed-supply-restart"
local main=path.."profile.json"
local function state() return json.decode(read(main)).profile end
local function balance() return ActorData.GetItemCount(21000004) end
local function flush()
  drain()
  local log=read(path.."diagnostics/lua.log")
  assert(not log:find("dispatch%-error") and not log:find("encode%-error")
      and not log:find("refresh%-error") and not log:find("recovery%-error")
      and #waiter.waitMsgTable==0, log:sub(-1000))
end
local first=70073101
local midnight=21000*86400-28800
local now=midnight+(restart and 24*3600 or 7*3600-1)
local actual=os.time
TimeUtil=require("TimeUtil") or TimeUtil
DailySupplyMgr=require("DailySupplyMgr")
os.time=function(t) if t then return actual(t) end return now end
local last, shown, cached
GetItemTips={Show=function(drops) shown=drops; cached=balance() end}
Net.AddListener("RewardSupplyRsp",function(msg)last=msg end)
login.OnShowAnimationEnd()
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess and LoginData.timezoneOffset==28800)
local function move(seconds)
  now=midnight+seconds
  LoginData.SetSeverTime(now)
  for fn in pairs(updates) do if fn~=LoginMgr.HeartBeatCheckLoop then fn() end end
  flush()
end
local function get()
  DailySupplyService.GetSupplyInfoReq()
  flush()
  return DailySupplyData.GetSupplies() or {}
end
local function refuse(id,redeem)
  local before=read(main)
  last,shown=nil,nil
  DailySupplyService.RewardSupplyReq(id,redeem)
  flush()
  assert(not last and not shown and before==read(main))
end
local function claim(id,amount,claimed)
  local before=balance()
  last,shown=nil,nil
  DailySupplyService.RewardSupplyReq(id,false)
  flush()
  assert(last and #last.rewarded==claimed and #shown==1 and shown[1].item.itemId==21000004)
  assert(shown[1].item.count==amount and balance()==before+amount and cached==balance())
  assert(#DailySupplyData.GetSupplies()==claimed)
end

if not restart then
  assert(#get()==0 and not DailySupplyMgr.InTime(first))
  refuse(first,false)
  move(7*3600)
  assert(DailySupplyMgr.InTime(first) and not DailySupplyMgr.InTime(first+1))
  refuse(first,true)
  refuse(first+4,false)
  local seq=Net.msgSequence
  claim(first,60,1)
  local frozen=read(main)
  Net.Send("RewardSupplyReq",{rewardId=first,isRedeem=false},nil,nil,seq,true)
  flush()
  assert(frozen==read(main) and #DailySupplyData.GetSupplies()==1)
  refuse(first,false)
  move(12*3600-1)
  refuse(first+1,false)
  move(12*3600)
  claim(first+1,60,2)
  move(18*3600)
  -- The original service reuses a single request table even for rapid taps.
  DailySupplyService.RewardSupplyReq(first+2,false)
  DailySupplyService.RewardSupplyReq(first+3,false)
  flush()
  assert(#get()==3 and DailySupplyMgr.AlreadyGot(first+2))
  move(21*3600)
  claim(0,60,4)
  refuse(0,false)
  assert(state().supply.day==21000 and balance()==320)
else
  assert(balance()==320 and #get()==4)
  move(29*3600-1)
  refuse(0,false)
  move(29*3600)
  assert(not DailySupplyData.GetSupplies() and #get()==0)
  refuse(0,false)
  move(45*3600)
  claim(0,240,4)
  assert(balance()==560 and state().supply.day==21001)
  move(23*3600)
  refuse(first,false)
  assert(balance()==560)
end
os.time=actual
