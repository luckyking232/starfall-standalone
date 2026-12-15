-- Local test data only. No part of this generator ships in standalone.lua.
package.path = "runtime/?.lua;.local/reference/?.lua;" .. package.path
local json = require("StandaloneJson")
local Bootstrap = require("StandaloneBootstrap")
Proto, TableData = require("Proto"), require("TableData")
local tableOf = TableData.GetTable
local source = json.decode(io.read("a"))
assert(source.schema == 1, "expected a v1 template")
local p = source.profile or source
assert(Bootstrap.migrateLegacy(p,json) and Bootstrap.validProfile(p,json), "expected a local QA profile")
if p._store then
  assert(p._store.schema==1 and math.type(p._store.lastUid)=="integer" and p._store.lastUid>=0,
    "expected a v1 slot ledger")
end
local stats = {chapters=0, reviews=0}
local function sorted(set)
  local ids = json.array()
  for key in pairs(set) do ids[#ids+1] = key end
  table.sort(ids)
  return ids
end
local function collect(list)
  local keys = {}
  for _,key in ipairs(list or {}) do keys[key] = true end
  return keys
end

local levels = sorted(tableOf("BasePlayerLevelUp"))
p.actor.level, p.actor.exp = levels[#levels], 0
if p.actor.createStamp == 0 then p.actor.createStamp = 1796072400 end
stats.level = p.actor.level

local chapters, stages = tableOf("BaseChapter"), tableOf("BaseStage")
local main, cleared, plots = ProtoEnum.SCENE_TYPE.MAIN_LINE, {}, collect(p.plotIdLst)
local byType = {}
for _,scene in ipairs(p.scenes) do
  assert(not byType[scene.sceneType], "duplicate scene type")
  byType[scene.sceneType] = scene
end
-- Permanent campaign, tower and daily supplies. Do not manufacture event
-- periods, guild records, boss rotations, expedition or manor state.
for _,kind in ipairs({main,2,11,12,13,14,15}) do
  local selected = {}
  for id,chapter in pairs(chapters) do
    if chapter.type == kind then selected[id] = true end
  end
  local scene = byType[kind]
  if not scene then
    scene = {sceneType=kind,rewardedChapter=0}
    p.scenes[#p.scenes+1] = scene
  end
  local total, previous = 0,nil
  for _,id in ipairs(sorted(selected)) do
    local chapter = chapters[id]
    if kind==main or kind==2 then
      assert((chapter.pre or 0)==(previous or 0) and (not previous or chapters[previous].next==id))
    end
    for token in chapter.open_condition:gmatch("[^|]+") do
      local condition,value=token:match("^(%d+):(%d+)$")
      value=tonumber(value)
      assert((condition=="70020100" and value<=p.actor.level)
        or (condition=="70020200" and cleared[value]), "unmet chapter condition "..token)
    end
    for _,stageId in ipairs(chapter.stages) do
      local stage = assert(stages[stageId])
      assert(stage.chapter_id==id and stage.chapter_type==kind and not cleared[stageId])
      cleared[stageId],total = kind,total+1
      if kind==main and stage.story_id then plots[stage.story_id]=true end
    end
    previous = id
    if kind==main then stats.chapters=stats.chapters+1 end
  end
  local last = assert(chapters[previous])
  assert((last.next or 0)==0)
  -- SceneInfo specifies zero when all stages of currentChapter are done.
  -- Never invent a "next" stage or follow orphan rows without a chapter.
  scene.currentChapter,scene.currentStage,scene.totalPassed = last.id,0,total
  scene.unlocked,scene.inOpenTime,scene.currentStageOpen = true,true,false
  -- AdventureData.GetStageOpen compares against a stage ID, not its ordinal.
  local info = {chapterId=last.id,stages=json.array(),stageOpenProgress=last.stages[#last.stages]}
  for i,sid in ipairs(last.stages) do
    info.stages[i]={uin=p.actor.uin,stageId=sid,sceneType=kind,chapterId=last.id}
  end
  scene.curChapterInfo = info
  if kind==main then stats.stages,stats.lastStage=total,last.stages[#last.stages] end
end

plots[tableOf("BaseFixed")[70010018].int_value] = true
for _,chapter in pairs(tableOf("BaseStoryChapter")) do
  if chapter.type==1 then
    for _,key in ipairs(chapter.child_ids) do
      local row = assert(tableOf("BaseStory")[key])
      local required = tonumber(row.open_condition:match("^70020200:(%d+)$"))
      assert(cleared[required]==main, "unreachable review")
      for _,part in ipairs(row.story_ids) do plots[part]=true end
      stats.reviews=stats.reviews+1
    end
  end
end
for part in pairs(plots) do assert(tableOf("BasePlotPart")[part],"unconfigured plot") end
p.plotIdLst=sorted(plots)
stats.plots=#p.plotIdLst

-- Only gallery groups and albums present in this client. Discovery, payment
-- and dismissing NEW are separate facts, so keep all existing claim flags.
local story,monsters=collect(p.storyList),collect(p.storyMonsterIds)
for key,row in pairs(tableOf("BaseStoryCg")) do if row.type==1 then story[key]=true end end
for _,album in pairs(tableOf("BaseSoundChapter")) do
  for _,key in ipairs(album.child_ids) do
    assert(tableOf("BaseSound")[key])
    story[key]=true
  end
end
for key in pairs(tableOf("BaseStoryMonster")) do monsters[key]=true end
p.storyList,p.storyMonsterIds=sorted(story),sorted(monsters)
stats.gallery,stats.monsters=#p.storyList,#p.storyMonsterIds

local mode = arg[1]
if mode~="keep" then
  assert(mode=="all" or mode=="default")
  stats.roster = dofile("tools/progress_roster.lua")(p,json,{fashions=mode})
end
local floor = p._store and p._store.lastUid or 0
for _,row in ipairs(p.cards) do floor=math.max(floor,row.cardUid) end
for _,row in ipairs(p.items) do floor=math.max(floor,row.itemUid) end
for _,row in ipairs(p.badges) do floor=math.max(floor,row.badgeUid) end
-- A separate slot starts a separate operation history. Reserve every UID,
-- even for a template whose retired objects no longer appear in inventory.
p._store=nil
p=json.decode(json.encode(p))
assert(Bootstrap.validProfile(p,json))
for _,name in ipairs({"Members","Teams","Items","Energy","Growth","Badges","Story","Guild",
    "GuildBattle","Seals","Mail","Rewards","Shop","Passport","Purchase"}) do
  assert(require("Standalone"..name).valid(p,json),"invalid profile for "..name)
end
p._store={schema=1,lastUid=floor,lastAction=0,receipts=json.decode("{}"),slotName="全进度测试"}
io.write(json.encode({stats=stats,envelope={schema=1,revision=1,session=0,profile=p}}))
