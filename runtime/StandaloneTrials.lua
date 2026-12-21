-- Dispatch progression and post-victory UI recovery for local trials.
local Trials={}
local function cfg(t,id)
  if math.type(id)=="integer" and id>0 then return TableData.GetConfig(id,t,true) end
end
local function contains(rows,id)
  for _,v in ipairs(rows or {}) do if v==id then return true end end
end

local function drops(items,json)
  local rows=json.array()
  for i,v in ipairs(items) do rows[i]={item=v,changeItem=json.array()} end
  return rows
end

local function dispatch(p)
  local d=p.dispatch or {groups={},level=1,exp=0}
  local groups={}
  for id in pairs(TableData.GetTable("BaseDispatchTeam")) do
    -- A returned group is always a live dispatch. An empty placeholder
    -- makes ExploreAFKWindow try to display a completed reward with id 0.
    local live=d.groups[tostring(id)]
    if live then groups[#groups+1]=live end
  end
  table.sort(groups,function(a,b)return a.groupId<b.groupId end)
  return {groups=groups,level=d.level,exp=d.exp}
end

local function startDispatch(p,req,shared,allocate,now)
  local team=cfg("BaseDispatchTeam",req.groupId)
  local reward=cfg("BaseDispatchReward",req.rewardId)
  local d=p.dispatch or {groups={},level=1,exp=0}
  local key=tostring(req.groupId)
  if p.actor.level<30 or not team or not reward or not contains(team.dispatch_reward,reward.group_id)
      or d.groups[key] or d.level<team.dispatch_level or d.level<reward.level_range[1]
      or d.level>=reward.level_range[2] or type(req.cards)~="table" or #req.cards~=#team.job_num then
    return nil,"DISPATCH_INVALID"
  end
  local available,needed={},{}
  for _,card in ipairs(p.cards) do available[card.cardId]=card end
  for _,active in pairs(d.groups) do
    for _,id in ipairs(active.cards) do available[id]=nil end
  end
  for _,job in ipairs(team.job_num) do needed[job]=(needed[job] or 0)+1 end
  for _,id in ipairs(req.cards) do
    local card=available[id]
    local base=card and cfg("BaseCard",id)
    if not base or (needed[base.type] or 0)<=0 or
        (card.level<team.card_level and card.quality<team.quality_level) then return nil,"DISPATCH_INVALID" end
    available[id]=nil
    needed[base.type]=needed[base.type]-1
  end
  local extra=req.extraPos or 0
  local state={groupId=team.id,cards=req.cards,rewardId=reward.id,overStamp=now+reward.time*60,isExtra=extra~=0}
  if extra~=0 then
    local price=reward.exadd_cost and reward.exadd_cost[extra]
    if not price then return nil,"DISPATCH_INVALID" end
    local costs=shared.rewards.append({price})
    local paid,err=shared.wallet.apply(p,costs,{},shared,allocate,now)
    if not paid then return nil,err end
    state.cost=costs[1]
  end
  d.groups[key]=state
  p.dispatch=d
  return {groups=dispatch(p).groups}
end

local function finishDispatch(p,req,shared,allocate,now,cancel)
  local d,key=p.dispatch,tostring(req.groupId)
  local state=d and d.groups[key]
  if not state or p.actor.level<30 then return nil,"DISPATCH_INVALID" end
  local row=cfg("BaseDispatchReward",state.rewardId)
  local out={}
  if cancel then
    if state.overStamp<=now then return nil,"DISPATCH_INVALID" end
    if state.cost then
      local items,err=shared.rewards.apply(p,{}, {state.cost},shared,allocate,now)
      if not items then return nil,err end
      out.returnItem=items[1]
    end
  else
    if state.overStamp>now then return nil,"DISPATCH_EARLY" end
    local grants=shared.rewards.append(row.reward)
    if state.isExtra then shared.rewards.append(row.exadd_reward,grants) end
    local items,err=shared.rewards.apply(p,{},grants,shared,allocate,now)
    if not items then return nil,err end
    out.drops=drops(items,shared.json)
    for _,v in ipairs(grants) do
      if v.itemId==21000022 then d.exp=d.exp+v.count end
    end
    while cfg("BaseDispatchLevel",70074001+d.level) do
      local n=cfg("BaseDispatchLevel",70074000+d.level).next_exp
      if not n or n<=0 or n>d.exp then break end
      d.level,d.exp=d.level+1,d.exp-n
    end
    out.level,out.exp=d.level,d.exp
  end
  d.groups[key]=nil
  out.groups=dispatch(p).groups
  return out
end

-- The raid result is already committed when the D415 client opens the
-- victory panel. If its transition gets lost during a burst, retry only
-- presentation. Never dispatch another stage request or apply rewards.
function Trials.watchVictory(session,result)
  local init=result.battleData and result.battleData.initData
  if not init or init.sceneType~=7 or not result.win or not UpdateManager then return end
  local start=CS.UnityEngine.Time.realtimeSinceStartup
  local retried=false
  local function check()
    if not session:isCurrent() or not BattleData or BattleData.battleUid~=init.seqId
        or BattleData.stageId~=init.stageId or BattleData.stageType~=7 or BattleData.simulate
        or BattleMgr.isPlayback or not BattleControl.isOver
        or not UIMgr:IsWindowOpen(WinResConfig.BattleUIWindow.name) then return true end
    local elapsed=CS.UnityEngine.Time.realtimeSinceStartup-start
    local panel=WinResConfig.BattleFinishWindow.name
    if elapsed>=12 then
      -- A panel can also be registered without ever reaching OnShown.
      -- Use the normal exit path for a completed fight in that case.
      if UIMgr:IsWindowOpen(panel) then UIMgr:CloseWindow(panel) end
      BattleMgr.CloseBattle()
      BattleData.Clear()
      FloatTipsUtil.ShowWarnTips("首领战胜利已保存，可在关卡页面领取奖励")
      return true
    end
    if elapsed>=4 and not retried and not UIMgr:IsWindowOpen(panel) then
      retried=true
      pcall(BattleMgr.OpenFinishWindow,result)
    end
  end
  local function poll()
    local ok,done=pcall(check)
    if not ok or done then UpdateManager.RemoveUpdateHandler(poll) end
  end
  UpdateManager.AddUpdateHandler(poll)
end

function Trials.bind(r,p,write,json,shared)
  r.GetDispatchInfoReq=function() return dispatch(p) end
  write("StartDispatchInfoReq",function(d,q,_,alloc,now)
    return startDispatch(d,q,shared,alloc,now)
  end)
  for _,name in ipairs({"CancelDispatchInfoReq","RewardDispatchInfoReq"}) do
    write(name,function(d,q,_,alloc,now)
      return finishDispatch(d,q,shared,alloc,now,name=="CancelDispatchInfoReq")
    end)
  end
end
return Trials
