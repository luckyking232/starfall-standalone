-- Slot-local actors only. D415 uses 1 = private, 2 = guild, 3 = port.
local Social = {}
local PRIVATE, UNION, WORLD = 1, 2, 3
local APPLIED, FRIEND, BLOCK = 2, 3, 4
local BASE, HISTORY = 91000000, 180
local names = {"灯塔", "远帆", "白鸥", "海风", "晨雾", "潮声"}
local lines = {{lineId=1, sessionId="port1", loadPercent=1000},
               {lineId=2, sessionId="port2", loadPercent=500}}
local encounterMirror

local function int(n, lo, hi)
  return math.type(n)=="integer" and n>=lo and n<=(hi or 9007199254740991)
end

local function text(s,n)
  return type(s)=="string" and #s<=4*n and not s:find("[%c<>]") and s:find("%S")
    and (utf8.len(s) or n+1)<=n
end

local function emoji(s)
  return type(s)=="string" and #s<=128 and s:match("^<img src='ui://[%w_%-/]+'/>$") ~= nil
end

local function fixed(id)
  return TableData.GetConfig(id,"BaseFixed").int_value
end

local function open(p,id)
  return p.actor.level>=TableData.GetConfig(id,"BaseFeature").level
end

local function guild(p)
  if not p.guild or p.guild.current==0 then return end
  for _,g in ipairs(p.guild.directory) do
    if g.id==p.guild.current then return g end
  end
end

local function npc(p,uid)
  if not int(uid,90000101,92000300) or uid==p.actor.uin then return end
  if uid>=92000001 then
    local row=encounterMirror and encounterMirror(p,uid)
    if row then
      row.createTime=row.createTime or p.actor.createStamp
      row.lastLoginStamp=row.lastLoginStamp or p.actor.createStamp
    end
    return row
  end
  local i, stamp, gid, group = uid-BASE, p.actor.createStamp, 0, ""
  local name, level
  if names[i] then
    -- OtherPlayerInfoWindow gates sparring on both players reaching 17.
    name,level="NPC·"..names[i],math.max(17,10*i)
  elseif uid<BASE and uid%100>0 then
    -- Preserve the identity of a former guildmate across a departure.
    local known=false
    for _,g in ipairs(p.guild and p.guild.directory or {}) do
      if g.id==(uid-90000000)//100 then
        for _,m in ipairs(g.members) do
          if m.uin==uid then gid,group,stamp,known=g.id,g.name,m.stamp,true end
        end
      end
    end
    if not known and p.social then
      known=p.social.relations[tostring(uid)]~=nil
      for _,v in ipairs(p.social.targets) do if uid==v then known=true end end
      for _,m in ipairs(p.social.messages) do if uid==m.fromUin or uid==m.toUin then known=true end end
    end
    if not known then return end
    name,level="NPC·向导"..(uid%100),12
  else return end
  return {uin=uid,name=name,level=level,createTime=stamp,lastLoginStamp=stamp,isOnline=false,
    faceId=12001011,actorHead={fashionId=12001011},guildUid=gid,guildName=group,cardCount=1}
end

local function relation(p,uid,state,now)
  return {uin=p.actor.uin,targetUin=uid,state=state,stamp=now,remark=""}
end

local function addMessage(s,channel,id,from,to,now,content,emojiId)
  local m={sessionType=channel,sessionId=id,fromUin=from,toUin=to,stamp=now,content=content,
    msgId=s.nextId,msgType=emojiId and 2 or 1,emojiId=emojiId or 0}
  s.nextId=s.nextId+1
  table.insert(s.messages,m)
  if #s.messages>HISTORY then table.remove(s.messages,1) end
  return m
end

local function fresh(p,json)
  local s={schema=1,line=1,relations={},messages=json.array(),targets=json.array(),
    emojis=json.array(),read={},nextId=10001}
  local now=p.actor.createStamp
  for i=1,3 do
    s.relations[tostring(BASE+i)]=relation(p,BASE+i,i==1 and FRIEND or APPLIED,now)
  end
  table.insert(s.targets,BASE+1)
  addMessage(s,WORLD,lines[1].sessionId,BASE+4,0,now,"欢迎来到港口！这里是单机模拟，在好友里搜「灯塔」就能找到本地伙伴。")
  addMessage(s,WORLD,lines[2].sessionId,BASE+5,0,now,"单机模拟 · 这里是二号港口，今天海面很平静。")
  addMessage(s,PRIVATE,tostring(BASE+1),BASE+1,p.actor.uin,now,"我是单机伙伴灯塔，随时可以来找我切磋！")
  return s
end

local function state(s,uid)
  local r=s.relations[tostring(uid)]
  return r and r.state or 0
end

function Social.friend(p,uid)
  if p.social and state(p.social,uid)==FRIEND or not p.social and uid==BASE+1 then
    return npc(p,uid)
  end
end

local function notice()
  if FloatTipsUtil then FloatTipsUtil.ShowWarnTips("单机模拟 · 消息仅保存在本机，不会发给其他玩家") end
end

local function removeTarget(s,uid)
  for i,v in ipairs(s.targets) do
    if v==uid then table.remove(s.targets,i) break end
  end
  s.read[tostring(uid)]=s.nextId-1
end

local function recent(s,uid)
  removeTarget(s,uid)
  table.insert(s.targets,1,uid)
  if #s.targets>fixed(70010601) then removeTarget(s,s.targets[#s.targets]) end
end

local function refreshDots()
  if RedDotMgr and RED_DOT_DATA_TYPE then
    RedDotMgr.UpdateNode(RED_DOT_DATA_TYPE.CHAT)
    RedDotMgr.UpdateNode(RED_DOT_DATA_TYPE.FRIEND)
  end
end

local function directory(p,s,search)
  local infos,targets={},{}
  local function append(uid)
    local row=npc(p,uid)
    if not row then return end
    if search and tostring(uid)~=search and not row.name:lower():find(search:lower(),1,true) then return end
    targets[#targets+1]=row
    infos[#infos+1]=s.relations[tostring(uid)] or relation(p,uid,0,p.actor.createStamp)
  end
  if search then
    local uid=tonumber(search)
    if uid then append(uid)
    else
      for i=1,#names do append(BASE+i) end
      local g=guild(p)
      for _,m in ipairs(g and g.members or {}) do append(m.uin) end
    end
    return {infos=infos,targetInfos=targets}
  end
  local ids={}
  for k in pairs(s.relations) do ids[#ids+1]=tonumber(k) end
  table.sort(ids)
  for _,uid in ipairs(ids) do append(uid) end
  return {relations=infos,targetInfos=targets}
end

local function count(s,st)
  local n=0
  for _,r in pairs(s.relations) do if r.state==st then n=n+1 end end
  return n
end

local function bindFriends(replies,p,s,change,shared)
  replies.GetFriendsReq=function()
    if not open(p,10115) then return {relations={},targetInfos={}} end
    return directory(p,s)
  end
  replies.SearchTargetReq=function(q)
    if not open(p,10115) then return nil,"SOCIAL_LOCKED" end
    if not text(q.searchKey,32) then return nil,"SOCIAL_INVALID" end
    return directory(p,s,q.searchKey)
  end
  local other=replies.GetOtherDetailInfoReq
  replies.GetOtherDetailInfoReq=function(q,ctx)
    local id=q.targetUin
    local row=npc(p,id)
    if not row then
      if other then return other(q,ctx) end
      return nil,"SOCIAL_TARGET"
    end
    local r=s.relations[tostring(id)]
    if r and r.state~=BLOCK and not open(p,10115) then r=nil end
    return {info=row,relationState=r and r.state or 0,remark=r and r.remark or "",
      currentStage=50110101,winCount=0,killMobCount=0,hideResource=true,displayCards={},
      inGuild=(row.guildUid or 0)>0,guildName=row.guildName or "",city="单机模拟",resources={},
      loginDays=1,blockMe=false}
  end
  change("ApplyAddFriendReq",10115,function(d,t,q,now)
    if not npc(d,q.targetUin) then return nil,"SOCIAL_TARGET" end
    local st=state(t,q.targetUin)
    if st~=0 and st~=APPLIED then return nil,"SOCIAL_INVALID" end
    if count(t,FRIEND)>=fixed(70010701) then return nil,"SOCIAL_LIMIT" end
    local r=relation(d,q.targetUin,FRIEND,now)
    t.relations[tostring(q.targetUin)]=r
    return {info=r}
  end,function(d,q,saved)
    if not saved.replayed and shared.socialPush then
      shared.socialPush("RelationChangedNotify",{info=saved.receipt.result.info,targetInfo=npc(d,q.targetUin)})
    end
    if FloatTipsUtil then FloatTipsUtil.ShowWarnTips("单机模拟 · 本地 NPC 已同意申请") end
  end)
  local function respond(agree)
    return function(d,t,q,now)
      local id=q.targetUin or 0
      local rows={}
      for k,r in pairs(t.relations) do
        if r.state==APPLIED and (id==0 or id==r.targetUin) then
          rows[#rows+1]=r
          if agree then r.state,r.stamp=FRIEND,now else t.relations[k]=nil end
        end
      end
      if #rows==0 then return nil,"SOCIAL_INVALID" end
      if count(t,FRIEND)>fixed(70010701) then return nil,"SOCIAL_LIMIT" end
      return {targetUin=id,infos=agree and rows or nil}
    end
  end
  change("AgreeFriendApplyReq",10115,respond(true),refreshDots)
  change("DisagreeFriendReq",10115,respond(false),refreshDots)
  change("SetRelationRemarkReq",10115,function(_,t,q)
    local r=t.relations[tostring(q.targetUin)]
    if not r or r.state~=FRIEND or not text(q.remark,24) then return nil,"SOCIAL_INVALID" end
    r.remark=q.remark
    return {info=r}
  end)
  change("BlockTargetReq",10113,function(d,t,q,now)
    local row=npc(d,q.targetUin)
    if not row or state(t,q.targetUin)==BLOCK then return nil,"SOCIAL_TARGET" end
    if count(t,BLOCK)>=fixed(70010703) then return nil,"SOCIAL_LIMIT" end
    local r=relation(d,q.targetUin,BLOCK,now)
    t.relations[tostring(q.targetUin)]=r
    removeTarget(t,q.targetUin)
    return {info=r,targetInfo=row}
  end,function(_,q)
    if ChatData then
      ChatData.RemoveTargetFromUnreadList(q.targetUin)
      local list=ChatData.GetPrivateTargetList()
      for i,v in ipairs(list) do if v.uin==q.targetUin then table.remove(list,i) break end end
    end
    refreshDots()
  end)
  change("DeleteRelationReq",10113,function(_,t,q)
    local k=tostring(q.targetUin)
    if not t.relations[k] then return nil,"SOCIAL_TARGET" end
    t.relations[k]=nil
    return {targetUin=q.targetUin}
  end)
end

local function peer(p,m)
  return m.fromUin==p.actor.uin and m.toUin or m.fromUin
end

-- D415 supplies the port line in every SyncMessageReq, even on the guild
-- tab. Scope the feed by committed membership instead of that client value.
local function feed(p,s,channel,key,target)
  local g=guild(p)
  local r={sessionType=channel,syncKey=s.nextId-1,hasMore=false,msgList={},senderInfos={},
    uin2FlushMsgTime={}}
  local seen={}
  for _,m in ipairs(s.messages) do
    local id=peer(p,m)
    if m.msgId>key and (not channel or channel==m.sessionType)
        and state(s,id)~=BLOCK and (
          m.sessionType==WORLD and m.sessionId==lines[s.line].sessionId
          or m.sessionType==UNION and g and m.sessionId==tostring(g.id)
          or m.sessionType==PRIVATE and open(p,10113) and (not target or id==target)) then
      if id~=0 and not seen[id] then
        local row=npc(p,id)
        if row then
          seen[id]=true
          table.insert(r.senderInfos,row)
        end
      end
      if id==0 or seen[id] then table.insert(r.msgList,m) end
    end
  end
  return r
end

local function newest(p,s)
  local r=feed(p,s,nil,0)
  local unread,listed={},{}
  local union=false
  for _,m in ipairs(r.msgList) do
    if m.fromUin~=p.actor.uin and m.msgId>(s.read[m.sessionId] or 0) then
      if m.sessionType==PRIVATE and not listed[m.fromUin] then
        table.insert(unread,m.fromUin)
        listed[m.fromUin]=true
      elseif m.sessionType==UNION then union=true end
    end
  end
  return {msgList=r.msgList,senderInfos=r.senderInfos,myLineInfo=lines[s.line],mutedChannels={},
    unReadTargetUinLst=unread,unionUnRead=union}
end

local function bindPrivate(replies,p,s,change)
  replies.GetPrivateChattingTargetReq=function()
    local targets={}
    if open(p,10113) then
      for _,id in ipairs(s.targets) do
        local row=npc(p,id)
        if row and state(s,id)~=BLOCK then table.insert(targets,row) end
      end
    end
    return {infos=targets}
  end
  change("ChangePrivateChattingTargetReq",10113,function(d,t,q)
    local add,del=q.addTargetUin or 0,q.delTargetUin or 0
    if add==del or del~=0 and not npc(d,del) or add~=0 and (not npc(d,add) or state(t,add)==BLOCK) then
      return nil,"SOCIAL_TARGET"
    end
    if del~=0 then removeTarget(t,del) end
    if add~=0 then recent(t,add) end
    return {}
  end,refreshDots)
  -- Opening a thread is the original client's only private read receipt.
  -- Keep the receipt compact; rebuild history from the committed slot.
  change("SyncPrivateHistoryMessageReq",10113,function(d,t,q)
    if not npc(d,q.targetUin) or state(t,q.targetUin)==BLOCK then return nil,"SOCIAL_TARGET" end
    recent(t,q.targetUin)
    return {targetUin=q.targetUin}
  end,refreshDots,function(r,d)
    local history=feed(d,d.social,PRIVATE,0,r.targetUin)
    return {targetUin=r.targetUin,targetInfo=npc(d,r.targetUin),msgList=history.msgList,hasMore=false}
  end)
  change("MarkMessageReadReq",10113,function(d,t,q)
    local ch,id=q.sessionType,q.targetUin
    if ch~=UNION and ch~=PRIVATE or ch==PRIVATE and not npc(d,id) then return nil,"SOCIAL_INVALID" end
    for _,m in ipairs(feed(d,t,ch,0,id).msgList) do
      if m.msgId==q.msgId then
        t.read[m.sessionId]=math.max(t.read[m.sessionId] or 0,m.msgId)
        return {}
      end
    end
    return nil,"SOCIAL_INVALID"
  end)
end

local function replyTo(d,t,ch,id)
  if ch==PRIVATE then return id,"单机模拟 · 收到啦，祝你的下一场冒险顺利！" end
  if ch==WORLD then
    for i=1,#names do
      local uid=BASE+(t.nextId+i)%#names+1
      if state(t,uid)~=BLOCK then return uid,"单机模拟 · 海风正好，港口见！" end
    end
  elseif ch==UNION then
    for _,m in ipairs(guild(d).members) do
      if m.uin~=d.actor.uin and state(t,m.uin)~=BLOCK then
        return m.uin,"单机模拟 · 队友已收到，出发吧！"
      end
    end
  end
end

local function usableEmoji(d,row,now)
  if not row.unlock_tag then return true end
  for _,item in ipairs(d.items or {}) do
    if item.count>0 and ((item.expireStamp or 0)==0 or item.expireStamp>now) then
      local base=TableData.GetConfig(item.itemId,"BaseItem",true)
      if base and base.type==ProtoEnum.ITEM_TYPE.EMOJI and tonumber(base.effect_value)==row.id then
        return true
      end
    end
  end
  return false
end

local function markup(row)
  local url=UIUtil.GetResUrl(row.path)
  if url then return "<img src='"..url.."'/>" end
end

local function send(d,t,q,now)
  local m=q.channelMsg
  if type(m)~="table" or not int(m.sessionType,PRIVATE,WORLD) then return nil,"SOCIAL_INVALID" end
  local ch,to,room,em=m.sessionType,0
  if m.msgType==2 then
    em=m.emojiId
    local row=int(em,1) and TableData.GetConfig(em,"BaseEmoji",true)
    if not row or not emoji(m.content) or not usableEmoji(d,row,now) or m.content~=markup(row) then
      return nil,"SOCIAL_INVALID"
    end
  elseif m.msgType~=1 or not text(m.content,100) then return nil,"SOCIAL_INVALID" end
  if ch==PRIVATE then
    to=m.toUin
    if not npc(d,to) or state(t,to)==BLOCK then return nil,"SOCIAL_TARGET" end
    room=tostring(to)
    recent(t,to)
  elseif ch==UNION then
    local g=guild(d)
    if not g then return nil,"SOCIAL_TARGET" end
    room=tostring(g.id)
  else room=lines[t.line].sessionId end
  local own=addMessage(t,ch,room,d.actor.uin,to,now,m.content,em)
  local sender,reply=replyTo(d,t,ch,to)
  if sender then addMessage(t,ch,room,sender,ch==PRIVATE and d.actor.uin or 0,now,reply) end
  return {channelMsg=own}
end

local function bindChat(replies,p,s,change,shared,json)
  replies.GetChannelNewestMessageReq=function() return newest(p,s) end
  replies.GetChatStateReq=function()
    return {mute=false,muteChannels={},muteReason=0,durationInSec=0},nil,function()
      -- The home screen can run ChatMgr.GetChatMsgInit before level 3.
      -- On first opening after unlock, restore the port and unread flags.
      if ChatData and not ChatData.GetSelfLineInfo() and shared.socialPush then
        shared.socialPush("GetChannelNewestMessageRsp",newest(p,s))
      end
      notice()
    end
  end
  replies.SyncMessageReq=function(q)
    local ch,key=q.sessionType,q.syncKey or 0
    if not int(ch,PRIVATE,WORLD) or not int(key,0) then return nil,"SOCIAL_INVALID" end
    return feed(p,s,ch,key)
  end
  replies.GetWorldLineInfoReq=function() return {lineInfoLst=lines} end
  change("SwitchWorldGroupReq",10113,function(_,t,q)
    for i,line in ipairs(lines) do
      if line.sessionId==q.dstSessionId then
        t.line=i
        return {lineInfo=line}
      end
    end
    return nil,"SOCIAL_INVALID"
  end)
  replies.GetEmojiReq=function() return {latestEmojiLst=s.emojis} end
  change("ReportLatestEmojiReq",10113,function(d,t,q,now)
    local list=q.latestEmojiLst
    if type(list)~="table" then return nil,"SOCIAL_INVALID" end
    local allowed={}
    for _,row in pairs(TableData.GetTable("BaseEmoji")) do
      if usableEmoji(d,row,now) then
        local key=markup(row)
        if key then allowed[key]=true end
      end
    end
    t.emojis=json.array()
    for i,v in ipairs(list) do
      if i>30 then break end
      if not emoji(v) or not allowed[v] then return nil,"SOCIAL_INVALID" end
      allowed[v]=nil
      t.emojis[i]=v
    end
    return {}
  end)
  -- The original success listener would claim delivery to a moderation team.
  replies.ReportUserReq=function() return nil,"SOCIAL_REPORT" end
  change("SendMessageReq",10113,send,function(d,_,saved)
    if saved.replayed then return end
    local own=saved.receipt.result.channelMsg
    local m=d.social.messages[#d.social.messages]
    if m.msgId==own.msgId then
      if FloatTipsUtil then FloatTipsUtil.ShowWarnTips("仅本机记录 · 当前频道没有可回复的 NPC") end
    elseif shared.socialPush then
      shared.socialPush("NewMessageNotify",{sessionType=m.sessionType,channelMsg=m,
        senderInfo=npc(d,m.fromUin),syncKey=m.msgId})
    end
  end)
  bindPrivate(replies,p,s,change)
end

local function rankNotice()
  if FloatTipsUtil then FloatTipsUtil.ShowWarnTips("单机模拟 · 本档通关记录与本地 NPC 排行") end
end

local function sceneRank(p,q,shared)
  local typ,offset=q.sceneType,q.startIndex or 0
  if not int(offset,0) or (typ~=1 and typ~=2) then return nil,"SOCIAL_INVALID" end
  local stages={}
  if typ==1 then
    local chapter=50000101
    while chapter and chapter~=0 do
      local row=TableData.GetConfig(chapter,"BaseChapter",true)
      if not row then break end
      for _,stage in ipairs(row.stages) do table.insert(stages,stage) end
      chapter=row.next
    end
  elseif shared.towers then
    for i=1,200 do stages[i]=shared.towers.stageId(i) end
  end
  local entries={}
  local function enter(row,n)
    if stages[n] then
      table.insert(entries,{uin=row.uin,level=row.level,name=row.name,faceId=row.faceId,
        actorHead=row.actorHead,guildName=row.guildName or "",stageId=stages[n]})
    end
  end
  for i=1,#names do enter(npc(p,BASE+i),math.max(1,#stages*i//(#names+1))) end
  local mine
  if typ==1 then mine=p.scenes[1].totalPassed
  elseif shared.towers then mine=shared.towers.passed(p) end
  if mine and mine>0 then enter(p.actor,mine) end
  table.sort(entries,function(a,b)
    if a.stageId==b.stageId then return a.uin<b.uin end
    return a.stageId>b.stageId
  end)
  local result={sceneType=typ,startIndex=offset,myRank=0,rankRatio=0,totalRank=#entries,members={}}
  for i,row in ipairs(entries) do
    row.rank=i
    if row.uin==p.actor.uin then result.myRank,result.rankRatio=i,math.ceil(10000*i/#entries) end
    if i>offset and i-offset<=10 then table.insert(result.members,row) end
  end
  return result,nil,offset==0 and rankNotice or nil
end

function Social.bind(replies,p,write,json,shared)
  encounterMirror=shared.encounters and shared.encounters.mirror
  local s=p.social or fresh(p,json)
  local function change(name,feature,act,after,project)
    write(name,function(d,q,_,_,now)
      if not open(d,feature) then return nil,"SOCIAL_LOCKED" end
      d.social=d.social or fresh(d,json)
      return act(d,d.social,q,now)
    end,after,project)
  end
  bindFriends(replies,p,s,change,shared)
  bindChat(replies,p,s,change,shared,json)
  replies.GetSceneRankReq=function(q) return sceneRank(p,q,shared) end
end

local function known(uid)
  return int(uid,BASE+1,BASE+#names) or int(uid,92000001,92000300)
    or int(uid,90000101,BASE-1) and uid%100>0
end

function Social.valid(p,json)
  local s=p.social
  if s==nil then return true end
  if not json.isObject(s) or s.schema~=1 or not int(s.line,1,#lines)
      or not int(s.nextId,10001) or not json.isObject(s.relations) or not json.isObject(s.read)
      or not json.isArray(s.messages) or #s.messages>HISTORY or not json.isArray(s.targets)
      or #s.targets>30 or not json.isArray(s.emojis) or #s.emojis>30 then return false end
  for k,r in pairs(s.relations) do
    if not json.isObject(r) or not known(r.targetUin) or tostring(r.targetUin)~=k or r.uin~=p.actor.uin
        or not int(r.state,APPLIED,BLOCK) or not int(r.stamp,0)
        or r.remark~="" and not text(r.remark,24) then return false end
  end
  for st=APPLIED,BLOCK do if count(s,st)>30 then return false end end
  local targets={}
  for _,id in ipairs(s.targets) do
    if not known(id) or targets[id] or state(s,id)==BLOCK then return false end
    targets[id]=true
  end
  for _,v in ipairs(s.emojis) do if not emoji(v) then return false end end
  for k,n in pairs(s.read) do
    if not int(tonumber(k),1) or not int(n,0,s.nextId-1) then return false end
  end
  for i,m in ipairs(s.messages) do
    if not json.isObject(m) or m.msgId~=s.nextId-#s.messages+i-1 or not int(m.stamp,0)
        or not int(m.sessionType,1,3) or type(m.sessionId)~="string"
        or m.fromUin~=p.actor.uin and not known(m.fromUin)
        or not (m.msgType==1 and text(m.content,100) and m.emojiId==0
            or m.msgType==2 and emoji(m.content) and int(m.emojiId,1)) then return false end
    if m.sessionType==PRIVATE then
      if not known(peer(p,m)) or m.sessionId~=tostring(peer(p,m))
          or m.fromUin~=p.actor.uin and m.toUin~=p.actor.uin then return false end
    elseif m.toUin~=0 or m.sessionType==UNION and not int(tonumber(m.sessionId),1)
        or m.sessionType==WORLD and m.sessionId~=lines[1].sessionId and m.sessionId~=lines[2].sessionId then
      return false
    end
  end
  return true
end

return Social
