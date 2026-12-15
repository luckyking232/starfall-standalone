-- Called from tools.send_slot_mail, with cwd set to a disposable staging
-- directory. The input slot lives outside this directory.
local root = arg[1]
package.path = root.."/runtime/?.lua;"..root.."/.local/reference/?.lua;"..package.path
local json, Store = require("StandaloneJson"), require("PackedStore")
local Bootstrap, Mail = require("StandaloneBootstrap"), require("StandaloneMail")
local Energy = require("StandaloneEnergy")
TableData, Proto = require("TableData"), require("Proto")
local request = json.decode(io.read("a"))
assert(json.isArray(request.letters) and #request.letters > 0, "empty batch")
local function validate(p, codec)
  if not Bootstrap.validProfile(p,codec) then return false end
  for _,name in ipairs({"Members","Teams","Items","Energy","Growth","Badges","Story","Guild",
      "GuildBattle","Seals","Mail","Rewards","Shop","Passport","Purchase"}) do
    if not require("Standalone"..name).valid(p,codec) then return false end
  end
  return true
end

-- Windows CRT rename cannot replace. Relocate just the staged predecessor
-- once, leaving PackedStore responsible for the backup and pending files.
if package.config:sub(1,1) == "\\" then
  local rename = os.rename
  os.rename = function(src,dst)
    if dst == "./StarfallStandalone/profile.json" then
      assert(rename(dst,dst..".original"))
    end
    return rename(src,dst)
  end
end

local store = Store.new(".",json,nil,nil,validate,Bootstrap.migrateLegacy,1)
local snapshot = assert(store:load())
assert(not snapshot.recovered)
local now = math.max(request.now or os.time(), snapshot.profile.clock and snapshot.profile.clock.seen or 0)
local file = assert(io.open("./StarfallStandalone/profile.json","rb"))
local ledger = json.decode(file:read("a")).profile._store
assert(file:close())

-- Check one-click claimability of this batch on a separate draft. The real
-- slot keeps its wallet, inventory UID floor and unread flags unchanged.
local function preview(draft,first)
  local badges = require("StandaloneBadges")
  local shared = {items=require("StandaloneItems"),wallet=require("StandaloneWallet"),
    json=json, clock=require("StandaloneClock").new(), rewards=require("StandaloneRewards"),
    members=require("StandaloneMembers"), story=require("StandaloneStory"),
    badges=badges, badgeRules=badges.localRules,
    limits={[Energy.ENERGY_ITEM]=Energy.overflow}}
  local check = json.decode(json.encode(draft))
  local batch = json.array()
  for i=first,#check.mail.mails do batch[#batch+1]=check.mail.mails[i] end
  check.mail.mails = batch
  local fetch
  Mail.bind({},check,function(name,fn)
    if name=="FetchMailAttachmentReq" then fetch=fn end
  end,json,shared)
  local uid = ledger and ledger.lastUid or 0
  for _,v in ipairs(check.cards) do uid=math.max(uid,v.cardUid) end
  for _,v in ipairs(check.badges) do uid=math.max(uid,v.badgeUid) end
  for _,v in ipairs(check.items) do uid=math.max(uid,shared.items.uid(v)) end
  local result,reason = fetch(check,{mailUid=0},nil,function()
    if uid==math.maxinteger then return end
    uid=uid+1
    return uid
  end,now)
  if not result then return nil,reason end
  if not validate(json.decode(json.encode(check)),json) then return nil,"INVALID_CLAIM" end
  return result
end

local function deliver(draft)
  local first = (draft.mail and #draft.mail.mails or 0)+1
  local uids = json.array()
  for i,fields in ipairs(request.letters) do
    local uid,reason = Mail.send(draft,fields,now,json)
    if not uid then return nil,"letter "..i.." "..tostring(reason) end
    uids[i]=uid
  end
  local claim,reason = preview(draft,first)
  if not claim then return nil,reason end
  return {mailUids=uids,sendStamp=now,attachmentMails=#claim.fetchedUidLst,stacks=#claim.items}
end
local saved = assert(store:transact(snapshot.revision,request.key,{sha256=request.digest},deliver,snapshot.session))
local reread = assert(store:load())
assert(not reread.recovered and reread.revision==saved.revision and reread.session==snapshot.session)
local result = saved.receipt.result
io.write(json.encode({key=request.key,replayed=saved.replayed,revision=saved.revision,
  session=saved.session,mailUids=result.mailUids,sendStamp=result.sendStamp,
  attachmentMails=result.attachmentMails,stacks=result.stacks}))
