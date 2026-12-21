-- T19. Writes run on the slot's transaction draft. The wallet delta is
-- published by Bootstrap before the original mail/code handlers run.
local Mail = {}

-- Opt-in, local to each slot. No mail or extra currency is seeded at login.
local CODES = {
  STARFALL = "1:21000001:1500",
  GIRLCAFE = "1:21000003:5000",
  CAFE2026 = "1:21000004:60",
}

local function integer(value, minimum)
  return math.type(value) == "integer" and value >= minimum
end

local function mailbox(draft, codec)
  if not draft.mail then
    draft.mail = codec.decode('{"schema":1,"mailSeq":0,"nextUid":1,"mails":[],"usedCodes":[]}')
  end
  return draft.mail
end

-- D415 MailWindow resolves icons by id, but opens detail pages by tuple type.
-- A grant must have exactly the same interpretation as the attachment preview.
-- In particular, never skip an empty token or accept partial lists.
local ITEM, CARD, BADGE, FASHION = 1, 2, 3, 4
local tables = {"BaseItem", "BaseCard", "BaseBadge", "BaseFashion"}
-- As in tools/progress_roster.lua, a table row alone isn't enough to
-- preview a member. Two listed outfits have no frozen D415 model assets.
local function playable(id, base)
  local entry = TableData.GetConfig(id, "BaseCardHandBook", true)
  local face = base.fashion_id and TableData.GetConfig(base.fashion_id, "BaseFashion", true)
  return entry and entry.show_type == 1 and face and face.card_id == id and face.show_spine and face.spd
    and TableData.GetConfig(id*1000, "BaseCardQualityUp", true)
    and TableData.GetConfig(base.grow_model_id*1000+1, "BaseCardLevelUp", true)
end

local function attachments(text)
  if type(text) ~= "string" then return end
  local list = {}
  if text == "" then return list end
  for token in (text .. "|"):gmatch("([^|]*)|") do
    local kind, id, count = token:match("^([1234]):(%d+):(%d+)$")
    kind, id, count = tonumber(kind), tonumber(id), tonumber(count)
    if not integer(id, 1) or id > 0x7fffffff or not integer(count, 1) then return end
    if count > 0x7fffffff then return nil, "ITEM_OVERFLOW" end
    if (kind == CARD or kind == FASHION) and count ~= 1 then return end
    local cfg = TableData.GetConfig(id, tables[kind], true)
    if not cfg then return nil, "INVALID_ITEM" end
    if kind == CARD then
      if not playable(id, cfg) then return nil, "INVALID_MEMBER" end
    elseif kind == FASHION then
      local card = cfg.card_id and TableData.GetConfig(cfg.card_id, "BaseCard", true)
      if not card or card.fashion_id == id or not playable(cfg.card_id, card)
          or not cfg.show_spine or not cfg.spd or id == 12002024 or id == 12002034 then
        return nil, "INVALID_FASHION"
      end
    end
    list[#list+1] = {tupleType=kind, itemId=id, count=count}
  end
  return list
end

-- A previously settled expiry cannot be undone by moving the device clock back.
local function effective(profile, now)
  return math.max(now, profile.clock and profile.clock.seen or 0)
end

local function live(row, now)
  return row.expireStamp == 0 or row.expireStamp > now
end

local function reservedFashions(draft, now)
  local reserved = {}
  for key in pairs(draft.unboundFashions or {}) do reserved[tonumber(key)] = true end
  for _, card in ipairs(draft.cards or {}) do
    for key in pairs(card.ownFashionIds or {}) do reserved[tonumber(key)] = true end
  end
  for _, row in ipairs(draft.mail and draft.mail.mails or {}) do
    if not row.fetched and live(row, now) then
      for _, entry in ipairs(attachments(row.attachment) or {}) do
        if entry.tupleType == FASHION then reserved[entry.itemId] = true end
      end
    end
  end
  return reserved
end

local strings = {"identify", "title", "senderName", "content", "attachment", "extra"}
local flags = {"canDelete", "fetched", "read", "cliParse", "canPrior"}
local arrays = {"senderParams", "titleParams", "contentParams"}

local function validFields(row, codec)
  local design=row.localForge
  if design~=nil then
    if row.identify~="offline-workshop" or not codec.isObject(design)
        or not integer(design.main,1) or not integer(design.level,0)
        or not codec.isArray(design.subs) or not codec.isArray(design.plus)
        or #design.subs~=#design.plus then return false end
    for i,key in ipairs(design.subs) do
      if not integer(key,1) or not integer(design.plus[i],0) then return false end
    end
  end
  for _, key in ipairs(strings) do
    if row[key] ~= nil and type(row[key]) ~= "string" then return false end
  end
  for _, key in ipairs(flags) do
    if row[key] ~= nil and type(row[key]) ~= "boolean" then return false end
  end
  for _, key in ipairs(arrays) do
    if row[key] ~= nil then
      if not codec.isArray(row[key]) then return false end
      for _, value in ipairs(row[key]) do if type(value) ~= "string" then return false end end
    end
  end
  return true
end

function Mail.valid(profile, codec)
  local state = profile.mail
  if state == nil then return true end
  if not codec.isObject(state) or state.schema ~= 1 or not integer(state.mailSeq, 0)
      or not integer(state.nextUid, 1) or not codec.isArray(state.mails)
      or not codec.isArray(state.usedCodes) then return false end
  local seen = {}
  for _, row in ipairs(state.mails) do
    if not codec.isObject(row) or not validFields(row, codec)
        or not integer(row.mailUid, 1) or row.mailUid >= state.nextUid or seen[row.mailUid]
        or not integer(row.globalSeq, 0) or row.globalSeq > state.mailSeq
        or not integer(row.sendStamp, 0) or not integer(row.expireStamp, 0)
        or type(row.attachment) ~= "string" or type(row.read) ~= "boolean"
        or type(row.fetched) ~= "boolean" or type(row.canDelete) ~= "boolean" then return false end
    seen[row.mailUid] = true
  end
  for _, code in ipairs(state.usedCodes) do
    -- A retired code remains spent if a later version brings it back.
    if type(code) ~= "string" or code == "" or code ~= code:upper() or seen[code] then return false end
    seen[code] = true
  end
  return true
end

-- For other local producers. Call inside a transaction and propagate failures.
-- The packed runtime supplies its JSON codec in the enclosing scope.
function Mail.send(draft, fields, now, codec)
  codec = codec or json or require("StandaloneJson")
  if type(fields) ~= "table" or not validFields(fields, codec) or not integer(now, 0) then
    return nil, "INVALID_MAIL"
  end
  local sent, expires = fields.sendStamp, fields.expireStamp
  if sent == nil then sent = now end
  if expires == nil then expires = 0 end
  if not integer(sent, 0) or not integer(expires, 0) or (expires ~= 0 and expires <= sent) then
    return nil, "INVALID_MAIL"
  end
  local text = fields.attachment or ""
  local list, code = attachments(text)
  if not list then return nil, code or "INVALID_MAIL" end
  -- A three-part extra value overrides the visible quantity in MailWindow.
  if fields.extra and fields.extra:match("^[^|]*|[^|]*|[^|]*$") then return nil, "INVALID_MAIL" end
  local reserved, badges = nil, 0
  for _, grant in ipairs(list) do
    if grant.tupleType == FASHION then
      reserved = reserved or reservedFashions(draft, effective(draft, now))
      if reserved[grant.itemId] then return nil, "FASHION_OWNED" end
      reserved[grant.itemId] = true
    elseif grant.tupleType == BADGE then
      badges = badges + grant.count
      if badges > TableData.GetConfig(70010032, "BaseFixed").int_value then return nil, "BADGE_FULL" end
    end
  end
  local state = mailbox(draft, codec)
  local uid = state.nextUid
  if not integer(uid, 1) or uid == math.maxinteger then return nil, "MAIL_UID_EXHAUSTED" end
  if state.mailSeq == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
  state.mailSeq, state.nextUid = state.mailSeq+1, uid+1
  local row = {
    mailUid=uid, globalSeq=state.mailSeq, sendStamp=sent, expireStamp=expires,
    identify=fields.identify or "", title=fields.title or "系统邮件",
    senderName=fields.senderName or "星落单机版", content=fields.content or "",
    attachment=text, extra=fields.extra or "", canDelete=fields.canDelete ~= false,
    fetched=false, read=false, cliParse=fields.cliParse == true, canPrior=fields.canPrior == true,
  }
  for _, key in ipairs(arrays) do row[key] = fields[key] end
  -- Keep the row independent of mutable caller-owned parameter lists.
  state.mails[#state.mails+1] = codec.decode(codec.encode(row))
  return uid
end

-- Compose local mail only. Inventory is changed by the normal attachment transaction.
local GM={}
Mail.workshop=GM
local function cfg(tableName,id)
  if integer(id,1) then return TableData.GetConfig(id,tableName,true) end
end
local function label(row,k)
  local v=row and row[k or "name"]
  if type(v)=="function" then
    local ok,name=pcall(v)
    v=ok and name or nil
  end
  return type(v)=="string" and v or ""
end
local function ids(pool)
  local list={}
  for _,pair in ipairs(pool) do list[#list+1]=tonumber(pair:match("^%d+")) end
  return list
end
local function stat(id)
  local row=cfg("BaseBadgeAttribute",id)
  return row and row.value:match("^(%d+:%d+):")
end
function GM.attribute(id,level)
  local a=cfg("BaseBadgeAttribute",id)
  local op,target,value=a.value:match("^(%d+):(%d+):(%-?%d+)$")
  local name=label(cfg("BaseAttribute",tonumber(target)),"display_name")
  if name=="" then name=({[1]="攻击力",[2]="防御力",[3]="生命值",[4]="攻击力",[5]="防御力",[6]="生命值",[7]="暴击率",[8]="暴击伤害",[9]="格挡率",[10]="格挡强度",[11]="攻速",[12]="移速",[14]="治疗效果"})[a.type] or tostring(target) end
  if op=="2" then name=name.."%" end
  local raw=tonumber(value)+(a.value_add or 0)*level
  local pct=op=="2" or a.show_type==2 or a.show_type==4
  local out=pct and (("%.2f"):format(math.abs(raw)/100):gsub("0+$",""):gsub("%.$","").."%") or tostring(math.abs(raw))
  return name,((raw<0 and a.show_type~=4) and "−" or "+")..out
end
function GM.pool(base,level,main)
  if not base or not integer(level,0) or level>base.level_max then return end
  local model={mains=ids(base.main_attribute),subs={},n=base.vice_initial_num,points=0,gold=0}
  local matched=false
  for _,id in ipairs(model.mains) do if id==main then matched=true end end
  if main and not matched then return end
  for _,id in ipairs(ids(base.vice_attribute)) do
    if not main or stat(id)~=stat(main) then model.subs[#model.subs+1]=id end
  end
  for i=1,level do
    local cur=cfg("BaseBadgeLevelUp",base.grow_model_id*1000+i)
    local last=cfg("BaseBadgeLevelUp",base.grow_model_id*1000+i-1)
    model.gold=model.gold+last.next_exp*last.cost_money
    if cur.vice_type==1 then model.n=model.n+1
    elseif cur.vice_type==2 then model.points=model.points+1 end
  end
  return model
end
local function recipe(id,r)
  if type(r)~="table" or not integer(r.main,1) or type(r.subs)~="table" or type(r.plus)~="table" then return end
  local model=GM.pool(cfg("BaseBadge",id),r.level,r.main)
  if not model or #r.subs~=model.n or #r.plus~=model.n then return end
  local left,allowed=model.points,{}
  for _,sid in ipairs(model.subs) do allowed[sid]=true end
  for i=1,model.n do
    local sid,n=r.subs[i],r.plus[i]
    if not allowed[sid] or not integer(n,0) or n>left then return end
    allowed[sid]=nil
    left=left-n
  end
  if left==0 then return model end
end
function GM.forge(p,id,n,allocate,j,r)
  local m=recipe(id,r)
  if not m then return nil,"INVALID_BADGE" end
  if not integer(n,1) or n>cfg("BaseFixed",70010032).int_value-#p.badges then return nil,"BADGE_FULL" end
  local added={}
  for _=1,n do
    local uid=allocate()
    if not integer(uid,1) then return nil,"COUNTER_EXHAUSTED" end
    local b={uin=p.actor.uin,badgeUid=uid,badgeId=id,wearCardId=0,level=r.level,exp=0,costGold=m.gold,
      isNew=true,locked=false,mainAttribute=r.main,viceAttributes=j.array(),
      attributeLevels={[tostring(r.main)]=r.level},resetViceAttributeLevels={}}
    for i=1,m.n do
      b.viceAttributes[i]=r.subs[i]
      b.attributeLevels[tostring(r.subs[i])]=r.plus[i]
    end
    p.badges[#p.badges+1]=b
    added[#added+1]=b
  end
  return added
end
local catalog,byKey,suits
local class={[1]="货币",[2]="货币",[3]="货币",[4]="体力",[5]="资历",[16]="刻印",[101]="养成",[102]="材料",[103]="信物",[104]="信物",[105]="徽章材料",[106]="收藏",[107]="采集",[108]="铭牌",[109]="头像框",[110]="表情",[116]="收藏",[201]="礼包",[202]="礼包",[203]="礼包",[204]="礼包",[205]="礼包",[301]="竞技场地图",[302]="竞技场建筑",[401]="策略点"}
function GM.list()
  if catalog then return catalog,suits end
  local rows,keys,groups={},{},{}
  for k,t in ipairs(tables) do
    for id,b in pairs(TableData.GetTable(t)) do
      if k==ITEM or k==BADGE or attachments(k..":"..id..":1") then
        local name,tag,art,more=label(b),class[b.type] or "道具",b.icon,""
        if k==ITEM then
          if b.type==104 then
            local card=cfg("BaseCard",tonumber((b.effect_value or ""):match("^%d+")))
            local who=label(card)
            if who=="" then who=tostring(id) end
            name=who.."的信物"
          end
          if name=="" or name:find("%%s") then name=id==21000016 and "内部勋绩" or tag.." "..(b.effect_value or id) end
          if b.type==16 then more=" Lv."..cfg("BaseSeal",id).level end
        elseif k==CARD then
          tag="成员"
          art=cfg("BaseFashion",b.fashion_id).head_icon_square
        elseif k==FASHION then
          tag="衣装"
          art=b.head_icon_square
          local who=label(cfg("BaseCard",b.card_id))
          name=who.." · "..(name~="" and name or ("衣装 "..(b.sort or id)))
        else
          tag="徽章"
          local suit=cfg("BaseBadgeSuitGroup",b.suit_group_id)
          local ref=groups[suit.id] or {name=label(suit),id=suit.id,order=suit.sort or suit.id,icon=suit.icon,map={}}
          groups[suit.id]=ref
          ref.map[b.star*10+b.type]=b
          more=" "..b.star.."★"
        end
        if name=="" then name=tag.." "..id end
        local key=k..":"..id
        local extra=k==BADGE and groups[b.suit_group_id].name or ""
        local row={k=k,id=id,name=name..more,tag=tag,key=key,icon=art,raw=b,
          limit=k==ITEM and (b.mail_limit or 99999999) or k==BADGE and cfg("BaseFixed",70010032).int_value or 1}
        row.search=(row.name.." "..tag.." "..id.." "..extra):lower()
        rows[#rows+1]=row
        keys[key]=row
      end
    end
  end
  local all={}
  for _,v in pairs(groups) do all[#all+1]=v end
  table.sort(all,function(a,b) return a.order<b.order end)
  table.sort(rows,function(a,b) return a.k<b.k or a.k==b.k and a.id<b.id end)
  catalog,byKey,suits=rows,keys,all
  return catalog,suits
end
function GM.lookup(key)
  GM.list()
  return byKey[key]
end
function GM.describe(row,r)
  if not r then return row.tag.."  ·  "..row.name end
  local function show(id,n)
    local name,value=GM.attribute(id,n)
    return name.." "..value
  end
  local a={label(cfg("BaseBadgeSuitGroup",row.raw.suit_group_id)).."  "..row.name.."  Lv."..r.level,"主属性   "..show(r.main,r.level)}
  local sub={}
  for i,id in ipairs(r.subs) do
    sub[#sub+1]=show(id,r.plus[i]).." ("..r.plus[i].."次)"
  end
  return table.concat(a,"\n").."\n"..table.concat(sub,"   /   ")
end
function GM.post(p,req,shared,now)
  if type(req)~="table" or type(req.key)~="string" then return nil,"INVALID_ITEM" end
  local row=GM.lookup(req.key)
  local n,r=req.count,req.design
  if not row or not integer(n,1) or n>row.limit then return nil,"BAD_COUNT" end
  if r~=nil and (row.k~=BADGE or not recipe(row.id,r)) then return nil,"INVALID_BADGE" end
  if row.k==ITEM or row.k==BADGE then
    local total=row.k==BADGE and #p.badges or shared.items.count(p.items,row.id)
    for _,m in ipairs(p.mail and p.mail.mails or {}) do
      if not m.fetched and live(m,effective(p,now)) then
        for _,v in ipairs(attachments(m.attachment) or {}) do
          if v.tupleType==row.k and (row.k==BADGE or v.itemId==row.id) then total=total+v.count end
        end
      end
    end
    if row.k==BADGE then
      if n>row.limit-total then return nil,"BADGE_FULL" end
    else
      local cap=shared.limits and shared.limits[row.id]
      if n>(cap and cap() or 0x7fffffff)-total then return nil,"ITEM_OVERFLOW" end
    end
  end
  local uid,code=Mail.send(p,{senderName=r and "徽章工坊" or "单机物资处",title=(r and "定制徽章" or "GM 发放").." · "..row.name,
    attachment=row.key..":"..n,content=GM.describe(row,r).."\n数量   ×"..n.."\n领取后存入当前存档。",identify="offline-workshop"},now,shared.json)
  if not uid then return nil,code end
  if r then p.mail.mails[#p.mail.mails].localForge=shared.json.decode(shared.json.encode(r)) end
  return {mailUid=uid}
end

local function grant(draft, list, shared, allocate, now, codec)
  local rewards, reason
  local assets, seen, grants, xp = false, {}, {}, 0
  for _, entry in ipairs(list) do
    local kind, id = entry.tupleType, entry.itemId
    -- A wardrobe purchase after delivery must not block this letter or
    -- other attachments in the same claim-all.
    if kind ~= FASHION or (not seen[id] and not shared.rewards.ownsFashion(draft, id)) then
      if kind == FASHION then seen[id] = true end
      if kind ~= ITEM then assets = true end
      if entry.workshopXP then xp=xp+entry.count else grants[#grants+1]=entry end
    end
  end
  if #grants == 0 and xp==0 then return codec.array() end
  if #grants==0 then rewards={}
  elseif assets then
    rewards, reason = shared.rewards.apply(draft, {}, grants, shared, allocate, now)
  else
    local batch, code = shared.wallet.apply(draft, {}, grants, shared, allocate, now)
    if not batch then return nil, code end
    rewards, reason = shared.wallet.rewardTuples(batch)
  end
  if not rewards then return nil, reason end
  if xp>0 then
    local more,why=shared.rewards.applyTeam(draft,{},{{tupleType=ITEM,itemId=21000005,count=xp}},shared,allocate,now)
    if not more then return nil,why end
    for _,entry in ipairs(more) do rewards[#rewards+1]=entry end
  end
  local drops = codec.array()
  for i, tuple in ipairs(rewards) do
    drops[i] = {item=tuple, changeItem=codec.array(), isNew=tuple.tupleType ~= ITEM}
  end
  return drops
end

function Mail.deadline(profile)
  local due, seen = math.maxinteger, effective(profile, 0)
  if profile.mail then
    for _, row in ipairs(profile.mail.mails) do
      if row.expireStamp > seen then due = math.min(due, row.expireStamp) end
    end
  end
  return due
end

local function find(draft, uid, now)
  if not integer(uid, 1) then return nil, "INVALID_MAIL" end
  for index, row in ipairs(draft.mail and draft.mail.mails or {}) do
    if row.mailUid == uid then
      if not live(row, effective(draft, now)) then return nil, "MAIL_EXPIRED" end
      return row, nil, index
    end
  end
  return nil, "MAIL_NOT_EXIST"
end

function Mail.bind(replies, profile, write, codec, shared)
  -- D415 replaces MailData.mails on each response, including after a slot switch.
  replies.GetAllMailsReq = function(_, context)
    local state, list = profile.mail, codec.array()
    local now = effective(profile, context and context.now or shared.clock:now())
    if state then
      for _, row in ipairs(state.mails) do
        if live(row, now) then
          local public=row
          if row.localForge then
            public={}
            for key,value in pairs(row) do if key~="localForge" then public[key]=value end end
          end
          list[#list+1]=public
        end
      end
    end
    return {mailSeq=state and state.mailSeq or 0, mails=list}
  end

  write("MarkMailReadReq", function(draft, request, _, _, now)
    local row, code = find(draft, request.mailUid, now)
    if not row then return nil, code end
    if not row.read then
      if draft.mail.mailSeq == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
      draft.mail.mailSeq = draft.mail.mailSeq+1
      row.read, row.globalSeq = true, draft.mail.mailSeq
    end
    return {}
  end)

  write("FetchMailAttachmentReq", function(draft, request, _, allocate, now)
    local state, uid, targets = draft.mail, request.mailUid, {}
    if not integer(uid, 0) then return nil, "INVALID_MAIL" end
    if uid > 0 then
      local row, code = find(draft, uid, now)
      if not row then return nil, code end
      if row.fetched then return nil, "MAIL_ALREADY_FETCHED" end
      if row.attachment == "" then return nil, "MAIL_NO_ATTACHMENT" end
      targets[1] = row
    elseif state then
      for _, row in ipairs(state.mails) do
        if not row.fetched and row.attachment ~= "" and live(row, effective(draft, now)) then
          targets[#targets+1] = row
        end
      end
    end
    if #targets == 0 then return {fetchedUidLst=codec.array(), items=codec.array()} end
    if state.mailSeq > math.maxinteger-#targets then return nil, "COUNTER_EXHAUSTED" end
    local grants = {}
    for _, row in ipairs(targets) do
      local list, code = attachments(row.attachment)
      if not list then return nil, code or "INVALID_MAIL" end
      if row.localForge then
        if row.identify~="offline-workshop" or #list~=1 or list[1].tupleType~=BADGE then return nil,"INVALID_BADGE" end
        list[1].localForge=row.localForge
      end
      for _, tuple in ipairs(list) do
        if row.identify=="offline-workshop" and tuple.tupleType==ITEM and tuple.itemId==21000005 then
          tuple.workshopXP=true
        end
        grants[#grants+1] = tuple
      end
    end
    local drops, code = grant(draft, grants, shared, allocate, now, codec)
    if not drops then return nil, code end
    local uids = codec.array()
    for i, row in ipairs(targets) do
      state.mailSeq = state.mailSeq+1
      row.read, row.fetched, row.globalSeq = true, true, state.mailSeq
      uids[i] = row.mailUid
    end
    return {fetchedUidLst=uids, items=drops}
  end, function(_, _, saved)
    local result = saved.receipt.result
    if not saved.replayed and #result.items == 0 and #result.fetchedUidLst > 0 and FloatTipsUtil then
      FloatTipsUtil.ShowWarnTips("衣装已拥有，邮件已领取")
    end
  end)

  write("DeleteMailReq", function(draft, request, _, _, now)
    local row, code, index = find(draft, request.mailUid, now)
    if not row then return nil, code end
    if not row.canDelete then return nil, "MAIL_CANNOT_DELETE" end
    if not row.fetched and row.attachment ~= "" then return nil, "MAIL_NOT_FETCHED" end
    if draft.mail.mailSeq == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
    table.remove(draft.mail.mails, index)
    draft.mail.mailSeq = draft.mail.mailSeq+1
    return {}
  end)

  write("UseExchangeCodeReq", function(draft, request, _, allocate, now)
    local code = type(request.code) == "string" and request.code:upper() or ""
    local text = CODES[code]
    if not text then return nil, "EXCHANGE_CODE_INVALID" end
    local state = mailbox(draft, codec)
    for _, used in ipairs(state.usedCodes) do
      if used == code then return nil, "EXCHANGE_CODE_USED" end
    end
    local drops, failure = grant(draft, attachments(text), shared, allocate, now, codec)
    if not drops then return nil, failure end
    state.usedCodes[#state.usedCodes+1] = code
    return {code=code, rewards=drops}
  end, function(_, _, saved)
    -- The original profile material list only redraws on open and on an
    -- energy timer. Refresh it after SyncItemsRsp and the redemption reply.
    local player = WinResConfig and WinResConfig.PlayerWindow
    if player and not saved.replayed and UIMgr:IsWindowOpen(player.name) then
      require("PlayerWindow").UpdateResources()
    end
  end)
end

function Mail.refresh(replies, now, push)
  if not MailData or not MailService then return end
  push("GetAllMailsRsp", replies.GetAllMailsReq(nil, {now=now}))
  local window = WinResConfig.MailWindow
  if window and UIMgr:IsWindowOpen(window.name) then
    -- GetAllMailsRsp replaces the model only. The original DELETE event also
    -- rebuilds the rows and releases the detail view for an expired letter.
    MailData.deleteTempId = nil
    UIMgr:SendWindowMessage(window.name, WindowMsgEnum.Mail.DELETE, nil)
  end
end

function Mail.install(trace)
  -- D415 displays zero as permanent, yet checks only expiry > current time
  -- for the home indicator. Keep the native check for finite letters.
  local ok = pcall(require, "RedDot_Mail")
  if not ok or not RedDot_Mail or not RedDot_Mail.CanGetItem then
    if trace then trace("mail-indicator-unavailable") end
    return
  end
  local original = RedDot_Mail.CanGetItem
  RedDot_Mail.CanGetItem = function()
    if not MailData then return false end
    if original() then return true end
    for _, row in ipairs(MailData.mails or {}) do
      if row.expireStamp == 0 and not row.fetched and row.attachment and row.attachment ~= "" then return true end
    end
    return false
  end
end

return Mail
