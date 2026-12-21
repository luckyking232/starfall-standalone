-- D415 岩宿涉川的远途. Store ids, choices and health, never protobuf objects.
-- Integer-keyed maps and the recruitable card views are rebuilt on demand.
local Rogue={}
local THEME=50800001
local INVALID="ROGUE_INVALID"
local array
local function cfg(name,id)
  if math.type(id)=="integer" and id>0 then return TableData.GetConfig(id,name,true) end
end
local function has(t,id)
  for _,v in ipairs(t or {}) do if v==id then return true end end
end
local function numeric(t)
  local out={}
  for k,v in pairs(t or {}) do out[tonumber(k)]=v end
  return out
end
local function add(t,id)
  if not has(t,id) then t[#t+1]=id end
end
local function memory(p)
  return p.rogue or {level=1,exp=0,high=0,cleared=0,talents=array(),pics={},rewarded=0}
end
local function running(p)
  return p.rogue and p.rogue.run
end
local function modifiers(r)
  local changes={0,0,0,0,0}
  for _,id in ipairs(r.treasures or {}) do
    local t=cfg("BaseRogueTreasure",id)
    if t.function_type==4 then
      local low,high,amount=t.function_parameter:match("^(%d+):(%d+):(-?%d+)$")
      for i=tonumber(low),tonumber(high) do changes[i]=changes[i]+tonumber(amount) end
    end
  end
  return changes
end
local function bonus(r,kind)
  local total=0
  for _,id in ipairs(r.treasures) do
    local t=cfg("BaseRogueTreasure",id)
    if t.function_type==kind then total=total+tonumber(t.function_parameter) end
  end
  return total
end
local function theme(p,snapshot)
  local s=memory(p)
  local r=snapshot or s.run or {}
  return {uin=p.actor.uin,themeId=THEME,level=s.level,exp=s.exp,topScore=s.high,
    rewardedLevel=s.rewarded,unlockedDifficultyLevel=math.min(9,s.cleared+1),
    curDifficultyLevel=r.difficulty or 0,chapterId=r.chapter,running=s.run~=nil,
    talentIds=s.talents,totalTalent=#s.talents,initTreasureIds=r.initial or {},
    treasureIds=r.treasures or {},holyIds=r.holy or {},cardIds=r.cards or {},
    startTime=r.start,starAttribPointAddCosts=modifiers(r),freeEnhanceCardTimes=r.free or 0,
    onceEffTreasures={},keyStoryIds=r.stories or {},
    sweepCount=s.sweeps or 0,handBookGrowId=p.actor.activeHandBookGrowId,attrItemIds=p.actor.attrItemIds}
end
local function cards(p,r,shared)
  local rows={}
  for _,id in ipairs(r.cards) do
    local info=shared.card(p,id)
    local k=tostring(id)
    if info then
      if r.hp[k] then info.attributes[ProtoEnum.ATTR_ID.HP]=r.hp[k] end
      rows[#rows+1]={uin=p.actor.uin,themeId=THEME,cardId=id,info=info,
        attribLevels=numeric(r.levels[k]),rogueAttributes=r.attributes[k] or {}}
    end
  end
  return rows
end
local function chapter(p)
  local r=running(p)
  if not r then return end
  local cur=r.node
  local n={}
  if cur then
    for k,v in pairs(cur) do n[k]=v end
    n.shopTreasure2Prices=numeric(cur.shopTreasure2Prices)
  end
  return {uin=p.actor.uin,themeId=THEME,layerIndex=r.layer,chapterId=r.chapter,
    finishedNodeIds=r.done,curNode=cur and n or nil,stats=numeric(r.stats),finishLayer=r.layer-1,
    nextNode2StageIds=numeric(r.preview),nextNode2PoolId=numeric(r.pools),usedPoolIds=r.used}
end
local function stat(r,key,val)
  local k=tostring(key)
  r.stats[k]=(r.stats[k] or 0)+val
end
local function roll(r,n)
  r.seed=(r.seed*1664525+1013904223)&0x7fffffff
  return 1+(r.seed>>7)%n
end
local function pick(r,id,skip)
  local t=cfg("BaseRogueTreasureDrop",id)
  local list,total={},0
  for _,v in ipairs(t and t.drop or {}) do
    local key,w,c=v:match("^(%d+):(%d+):(%d+)")
    key,w=tonumber(key),tonumber(w)
    if key and w>0 and not has(r.treasures,key) and not (skip and skip[tostring(key)]) then
      total=total+w
      list[#list+1]={key,total,tonumber(c)}
    end
  end
  if total>0 then
    local x=roll(r,total)
    for _,v in ipairs(list) do if x<=v[2] then return v[1],v[3] end end
  end
end
local function matches(range,x)
  return not range or (x>=range[1] and x<=(range[2] or range[1]))
end
local function pool(r,kind)
  local nextIds,all={},{}
  for id,c in pairs(TableData.GetTable("BaseRoguePool")) do
    if c.type==kind and matches(c.difficulty_range,r.difficulty) and matches(c.layerIndex_range,r.layer) then
      all[#all+1]=id
      if not has(r.used,id) then nextIds[#nextIds+1]=id end
    end
  end
  if #nextIds==0 then nextIds=all end
  if #nextIds>0 then
    table.sort(nextIds)
    return cfg("BaseRoguePool",nextIds[roll(r,#nextIds)])
  end
end
local function preview(r)
  r.preview,r.pools={},{}
  local last=r.done[#r.done]
  local row=last and cfg("BaseRogueNode",last)
  local options={}
  if row then
    for _,id in ipairs(row.next or {}) do options[#options+1]=id end
  else
    for id,n in pairs(TableData.GetTable("BaseRogueNode")) do
      if n.chapter_id==r.chapter and not next(n.pre or {}) then options[#options+1]=id end
    end
  end
  table.sort(options)
  for _,id in ipairs(options) do
    local node=cfg("BaseRogueNode",id)
    local key=tostring(id)
    local draw=pool(r,node.type)
    r.pools[key]=draw and draw.id or 0
    if node.type<=3 and draw then
      r.preview[key]=tonumber(draw.parameter)
      if r.finalStage and node.type==3 then r.preview[key]=r.finalStage end
    end
  end
  return #options
end
local function layer(r,index)
  local list={}
  for id,c in pairs(TableData.GetTable("BaseRogueChapter")) do
    if c.group_id==101 and c.layer_index==index then list[#list+1]=id end
  end
  if #list==0 then return end
  table.sort(list)
  r.layer,r.chapter=index,list[roll(r,#list)]
  r.done,r.node=array(),nil
  preview(r)
end
local function shop(r)
  local n=r.node
  local amount,drop=cfg("BaseRogueNode",n.nodeId).parameter:match("^(%d+)|(%d+)")
  local prices={}
  local factor=10000+bonus(r,8)
  for _=1,tonumber(amount)+bonus(r,17) do
    local id,c=pick(r,tonumber(drop),prices)
    if id then prices[tostring(id)]=math.max(1,c*factor//10000) end
  end
  n.shopTreasure2Prices=prices
end
local function enter(r,id)
  local key=tostring(id)
  local poolId=r.pools[key]
  if not poolId or #r.cards==0 or r.node and not r.node.finished then return end
  local node=cfg("BaseRogueNode",id)
  if not node or node.chapter_id~=r.chapter then return end
  local draw=cfg("BaseRoguePool",poolId)
  local n={nodeId=id,rewardOptions=array(),doneRewardOptions=array(),shopResetCount=0}
  r.node=n
  if draw then add(r.used,poolId) end
  if node.type<=3 then
    n.stageId=r.preview[key]
    if not cfg("BaseStage",n.stageId) then return end
  elseif node.type==12 then
    n.eventId=draw and tonumber(draw.parameter)
    local event=cfg("BaseRogueEvent",n.eventId)
    if not event then return end
    n.eventStoryId=event.story_id
  elseif node.type==11 then shop(r)
  elseif node.type==13 then
    n.supplyRewardCount=tonumber(node.parameter)
    n.jobDone=true
  else return end
  for _,spec in ipairs(node.reward_option or {}) do
    local reward,chance=spec:match("^(%d+):(%d+)")
    if reward and roll(r,10000)<=tonumber(chance) then n.rewardOptions[#n.rewardOptions+1]=tonumber(reward) end
  end
  return true
end

local function state(p,shared)
  local r=running(p)
  return {themeInfo=theme(p),chapterInfo=chapter(p),cardInfos=r and cards(p,r,shared) or {}}
end
local function reveal(s,kind,id)
  local k=tostring(kind)
  s.pics[k]=s.pics[k] or {}
  s.pics[k][tostring(id)]=true
end
local function treasure(p,id)
  local r=running(p)
  if not cfg("BaseRogueTreasure",id) or has(r.treasures,id) then return end
  add(r.treasures,id)
  reveal(p.rogue,1,id)
  stat(r,9,1)
  return id
end
-- Recipes in D415 combine exact treasure types/tiers and specific ids.
local function assemble(s,r)
  local counts={}
  for _,id in ipairs(r.treasures) do
    local v=cfg("BaseRogueTreasure",id)
    local k=v.type..":"..v.level
    counts[k]=(counts[k] or 0)+1
  end
  local unlocked=array()
  for id,c in pairs(TableData.GetTable("BaseRogueHoly")) do
    local ok=not has(r.holy,id) and (not c.trends_condition or has(s.talents,c.trends_condition))
    for _,spec in ipairs(c.unlock_condition or {}) do
      local key,num=spec:match("^1:(%d+:%d+):(%d+)$")
      local specific=tonumber(spec:match("^2:(%d+)$"))
      if not (key and (counts[key] or 0)>=tonumber(num) or specific and has(r.treasures,specific)) then
        ok=false
        break
      end
    end
    if ok then unlocked[#unlocked+1]=id end
  end
  table.sort(unlocked)
  for _,id in ipairs(unlocked) do
    add(r.holy,id)
    reveal(s,4,id)
  end
  return unlocked
end
local function owned(p,id)
  for _,v in ipairs(p.cards) do if v.cardId==id then return v end end
end
local function initial(p,q,now,allocate)
  local diff=q.difficultyLevel
  if p.actor.level<25 or running(p) or math.type(diff)~="integer" or diff<0
      or diff>theme(p).unlockedDifficultyLevel then return end
  local s=memory(p)
  local r={seed=allocate(),difficulty=diff,start=now,initial={},cards=array(),treasures=array(),holy=array(),levels={},
    stats={},money={},stories=array(),hp={},attributes={},used=array()}
  s.run=r
  p.rogue=s
  local skip={}
  for i=1,3 do
    local id=pick(r,50806100,skip)
    if not id then return end
    skip[tostring(id)]=true
    r.initial[i]=id
  end
  layer(r,1)
  return {}
end
local function balance(r,p,id,amount,shared,allocate,now)
  if amount==0 then return {} end
  local list={{tupleType=1,itemId=id,count=math.abs(amount)}}
  if amount<0 then
    if shared.wallet.apply(p,list,{},shared,allocate,now) then return {} end
  else
    local out=shared.rewards.apply(p,{},list,shared,allocate,now)
    if out and (id==21160003 or id==21160004) then
      local k=tostring(id)
      r.money[k]=(r.money[k] or 0)+amount
      stat(r,id==21160003 and 10 or 11,amount)
    end
    return out
  end
end
local function spend(r,p,id,cost,shared,allocate,now)
  local key=tostring(id)
  if (r.money[key] or 0)<cost then return end
  if not balance(r,p,id,-cost,shared,allocate,now) then return end
  r.money[key]=(r.money[key] or 0)-cost
  if id==21160003 then r.spent=(r.spent or 0)+cost end
  return true
end
local function battleNode(p)
  local r=running(p)
  local n=r and r.node
  if n and n.stageId and not n.finished and not n.jobDone then return n end
end
function Rogue.check(p,stage)
  local n=battleNode(p)
  if n and n.stageId==stage.id then return stage end
  return nil,INVALID
end
function Rogue.init(p,init)
  local r=running(p)
  for _,unit in ipairs(init.actorLeft.unitList) do
    if not has(r.cards,unit.id) then return end
    local k=tostring(unit.id)
    unit.hp=r.hp[k] or unit.maxHp
    if unit.hp<=0 then return end
    unit.rogueAttributes=r.attributes[k]
  end
  local counts,alive={},{}
  for _,id in ipairs(r.cards) do
    if (r.hp[tostring(id)] or 1)>0 then
      local job=cfg("BaseCard",id).type
      counts[job]=(counts[job] or 0)+1
    end
  end
  for job,count in pairs(counts) do alive[#alive+1]={key=job,value=count} end
  table.sort(alive,function(a,b)return a.key<b.key end)
  init.rogueData={difficultyId=50803100+r.difficulty,chapterId=r.chapter,
    rogueTreasureIds=r.treasures,rogueHolyIds=r.holy,rogueTalentIds=p.rogue.talents,
    tokenCount=r.money["21160003"] or 0,consumeAttribPoint=r.stats["13"] or 0,
    aliveCardCounts=alive,buffIds=r.node.extraBuffIds or {}}
  return true
end
function Rogue.finish(p,stage,row)
  local n=battleNode(p)
  if not n or n.stageId~=stage.id then return nil,INVALID end
  if row.win then
    local r=running(p)
    n.jobDone=true
    local kind=cfg("BaseRogueNode",n.nodeId).type
    if kind<=3 then stat(r,kind+3,1) end
    if n.eventId then n.eventStoryId=n.afterBattle or n.eventStoryId end
    for k,hp in pairs(row.rogueHp or {}) do r.hp[k]=hp end
  end
  row.rogue=true
  return true
end
function Rogue.result(p,shared)
  return require("pb").encode("RogueNodeBattleResult",state(p,shared))
end
local function ending(r,s,group)
  local selected
  for _,v in pairs(TableData.GetTable("BaseRogueEndingPool")) do
    if v.group_id==group then
      local ok=true
      for _,rule in ipairs(v.open_condition or {}) do
        local t,arg=rule:match("^(%d+):(.+)$")
        local found=false
        for id in arg:gmatch("%d+") do
          if t=="102" and (s.pics["3"] or {})[id]~=nil or t~="102" and has(r.stories,tonumber(id)) then found=true end
        end
        if not found then ok=false end
      end
      if ok and (not selected or selected.priority<v.priority) then selected=v end
    end
  end
  return selected
end
local function record(p,x,shared)
  if not x then return end
  local out={uin=p.actor.uin,themeId=THEME,score=x.score,difficultyLevel=x.difficulty,
    level=x.level,startTime=x.start,endTime=x.stop,layerIndex=x.layer,chapterId=x.chapter,
    lastNodeId=x.node and x.node.nodeId or x.done[#x.done],cardInfos=cards(p,x,shared),
    stats=numeric(x.stats),allPass=x.won,endingId=x.ending,treasureIds=x.treasures,holyIds=x.holy}
  return out
end
local function earn(p,exp,talent,shared,alloc,now)
  local s=p.rogue
  s.exp=s.exp+exp
  while true do
    local c=cfg("BaseRogueLevel",50800001000+s.level)
    if not c or not c.next_exp or c.next_exp<=0 or s.exp<c.next_exp or not cfg("BaseRogueLevel",c.id+1) then break end
    s.exp=s.exp-c.next_exp
    s.level=s.level+1
  end
  if talent<=0 then return {} end
  return balance(nil,p,21160002,talent,shared,alloc,now)
end
local function settleRun(d,r,shared,alloc,now,won)
  local s=d.rogue
  for id,n in pairs(r.money) do
    if not balance(r,d,tonumber(id),-n,shared,alloc,now) then return end
  end
  local points=0
  for _,v in pairs(TableData.GetTable("BaseRogueScore")) do
    local n=r.stats[tostring(v.type)] or 0
    if v.type==1 then
      local i=0
      for amount in tostring(v.score_unit):gmatch("%d+") do
        i=i+1
        if i<=n then points=points+tonumber(amount) end
      end
    elseif tonumber(v.score_unit) then points=points+tonumber(v.score_unit)*n end
  end
  if not won and r.layer==1 then points=0 end
  r.score=math.max(0,math.floor(points*cfg("BaseRogueDifficulty",50803100+r.difficulty).score_ratio/10000))
  r.level,r.stop,r.won=s.level,now,won
  if won then
    if d.abyssWeek then d.abyssWeek.explored=true end
    s.cleared=math.max(s.cleared,r.difficulty)
    r.ending=r.ending or 50806101
    reveal(s,3,r.ending)
  end
  s.best=s.best or {}
  local key=tostring(r.difficulty)
  s.best[key]=math.max(s.best[key] or 0,r.score)
  s.wins=s.wins or {}
  if won then s.wins[key]=(s.wins[key] or 0)+1 end
  s.metrics=s.metrics or {}
  local function best(k,n) s.metrics[k]=math.max(s.metrics[k] or 0,n or 0) end
  best("702",r.spent)
  best("703",r.stats["3"])
  best("705",r.stats["13"])
  best("706",(r.stats["4"] or 0)+(r.stats["5"] or 0)+(r.stats["6"] or 0))
  best("708",r.stats["10"])
  if r.score>s.high then s.high,s.record=r.score,r end
  local exp=math.min(1240,r.score//10)
  local rewards=earn(d,exp,math.min(3,r.score//1000),shared,alloc,now)
  if not rewards then return end
  s.run=nil
  return {summary=r,rewards=rewards,exp=exp}
end
local function story(n,id)
  local e=cfg("BaseRogueEvent",n.eventId)
  if not e then return end
  local seen={}
  local function visit(k)
    k=tonumber(k)
    if not k or seen[k] then return end
    seen[k]=true
    local c=cfg("BaseStorySimple",k)
    if not c or k==id then return c end
    local child=visit(c.next)
    if child then return child end
    for _,nextId in ipairs(c.option_next or {}) do
      child=visit(nextId)
      if child then return child end
    end
  end
  return visit(e.story_id)
end
local function choices(p,s,now)
  local out={}
  for key,c in pairs(TableData.GetTable("BaseRogueTrends")) do
    local t=cfg("BaseTask",c.task_id)
    if t then
      local kind,args=t.task_condition,t.task_parameter
      local goal,a,b=tonumber(args[1]),tonumber(args[2]),tonumber(args[3])
      local n=0
      if kind==701 then n=(s.wins or {})[tostring(b)] or 0
      elseif kind==704 then for _ in pairs(s.pics["1"] or {}) do n=n+1 end
      elseif kind==707 then n=(s.pics["3"] or {})[tostring(b)]~=nil and 1 or 0
      elseif kind==709 then n=(s.best or {})[tostring(b)] or 0
      elseif ((s.metrics or {})[tostring(kind)] or 0)>=a then n=1 end
      local at=p.actor.createStamp+(c.unlock_time or 0)
      local claimed=(s.claimed or {})[tostring(key)]
      local status=ProtoEnum.TASK_STATE
      local done=n>=goal and now>=at
      out[#out+1]={trendId=key,finished=claimed or false,unlocked=now>=at,unlockStamp=at,taskId=t.id,
        taskInfo={uin=p.actor.uin,uid=t.id,taskId=t.id,value=math.min(n,goal),startStamp=at,
          state=claimed and status.REWARD or done and status.FINISHED or status.NORMAL}}
    end
  end
  table.sort(out,function(a,b) return a.trendId<b.trendId end)
  return out
end
function Rogue.bind(api,p,write,json,shared)
  array=json.array
  local clock=shared.clock
  local function project(v,d)
    if v.summary then
      local x=v.summary
      -- D415 Settle checks themeInfo.cardIds before opening the ending.
      -- The run is already closed, so project the completed party once.
      local view=theme(d,x)
      return {settleInfo={themeInfo=view,record=record(d,x,shared),endingId=x.ending or 0,
        rewards=v.rewards,gainThemeExp=v.exp}}
    end
    local result=state(d,shared)
    for k,x in pairs(v) do result[k]=x end
    return result
  end
  -- Only pay on a committed transition. Restoring a node, looking at its
  -- rewards or replaying a receipt must never run these effects again.
  local function benefit(d,r,out,alloc,now,trigger,only)
    local function give(id,count)
      local goods=balance(r,d,id,count,shared,alloc,now)
      if not goods then return end
      out.rewards=out.rewards or array()
      for _,v in ipairs(goods) do table.insert(out.rewards,v) end
      return true
    end
    for _,id in ipairs(only and {only} or r.treasures) do
      local t=cfg("BaseRogueTreasure",id)
      local kind,param=t.function_type,t.function_parameter
      if kind==trigger and (kind==1 or kind==5 or kind==6 or kind==12) then
        for key,n in param:gmatch("1:(%d+):(%d+)") do
          if not give(tonumber(key),tonumber(n)) then return end
        end
      elseif only and kind==2 then
        r.free=(r.free or 0)+tonumber(param)
      elseif only and kind==11 or kind==9 and trigger==9 then
        if not give(21160003,(r.money["21160003"] or 0)*tonumber(param)//10000) then return end
      end
    end
    return true
  end
  local function action(name,apply)
    write(name.."Req",function(d,q,_,allocate,now)
      local r=running(d)
      if not r then return nil,INVALID end
      local out=apply(r,q,d,allocate,now,r.node)
      if not out then return nil,INVALID end
      if out.gainTreasureId then
        if not benefit(d,r,out,allocate,now,1,out.gainTreasureId) then return nil,INVALID end
        out.unlockHolyIds=assemble(d.rogue,r)
      end
      return out
    end,nil,project)
  end
  local getInfo=api.GetRogueInfoReq
  api.GetRogueInfoReq=function()
    local out=getInfo()
    out.themeInfo=theme(p)
    out.trendInfos=choices(p,memory(p),clock:now())
    out.initialRecruitCount=math.min(4,#p.cards)
    return out
  end
  api.GetRogueStateInfoReq=function() return state(p,shared) end
  api.GetRogueTrendsReq=function(_,ctx) return {trendInfos=choices(p,memory(p),ctx.now),groupId=101} end
  api.GetRogueAllPicReq=function(q)
    return {picInfo={uin=p.actor.uin,themeId=THEME,picType=q.roguePicType,
      picId2States=numeric(memory(p).pics[tostring(q.roguePicType)])}}
  end
  api.GetRoguePicNewStateReq=function()
    local out={}
    for k,name in ipairs({"newTreasureIds","newEventIds","newEndingIds","newHolyIds"}) do
      local list={}
      for id,unread in pairs(memory(p).pics[tostring(k)] or {}) do if unread then list[#list+1]=tonumber(id) end end
      out[name]=list
    end
    return out
  end
  write("ClearRoguePicNewStateReq",function(d,q)
    local list=memory(d).pics[tostring(q.roguePicType)]
    for id in pairs(list or {}) do list[id]=false end
    return {}
  end)
  write("StartRogueGameReq",function(d,q,_,allocate,now)
    return initial(d,q,now,allocate),INVALID
  end,nil,project)
  action("ChooseRogueInitialTreasure",function(r,q,d)
    if #r.treasures~=0 or #(q.treasureIds or {})~=1 or not has(r.initial,q.treasureIds[1]) then return end
    return {gainTreasureId=treasure(d,q.treasureIds[1])}
  end)
  action("RecruitRogueInitialCard",function(r,q,d)
    if #r.cards~=0 or #r.treasures==0 or #(q.cardIds or {})~=math.min(4,#d.cards) then return end
    for _,id in ipairs(q.cardIds) do
      if not owned(d,id) or has(r.cards,id) then return end
      add(r.cards,id)
      stat(r,12,1)
    end
    return {}
  end)
  action("EnterRogueNode",function(r,q,d,alloc,now)
    if not enter(r,q.nodeId) then return end
    if r.node.eventId then reveal(d.rogue,2,r.node.eventId) end
    local kind=cfg("BaseRogueNode",q.nodeId).type
    local trigger=kind<=3 and 5 or kind==12 and 6 or kind==11 and 12
    local out={}
    if trigger and not benefit(d,r,out,alloc,now,trigger) then return end
    return out
  end)
  action("FetchRogueNodeReward",function(r,q,d,alloc,now,n)
    if not n or n.finished or not n.jobDone or not has(n.rewardOptions,q.rewardId)
        or has(n.doneRewardOptions,q.rewardId) or n.supplyRewardCount==0 then return end
    local c=cfg("BaseRogueNodeReward",q.rewardId)
    local kind,x=c.type,tonumber(c.parameter)
    local out={rewardId=q.rewardId}
    if kind==1 then
      local id=tonumber(q.param)
      if not owned(d,id) or has(r.cards,id) then return end
      add(r.cards,id)
      stat(r,12,1)
    elseif kind==2 or kind==3 then
      if kind==2 and cfg("BaseRogueNode",n.nodeId).type<=3 then
        x=x*(10000+bonus(r,7))//10000
      end
      out.rewards=balance(r,d,kind==2 and 21160003 or 21160004,x,shared,alloc,now)
      if not out.rewards then return end
    elseif kind==4 or kind==7 then
      out.gainTreasureId=treasure(d,kind==7 and x or pick(r,x))
    elseif kind==5 or kind==6 then
      local count=1
      if kind==6 then
        local values={}
        for v in c.parameter:gmatch("%d+") do values[#values+1]=tonumber(v) end
        count=values[math.min(#values,r.layer)] or 1
      end
      for _,id in ipairs(r.cards) do
        local key=tostring(id)
        local hp=r.hp[key]
        if hp and (kind==5 and hp>0 or kind==6 and hp==0 and count>0) then
          local _,stats=shared.card(d,id)
          local max=stats[ProtoEnum.ATTR_ID.MAX_HP]
          r.hp[key]=kind==5 and math.min(max,hp+max*x//10000) or max
          count=count-1
        end
      end
    else return end
    add(n.doneRewardOptions,q.rewardId)
    if n.supplyRewardCount then n.supplyRewardCount=n.supplyRewardCount-1 end
    return out
  end)
  action("FinishRogueEventStory",function(r,q,d,alloc,now,n)
    if not n or n.eventId~=q.eventId or n.finished then return end
    n.jobDone=true
    return {}
  end)
  action("BuyRogueNodeShopTreasure",function(r,q,d,alloc,now,n)
    local key=tostring(q.itemId)
    local cost=n and n.shopTreasure2Prices and n.shopTreasure2Prices[key]
    if not cost or n.finished or not spend(r,d,21160003,cost,shared,alloc,now) then return end
    local id=treasure(d,q.itemId)
    if not id then return end
    n.shopTreasure2Prices[key]=nil
    return {gainTreasureId=id}
  end)
  action("RefreshRogueNodeShop",function(r,q,d,alloc,now,n)
    if not n or n.finished or not n.shopTreasure2Prices then return end
    local limit,price=cfg("BaseRogueNode",n.nodeId).parameter:match("|(%d+)|(%d+)$")
    if n.shopResetCount>=tonumber(limit) or not spend(r,d,21160003,tonumber(price),shared,alloc,now) then return end
    n.shopResetCount=n.shopResetCount+1
    shop(r)
    return {}
  end)
  action("ExitRogueNode",function(r,q,d,alloc,now,n)
    if not n or q.nodeId~=n.nodeId or n.finished or not (n.jobDone or n.shopTreasure2Prices) then return end
    n.finished=true
    if n.eventId then stat(r,3,1) end
    stat(r,2,1)
    add(r.done,n.nodeId)
    if preview(r)==0 then
      stat(r,1,1)
      if r.layer>=5 and not r.hidden then return settleRun(d,r,shared,alloc,now,true) end
      if r.layer==4 or r.hidden then
        local e=ending(r,d.rogue,r.hidden and 102 or 101)
        r.ending,r.finalStage,r.hidden=e.ending_id,e.stage_id,e.hide_chapter_tag==1
      end
      layer(r,r.layer+1)
      local out={}
      if not benefit(d,r,out,alloc,now,9) then return end
      return out
    end
    return {}
  end)
  action("QuitRogueGame",function(r,q,d,alloc,now)
    return settleRun(d,r,shared,alloc,now,false)
  end)
  action("ChooseRogueEventBattleStory",function(r,q,d,alloc,now,n)
    if not n or n.eventId~=q.eventId or n.finished or n.jobDone then return end
    local c=story(n,q.storyId)
    if not c or not c.stage_id then return end
    n.stageId,n.eventStoryId,n.afterBattle=c.stage_id,c.id,c.next
    n.rewardOptions=array()
    for _,spec in ipairs(c.reward_option or {}) do
      local id=tonumber(spec:match("^%d+"))
      if id then add(n.rewardOptions,id) end
    end
    add(r.stories,q.storyId)
    return {}
  end)
  action("FinishRogueEventKeyStory",function(r,q,d,alloc,now,n)
    if not n or n.eventId~=q.eventId or n.finished or n.jobDone then return end
    if n.keyStoryId and n.keyStoryId==q.storyId then return {} end
    if has(r.stories,q.storyId) then return end
    local c=story(n,q.storyId)
    if not c or not c.key_tag or c.stage_id then return end
    local cost=c.option_condition or ""
    local id,count=cost:match("^103|1:(%d+):(%d+)")
    if id and not spend(r,d,tonumber(id),tonumber(count),shared,alloc,now) then return end
    local mode,delta=cost:match("^(10[12])|(-?%d+)")
    local effect,value=(c.special_reward or ""):match("^(%d+)|(%d+)")
    if delta or effect=="102" then
      local changed=false
      for _,cardId in ipairs(r.cards) do
        local _,stats=shared.card(d,cardId)
        local max=stats[ProtoEnum.ATTR_ID.MAX_HP]
        local k=tostring(cardId)
        local hp=r.hp[k] or max
        local after=hp+math.floor(max*tonumber(delta or value)/10000)
        if hp>0 and after>0 then
          r.hp[k]=math.min(max,after)
          changed=true
          if mode=="101" then break end
        end
      end
      if not changed then return end
    end
    local out={rewards=array()}
    for _,item in ipairs(shared.rewards.append(c.reward)) do
      local gains=balance(r,d,item.itemId,item.count,shared,alloc,now)
      if not gains then return end
      for _,v in ipairs(gains) do table.insert(out.rewards,v) end
    end
    if effect=="101" or effect=="103" then
      out.gainTreasureId=treasure(d,effect=="101" and pick(r,tonumber(value)) or tonumber(value))
      n.eventRandTreasure=out.gainTreasureId
    end
    add(r.stories,c.id)
    n.keyStoryId=c.id
    n.eventStoryId=c.next or c.id
    return out
  end)
  write("EnhanceRogueCardAttribReq",function(d,q,_,alloc,now)
    local r=running(d)
    if not r or not has(r.cards,q.cardId) then return nil,INVALID end
    local card=cfg("BaseCard",q.cardId)
    local k,a=tostring(q.cardId),tostring(q.attribId)
    local levels=r.levels[k] or {}
    for _,c in pairs(TableData.GetTable("BaseRogueCardAttribEnhance")) do
      if c.attrib_id==q.attribId and c.star==card.star and c.level==(levels[a] or 0)+1 then
        local cost=shared.rewards.append(c.cost)[1]
        cost.count=math.max(0,cost.count+modifiers(r)[card.star])
        if (r.free or 0)>0 then
          r.free=r.free-1
          cost.count=0
        elseif not spend(r,d,cost.itemId,cost.count,shared,alloc,now) then return nil,"ITEM_NOT_ENOUGH" end
        levels[a]=c.level
        r.levels[k]=levels
        stat(r,13,cost.count)
        local attrs=array()
        for _,v in pairs(TableData.GetTable("BaseRogueCardAttribEnhance")) do
          if v.star==card.star and levels[tostring(v.attrib_id)]==v.level then
            for _,spec in ipairs(v.add_attr) do
              local kind,id,value=spec:match("^(%d+):(%d+):(%d+)")
              attrs[#attrs+1]=id..(kind=="1" and ":"..value..":0" or ":0:"..value)
            end
          end
        end
        r.attributes[k]=attrs
        return {id=q.cardId}
      end
    end
    return nil,INVALID
  end,nil,function(v,d)
    for _,row in ipairs(cards(d,running(d),shared)) do
      if row.cardId==v.id then return {cardInfo=row,themeInfo=theme(d)} end
    end
  end)
  api.GetRogueTopScoreRecordReq=function()
    return {record=record(p,memory(p).record,shared)}
  end
  write("ActivateRogueTalentReq",function(d,q,_,alloc,now)
    local s=memory(d)
    local c=cfg("BaseRogueTalent",q.talendId)
    if not c or has(s.talents,c.id) then return nil,INVALID end
    for _,prev in ipairs(c.pre or {}) do if not has(s.talents,prev) then return nil,INVALID end end
    local ok,err=shared.wallet.apply(d,shared.rewards.append(c.cost),{},shared,alloc,now)
    if not ok then return nil,err end
    d.rogue=s
    add(s.talents,c.id)
    return {}
  end,nil,project)
  write("FetchRogueTrendTaskRewardReq",function(d,q,_,alloc,now)
    local s=memory(d)
    for _,v in ipairs(choices(d,s,now)) do
      if v.trendId==q.trendId and v.taskId==q.taskId and v.taskInfo.state==ProtoEnum.TASK_STATE.FINISHED then
        local goods,err=shared.rewards.apply(d,{},shared.rewards.append(cfg("BaseTask",v.taskId).reward),shared,alloc,now)
        if not goods then return nil,err end
        s.claimed=s.claimed or {}
        s.claimed[tostring(v.trendId)]=true
        d.rogue=s
        v.finished=true
        v.taskInfo.state=ProtoEnum.TASK_STATE.REWARD
        local drops=array()
        for i,item in ipairs(goods) do drops[i]={item=item,changeItem=array()} end
        return {trendInfo=v,rewards=drops}
      end
    end
    return nil,INVALID
  end)
  write("FetchRogueThemeLevelRewardReq",function(d,q,_,alloc,now)
    local s=memory(d)
    local id=q.rewardLevel==0 and s.level or q.rewardLevel
    if not id or id<=s.rewarded or id>s.level or d.actor.level<25 then return nil,INVALID end
    local list={}
    for i=s.rewarded+1,id do shared.rewards.append(cfg("BaseRogueLevel",50800001000+i).reward,list) end
    local rewards,err=shared.rewards.apply(d,{},list,shared,alloc,now)
    if not rewards then return nil,err end
    s.rewarded=id
    d.rogue=s
    return {rewards=rewards}
  end,nil,project)
  write("SweepRogueReq",function(d,q,_,alloc,now)
    local s=memory(d)
    if q.themeId~=THEME or not s.record or s.run then return nil,INVALID end
    local week=clock:start("week",now)
    if s.week~=week then s.sweeps=0;s.week=week end
    if s.sweeps>=cfg("BaseFixed",70011301).int_value then return nil,INVALID end
    local exp,talent=math.min(1240,s.high//10),math.min(3,s.high//1000)
    if not earn(d,exp,talent,shared,alloc,now) then return nil,INVALID end
    s.sweeps=s.sweeps+1
    return {gainTalent=talent,gainExp=exp}
  end,nil,project)

end
return Rogue
