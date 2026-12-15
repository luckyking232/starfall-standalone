-- Load the real D415 response listeners and red-dot predicates. Inspect
-- their cache immediately after each draw without reopening the pass page.
local case,login,menu,drain,path,read,waiter=...
local now=1797282000
os.time=function()return now end
require("PassportData")
require("PassportService")
require("RedDot_Passport")
RED_DOT_DATA_TYPE.PASSPORT=5678
RED_DOT_DATA_TYPE.ACTIVITY_DUNGEON=5679
local notifications=0
RedDotMgr.UpdateNode=function(node)
  if node==RED_DOT_DATA_TYPE.PASSPORT then notifications=notifications+1 end
end
local function flush()
  drain()
  local log=read(path.."diagnostics/lua.log")
  assert(#waiter.waitMsgTable==0 and not log:find("dispatch%-error") and not log:find("encode%-error")
    and not log:find("push%-unknown") and not log:find("refresh%-error"),log:sub(-700))
end
local function raw()return read(path.."profile.json")end
local function send(name,request,fail,retry)
  local old,sequence=raw(),Net.msgSequence
  local response,errorCode
  Net.Send(name.."Req",request,function(msg)response=msg end,
    function(code)errorCode=code end,retry,retry~=nil)
  flush()
  if fail then assert(errorCode and not response and old==raw(),name)
  elseif retry then assert(old==raw() and not errorCode,name)
  else assert(response and not errorCode,name) end
  return response,sequence
end
local states=ProtoEnum.TASK_STATE
local function check(count,claimed)
  local info=assert(PassportData.infoArr[1])
  local expected=claimed and states.REWARD or count==30 and states.FINISHED or states.NORMAL
  local found
  for _,task in ipairs(info.totalTask) do
    if TableData.GetConfig(task.taskId,"BaseTask").task_condition==504 then
      assert(not found and task.value==count and task.state==expected,
        ("expected %d draws, got %s, state %s"):format(count,tostring(task.value),tostring(task.state)))
      found=task
    else assert(task.value==0) end
  end
  assert(found and RedDotPassport.TotalTaskComplete(info.passPortId)==(expected==states.FINISHED))
  return info,found
end
local phases=0
for _,config in pairs(TableData.GetTable("BaseBattlePassport")) do
  if config.group_id==1 then
    local matches=0
    for _,id in ipairs(config.period_task) do
      local row=TableData.GetConfig(id,"BaseTask")
      if row.task_condition==504 then
        assert(row.task_parameter[1]==30 and row.passport_exp==75)
        matches=matches+1
      end
    end
    assert(matches==1)
    phases=phases+1
  end
end
assert(phases==28)
login.OnShowAnimationEnd()
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess)
PassportService.GetBattlePassInfoReq()
flush()
local beginner={gachaMode=24001012}
local regular={gachaMode=24001022}
local act={actId=70060295,gachaMode=24002022}
if case=="packed-gacha-passport" then
  check(0)
  send("UseItem",{itemUid=503,count=1,params="1"})
  send("DoActGacha",act,true)
  send("ChooseActGacha",{actId=act.actId,choosePool=24000102})
  PassportService.GetBattlePassInfoReq()
  flush()
  check(0)
  local before=notifications
  local ten,seq=send("DoGacha",regular)
  assert(#ten.drops==10)
  check(10)
  assert(notifications>before)
  send("DoGacha",regular,false,seq)
  check(10)
  send("DoActGacha",act)
  check(20)
  send("DoActGacha",{actId=act.actId,gachaMode=24002021})
  check(21)
  send("DoActGacha",act,true)
  check(21)
  send("DoGacha",beginner)
  check(30)
  return
end
local info,task=check(30)
local claim={phaseId=info.passPortId,taskUid=task.uid}
local reward,seq=send("BattlePassTaskReward",claim)
assert(reward.exp==75 and reward.info.lv==2 and reward.info.exp==15 and reward.info.expLimit==75)
send("BattlePassTaskReward",claim,false,seq)
send("BattlePassTaskReward",claim,true)
send("DoGacha",beginner)
send("DoGacha",beginner)
assert(check(30,true).expLimit==75)
now=info.endStamp+1
send("GetGachaExtra",{gachaId=24000001,cardId=10000131})
PassportService.GetBattlePassInfoReq()
flush()
assert(check(0).passPortId~=info.passPortId)
send("BattlePassTaskReward",claim,true)
send("DoGacha",{gachaMode=24001021})
check(1)
now=now-86400
send("DoGacha",{gachaMode=24001021})
check(2)
