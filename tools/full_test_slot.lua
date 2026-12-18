-- Build-time only. Extend the generated maximum roster and campaign fixture.
-- No device data, account identifiers or slot ledger are imported.
package.path="runtime/?.lua;.local/reference/?.lua;"..package.path
local json=require("StandaloneJson")
Proto,TableData=require("Proto"),require("TableData")
function T(id) return tostring(id) end
local get=TableData.GetTable
local function c(n,id) return assert(TableData.GetConfig(id,n,true),n.." "..tostring(id)) end
local function sorted(t) local a=json.array() for k in pairs(t or {})do a[#a+1]=k end table.sort(a) return a end

local result=json.decode(io.read("a"))
local p=result.envelope.profile
local now=os.time()
p.badges=json.array()
p.guide=nil
p.actor.createStamp=now-30*86400
local shared={json=json,clock=require("StandaloneClock").new({now=function()return now end})}
for _,name in ipairs({"Guild","Activities","Trials","Teams","Mail","Items","Wallet","Rewards","Badges","Mainline","GuildBattle","Depths","Rogue","Festivals"}) do
  shared[name:lower()]=require("Standalone"..name)
end
shared.battle=shared.guildbattle
local ctx={session={},now=now}
local function allocate()p._store.lastUid=p._store.lastUid+1;return p._store.lastUid end
local r={}
local function write(name,apply,after,project)
 r[name]=function(req,cc)
  local value,code=apply(p,req,cc.session,allocate,cc.now)
  if not value then return nil,code end
  return project and project(value,p) or value,nil,nil,{receipt={result=value},profile=p}
 end
end
for _,name in ipairs({"teams","guild","mainline","guildbattle","activities"})do
   shared[name].bind(r,p,write,json,shared)
end

p.actor.loginDays=30
local budget,node=0,24040101
for _,card in ipairs(p.cards)do budget=budget+card.grade end
while node do
 local a=c("BaseCardHandBookGrow",node)
 if budget<a.star_cost then break end
 p.actor.activeHandBookGrowId,budget,node=node,budget-a.star_cost,a.next
end
local ids,positions=json.array(),{}
local picked={147,131,115,132,116,133,149,117}
local squares={804,806,603,607,402,405,204,207}
for i,num in ipairs(picked)do
 local id=10000000+num
 ids[i]=id
 for _,card in ipairs(p.cards)do if card.cardId==id then positions[card.cardUid]=squares[i] end end
end
p.teams[1]={teamId=1,uin=p.actor.uin,name="满配测试",cardIds=ids}
local common=ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON
local mapId=c("BaseStage",result.stats.lastStage).map_id
ctx.session.prepareMap=mapId
assert(r.SaveStagePrepareInfoReq({prepareStoreSceneType=common,cardUid2Pos=positions,leaderCardId=ids[1]},ctx))
assert(#sorted(p.commonFormation.cardUid2Pos)==8)
shared.activities.settle(p,shared.clock,now)
shared.depths.settle(p,shared.clock,now)
local w=p.abyssWeek
local d={period={start=w.start,claims={},passed={},scores={},targets={}},permanent={}}
p.depths=d
p.exploration={mapId=75000001,rookieFinished=true,rookieReward=false,done={}}
for id,row in pairs(get("BaseManorEvent"))do
 if row.map_id==75000001 and row.site and row.reset_type~=2 and
  (row.type==14 or row.type==1 and row.sub_type>=1 and row.sub_type<=4) then
   p.exploration.done[tostring(id)]=now-5400
   if row.sub_type==3 then w.materials=w.materials+1 elseif row.sub_type==2 or row.sub_type==4 then w.events=w.events+1 end
 end
end
for _,cid in ipairs(sorted(get("BaseChapter")))do
 local ch=c("BaseChapter",cid)
 local k=ch.type
 if shared.depths.handles(k) then
  if k>=41 and k<=43 then d.permanent["lord"..k]=cid end
  if k==71 and (ch.next or 0)==0 then
   d.permanent.mountain=cid
   p.mountain.passed,p.mountain.current=ch.stages[#ch.stages],0
  end
  for _,sid in ipairs(ch.stages)do
   local st=c("BaseStage",sid)
   assert(st.chapter_type==k and st.chapter_id==cid)
   if k==8 then
    local score=3000
    for _,j in ipairs(st.challenge_condition)do score=math.max(score,tonumber(c("BaseStageChallenge",j).condition[1]:match("^11:(%d+)")) or 0) end
    d.period.scores[tostring(sid)]=score
    d.permanent["score"..sid]=score
   else
    local weekly=k>=61 and k<=63
    local dest=weekly and d.period.passed or d.permanent
    dest[tostring(sid)]={uin=p.actor.uin,stageId=sid,sceneType=k,chapterId=cid,challengeCount=1,challengeStamp=now-3200}
   end
  end
 end
end
while get("BaseSealOnHookLevel")[21000030001+p.mountain.level] do p.mountain.level=p.mountain.level+1 end
p.mountain.since,p.mountain.up=now-14400,now-15000
w.challenge,w.explored=true,true
local plots={}
for _,id in ipairs(p.plotIdLst) do plots[id]=true end
local function addplot(key)
 if key and get("BasePlotPart")[key] then plots[key]=true end
end
p.festivals={}
for _,a in ipairs(shared.festivals.catalog())do
 local state={stages=json.array()}
 p.festivals[tostring(a.id)]=state
 local seen={}
 for _,f in ipairs({"common_chapter_ids","cream_chapter_ids","boss_chapter_ids"})do
  local specs=a.config[f]
  if type(specs)=="string" then specs={specs} end
  for _,spec in ipairs(specs or {})do
   local key,pre=spec:match("^(%d+):(%d+)")
   local ch=c("BaseChapter",tonumber(key))
   assert(ch.type==21 or seen[tonumber(pre)],spec)
   for _,id in ipairs(ch.stages)do
    local stage=c("BaseStage",id)
    assert(stage.chapter_id==ch.id and not seen[id])
    seen[id]=true
    state.stages[#state.stages+1]=id
    addplot(stage.story_id)
   end
  end
 end
 for _,id in ipairs(a.config.story_id or {})do
  local story=get("BaseStory")[id]
  if story then for _,part in ipairs(story.story_ids)do addplot(part) end end
 end
end
p.plotIdLst=sorted(plots)

assert(r.QuickJoinGuildReq({},ctx))
local guild=p.guild
for _,g in ipairs(guild.directory) do if g.id==guild.current then g.level,g.exp,g.beginLevel=10,0,10 end end

local s={level=1,exp=0,high=0,cleared=9,talents=sorted(get("BaseRogueTalent")),pics={},rewarded=0,sweeps=0,week=w.start,metrics={},best={},wins={}}
p.rogue=s
while get("BaseRogueLevel")[50800001000+s.level+1] do s.level=s.level+1 end
for _,a in ipairs({{1,"BaseRogueTreasure"},{2,"BaseRogueEvent"},{3,"BaseRogueEndingPool"},{4,"BaseRogueHoly"}})do
 local row={};s.pics[tostring(a[1])]=row
 for key,v in pairs(get(a[2]))do
  if a[1]~=3 then row[tostring(key)]=false
  elseif v.ending_id then row[tostring(v.ending_id)]=false end
 end
end
local last=c("BaseRogueNode",50916106)
local record={start=now-5600,stop=now-3400,won=true,difficulty=s.cleared,level=s.level,ending=50806104,
 layer=c("BaseRogueChapter",last.chapter_id).layer_index,chapter=last.chapter_id,
 cards=ids,done=json.array(),levels={},attributes={},hp={},treasures=json.array(),holy=json.array(),stats={}}
for i=50916101,last.id do if get("BaseRogueNode")[i]then record.done[#record.done+1]=i end end
for i=1,15 do record.treasures[i]=sorted(get("BaseRogueTreasure"))[i] end
local points=0
local stats={[1]=6,[2]=32,[3]=24,[4]=12,[5]=4,[6]=6,[9]=#record.treasures,[10]=2100,[11]=80,[12]=#record.cards,[13]=350}
for _,id in ipairs(sorted(get("BaseRogueScore")))do
 local v=get("BaseRogueScore")[id]
 local n=stats[v.type] or 0
 record.stats[tostring(v.type)]=n
 if v.type==1 then
  local i=0
  for item in tostring(v.score_unit):gmatch("%d+")do i=i+1;if i<=n then points=points+tonumber(item) end end
 elseif tonumber(v.score_unit)then points=points+tonumber(v.score_unit)*n end
end
for i=0,s.cleared do
 local score=math.floor(points*c("BaseRogueDifficulty",50803100+i).score_ratio/10000)
 s.best[tostring(i)],s.wins[tostring(i)]=score,2
end
s.high=s.best[tostring(s.cleared)]
record.score=s.high
s.record=record
s.metrics={["702"]=2000,["703"]=stats[3],["705"]=stats[13],["706"]=stats[4]+stats[5]+stats[6],["708"]=stats[10]}
for _,entry in pairs(get("BaseRogueTrends"))do
 local t=c("BaseTask",entry.task_id)
 local a,b=t.task_parameter, tostring(t.task_condition)
 if b=="701" then local k=tostring(a[3]);s.wins[k]=math.max(s.wins[k] or 0,tonumber(a[1]))
 elseif s.metrics[b] then s.metrics[b]=math.max(s.metrics[b],tonumber(a[2])) end
end

p._store=nil
p=json.decode(json.encode(p))
assert(require("StandaloneBootstrap").validProfile(p,json))
assert(require("StandaloneGuild").valid(p,json))
assert(p.actor.level==60 and #p.cards==107 and #p.badges==0 and #sorted(p.commonFormation.cardUid2Pos)==8)
local skills=0
for _,row in ipairs(p.cards)do
 local base=c("BaseCard",row.cardId)
 assert(base.grade_max==row.grade and base.quality_max==row.quality)
 assert(row.level==c("BaseCardQualityUp",row.cardId*1000+row.quality).card_level_max)
 assert(c("BaseCardLevelUp",base.grow_model_id*1000+row.level).level_show==120)
 for k,v in pairs(row.skill2Level)do assert(c("BaseSkill",tonumber(k)).max_level==v);skills=skills+1 end
end
assert(skills==642)

io.write(json.encode(p))
