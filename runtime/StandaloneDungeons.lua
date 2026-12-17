-- T13. Scene and chapter replies are derived views. Only successful clears
-- belong in the save. The client sends one SweepStageReq per paid run.
local Dungeons = {}
local LOCKED = "DUNGEON_LOCKED"
local ENERGY, GOLD, XP = 21000004, 21000003, 21000005

local function positive(n) return math.type(n)=="integer" and n>0 end
local function config(name,id)
  if positive(id) then return TableData.GetConfig(id,name,true) end
end
local function contains(list,id)
  for _,v in ipairs(list or {}) do if v==id then return true end end
  return false
end

function Dungeons.supports(kind)
  return positive(kind) and kind>=11 and kind<=15
end

local function category(kind)
  if not Dungeons.supports(kind) then return end
  local group=config("BaseDailyDungeon",50000300+(kind-11)*100)
  if group and group.type==kind then return group end
end

-- All twelve D415 maps have the full seven-day opening mask. Reject new
-- schedule formats until the calendar rules for them have been checked.
local function available(c)
  return c.open_time=="2:1|2|3|4|5|6|0"
end

local function enoughLevel(p,condition)
  if not condition then return true end
  local level=tonumber(condition:match("^70020100:(%d+)$"))
  return level and p.actor.level>=level
end

local function unlocked(p,c,group)
  local feature=config("BaseFeature",group.feature_id)
  return feature and p.actor.level>=feature.level and enoughLevel(p,c.open_condition)
end

-- Progress slots made before T13 carry completed scene snapshots. Keep their
-- sweep eligibility without paying their first-clear bonus a second time.
local function record(p,stage)
  local entry=p.dungeons and p.dungeons.cleared[tostring(stage.id)]
  if entry then return entry end
  for _,scene in ipairs(p.scenes) do
    if scene.sceneType==stage.chapter_type and scene.unlocked then
      local info=scene.curChapterInfo
      if info and info.chapterId==stage.chapter_id then
        for _,v in ipairs(info.stages or {}) do
          if v.stageId==stage.id then return {count=math.max(1,v.challengeCount or 0),stamp=v.challengeStamp or 0} end
        end
      elseif info and scene.currentStage==0 and stage.chapter_id<scene.currentChapter then
        return {count=1,stamp=0}
      end
    end
  end
end

local function eligible(p,stage,c,group)
  if not (available(c) and unlocked(p,c,group) and enoughLevel(p,stage.open_condition)) then return false end
  if not stage.pre or stage.pre==0 then return true end
  local prev=config("BaseStage",stage.pre)
  return prev and prev.chapter_id==c.id and record(p,prev)~=nil
end

local function stageRow(id)
  local stage=config("BaseStage",id)
  local group=stage and category(stage.chapter_type)
  local c=group and config("BaseChapter",stage.chapter_id)
  if c and c.type==group.type and contains(group.chapter_id,c.id) and contains(c.stages,id)
      and stage.type==1 and stage.challenge_num==-1 and stage.challenge_reset==0 then
    return stage,c,group
  end
end

function Dungeons.current(p,req,now)
  local stage,c,group=stageRow(req.stageId)
  if not stage or req.sceneType~=stage.chapter_type or req.quickBattle or req.simulate
      or (p.clock and now<p.clock.seen) or not eligible(p,stage,c,group) then return nil,LOCKED end
  return stage
end

local function stageInfo(p,s,entry)
  return {uin=p.actor.uin,stageId=s.id,sceneType=s.chapter_type,chapterId=s.chapter_id,
    challengeCount=entry.count,challengeStamp=entry.stamp}
end

local function chapterInfo(p,c,group,json)
  local info={chapterId=c.id,stageOpenProgress=0,stages=json.array()}
  local nextId
  for _,id in ipairs(c.stages) do
    local stage=config("BaseStage",id)
    local cleared=record(p,stage)
    if cleared then
      info.stages[#info.stages+1]=stageInfo(p,stage,cleared)
    elseif not nextId then
      nextId=id
    end
    -- AdventureData compares by stage ID. The last three elemental maps in
    -- each job branch share one prerequisite, and open together.
    if cleared or eligible(p,stage,c,group) then info.stageOpenProgress=id end
  end
  return info,nextId or 0
end

local function sceneInfo(p,group,json)
  local total,info,current,c=0
  for _,id in ipairs(group.chapter_id) do
    c=config("BaseChapter",id)
    info,current=chapterInfo(p,c,group,json)
    total=total+#info.stages
  end
  local open=unlocked(p,c,group)
  return {sceneType=group.type,currentChapter=c.id,unlocked=open,inOpenTime=available(c),
    totalPassed=total,currentStage=open and current or 0,
    currentStageOpen=open and current>0 and current<=info.stageOpenProgress,curChapterInfo=info}
end

-- D415 lists drop-group IDs and preview icons, but no server quantity table.
-- Keep offline yields independent of reward_show (its numbers are UI flags).
-- Entries are keyed by the actual drop group. No event multiplier is assumed.
local yields={}
local function define(id,item,quantity,coins)
  yields[id]={item=item,quantity=quantity,coins=coins}
end
for i,n in ipairs({6000,9000,16000,24000,35000}) do define(22030100+i,GOLD,n) end
for i,n in ipairs({2000,3600,5600,8000}) do define(22030200+i,21010001,n) end
for i,item in ipairs({21040001,21040001,21040002,21040003}) do
  define(22030300+i,item,({2,5,3,2})[i],140*i)
end
for _,job in ipairs({1,2,4,5}) do
  local offset=10*(job-1)
  local high=job>2 and job-1 or job
  for i,tier in ipairs({1,1,2,3,4}) do
    local item=21030000+100*(tier==4 and high or job)+tier
    define(22030400+offset+i,item,i==2 and 2 or 1,140*(i+1))
  end
  local first=21020011+3*(job-1)
  for i,item in ipairs({21020000+job,21020005+job,21020025+job,first,first+1,first+2}) do
    define(22030500+offset+i,item,1,270*({1,2,2,3,3,3})[i])
  end
end
for i=1,4 do define(22030550+i,21020030+i,1,810) end

local function item(id,n)
  return {tupleType=ProtoEnum.TUPLE_TYPE.ITEM,itemId=id,count=n}
end

function Dungeons.drops(stage)
  local list=stage.drop_reward
  local rule=list and #list==1 and yields[list[1]]
  if not rule then return end
  local out={item(rule.item,rule.quantity)}
  if rule.coins then out[2]=item(GOLD,rule.coins) end
  return out
end

-- Both live wins and sweeps settle into the caller's single slot transaction.
-- Team XP and level-up grants are synchronized separately from visible drops.
function Dungeons.win(p,stage,result,allocate,now,shared)
  local prev=record(p,stage)
  local normal=Dungeons.drops(stage)
  local costs=shared.rewards.append(stage.cost)
  if not normal or #costs~=1 or costs[1].itemId~=ENERGY then return nil,LOCKED end
  local first=not prev and shared.rewards.append(stage.first_reward) or shared.json.array()
  local grants={item(XP,2*costs[1].count)}
  for _,v in ipairs(first) do grants[#grants+1]=v end
  for _,v in ipairs(normal) do grants[#grants+1]=v end
  local paid,reason=shared.rewards.applyTeam(p,costs,grants,shared,allocate,now)
  if not paid then return nil,reason end
  local entry={count=(prev and prev.count or 0)+1,stamp=now}
  p.dungeons=p.dungeons or {schema=1,cleared={}}
  p.dungeons.cleared[tostring(stage.id)]=entry
  if shared.dailyTasks then shared.dailyTasks.progress(p,now,202,1) end
  result.info=stageInfo(p,stage,entry)
  result.firstPass,result.FirstItemDrops,result.itemDrops=not prev,first,normal
  return true
end

function Dungeons.valid(p,json)
  local state=p.dungeons
  if state==nil then return true end
  if not json.isObject(state) or state.schema~=1 or not json.isObject(state.cleared) then return false end
  for key,row in pairs(state.cleared) do
    if type(key)~="string" or not key:match("^50130[1-5]%d%d$") or not json.isObject(row)
        or not positive(row.count) or row.count>0x7fffffff or not positive(row.stamp) then return false end
  end
  return true
end

function Dungeons.bind(replies,p,write,json,shared)
  local scenes,chapters,stages=replies.GetSceneInfoReq,replies.GetChapterStageReq,replies.GetOpenStagesReq
  replies.GetSceneInfoReq=function(req)
    local out=scenes(req)
    local present={}
    for i,scene in ipairs(out.sceneInfos) do
      local group=category(scene.sceneType)
      if group then
        out.sceneInfos[i]=sceneInfo(p,group,json)
        present[group.type]=true
      end
    end
    for _,kind in ipairs(req.sceneTypes or {}) do
      local group=category(kind)
      if group and not present[kind] then
        out.sceneInfos[#out.sceneInfos+1]=sceneInfo(p,group,json)
        present[kind]=true
      end
    end
    return out
  end
  replies.GetChapterStageReq=function(req)
    local rest,list,seen={},{},{}
    for _,id in ipairs(req.chapterIds or {}) do
      local c=config("BaseChapter",id)
      local group=c and category(c.type)
      if group and contains(group.chapter_id,id) then
        if not seen[id] then list[#list+1]=chapterInfo(p,c,group,json) end
        seen[id]=true
      else
        rest[#rest+1]=id
      end
    end
    local out=chapters({chapterIds=rest})
    for _,info in ipairs(list) do out.sceneChapters[#out.sceneChapters+1]=info end
    return out
  end
  replies.GetOpenStagesReq=function(req)
    local out=stages(req)
    for _,id in ipairs(req.stageIds or {}) do
      local stage,c,group=stageRow(id)
      if stage and eligible(p,stage,c,group) then out.openStageIds[#out.openStageIds+1]=id end
    end
    return out
  end
  replies.ActivityGetStageDropMultiReq=function(req)
    if not stageRow(req.stageId) then return nil,"BATTLE_UNAVAILABLE" end
    return {stageId=req.stageId,dropMultis={}}
  end
  write("SweepStageReq",function(draft,req,_,allocate,now)
    local stage,c,group=stageRow(req.stageId)
    if not stage or stage.sweep_type~=1 or not eligible(draft,stage,c,group)
        or not record(draft,stage) or (draft.clock and now<draft.clock.seen) then
      return nil,"DUNGEON_SWEEP_LOCKED"
    end
    local result={}
    local ok,reason=Dungeons.win(draft,stage,result,allocate,now,shared)
    if not ok then return nil,reason end
    return {stageId=stage.id,rewards=result.itemDrops,level=draft.actor.level,
      exp=draft.actor.exp,activityDrops=json.array()}
  end)
end

return Dungeons
