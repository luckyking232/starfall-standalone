-- Daily meals use the same 05:00 day key, energy item and transaction as
-- recovery. The original window sends one ID, the schedule sends zero.
local Supply = {}

local function validId(id)
  return math.type(id)=="integer" and id>=70073101 and id<=70073104
end

function Supply.valid(profile, json)
  local state=profile.supply
  if state==nil then return true end
  if not json.isObject(state) or math.type(state.day)~="integer" or state.day<0
      or not json.isArray(state.claimed) or #state.claimed>4 then return false end
  local previous=0
  for _,id in ipairs(state.claimed) do
    if not validId(id) or id<=previous then return false end
    previous=id
  end
  return true
end

local function active(row, hhmm)
  for _,window in ipairs(row.time) do
    local from,to=window:match("^(%d%d%d%d):(%d%d%d%d)$")
    if from and tonumber(from)<=hhmm and hhmm<tonumber(to) then return true end
  end
  return false
end

local function claimed(profile, day)
  local state=profile.supply
  return state and state.day>=day and state.claimed or {}
end

local function claim(draft, request, allocate, now, shared)
  local clock,energy=shared.clock,shared.energy
  local day=clock:day(now)
  local id=request.rewardId
  local activity=TableData.GetConfig(70060605,"BaseActivity")
  if (id~=0 and not validId(id)) or (request.isRedeem~=nil and request.isRedeem~=false)
      or draft.actor.level<TableData.GetConfig(activity.type,"BaseFeature").level then
    return nil,"INVALID_SUPPLY"
  end
  if (draft.clock and draft.clock.day>day) or (draft.supply and draft.supply.day>day) then
    return nil,"SUPPLY_CLOCK"
  end
  local minute=((now+clock.timezone)%86400)//60
  local hhmm=(minute//60)*100+minute%60
  local used,ids={},shared.json.array()
  for _,old in ipairs(claimed(draft,day)) do
    used[old]=true
    ids[#ids+1]=old
  end
  if used[id] then return nil,"SUPPLY_CLAIMED" end
  local total=0
  for key,row in pairs(TableData.GetTable("BaseActivityVitGet")) do
    if validId(key) and (id==0 or id==key) and not used[key] and active(row,hhmm) then
      local item,n=row.reward[1]:match("^1:(%d+):(%d+)$")
      if tonumber(item)~=energy.ENERGY_ITEM or #row.reward~=1 or tonumber(n)<1 then
        return nil,"INVALID_SUPPLY"
      end
      total=total+tonumber(n)
      ids[#ids+1]=key
    end
  end
  if total==0 then return nil,"SUPPLY_UNAVAILABLE" end
  if shared.items.count(draft.items,energy.ENERGY_ITEM,now)>energy.overflow()-total then
    return nil,"ENERGY_OVERFLOW"
  end
  local grants={{tupleType=ProtoEnum.TUPLE_TYPE.ITEM,itemId=energy.ENERGY_ITEM,count=total}}
  local goods,reason=shared.rewards.apply(draft,{},grants,shared,allocate,now)
  if not goods then return nil,reason end
  table.sort(ids)
  draft.supply={day=day,claimed=ids}
  return {reward={{item=goods[1]}}}
end

function Supply.refreshHome()
  local event=WindowMsgEnum and WindowMsgEnum.Common and WindowMsgEnum.Common.E_MSG_DAILY_TASK_UPDATE
  local home=WinResConfig and WinResConfig.HomeWindow
  if event and home and UIMgr and UIMgr:IsWindowOpen(home.name) then
    UIMgr:SendWindowMessage(home.name,event)
  end
end

function Supply.bind(replies,profile,write,json,shared)
  replies.GetSupplyInfoReq=function(_,ctx)
    return {rewarded=claimed(profile,shared.clock:day(ctx.now))}
  end
  write("RewardSupplyReq",function(draft,request,_,allocate,now)
    return claim(draft,request,allocate,now,shared)
  end,function(current)
    -- ScheduleWindow needs the complete list. The reward listener appends it,
    -- so reconcile the local cache even if the waiter ignored a resend.
    if DailySupplyData then
      DailySupplyData.Clear()
      DailySupplyData.AddSupplies(claimed(current,current.clock.day))
    end
    Supply.refreshHome()
  end,function(result,current)
    return {reward=result.reward,rewarded=claimed(current,current.clock.day)}
  end)
end

return Supply
