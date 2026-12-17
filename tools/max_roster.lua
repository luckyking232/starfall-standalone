-- Desktop-only D415 fixture. Does not read or overwrite a player's saves.
package.path="runtime/?.lua;.local/reference/?.lua;"..package.path
local json=require("StandaloneJson")
Proto,TableData=require("Proto"),require("TableData")
local function config(name,id) return assert(TableData.GetConfig(id,name,true),name.." "..id) end
local f=assert(io.open("config/local-seed.json","rb"))
local p=json.decode(f:read("a"))
f:close()
local mode=assert(arg[1],"max or hold")
assert(mode=="max" or mode=="hold")
p.actor.level,p.actor.exp=60,0
p.actor.createStamp=os.time()-15*86400
local roster=dofile("tools/progress_roster.lua")(p,json,{fashions="all"})
local count=0
for _,row in ipairs(p.cards) do
  local base=config("BaseCard",row.cardId)
  row.grade,row.quality,row.exp=base.grade_max,base.quality_max,0
  row.level=config("BaseCardQualityUp",row.cardId*1000+row.quality).card_level_max
  assert(config("BaseCardLevelUp",base.grow_model_id*1000+row.level))
  row.skill2Level={}
  local function maximize(id)
    local cap=config("BaseSkill",id).max_level
    if cap>0 and not row.skill2Level[tostring(id)] then
      local skill=config("BaseSkillLevelUp",id*1000+cap)
      assert(row.quality>=(skill.need_quality_level or 0))
      row.skill2Level[tostring(id)]=cap
      count=count+1
    end
  end
  maximize(base.normal_skill)
  maximize(base.special_skill)
  maximize(base.burst_skill)
  if (base.leader_skill or 0)>0 then maximize(base.leader_skill) end
  for _,id in ipairs(base.grow_skill_ids or {}) do maximize(id) end
end
assert(#p.cards==107 and count==642)
p.seals={}
for _,job in pairs(TableData.GetTable("BaseSealJob")) do
  local rank=0
  while TableData.GetConfig(job.seal_big_id*1000+rank+1,"BaseSealBigQualityUp",true) do rank=rank+1 end
  local cap=config("BaseSealBigQualityUp",job.seal_big_id*1000+rank).level_max
  local row={sealIds=json.array(),bigSealLevel=cap,bigSealQuality=rank,bigSealAddUpLevel=0}
  if mode=="hold" then row.bigSealQuality=0; row.bigSealLevel=1 end
  for _,attr in ipairs(job.holes) do
    local best
    for _,v in pairs(TableData.GetTable("BaseSeal")) do
      if v.job==job.job and v.attr_type==attr and (not best or best.level<v.level) then best=v end
    end
    table.insert(row.sealIds,assert(best).id)
  end
  p.seals[tostring(job.job)]=row
end
local out=json.decode(json.encode(p))
assert(require("StandaloneBadges").valid(out,json))
for _,b in ipairs(out.badges) do assert(b.wearCardId==0) end
assert(require("StandaloneSeals").valid(out,json))
assert(require("StandaloneGrowth").valid(out,json))
out._store={schema=1,lastUid=roster.lastUid,lastAction=0,receipts={},
  slotName=mode=="max" and "满配测试" or "刻印长按验证",lastPlayed=os.time()+(mode=="hold" and 1 or 0)}
io.write(json.encode({schema=1,revision=1,session=0,profile=out}))
