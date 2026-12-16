-- Original D415 consumers, with no Unity scene, timers or persistent profile.
package.path = arg[1] .. "/?.lua;runtime/?.lua"
TableData = require("TableData")
Proto = require("Proto")
require("CardData")
require("BattleData")
require("PlotPlayData")
require("PlotPlayMgr")
local get = TableData.GetConfig
assert(get(1001,"BaseBurst").energy_max>0)
local battle = require("StandaloneGuildBattle")
BattleMgr = {isBattleServer=true}
BATTLE_CAMP_FLAG = {LEFT=1, RIGHT=2}
BATTLE_CONFIG_ENUM = {FIXED_FPS=30}
function SimpleCopy(t)
  local copy = {}
  for k,v in pairs(t) do copy[k] = v end
  return copy
end

local fights, monsters = 0, 0
local function checkFight(stage)
  assert(#stage.monster_group_list == 1 and not stage.op_story_id and not stage.ed_story_id)
  local groupId = stage.monster_group_list[1]
  local group = assert(get(groupId, "BaseMonsterGroup"))
  local expected = {}
  for i,id in ipairs(group.monster_list) do
    local pos = assert(group.monster_site[i])
    assert(not expected[pos] and get(id, "BaseMonster"), id)
    expected[pos] = id
  end
  local map = assert(get(stage.map_id, "BaseMap"))
  local start
  for _,pos in ipairs(map.role_site) do if pos == 303 then start = pos end end
  assert(start, stage.id)
  BattleData.InitBattleData = {initData=battle.expand({
    seqId=stage.id, stageId=stage.id, sceneType=1, mapId=stage.map_id,
    simulate=false, quickBattle=false, specialBattleIndex=0, limitFrame=0,
    actorLeft={uin=1, burstId=1001, unitList={{uin=1, uid=1, id=10000101, pos=start}}},
    actorRight={uin=0, unitList={}, monsterGroupId=groupId}
  })}
  BattleData.InitData()
  assert(BattleData.burstLeft==1001)
  local units = BattleData.GetAllUnitData()
  assert(BattleData.stageId == stage.id and #units == #group.monster_list + 1, stage.id)
  assert(units[1].camp == BATTLE_CAMP_FLAG.LEFT and units[1].id == 10000101)
  for i=2,#units do
    local unit = units[i]
    assert(unit.camp == BATTLE_CAMP_FLAG.RIGHT and expected[unit.pos] == unit.id, stage.id)
    expected[unit.pos] = nil
    monsters = monsters + 1
  end
  assert(not next(expected), groupId)
  fights = fights + 1
end

-- Drive the original next_dialog / section / next_part traversal. Complete
-- title windows immediately and record each part report before the callback.
local noop = function() end
local visible, starts, endings = false, 0, 0
WinResConfig = {PlotPlayWindow={name="plot"}, PlotPlayEditorWindow={name="editor"},
  PlotPlayStartWindow={name="start"}, PlotPlayEndWindow={name="end"}}
WindowMsgEnum = {PlotPlayWindow={}}
UIUtil = {ChangeLoginScreenEffectOut=noop}
SoundUtil = {StopCurMusic=noop}
UILayer = {}
UIMgr = {IsWindowOpen=function(_,name) return visible and name=="plot" end,
  SendWindowMessage=noop, CloseWindow=function() visible=false end, IsWindowInList=noop}
function OpenWindow(name, _, callback)
  if name == "plot" then visible=true return end
  if name == "start" then starts=starts+1 else endings=endings+1 end
  callback()
end
ActorData = {GetUin=function() return 1 end}
local plots, parts, sections, dialogs = 0, 0, 0, 0
local rewards = {[1040603007]=21150001, [1060201033]=21150002, [1060505018]=21150003}
-- These ten lines are listed by their sections but not on the D415 next_dialog path.
local unused = {[1090402013]=true, [1100401011]=true, [1100401017]=true, [1180401019]=true}
for i=1100304005,1100304010 do unused[i] = true end
local seen, cg = {}, {}
local function checkPlot(stage)
  local current, ended = stage.story_id, 0
  PlotPlayService = {FinishPlotReq=function(id)
    assert(id == current and not seen[id], id)
    seen[id] = true
    current = get(id, "BasePlotPart").next_part
    parts = parts + 1
  end}
  PlotPlayMgr.PlayPlot(current, nil, nil, function() ended=ended+1 end, nil, nil, PLOT_PLAY_TYPE.MAIN_LINE)
  while current do
    assert(current == PlotPlayData.GetCurPartId(), stage.id)
    local section = assert(get(PlotPlayData.GetCurSectionId(), "BasePlotSection"))
    sections = sections + 1
    for _,id in ipairs(section.dialog_ids) do
      assert(not seen[id], id)
      seen[id] = true
      local line = assert(get(id, "BasePlotDialog"))
      assert(not line.battle_script and not line.animation_path, id)
      local reward = get(id, "BasePlotReward", true)
      if id == PlotPlayData.GetCurDialogId() then
        if reward then
          assert(#reward.reward == 1 and reward.reward[1] == "1:" .. rewards[id] .. ":1", id)
          rewards[id] = nil
        end
        PlotPlayMgr.ChangeToNextPlot()
      else
        assert(unused[id] and not reward, id)
        unused[id] = nil
      end
      dialogs = dialogs + 1
    end
  end
  assert(ended == 1 and not visible, stage.id)
  plots = plots + 1
end

local chapters, cgStages = 0, 0
for _,chapter in pairs(TableData.GetTable("BaseChapter")) do
  if chapter.type == 1 then
    chapters = chapters + 1
    for _,id in ipairs(chapter.stages) do
      local stage = assert(get(id, "BaseStage"))
      assert(stage.chapter_id == chapter.id and stage.chapter_type == 1 and not seen[id], id)
      seen[id] = true
      if stage.type == 1 then
        checkFight(stage)
      else
        assert(stage.type == 3)
        checkPlot(stage)
      end
      local hasCG = false
      for _,entry in ipairs(stage.first_reward) do
        local key = tonumber(entry:match("^5:(%d+):1$"))
        if key then
          assert(key >= 70140001 and key <= 70140022 and not cg[key] and get(key, "BaseStoryCg"), key)
          cg[key], hasCG = id, true
        end
      end
      if hasCG then cgStages = cgStages + 1 end
    end
  end
end
assert(chapters == 25 and fights == 160 and monsters == 1176 and plots == 127)
assert(parts == 141 and sections == 601 and dialogs == 14051 and not next(rewards) and not next(unused))
assert(starts == 24 and endings == 25 and cgStages == 15)
for id=70140001,70140022 do assert(cg[id], id) end
print("CAMPAIGN_CATALOG_OK")
