package.path="runtime/?.lua;"..arg[1].."/?.lua"
local tutorial=require("StandaloneTutorial")
local json=require("StandaloneJson")
local isolated=arg[1]=="isolated"
if isolated then
  local steps={[70720000]={step1={70710000}},[70720001]={key1=70710014}}
  TableData={GetConfig=function(id,t) assert(t=="BaseGuideProcess"); return steps[id] end}
else
  TableData=require("TableData")
end
local p={actor={level=1,uin=10001}}
assert(tutorial.valid(p,json) and not tutorial.enabled(p))
tutorial.create(p,json)
p=json.decode(json.encode(p))
assert(tutorial.enabled(p) and tutorial.valid(p,json))
local function handle()
  local r={EnterGameReq=function()return {actorExist=true,actor=p.actor} end}
  tutorial.bind(r,p,function(name,f)
    r[name]=function(a) return f(p,a,{},nil,1700000000) end
  end,json,{})
  return r
end
local prefs={GetString=function() return "10120" end,SetString=function() error("wrote shared preferences") end}
PLAYER_PREF_ENUM={PROLOGUE_COMPLETE="PROLOGUE_COMPLETE"}
PlayerPrefsUtil=prefs
assert(not handle().EnterGameReq().actorExist)
assert(prefs.GetString("PROLOGUE_COMPLETE")=="")
assert(prefs.GetString("OTHER")=="10120")
prefs.SetString("PROLOGUE_COMPLETE","10120")
assert(not handle().EnterGameReq().actorExist)
assert(handle().CreateActorReq({}).actor.uin==10001)
p=json.decode(json.encode(p))
assert(handle().EnterGameReq().actorExist)
assert(not handle().CreateActorReq({}))
if not isolated then
local intro=TableData.GetConfig(70010018,"BaseFixed").int_value
local first=TableData.GetConfig(intro,"BasePlotPart").section_ids[1]
local section=TableData.GetConfig(first,"BasePlotSection")
local opening=TableData.GetConfig(section.dialog_ids[1],"BasePlotDialog")
assert(section.skip==0 and opening.animation_path:find("InGameCg_001",1,true))
end
assert(#handle().GetGuideProgressReq().finishedGuides==0)
local function save(id,step) return handle().FinishGuideReq({guideId=id,step=step}) end
assert(not save(70720000,70710014))
assert(not save(2147483647,70710000))
assert(save(70720000,70710000))
assert(save(70720000,70710000))
assert(save(70720001,70710014))
p=json.decode(json.encode(p))
assert(tutorial.valid(p,json))
local rows=handle().GetGuideProgressReq().finishedGuides
assert(#rows==2 and rows[2].stamp>rows[1].stamp)
assert(#rows[1].steps==1 and rows[2].steps[1]==70710014 and rows[2].uin==10001)
local list={50110102,50110104}
assert(handle().ReportOperateRecordReq({opType=3,values=list}))
list[1]=0
p=json.decode(json.encode(p))
local records=handle().GetOperateRecordReq({}).records
assert(#records==1 and records[1].uin==10001 and records[1].values[1]==50110102)
assert(#handle().GetOperateRecordReq({opTypes={1}}).records==0)
assert(not handle().ReportOperateRecordReq({opType=9,values={}}))
assert(handle().ReportOperateRecordReq({opType=3,values={}}))
assert(#handle().GetOperateRecordReq({opTypes={3}}).records[1].values==0)
p.guide.rows[1].steps[1]=-1
assert(not tutorial.valid(p,json))
