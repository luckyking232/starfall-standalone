-- Real PackedStore, request receipts and D415 protobuf shapes across two processes.
local dir,ref,step=table.unpack(arg)
package.path="runtime/?.lua;"..ref.."/?.lua;"..package.path
local social=require("StandaloneSocial")
local options=require("StandaloneOptions")
local json=require("StandaloneJson")
local store=require("PackedStore")
local bootstrap=require("StandaloneBootstrap")
local proto=require("Protoc")
local pb
pb,package.loaded.Protoc=dofile("tests/lua/music_host_pb.lua")(proto.new())
package.loaded.pb=pb
Proto=require("Proto")
package.loaded.Protoc:load(Proto.Schema)
pb.option("use_default_values")
TableData=require("TableData")
local f=assert(io.open("config/local-seed.json","rb"))
local seed=json.decode(f:read("a"))
f:close()
seed.actor.level,seed.actor.createStamp=20,1797100000
seed.scenes[1].totalPassed=30
if package.config:sub(1,1)=="\\" then
  local rename,n=os.rename,0
  os.rename=function(a,b)
    if rename(a,b) then return true end
    n=n+1
    assert(rename(b,dir.."/old-"..step..n))
    return rename(a,b)
  end
end
local db=store.new(dir,json,seed,nil,function(p,j) return social.valid(p,j) and options.valid(p,j) end)
local snap=assert(db:load())
local session={}
function session:transact(key,q,apply)
  return db:transact(snap.revision,key,q,apply,snap.session)
end
local pushes={}
local function wire(name,msg) return pb.decode(name,pb.encode(name,msg)) end
local shared={energy={settle=function() return true end},growth={},towers=require("StandaloneTowers"),
  socialPush=function(name,r) pushes[#pushes+1]=wire(name,r) end}
local seq=0
local function call(name,q,retry)
  local replies={}
  bootstrap.bind(replies,snap,json,{social,options},shared)
  seq=seq+1
  local r,why,after,saved=replies[name.."Req"](q or {},{session=session,sequence=retry or seq,now=1797200000+seq})
  assert(r,name..":"..tostring(why))
  if retry then assert(saved.replayed and saved.revision==snap.revision) end
  if saved then snap=saved end
  if after then after() end
  return wire(name.."Rsp",r)
end

local a,d=91000001,91000004
if step=="write" then
  assert(#call("GetFriends").relations==3)
  call("ApplyAddFriend",{targetUin=d})
  assert(pushes[1].targetInfo.uin==d and pushes[1].info.state==3)
  call("SetRelationRemark",{targetUin=d,remark="同行"})
  local q={channelMsg={sessionType=1,msgType=1,content="你好",toUin=d}}
  local own=call("SendMessage",q)
  assert(call("SendMessage",q,seq).channelMsg.msgId==own.channelMsg.msgId)
  assert(#pushes==2 and pushes[2].senderInfo.uin==d)
  call("SyncPrivateHistoryMessage",{targetUin=a})
  call("SaveSettings",{settings='{"VOICE_VOLUME":42,"HOME_LOOK_ROLE":"4:-10:1.25||||"}'})
else
  assert(json.decode(snap.profile.settings).VOICE_VOLUME==42)
  local r=call("GetChannelNewestMessage")
  assert(#r.unReadTargetUinLst==1 and r.unReadTargetUinLst[1]==d and r.myLineInfo.lineId==1)
  assert(call("GetOtherDetailInfo",{targetUin=d}).remark=="同行")
  local m=call("SyncPrivateHistoryMessage",{targetUin=d})
  assert(#m.msgList==2 and m.msgList[1].content=="你好" and m.msgList[2].fromUin==d)
  assert(#call("GetChannelNewestMessage").unReadTargetUinLst==0)
  local rank=call("GetSceneRank",{sceneType=1,startIndex=0})
  assert(rank.myRank>0 and rank.members[rank.myRank].uin==seed.actor.uin)
  for _,member in ipairs(rank.members) do assert(TableData.GetConfig(member.stageId,"BaseStage",true)) end
  assert(call("GetSceneRank",{sceneType=2,startIndex=0}).myRank==0)
end
print("SOCIAL_STORE_OK")
