-- D415: independent permanent progress and weekly challenge runs. SceneInfo,
-- chapter rows and task rows are projections. Only writes advance the save.
local Towers={}
local NORMAL,LIMIT=2,10
local LOCKED="TOWER_LOCKED"
local FIRST,COUNT=50000201,200
-- Offline schedule. The client specifies stage unlock offsets but no season
-- calendar. Use the shared clock, including its timezone and rollback rules.
local rotation={first=70060801,count=25,weeks=1}

local function integer(x,min,max)
  return math.type(x)=="integer" and x>=min and (not max or x<=max)
end
local function config(name,id)
  if integer(id,1) then return TableData.GetConfig(id,name,true) end
end
function Towers.supports(kind) return kind==NORMAL or kind==LIMIT end

-- Old progress slots already completed all 200 battles. Preserve those
-- clears and the separate chapter reward cursor without paying firsts again.
local function legacy(p)
  for _,s in ipairs(p.scenes) do
    if s.sceneType==NORMAL and s.totalPassed==COUNT and s.currentChapter==50000240
        and s.currentStage==0 then return s end
  end
end
function Towers.passed(p)
  return p.towers and p.towers.count or legacy(p) and COUNT or 0
end
function Towers.stageId(n)
  if not integer(n,1,COUNT) then return 0 end
  return 50120101+(n-1)//5*100+(n-1)%5
end
local function rewarded(p)
  if p.towers then return p.towers.rewarded end
  local old=legacy(p)
  return old and old.rewardedChapter or 0
end
local function ensure(p)
  if not p.towers then
    p.towers={schema=1,count=Towers.passed(p),rewarded=rewarded(p),stamps={},history={}}
  end
  return p.towers
end

local function period(shared,now,p)
  local clock=shared.clock
  local week=clock:key("week",now)
  local key=week//rotation.weeks
  local start=clock:start("week",now)-week%rotation.weeks*604800
  local automatic=rotation.first+key%rotation.count
  local pick=p.towers and p.towers.pick or 0
  local activity=config("BaseActivity",pick==0 and automatic or pick)
  local chapterId,ids=nil,{}
  for value in activity.parameter:gmatch("%d+") do
    if chapterId then ids[#ids+1]=tonumber(value) else chapterId=tonumber(value) end
  end
  return {key=key,automatic=automatic,variant=activity.id~=automatic and tostring(activity.id) or nil,
    start=start,stop=start+rotation.weeks*604800,id=activity.id,
    chapter=config("BaseChapter",chapterId),tasks=ids}
end
local function active(p,event)
  local run=p.towers and p.towers.run
  if event.variant then
    local variants=p.towers and p.towers.variants
    run=variants and variants[event.variant]
  end
  if run and run.key==event.key then return run end
end
local function enter(p,event)
  local run=active(p,event)
  if run then return run end
  local state=ensure(p)
  run={key=event.key,passed=0,best=0,resets=0,claimed={},left={},right={},stamps={}}
  if event.variant then
    state.variants=state.variants or {}
    state.variants[event.variant]=run
    return run
  end
  local old=state.run
  if old then
    state.history[tostring(old.key)]={best=old.best,resets=old.resets,claimed=old.claimed}
  end
  state.run=run
  return run
end
local function allowed(p,chapter)
  for condition in chapter.open_condition:gmatch("[^|]+") do
    local kind,n=condition:match("^(%d+):(%d+)$")
    n=tonumber(n)
    if kind=="70020100" then
      if p.actor.level<n then return false end
    elseif kind=="70020200" then
      if Towers.stageId(Towers.passed(p))<n then return false end
    else return false end
  end
  return true
end
-- Keep the automatic run in its legacy location. Pinning this week's
-- automatic selection must not create a second set of claims.
function Towers.rotationView(p,shared,now)
  local event=period(shared,math.max(now,p.clock and p.clock.seen or 0),p)
  local rows={}
  for i=1,rotation.count do
    local id=rotation.first+i-1
    local run=active(p,{key=event.key,variant=id~=event.automatic and tostring(id) or nil})
    rows[i]={id=id,name=("第 %02d 期"):format(i),passed=run and run.passed or 0}
  end
  return {rows=rows,current=event.id,automatic=event.automatic,selected=p.towers and p.towers.pick or 0,
    locked=not allowed(p,event.chapter) and "通关无底裂隙第 25 关后开放" or nil,
    info="每期 10 层。本周各期独立保存挑战、队伍血量与领奖进度。"}
end

function Towers.choose(p,id)
  if id~=0 and not integer(id,rotation.first,rotation.first+rotation.count-1) then return nil,LOCKED end
  ensure(p).pick=id
  return {activityId=id}
end

local function cursor(p)
  local n=Towers.passed(p)
  local c=config("BaseChapter",FIRST+math.min(n,COUNT-1)//5)
  if n==COUNT or n>0 and n%5==0 and not allowed(p,c) then
    return config("BaseChapter",FIRST+n//5-1),0
  end
  return c,c.stages[n%5+1]
end
local function validTime(p,now)
  return not p.clock or now>=p.clock.seen
end
function Towers.current(p,req,now,shared)
  local s=config("BaseStage",req.stageId)
  if not s or s.chapter_type~=req.sceneType or s.type~=1 or req.quickBattle
      or not validTime(p,now) then return nil,LOCKED end
  if req.sceneType==NORMAL and not req.simulate then
    local c,id=cursor(p)
    if s.id==id and s.chapter_id==c.id and allowed(p,c) then return s end
  elseif req.sceneType==LIMIT then
    local event=period(shared,now,p)
    local run=active(p,event)
    local c=event.chapter
    if s.chapter_id==c.id and allowed(p,c) and now>=event.start+(s.unlock_time or 0)
        and c.stages[1+(run and run.passed or 0)]==s.id then return s end
  end
  return nil,LOCKED
end

local function entry(p,c,id,stamp)
  return {uin=p.actor.uin,stageId=id,sceneType=c.type,chapterId=c.id,
    challengeCount=1,challengeStamp=stamp or 0}
end
local function chapterInfo(p,c,json,run)
  local normal=c.type==NORMAL
  local n=normal and Towers.passed(p)-(c.id-FIRST)*5 or run and run.passed or 0
  local info={chapterId=c.id,stages=json.array(),stageOpenProgress=0}
  local stamps=normal and p.towers and p.towers.stamps or run and run.stamps or {}
  for i,id in ipairs(c.stages) do
    if i<=n then info.stages[i]=entry(p,c,id,stamps[tostring(id)]) end
    if i<=n or i==n+1 and allowed(p,c) then info.stageOpenProgress=id end
  end
  return info
end
local function scene(p,json,event,now)
  local c,id,run,n,last
  if event then
    run=active(p,event)
    c,n,last=event.chapter,run and run.passed or 0,0
    id=c.stages[n+1] or 0
  else
    c,id=cursor(p)
    n,last=Towers.passed(p),rewarded(p)
  end
  local open=allowed(p,c)
  local available=open and id>0 and (not event or now>=event.start+(config("BaseStage",id).unlock_time or 0))
  return {sceneType=c.type,currentChapter=c.id,currentStage=id,currentStageOpen=available,
    rewardedChapter=last,unlocked=open,inOpenTime=true,totalPassed=n,curChapterInfo=chapterInfo(p,c,json,run),
    sceneOpenStamp=event and event.start,sceneCloseStamp=event and event.stop}
end
local function limitInfo(p,event,json)
  local run=active(p,event)
  local out={activityId=event.id,startStamp=event.start,endStamp=event.stop,
    passStages=json.array(),tasks=json.array()}
  for i=1,run and run.passed or 0 do out.passStages[i]=event.chapter.stages[i] end
  for i,id in ipairs(event.tasks) do
    local done=run and i<=run.best
    out.tasks[i]={uin=p.actor.uin,uid=event.start*100+i+(event.variant and (event.id-rotation.first+1)*100 or 0),taskId=id,startStamp=event.start,
      value=done and 1 or 0,state=done and (run.claimed[tostring(i)] and 2 or 1) or 0}
  end
  return out
end

function Towers.win(p,stage,result,allocate,now,shared)
  local req={stageId=stage.id,sceneType=stage.chapter_type}
  stage=Towers.current(p,req,now,shared)
  if not stage then return nil,LOCKED end
  local c=config("BaseChapter",stage.chapter_id)
  if c.type==NORMAL then
    local first=shared.rewards.append(stage.first_reward)
    local ok,err=shared.rewards.applyTeam(p,{},first,shared,allocate,now)
    if not ok then return nil,err end
    result.FirstItemDrops=shared.json.array()
    for _,v in ipairs(first) do
      if v.itemId~=21000005 then table.insert(result.FirstItemDrops,v) end
    end
    result.firstPass=true
    local state=ensure(p)
    state.stamps[tostring(stage.id)]=now
    state.count=state.count+1
    result.currentChapter=cursor(p).id
  else
    local run=enter(p,period(shared,now,p))
    run.passed=run.passed+1
    run.stamps[tostring(stage.id)]=now
    run.best=math.max(run.best,run.passed)
    run.right={}
  end
  result.info=entry(p,c,stage.id,now)
  return true
end

-- AdventureData indexes cleared rows by ID, while RefreshTowerInfo tests
-- their values. If the next permanent chapter is level-locked, the UI cannot
-- find the just-completed prerequisite by walking previous chapters either.
local installedChapter
local function installChapterView()
  local mgr=TimeLimitedTowerMgr
  if not mgr or not mgr.GetChapterConfig or mgr.GetChapterConfig==installedChapter then return end
  local original=mgr.GetChapterConfig
  installedChapter=function()
    local c=original()
    local info=AdventureData and AdventureData.GetSceneData(NORMAL)
    if c and c.open_condition=="70020200:50120505" and info and info.currentChapter==50000205
        and info.currentStage==0 and info.curChapterInfo and info.curChapterInfo.stages[50120505] then
      local copy={}
      for k,v in pairs(c) do copy[k]=v end
      copy.open_condition=nil
      return copy
    end
    return c
  end
  mgr.GetChapterConfig=installedChapter
end

local function bindRead(r,p,json,shared)
  local scenes,chapters,stages=r.GetSceneInfoReq,r.GetChapterStageReq,r.GetOpenStagesReq
  r.GetSceneInfoReq=function(req,ctx)
    local out=scenes(req,ctx)
    local wanted={}
    for _,kind in ipairs(req.sceneTypes or {}) do wanted[kind]=true end
    -- ActorMgr requests MAIN_LINE only. TowerListWindow reads cached info
    -- immediately on first open, before making any request of its own.
    if wanted[1] then wanted[NORMAL]=true end
    for _,kind in ipairs({NORMAL,LIMIT}) do
      if wanted[kind] then
        local index=#out.sceneInfos+1
        for i,s in ipairs(out.sceneInfos) do if s.sceneType==kind then index=i break end end
        local now=kind==LIMIT and (ctx and ctx.now or shared.clock:now()) or nil
        out.sceneInfos[index]=scene(p,json,now and period(shared,now,p),now)
      end
    end
    return out
  end
  r.GetChapterStageReq=function(req,ctx)
    local rest,list,seen={},{},{}
    for _,id in ipairs(req.chapterIds or {}) do
      local c=config("BaseChapter",id)
      if c and c.type==NORMAL then
        if not seen[id] and id<=cursor(p).id then list[#list+1]=chapterInfo(p,c,json) end
        seen[id]=true
      else rest[#rest+1]=id end
    end
    local out=chapters({chapterIds=rest},ctx)
    for _,v in ipairs(list) do table.insert(out.sceneChapters,v) end
    return out
  end
  r.GetOpenStagesReq=function(req,ctx)
    local out=stages(req,ctx)
    local c,id=cursor(p)
    for _,sid in ipairs(req.stageIds or {}) do
      local s=config("BaseStage",sid)
      if s and s.chapter_type==NORMAL and (sid<=Towers.stageId(Towers.passed(p))
          or sid==id and allowed(p,c)) then table.insert(out.openStageIds,sid) end
    end
    return out
  end
  r.GetLimitChallengeInfoReq=function(_,ctx)
    local now=ctx and ctx.now or shared.clock:now()
    installChapterView()
    return limitInfo(p,period(shared,math.max(now,p.clock and p.clock.seen or 0),p),json)
  end
end
local function bindClaims(r,write,json,shared)
  local claim=r.FetchSceneChapterRewardReq
  write("FetchSceneChapterRewardReq",function(p,req,_,allocate,now)
    local c=config("BaseChapter",req.chapterId)
    local last=rewarded(p)
    if not c or c.type~=NORMAL or c.pre~=last or not validTime(p,now)
        or c.chapter_reward_stage>Towers.stageId(Towers.passed(p)) then return nil,LOCKED end
    local goods,err=shared.rewards.apply(p,{},shared.rewards.append(c.chapter_reward),shared,allocate,now)
    if not goods then return nil,err end
    ensure(p).rewarded=c.id
    return {sceneType=NORMAL,rewardedChapter=c.id,rewards=goods}
  end)
  local tower=r.FetchSceneChapterRewardReq
  r.FetchSceneChapterRewardReq=function(req,ctx)
    if req.sceneType==NORMAL then return tower(req,ctx) end
    return claim(req,ctx)
  end
  write("RewardLimitChallengeTaskReq",function(p,req,_,allocate,now)
    local event=period(shared,now,p)
    local run=active(p,event)
    if not run or not validTime(p,now) or not allowed(p,event.chapter) then return nil,LOCKED end
    for i,task in ipairs(limitInfo(p,event,json).tasks) do
      if task.uid==req.taskUin and task.state==1 then
        local base=config("BaseTask",task.taskId)
        if base.task_condition~=211 or base.task_parameter[2]~=event.chapter.stages[i] then return nil,LOCKED end
        local goods,err=shared.rewards.apply(p,{},shared.rewards.append(base.reward),shared,allocate,now)
        if not goods then return nil,err end
        run.claimed[tostring(i)],task.state=true,2
        for j,item in ipairs(goods) do goods[j]={item=item,changeItem=json.array(),isNew=false} end
        return {rewards=goods,task=task}
      end
    end
    return nil,LOCKED
  end)
  write("ResetLimitChallengeReq",function(p,_,session,_,now)
    local event=period(shared,now,p)
    local run=active(p,event)
    if not validTime(p,now) or not run or not allowed(p,event.chapter)
        or run.passed==0 and not next(run.left) then return nil,LOCKED end
    run.passed,run.left,run.right,run.stamps,run.formation=0,{},{},{},nil
    run.resets=run.resets+1
    return {activityId=event.id,passStages=json.array()}
  end)
end
-- Only LIMIT uses a private prepare store. Pass a scratch profile through
-- the ordinary ownership, map, slot, leader and burst-order checks.
local function formation(p,req,session,now,shared,json)
  local stage=session and session.prepareStage
  local s=Towers.current(p,{sceneType=LIMIT,stageId=stage},now,shared)
  local event=period(shared,now,p)
  local run=active(p,event)
  if not s or req.prepareStoreSceneType~=LIMIT or session.prepareMap~=s.map_id
      or session.towerPeriod~=event.key or session.towerResets~=(run and run.resets or 0)
      or req.stageId and req.stageId~=stage then return nil,LOCKED end
  local input,form={},{actor=p.actor,cards=p.cards}
  for k,v in pairs(req) do input[k]=v end
  input.prepareStoreSceneType=ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON
  local ok,reason=shared.teams.formation(form,input,session,json)
  if not ok then return nil,reason end
  for uid in pairs(form.commonFormation.cardUid2Pos) do
    if run and run.left[uid] and run.left[uid].hp==0 then return nil,"INVALID_FORMATION" end
  end
  return form.commonFormation
end

function Towers.start(p,req,session,allocate,now,shared,json)
  local stage,err=Towers.current(p,req,now,shared)
  if not stage or req.sceneType~=LIMIT or session.guildPrepare then return nil,err or LOCKED end
  local saved,reason=formation(p,req,session,now,shared,json)
  if not saved then return nil,reason end
  local event=period(shared,now,p)
  local simulate=req.simulate==true
  local init,failure=shared.battle.initialize(p,p.cards,saved,stage,LIMIT,simulate,allocate,shared,json)
  if not init then return nil,failure end
  init.actorLeft.burstId=1001
  local run=active(p,event)
  if not simulate then
    run=enter(p,event)
    run.formation=saved
  end
  if run then
    for _,unit in ipairs(init.actorLeft.unitList) do
      local old=run.left[tostring(unit.uid)]
      if old then unit.hp,unit.maxHp=old.hp,old.maxHp end
    end
    for _,state in pairs(run.right) do
      table.insert(init.actorRight.unitList,{id=state.id,pos=state.position,hp=state.hp,maxHp=state.maxHp})
    end
  end
  return {init=init,stamp=now,period=event.key,resets=run and run.resets or 0}
end

-- The shared resolver has already verified scene, sequence, roster, outcome
-- and frame count. Read live HP here, never the request's teamState tables.
function Towers.finish(p,battle,result,won,abort,now,shared)
  local event=period(shared,now,p)
  local run=active(p,event)
  local init=battle.init
  if not run or init.simulate or battle.period~=event.key or battle.resets~=run.resets
      or not Towers.current(p,init,now,shared) then return nil,LOCKED end
  if abort then return true end
  -- D415 instantiates the configured monster group, applying saved HP by
  -- (position,id). Previously defeated enemies are absent even from GetAllUnit.
  local group=config("BaseMonsterGroup",init.actorRight.monsterGroupId)
  local expected,left,right={},{},{}
  for i,pos in ipairs(group.monster_site) do
    local old=run.right[tostring(pos)]
    local id=group.monster_list[i]
    if old and old.id~=id then return nil,LOCKED end
    if old and old.hp==0 then right[tostring(pos)]=old
    else expected[pos]=id end
  end
  local roster={}
  local expanded=shared.battle.expand(init)
  for i,member in ipairs(expanded.actorLeft.unitList) do
    roster[member.uid]=init.actorLeft.unitList[i]
  end
  for _,v in ipairs(BattleScene.GetAllUnit()) do
    if v.summonId==nil and not v.isBuilding then
      local own=v.camp==BATTLE_CAMP_FLAG.LEFT
      if own or v.camp==BATTLE_CAMP_FLAG.RIGHT then
        local member=roster[v.uid]
        if own then
          if not member then return nil,LOCKED end
        else
          if not expected[v.positionIndex] or expected[v.positionIndex]~=v.originId then return nil,LOCKED end
          expected[v.positionIndex]=nil
        end
        local hp,max=math.tointeger(v:GetHp()),math.tointeger(v:GetAttr(ATTR_ENUM.max_hp))
        if not hp or not integer(max,1) then return nil,LOCKED end
        local row={uid=own and member.uid or v.uid,id=v.originId,position=own and member.pos or v.positionIndex,
          hp=math.max(0,math.min(hp,max)),maxHp=max}
        if own then
          -- BattleControl sets every deployed card to zero on a real defeat.
          if not won then row.hp=0 end
          left[tostring(row.uid)]=row
        else
          right[tostring(row.position)]=row
        end
      end
    end
  end
  if next(expected) then return nil,LOCKED end
  for key,row in pairs(left) do run.left[key]=row end
  run.right=won and {} or right
  return true
end

local function bindFormation(r,p,write,json,shared)
  local get,save,exit=r.GetStagePrepareInfoReq,r.SaveStagePrepareInfoReq,r.ExitStagePrepareReq
  r.GetStagePrepareInfoReq=function(req,ctx)
    if req.sceneType~=LIMIT then return get(req,ctx) end
    local s=Towers.current(p,req,ctx.now,shared)
    if not s or not ctx.session or req.prepareStoreSceneType~=LIMIT then return nil,LOCKED end
    local event=period(shared,ctx.now,p)
    local run=active(p,event)
    ctx.session.prepareStage,ctx.session.prepareMap=s.id,s.map_id
    ctx.session.towerPeriod,ctx.session.towerResets=event.key,run and run.resets or 0
    local out={teamState1={uin=p.actor.uin,cardStates={}},teamState2={uin=0,cardStates={}}}
    if not run then return out end
    for _,v in pairs(run.left) do table.insert(out.teamState1.cardStates,v) end
    for _,v in pairs(run.right) do table.insert(out.teamState2.cardStates,v) end
    local saved=run.formation
    if saved then
      local info={uin=p.actor.uin,sceneType=LIMIT,stageId=s.id,cardUid2Pos={},buildUid2Pos={},
        leaderCardId=0,burstOrderSetting={}}
      for uid,pos in pairs(saved.cardUid2Pos) do
        if not run.left[uid] or run.left[uid].hp>0 then info.cardUid2Pos[tonumber(uid)]=pos end
      end
      for _,card in ipairs(p.cards) do
        if info.cardUid2Pos[card.cardUid] and card.cardId==saved.leaderCardId then info.leaderCardId=card.cardId end
      end
      for _,group in ipairs(saved.burstOrderSetting) do
        local cards={}
        for _,uid in ipairs(group.cardList) do
          if info.cardUid2Pos[uid] then table.insert(cards,uid) end
        end
        if #cards>0 then table.insert(info.burstOrderSetting,{job=group.job,cardList=cards}) end
      end
      if next(info.cardUid2Pos) then out.info=info end
    end
    return out
  end
  write("SaveStagePrepareInfoReq",function(draft,req,session,_,now)
    local saved,err=formation(draft,req,session,now,shared,json)
    if not saved then return nil,err end
    enter(draft,period(shared,now,draft)).formation=saved
    return {}
  end)
  local store=r.SaveStagePrepareInfoReq
  r.SaveStagePrepareInfoReq=function(req,ctx)
    if req.prepareStoreSceneType==LIMIT then return store(req,ctx) end
    return save(req,ctx)
  end
  r.ExitStagePrepareReq=function(req,ctx)
    if req.sceneType~=LIMIT then return exit(req,ctx) end
    ctx.session.prepareStage,ctx.session.prepareMap=nil,nil
    ctx.session.towerPeriod,ctx.session.towerResets=nil,nil
    return {}
  end
end

local function validScores(row,json)
  if not json.isObject(row) or not integer(row.best,0,10) or not integer(row.resets,0)
      or not json.isObject(row.claimed) then return false end
  for key,flag in pairs(row.claimed) do
    local i=tonumber(key)
    if flag~=true or not integer(i,1,row.best) or tostring(i)~=key then return false end
  end
  return true
end
local function validTeam(rows,left,owned,json)
  if not json.isObject(rows) then return false end
  for key,v in pairs(rows) do
    if not json.isObject(v) or not integer(v.uid,1) or not integer(v.position,1)
        or not integer(v.id,1) or not integer(v.maxHp,1) or not integer(v.hp,0,v.maxHp)
        or key~=tostring(left and v.uid or v.position) or left and owned[key]~=v.id then return false end
  end
  return true
end
local function validRun(p,s,json,run,index)
  if not validScores(run,json) or not integer(run.key,0) or not integer(run.passed,0,run.best)
      or not json.isObject(run.stamps) or s.count<25 then return false end
  local first=51170101+(index or run.key%rotation.count)*100
  for key,stamp in pairs(run.stamps) do
    local id=tonumber(key)
    if not integer(id,first,first+run.passed-1) or tostring(id)~=key or not integer(stamp,1) then return false end
  end
  local owned={}
  for _,card in ipairs(p.cards or {}) do owned[tostring(card.cardUid)]=card.cardId end
  if not validTeam(run.left,true,owned,json) or not validTeam(run.right,false,owned,json) then return false end
  local form=run.formation
  if form==nil then return true end
  if not json.isObject(form) or not json.isObject(form.cardUid2Pos) or not json.isArray(form.burstOrderSetting)
      or not integer(form.leaderCardId,0) then return false end
  local seen={}
  for key,pos in pairs(form.cardUid2Pos) do
    if not owned[key] or not integer(pos,1) or seen[pos] then return false end
    seen[pos]=true
  end
  for _,group in ipairs(form.burstOrderSetting) do
    if not json.isObject(group) or not integer(group.job,1) or not json.isArray(group.cardList) then return false end
    for _,uid in ipairs(group.cardList) do
      if not integer(uid,1) or not form.cardUid2Pos[tostring(uid)] then return false end
    end
  end
  return next(seen)~=nil
end

function Towers.valid(p,json)
  local s=p.towers
  if s==nil then return true end
  if not json.isObject(s) or s.schema~=1 or not integer(s.count,0,COUNT)
      or not json.isObject(s.history) or not json.isObject(s.stamps)
      or s.rewarded~=0 and not integer(s.rewarded,FIRST,FIRST+s.count//5-1) then return false end
  for key,stamp in pairs(s.stamps) do
    local id=tonumber(key)
    if not integer(id,50120101,Towers.stageId(s.count)) or tostring(id)~=key
        or not integer(id%100,1,5) or not integer(stamp,1) then return false end
  end
  if s.pick~=nil and s.pick~=0 and not integer(s.pick,rotation.first,rotation.first+rotation.count-1) then
    return false
  end
  if s.variants~=nil then
    if not json.isObject(s.variants) then return false end
    for key,run in pairs(s.variants) do
      local id=tonumber(key)
      if not integer(id,rotation.first,rotation.first+rotation.count-1) or tostring(id)~=key
          or not validRun(p,s,json,run,id-rotation.first) or run.key%rotation.count==id-rotation.first then
        return false
      end
    end
  end
  if s.run==nil then return not next(s.history) end
  if not validRun(p,s,json,s.run) then return false end
  for key,row in pairs(s.history) do
    if not integer(tonumber(key),0,s.run.key-1) or tostring(tonumber(key))~=key
        or not validScores(row,json) then return false end
  end
  return true
end
function Towers.bind(r,p,write,json,shared)
  bindFormation(r,p,write,json,shared)
  bindRead(r,p,json,shared)
  bindClaims(r,write,json,shared)
end
return Towers
