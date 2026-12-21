package.path="runtime/?.lua;"..arg[1].."/?.lua;"..package.path
TableData,Proto=require("TableData"),require("Proto")
local seals=require("StandaloneSeals")
local waitMsg,levelUpTweener=true,{}
local selectedTabIndex,selectedMainSealTabIndex=1,1
local draws,stats=0,0
local function RefreshMainSealPanel(i,k)
  assert(i==1 and k==1)
  draws=draws+1
end
local function RefreshAttributeAdditions(i)
  assert(i==1)
  stats=stats+1
end
local function SelectTab()
  RefreshMainSealPanel(selectedTabIndex,selectedMainSealTabIndex)
  RefreshAttributeAdditions(selectedTabIndex)
end
package.loaded.SealWindow={
  OnClose=function() return waitMsg,levelUpTweener end,
  OnShown=function() if false then SelectTab() end end,
}
WinResConfig={SealWindow={name="seals"}}
UIMgr={IsWindowOpen=function(_,name) return name=="seals" end}
local row={bigSealLevel=1,bigSealQuality=0}
SealData={GetEquippedSealsInfoByJob=function(job) assert(job==1) return row end}
local funds=2000000
ActorData={GetItemCount=function() return funds end}
local warnings,queue=0,{}
FloatTipsUtil={ShowWarnTips=function() warnings=warnings+1 end}
LeanTween={delayedCall=function(_,fn) table.insert(queue,fn) end}
CS={UnityEngine={Input={touchCount=0}}}
local current=true
local session={isCurrent=function() return current end}
local commits={}
local function send(job,level)
  assert(job==1)
  commits[#commits+1]=level
  seals.redraw()
end
local function action(target)
  waitMsg=true
  local upvalueTargetLevel=target
  local function response() return waitMsg,upvalueTargetLevel end
  assert(seals.hold(session,{job=1,toLevel=target},response,send))
  assert(not waitMsg)
end
local function tick()
  local timers=queue
  queue={}
  for _,fn in ipairs(timers) do fn() end
end

local threshold=15
local function tap() return waitMsg,threshold end
assert(not seals.hold(session,{job=1,toLevel=2},tap,send))
assert(seals.needsRefresh(tap,{toLevel=2}))
assert(not seals.needsRefresh(function() end,{toLevel=15}))
CS.UnityEngine.Input.touchCount=1
action(2)
tick()
assert(#commits==0)
for i=3,10 do action(i) end
action(10)
assert(row.bigSealLevel==10 and #commits==0)
CS.UnityEngine.Input.touchCount=0
tick()
assert(#commits==1 and commits[1]==10 and not levelUpTweener)
waitMsg=true
assert(not seals.needsRefresh(tap,{toLevel=11}))
assert(seals.needsRefresh(tap,{toLevel=15}))
action(13)
action(15)
assert(#commits==2 and commits[2]==15 and not session.sealHold)
tick()
assert(#commits==2 and stats==2 and draws==2)
-- Only one step affordable. The cached inventory has not been debited yet.
row.bigSealLevel=1
funds=500
action(2)
action(3)
tick()
assert(warnings==1 and commits[3]==2 and row.bigSealLevel==2)
funds=2000000
action(3)
seals.flushHold(session)
tick()
assert(#commits==4 and commits[4]==3)
action(4)
current=false
tick()
assert(#commits==4 and not session.sealHold)
print("SEAL_HOLD_OK")
