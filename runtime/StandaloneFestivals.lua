-- Local exhibition of the D415 events. One active event per save. The
-- date strip uses local 21-day periods. A period change or a switch cannot
-- replenish a finite purchase, sign-in or first-clear reward.
local Festivals={}
local function cfg(t,id)
  if math.type(id)=="integer" and id>0 then return TableData.GetConfig(id,t,true) end
end
local function contains(a,id)
  for _,v in ipairs(a or {}) do if v==id then return true end end
end
local function listCopy(a)
  local result={}
  for i,v in ipairs(a or {}) do result[i]=v end
  return result
end
local function counts(map)
  local out={}
  for k,v in pairs(map or {}) do out[tonumber(k)]=v end
  return out
end

-- These seven routes in ActivityDungeonMgr.Enter load dedicated
-- exploration maps instead of ordinary event windows.
local maps={[5]=true,[9]=true,[13]=true,[17]=true,[23]=true,[27]=true,[35]=true}
local entries,byId
function Festivals.catalog()
  if entries then return entries,byId end
  local result,ids={},{}
  for _,row in pairs(TableData.GetTable("BaseActivity")) do
    if row.type==10119 and row.btn_pic then
      local c=cfg("BaseActivityStageConfig",tonumber(row.parameter))
      local id=c and c.show_id
      if id and id>=1 and id<=40 and c.icon and c.check_in_id and c.common_chapter_ids then
        local item={id=row.id,show=id,map=maps[id],art=row.btn_pic,name=row.name,config=c}
        result[#result+1],ids[row.id]=item,item
      end
    end
  end
  table.sort(result,function(a,b) return a.show<b.show end)
  entries,byId=result,ids
  return entries,byId
end

local function record(p,item)
  return p.festivals and p.festivals[tostring(item.id)] or {}
end
local function writable(p,item)
  p.festivals=p.festivals or {}
  local state=record(p,item)
  p.festivals[tostring(item.id)]=state
  return state
end
function Festivals.current(p)
  local all,ids=Festivals.catalog()
  return ids[p.festivalId] or ids[70060502] or all[1]
end
function Festivals.select(session,id)
  local _,ids=Festivals.catalog()
  if not ids[id] or not session or not session:isCurrent() then return end
  return session:transact(nil,{kind="festival",id=id},function(draft)
    draft.festivalId=id
    return {activityId=id}
  end)
end
local function signList(item)
  if item.signs then return item.signs end
  local list={}
  for _,v in pairs(TableData.GetTable("BaseActivityCheckIn")) do
    if v.type==item.config.check_in_id then list[v.day]=v.reward end
  end
  item.signs=list
  return list
end

local function tasks(p,item,state,start)
  local rows,counts={},{}
  local status=ProtoEnum.TASK_STATE
  for _,id in ipairs(state.stages or {}) do
    local stage=cfg("BaseStage",id)
    if stage then counts[stage.chapter_type]=(counts[stage.chapter_type] or 0)+1 end
  end
  counts[22]=state.materialRuns or 0
  for _,key in ipairs(item.config.task_group_id or {}) do
    local t=cfg("BaseTask",key)
    if t and t.task_parameter then
      local args=t.task_parameter
      local current=0
      if t.task_condition==264 and tonumber(args[2])==item.id then current=counts[tonumber(args[3])] or 0
      elseif t.task_condition==256 then current=counts[tonumber(args[2])] or 0
      elseif t.task_condition==211 and contains(state.stages,tonumber(args[2])) then current=1
      elseif t.task_condition==400 and tonumber(args[2])==item.config.token_id then current=state.spent or 0 end
      local target=tonumber(args[1]) or 1
      rows[#rows+1]={uin=p.actor.uin,uid=key,taskId=key,value=math.min(current,target),startStamp=start,
        state=contains(state.claims,key) and status.REWARD or current>=target and status.FINISHED or status.NORMAL}
    end
  end
  return rows
end
-- Determine eligibility from this event's own ordered chapter list. A
-- switch cannot leak another event's completion, story or purchase state.
local function chapterSpecs(value)
  -- D415 stores single elite and boss chapter specifications as strings.
  return type(value)=="string" and {value} or value or {}
end
local function nextStage(p,item,group)
  local done=record(p,item).stages
  for _,spec in ipairs(chapterSpecs(group)) do
    local key,pre=spec:match("^(%d+):(%d+)")
    local c=cfg("BaseChapter",tonumber(key))
    if c and (c.type==21 or contains(done,tonumber(pre))) then
      for _,id in ipairs(c.stages) do
        if not contains(done,id) then return cfg("BaseStage",id) end
      end
    end
  end
end

function Festivals.plot(p)
  local item=Festivals.current(p)
  local stage=item and nextStage(p,item,item.config.common_chapter_ids)
  if stage and stage.type==3 then return stage end
end

local function material(p,item,stage,clock,now)
  local state=record(p,item)
  for _,spec in ipairs(chapterSpecs(item.config.cream_chapter_ids)) do
    local chapter,pre,n=spec:match("^(%d+):(%d+):(%d+)")
    if tonumber(chapter)==stage.chapter_id and contains(state.stages,tonumber(pre))
        and contains(cfg("BaseChapter",stage.chapter_id).stages,stage.id)
        and (state.day~=clock:day(now) or (state.used or 0)<tonumber(n)) then return true end
  end
end

function Festivals.check(p,stage,shared,now)
  local item=Festivals.current(p)
  if not item then return nil,"FESTIVAL_INVALID" end
  local kind=stage.chapter_type
  if kind==22 and material(p,item,stage,shared.clock,now) then return stage end
  local target=nextStage(p,item,kind==21 and item.config.common_chapter_ids or item.config.boss_chapter_ids or {})
  if target and stage.id==target.id then return stage end
  return nil,"FESTIVAL_INVALID"
end

function Festivals.finish(p,stage,row,shared,allocate,now)
  if not row.win then return true end
  if not Festivals.check(p,stage,shared,now) then return nil,"FESTIVAL_INVALID" end
  local item=Festivals.current(p)
  local state=writable(p,item)
  local kind=stage.chapter_type
  local grants=shared.rewards.append(stage.first_reward)
  if kind==22 then
    -- Only the displayed resources are available in the frozen client.
    -- Use a fixed local payout per daily attempt, not a random server roll.
    grants={}
    for _,spec in ipairs(stage.reward_show or {}) do
      local id=tonumber(spec:match("^%d+:1:(%d+):%d+$"))
      if id==item.config.token_id or id==21000003 or id==21010001 then
        grants[#grants+1]={tupleType=1,itemId=id,count=id==item.config.token_id and 100 or 10000}
      end
    end
    local day=shared.clock:day(now)
    state.used=(state.day==day and state.used or 0)+1
    state.day=day
    state.materialRuns=(state.materialRuns or 0)+1
  end
  local items,err=shared.rewards.applyTeam(p,shared.rewards.append(stage.cost),grants,shared,allocate,now)
  if not items then return nil,err end
  if kind==22 and shared.passport then shared.passport.recordEvent(p,shared,now,kind) end
  state.stages=state.stages or shared.json.array()
  row.firstPass=not contains(state.stages,stage.id)
  if row.firstPass then state.stages[#state.stages+1]=stage.id end
  if kind==22 then row.itemDrops=items else row.FirstItemDrops=items end
  row.info={uin=p.actor.uin,stageId=stage.id,sceneType=kind,chapterId=stage.chapter_id,
    challengeCount=1,challengeStamp=now}
  row.currentChapter=stage.chapter_id
  row.refreshFestival=true
  return true
end

function Festivals.period(p,clock,now)
  local start=math.min(p.actor.createStamp,now)
  local days=clock:day(now)-clock:day(start)
  local first=clock:start("day",now)-(days%21)*86400
  return first,first+21*86400-1,days
end

local function stageRow(p,clock,now)
  local item=Festivals.current(p)
  if not item then return end
  local c=item.config
  local state=record(p,item)
  local first,finish,days=Festivals.period(p,clock,now)
  local out={baseInfo={activityId=item.id,startStamp=first,endStamp=finish},
    normalChapter={},creamChapter={},bossChapter={},taskList=tasks(p,item,state,first),finishStages=listCopy(state.stages),
    boughtItem=counts(state.bought),signDay=listCopy(state.signed),curDay=math.min(days+1,#signList(item)),
    creamCount=state.day==clock:day(now) and state.used or 0}
  for _,spec in ipairs(c.common_chapter_ids) do
    local id,offset=spec:match("^(%d+):(%d+)")
    if id then out.normalChapter[tonumber(id)]=math.min(first+tonumber(offset)*86400,now) end
  end
  for field,rows in pairs({creamChapter=c.cream_chapter_ids,bossChapter=c.boss_chapter_ids}) do
    for _,spec in ipairs(chapterSpecs(rows)) do
      local id,pre=spec:match("^(%d+):(%d+)")
      if id and contains(state.stages,tonumber(pre)) then out[field][tonumber(id)]=first end
    end
  end
  return out
end

local function drops(items,json)
  local result=json.array()
  for i,v in ipairs(items) do result[i]={item=v,changeItem=json.array()} end
  return result
end
local function scaled(shared,rows,n)
  local out=shared.rewards.append(rows)
  for _,v in ipairs(out) do v.count=v.count*n end
  return out
end
-- Mini-game requests carry sparse integer-keyed maps. Store only the last
-- ten records with string keys, and reconstruct numeric keys on the wire.
local function gameFor(p,q)
  local e=Festivals.current(p)
  if not e or e.id~=q.activityId or not contains(e.config.game_id,q.gameId) then return end
  local config=cfg("BaseActivityStageGame",q.gameId)
  if not config then return end
  local s=record(p,e)
  return config,s.games and s.games[tostring(q.gameId)] or {},e
end

local function gameToday(game,day)
  if game.day==day then return game end
  return {runs=0,daily=0}
end

local function gameState(row,config)
  local states=ProtoEnum.TASK_STATE
  if row.claimed then return states.REWARD end
  if row.runs>=(config.game_day_num or 2) or row.daily>=(config.game_day_score or 999999) then
    return states.FINISHED
  end
  return states.NORMAL
end

local function bindGames(r,p,write,json,shared)
  local clock=shared.clock
  r.ActivityGetMiniGameReq=function(q,ctx)
    local config,game=gameFor(p,q)
    if not config then return nil,"FESTIVAL_INVALID" end
    local today=gameToday(game,clock:day(ctx.now))
    local records={}
    for i,row in ipairs(game.records or {}) do
      records[i]={point=row.point,stamp=row.stamp,counts=counts(row.counts)}
    end
    return {gameId=config.id,taskList={},records=records,extraCount={},miniHighScore=game.high or 0,
      miniDailyNum=today.runs,miniDailyStat=gameState(today,config),miniDailyScore=today.daily,miniScore=game.total or 0}
  end
  r.ActivityGetGameTopRankReq=function(q)
    local _,g=gameFor(p,q)
    if not g then return nil,"FESTIVAL_INVALID" end
    return {rank=0,score=g.high or 0,rankList={}}
  end
  write("ActivityPlayMiniGameReq",function(d,q,_,_,now)
    local config,g,item=gameFor(d,q)
    if not config then return nil,"FESTIVAL_INVALID" end
    local day=clock:day(now)
    local today=gameToday(g,day)
    local s=writable(d,item)
    s.games=s.games or {}
    s.games[tostring(config.id)]=g
    if g.day~=day then g.claimed=nil end
    g.high=math.max(g.high or 0,q.point)
    g.total=math.min(2147483647,(g.total or 0)+q.point)
    g.day,g.runs,g.daily=day,today.runs+1,math.min(2147483647,today.daily+q.point)
    if shared.passport then shared.passport.recordEvent(d,shared,now,nil,config.id) end
    g.records=g.records or json.array()
    table.insert(g.records,1,{stamp=now,point=q.point,counts=q.counts})
    if #g.records>10 then table.remove(g.records) end
    return {}
  end)
  local submit=r.ActivityPlayMiniGameReq
  r.ActivityPlayMiniGameReq=function(q,ctx)
    local row=q.records
    if type(row)~="table" or math.type(row.point)~="integer" or row.point<0 or row.point>2147483647
        or type(row.counts or {})~="table" then return nil,"FESTIVAL_INVALID" end
    local data,n={},0
    for k,v in pairs(row.counts or {}) do
      n=n+1
      local id=tonumber(k)
      if n>256 or math.type(id)~="integer" or math.type(v)~="integer" or math.abs(id)>2147483647
          or math.abs(v)>2147483647 then return nil,"FESTIVAL_INVALID" end
      data[tostring(id)]=v
    end
    return submit({activityId=q.activityId,gameId=q.gameId,point=row.point,counts=data},ctx)
  end
  write("ActivityRewardMiniGameReq",function(d,q,_,allocate,now)
    local config,g=gameFor(d,q)
    if not config or gameState(gameToday(g,clock:day(now)),config)~=ProtoEnum.TASK_STATE.FINISHED then
      return nil,"FESTIVAL_INVALID"
    end
    local grant=shared.rewards.append(config.game_day_reward)
    local items,err=shared.rewards.apply(d,{},grant,shared,allocate,now)
    if not items then return nil,err end
    g.claimed=true
    return {gameId=config.id,miniDailyStat=ProtoEnum.TASK_STATE.REWARD,rewards=drops(items,json),extraCount={}}
  end)
end

function Festivals.bind(r,p,write,json,shared)
  -- D415 reports opening event pages for analytics. No upload in offline play.
  r.ReportOperateRecordReq=r.ReportOperateRecordReq or function() return {} end
  local all,schedule=r.GetActivityAllReq,r.GetFeatureScheduleReq
  r.GetActivityAllReq=function(q,ctx)
    local base=all(q,ctx)
    local out={}
    for k,v in pairs(base) do out[k]=v end
    out.stageAct={stageRow(p,shared.clock,ctx.now)}
    return out
  end
  r.GetFeatureScheduleReq=function(q,ctx)
    local out=schedule(q,ctx)
    -- The original renderer only evaluates most lock labels and counters
    -- for present submessages. Empty rows let the real feature gates run.
    out.dailyTask=out.dailyTask or {}
    out.buffStage=out.buffStage or {}
    out.manorScene=out.manorScene or {}
    out.manor=out.manor or {manorInfo={},featureSchedules={},allEvents={}}
    out.rogueWeekTask=out.rogueWeekTask or {}
    out.sealBigHookInfo=out.sealBigHookInfo or {}
    out.stageActInfo={stageAct={stageRow(p,shared.clock,ctx.now)}}
    if p.actor.level>=12 and r.GetGuildWarAllInfoReq then
      local guild=r.GetGuildWarAllInfoReq({},ctx)
      if guild and guild.schedule and guild.schedule.seasonId and guild.schedule.seasonId>0 then
        local rank=r.GetGuildWarRankReq({},ctx)
        out.guildWar={schedule=guild.schedule,rank=rank.rank,rankRatio=rank.rankRatio,fightCount=0}
      end
    end
    return out
  end
  bindGames(r,p,write,json,shared)
  write("ActivityStageSignInReq",function(d,q,_,allocate,now)
    local item=Festivals.current(d)
    local day=q.signDay
    if not item or q.activityId~=item.id or math.type(day)~="integer" then return nil,"FESTIVAL_INVALID" end
    local row=stageRow(d,shared.clock,now)
    local signs=signList(item)
    local grants,add={},{}
    for i=1,row.curDay do
      if (day==0 or i==day) and signs[i] and not contains(row.signDay,i) then
        shared.rewards.append(signs[i],grants)
        add[#add+1]=i
      end
    end
    if #add==0 then return nil,"FESTIVAL_INVALID" end
    local items,err=shared.rewards.apply(d,{},grants,shared,allocate,now)
    if not items then return nil,err end
    local s=writable(d,item)
    s.signed=s.signed or json.array()
    for _,i in ipairs(add) do s.signed[#s.signed+1]=i end
    return {activityId=item.id,signDay=listCopy(s.signed),curDay=row.curDay,rewards=drops(items,json)}
  end)
  write("ActivityStageTaskRewardReq",function(d,q,_,allocate,now)
    local item=Festivals.current(d)
    if not item or item.id~=q.activityId then return nil,"FESTIVAL_INVALID" end
    local grants,change={},json.array()
    local s=writable(d,item)
    s.claims=s.claims or json.array()
    for _,task in ipairs(stageRow(d,shared.clock,now).taskList) do
      if task.state==ProtoEnum.TASK_STATE.FINISHED and (q.taskUid==0 or q.taskUid==task.uid) then
        shared.rewards.append(cfg("BaseTask",task.taskId).reward,grants)
        task.state=ProtoEnum.TASK_STATE.REWARD
        s.claims[#s.claims+1]=task.taskId
        change[#change+1]=task
      end
    end
    if #change==0 then return nil,"FESTIVAL_INVALID" end
    local items,err=shared.rewards.apply(d,{},grants,shared,allocate,now)
    if not items then return nil,err end
    return {rewards=drops(items,json),changeTask=change}
  end)
  write("ActivityStageShopBuyReq",function(d,q,_,allocate,now)
    local item=Festivals.current(d)
    local grid=cfg("BaseActivityShopGrid",q.gridId)
    local n=q.buyCount
    if not item or not grid or grid.activity_shop_id~=item.config.shop_id or math.type(n)~="integer"
        or n<1 or n>999 or not grid.sell_price or #grid.sell_price==0 then return nil,"FESTIVAL_INVALID" end
    local s=writable(d,item)
    s.bought=s.bought or {}
    local key=tostring(q.gridId)
    local total=(s.bought[key] or 0)+n
    if (grid.sell_limit_time or 0)>0 and total>grid.sell_limit_time then return nil,"FESTIVAL_INVALID" end
    local items,err=shared.rewards.apply(d,scaled(shared,grid.sell_price,n),scaled(shared,grid.item,n),shared,allocate,now)
    if not items then return nil,err end
    for _,cost in ipairs(scaled(shared,grid.sell_price,n)) do
      if cost.itemId==item.config.token_id then s.spent=(s.spent or 0)+cost.count end
    end
    s.bought[key]=total
    return {bought=s.bought,rewards=drops(items,json)}
  end,nil,function(row) return {boughtItem=counts(row.bought),rewards=row.rewards} end)
end
return Festivals
