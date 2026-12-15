-- Local personal details. Profile head, lobby illustration and slot name have
-- different owners. Never change one as a side effect of editing another.
local Player = {}
local months = {31,29,31,30,31,30,31,31,30,31,30,31}

local function uint(value)
  return math.type(value)=="integer" and value>=0
end

local function birthday(value)
  if not uint(value) then return false end
  local max,day = months[value//100],value%100
  return max~=nil and day>=1 and day<=max
end

local function displayList(profile,ids)
  if type(ids)~="table" then return false end
  local seen,count = {},0
  for index,id in pairs(ids) do
    if not uint(index) or index<1 or index>3 or not uint(id) or seen[id] then return false end
    for _,card in ipairs(profile.cards) do
      if card.cardId==id then seen[id]=true; break end
    end
    if not seen[id] then return false end
    count=count+1
  end
  return #ids==count
end

function Player.valid(profile,json)
  local actor,p = profile.actor,profile.playerProfile
  if not uint(actor.changeNameCount or 0) or (actor.birthday~=nil and actor.birthday~=0
      and not birthday(actor.birthday)) then return false end
  return p==nil or (json.isObject(p) and type(p.hideResource)=="boolean"
    and json.isArray(p.displayCards) and displayList(profile,p.displayCards))
end

local function state(draft,json)
  if not draft.playerProfile then
    local list=json.array()
    list[1]=draft.cards[1].cardId
    draft.playerProfile={displayCards=list,hideResource=false}
  end
  return draft.playerProfile
end

local function rename(draft,request,allocate,now,shared)
  if type(request.name)~="string" then return nil,"PLAYER_NAME" end
  local actor=draft.actor
  local name=request.name:gsub(" ",""):gsub("　","")
  local n=utf8.len(name)
  if not n or n<2 or n>12 or name:find("[%c%[%]<>]") or name==actor.name then
    return nil,"PLAYER_NAME"
  end
  local count=actor.changeNameCount or 0
  if count>=0x7fffffff then return nil,"COUNTER_EXHAUSTED" end
  if count>0 then
    local spec=TableData.GetConfig(70010010,"BaseFixed").array_value
    local id,amount=spec:match("^1:(%d+):(%d+)$")
    if not id then return nil,"INVALID_ITEM" end
    local cost={tupleType=ProtoEnum.TUPLE_TYPE.ITEM,itemId=tonumber(id),count=tonumber(amount)}
    local paid,code=shared.wallet.apply(draft,{cost},{},shared,allocate,now)
    if not paid then return nil,code end
  end
  actor.name,actor.changeNameCount=name,count+1
  return {}
end

local function headItem(profile,id,uid,kind,shared,now)
  local base=TableData.GetConfig(id,"BaseItem",true)
  if not base or base.type~=kind then return nil end
  for _,item in ipairs(profile.items) do
    if item.itemId==id and (uid==0 or item.itemUid==uid) and item.count>0
        and shared.items.available(item,now) then return item,base end
  end
end

local function ownsPortrait(profile,id)
  local fashion=TableData.GetConfig(id,"BaseFashion",true)
  if not fashion then return false end
  for _,card in ipairs(profile.cards) do
    if card.cardId==fashion.card_id then
      return TableData.GetConfig(card.cardId,"BaseCard").fashion_id==id
        or (card.ownFashionIds and card.ownFashionIds[tostring(id)]~=nil)
    end
  end
  return false
end

local function changeHead(profile,head,shared,now)
  if type(head)~="table" then return nil,"PLAYER_HEAD" end
  local fashion,icon=head.fashionId or 0,head.headId or 0
  local frame,uid=head.headRectId or 0,head.headRectItemUid or 0
  if not uint(fashion) or not uint(icon) or not uint(frame) or not uint(uid)
      or (fashion==0)==(icon==0) then return nil,"PLAYER_HEAD" end
  if fashion>0 and not ownsPortrait(profile,fashion) then return nil,"PLAYER_HEAD" end
  if icon>0 and not headItem(profile,icon,0,ProtoEnum.ITEM_TYPE.HEAD_ITEM,shared,now) then
    return nil,"PLAYER_HEAD"
  end
  local saved={fashionId=fashion,headId=icon}
  if frame>0 then
    local row,base=headItem(profile,frame,uid,ProtoEnum.ITEM_TYPE.HEAD_RECT_ITEM,shared,now)
    if not row then return nil,"PLAYER_HEAD" end
    saved.headRectId,saved.headRectItemUid=frame,row.itemUid
    saved.headRectStamp=row.expireStamp or 0
    saved.headRectExtra=base.effect_value=="1" and row.count or 0
  elseif uid~=0 then return nil,"PLAYER_HEAD" end
  profile.actor.actorHead=saved
  return {}
end

-- Time-limited profile items expire on the same deadline as their bag row.
function Player.settle(draft,shared,now)
  local head=draft.actor.actorHead
  if (head.headId or 0)>0 and not headItem(draft,head.headId,0,ProtoEnum.ITEM_TYPE.HEAD_ITEM,shared,now) then
    head.headId=0
    head.fashionId=TableData.GetConfig(draft.cards[1].cardId,"BaseCard").fashion_id
  end
  if (head.headRectId or 0)>0 and not headItem(draft,head.headRectId,head.headRectItemUid or 0,
      ProtoEnum.ITEM_TYPE.HEAD_RECT_ITEM,shared,now) then
    head.headRectId,head.headRectItemUid,head.headRectStamp,head.headRectExtra=nil,nil,nil,nil
  end
end

function Player.sync(profile,name,push)
  if name=="ChangeHeadReq" then return end
  local old=ActorData.GetHeadInfo()
  local saved=profile.actor.actorHead
  if old and ((old.headId or 0)~=(saved.headId or 0) or (old.headRectId or 0)~=(saved.headRectId or 0)) then
    push("ActorInfoUpdateNotify",{actor=profile.actor})
  end
end

local function refresh(event)
  local player=WinResConfig and WinResConfig.PlayerWindow
  if event and player and UIMgr:IsWindowOpen(player.name) then
    UIMgr:SendWindowMessage(player.name,event)
  end
end

local function actorResult(_,current) return {actor=current.actor} end

function Player.bind(replies,profile,write,json,shared)
  local details=replies.GetSelfDetailInfoReq
  replies.GetSelfDetailInfoReq=function(req,ctx)
    local result,reason=details(req,ctx)
    local p=profile.playerProfile
    if result and p then
      result.hideResource,result.displayCards=p.hideResource,p.displayCards
    end
    return result,reason
  end
  write("ChangeNameReq",function(draft,req,_,allocate,now)
    return rename(draft,req,allocate,now,shared)
  end,nil,actorResult)
  write("SetBirthdayReq",function(draft,req)
    if (draft.actor.birthday or 0)~=0 then return nil,"PLAYER_BIRTHDAY_SET" end
    if not birthday(req.birthday) then return nil,"PLAYER_BIRTHDAY" end
    draft.actor.birthday=req.birthday
    return {}
  end,function() refresh(WindowMsgEnum.Common.E_MSG_ACTOR_INFO_CHANGE) end,actorResult)
  write("ChangeHeadReq",function(draft,req,_,_,now)
    return changeHead(draft,req.head,shared,now)
  end,nil,function(_,current) return {head=current.actor.actorHead} end)
  write("SetProfileShowResourceReq",function(draft,req)
    if type(req.hideResource)~="boolean" then return nil,"INVALID_SETTINGS" end
    state(draft,json).hideResource=req.hideResource
    return {}
  end)
  write("SetProfileDisplayCardsReq",function(draft,req)
    if not displayList(draft,req.cardIds) then return nil,"PLAYER_CARDS" end
    local result=json.array()
    for i,id in ipairs(req.cardIds) do result[i]=id end
    state(draft,json).displayCards=result
    return {}
  end,function() refresh(WindowMsgEnum.PlayerWindow.SET_CARD) end)
end

return Player
