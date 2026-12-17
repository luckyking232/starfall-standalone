local json = dofile("runtime/StandaloneJson.lua")
local Social = dofile("runtime/StandaloneSocial.lua")
local Guild = dofile("runtime/StandaloneGuild.lua")
local original = arg[1] and arg[1] ~= ""
local now, a, b, c, d = 1797408000, 91000001, 91000002, 91000003, 91000004
local p = {actor={uin=10001, level=20, name="本机", faceId=12001011, createStamp=now-500},
  scenes={{totalPassed=0}}}
local function copy(v) return json.decode(json.encode(v)) end
local fixed = {[70010601]={int_value=30},[70010701]={int_value=30},[70010703]={int_value=30}}
local tables = {BaseFixed=fixed, BaseFeature={[10113]={level=3},[10115]={level=14},[10105]={level=12}},
  BaseEmoji={[70080101]={id=70080101,path="ChatEmoji:Emoji_1000"},
    [70080102]={id=70080102,path="ChatEmoji:Emoji_1001",unlock_tag=1}},
  BaseChapter={[50000101]={id=50000101,stages={50110101,50110102,50110103,50110104},next=0}}}
TableData = {GetConfig=function(id,t) return tables[t][id] end, GetTable=function(t) return tables[t] end}
UIUtil = {GetResUrl=function(path) return "ui://emoji" .. path:sub(-4) end}
local pushes = {}
local shared = {guild=Guild,towers={passed=function() return 1 end,stageId=function(n) return 50120100+n end},
  socialPush=function(name,r) pushes[#pushes+1]={name,r} end,
  encounters={mirror=function(_,id) if id==92000001 then return {uin=id,name="NPC·竞技"} end end}}
if original then
  ProtoEnum = {RELATION_STATE={APPLIED=2,FRIEND=3,BLOCK=4,DELETE=5}, IM_SESSION_TYPE={PRIVATE=1,UNION=2,WORLD=3}}
  EnterClampUtil = {WhetherToEnter=function() return true end}
  FEATURE_ENUM, RED_DOT_DATA_TYPE = {}, {}
  ActorData = {GetUin=function() return p.actor.uin end}
  UIMgr = {SendWindowMessage=function() end,SendBroadcastMessage=function() end,IsWindowOpen=function() return true end}
  WindowMsgEnum = {ChatWindow={},Common={},FRIEND={},HomeWindow={}}
  WinResConfig = {ChatWindow={},FriendWindow={},OtherPlayerInfoWindow={},HomeWindow={}}
  RedDotMgr = {UpdateNode=function() end}
  FloatTipsUtil = {ShowWarnTips=function() end}
  T = function(k) return k end
  ld = function(_,callback) if callback then callback() end end
  table.contain = function(list,v) for _,x in ipairs(list) do if x==v then return true end end return false end
  Net = {AddListener=function() end, Send=function() end}
  Proto = {MsgName={}}
  for _,name in ipairs({"FriendData","FriendService","ChatData","ChatService","RedDot_Friend","RedDot_Chat"}) do
    dofile(arg[1] .. "/" .. name .. ".lua")
  end
  RanklistData = dofile(arg[1] .. "/RanklistData.lua")
  FriendData.InitFriendData()
  ChatData.ClearCacheMsg()
end
local function call(name,req,why)
  local replies={GetGuildWarRankReq=true,GetFriendFightRecordReq=true}
  local function write(n,apply,after,project)
    replies[n]=function(q)
      local draft=copy(p)
      local result,reason=apply(draft,q,nil,nil,now)
      if not result then return nil,reason end
      p=copy(draft)
      assert(Social.valid(p,json),name)
      local saved={profile=p,receipt={result=copy(result)}}
      if project then result=project(saved.receipt.result,p,q,shared,saved) end
      return result,nil,after and function() after(p,q,saved) end
    end
  end
  Social.bind(replies,p,write,json,shared)
  assert(replies.GetGuildWarRankReq==true and replies.GetFriendFightRecordReq==true)
  local before=json.encode(p)
  local r,reason,after=replies[name.."Req"](req or {},{now=now})
  if why then
    assert(not r and reason==why and before==json.encode(p),name..":"..tostring(reason))
    return
  end
  assert(r and not reason,name..":"..tostring(reason))
  if original then
    local fn = FriendService["Deal"..name.."Rsp"] or ChatService["Deal"..name.."Rsp"]
    if name=="GetSceneRank" then RanklistData.SetRankInfo(r)
    elseif fn and name~="ApplyAddFriend" and name~="GetWorldLineInfo" and name~="SwitchWorldGroup" then fn(r) end
  end
  if after then after() end
  now=now+1
  return r
end

assert(Social.valid(p,json) and Social.friend(p,a).uin==a and Social.friend(p,a).level>=17)
local list=call("GetFriends")
assert(#list.relations==3 and #list.targetInfos==3 and not p.social)
if original then assert(RedDotFriend.HaveAddFriendRequest()) end
assert(call("SearchTarget",{searchKey=tostring(d)}).infos[1].targetUin==d)
assert(#call("SearchTarget",{searchKey="NPC"}).infos>=6)
assert(#call("SearchTarget",{searchKey="missing"}).infos==0)
local first=call("GetChannelNewestMessage")
assert(first.myLineInfo.lineId==1 and first.unReadTargetUinLst[1]==a)
if original then assert(RedDotChat.HaveUnreadPrivateMsg() and ChatData.GetNewestWorldMessage()) end
assert(#call("GetPrivateChattingTarget").infos==1)
assert(#call("SyncPrivateHistoryMessage",{targetUin=a}).msgList==1)
assert(#call("GetChannelNewestMessage").unReadTargetUinLst==0)
call("DisagreeFriend",{targetUin=c})
assert(#call("AgreeFriendApply",{targetUin=0}).infos==1 and Social.friend(p,b))
if original then assert(not RedDotFriend.HaveAddFriendRequest()) end
call("ApplyAddFriend",{targetUin=d})
assert(pushes[#pushes][1]=="RelationChangedNotify" and Social.friend(p,d))
call("SetRelationRemark",{targetUin=d,remark="同行"})
assert(call("GetOtherDetailInfo",{targetUin=d}).remark=="同行")
call("ApplyAddFriend",{targetUin=92000001})
assert(Social.friend(p,92000001))
call("ApplyAddFriend",{targetUin=123},"SOCIAL_TARGET")
call("ChangePrivateChattingTarget",{addTargetUin=d})
local q={channelMsg={sessionType=1,toUin=d,msgType=1,content="晚安",fromUin=0}}
local sent=call("SendMessage",q).channelMsg
assert(sent.fromUin==p.actor.uin and pushes[#pushes][1]=="NewMessageNotify")
if original then ChatData.DealNewMessageNotify(pushes[#pushes][2]) end
local history=call("SyncPrivateHistoryMessage",{targetUin=d})
assert(#history.msgList==2 and history.msgList[2].fromUin==d)
if original then assert(#ChatData.GetPrivateMsg(d)==2) end
call("BlockTarget",{targetUin=d})
assert(not Social.friend(p,d) and #call("GetPrivateChattingTarget").infos==1)
call("SendMessage",q,"SOCIAL_TARGET")
call("ReportUser",{targetUin=d},"SOCIAL_REPORT")
call("DeleteRelation",{targetUin=d})
call("DeleteRelation",{targetUin=b})
assert(not Social.friend(p,b))
local emoji="<img src='ui://emoji1000'/>"
call("ReportLatestEmoji",{latestEmojiLst={emoji}})
assert(call("GetEmoji").latestEmojiLst[1]==emoji)
call("SendMessage",{channelMsg={sessionType=3,msgType=2,emojiId=70080101,content=emoji}})
call("SendMessage",{channelMsg={sessionType=3,msgType=2,emojiId=70080102,
    content="<img src='ui://emoji1001'/>"}},"SOCIAL_INVALID")
call("ReportLatestEmoji",{latestEmojiLst={"<img src='ui://invented'/>"}},"SOCIAL_INVALID")
call("SendMessage",{channelMsg={sessionType=3,msgType=1,content=emoji}},"SOCIAL_INVALID")
local world=call("SyncMessage",{sessionType=3})
assert(#world.msgList>=2 and #call("SyncMessage",{sessionType=3,syncKey=world.syncKey}).msgList==0)
local lines=call("GetWorldLineInfo").lineInfoLst
call("SwitchWorldGroup",{dstSessionId=lines[2].sessionId})
assert(#call("SyncMessage",{sessionType=3}).msgList==1)
call("SendMessage",{channelMsg={sessionType=2,msgType=1,content="集合"}},"SOCIAL_TARGET")
p.guild={current=1,directory={{id=1,name="航灯",members={{uin=p.actor.uin,role=2,stamp=now},{uin=90000101,role=1,stamp=now}}}}}
call("SendMessage",{channelMsg={sessionType=2,sessionId=lines[2].sessionId,msgType=1,content="集合"}})
local guild=call("SyncMessage",{sessionType=2})
assert(guild.msgList[#guild.msgList].sessionId=="1")
assert(call("GetChannelNewestMessage").unionUnRead)
call("MarkMessageRead",{sessionType=2,msgId=guild.msgList[#guild.msgList].msgId})
assert(not call("GetChannelNewestMessage").unionUnRead)
p.guild.current=0
assert(#call("SyncMessage",{sessionType=2}).msgList==0)
assert(call("GetSceneRank",{sceneType=1}).myRank==0)
p.scenes[1].totalPassed=4
local rank=call("GetSceneRank",{sceneType=1,startIndex=0})
assert(rank.myRank>0 and rank.members[rank.myRank].stageId==50110104)
local tower=call("GetSceneRank",{sceneType=2,startIndex=0})
assert(tower.members[tower.myRank].stageId==50120101)
if original then assert(RanklistData.GetPlayerRankInfo(2,p.actor.uin).stageId==50120101) end
local broken=copy(p)
broken.social.line=0
assert(not Social.valid(broken,json))
p.actor.level=3
call("ApplyAddFriend",{targetUin=d},"SOCIAL_LOCKED")
-- The original profile button checks HOME_CHAT, not the friend tab gate.
assert(call("SyncPrivateHistoryMessage",{targetUin=d}).targetUin==d)
assert(call("SendMessage",q).channelMsg.toUin==d)
assert(call("GetOtherDetailInfo",{targetUin=a}).relationState==0)
assert(#call("GetFriends").relations==0)
print("SOCIAL_OK")
