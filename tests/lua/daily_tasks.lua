local case,login,menu,drain,path,read,waiter,windows=...
local json=require("StandaloneJson")
local now=1797282000
os.time=function() return now end
require("DailyTaskData")
require("DailyTaskService")
require("RedDot_Task")
require("PassportData")
require("PassportService")
GetItemTips=require("GetItemTips")
RED_DOT_DATA_TYPE.TASK=777
WindowMsgEnum.Common.E_MSG_DAILY_TASK_UPDATE=777
windows.GetItemTipsWindow={name="ItemTips"}
windows.LevelUpWindow={name="LevelUp"}
local opened,leveled={},0
local orig=OpenWindow
function OpenWindow(name,kind,list,flag,close)
  if name=="ItemTips" then
    opened=list
    if close then close() end
  elseif name=="LevelUp" then leveled=leveled+1
  else orig(name,kind,list,flag,close) end
end
-- Original feature hints need Unity icons on a real device.
EnterClampUtil.CheckNewFeature=function() end
local function flush()
  drain()
  local log=read(path.."diagnostics/lua.log")
  assert(#waiter.waitMsgTable==0 and not log:find("dispatch%-error") and not log:find("encode%-error")
    and not log:find("push%-unknown") and not log:find("refresh%-error"),log:sub(-600))
end
local function raw()return read(path.."profile.json")end
local function profile()return json.decode(raw()).profile end
local function send(name,req,reject,retry)
  local before,seq=raw(),Net.msgSequence
  local response,err
  Net.Send(name,req,function(r)response=r end,function(code)err=code end,retry,retry~=nil)
  flush()
  if reject then assert(err and not response and before==raw(),name)
  elseif retry then assert(before==raw() and not err,name)
  else assert(response and not err,name) end
  return response,seq
end
local function count(id)return ActorData.GetItemCount(id)end
local function row(index)
  for _,r in ipairs(DailyTaskData.GetTaskList()) do if r.index==index then return r.task end end
end
local function take(kind,id,fail,seq)
  return send("CommonTaskRewardReq",{rewardType=kind,rewardId=id},fail,seq)
end
login.OnShowAnimationEnd()
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess)
DailyTaskService.GetCommonTaskInfoReq()
flush()
if case=="packed-daily-tasks-locked" then
  assert(#DailyTaskData.GetTaskList()==0 and not profile().dailyTasks)
  take(0,1,true)
  send("CommonTaskReplaceReq",{index=3,refreshStamp=0},true)
  return
end
assert(#DailyTaskData.GetTaskList()==5,"expected five task slots")
local state=ProtoEnum.TASK_STATE
local function merit(n,total)
  assert(DailyTaskData.GetDailyItem()==n and DailyTaskData.GetGrowItem()==total)
end
-- D415 HomeWindow.UpdateAssetsTips redraws the energy limit on the
-- inventory event. E_MSG_ACTOR_INFO_CHANGE redraws the level only.
local broadcast,homeCap=UIMgr.SendBroadcastMessage
UIMgr.SendBroadcastMessage=function(self,event,...)
  if event==WindowMsgEnum.Common.E_MSG_ITEM_CHANGE then homeCap=ActorData.GetEnergyMax() end
  return broadcast(self,event,...)
end
if case=="packed-daily-tasks-badges" then
  DailyTaskService.CommonTaskRewardReq(0,1)
  flush()
  assert(ActorData.GetLevel()==12 and ActorData.GetExp()==0 and leveled==1)
  assert(homeCap==135,"level 12 home energy limit "..tostring(homeCap))
  assert(#profile().badges==3 and count(21000004)==120)
  take(0,1,true)
  assert(#profile().badges==3)
  return
end
if case=="packed-daily-tasks-restart" then
  assert(row(1).state==state.REWARD and row(4).state==state.REWARD)
  assert(row(3).taskId==70053009 and row(3).value==0)
  merit(40,40)
  assert(DailyTaskData.IsRewardGot(70071001,3) and DailyTaskData.IsRewardGot(70071101,2))
  take(2,70071101,true)
  now=now+86400
  DailyTaskService.GetCommonTaskInfoReq()
  flush()
  merit(0,40)
  assert(count(21000015)==40)
  assert(not DailyTaskData.IsRewardGot(70071001,3) and DailyTaskData.IsRewardGot(70071101,2))
  assert(row(1).state==state.FINISHED and row(3).taskId==70053005 and row(4).value==0)
  take(3,0,true)
  now=now-86400
  take(0,1,true)
  return
end
assert(row(1).state==state.FINISHED and row(1).value==1 and row(4).taskId==70053009)
assert(row(2).value==0 and row(5).state==state.NORMAL and DailyTaskData.CanDailyTask())
merit(0,0)
assert(count(21000015)==40)
assert(send("GetTaskRefreshStampReq",{}).refreshStamp[ProtoEnum.TASK_BELONG_TYPE.TBT_COMMON]
  ==DailyTaskData.GetRefreshStamp())
take(0,2,true)
take(2,70071101,true)
take(3,0,true)
take(0,6,true)
local initial=DailyTaskData.GetRefreshStamp()
local result,seq=take(0,1)
-- The client removes both merit counters from goods before displaying it.
assert(#result.goods==2 and #opened==1 and opened[1].itemId==21000005,
  ("goods=%d visible=%d"):format(#result.goods,#opened))
assert(ActorData.GetExp()==80 and ActorData.GetLevel()==8 and count(21000005)==0)
assert(row(1).state==state.REWARD and RedDotTask.CanDailyTarget() and RedDotTask.CanGrowTarget())
merit(20,20)
take(0,1,false,seq)
take(0,1,true)
take(2,70071201,true)
take(2,70071101)
assert(count(21000001)==1700)
DailyTaskService.CommonTaskRewardReq(3,0)
flush()
assert(ActorData.GetLevel()==9 and ActorData.GetExp()==0 and leveled==1)
assert(homeCap==ActorData.GetEnergyMax())
assert(count(21000004)==115 and count(21000001)==1720 and count(21000003)==6000)
assert(not RedDotTask.CanDailyTarget())
CardLevelUpWindow={RefreshLvUp=function()end}
CardMgr.InitData(10000101)
CardService.LevelupCardReq(10000101,{[103]=100})
flush()
assert(row(4).state==state.FINISHED and row(2).value==100)
DailyTaskService.CommonTaskRewardReq(0,4)
flush()
merit(40,40)
assert(PassportData.infoArr[1].dailyTask[3].value==40)
send("CommonTaskReplaceReq",{index=3,refreshStamp=initial},true)
send("CommonTaskReplaceReq",{index=1,refreshStamp=DailyTaskData.GetRefreshStamp()},true)
DailyTaskService.CommonTaskReplaceReq(3)
flush()
assert(row(3).taskId==70053009 and row(3).value==0)
assert(row(3).startStamp==DailyTaskData.GetRefreshStamp())
