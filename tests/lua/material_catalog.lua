-- Verify the original D415 category, map, buff, unit and reward lookups.
package.path=arg[1].."/?.lua;runtime/?.lua"
TableData,Proto=require("TableData"),require("Proto")
require("CardData")
require("BattleData")
local get=TableData.GetConfig
local d=require("StandaloneDungeons")
local battle=require("StandaloneGuildBattle")
BattleMgr={isBattleServer=true}
BATTLE_CAMP_FLAG={LEFT=1,RIGHT=2}
BATTLE_CONFIG_ENUM={FIXED_FPS=30}
function SimpleCopy(t)
  local out={}
  for k,v in pairs(t) do out[k]=v end
  return out
end
local stages,chapters,monsters=0,0,0
local seen={}
for _,group in pairs(TableData.GetTable("BaseDailyDungeon")) do
  local kind=group.type
  assert(get(group.feature_id,"BaseFeature").level==({5,5,9,7,7})[kind-10])
  for _,chapterId in ipairs(group.chapter_id) do
    chapters=chapters+1
    local chapter=get(chapterId,"BaseChapter")
    assert(chapter.type==kind and chapter.open_time=="2:1|2|3|4|5|6|0")
    for _,id in ipairs(chapter.stages) do
      local s=get(id,"BaseStage")
      assert(not seen[id] and s.chapter_id==chapterId and s.type==1 and s.chapter_type==kind)
      seen[id]=true
      assert(s.win_condition=="1" and s.sweep_type==1 and s.challenge_num==-1)
      assert(#s.monster_group_list==1 and s.first_reward[1]=="1:21000002:1")
      local drops=d.drops(s)
      assert(drops and #drops>0,id)
      for _,row in ipairs(drops) do assert(get(row.itemId,"BaseItem")) end
      local groupId=s.monster_group_list[1]
      local enemies=get(groupId,"BaseMonsterGroup")
      local expected={}
      for i,unit in ipairs(enemies.monster_list) do
        assert(get(unit,"BaseMonster") and not expected[enemies.monster_site[i]],unit)
        expected[enemies.monster_site[i]]=unit
      end
      local pos=get(s.map_id,"BaseMap").role_site[1]
      BattleData.InitBattleData={initData=battle.expand({
        seqId=id,stageId=id,sceneType=kind,mapId=s.map_id,limitFrame=0,
        quickBattle=false,simulate=false,specialBattleIndex=0,
        actorLeft={uin=10001,burstId=1001,unitList={{uin=10001,uid=1,id=10000101,pos=pos}}},
        actorRight={uin=0,unitList={},monsterGroupId=groupId}
      })}
      BattleData.InitData()
      assert(BattleData.burstLeft==1001 and BattleData.stageType==kind)
      for i,buff in ipairs(s.buff_list or {}) do assert(BattleData.buffList[i].preBuffId==buff) end
      local units=BattleData.GetAllUnitData()
      assert(#units==1+#enemies.monster_list)
      for i=2,#units do
        local u=units[i]
        assert(u.camp==2 and expected[u.pos]==u.id)
        expected[u.pos]=nil
        monsters=monsters+1
      end
      assert(not next(expected))
      stages=stages+1
    end
  end
end
assert(stages==61 and chapters==12 and monsters==421)
