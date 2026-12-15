-- Exercise each configured id in a fresh draft. Keep Unity rendering and
-- animation outside this host test, but use the actual D415 item-frame code.
local reference = arg[1]
package.path = "runtime/?.lua;" .. reference .. "/?.lua;" .. package.path
local json, Mail = require("StandaloneJson"), require("StandaloneMail")
local Bootstrap, Growth = require("StandaloneBootstrap"), require("StandaloneGrowth")
local shared = {json=json, members=require("StandaloneMembers"), badges=require("StandaloneBadges"),
  rewards=require("StandaloneRewards"), items=require("StandaloneItems"), wallet=require("StandaloneWallet")}
local pb, parser = dofile("tests/lua/music_host_pb.lua")(require("Protoc").new())
package.loaded.pb, package.loaded.Protoc = pb, parser
Proto, TableData = require("Proto"), require("TableData")
parser:load(Proto.Schema)
pb.option("use_default_values")
local util = setmetatable({CS=false}, {__index=_G})
for _, key in ipairs({"string","table","math"}) do
  util[key] = setmetatable({}, {__index=_G[key]})
end
assert(loadfile(reference.."/Util.lua", "bt", util))()
Split, GetConfigItemList = util.Split, util.GetConfigItemList
local file = assert(io.open("config/local-seed.json", "rb"))
local seed = file:read("a")
file:close()
local now = 1797195600
math.randomseed(415)

local function noop() end
local function component()
  return {
    onClick={Set=function(self, callback) self.click=callback end},
    GetChild=function(self,key)
      if not self[key] then self[key]=component() end
      return self[key]
    end,
  }
end
Net = {AddListener=noop}
UIMgr = {CreateObject=component, SendWindowMessage=noop,
  GetItemUrl=function(_, package, name) return package..":"..name end}
WinResConfig = setmetatable({}, {__index=function(_,name) return {name=name} end})
WindowMsgEnum, RED_DOT_DATA_TYPE, RedDotMgr = {Mail={REFRESH_LIST=1}}, {MAIL=1}, {UpdateNode=noop}
TimerUtil, RES_PATH_PREFIX = {setTimeout=noop}, {GET_ITEM_PATH="reward%d"}
HEAD_ICON_TYPE_ENUM = {RECT=1}
function ChangeUIController(row,key,value) row[key]=value end
UIUtil = require("UIUtil")
UIUtil.SetHolderCenter, UIUtil.SetEffectToUI = noop, noop
UIUtil.SetHeadByFaceId = function(id,row)
  row.url = UIUtil.GetResUrl(TableData.GetConfig(id,"BaseFashion").head_icon_rect)
end
package.loaded.Mail_MailWindowByName, package.loaded.ItemGetShow_GetItemTipsWindowByName = true, true
local inbox, popup = require("MailWindow"), require("GetItemTipsWindow")
require("MailData")
require("MailService")
GetItemTips = require("GetItemTips")

local frame, opened, payload
local function capture(_, row)
  assert(not frame, "one attachment should create just one frame")
  frame = row
end
local itemList = {ItemList={AddChild=capture}}
assert(debug.setupvalue(inbox.InitAttachment, 2, {Main={Item=itemList}})=="uis")
assert(debug.setupvalue(popup.InitList, 5, {Main={GetItemTips1={Item=itemList}}})=="uis")
function OpenWindow(name, _, rows, notSort)
  opened, payload = name, rows
  if name=="GetItemTipsWindow" then
    assert(debug.setupvalue(popup.InitList, 1, rows)=="msg")
    assert(debug.setupvalue(popup.InitList, 2, notSort)=="notSort")
    popup.InitList()
  end
end
local function preview(text)
  frame, opened, payload = nil, nil, nil
  inbox.InitAttachment(text, "")
  assert(frame, text)
  local button = frame.ItemCardPic or frame.ItemLoader
  if button and button.onClick.click then button.onClick.click() end
  return button and (button.ItemLoader or button).url, opened
end
local function display(result)
  frame, opened, payload = nil, nil, nil
  local name = "FetchMailAttachmentRsp"
  MailService.FetchMailAttachmentRsp(pb.decode(name,pb.encode(name,result)))
  return opened
end

local function draftFor(kind, id)
  local draft = json.decode(seed)
  -- Also exercise the starters as first-time grants, without making the
  -- draft invalid or dropping any other card that will own an outfit.
  if kind==2 then
    for i,card in ipairs(draft.cards) do
      if card.cardId==id then table.remove(draft.cards,i) break end
    end
    local face = TableData.GetConfig(draft.cards[1].cardId,"BaseCard").fashion_id
    draft.actor.faceId, draft.actor.actorHead.fashionId = face, face
    draft.actor.showFashionIds[1], draft.actor.showFashionIndex = face, 0
  end
  return draft
end
local previews = {[2]="CardPreviewWindow",[3]="BadgeUnknownTipsWindow",[4]="ClothesDetailsWindow"}
local popups = {[2]="LotteryPaintingShowWindow",[3]="GetItemTipsWindow",[4]="ClothesGetShowWindow"}
local function exercise(kind, id)
  local draft, text = draftFor(kind,id), kind..":"..id..":1"
  local uid, reason = Mail.send(draft,{attachment=text},now,json)
  if not uid then
    assert(not draft.mail and ((kind==2 and reason=="INVALID_MEMBER" and (id==10000199 or id==10000200))
      or (kind==4 and reason=="INVALID_FASHION")), text.." "..tostring(reason))
    return false
  end
  local icon, detail = preview(draft.mail.mails[1].attachment)
  assert(icon and icon~="" and detail==previews[kind],text)
  local fetch
  Mail.bind({},draft,function(name, fn)
    if name=="FetchMailAttachmentReq" then fetch=fn end
  end,json,shared)
  local result = assert(fetch(draft,{mailUid=uid},nil,function() return 501 end,now))
  assert(#result.items==1 and result.items[1].isNew and result.fetchedUidLst[1]==uid,text)
  local item = result.items[1].item
  assert(item.tupleType==kind and item.itemId==id and item.count==1,text)
  MailData.mails = {{mailUid=uid,attachment=text}}
  assert(display(result)==popups[kind] and MailData.mails[1].fetched,text)
  local saved = json.decode(json.encode(draft))
  assert(Bootstrap.validProfile(saved,json) and Mail.valid(saved,json)
    and Growth.valid(saved,json) and shared.members.valid(saved,json)
    and shared.rewards.valid(saved,json) and shared.badges.valid(saved,json),text)
  assert(saved.mail.mails[1].read and saved.mail.mails[1].fetched,text)
  if kind==2 then
    local card = saved.cards[#saved.cards]
    assert(card.cardId==id and card.cardUid==item.uid and payload[1].item.itemId==id and payload[1].isNew,text)
  elseif kind==3 then
    local badge = saved.badges[1]
    assert(badge.badgeId==id and badge.badgeUid==item.uid and frame.ItemLoader.url==icon,text)
  else
    assert(shared.rewards.ownsFashion(saved,id) and payload[1].id==id and payload[1].new,text)
  end
  return true
end

local function catalog(kind, name, expected, accepted)
  local ids = {}
  for id in pairs(TableData.GetTable(name)) do ids[#ids+1]=id end
  table.sort(ids)
  assert(#ids==expected,name)
  local count = 0
  for _, id in ipairs(ids) do
    if exercise(kind,id) then count=count+1 end
  end
  assert(count==accepted,name.." accepted "..count)
  return count
end
local members = catalog(2,"BaseCard",109,107)
local badges = catalog(3,"BaseBadge",144,144)
local outfits = catalog(4,"BaseFashion",472,201)

-- Probe the raw D415 views separately from the send API. Unsupported
-- tuples must never create a mailbox, even when a partial UI exists.
local function unsupported(kind, id, tableName)
  assert(TableData.GetConfig(id,tableName))
  local text, draft = kind..":"..id..":1", json.decode(seed)
  local uid, code = Mail.send(draft,{attachment=text},now,json)
  assert(not uid and code=="INVALID_MAIL" and not draft.mail,text)
  local icon, detail = preview(text)
  local window = display({fetchedUidLst={},items={{
    item={itemId=id,tupleType=kind,count=1},changeItem={},isNew=true,
  }}})
  if kind==6 then
    assert(detail=="ItemGetTipsWindow" and window=="GetItemTipsWindow",text)
    assert(icon==frame.ItemLoader.url,text)
  else
    assert(not icon and not detail and not window,text)
  end
  return icon
end
unsupported(5,70140001,"BaseStoryCg")
unsupported(7,70181001,"BaseStoryMonster")
unsupported(8,27000301,"BaseGift")
local sounds, icons = 0, 0
for id in pairs(TableData.GetTable("BaseSound")) do
  sounds=sounds+1
  if unsupported(6,id,"BaseSound") then icons=icons+1 end
end
assert(sounds==70 and icons==35)
print(("MAIL_ASSETS_OK %d %d %d"):format(members,badges,outfits))
