-- A single-use handoff from the Android login window. Never deserialize a
-- server-supplied save envelope or copy a remote account/session identifier.
local Import = {}
local function uint(value, limit)
  assert(math.type(value) == "integer" and value >= 0 and value <= (limit or 2147483647))
  return value
end

local function id(value)
  assert(uint(value) > 0)
  return value
end

local function label(s)
  assert(type(s) == "string" and #s > 0 and utf8.len(s) and not s:find("[%c<>%[%]]") and #s <= 96)
  return s
end

local function config(name, key)
  return assert(TableData.GetConfig(id(key), name, true))
end

local function project(src, json, seed, validate, now, step)
  assert(json.isObject(src) and src.schema == 1)
  local function array(t)
    assert(json.isArray(t))
    return t
  end
  local function ids(t)
    local a = json.array()
    for i,v in ipairs(array(t)) do a[i] = id(v) end
    return a
  end
  local function map(t, omitZero)
    assert(json.isObject(t))
    local r = {}
    for key,n in pairs(t) do
      assert(tostring(id(tonumber(key))) == key)
      if uint(n,4294967295) > 0 or not omitZero then r[key] = n end
    end
    return r
  end
  local p = json.decode(json.encode(seed))
  local a, online = p.actor, src.actor
  assert(json.isObject(online))
  a.name = label(online.name)
  a.level = id(online.level)
  assert(a.level <= 60)
  a.exp, a.power = uint(online.exp), uint(online.power or 0)
  a.createStamp = uint(online.createStamp,4294967295)
  if a.createStamp == 0 then a.createStamp = now end
  a.loginDays = math.max(1,uint(online.loginDays or 1))
  a.birthday = uint(online.birthday or 0)
  local seq = 0
  local function uid() seq=seq+1; return seq end
  step("CARDS")
  local byId, faces = {}, {}
  p.cards = json.array()
  for i,c in ipairs(array(src.cards)) do
    local base = config("BaseCard", c.cardId)
    assert(not byId[c.cardId] and uint(c.grade) <= base.grade_max and uint(c.quality) <= base.quality_max)
    local cap = assert(TableData.GetConfig(c.cardId*1000+c.quality,"BaseCardQualityUp",true)).card_level_max
    assert(id(c.level) <= cap)
    local skills = map(c.skill2Level,true)
    for key,lv in pairs(skills) do
      local skill = config("BaseSkill",tonumber(key))
      assert(lv <= math.max(1,skill.max_level))
    end
    local row = {cardUid=uid(),cardId=c.cardId,grade=c.grade,quality=c.quality,level=c.level,exp=uint(c.exp),
      focus=c.focus==true,handBookReward=c.handBookReward==true,skill2Level=skills,
      fashionId=(c.fashionId or 0)~=0 and c.fashionId or base.fashion_id,ownFashionIds=map(c.ownFashionIds,true)}
    for key in pairs(row.ownFashionIds) do
      assert(config("BaseFashion",tonumber(key)).card_id==row.cardId)
      faces[tonumber(key)]=true
    end
    faces[base.fashion_id]=true
    p.cards[i],byId[row.cardId]=row,row
  end
  assert(#p.cards > 0)
  p.unboundFashions = {}
  for key,stamp in pairs(map(src.fashions,true)) do
    local fid=tonumber(key)
    local owner=byId[config("BaseFashion",fid).card_id]
    if owner then owner.ownFashionIds[key]=stamp; faces[fid]=true
    else p.unboundFashions[key]=stamp end
  end
  for _,c in ipairs(p.cards) do assert(faces[c.fashionId] and config("BaseFashion",c.fashionId).card_id==c.cardId) end
  a.faceId=faces[online.faceId] and online.faceId or p.cards[1].fashionId
  a.actorHead={fashionId=faces[online.portrait] and online.portrait or a.faceId}
  a.showFashionIds=json.array()
  a.showFashionIndex=1
  for _,f in ipairs(array(online.showFashionIds or json.array())) do
    if faces[f] and #a.showFashionIds < 5 then
      table.insert(a.showFashionIds,f)
      if a.faceId==f then a.showFashionIndex=#a.showFashionIds end
    end
  end
  if #a.showFashionIds==0 then a.showFashionIds[1]=a.faceId end

  step("ITEMS")
  local reserve={items=json.array(),sealAmplification={}}
  p.items=json.array()
  for _,r in ipairs(array(src.items)) do
    local expires=uint(r.expireStamp,4294967295)
    if uint(r.count,math.maxinteger)>0 and (expires==0 or expires>now) then
      if TableData.GetConfig(id(r.itemId),"BaseItem",true) then
        table.insert(p.items,{itemId=r.itemId,itemUid=uid(),uin=a.uin,count=r.count,expireStamp=expires})
      else
        -- Retired event items can remain in the online bag with no local BaseItem.
        table.insert(reserve.items,{itemId=r.itemId,count=r.count,expireStamp=expires})
      end
    end
  end
  step("BADGES")
  p.badges=json.array()
  for i,b in ipairs(array(src.badges)) do
    local levels=map(b.attributeLevels)
    local main=tostring(id(b.mainAttribute))
    if levels[main]==nil then levels[main]=uint(b.level) end
    for _,attr in ipairs(array(b.viceAttributes)) do
      local k=tostring(id(attr)); levels[k]=levels[k] or 0
    end
    p.badges[i]={uin=a.uin,badgeUid=uid(),badgeId=id(b.badgeId),level=uint(b.level),exp=uint(b.exp),
      mainAttribute=b.mainAttribute,viceAttributes=ids(b.viceAttributes),attributeLevels=levels,
      wearCardId=uint(b.wearCardId),locked=b.locked==true,isNew=b.isNew==true,costGold=uint(b.costGold),
      resetViceAttributeLevels=map(b.resetViceAttributeLevels)}
  end
  step("TEAMS")
  p.teams=json.array()
  for i,t in ipairs(array(src.teams)) do
    local k=id(t.teamId)
    local name=label(t.name~="" and t.name or "队伍"..k):gsub("%s","")
    p.teams[i]={uin=a.uin,teamId=k,name=name,cardIds=ids(t.cardIds)}
  end
  step("SEALS")
  p.seals={}
  for _,r in ipairs(array(src.sealWear)) do
    local key=tostring(id(r.job))
    assert(not p.seals[key])
    -- Live records can carry a nonzero amplification value even though
    -- feature 10214 is locked at level 999 in the frozen client.
    local amp=uint(r.bigSealAddUpLevel)
    if amp>0 then reserve.sealAmplification[key]=amp end
    p.seals[key]={sealIds=ids(r.sealIds),bigSealLevel=uint(r.bigSealLevel),
      bigSealQuality=uint(r.bigSealQuality),bigSealAddUpLevel=0}
  end
  if #reserve.items>0 or next(reserve.sealAmplification) then p.importReserve=reserve end
  step("STORY")
  for _,k in ipairs({"storyList","plotIdLst","storyMonsterIds","clickedStoryEventId"}) do p[k]=ids(src[k]) end
  p.cardEvents=json.array()
  for i,v in ipairs(array(src.cardEvents)) do
    assert(byId[v.cardId])
    p.cardEvents[i]={uin=a.uin,cardId=v.cardId,eventIds=ids(v.eventIds)}
  end
  step("MAINLINE")
  local s=array(src.scenes)[1]
  assert(#src.scenes==1 and s.sceneType==1)
  local chapter=config("BaseChapter",s.currentChapter)
  assert(chapter.type==1)
  local stage=uint(s.currentStage)
  local passed=stage==0 and #chapter.stages or nil
  for i,sid in ipairs(chapter.stages) do if sid==stage then passed=i-1;break end end
  assert(passed)
  -- Live scene summaries may return zero for totalPassed in later chapters.
  -- Count the same linked stages used by Mainline when clearing a stage.
  local prev=chapter.pre
  while prev and prev>0 do
    local row=config("BaseChapter",prev)
    assert(row.type==1 and (not row.pre or row.pre<prev))
    passed=passed+#row.stages
    prev=row.pre
  end
  local scene=p.scenes[1]
  scene.currentChapter,scene.currentStage=s.currentChapter,stage
  uint(s.totalPassed)
  scene.totalPassed=passed
  scene.rewardedChapter=uint(s.rewardedChapter or 0)
  scene.currentStageOpen=stage>0
  -- Recreate codec object markers for the same validation used on disk.
  step("PROFILE")
  p=json.decode(json.encode(p))
  assert(validate(p))
  return p
end

function Import.new(dir, json, seed, validate, show)
  local request,result=dir.."import.request",dir.."import.result"
  local serial,watch,active=0
  local api={}
  function api.cancel()
    if watch then UpdateManager.RemoveUpdateHandler(watch); watch=nil end
    active=nil
    os.remove(request);os.remove(result)
  end
  api.cancel()
  function api.start(done)
    api.cancel()
    serial=serial+1
    active=tostring(os.time()).."-"..serial
    local file=io.open(request,"wb")
    if not file then return done(nil,"STORAGE_ERROR") end
    local wrote=file:write(active)
    if not file:close() or not wrote then api.cancel();return done(nil,"STORAGE_ERROR") end
    local stamp=os.time()
    local nextTime=0
    watch=function()
      local now=os.time()
      if now<nextTime then return end
      nextTime=now+1
      local input=io.open(result,"rb")
      if not input and now-stamp<600 then return end
      local key=active
      local raw
      if input then raw=input:read(3145729); input:close() end
      api.cancel()
      if not input then return done(nil,"IMPORT_TIMEOUT") end
      if not raw or #raw>3145728 then return done(nil,"IMPORT_INVALID") end
      local ok,src=pcall(json.decode,raw)
      if not ok or not json.isObject(src) or src.request~=key then return done(nil,"IMPORT_INVALID") end
      if src.status=="cancelled" then return done(nil) end
      if src.status=="error" then return done(nil,"IMPORT_FAILED") end
      local section="ACTOR"
      local good,p=pcall(project,src,json,seed,validate,now,function(name) section=name end)
      if not good then return done(nil,"IMPORT_"..section) end
      done(p)
    end
    UpdateManager.AddUpdateHandler(watch)
    local ok=pcall(show)
    if not ok then api.cancel();return done(nil,"IMPORT_FAILED") end
  end
  return api
end
return Import
