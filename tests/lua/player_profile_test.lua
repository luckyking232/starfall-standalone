local case,login,menu,drain,path,read,waiter,updates=...
local json=require("StandaloneJson")
local now=1797195600
os.time=function()return now end
local filename=path.."profile.json"
local function state()return json.decode(read(filename)).profile end
local function flush()
  drain()
  local log=read(path.."diagnostics/lua.log")
  assert(not log:find("dispatch%-error") and not log:find("encode%-error")
    and not log:find("refresh%-error") and #waiter.waitMsgTable==0,log:sub(-900))
end
local function reject(name,args)
  local frozen,code=read(filename)
  Net.Send(name,args,nil,function(e)code=e end)
  flush()
  assert(code and frozen==read(filename),name.." must fail without writing")
end
WinResConfig.PlayerWindow={name="PlayerWindow"}
WindowMsgEnum.PlayerWindow={BAG_ITEM_SHOW=32,SET_CARD=33}
WindowMsgEnum.Common.E_MSG_ACTOR_INFO_CHANGE=655
local oldOpen=UIMgr.IsWindowOpen
function UIMgr:IsWindowOpen(name)return name=="PlayerWindow" or oldOpen(self,name) end
local detail,events=nil,{}
local open=OpenWindow
function OpenWindow(name,...)
  if name=="PlayerWindow" then detail=select(2,...); return end
  return open(name,...)
end
function UIMgr:SendWindowMessage(window,event)
  if window=="PlayerWindow" then events[event]=(events[event] or 0)+1 end
end
local function info()
  detail=nil
  ActorService.GetSelfDetailInfoReq()
  flush()
  return assert(detail)
end
local function opals()return ActorData.GetItemCount(21000001) end
local function rename(name)
  local completed
  ActorService.ChangeNameReq(name,function()completed=opals() end)
  flush()
  assert(completed~=nil,"rename did not complete")
  return completed
end
local function head(spec)
  ActorService.ChangeHeadReq(spec)
  flush()
  return ActorData.GetHeadInfo()
end

login.OnShowAnimationEnd()
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess)
local board=ActorData.GetFaceId()
assert(board==12001011)
if case=="packed-player-edit" then
  local old=info()
  assert(old.displayCards[1]==10000101 and not old.hideResource and old.totalCardCount==4)
  reject("ChangeNameReq",{name="短"})
  reject("ChangeNameReq",{name="    "})
  reject("ChangeNameReq",{name="ab\ncd"})
  assert(rename("星　 落")==300)
  assert(ActorData.GetName()=="星落" and ActorData.GetChangNameCount()==1)
  reject("ChangeNameReq",{name="星落"})
  local seq=Net.msgSequence
  assert(rename("第二名")==0 and ActorData.GetChangNameCount()==2)
  local frozen=read(filename)
  Net.Send("ChangeNameReq",{name="第二名"},nil,nil,seq,true)
  flush()
  assert(frozen==read(filename))
  reject("ChangeNameReq",{name="第三名"})
  assert(ActorData.GetName()=="第二名" and state().actor.name=="第二名")
  for _,day in ipairs({0,31,230,431,1301,101.5}) do reject("SetBirthdayReq",{birthday=day}) end
  ActorService.SetBirthdayReq(2,29)
  flush()
  assert(ActorData.GetBirthday()==229 and events[655])
  reject("SetBirthdayReq",{birthday=1231})
  reject("ChangeHeadReq",{head={fashionId=12002231}})
  reject("ChangeHeadReq",{head={headId=21182002}})
  reject("ChangeHeadReq",{head={headId=21182001,fashionId=12001041}})
  reject("ChangeHeadReq",{head={headId=21000003}})
  reject("ChangeHeadReq",{head={headId=21182001,headRectId=21180001,headRectItemUid=700}})
  local h=head({headId=21182001,headRectId=21180001,headRectItemUid=701,headRectStamp=99,headRectExtra=987})
  assert(h.headId==21182001 and h.headRectItemUid==701 and h.headRectStamp==1797195660 and h.headRectExtra~=987)
  now=now+61
  for fn in pairs(updates) do if fn~=LoginMgr.HeartBeatCheckLoop then fn() end end
  flush()
  assert(ActorData.GetHeadInfo().headRectId==0 and ActorData.GetHeadInfo().headId==21182001)
  local outfit=TableData.GetConfig(10000104,"BaseCard").fashion_id
  assert(head({fashionId=outfit}).fashionId==outfit and ActorData.GetFaceId()==board)
  local cards={10000104}
  ActorService.SetProfileDisplayCardsReq(cards)
  cards[2]=10000118
  ActorService.SetProfileDisplayCardsReq(cards)
  cards[3]=10000134
  ActorService.SetProfileDisplayCardsReq(cards)
  cards[4]=10000101
  flush()
  assert(events[33] and events[33]>=1)
  local show=info().displayCards
  assert(#show==3 and show[1]==10000104 and show[2]==10000118 and show[3]==10000134)
  for _,list in ipairs({cards,{10000104,10000104},{10000223},{1}}) do
    reject("SetProfileDisplayCardsReq",{cardIds=list})
  end
  reject("SetProfileShowResourceReq",{hideResource=1})
  ActorService.SetProfileShowResourceReq(true)
  flush()
  assert(info().hideResource and events[32])
else
  local saved=info()
  assert(ActorData.GetName()=="第二名" and ActorData.GetChangNameCount()==2 and opals()==0)
  assert(ActorData.GetBirthday()==229 and ActorData.GetFaceId()==board)
  assert(ActorData.GetHeadInfo().fashionId==TableData.GetConfig(10000104,"BaseCard").fashion_id)
  if case=="packed-player-reload" then
    assert(saved.hideResource and #saved.displayCards==3 and saved.displayCards[2]==10000118)
    ActorService.SetProfileDisplayCardsReq({})
    ActorService.SetProfileShowResourceReq(false)
    flush()
    reject("SetBirthdayReq",{birthday=101})
  end
  saved=info()
  assert(not saved.hideResource and #saved.displayCards==0)
end
