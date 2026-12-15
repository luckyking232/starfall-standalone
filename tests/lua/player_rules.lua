-- No resource checkout needed. The packed test separately executes D415.
package.path="runtime/?.lua;"..package.path
local json=require("StandaloneJson")
local player=require("StandalonePlayer")
local items=require("StandaloneItems")
local shared={items=items,wallet=require("StandaloneWallet")}
local config={
  BaseFixed={[70010010]={array_value="1:21000001:300"}},
  BaseCard={[101]={fashion_id=501},[102]={fashion_id=502}},
  BaseFashion={[501]={card_id=101},[502]={card_id=102},[503]={card_id=102},[504]={card_id=103}},
  BaseItem={[21000001]={type=1},[401]={type=108},[402]={type=109}},
}
TableData={GetConfig=function(id,name)return config[name][id] end}
ProtoEnum={TUPLE_TYPE={ITEM=1},ITEM_TYPE={HEAD_ITEM=108,HEAD_RECT_ITEM=109}}
local function slot()
  local data={actor={uin=10001,name="原始",actorHead={fashionId=501},faceId=501},cards={
    {cardId=101},{cardId=102,ownFashionIds={["503"]=1}}},
    unboundFashions={["504"]=1},items={
    {itemUid=1,itemId=21000001,count=299},{itemUid=2,itemId=401,count=1,expireStamp=200},
    {itemUid=3,itemId=402,count=1,expireStamp=210}}}
  local replies={GetSelfDetailInfoReq=function()return {guildName="保留原字段"} end}
  local function write(name,apply,_,project)
    replies[name]=function(req)
      local before=json.encode(data)
      local result,code=apply(data,req,nil,nil,100)
      if not result then assert(before==json.encode(data));return code end
      assert(player.valid(json.decode(json.encode(data)),json))
      return project and project(result,data) or result
    end
  end
  player.bind(replies,data,write,json,shared)
  return data,replies
end

local data,api=slot()
local other=slot()
for _,name in ipairs({"a","　","a\nb","[ff]","AB<","1234567890123","\255\255"}) do
  assert(api.ChangeNameReq({name=name})=="PLAYER_NAME")
end
assert(api.ChangeNameReq({name="A　B"}).actor.name=="AB" and data.items[1].count==299)
assert(api.ChangeNameReq({name="CD"})=="ITEM_NOT_ENOUGH" and data.actor.changeNameCount==1)
assert(api.SetBirthdayReq({birthday=229}).actor.birthday==229)
assert(api.SetBirthdayReq({birthday=901})=="PLAYER_BIRTHDAY_SET")
assert(api.ChangeHeadReq({head={fashionId=504}})=="PLAYER_HEAD")
assert(api.ChangeHeadReq({head={fashionId=503}}).head.fashionId==503)
assert(data.actor.faceId==501)
local head=api.ChangeHeadReq({head={headId=401,headRectId=402,headRectItemUid=3,headRectExtra=888}}).head
assert(head.headRectStamp==210 and head.headRectExtra==0)
player.settle(data,shared,200)
assert(data.actor.actorHead.fashionId==501 and data.actor.actorHead.headRectId==402)
player.settle(data,shared,210)
assert(not data.actor.actorHead.headRectId)
assert(api.SetProfileDisplayCardsReq({cardIds={[1]=102,[3]=101}})=="PLAYER_CARDS")
assert(api.SetProfileDisplayCardsReq({cardIds={102,102}})=="PLAYER_CARDS")
assert(type(api.SetProfileDisplayCardsReq({cardIds={102,101}}))=="table")
api.SetProfileShowResourceReq({hideResource=true})
local shown=api.GetSelfDetailInfoReq()
assert(shown.displayCards[1]==102 and shown.hideResource and shown.guildName=="保留原字段")
assert(not other.playerProfile and not other.actor.birthday and other.actor.name=="原始")
local invalid=json.decode(json.encode(data))
invalid.playerProfile.displayCards[2]=102
assert(not player.valid(invalid,json))
