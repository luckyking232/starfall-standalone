-- The installed client's GuideMgr owns presentation, listening and resumption.
-- Only explicitly created slots opt in. Opening a legacy save never starts a tutorial.
local Tutorial = {}

function Tutorial.create(profile, json)
  profile.guide = {schema=1,rows=json.array(),introPending=true}
end

function Tutorial.enabled(profile)
  return profile.guide ~= nil
end

local function positive(n) return math.type(n)=="integer" and n>0 end
local function flags(values)
  if type(values)~="table" or #values>16384 then return false end
  local size=0
  for i,n in pairs(values) do
    if not positive(i) or i>#values or math.type(n)~="integer" or n<0 or n>0x7fffffff then return false end
    size=size+1
  end
  return size==#values
end

function Tutorial.valid(p,json)
  if p.operateRecords then
    if not json.isObject(p.operateRecords) then return false end
    for k,v in pairs(p.operateRecords) do
      if not k:match("^[1-7]$") or not json.isArray(v) or not flags(v) then return false end
    end
  end
  local info=p.guide
  if info==nil then return true end
  if not json.isObject(info) or info.schema~=1 or not json.isArray(info.rows) then return false end
  if info.introPending~=nil and type(info.introPending)~="boolean" then return false end
  local seen={}
  for _,r in ipairs(info.rows) do
    if not json.isObject(r) or not positive(r.guideId) or seen[r.guideId]
        or not positive(r.stamp) or not json.isArray(r.steps) or #r.steps==0 then return false end
    seen[r.guideId]=true
    local steps={}
    for _,step in ipairs(r.steps) do
      if not positive(step) or steps[step] then return false end
      steps[step]=true
    end
  end
  return true
end

local function belongs(id,step)
  if not positive(id) or not positive(step) then return false end
  local row=TableData.GetConfig(id,"BaseGuideProcess",true)
  if not row then return false end
  for i=1,10 do
    if step==row["key"..i] then return true end
    for _,suffix in ipairs({"","_"}) do
      local list=row["step"..i..suffix]
      if type(list)=="table" then
        for _,s in ipairs(list) do if step==s then return true end end
      end
    end
  end
  return false
end

-- PlayPrologue checks an account preference. All offline slots share the
-- same account, so isolate that one preference without clearing any others.
local hooked,opening
local function startIntro(p)
  opening=false
  local prefs=PlayerPrefsUtil
  if not prefs or not PLAYER_PREF_ENUM or not PLAYER_PREF_ENUM.PROLOGUE_COMPLETE then return false end
  if not p.guide or not p.guide.introPending then return false end
  if hooked~=prefs then
    local get,set,key=prefs.GetString,prefs.SetString,PLAYER_PREF_ENUM.PROLOGUE_COMPLETE
    prefs.GetString=function(k,...)
      if k==key and opening then return "" end
      return get(k,...)
    end
    prefs.SetString=function(k,...)
      if k==key and opening then return end
      return set(k,...)
    end
    hooked=prefs
  end
  opening=true
  return true
end

function Tutorial.bind(replies,p,write,json,shared)
  local login=replies.EnterGameReq
  replies.EnterGameReq=function(req,context)
    local data=login(req,context)
    if startIntro(p) then data.actorExist=false;data.actor=nil end
    return data
  end
  -- The stock login callback sends this only after the non-skippable CG.
  -- Reuse the allocated actor. The completion receipt carries no device data.
  write("CreateActorReq",function(draft)
    if not draft.guide or not draft.guide.introPending then return nil,"GUIDE_INVALID" end
    draft.guide.introPending=false
    return {actor=draft.actor}
  end,function(profile)
    opening=false
    if SettingUtil then SettingUtil.ParseSetting(profile.settings) end
  end)
  -- OprRecordUtil tracks discovery flags, including the first guided fight.
  -- The client sends each category's full replacement, including empty lists.
  replies.GetOperateRecordReq=function(req)
    local want,records={},json.array()
    for _,k in ipairs(req.opTypes or {}) do want[k]=true end
    for i=1,7 do
      local list=p.operateRecords and p.operateRecords[tostring(i)]
      if list and (not next(want) or want[i]) then
        records[#records+1]={uin=p.actor.uin,opType=i,values=list}
      end
    end
    return {records=records}
  end
  write("ReportOperateRecordReq",function(draft,req)
    if not positive(req.opType) or req.opType>7 or not flags(req.values) then return nil,"INVALID_SETTINGS" end
    local list=json.array()
    for i,v in ipairs(req.values) do list[i]=v end
    draft.operateRecords=draft.operateRecords or {}
    draft.operateRecords[tostring(req.opType)]=list
    return {}
  end)
  replies.GetGuideProgressReq=function()
    local rows=json.array()
    for _,r in ipairs(p.guide and p.guide.rows or {}) do
      rows[#rows+1]={uin=p.actor.uin,guideId=r.guideId,stamp=r.stamp,steps=r.steps}
    end
    return {finishedGuides=rows}
  end
  write("FinishGuideReq",function(draft,req,_,_,now)
    if not draft.guide or not belongs(req.guideId,req.step) then return nil,"GUIDE_INVALID" end
    local rows=draft.guide.rows
    local result={guideId=req.guideId,step=req.step}
    local target,stamp=nil,now
    for _,row in ipairs(rows) do
      stamp=math.max(stamp,row.stamp+1)
      if row.guideId==req.guideId then
        for _,step in ipairs(row.steps) do if step==req.step then return result end end
        target=row
      end
    end
    if not target then
      target={guideId=req.guideId,steps=json.array()}
      rows[#rows+1]=target
    end
    -- Several key steps can be committed in the same second. The resume
    -- code selects the latest stamp with a strict greater-than comparison.
    target.stamp=stamp
    target.steps[#target.steps+1]=req.step
    return result
  end)
end
return Tutorial
