-- T21: only the permanent nine-day "启程助力" activity. The guild has its
-- own ActorSignInReq and counter. No login grants or automatic catch-up.
local Sign = {}
local activityId, featureId, days = 70060410, 11101, 9

function Sign.valid(profile,json)
  local state = profile.initialSign
  return state == nil or (json.isObject(state)
    and math.type(state.count) == "integer" and state.count >= 1 and state.count <= days
    and math.type(state.lastDay) == "integer" and state.lastDay >= 0
    and json.isObject(profile.clock) and math.type(profile.clock.day) == "integer"
    and state.lastDay <= profile.clock.day)
end

local function unlocked(profile,shared)
  local feature = TableData.GetConfig(featureId,"BaseFeature")
  return shared.stagePassed(profile,feature.stageId)
end

local function row(profile,day)
  local state = profile.initialSign
  return {
    baseInfo={activityId=activityId,startStamp=profile.actor.createStamp or 0,endStamp=0},
    curDay=state and state.count or 0,
    isTodaySignIn=state ~= nil and state.lastDay >= day,
  }
end

local function grants(index)
  local activity = TableData.GetConfig(activityId,"BaseActivity")
  local kind = tonumber(activity.parameter)
  for _,step in pairs(TableData.GetTable("BaseActivityCheckIn")) do
    if step.type == kind and step.day == index then
      local result = {}
      for i,spec in ipairs(step.reward) do
        local id,n = spec:match("^1:(%d+):(%d+)$")
        if not id then return nil end
        result[i] = {tupleType=ProtoEnum.TUPLE_TYPE.ITEM,itemId=tonumber(id),count=tonumber(n)}
      end
      return result
    end
  end
end

function Sign.bind(replies,profile,write,json,shared)
  local previous = replies.GetActivityAllReq
  replies.GetActivityAllReq = function(request,context)
    local result = {}
    for k,v in pairs(previous(request,context)) do result[k] = v end
    -- Bootstrap reuses its empty read response. Never accumulate activities
    -- on repeated opens or erase an unrelated event owned by another module.
    local list = {}
    for _,entry in ipairs(result.signInAct) do
      if entry.baseInfo.activityId ~= activityId then list[#list+1] = entry end
    end
    if unlocked(profile,shared) then
      -- The client hides the entry at curDay 9. Keep that terminal row so
      -- SaveActivityData, which merges, also replaces the last pending entry.
      list[#list+1] = row(profile,shared.clock:day(context.now))
    end
    result.signInAct = list
    return result
  end

  write("ActivitySignInReq",function(draft,request,_,allocate,now)
    if request.activityId ~= activityId or not unlocked(draft,shared) then return nil,"SIGN_LOCKED" end
    local day,state = shared.clock:day(now),draft.initialSign
    if draft.clock.day > day then return nil,"SIGN_CLOCK" end
    if state and (state.count >= days or state.lastDay >= day) then return nil,"SIGN_CLAIMED" end
    local index = state and state.count+1 or 1
    local items = grants(index)
    if not items then return nil,"INVALID_ITEM" end
    local rewards,reason = shared.rewards.apply(draft,{},items,shared,allocate,now)
    if not rewards then return nil,reason end
    draft.initialSign = {count=index,lastDay=day}
    return {rewards=rewards}
  end,shared.refreshActivity,function(result,current)
    -- A retried receipt must not put yesterday's view back into the cache.
    return {rewards=result.rewards,signInAct=row(current,current.clock.day)}
  end)
end

return Sign
