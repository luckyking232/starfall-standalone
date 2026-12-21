-- Exercise every D415 branch and repeat, without any original client resources.
package.path="runtime/?.lua;"..package.path
local json=require("StandaloneJson")
local tables=json.decode(io.read("a"))
local function array(t)
  local out={}
  for key,v in pairs(t) do out[tonumber(key)]=v end
  return out
end
local categories,features={},{}
for i,fid in ipairs({10501,10502,10505,10503,10504}) do
  local id=50000200+i*100
  categories[id]={id=id,type=10+i,feature_id=fid,chapter_id={}}
  features[fid]={id=fid,level=({5,5,9,7,7})[i]}
end
for _,c in pairs(tables.BaseChapter) do
  c.stages=array(c.stages)
  table.insert(categories[c.id-c.id%100].chapter_id,c.id)
end
for _,g in pairs(categories) do table.sort(g.chapter_id) end
for _,s in pairs(tables.BaseStage) do
  for _,k in ipairs({"cost","next","first_reward","reward_show","drop_reward","monster_group_list"}) do
    if s[k] then s[k]=array(s[k]) end
  end
end
TableData={GetConfig=function(id,name)
  if name=="BaseItem" then return {id=id} end
  if name=="BaseDailyDungeon" then return categories[id] end
  if name=="BaseFeature" then return features[id] end
  return tables[name][tostring(id)]
end,GetTable=function(name)assert(name=="BaseDailyDungeon")return categories end}
ProtoEnum={TUPLE_TYPE={ITEM=1},SCENE_TYPE={MAIN_LINE=1}}
local d=require("StandaloneDungeons")
local f=assert(io.open("config/local-seed.json","rb"))
local p=json.decode(f:read("a"))
f:close()
local shared={json=json,items=require("StandaloneItems"),wallet=require("StandaloneWallet"),
  rewards=require("StandaloneRewards"),limits={}}
local now,serial=1797282000,500
local function allocate()serial=serial+1 return serial end
local function count(id)return shared.items.count(p.items,id,now) end
local function open(id,scene)
  return d.current(p,{stageId=id,sceneType=scene},now)
end
local function sweep(id)
  local draft=json.decode(json.encode(p))
  local h={}
  local function write(name,apply,_,project)
    h[name]=function(req)
      local result,reason=apply(draft,req,{},allocate,now)
      if not result then return nil,reason end
      p=json.decode(json.encode(draft))
      return project and project(result,p) or result
    end
  end
  d.bind(h,p,write,json,shared)
  require("StandaloneActivities").bind(h,p,write,json,shared)
  return h.SweepStageReq({stageId=id})
end
assert(not open(50130101,11) and not sweep(50130101))
p.actor.level=5
assert(open(50130101,11) and open(50130201,12))
assert(not open(50130101,12) and not open(50130401,14) and not open(50130501,15))
assert(not sweep(50130101) and not sweep(50110101) and not sweep(99999999))
p.actor.level=7
assert(open(50130401,14) and open(50130501,15) and not open(50130301,13))
assert(not open(50130551,15))
p.actor.level=60
assert(not open(50130102,11) and not open(50130506,15))
assert(open(50130554,15))
for _,v in ipairs(p.items) do if v.itemId==21000004 then v.count=8000 end end
local seen={}
local function victory(id)
  local st=tables.BaseStage[tostring(id)]
  local scene=st.chapter_type
  assert(open(id,scene)==st,id)
  local cost=tonumber(st.cost[1]:match(":(%d+)$"))
  local energy,crystals=count(21000004),count(21000002)
  local result={}
  assert(d.win(p,st,result,allocate,now,shared))
  assert(result.firstPass and result.info.stageId==id and #result.FirstItemDrops==1)
  local base={}
  for _,it in ipairs(result.itemDrops) do base[it.itemId]=it.count end
  for _,spec in ipairs(st.reward_show) do
    local resource=tonumber(spec:match("^2:1:(%d+):"))
    if resource then assert(base[resource] and base[resource]>0,id) end
  end
  assert(not base[21000002] and not base[21000005])
  assert(count(21000004)==energy-cost and count(21000002)==crystals+1)
  local repeatResult=assert(sweep(id))
  assert(#repeatResult.rewards==#result.itemDrops)
  for _,item in ipairs(repeatResult.rewards) do assert(base[item.itemId]==item.count) end
  assert(count(21000004)==energy-2*cost and count(21000002)==crystals+1)
  assert(d.valid(p,json))
  seen[id]=true
end
for _,id in ipairs({50130501,50130502,50130503,50130506}) do victory(id) end
assert(open(50130504,15) and not sweep(50130504))
for _,c in pairs(tables.BaseChapter) do
  for _,id in ipairs(c.stages) do if not seen[id] then victory(id) end end
end
assert(count(21000002)==61 and p.scenes[1].currentStage==50110101 and p.actor.exp==0)
local before=json.encode(p)
shared.limits[21000003]=function()return count(21000003) end
assert(not sweep(50130101) and before==json.encode(p))
shared.limits={}
for _,v in ipairs(p.items) do if v.itemId==21000004 then v.count=10 end end
assert(sweep(50130101) and count(21000004)==0)
assert(not sweep(50130101))
p.dungeons.cleared["50130101"].count=-1
assert(not d.valid(p,json))

-- Old full-progress slots only listed stages of the last completed map.
-- Both the earlier maps and that last one must still allow eligible sweeps.
p=json.decode(before)
p.dungeons=nil
local last={chapterId=50000706,stages=json.array()}
for _,id in ipairs(tables.BaseChapter["50000706"].stages) do
  last.stages[#last.stages+1]={stageId=id}
end
p.scenes[#p.scenes+1]={sceneType=15,unlocked=true,currentChapter=last.chapterId,
  currentStage=0,curChapterInfo=last}
assert(sweep(50130501) and sweep(50130551))
assert(p.dungeons.cleared["50130501"].count==2 and p.dungeons.cleared["50130551"].count==2)
assert(count(21000002)==61)
