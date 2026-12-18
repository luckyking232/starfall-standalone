local root,step=table.unpack(arg)
package.path=root.."/refs/?.lua;.local/reference/?.lua;runtime/?.lua;"..package.path
local E=require("StandaloneEncounters")
local Clock=require("StandaloneClock")
local json=require("StandaloneJson")
local Bootstrap=require("StandaloneBootstrap")
local Store=require("PackedStore")
local Growth=require("StandaloneGrowth")
local now=1780884000
local shared={json=json,clock=Clock.new{now=function() return now end},clockModule=Clock,
  encounters=E,teams=require("StandaloneTeams"),battle=require("StandaloneGuildBattle"),
  badges=require("StandaloneBadges"),mail=require("StandaloneMail"),wallet=require("StandaloneWallet"),
  items=require("StandaloneItems"),rewards=require("StandaloneRewards"),energy={settle=function() return true end},
  social={friend=function(_,id) if id==91000001 then return {uin=id,name="NPC",level=20} end end}}
shared.card=function(p,id) return Growth.card(p,id,shared) end
local parser=require("Protoc")
local pb
pb,package.loaded.Protoc=dofile("tests/lua/music_host_pb.lua")(parser.new())
package.loaded.pb=pb
Proto=require("Proto")
package.loaded.Protoc:load(Proto.Schema)
pb.option("use_default_values")
TableData=require("TableData")
require("CardData")
require("BattleData")
function SimpleCopy(t) local u={} for k,v in pairs(t) do u[k]=v end return u end
function Split(t,s) local u={} for x in t:gmatch("[^"..s.."]+") do u[#u+1]=x end return u end
function MergeTable(t,src)
  for id,v in pairs(src) do
    if not t[id] then t[id]=v else
      t[id].value=t[id].value+v.value
      t[id].valuePer=t[id].valuePer+v.valuePer
    end
  end
end
GetAddAttrList=dofile("tests/lua/host_attributes.lua")
BATTLE_CAMP_FLAG={LEFT=1,RIGHT=2}
ATTR_ENUM={max_hp=ProtoEnum.ATTR_ID.MAX_HP}
BATTLE_CONFIG_ENUM={FIXED_FPS=30}
BattleMgr={isBattleServer=true,isPlayback=false,SendBattleOverMsg=function(req) return req.win end}
BattleControl={curFixedFrame=30}
local win,over,partial=true,true,false
local units={}
BattleScene={IsBattleWin=function() return win end, IsBattleOver=function() return over end,
  GetAllUnit=function() return units end, GetSkillInfos=function() return {} end,
  GetArenaMapId=function() return BattleData.initData.mapId end}
ArenaData={GetChallengeStageRsp=function() return ArenaData.data end}
FriendData={GetChallengeStageRsp=function() return FriendData.data end}
local f=assert(io.open("config/local-seed.json","rb"))
local seed=json.decode(f:read("a"))
f:close()
seed.actor.level=40
if package.config:sub(1,1)=="\\" then
  local rename,n=os.rename,0
  os.rename=function(src,dst)
    if rename(src,dst) then return true end
    n=n+1
    assert(rename(dst,root.."/"..step..n))
    return rename(src,dst)
  end
end
local store=Store.new(root,json,seed,nil,E.valid)
local snapshot=assert(store:load())
local seq,session=0,{}
function session:transact(key,params,fn)
  return store:transact(snapshot.revision,key,params,fn,snapshot.session)
end
local function advance(t)
  now=t
  snapshot=assert(store:beginSession(snapshot.revision,now,function(p)
    assert(Clock.settle(p,shared.clock,now))
    E.settle(p,shared,now)
    return {}
  end))
end
local function call(name,req,fail,retry)
  seq=seq+1
  local replies={}
  Bootstrap.bind(replies,snapshot,json,{shared.teams,shared.battle,shared.mail,require("StandaloneShop"),E},shared)
  local r,code,after,saved=assert(replies[name],name)(req or {},{session=session,sequence=retry or seq,now=now})
  if fail then assert(not r and code,name) return end
  assert(r,name.." "..tostring(code))
  if saved then snapshot=saved end
  if retry then assert(saved.replayed) end
  if name~="QuickBossChallengeReq" then
    local resp=assert(Proto.MsgNameByID[Proto.MsgIdByName[name]+100000])
    r=pb.decode(resp,pb.encode(resp,r))
  end
  if after then after() end
  return r
end
local function prepare(scene,stage,uin,simulate,index,invalid)
  call("GetStagePrepareInfoReq",{sceneType=scene,stageId=stage,prepareStoreSceneType=scene})
  local map=TableData.GetConfig((scene==7 or scene==34) and 10710 or 30601,"BaseMap")
  local c=seed.cards[index or 1]
  local job=TableData.GetConfig(c.cardId,"BaseCard").type
  local pos
  for i,v in ipairs(map.role_site) do if (map.role_site_type[i] & (1 << (job-1)))~=0 then pos=v break end end
  local req={sceneType=scene,stageId=stage,prepareStoreSceneType=scene,arenaOpponentUin=uin,
    cardUid2Pos={[c.cardUid]=pos},leaderCardId=c.cardId,simulate=simulate}
  call("SaveStagePrepareInfoReq",req)
  if invalid then call("PrepareBattleReq",req,true) return end
  local init=call("PrepareBattleReq",req).initData
  assert(init.sceneType==scene and #init.actorLeft.unitList==1 and init.actorLeft.burstId==1001)
  BattleData.InitBattleData={initData=init}
  BattleData.InitData()
  assert(BattleData.battleUid==init.seqId)
  units={}
  for _,v in ipairs(BattleData.GetAllUnitData()) do
    local hp=v.hp or TableData.GetConfig(v.id,"BaseMonster").max_hp
    local final=v.camp==2 and (win and 0 or partial and hp//2 or hp) or hp
    units[#units+1]={originId=v.id,uid=v.uid,camp=v.camp,positionIndex=v.pos,damageRecord=1000,
      GetAttr=function() return hp end,GetHp=function() return final end}
  end
  assert(#units>1)
  return {seqId=init.seqId,stageId=init.stageId,sceneType=scene,win=win,
    battleData={initData=BattleData.savedInitData,totalFrame=30,totalDamage=999999999}}
end
local function boss() return call("GetBossInfoReq") end
local function world() return call("GetWorldBossAllInfoReq") end
local function arena() return call("ArenaGetAllReq") end
local function money(id) return shared.items.stack(snapshot.profile.items,id).count end
local function clone(t) return json.decode(json.encode(t)) end
if step=="reopen" then
  assert(#call("GetFriendFightRecordReq").records==1)
  assert(#call("ArenaGetRecordReq").records==1)
  assert(world().Info.formation.damage==5000)
  assert(#boss().rewardStages==1)
  advance(now+86400)
  assert(world().Info.fetchedDailyRewardCnt==0 and world().Info.formation.damage==5000)
  assert(arena().fightNum==5)
  advance(now+604800)
  assert(not world().Info.formation and boss().highScore==0)
  local count=#snapshot.profile.mail.mails
  assert(count==3,count)
  advance(now)
  assert(#snapshot.profile.mail.mails==count)
  local tokens=money(21000060)
  assert(#call("FetchMailAttachmentReq",{mailUid=0}).fetchedUidLst==3)
  assert(money(21000060)==tokens+15)
  assert(#call("FetchMailAttachmentReq",{mailUid=0}).fetchedUidLst==0)
  local opalBefore=money(21000001)
  call("BuyShopGoodsReq",{gridId=23010902,num=1})
  assert(money(21000001)==opalBefore+100 and money(21000060)==tokens+11)
  advance(1780884000+2*604800)
  local state=boss()
  local testDraft=clone(snapshot.profile)
  testDraft.encounters.arena.left=0
  snapshot=assert(store:save(testDraft,snapshot.revision))
  local opal=money(21000001)
  assert(call("ArenaResetFightNumReq").fightNum==5)
  assert(money(21000001)==opal-10)
  call("ArenaResetFightNumReq",{},true)
  assert(state.phase==3)
  call("StartBossChallengeReq")
  win,partial=false,true
  local first=prepare(7,state.curStage)
  call("ChallengeStageReq",first)
  local r=boss()
  assert(#r.challenge==1 and r.fighterCount==2 and r.bossHpCur<r.bossHpMax and r.bossHpCur>0)
  prepare(7,state.curStage,nil,false,1,true)
  win,partial=true,false
  local second=prepare(7,state.curStage,nil,false,2)
  assert(second.battleData.initData.actorRight.unitList[1].hp>0)
  call("ChallengeStageReq",second)
  assert(boss().curStage~=state.curStage and boss().fighterCount==2)
  local personal=call("GetBossRankActorRecordReq",{uin=seed.actor.uin})
  assert(#personal.challenges==2)
  local damaged=clone(snapshot.profile)
  damaged.encounters.raid.bestRounds[1].score=-1
  assert(not E.valid(damaged,json))
  damaged=clone(snapshot.profile)
  damaged.encounters.arenaRecords[1].init.actorRight.unitList[1].hp=-10
  assert(not E.valid(damaged,json))
  for week=1,66 do
    local d=clone(seed)
    local t=1780884000+604800*(week-1)
    E.settle(d,shared,t)
    local replies={}
    E.bind(replies,d,function() end,json,shared)
    for i=1,9 do
      d.encounters.raid.difficulty=i
      local info=replies.GetBossInfoReq()
      assert(info.phase==week and info.bossHpMax>0 and info.bossHpMax==info.bossHpCur)
    end
    d.encounters.raid.best=200
    d.encounters.world.best=100
    d.encounters.arena.played=true
    E.settle(d,shared,t+604800)
    assert(#d.mail.mails==3)
  end
  print("ENCOUNTERS_OK "..step)
  return
end
advance(now)
local b=boss()
assert(b.fighterCount==3 and b.curChapter==50003001 and b.bossHpMax>0)
call("RewardBossChallengeReq",{stage=b.curStage},true)
call("StartBossChallengeReq")
local sim=prepare(7,b.curStage,nil,true)
call("ChallengeStageReq",sim,true)
assert(BattleMgr.SendBattleOverMsg(sim))
snapshot=assert(store:load())
assert(snapshot.profile.encounters.raid.practice.init.seqId==sim.seqId)
assert(call("GetBattleRecordReq",{battleUid=sim.seqId}).record.battleUid==sim.seqId)
assert(boss().fighterCount==3 and boss().highScore==0)
call("GiveupBossChallengeReq",{stage=b.curStage})
call("StartBossChallengeReq")
local req=prepare(7,b.curStage)
over=false
call("ChallengeStageReq",req,true)
over=true
call("ChallengeStageReq",req)
call("ChallengeStageReq",req,nil,seq)
call("ChallengeStageReq",req,true)
assert(boss().curStage~=b.curStage and boss().highScore>0 and boss().fighterCount==2)
assert(#call("RewardBossChallengeReq",{stage=b.curStage}).rewards==2)
call("RewardBossChallengeReq",{stage=b.curStage},true)
call("QuickBossChallengeReq",{stage=b.curStage,count=3},true)
call("QuickBossChallengeReq",{stage=b.curStage,count=1})
assert(boss().fighterCount==1)
local top=call("GetBossTopRankReq",{index=1})
assert(#top.rankList==10 and #call("GetBossRankActorRecordReq",{uin=top.rankList[1].uin}).challenges>0)
local w=world()
local config=TableData.GetConfig(50700000+w.schedule.phase,"BaseWorldBoss")
local st=TableData.GetConfig(config.chapter_id,"BaseChapter").stages[1]
for _,n in ipairs({300,5000,800,400}) do
  req=prepare(34,st)
  assert(BattleData.worldBossId==config.id)
  BattleData.leftTotalDamage=n
  call("ChallengeStageReq",req)
end
assert(world().Info.leftDailyRewardCnt==3 and world().Info.formation.damage==5000)
assert(#call("FetchWorldBossDailyRewardReq").rewards==3)
call("FetchWorldBossDailyRewardReq",{},true)
assert(call("GetWorldBossRankReq",{startIndex=0}).damage==5000)
local a=arena()
local topArena=call("ArenaGetTopRankReq")
local front=call("GetWorldBossFormationReq",{targetUin=topArena.rankList[1].info.uin})
local firstCard=front.formation.cardInfoList[1]
assert(firstCard.level<=TableData.GetConfig(firstCard.cardId*1000+firstCard.quality,"BaseCardQualityUp").card_level_max)
call("ArenaGetRankRewardReq",{rewardId=50303018,rewardType=2},true)
call("ArenaResetFightNumReq",{},true)
local def=call("ArenaGetAllDefenseReq",{formationType=0}).defenseFormation
assert(def.arenaMapId==50301101 and def.cardUid2Pos[1])
def.leaderCardId=10000101
call("ArenaSetDefenseReq",{defenseFormation=def})
assert(call("ArenaGetAllDefenseReq",{formationType=0}).defenseFormation.leaderCardId==10000101)
assert(call("ArenaGetAllDefenseReq",{formationType=1}).defenseFormation.leaderCardId==0)
def.cardUid2Pos[1]=def.cardUid2Pos[2]
call("ArenaSetDefenseReq",{defenseFormation=def},true)
local stale=a.matchInfo.opponents[1]
call("ArenaGetOpponentFormationReq",{opponentRank=stale.rank})
call("ArenaGetMatchReq",{isRefresh=true})
call("GetStagePrepareInfoReq",{sceneType=5,stageId=stale.rank,prepareStoreSceneType=5},true)
a=arena()
local opponent=a.matchInfo.opponents[1]
local mirror=call("ArenaGetOpponentFormationReq",{opponentRank=opponent.rank})
assert(mirror.fightUin==opponent.info.uin and #mirror.formation.cardList>0)
local function pvp(scene,stage,uin,data)
  req=prepare(scene,stage,uin)
  req.win=false
  req.battleData={initData=BattleData.savedInitData}
  data.data=call("ChallengeStageReq",req)
  local response=data.GetChallengeStageRsp()
  assert(response.win==win)
  snapshot=assert(store:load())
  local record=call("GetBattleRecordReq",{battleUid=req.seqId}).record
  assert(record.win==win and #pb.decode("BattleCompleteData",record.data).unitDamage>0)
end
pvp(5,opponent.rank,mirror.fightUin,ArenaData)
assert(arena().fightNum==4 and arena().highRank==opponent.rank)
assert(#call("ArenaGetRankRewardReq",{rewardId=50303018,rewardType=2}).goods>0)
call("ArenaGetRankRewardReq",{rewardId=50303018,rewardType=2},true)
local coins=money(21000003)
call("ArenaRefreshFightCDReq")
assert(money(21000003)==coins-100)
call("ArenaRefreshFightCDReq",{},true)
call("GetFriendDefenceFormationReq",{opponentUin=42},true)
call("GetFriendDefenceFormationReq",{opponentUin=91000001})
win=false
pvp(81,nil,91000001,FriendData)
assert(arena().fightNum==4 and #call("GetFriendFightRecordReq").records==1)
print("ENCOUNTERS_OK "..step)
