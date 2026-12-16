-- Exercise D415's ordinary item attachment contract without an account,
-- device or service. Only the checked-in local seed and this test slot exist.
-- docs/mail-catalog.md lists the categories and effects checked here.
local root, reference = table.unpack(arg)
package.path = "runtime/?.lua;"..reference.."/?.lua;"..package.path
local json, Mail = require("StandaloneJson"), require("StandaloneMail")
local Items, Wallet = require("StandaloneItems"), require("StandaloneWallet")
local Clock, Energy = require("StandaloneClock"), require("StandaloneEnergy")
local Passport, Purchase = require("StandalonePassport"), require("StandalonePurchase")
local Bootstrap = require("StandaloneBootstrap")
local now = 1797300000
local shared = {json=json, items=Items, wallet=Wallet, mail=Mail, energy=Energy, passport=Passport,
  purchase=Purchase, clock=Clock.new(), clockModule=Clock, limits={[Energy.ENERGY_ITEM]=Energy.overflow}}
Passport.install(nil,shared)
Proto, TableData = require("Proto"),require("TableData")
local pb, protoc = dofile("tests/lua/music_host_pb.lua")(require("Protoc").new())
protoc:load(Proto.Schema)
pb.option("use_default_values")
local util=setmetatable({CS=false},{__index=_G})
for _, key in ipairs({"string","table","math"}) do util[key]=setmetatable({}, {__index=_G[key]}) end
assert(loadfile(reference.."/Util.lua","bt",util))()
local function wire(name, data) return pb.decode(name,pb.encode(name,data)) end
local file=assert(io.open("config/local-seed.json","rb"))
local seed=json.decode(file:read("a"))
file:close()
seed.actor.createStamp=now-86400
seed.actor.level=3 -- this catalog also verifies the open passport's merit counter
assert(Energy.settle(seed,shared,nil,now))
local original=json.encode(seed)
local function fresh() return json.decode(original) end
local function attachment(id, n) return "1:"..id..":"..(n or 1) end
local function grant(p, id, count)
  return Mail.send(p,{title=tostring(id),attachment=attachment(id,count)},now,json)
end
local function verifyItem(p, drop, id, amount)
  local tuple=drop.item
  local row=assert(Items.find(p.items,tuple.uid))
  assert(tuple.itemId==id and tuple.tupleType==1 and tuple.count==amount)
  assert(row.itemId==id and row.uin==p.actor.uin and (row.expireStamp or 0)==0)
  assert(Items.count(p.items,id)==Items.count(seed.items,id)+amount,tostring(id))
  assert(#drop.changeItem==0)
end

-- One fresh mailbox per item. Check the actual original attachment parser,
-- the claim handler, the wallet UID and balance, then reject a second claim.
local catalog, ids, rows = TableData.GetTable("BaseItem"),{},json.array()
for id in pairs(catalog) do ids[#ids+1]=id end
table.sort(ids)
assert(#ids==727)
local function actions(p)
  local writes, replies, uid = {},{},1000
  Mail.bind(replies,p,function(name, apply)
    writes[name]=function(request)
      return apply(p,request,nil,function() uid=uid+1; return uid end,now)
    end
  end,json,shared)
  return writes,replies
end
for _, id in ipairs(ids) do
  local p=fresh()
  local uid, failed=grant(p,id)
  assert(uid==1,tostring(id)..": send "..tostring(failed))
  local writes,replies=actions(p)
  local mail=wire("GetAllMailsRsp",replies.GetAllMailsReq({}, {now=now})).mails[1]
  local preview=util.GetConfigItemList(util.Split(mail.attachment,"|"),true)
  assert(#preview==1 and preview[1].type==1 and preview[1].id==id and preview[1].value==1)
  local result, reason=writes.FetchMailAttachmentReq({mailUid=uid})
  assert(result,tostring(id)..": single "..tostring(reason))
  local reply=wire("FetchMailAttachmentRsp",result)
  assert(#reply.items==1 and #reply.fetchedUidLst==1 and reply.fetchedUidLst[1]==uid)
  assert(p.mail.mails[1].read and p.mail.mails[1].fetched and Mail.valid(p,json))
  verifyItem(p,reply.items[1],id,1)
  local again, code=writes.FetchMailAttachmentReq({mailUid=uid})
  assert(not again and code=="MAIL_ALREADY_FETCHED")
  local cfg=catalog[id]
  rows[#rows+1]={id=id,type=cfg.type,bag=cfg.bagType or 0,hasName=cfg.name~=nil,hasIcon=cfg.icon~=nil}
end

-- Repeat the whole catalog in a real PackedStore transaction. Read the
-- resulting file back, verify every stack and replay the identical request.
if package.config:sub(1,1)=="\\" then
  local rename, serial=os.rename,0
  os.rename=function(src,dst)
    if rename(src,dst) then return true end
    serial=serial+1
    assert(rename(dst,root.."/old-"..serial))
    return rename(src,dst)
  end
end
local store=require("PackedStore").new(root,json,seed,nil,function(p,codec)
  return Bootstrap.validProfile(p,codec) and Items.valid(p,codec) and Mail.valid(p,codec)
    and Energy.valid(p,codec) and Passport.valid(p,codec)
end)
local snap=assert(store:load())
snap=assert(store:transact(snap.revision,nil,{},function(p)
  for i,id in ipairs(ids) do assert(grant(p,id)==i) end
  assert(grant(p,21000001,5)==#ids+1)
  return {}
end))
local session={}
function session:transact(key, request, apply)
  return store:transact(snap.revision,key,request,apply,snap.session)
end
local function bind()
  local replies={}
  Bootstrap.bind(replies,snap,json,{Mail,Energy,Passport,Purchase},shared)
  return replies
end
local function claimAll()
  local result, reason, _, saved=bind().FetchMailAttachmentReq({mailUid=0},{session=session,sequence=1,now=now})
  assert(result,reason)
  snap=saved
  return wire("FetchMailAttachmentRsp",result)
end
assert(#bind().GetAllMailsReq({}, {now=now}).mails==#ids+1)
local claimed=claimAll()
assert(#claimed.items==#ids and #claimed.fetchedUidLst==#ids+1)
-- GetItemTips deliberately omits type 10 after the wallet has credited it.
-- Capture the stock window input, without claiming to render Unity assets.
local popup
WinResConfig={GetItemTipsWindow={name="GetItemTipsWindow"}}
function OpenWindow(name, _, list)
  assert(name==WinResConfig.GetItemTipsWindow.name)
  popup=list
end
require("GetItemTips").Show(claimed.items)
assert(#popup==#ids-1 and catalog[21000016].type==10)
for _, tuple in ipairs(popup) do assert(tuple.itemId~=21000016) end
local revision=snap.revision
assert(#claimAll().items==#ids and snap.replayed and snap.revision==revision)
snap=assert(store:load())
local p=snap.profile
assert(snap.revision==revision and not snap.recovered and #p.items==#ids)
local seen={}
for i,id in ipairs(ids) do
  local drop=claimed.items[i]
  verifyItem(p,drop,id,id==21000001 and 6 or 1)
  assert(not seen[drop.item.uid])
  seen[drop.item.uid]=true
end
for i,uid in ipairs(claimed.fetchedUidLst) do
  local mail=p.mail.mails[i]
  assert(uid==mail.mailUid and mail.read and mail.fetched)
end

-- A wallet grant does not imply progression. 21000015 is an exception
-- for tracking the daily merit task, not an immediate passport XP award.
local replies=bind()
local pass=replies.GetBattlePassInfoReq({}, {now=now}).info[1]
local purchase=replies.PurchaseGetReq({}, {now=now})
assert(pass.lv==0 and pass.exp==0 and pass.expLimit==0 and not pass.isUnLock and #pass.openList==1)
assert(pass.dailyTask[3].value==1 and not purchase.isBought and not next(purchase.monthCardDay))
assert(p.actor.level==seed.actor.level and p.actor.exp==seed.actor.exp and #p.actor.attrItemIds==0)
assert(json.encode(p.cards)==json.encode(seed.cards) and #p.badges==0 and not p.purchase)
assert(replies.GetEnergyRecoverInfoReq().info.curEnergy==81)

-- Exercise the actual post-claim handlers on a detached copy. An ordinary
-- package is one item until the relevant gameplay action consumes it.
local usable=json.decode(json.encode(p))
local Packages=require("StandalonePackages")
shared.badges=require("StandaloneBadges")
local counter=2000
local function allocate() counter=counter+1; return counter end
local function use(id, choice)
  local row=assert(Items.stack(usable.items,id))
  return assert(Packages.useItem(usable,{itemUid=row.itemUid,count=1,params=choice},
    shared,allocate,now,json))
end
assert(#use(21090007,"1").items==1 and #usable.badges==1)
assert(#use(21090055).items==3 and #usable.badges==4)
local opals=Items.count(usable.items,21000001)
assert(use(21000002).items[1].item.count==120 and Items.count(usable.items,21000001)==opals+120)
local energyActions={}
Energy.bind({},usable,function(name,apply) energyActions[name]=apply end,json,shared)
local herb=Items.stack(usable.items,21110004)
assert(energyActions.ExchangeEnergyReq(usable,{items={[herb.itemUid]=1}},nil,allocate,now))
assert(Items.count(usable.items,21000004)==141)

local probe=fresh()
local sent=assert(Mail.send(probe,{
  attachment="1:21000005:9999|1:21000006:9999|1:21000007:300|1:21000015:40|1:21000018:1|1:21000019:1",
},now,json))
assert(actions(probe).FetchMailAttachmentReq({mailUid=sent}))
assert(Items.count(probe.items,21000005)==9999 and Items.count(probe.items,21000006)==9999)
assert(Items.count(probe.items,21000007)==300 and Items.count(probe.items,21000015)==40)
assert(probe.actor.level==3 and probe.actor.exp==0 and json.encode(probe.cards)==json.encode(seed.cards))
local view={}
Passport.bind(view,probe,function() end,json,shared)
local updated=view.GetBattlePassInfoReq({}, {now=now}).info[1]
assert(updated.lv==0 and updated.exp==0 and not updated.isUnLock and updated.dailyTask[3].value==40)
assert(updated.dailyTask[3].state==ProtoEnum.TASK_STATE.FINISHED)

for _, bad in ipairs({
  {"1:99999999:1","INVALID_ITEM"}, {"1:21000001:1|1:99999999:1","INVALID_ITEM"},
  {"1:21000001:0"}, {"1:21000001:-1"}, {"1:21000001:1.5"}, {"1:21000001:1|"},
  {"1:21000001:1||1:21000003:2"}, {"1:0:1"}, {"1:21000001:2147483648","ITEM_OVERFLOW"},
  {"1:21000001:1:2"}, {"bad"}, {false}, {"999:21000001:1"},
  {"5:70140021:1"}, {"6:70160001:1"}, {"7:70181001:1"}, {"8:27000100:1"},
}) do
  local draft=fresh()
  local uid, reason=Mail.send(draft,{attachment=bad[1]},now,json)
  assert(not uid and reason==(bad[2] or "INVALID_MAIL") and not draft.mail)
end
local expired=fresh()
local uid=assert(Mail.send(expired,{sendStamp=now-1,expireStamp=now,attachment="1:21000001:1"},now,json))
local rejected, code=actions(expired).FetchMailAttachmentReq({mailUid=uid})
assert(not rejected and code=="MAIL_EXPIRED" and not expired.mail.mails[1].fetched)
local overflow=fresh()
assert(grant(overflow,21000001))
assert(grant(overflow,21000004,Energy.overflow()-79))
local before=json.encode(overflow)
rejected, code=actions(overflow).FetchMailAttachmentReq({mailUid=0})
assert(not rejected and code=="ITEM_OVERFLOW" and before==json.encode(overflow))
io.write(json.encode(rows))
