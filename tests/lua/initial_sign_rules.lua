-- CI exercises gate, day progression and isolation without the game submodule.
package.path="runtime/?.lua;"..package.path
local json=require("StandaloneJson")
local sign=require("StandaloneInitialSign")
local bootstrap=require("StandaloneBootstrap")
local clock=require("StandaloneClock").new()
local id=70060410
local stage=50110106
local offers={}
for n=1,9 do
  offers[9-n]={type=10,day=n,reward={"1:21000001:"..n}}
end
offers[10]={type=11,day=1,reward={"1:21000001:999"}}
local config={BaseActivity={[id]={parameter="10"}},BaseFeature={[11101]={stageId=stage}},
  BaseStage={[stage]={chapter_id=50000101,chapter_type=1}},BaseActivityCheckIn=offers}
TableData={GetConfig=function(key,name) return config[name][key] end,GetTable=function(name) return config[name] end}
ProtoEnum={SCENE_TYPE={MAIN_LINE=1},TUPLE_TYPE={ITEM=1}}
local broken=false
local shared={clock=clock,stagePassed=bootstrap.stagePassed,rewards={apply=function(draft,_,grants)
  if broken then return nil,"ITEM_OVERFLOW" end
  draft.balance=draft.balance+grants[1].count
  return grants
end}}
local day=20000
local function trial(currentStage)
  local state={actor={createStamp=0},scenes={{sceneType=1,currentChapter=50000101,currentStage=currentStage}},
    balance=0,clock={day=day}}
  local unrelated={baseInfo={activityId=1}}
  local seed={signInAct={unrelated}}
  local replies={GetActivityAllReq=function()return seed end}
  local function write(name,apply,_,project)
    replies[name]=function(req)
      local prev=json.encode(state)
      local r,reason=apply(state,req,nil,nil,clock:dayStartForKey(day))
      if not r then assert(json.encode(state)==prev); return reason end
      return project(r,state)
    end
  end
  sign.bind(replies,state,write,json,shared)
  local function view()
    local activities=replies.GetActivityAllReq({},{now=clock:dayStartForKey(day)}).signInAct
    assert(#seed.signInAct==1 and activities[1]==unrelated and #activities<=2)
    return activities[2]
  end
  local function take()return replies.ActivitySignInReq({activityId=id}) end
  return state,view,take
end

local locked,hidden,blocked=trial(stage)
local data,view,take=trial(stage+1)
local other,show,second=trial(0)
assert(not hidden() and blocked()=="SIGN_LOCKED")
assert(view().curDay==0 and not view().isTodaySignIn and not data.initialSign)
broken=true
assert(take()=="ITEM_OVERFLOW" and not data.initialSign)
broken=false
for n=1,9 do
  day=day+n
  data.clock.day=day
  assert(view().curDay==n-1 and not view().isTodaySignIn)
  assert(take().signInAct.curDay==n and view().isTodaySignIn)
  assert(take()=="SIGN_CLAIMED")
  assert(sign.valid(json.decode(json.encode(data)),json))
end
assert(data.balance==45 and not other.initialSign and not locked.initialSign)
day=day+1
data.clock.day=day
assert(take()=="SIGN_CLAIMED")
assert(show().curDay==0 and second().rewards[1].count==1 and other.balance==1)
for _,bad in ipairs({{count=10,lastDay=day},{count=0,lastDay=day},{count=5,lastDay=day+1}}) do
  data.initialSign=bad
  assert(not sign.valid(json.decode(json.encode(data)),json))
end
