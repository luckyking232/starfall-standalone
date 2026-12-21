-- Offline RaidBoss, WorldBoss, Arena and friendly duels. Only D415 combat
-- objects can finish a match. No server-provided outcome is inferred at 1503.
local Encounters = {}
local rules = {
  epoch=1780884000, opponents=300, uidBase=92000000, page=10, reports=10,
  raidAttempts=3, quickCoins=1000, worldAwards=3, arenaWeeks=4,
  arenaLevel=50300101, arenaLimit=50, maxDamage=2147483647, raidScore=300, worldScore=140,
  targets={82,91,98}, npcLevel=80, offlineWorldRewardPhases=6,
  features={[7]=10307,[34]=13001,[5]=10303,[81]=10136}
}
Encounters.rules=rules
local INVALID="ENCOUNTER_INVALID"
local function int(n,lo,hi)
  return math.type(n)=="integer" and n>=(lo or 0) and (not hi or n<=hi)
end
local function get(name,id)
  return TableData.GetConfig(id,name,true)
end
local function fixed(id) return get("BaseFixed",id).int_value end
local function copy(t)
  local out={}
  for k,v in pairs(t) do out[k]=v end
  return out
end
local function contains(rows,v)
  for _,x in ipairs(rows or {}) do if v==x then return true end end
  return false
end
local function numbers(t)
  local out={}
  for k,v in pairs(t or {}) do out[tonumber(k)]=v end
  return out
end
local function enabled(p,scene)
  return rules.features[scene] and p.actor.level>=get("BaseFeature",rules.features[scene]).level
end
local function pvp(scene) return scene==5 or scene==81 end
local function npcIndex(id)
  return int(id,rules.uidBase+1,rules.uidBase+rules.opponents) and id-rules.uidBase
end
local function strength(i) return 1+(rules.opponents-i)*(rules.npcLevel-1)//rules.opponents end
local function levelConfig() return get("BaseArenaLevel",rules.arenaLevel) end

function Encounters.mirror(p,id)
  local i=npcIndex(id)
  if not i then return end
  local level=strength(i)
  local row=levelConfig()
  local face=get("BaseCard",row.card_list[1+(i-1)%#row.card_list]).fashion_id
  return {uin=id,name=("NPC·%03d"):format(i),level=level,faceId=face,actorHead={fashionId=face},
    fightScore=level*1000,guildName="本地模拟",cardCount=#row.card_list,randNameId=0,isOnline=false}
end

local function npcScore(i,raid)
  local n=rules.opponents+1-i
  return n*n*(raid and rules.raidScore or rules.worldScore)
end
local function rankOf(score,raid)
  if score==0 then return 0,0 end
  local rank=1
  while rank<=rules.opponents and npcScore(rank,raid)>=score do rank=rank+1 end
  return rank,rank<=50 and 0 or (rank*10000+rules.opponents)//(rules.opponents+1)
end
local function awardRow(name,phase,rank,ratio)
  local pick
  for _,v in pairs(TableData.GetTable(name)) do
    if v.phase==phase and (name~="BaseArenaRankReward" or v.type==3) then
      if v.rank_type==2 then
        if ratio>0 and ratio<=v.rank_low and (not pick or pick.rank_low>v.rank_low) then pick=v end
      elseif rank>=v.rank_high and rank<=v.rank_low then return v end
    end
  end
  return pick
end
local function send(p,shared,now,title,row,rank)
  assert(row,"missing offline rank reward")
  assert(shared.mail.send(p,{title=title.." · 离线排行",senderName="星落单机版",
    content=("本期与本地模拟对手同榜，最终第 %d 名。"):format(rank),
    attachment=table.concat(row.reward,"|")},now,shared.json))
end
local function newArena(season,json)
  return {season=season,rank=rules.opponents+1,high=levelConfig().rank_low,refresh=0,
    rewardList=json.array(),played=false}
end
local function calendar(clock,now)
  local week=clock:key("week",now)-clock:key("week",rules.epoch)
  return week+1,week//rules.arenaWeeks+1,clock:key("day",now)
end
local function phase(week,n) return (week-1)%n+1 end
local Rotation={}
Encounters.rotation=Rotation
local function title(row)
  return type(row.name)=="function" and row.name() or row.name
end
local choices
local function catalog()
  if choices then return choices end
  local out={world={},raid={},war={}}
  for i=1,3 do
    local row=get("BaseWorldBoss",50700000+i)
    local id=get("BaseChapter",row.chapter_id).stages[1]
    assert(get("BaseStage",id).chapter_type==34)
    out.world[i]={id=i,name=title(get("BaseMonster",row.boss_id)),note="噩梦投影  ·  伤害挑战"}
  end
  for i=62,66 do
    local c=get("BaseChapter",50003000+i)
    local first=get("BaseStage",c.stages[1])
    out.raid[#out.raid+1]={id=c.id,name=title(first),note=("幻象禁地  ·  %d 档难度"):format(#c.stages)}
  end
  for i,phase in ipairs({29,28,4}) do
    local g=get("BaseGuildWar",51400000+phase)
    local names={}
    for _,id in ipairs(get("BaseChapter",g.chapter_id[1]).stages) do
      names[#names+1]=title(get("BaseStage",id))
    end
    local tag=phase==4 and "经典" or "常规"
    out.war[i]={id=phase,name=names[1].."  ·  "..tag.." "..#g.chapter_id.." 轮",note=table.concat(names,"  /  ")}
  end
  choices=out
  return out
end
local function pick(p,kind)
  return p.localBossPick and p.localBossPick[kind] or 0
end
local function safeNow(p,now)
  return math.max(now,p.clock and p.clock.seen or 0)
end

-- The original 66 raid weeks contain five returning bosses. Keep this
-- week's real stage ids when manually picking its boss, including claims.
local function autoRaid(week)
  local auto=50003000+phase(week,66)
  local name=title(get("BaseStage",get("BaseChapter",auto).stages[1]))
  for _,v in ipairs(catalog().raid) do
    if name==v.name then return v.id end
  end
  return auto
end
local function raidPhase(e)
  local auto=phase(e.week,66)
  if not e.raidPick or e.raidPick==0 or e.raidPick==autoRaid(e.week) then return auto end
  return e.raidPick-50003000
end
local function worldPhase(e)
  local auto=phase(e.week,9)
  if not e.worldPick or e.worldPick==0 then return auto end
  return (auto-1)//3*3+e.worldPick
end

function Rotation.view(p,shared,now)
  now=safeNow(p,now)
  local week=calendar(shared.clock,now)
  local auto=phase(week,3)
  local function current(kind,default)
    local id=pick(p,kind)
    return id==0 and default or id
  end
  local event,g=shared.guild.rotation(p,now)
  local _,base=shared.guild.rotation(nil,now)
  local function warId(row)
    return row.chapter_id[1]==50020601 and 29 or row.chapter_id[1]==50020501 and 28 or 4
  end
  local standard=autoRaid(week)
  local guild=p.guild and (p.guild.current or 0)>0
  local function entry(kind,value,standard,lv,lock,info)
    local rows=catalog()[kind]
    return {rows=rows,current=value,automatic=standard,selected=pick(p,kind),
      locked=p.actor.level<lv and ("团队达到 %d 级后开放"):format(lv) or lock,info=info}
  end
  return {
    world=entry("world",current("world",auto),auto,12,nil,"每日前 3 次完成挑战可领奖，各首领共用次数。"),
    raid=entry("raid",current("raid",standard),standard,20,nil,
      "各首领保留本周进度，共用每日挑战次数。"),
    war=entry("war",warId(g),warId(base),12,not guild and "请先加入探险队" or
      event.state~=2 and "当前休战，可选择一组首领手动开启" or nil,
      "整组切换，保留各组血量与轮次，共用出战次数和任务奖励。")
  }
end

local function raidStages(e)
  return get("BaseChapter",50003000+raidPhase(e)).stages
end
local function worldConfig(e) return get("BaseWorldBoss",50700000+worldPhase(e)) end
local function newRun(r,json)
  r.paid=false
  r.started,r.rounds,r.states,r.total=false,json.array(),json.array(),0
end

local function freshRaid(json)
  local r={difficulty=1,best=0,bestDiff=0,bestRounds=json.array(),rewardStages=json.array()}
  newRun(r,json)
  return r
end

-- Park per-boss progress but carry over the current attempt and reward
-- counters. Switching back must never refund a fight or repeat a claim.
local function switchBoss(e,kind,id,json)
  local raid=kind=="raid"
  local resolve=raid and raidPhase or worldPhase
  local before=tostring(resolve(e))
  e[kind.."Pick"]=id
  local after=tostring(resolve(e))
  if before==after then return end
  local field=kind.."History"
  local cache=e[field] or {}
  local old=e[kind]
  local other=cache[after] or (raid and freshRaid(json) or {best=0})
  if raid then other.normal,other.hard=old.normal,old.hard
  else other.count,other.fetched=old.count,old.fetched end
  cache[before],cache[after]=old,nil
  e[kind],e[field]=other,cache
  e.forms[raid and "7" or "34"]=nil
end

function Rotation.change(p,shared,now,kind,id)
  local rows=catalog()[kind]
  if not rows or math.type(id)~="integer" then return nil,"INVALID_BOSS" end
  local valid=id==0
  for _,v in ipairs(rows) do if v.id==id then valid=true end end
  if not valid then return nil,"INVALID_BOSS" end
  now=safeNow(p,now)
  if kind=="war" then
    shared.guild.switchLineup(p,now,id)
  else
    switchBoss(p.encounters,kind,id,shared.json)
  end
  p.localBossPick=p.localBossPick or {}
  p.localBossPick[kind]=id
  return {rotation=kind,selected=id}
end

-- Pay one ranking mail per mode, even if several bosses were played.
local function weeklyBest(e,kind,active)
  local high=e[kind].best
  for key,row in pairs(e[kind.."History"] or {}) do
    local id=tonumber(key)
    if row.best>high or (row.best==high and id<active) then high,active=row.best,id end
  end
  return high,active
end

function Encounters.settle(p,shared,now)
  local json=shared.json
  local week,season,day=calendar(shared.clock,math.max(now,p.clock and p.clock.seen or 0))
  local e=p.encounters
  if not e then
    e={schema=1,history=0,forms={},defense={},arenaRecords=json.array(),friendRecords=json.array()}
    p.encounters=e
  end
  if e.day and day<=e.day then return true end
  if e.week and e.week~=week then
    local high,raid=weeklyBest(e,"raid",raidPhase(e))
    if high>0 then
      local rank,ratio=rankOf(high,true)
      send(p,shared,now,"幻象禁地",awardRow("BaseRaidBossReward",raid,rank,ratio),rank)
    end
    local damage,world=weeklyBest(e,"world",worldPhase(e))
    if damage>0 then
      local rank,ratio=rankOf(damage,false)
      local group=math.min(world,rules.offlineWorldRewardPhases)
      send(p,shared,now,"噩梦投影",awardRow("BaseWorldBossReward",group,rank,ratio),rank)
    end
    if e.arena.played then
      send(p,shared,now,"荣耀之地",awardRow("BaseArenaRankReward",nil,e.arena.rank,0),e.arena.rank)
      e.arena.played=false
    end
  end
  if e.week~=week then
    e.week=week
    e.raidHistory,e.worldHistory=nil,nil
    e.raidPick,e.worldPick=pick(p,"raid"),pick(p,"world")
    e.raid=freshRaid(json)
    e.world={best=0}
    e.forms["7"],e.forms["34"]=nil,nil
  end
  if not e.arena or e.arena.season~=season then e.arena=newArena(season,json) end
  e.raid.normal,e.raid.hard=rules.raidAttempts,rules.raidAttempts
  e.world.count,e.world.fetched=0,0
  e.arena.left,e.arena.buys,e.arena.nextFight=fixed(70010107),0,0
  e.day,e.active=day,nil
  return true
end

local function schedule(e,shared)
  local start=shared.clock:dayStartForKey(e.day-(e.day+3)%7)
  return {seasonId=e.week,phase=worldPhase(e),state=2,startStamp=start,endStamp=start+604800-1,settle=0}
end
local function worldInfo(p,e,shared)
  local w=e.world
  return {uin=p.actor.uin,seasonId=e.week,leftDailyRewardCnt=math.min(w.count,rules.worldAwards)-w.fetched,
    fetchedDailyRewardCnt=w.fetched,formation=w.formation or {damage=0,cardInfoList={}},
    dailyResetStamp=shared.clock:dayStartForKey(e.day)}
end
local function rounds(list)
  local out={}
  for i,row in ipairs(list) do out[i]={score=row.score,cardList=numbers(row.cardList)} end
  return out
end
local function hp(states,stage)
  local max,hp=0,0
  local group=get("BaseMonsterGroup",stage.monster_group_list[1])
  for _,id in ipairs(group.monster_list) do
    local cfg=get("BaseMonster",id)
    if cfg.no_statistics_hp~=1 then max=max+cfg.max_hp end
  end
  if #states==0 then return max,max end
  max=0
  for _,v in ipairs(states) do
    if get("BaseMonster",v.id).no_statistics_hp~=1 then hp,max=hp+v.hp,max+v.maxHp end
  end
  return max,hp
end
local function raidInfo(e,shared)
  local r=e.raid
  local stage=get("BaseStage",raidStages(e)[r.difficulty])
  local maximum,current=hp(r.states,stage)
  local rank,ratio=rankOf(r.best,true)
  local ending=schedule(e,shared).endStamp
  return {season=e.week,phase=raidPhase(e),curChapter=stage.chapter_id,curStage=stage.id,
    endStamp=ending,nextStartStamp=ending+1,fighterCount=r.normal,challengeCount=r.hard,
    bossHpMax=maximum,bossHpCur=current,highScore=r.best,highScoreDiff=r.bestDiff,rank=rank,rankRatio=ratio,
    challenge=rounds(r.rounds),isStart=r.started,rewardStages=r.rewardStages}
end
local function page(p,e,raid,start)
  local state=raid and e.raid or e.world
  local rank,ratio=rankOf(state.best,raid)
  local total=rules.opponents+(rank>0 and 1 or 0)
  local list={}
  for i=start,math.min(total,start+rules.page-1) do
    local j=i-(rank>0 and i>rank and 1 or 0)
    local row=i==rank and copy(p.actor) or Encounters.mirror(p,rules.uidBase+j)
    row.rank=i
    local n=i==rank and state.best or npcScore(j,raid)
    if raid then
      row.score=n
      row.scoreDiff=i==rank and state.bestDiff or (1+(rules.opponents-j)*9//rules.opponents)
    else row.damage=n end
    list[#list+1]=row
  end
  return {rank=rank,rankRatio=ratio,rankList=list},total
end
local function npcRoster(id)
  local level=levelConfig()
  local i=npcIndex(id) or 220+id%60
  local cards={}
  local lv=strength(i)
  for j,card in ipairs(level.card_list) do
    local quality=0
    while lv>get("BaseCardQualityUp",card*1000+quality).card_level_max do quality=quality+1 end
    cards[j]={uin=id,cardId=card,cardUid=2000000+i*10+j,level=lv,grade=0,quality=quality,
      exp=0,fashionId=get("BaseCard",card).fashion_id,position=level.card_site[j]}
  end
  return {actor={uin=id,createStamp=0,attrItemIds={}},cards=cards,badges={}}
end
local function grant(p,specs,shared,allocate,now,drop)
  local goods,code=shared.rewards.apply(p,{},shared.rewards.append(specs),shared,allocate,now)
  if not goods then return nil,code end
  if drop then
    for i,v in ipairs(goods) do goods[i]={item=v,isNew=false,changeItem=shared.json.array()} end
  end
  return goods
end
local function allowedStage(e,stage)
  local cfg=int(stage,1) and get("BaseStage",stage)
  if cfg and cfg.chapter_type==7 and cfg.difficulty_level<e.raid.difficulty
      and raidStages(e)[cfg.difficulty_level]==stage then return cfg end
end
local function bindBosses(replies,p,e,write,shared)
  replies.GetBossInfoReq=function() return raidInfo(e,shared) end
  replies.GetBossTopRankReq=function(req)
    if not int(req.index,1,rules.opponents+1) then return nil,INVALID end
    local result,total=page(p,e,true,req.index)
    result.index,result.rankCount=req.index,total
    return result
  end
  replies.GetBossRankActorRecordReq=function(req)
    local i=npcIndex(req.uin)
    if req.uin==p.actor.uin then return {uin=req.uin,challenges=rounds(e.raid.bestRounds)} end
    if not i then return nil,INVALID end
    local list={}
    for _,c in ipairs(npcRoster(req.uin).cards) do list[c.cardId]=c.fashionId end
    return {uin=req.uin,challenges={{score=npcScore(i,true),cardList=list}}}
  end
  write("StartBossChallengeReq",function(_,_,_,_,_,state)
    local r=state.raid
    if r.started or (r.difficulty==9 and r.hard or r.normal)<=0 then return nil,INVALID end
    r.started=true
    return {}
  end,7)
  write("GiveupBossChallengeReq",function(_,req,_,_,_,state)
    local r=state.raid
    if not r.started or req.stage~=raidStages(state)[r.difficulty] then return nil,INVALID end
    newRun(r,shared.json)
    if state.active and state.active.init.sceneType==7 then state.active=nil end
    return {}
  end,7)
  write("RewardBossChallengeReq",function(draft,req,_,allocate,now,state)
    local cfg=allowedStage(state,req.stage)
    local list=state.raid.rewardStages
    if not cfg or contains(list,req.stage) then return nil,INVALID end
    local rewards,code=grant(draft,cfg.first_reward,shared,allocate,now,true)
    if not rewards then return nil,code end
    list[#list+1]=req.stage
    return {rewards=rewards,rewardStages=list}
  end,7)
  write("QuickBossChallengeReq",function(draft,req,_,allocate,now,state)
    local r=state.raid
    if r.started or not int(req.count,1,r.normal) or not allowedStage(state,req.stage) then return nil,INVALID end
    local rewards,code=grant(draft,{"1:21000003:"..(rules.quickCoins*req.count)},shared,allocate,now,true)
    if not rewards then return nil,code end
    r.normal=r.normal-req.count
    return {rewards=rewards}
  end,7)
  replies.GetWorldBossScheduleReq=function() return {schedule=schedule(e,shared)} end
  replies.GetWorldBossAllInfoReq=function()
    return {schedule=schedule(e,shared),Info=worldInfo(p,e,shared)}
  end
  replies.GetWorldBossRankReq=function(req)
    if not int(req.startIndex,0,rules.opponents+1) then return nil,INVALID end
    local result,total=page(p,e,false,req.startIndex+1)
    result.startIndex,result.totalRank,result.schedule=req.startIndex,total,schedule(e,shared)
    result.damage=e.world.best
    return result
  end
  replies.GetWorldBossFormationReq=function(req)
    local id=req.targetUin or 0
    if id==0 or id==p.actor.uin then return {name=p.actor.name,formation=worldInfo(p,e,shared).formation} end
    local row=Encounters.mirror(p,id)
    if not row then return nil,INVALID end
    return {name=row.name,formation={battleTime=schedule(e,shared).startStamp,
      damage=npcScore(npcIndex(id),false),cardInfoList=npcRoster(id).cards}}
  end
  write("FetchWorldBossDailyRewardReq",function(draft,_,_,allocate,now,state)
    local w=state.world
    local limit=math.min(w.count,rules.worldAwards)
    if limit<=w.fetched then return nil,INVALID end
    local specs={}
    for i=w.fetched+1,limit do
      for _,v in ipairs(worldConfig(state)["reward"..i]) do specs[#specs+1]=v end
    end
    local goods,code=grant(draft,specs,shared,allocate,now)
    if not goods then return nil,code end
    w.fetched=limit
    return {Info=worldInfo(draft,state,shared),rewards=goods}
  end,34)
end

-- Rank is the insertion point among stable NPC slots. A victory swaps the
-- player upward. NPC attributes and names belong to identities, not slots.
local function atRank(p,a,i)
  if i==a.rank then return {rank=i,info=copy(p.actor)} end
  local id=rules.uidBase+i-(i>a.rank and 1 or 0)
  return {rank=i,info=Encounters.mirror(p,id)}
end
local function match(p,a)
  local list,ranks={},{}
  for k,percent in ipairs(rules.targets) do
    local i=math.max(1,(a.rank*percent)//100-a.refresh%(k+3))
    while i==a.rank or contains(ranks,i) do i=i+1 end
    list[k],ranks[k]=atRank(p,a,i),i
  end
  return {rank=a.rank,level=1,opponentRanks=ranks,opponents=list,seasonId=a.season}
end
local function arenaInfo(p,e,shared)
  local a=e.arena
  local week=schedule(e,shared)
  local start=week.startStamp-((e.week-1)%rules.arenaWeeks)*604800
  local finish=start+rules.arenaWeeks*604800
  return {curSeason=a.season,nextFightTime=a.nextFight,seasonStartTime=start,seasonEndTime=finish,
    seasonEndStartTime=finish,fightNum=a.left,buyNum=a.buys,highRank=a.high,rewardList=a.rewardList,
    matchInfo=match(p,a),nextSettleTime=week.endStamp+1,seasonStat=2,rewardPhase=(a.season-1)%7,
    isDailySettle=false,historyHighRank=e.history}
end
local function formation(p,req,mapId,shared)
  local form={cards=p.cards,actor=p.actor}
  local input=copy(req)
  input.prepareStoreSceneType=ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON
  local ok,code=shared.teams.formation(form,input,{prepareMap=mapId},shared.json)
  if not ok then return nil,code end
  return form.commonFormation
end
local function mirrorPosition(map,pos)
  return (map.size[1]+1-pos//100)*100+pos%100
end
local function defenseView(p,e,mode)
  local saved=e.defense[tostring(mode)]
  local level=levelConfig()
  local row={level=level.level,arenaMapId=level.arena_map_id,formationType=mode,
    cardUid2Pos={},buildUid2Pos={},leaderCardId=0,burstOrderSetting={}}
  if saved then
    row.arenaMapId,row.leaderCardId,row.burstOrderSetting=saved.arenaMapId,saved.leaderCardId,saved.burstOrderSetting
    row.cardUid2Pos,row.buildUid2Pos=numbers(saved.cardUid2Pos),numbers(saved.buildUid2Pos)
  else
    for i,id in ipairs(level.card_list) do
      for _,c in ipairs(p.cards) do
        if c.cardId==id then row.cardUid2Pos[c.cardUid]=level.card_site[i] end
      end
    end
  end
  return row
end
local function saveDefense(p,e,t,shared,now)
  if type(t)~="table" or not int(t.formationType,0,1) or not enabled(p,t.formationType==0 and 5 or 81)
      or not int(t.arenaMapId,1) or type(t.cardUid2Pos)~="table" or type(t.buildUid2Pos or {})~="table" then return end
  local arena=get("BaseArenaMap",t.arenaMapId)
  if not arena or (arena.use_rank and (e.history==0 or e.history>arena.use_rank)) then return end
  local map=get("BaseMap",arena.map_id)
  local owned,hasMap={},arena.initial_tag==1
  for _,item in ipairs(p.items) do
    local cfg=get("BaseItem",item.itemId)
    if cfg and shared.items.available(item,now) then
      if cfg.type==ProtoEnum.ITEM_TYPE.ARENA_MAP and tonumber(cfg.effect_value)==arena.id then hasMap=true end
      if cfg.type==ProtoEnum.ITEM_TYPE.ARENA_BUILDING then owned[item.itemUid]=get("BaseBuilding",tonumber(cfg.effect_value)) end
    end
  end
  if not hasMap then return end
  local reverse,used,count={}, {},0
  for uid,pos in pairs(t.cardUid2Pos) do
    if not int(pos,1) then return end
    reverse[uid],used[pos]=mirrorPosition(map,pos),true
  end
  local saved=formation(p,{cardUid2Pos=reverse,leaderCardId=t.leaderCardId,burstOrderSetting=t.burstOrderSetting},
    arena.map_id,shared)
  if not saved then return end
  saved.arenaMapId,saved.buildUid2Pos=t.arenaMapId,{}
  for uid,pos in pairs(t.cardUid2Pos) do saved.cardUid2Pos[tostring(uid)]=pos end
  for uid,pos in pairs(t.buildUid2Pos or {}) do
    local cfg=owned[uid]
    if not cfg or not int(pos,1) or used[pos] or not contains(map.building_site,mirrorPosition(map,pos))
        or (cfg.use_rank and (e.history==0 or e.history>cfg.use_rank)) then return end
    count=count+(cfg.cost or 1)
    used[pos],saved.buildUid2Pos[tostring(uid)]=true,pos
  end
  if count>(get("BasePlayerLevelUp",p.actor.level).cost_num or 0) then return end
  e.defense[tostring(t.formationType)]=saved
  return {}
end
local function opponent(id,shared)
  local player=npcRoster(id)
  local saved={cardUid2Pos={},burstOrderSetting={},leaderCardId=0}
  for _,c in ipairs(player.cards) do saved.cardUid2Pos[tostring(c.cardUid)]=c.position end
  local stage={id=0,map_id=levelConfig().arena_map_id,monster_group_list={0}}
  local init=assert(shared.battle.initialize(player,player.cards,saved,stage,5,false,function() return 0 end,
    {card=shared.card},shared.json))
  return {mapId=stage.map_id,burstId=1001,cardList=init.actorLeft.unitList,buildingList={},leaderCardId=0,burstOrderSetting={},
    attrItemIds={},allSealIds={},sealBigAttrs={}}
end
local function records(rows)
  local out={}
  for i,row in ipairs(rows) do
    local init=row.init
    out[i]={index=i,uin=init.actorLeft.uin,opponentUin=init.actorRight.uin,opponent=row.opponent,
      isWin=row.win,battleUid=init.seqId,stamp=row.stamp,isDefend=false}
  end
  return {records=out}
end
local function friend(p,id,shared)
  if int(id,1) and shared.social and shared.social.friend then return shared.social.friend(p,id) end
end
local function bindArena(replies,p,e,write,shared)
  replies.ArenaGetAllReq=function() return arenaInfo(p,e,shared) end
  write("ArenaGetMatchReq",function(draft,req,_,_,_,state)
    if req.isRefresh then state.arena.refresh=state.arena.refresh+1 end
    local view=arenaInfo(draft,state,shared)
    return {matchInfo=view.matchInfo,nextSettleTime=view.nextSettleTime,seasonStat=2,seasonZone=1,isDailySettle=false}
  end,5)
  replies.ArenaGetTopRankReq=function()
    local list={}
    for i=1,rules.arenaLimit do list[i]=atRank(p,e.arena,i) end
    return {rank=e.arena.rank,arenaMedal=0,rankList=list}
  end
  replies.ArenaGetRecordReq=function() return records(e.arenaRecords) end
  replies.GetFriendFightRecordReq=function() return records(e.friendRecords) end
  replies.ArenaGetOpponentFormationReq=function(req,ctx)
    if not enabled(p,5) then return nil,INVALID end
    local view=match(p,e.arena)
    if not contains(view.opponentRanks,req.opponentRank) then
      ctx.session.encounterTarget=nil
      return {isChange=true,matchInfo=view}
    end
    local row=atRank(p,e.arena,req.opponentRank)
    ctx.session.encounterTarget={scene=5,day=e.day,rank=row.rank,uin=row.info.uin,revision=e.arena.refresh}
    return {isChange=false,formation=opponent(row.info.uin,shared),opponentRank=row.rank,fightUin=row.info.uin},nil,function()
      if FloatTipsUtil then FloatTipsUtil.ShowWarnTips("对手为离线 NPC，开战后提前退出计负") end
    end
  end
  replies.GetFriendDefenceFormationReq=function(req,ctx)
    if not enabled(p,81) or not friend(p,req.opponentUin,shared) then return nil,INVALID end
    if ArenaData then ArenaData.Info=arenaInfo(p,e,shared) end
    ctx.session.encounterTarget={scene=81,day=e.day,rank=0,uin=req.opponentUin}
    return {opponentUin=req.opponentUin,formation=opponent(req.opponentUin,shared)}
  end
  local other=replies.GetOtherCardInfoReq
  replies.GetOtherCardInfoReq=function(req,ctx)
    if npcIndex(req.targetUin) or friend(p,req.targetUin,shared) then
      local roster=npcRoster(req.targetUin)
      for _,c in ipairs(roster.cards) do
        if req.cardUid==c.cardUid then
          return {cardInfo=shared.card(roster,c.cardId),badgeInfos={},allSealIds={},sealBigAttrs={},handBookGrowId=0,attrItemIds={}}
        end
      end
    end
    if other then return other(req,ctx) end
    return nil,INVALID
  end
  replies.ArenaGetAllDefenseReq=function(req)
    if not int(req.formationType,0,1) or not enabled(p,req.formationType==0 and 5 or 81) then return nil,INVALID end
    if ArenaData then ArenaData.Info=arenaInfo(p,e,shared) end
    return {formationType=req.formationType,defenseFormation=defenseView(p,e,req.formationType)}
  end
  write("ArenaSetDefenseReq",function(draft,req,_,_,now,state)
    if not saveDefense(draft,state,req.defenseFormation,shared,now) then return nil,INVALID end
    return {}
  end,5)
  write("ArenaRefreshFightCDReq",function(draft,_,_,allocate,now,state)
    if state.arena.nextFight<=now then return nil,INVALID end
    local cost=shared.rewards.append({get("BaseFixed",70010108).array_value})
    local ok,code=shared.wallet.apply(draft,cost,{},shared,allocate,now)
    if not ok then return nil,code end
    state.arena.nextFight=0
    return {nextFightTime=0}
  end,5)
  write("ArenaResetFightNumReq",function(draft,_,_,allocate,now,state)
    local a=state.arena
    if a.left>0 then return nil,INVALID end
    local cost
    for _,v in pairs(TableData.GetTable("BaseBuyTime")) do
      if v.type==2 and a.buys+1>=v.start and a.buys+1<=v.finish then cost=shared.rewards.append(v.cost) end
    end
    if not cost or #cost==0 then return nil,INVALID end
    local ok,code=shared.wallet.apply(draft,cost,{},shared,allocate,now)
    if not ok then return nil,code end
    a.left,a.buys=fixed(70010107),a.buys+1
    return {fightNum=a.left,buyNum=a.buys}
  end,5)
  write("ArenaGetRankRewardReq",function(draft,req,_,allocate,now,state)
    local a=state.arena
    local row=int(req.rewardId,1) and get("BaseArenaRankReward",req.rewardId)
    if req.rewardType~=2 or not row or row.type~=2 or row.phase~=(a.season-1)%7
        or a.high>row.rank_low or contains(a.rewardList,row.id) then return nil,INVALID end
    local goods,code=grant(draft,row.reward,shared,allocate,now)
    if not goods then return nil,code end
    a.rewardList[#a.rewardList+1]=row.id
    return {goods=goods,rewardList=a.rewardList}
  end,5)
end

local function stageFor(e,scene,stageId)
  if scene==7 and e.raid.started and stageId==raidStages(e)[e.raid.difficulty] then
    return get("BaseStage",stageId)
  elseif scene==34 and get("BaseChapter",worldConfig(e).chapter_id).stages[1]==stageId then
    return get("BaseStage",stageId)
  elseif pvp(scene) then
    local arena=get("BaseArenaMap",levelConfig().arena_map_id)
    return {id=stageId,map_id=arena.map_id,limit_frame=fixed(70010113),monster_group_list={0}}
  end
end
local function targetValid(p,e,target,scene,id,shared)
  if not target or target.day~=e.day or target.scene~=scene or target.rank~=id then return false end
  if scene==81 then return friend(p,target.uin,shared)~=nil end
  local a=e.arena
  return a.refresh==target.revision and contains(match(p,a).opponentRanks,id)
      and atRank(p,a,id).info.uin==target.uin
end
local function bindForms(replies,p,e,write,shared)
  local previousScenes=replies.GetSceneInfoReq
  if previousScenes then
    replies.GetSceneInfoReq=function(req,ctx)
      local result=previousScenes(req,ctx)
      local seen={}
      for _,info in ipairs(result.sceneInfos) do seen[info.sceneType]=true end
      for _,scene in ipairs(req.sceneTypes or {}) do
        if (scene==7 or scene==34) and not seen[scene] then
          seen[scene]=true
          local chapter=scene==7 and 50003000+raidPhase(e) or worldConfig(e).chapter_id
          local index=scene==7 and e.raid.difficulty or 1
          local sched=schedule(e,shared)
          result.sceneInfos[#result.sceneInfos+1]={sceneType=scene,currentChapter=chapter,
            currentStage=get("BaseChapter",chapter).stages[index],totalPassed=index-1,unlocked=enabled(p,scene),
            inOpenTime=true,currentStageOpen=enabled(p,scene),sceneOpenStamp=sched.startStamp,sceneCloseStamp=sched.endStamp}
        end
      end
      return result
    end
  end
  local prevGet,prevExit=replies.GetStagePrepareInfoReq,replies.ExitStagePrepareReq
  replies.GetStagePrepareInfoReq=function(req,ctx)
    local scene=req.sceneType
    local id=req.stageId or 0
    local s=ctx.session
    s.encounterPrepare=nil
    if not rules.features[scene] then return prevGet(req,ctx) end
    s.prepareStage,s.prepareMap,s.guildPrepare=nil,nil,nil
    local stage=stageFor(e,scene,id)
    if not stage or not enabled(p,scene) or scene~=req.prepareStoreSceneType or req.quickBattle
        or (pvp(scene) and not targetValid(p,e,s.encounterTarget,scene,id,shared)) then return nil,INVALID end
    s.encounterPrepare={scene=scene,stage=id,day=e.day,target=s.encounterTarget}
    local saved=e.forms[tostring(scene)]
    local view={}
    if saved then
      view.info={uin=p.actor.uin,sceneType=scene,stageId=id,leaderCardId=saved.leaderCardId,buildUid2Pos={},
        cardUid2Pos=numbers(saved.cardUid2Pos),burstOrderSetting=saved.burstOrderSetting}
    end
    if scene==7 and #e.raid.states>0 then
      local list={}
      for i,v in ipairs(e.raid.states) do list[i]={id=v.id,hp=v.hp,maxHp=v.maxHp,position=v.pos} end
      view.teamState2={cardStates=list}
    end
    return view
  end
  replies.ExitStagePrepareReq=function(req,ctx)
    if not rules.features[req.sceneType] then return prevExit(req,ctx) end
    ctx.session.encounterPrepare=nil
    return {}
  end
  local prevSave=replies.SaveStagePrepareInfoReq
  write("SaveStagePrepareInfoReq",function(draft,req,s,_,_,state)
    local data=s.encounterPrepare
    if not data or data.scene~=req.prepareStoreSceneType or data.day~=state.day then return nil,INVALID end
    local stage=stageFor(state,data.scene,data.stage)
    if not stage then return nil,INVALID end
    local saved,code=formation(draft,req,stage.map_id,shared)
    if not saved then return nil,code end
    state.forms[tostring(data.scene)]=saved
    return {}
  end)
  local save=replies.SaveStagePrepareInfoReq
  replies.SaveStagePrepareInfoReq=function(req,ctx)
    if rules.features[req.prepareStoreSceneType] then return save(req,ctx) end
    return prevSave(req,ctx)
  end
end

local function start(p,req,s,allocate,now,e,shared)
  local data,scene,id=s.encounterPrepare,req.sceneType,req.stageId or 0
  if not data or data.day~=e.day or data.scene~=scene or data.stage~=id or req.prepareStoreSceneType~=scene
      or req.quickBattle or not enabled(p,scene) or (req.simulate and scene~=7) then return nil,INVALID end
  local stage=stageFor(e,scene,id)
  if not stage then return nil,INVALID end
  local saved,code=formation(p,req,stage.map_id,shared)
  if not saved then return nil,code end
  local init,reason=shared.battle.initialize(p,p.cards,saved,stage,scene,req.simulate==true,allocate,shared,shared.json)
  if not init then return nil,reason end
  init.actorLeft.burstId=1001
  local active={init=init,stamp=now}
  if scene==7 then
    local r=e.raid
    for _,row in ipairs(r.rounds) do
      for _,unit in ipairs(init.actorLeft.unitList) do
        if row.cardList[tostring(unit.id)] then return nil,"INVALID_FORMATION" end
      end
    end
    init.actorRight.unitList=r.states
    if not init.simulate and #r.rounds==0 then
      local key=r.difficulty==9 and "hard" or "normal"
      if not r.paid and r[key]<=0 then return nil,INVALID end
      -- Reserve one run. A force-close before its first result can resume
      -- the same roster screen without charging twice.
      if not r.paid then r[key],r.paid=r[key]-1,true end
    end
  elseif scene==34 then
    init.extData=tostring(worldConfig(e).id)
  else
    local target=data.target
    if not targetValid(p,e,target,scene,id,shared) or req.arenaOpponentUin~=target.uin then return nil,INVALID end
    if scene==5 then
      local a=e.arena
      if a.left<=0 or now<a.nextFight then return nil,INVALID end
      a.left,a.nextFight,a.played=a.left-1,now+fixed(70010110),true
      active.opponent=atRank(p,a,id).info
    else
      active.opponent=friend(p,target.uin,shared)
    end
    local force=opponent(target.uin,shared)
    init.enemyUin,init.mapId=target.uin,force.mapId
    init.actorRight={uin=target.uin,burstId=force.burstId,monsterGroupId=0,unitList=force.cardList,leaderCardId=force.leaderCardId,
      burstOrderSetting=force.burstOrderSetting,attrItemIds=force.attrItemIds}
  end
  e.forms[tostring(scene)]=saved
  e.active=not init.simulate and active or nil
  return {init=init}
end

local function raidFinish(e,row,shared)
  local r,init=e.raid,row.init
  local stage=get("BaseStage",init.stageId)
  local group=get("BaseMonsterGroup",init.actorRight.monsterGroupId)
  local previous,current={},{}
  for _,v in ipairs(r.states) do previous[v.pos]=v end
  for _,unit in ipairs(BattleScene.GetAllUnit()) do
    if unit.camp==BATTLE_CAMP_FLAG.RIGHT and not unit.summonId and not unit.isBuilding then
      local pos=unit.positionIndex
      local max,health=math.tointeger(unit:GetAttr(ATTR_ENUM.max_hp)),math.tointeger(unit:GetHp())
      if not int(max,1) or not health or not int(pos,1) then return end
      current[pos]={id=unit.originId,pos=pos,maxHp=max,hp=math.max(0,math.min(health,max))}
    end
  end
  local states,total=shared.json.array(),0
  local cards={}
  for _,v in ipairs(init.actorLeft.unitList) do cards[tostring(v.id)]=v.fashionId end
  for i,pos in ipairs(group.monster_site) do
    local old,v=previous[pos],current[pos]
    if not v and old and old.hp==0 then v=old end
    if not v or v.id~=group.monster_list[i] then return end
    states[i]=v
    if get("BaseMonster",v.id).no_statistics_hp~=1 then
      total=total+math.max(0,(old and old.hp or v.maxHp)-v.hp)
    end
  end
  r.states=states
  r.rounds[#r.rounds+1]={score=total,cardList=cards}
  r.total=r.total+total
  local _,remaining=hp(states,stage)
  if remaining==0 or #r.rounds>=stage.rounds then
    if r.total>r.best then
      local old=rankOf(r.best,true)
      r.best,r.bestDiff,r.bestRounds=r.total,r.difficulty,r.rounds
      local rank,ratio=rankOf(r.best,true)
      row.notify={curRank=rank,curRankRatio=ratio,upRank=(old==0 and rules.opponents+1 or old)-rank,
        highScore=r.best,highScoreDiff=r.bestDiff}
    end
    if remaining==0 and r.difficulty<9 then r.difficulty=r.difficulty+1 end
    newRun(r,shared.json)
    e.forms["7"]=nil
  end
  return true
end
local function worldFinish(e,row,shared)
  local w=e.world
  local damage=math.tointeger(BattleData.leftTotalDamage)
  if not int(damage) then return end
  damage=math.min(damage,rules.maxDamage)
  row.data.totalDamage=damage
  w.count=w.count+1
  if damage>w.best then
    local rank,ratio=rankOf(w.best,false)
    local cards=shared.json.array()
    for i,u in ipairs(row.init.actorLeft.unitList) do
      cards[i]={uin=u.uin,cardId=u.id,cardUid=u.uid,position=u.pos,fashionId=u.fashionId,
        level=u.level,grade=u.grade,quality=u.quality}
    end
    w.best=damage
    w.formation={damage=damage,battleTime=row.stamp,cardInfoList=cards}
    local new,newRatio=rankOf(w.best,false)
    row.world={maxDamage=damage,preRank=rank,preRankRatio=ratio,curRank=new,curRankRatio=newRatio}
  end
  return true
end
local function resolve(active,req,shared)
  -- GuildBattle checks every original left UID and the exact live simulation.
  -- Its right-team checks are specific to guild bosses. Check our right team
  -- separately against the prepared NPC roster or the raid monster group.
  local init=copy(active.init)
  init.actorRight={unitList={}}
  return shared.battle.resolve({init=init},req,shared.json)
end
local function complete(row,p,shared)
  return {sceneType=row.init.sceneType,stageId=row.init.stageId,win=row.win,firstPass=false,
    level=p.actor.level,exp=p.actor.exp,battleData=shared.battle.complete(row),
    FirstItemDrops={},itemDrops={},activityDrops={},extData=row.world and
      require("pb").encode("WorldBossBattleResult",row.world) or ""}
end
local function bossFinish(e,req,key,s,now,shared)
  local active=e.active
  if not active or active.stamp>now or s.encounterSeq~=key.seqId or active.init.seqId~=key.seqId
      or active.init.stageId~=key.stageId or active.init.sceneType~=key.sceneType then return nil,INVALID end
  local checked,won=resolve(active,req,shared)
  if not checked then return nil,INVALID end
  local data=copy(req.battleData)
  data.initData=nil
  local row={stamp=now,init=active.init,win=won,data=data}
  if not key.abort then
    local process=key.sceneType==7 and raidFinish or worldFinish
    if not process(e,row,shared) then return nil,INVALID end
    if key.sceneType==7 then e.raid.last=row else e.world.last=row end
  end
  e.active=nil
  return row
end

-- A PvP 1503 request carries only the newly prepared initData. D415 starts
-- playback from its response, then reads the cached result in BattleControl.Stop.
-- Fill it only at Stop, using the actual battle and the original operation tape.
local function combatData(init,json)
  local result={initData=BattleData.savedInitData,totalFrame=BattleControl.curFixedFrame,
    skillInfos=BattleScene.GetSkillInfos(),unitRecords=json.array(),unitDamage=json.array(),
    teamState1={uin=init.actorLeft.uin,cardStates=json.array()},teamState2={uin=init.actorRight.uin,cardStates=json.array()}}
  local expected={}
  for _,v in ipairs(init.actorRight.unitList) do expected[v.uid]=v.id end
  for _,u in ipairs(BattleScene.GetAllUnit()) do
    if not u.summonId and not u.isBuilding and (u.camp==BATTLE_CAMP_FLAG.LEFT or u.camp==BATTLE_CAMP_FLAG.RIGHT) then
      local left=u.camp==BATTLE_CAMP_FLAG.LEFT
      if not left then
        if expected[u.uid]~=u.originId then return end
        expected[u.uid]=nil
      end
      local states=(left and result.teamState1 or result.teamState2).cardStates
      states[#states+1]={uid=u.uid,id=u.originId,position=u.positionIndex,hp=u:GetHp(),maxHp=u:GetAttr(ATTR_ENUM.max_hp)}
      local info={id=u.originId,quality=u.quality,fashionId=u.fashionId}
      result.unitDamage[#result.unitDamage+1]={uid=u.uid,camp=u.camp,unitInfo=info,damage=u.damageRecord,
        damaged=u.damagedRecord,treat=u.treatRecord,treated=u.treatedRecord,deadTime=u.deadTime,
        killedByUid=u.lastKillSelfUnitUid or u.lastDamageSelfUnitUid or 0}
      local skills=json.array()
      for _,v in ipairs(u.savedTriggerSkillList or {}) do
        if (v.type==SKILL_TYPE_ENUM.SMALL or v.type==SKILL_TYPE_ENUM.UNIQUE or v.type==SKILL_TYPE_ENUM.BURST_CARD)
            and (v.triggerFromBuff or (v.showId or 0)~=0) then
          skills[#skills+1]={id=v.id,type=v.type,level=v.level,frame=v.frame}
        end
      end
      if u.invisibleInAxis~=1 then
        result.unitRecords[#result.unitRecords+1]={uid=u.uid,camp=u.camp,deadTime=u.deadTime,unitInfo=info,skillInfos=skills}
      end
    end
  end
  if next(expected) then return end
  return result
end
local function pvpFinish(e,key,s,now,shared)
  local active=e.active
  if not active or active.stamp>now or s.encounterSeq~=key.seqId or active.init.seqId~=key.seqId
      or active.init.sceneType~=key.sceneType or not BattleScene or not BattleData then return nil,INVALID end
  local init=active.init
  local data=combatData(init,shared.json)
  if not data then return nil,INVALID end
  local checked,won=resolve(active,{battleData=data,win=BattleScene.IsBattleWin(),abort=not BattleScene.IsBattleOver()},shared)
  if not checked then return nil,INVALID end
  data.initData=nil
  local row={init=init,stamp=now,data=data,win=won,opponent=active.opponent}
  local list=e.friendRecords
  if init.sceneType==5 then
    local a=e.arena
    list=e.arenaRecords
    if won then
      a.rank=math.min(a.rank,init.stageId)
      a.high=math.min(a.rank,a.high)
      e.history=e.history==0 and a.high or math.min(e.history,a.high)
    end
    a.nextFight=now+fixed(won and 70010109 or 70010110)
    a.refresh=a.refresh+1
  end
  table.insert(list,1,row)
  if #list>rules.reports then table.remove(list) end
  e.active=nil
  return row
end
local hooks=setmetatable({},{__mode="k"})
local function intercept(data,seq,finish)
  if not data or not data.GetChallengeStageRsp then return end
  local pending=hooks[data]
  if not pending then
    local original=data.GetChallengeStageRsp
    pending={}
    hooks[data]=pending
    data.GetChallengeStageRsp=function(...)
      local cached=original(...)
      if BattleMgr.isPlayback or not pending.finish or BattleData.battleUid~=pending.seq then return cached end
      local accept=pending.finish
      pending.finish=nil
      return accept(cached) or cached
    end
  end
  pending.seq,pending.finish=seq,finish
  -- No prerecorded commands exist in live PvP. Use D415's own two-camp
  -- automatic skill selection at the same point as its battle server.
  if BattleSummonWait and BattleSummonWait.DealSummonWaitList and not hooks[BattleSummonWait] then
    local deal=BattleSummonWait.DealSummonWaitList
    hooks[BattleSummonWait]=true
    BattleSummonWait.DealSummonWaitList=function(...)
      local out=deal(...)
      if pvp(BattleData.stageType) and not BattleMgr.isPlayback and not BattleMgr.isBattleServer then
        BattleData.savedSkillInfos=nil
        BattleOperation.ChooseBurstSkill(BATTLE_CAMP_FLAG.RIGHT)
        BattleOperation.ChooseBurstSkill(BATTLE_CAMP_FLAG.LEFT)
      end
      return out
    end
  end
end
-- Simulated runs never send a ChallengeStageReq. Keep one separate practice
-- tape at the point where D415 forwards a finished run to its result screen.
local function watchPractice(init,session,shared,day)
  if not BattleMgr or not BattleMgr.SendBattleOverMsg then return end
  local pending=hooks[BattleMgr]
  if not pending then
    pending={}
    hooks[BattleMgr]=pending
    local send=BattleMgr.SendBattleOverMsg
    BattleMgr.SendBattleOverMsg=function(msg,...)
      if pending.save and BattleData.simulate and not BattleMgr.isPlayback and BattleData.stageType==7
          and BattleData.battleUid==pending.seq and msg.seqId==pending.seq and not msg.abort
          and msg.battleData and msg.battleData.initData==BattleData.savedInitData
          and msg.battleData.totalFrame==BattleControl.curFixedFrame and BattleScene.IsBattleOver() then
        local save=pending.save
        pending.save=nil
        local ok,saved=pcall(save,msg.battleData)
        if not (ok and saved) and shared.trace then shared.trace("encounter-practice-save-failed") end
      end
      return send(msg,...)
    end
  end
  pending.seq=init.seqId
  pending.save=function(data)
    if session.encounterSeq~=init.seqId then return end
    local now=shared.clock:now()
    return session:transact("raid-practice:"..init.seqId,{seqId=init.seqId},function(p)
      local e=p.encounters
      if not e or e.day~=day or shared.clock:key("day",now)~=day or not e.raid.started
          or init.stageId~=raidStages(e)[e.raid.difficulty] then return nil,INVALID end
      local copyData=copy(data)
      copyData.initData=nil
      e.raid.practice={init=init,data=copyData,win=BattleScene.IsBattleWin()==true,stamp=now}
      return {seqId=init.seqId}
    end)
  end
end
local function bindBattles(replies,p,e,write,shared)
  local before,after,read=replies.PrepareBattleReq,replies.ChallengeStageReq,replies.GetBattleRecordReq
  write("PrepareBattleReq",function(draft,req,s,allocate,now,state)
    return start(draft,req,s,allocate,now,state,shared)
  end,nil,function(row) return {initData=shared.battle.expand(row.init),initMd5=""} end)
  local prepare=replies.PrepareBattleReq
  replies.PrepareBattleReq=function(req,ctx)
    if not rules.features[req.sceneType] then return before(req,ctx) end
    local r,code,done,saved=prepare(req,ctx)
    if r and not saved.replayed then
      ctx.session.encounterSeq=r.initData.seqId
      if r.initData.simulate then watchPractice(saved.receipt.result.init,ctx.session,shared,e.day) end
    end
    return r,code,done,saved
  end
  local incoming
  local function project(row,profile) return complete(row,profile,shared) end
  write("ChallengeStageReq",function(_,key,s,_,now,state)
    if pvp(key.sceneType) then return pvpFinish(state,key,s,now,shared) end
    return bossFinish(state,incoming,key,s,now,shared)
  end,nil,project)
  local finish=replies.ChallengeStageReq
  replies.ChallengeStageReq=function(req,ctx)
    if not rules.features[req.sceneType] then return after(req,ctx) end
    if req.abort~=nil and type(req.abort)~="boolean" then return nil,INVALID end
    local key={seqId=req.seqId,stageId=req.stageId,sceneType=req.sceneType,abort=req.abort==true}
    if pvp(req.sceneType) then
      local active=e.active
      local init=active and active.init
      if not init or ctx.session.encounterSeq~=req.seqId or init.seqId~=req.seqId or init.stageId~=req.stageId
          or init.sceneType~=req.sceneType or req.abort or not req.battleData or not req.battleData.initData
          or req.battleData.initData.seqId~=req.seqId then return nil,INVALID end
      local data=req.sceneType==5 and ArenaData or FriendData
      intercept(data,req.seqId,function(cached)
        local result,code=finish(key,{session=ctx.session,sequence=ctx.sequence,now=shared.clock:now()})
        if not result then
          if shared.trace then shared.trace("encounter-finish-rejected "..tostring(code)) end
          if FloatTipsUtil then FloatTipsUtil.ShowWarnTips("本场结果未保存，请重新进入") end
          return cached
        end
        return result
      end)
      return complete({init=init,win=false,data={}},p,shared)
    end
    incoming=req
    local response,reason,done,saved=finish(key,ctx)
    incoming=nil
    if req.sceneType==7 and response and response.win and saved and not saved.replayed and shared.trials then
      local completed=done
      done=function()
        if completed then completed() end
        shared.trials.watchVictory(ctx.session,response)
      end
    end
    return response,reason,done,saved
  end
  replies.GetBattleRecordReq=function(req,ctx)
    for _,list in ipairs({e.arenaRecords,e.friendRecords,{e.raid.last},{e.world.last},{e.raid.practice}}) do
      for _,row in ipairs(list) do
        if row.init.seqId==req.battleUid then
          return {record={battleUid=req.battleUid,battleSeqId=req.battleUid,uin=p.actor.uin,
            targetId=row.init.stageId,sceneType=row.init.sceneType,win=row.win,stamp=row.stamp,
            data=require("pb").encode("BattleCompleteData",shared.battle.complete(row))}}
        end
      end
    end
    if read then return read(req,ctx) end
    return nil,INVALID
  end
end

function Encounters.bind(replies,p,write,json,shared)
  local e=p.encounters
  if not e then
    local view=copy(p)
    Encounters.settle(view,shared,shared.clock:now())
    e=view.encounters
  end
  local function register(name,fn,scene,project)
    write(name,function(draft,req,s,allocate,now)
      if (draft.clock and now<draft.clock.seen) or (scene and not enabled(draft,scene)) then return nil,INVALID end
      Encounters.settle(draft,shared,now)
      return fn(draft,req,s,allocate,now,draft.encounters)
    end,nil,project)
  end
  bindBosses(replies,p,e,register,shared)
  bindArena(replies,p,e,register,shared)
  bindForms(replies,p,e,register,shared)
  bindBattles(replies,p,e,register,shared)
end

function Encounters.sync(_,name,push,saved)
  if name=="ChallengeStageReq" and not saved.replayed and saved.receipt.result.notify then
    push("BossChallengeHighScoreNotify",saved.receipt.result.notify)
  end
end
function Encounters.refresh(replies,now,push)
  if ArenaData and ArenaData.Info then push("ArenaGetAllRsp",replies.ArenaGetAllReq({},{now=now})) end
  if RaidBossData then push("GetBossInfoRsp",replies.GetBossInfoReq({},{now=now})) end
  if WorldBossData then push("GetWorldBossAllInfoRsp",replies.GetWorldBossAllInfoReq({},{now=now})) end
end

local function validRounds(list,score,json)
  local total,used=0,{}
  if #list>3 then return false end
  for _,round in ipairs(list) do
    if not json.isObject(round) or not int(round.score) or not json.isObject(round.cardList)
        or not next(round.cardList) then return false end
    total=total+round.score
    for key,id in pairs(round.cardList) do
      if not int(tonumber(key),1) or not int(id,1) or used[key] then return false end
      used[key]=true
    end
  end
  return total==score
end
local function validUnits(list,json)
  if not json.isArray(list) then return false end
  local seen={}
  for _,u in ipairs(list) do
    if not json.isObject(u) or not int(u.id,1) or not int(u.pos,1) or seen[u.pos]
        or not int(u.maxHp,1) or not int(u.hp,0,u.maxHp) then return false end
    seen[u.pos]=true
  end
  return true
end
local function validRecord(row,json,scene)
  if not json.isObject(row) or not int(row.stamp) or not json.isObject(row.init) then return false end
  local init=row.init
  if not rules.features[init.sceneType] or not int(init.seqId,1) or not int(init.stageId)
      or not json.isObject(init.actorLeft) or not json.isObject(init.actorRight)
      or not validUnits(init.actorLeft.unitList,json) or #init.actorLeft.unitList==0
      or not validUnits(init.actorRight.unitList,json) then return false end
  if pvp(init.sceneType) and (not json.isObject(row.opponent) or row.opponent.uin~=init.actorRight.uin
      or #init.actorRight.unitList==0) then return false end
  return scene==nil or (scene==init.sceneType and type(row.win)=="boolean"
    and json.isObject(row.data) and int(row.data.totalFrame))
end
local function validForm(f,json,owned)
  if not json.isObject(f) or not json.isObject(f.cardUid2Pos) or not next(f.cardUid2Pos)
      or not json.isArray(f.burstOrderSetting) or not int(f.leaderCardId) then return false end
  local used={}
  for key,pos in pairs(f.cardUid2Pos) do
    if not owned[key] or not int(pos,1) or used[pos] then return false end
    used[pos]=true
  end
  for _,group in ipairs(f.burstOrderSetting) do
    if not json.isObject(group) or not int(group.job,1) or not json.isArray(group.cardList) then return false end
    for _,uid in ipairs(group.cardList) do
      if not int(uid,1) or not f.cardUid2Pos[tostring(uid)] then return false end
    end
  end
  return true
end
local function validRaid(r,json)
  if not json.isObject(r) or not int(r.difficulty,1,9) or not int(r.best)
      or not int(r.bestDiff,0,9) or not int(r.total) or type(r.started)~="boolean"
      or not int(r.normal,0,rules.raidAttempts) or not int(r.hard,0,rules.raidAttempts)
      or not json.isArray(r.rewardStages) or not json.isArray(r.rounds) or not json.isArray(r.bestRounds)
      or not json.isArray(r.states) then return false end
  if not validRounds(r.rounds,r.total,json) or not validRounds(r.bestRounds,r.best,json)
      or not validUnits(r.states,json) or (not r.started and (#r.rounds>0 or #r.states>0 or r.paid))
      or (r.practice and (not validRecord(r.practice,json,7) or r.practice.init.simulate~=true))
      or (r.last and not validRecord(r.last,json,7)) then return false end
  local seen={}
  for _,id in ipairs(r.rewardStages) do
    if not int(id,1) or seen[id] then return false end
    seen[id]=true
  end
  return true
end

local function validWorld(w,json)
  if not json.isObject(w) or not int(w.best,0,rules.maxDamage) or not int(w.count)
      or not int(w.fetched,0,math.min(w.count,rules.worldAwards))
      or (w.last and not validRecord(w.last,json,34)) then return false end
  if w.best>0 and (not json.isObject(w.formation) or w.formation.damage~=w.best
      or not json.isArray(w.formation.cardInfoList) or #w.formation.cardInfoList==0) then return false end
  return true
end

local function validHistory(history,limit,check,json)
  if history==nil then return true end
  if not json.isObject(history) then return false end
  for key,row in pairs(history) do
    if not int(tonumber(key),1,limit) or not check(row,json) then return false end
  end
  return true
end

local function validChoice(raid,world)
  return (raid==nil or raid==0 or int(raid,50003062,50003066))
    and (world==nil or int(world,0,3))
end

function Encounters.valid(p,json)
  local picks=p.localBossPick
  if picks~=nil and (not json.isObject(picks) or not validChoice(picks.raid,picks.world)
      or not contains({0,4,28,29},picks.war or 0)) then return false end
  local e=p.encounters
  if e==nil then return true end
  if not json.isObject(e) or e.schema~=1 or not int(e.history) or math.type(e.week)~="integer"
      or math.type(e.day)~="integer" or not json.isObject(e.forms) or not json.isObject(e.defense)
      or not json.isArray(e.arenaRecords) or not json.isArray(e.friendRecords)
      or not json.isObject(e.raid) or not json.isObject(e.world) or not json.isObject(e.arena) then return false end
  local a,r,w=e.arena,e.raid,e.world
  if not int(a.rank,1,rules.opponents+1) or not int(a.high,1,3000) or not int(a.refresh)
      or not int(a.left) or not int(a.buys) or not int(a.nextFight) or not json.isArray(a.rewardList)
      or math.type(a.season)~="integer" or type(a.played)~="boolean" or not json.isArray(a.rewardList)
      or not validChoice(e.raidPick,e.worldPick) or not validRaid(r,json) or not validWorld(w,json)
      or not validHistory(e.raidHistory,66,validRaid,json) or not validHistory(e.worldHistory,9,validWorld,json)
      or (e.active and not validRecord(e.active,json)) then return false end
  for scene,list in pairs({[5]=e.arenaRecords,[81]=e.friendRecords}) do
    if #list>rules.reports then return false end
    for _,row in ipairs(list) do if not validRecord(row,json,scene) then return false end end
  end
  local owned={}
  for _,card in ipairs(p.cards) do owned[tostring(card.cardUid)]=true end
  for scene,f in pairs(e.forms) do
    if not rules.features[tonumber(scene)] or not validForm(f,json,owned) then return false end
  end
  for mode,f in pairs(e.defense) do
    if (mode~="0" and mode~="1") or not validForm(f,json,owned) or not int(f.arenaMapId,1)
        or not json.isObject(f.buildUid2Pos) then return false end
  end
  local seen={}
  for _,id in ipairs(a.rewardList) do
    if not int(id,1) or seen[id] then return false end
    seen[id]=true
  end
  return true
end
return Encounters
