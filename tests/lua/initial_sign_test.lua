local case,login,menu,drain,path,read,waiter,updates,ref=...
local json=require("StandaloneJson")
local id=70060410
local start=21000*86400+18000-28800
local finish=case=="packed-initial-sign-finished"
local now=start+(finish and 15*86400 or 0)
local original=os.time
os.time=function(t) if t then return original(t) end return now end
local filename=path.."profile.json"
local function profile() return json.decode(read(filename)).profile end
local function count(key) return ActorData.GetItemCount(key) end
local function flush()
  drain()
  local log=read(path.."diagnostics/lua.log")
  assert(#waiter.waitMsgTable==0 and not log:find("dispatch%-error") and not log:find("encode%-error")
    and not log:find("refresh%-error") and not log:find("recovery%-error"),log:sub(-1400))
end
local function tick(t)
  now=t
  LoginData.SetSeverTime(now)
  for fn in pairs(updates) do if fn~=LoginMgr.HeartBeatCheckLoop then fn() end end
  flush()
end
local function reject(key)
  local before=read(filename)
  local errorCode
  Net.Send("ActivitySignInReq",{activityId=key},nil,function(e) errorCode=e end)
  flush()
  assert(errorCode and before==read(filename),"must reject without a write")
end

WinResConfig.SignWindow={name="SignWindow"}
WindowMsgEnum.SignWindow.GET_REWARD=2
ACTIVITY_ID={INITIAL_SIGN=id}
UIUtil.GetResUrl=function(path) return path end
assert(loadfile(ref.."/CarnivalData.lua","bt"))()
login.OnShowAnimationEnd()
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess)
local rows=SignData.GetSignData(tonumber(TableData.GetConfig(id,"BaseActivity").parameter))
assert(#rows==9 and rows[9].reward[1]=="1:21100001:10")
local function view()
  return SignData.activityData[id]
end
if case=="packed-initial-sign-locked" then
  assert(not AdventureData.IsStagePassed(50110106) and not view() and not CarnivalData.SignIsShowHome())
  reject(id)
  assert(not profile().initialSign)
  return
end
assert(AdventureData.IsStagePassed(50110106))
if finish then
  assert(not CarnivalData.InitialSignIsUnlock() and not CarnivalData.SignIsShowHome())
  assert(count(21100001)==10 and profile().initialSign.count==9)
  reject(id)
  return
end
local function collect(n)
  local row=rows[n]
  local pending=view()
  assert(pending.curDay==n-1 and not pending.isTodaySignIn and CarnivalData.SignIsShowHome())
  local before={}
  for _,spec in ipairs(row.reward) do
    local item=tonumber(spec:match("^1:(%d+):"))
    before[item]=count(item)
  end
  local seq=Net.msgSequence
  local done
  SignService.ActivitySignInReq(id,function(msg)
    assert(msg.signInAct.curDay==n and msg.signInAct.isTodaySignIn)
    assert(#msg.rewards==#row.reward)
    for _,item in ipairs(msg.rewards) do
      assert(item.tupleType==1 and count(item.itemId)==before[item.itemId]+item.count)
    end
    -- Both stock windows advance their old local reference on success.
    pending.isTodaySignIn=true
    pending.curDay=pending.curDay+1
    done=true
  end)
  flush()
  assert(done and view().curDay==n and view().isTodaySignIn and not CarnivalData.SignIsShowHome())
  local frozen=read(filename)
  Net.Send("ActivitySignInReq",{activityId=id},nil,nil,seq,true)
  flush()
  assert(frozen==read(filename))
  reject(id)
  assert(profile().initialSign.count==n)
end
if case=="packed-initial-sign-first" then
  assert(view() and view().baseInfo.activityId==id and not profile().initialSign)
  reject(id+1)
  collect(1)
  assert(count(21000001)==2000 and count(21000003)==25000)
  tick(start+86400-1)
  reject(id)
else
  assert(view().curDay==1 and view().isTodaySignIn)
  reject(id)
  tick(start+86400)
  collect(2)
  tick(start+86400-1)
  reject(id)
  tick(start+5*86400)
  collect(3)
  for i=4,9 do
    tick(start+(i+2)*86400)
    collect(i)
  end
  assert(count(21000001)==4500 and count(21000002)==16 and count(21000003)==205000)
  assert(count(21100001)==10 and not CarnivalData.InitialSignIsUnlock())
  tick(start+13*86400)
  reject(id)
end
os.time=original
