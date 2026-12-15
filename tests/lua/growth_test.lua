local case, login, menu, drain, path, read, waiter, windows = ...
local id, restart = 10000101, case:find("restart")
local mode = case:match("packed%-growth%-(%a+)")
local now = 1797195600
if mode=="watch" or mode=="legacy" or mode=="playlist" then os.time = function() return now end end
local function card() return CardData.GetCardDataById(id) end
local function count(key) return ActorData.GetItemCount(key) end
local function logs() return read(path .. "diagnostics/lua.log") end
local function clean()
  local log = logs()
  assert(not log:find("dispatch%-error") and not log:find("encode%-error") and not log:find("push%-unknown")
     and not log:find("refresh%-error") and #waiter.waitMsgTable == 0, log)
end
local function flush() drain(); clean() end
local function reject(name,r)
  local before = read(path.."profile.json")
  local failed = false
  Net.Send(name,r,nil,function() failed=true end)
  flush()
  assert(failed and before == read(path.."profile.json"),name.." changed state")
end
local function gain(n)
  local coins, stock = count(21000003), count(21010001)
  CardLevelUpWindow = {RefreshLvUp=function()
    assert(count(21000003)==coins-n and count(21010001)==stock-n)
  end}
  CardService.LevelupCardReq(id, {[103]=n})
  flush()
end
windows.CardDetailsWindow={name="CardDetailsWindow"}
windows.BreachUpTipsWindow={name="BreachUpTipsWindow"}
windows.StarUpTipsWindow={name="StarUpTipsWindow"}
WindowMsgEnum.CardWindow={BREACH_UP=1,PLAY_GROW_UP_VOICE=2,CHANGE_CLOTHES=3}
BUBBLE_TYPE_ENUM={QUALITY=1,GRADE=2}
-- Higher level slots also query the unrelated daily-task collection at login.
DailyTaskService={GetCommonTaskInfoReq=function()
  Net.Send("GetCommonTaskInfoReq", {refreshStamp=0})
end}
Net.AddListener("GetCommonTaskInfoRsp",function(msg) assert(#msg.taskList==0) end)
CardStarUpWindow={ShowCheckEffect=function() end}
local preference = '{"card_hint":"1"}'
local parsed
local function noop() end
local function listener()
  return {Set=function(self, fn) self.callback=fn end, Call=function(self, ...) return self.callback(...) end}
end
local function component()
  return {onClick=listener(), GetChild=function(self,k)
    if not self[k] then self[k]=component() end
    return self[k]
  end}
end
local function hold()
  local member = 10000104
  CardMgr.InitData(member)
  assert(AdventureData.IsStagePassed(50110106)==(mode=="hold"))
  assert(EnterClampUtil.WhetherToEnter(10211,false)==(mode=="hold"))
  if not restart then
    local gesture = {onBegin=listener(),onAction=listener(),onEnd=listener(),Cancel=noop}
    local button = component()
    local bindings, cancelled = 0, nil
    LongPressGesture = {GetLongPressGesture=function(target)
      assert(target==button)
      bindings=bindings+1
      return gesture
    end}
    Stage = {inst={CancelClick=function(_, touch) cancelled=touch end}}
    COMMON_ITEM_ID, SOUND_EVENT_ENUM = {GAME_COIN=21000003}, {CARD_LV_UP_LONG_ADD=1}
    SoundUtil, PlayUITrans = {PlayUISfx=noop}, noop
    UIUtil.SetHolderCenter, UIUtil.SetEffectToUI, UIUtil.SetBtnText = noop, noop, noop
    UIUtil.InitAssetsTips, UIUtil.SetText, UIUtil.SetIconById = noop, noop, noop
    UIUtil.GetFormatCount = tostring
    LeanTween.cancel, LeanTween.value = noop, function()
      return {setOnUpdate=function(self) return self end, setOnComplete=function(self) return self end}
    end
    local ui = {LevelUp1={AttributeAddList={}}, AssetsTipsList={GetChildAt=component},
      LevelUp2={LevelUpBtn=button, c1Ctr={}, ItemSpend1Btn=component(), ItemSpend2Btn=component()},
      LevelUp3={LevelTxt={},LevelAniTxt={},Level1Txt={},ExpProgressBar={value=1}}}
    local window = require("CardLevelUpWindow")
    window.Open(ui)
    if mode=="locked" then
      assert(bindings==0 and not gesture.onBegin.callback)
      window.OnClose()
      CardMgr.InitData(id)
      return
    end
    assert(bindings==1 and gesture.trigger==0.5 and gesture.interval==0.125)
    local old = read(path.."profile.json")
    gesture.onBegin:Call({inputEvent={touchId=13}})
    assert(cancelled==13)
    for i=1,5 do
      gesture.onAction:Call()
      assert(tonumber(ui.LevelUp3.LevelTxt.text)==i+1)
      assert(CardMgr.cardInfoData.level==1 and read(path.."profile.json")==old)
    end
    gesture.onEnd:Call()
    flush()
    window.OnClose()
  end
  local model = TableData.GetConfig(member,"BaseCard").grow_cost_model_id
  local cost = 0
  local levels = mode=="locked" and 0 or 5
  for i=1,levels do cost=cost+TableData.GetConfig(model*1000+i,"BaseCardLevelUpCost").next_exp end
  assert(CardData.GetCardDataById(member).level==levels+1 and CardMgr.cardInfoData.level==levels+1)
  assert(count(21010001)==5000-cost and count(21000003)==5000-cost)
  CardMgr.InitData(id)
end

local function watch()
  package.loaded.Watch_WatchWindowByName, package.loaded.Home_HomeWindowByName = true, true
  local board, home = require("WatchWindow"), require("HomeWindow")
  local batch, heads, loaded = {}, {SetVirtual=noop, RefreshVirtualList=noop}, nil
  local set = {BatchRegion={CardList=batch}, HeadList=heads, TabList={selectedIndex=0}}
  local ui = {Main={ClothesSet={Set=set}, CardShow={CardShow={}}}}
  -- Replace only the FairyGUI references held by these original functions.
  assert(debug.setupvalue(board.SetChangeFashion,1,ui)=="uis")
  assert(debug.setupvalue(home.UpdateModel,4,ui)=="uis")
  board.SetCardInfo = noop
  UIUtil.GetResUrl, UIUtil.SetText = tostring, noop
  UIUtil.SetCardShowSpineAutoAlpha = function(fashion) loaded=fashion end
  SOUND_EVENT_ENUM, ChangeUIController, ChangeController = {}, noop, noop
  local function check(face, index)
    local actor = ActorData.GetActorInfo()
    assert(actor.showFashionIndex==index and actor.showFashionIds[index+1]==face)
    assert(ActorData.GetFaceId()==face and actor.actorHead.fashionId==12001011)
    home.UpdateModel()
    assert(loaded==face)
  end
  if mode=="legacy" or mode=="playlist" then
    check(12001313,0)
    if restart and mode=="playlist" then
      now=now+86400
      CardService.GetAllShowFashionReq()
      flush()
      check(12001011,1)
    end
    return
  end
  if not restart then
    check(12001011,0)
    board.SetChangeFashion(0)
    assert(batch.numItems==5)
    batch.itemRenderer(0,component())
    board.InitList({CardData.GetCardDataById(10000131)},0)
    local item = component()
    heads.itemRenderer(0,item)
    item.CardHeadBtn.onClick:Call()
    flush()
    check(12001311,0)
    ActorService.SetCardFashionShowReq({12001311,12001041,12001011})
    flush()
  end
  check(12001311,0)
  if restart then
    now=now+86400
    CardService.GetAllShowFashionReq()
    flush()
    check(12001041,1)
    now=now-86400
    CardService.GetAllShowFashionReq()
    flush()
    check(12001041,1)
    ActorService.SetCardFashionShowReq({12001311,12001011})
    flush()
    check(12001011,1)
  end
end
SettingUtil.ParseSetting = function(value) parsed = value end
login.OnShowAnimationEnd()
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess,logs())
CardMgr.InitData(id)
assert(card().skill2Level[41011101] and card().skill2Level[41013101]==1)
-- D415 keeps the sorted list alive while the detail window is open.
-- Its carousel also captures the rows, and Back only refreshes rendering.
local list = CardData.GetSortCardList()
CardData.SaveDetailsSortData(list)
local function find(rows)
  for _, row in ipairs(rows) do if row.cardId == id then return row end end
end
local displayed = assert(find(list))
local carousel = assert(find(CardData.GetDetailsSortData()))
local function visible()
  local live = assert(card())
  assert(displayed.fashionId == live.fashionId, "member list kept the previous outfit")
  assert(carousel.fashionId == live.fashionId, "detail carousel kept the previous outfit")
  assert(displayed.level == live.level and displayed.grade == live.grade, "member list kept old growth")
  assert(CardMgr.cardInfoData == live and carousel == live and find(list) == live,
    "only the actor cache got the new card")
end
visible()
if mode=="tap" then
  if not restart then
    ActorService.SaveSettingsReq(preference)
    flush()
    reject("SaveSettingsReq",{settings='{"card_hint":{"other":0}}'})
    local attack = card().attributes[ProtoEnum.ATTR_ID.ATK]
    gain(100)
    visible()
    assert(card().level == 2 and card().attributes[ProtoEnum.ATTR_ID.ATK] >= attack)
    gain(230)
  else assert(parsed == preference) end
  assert(card().level==4 and count(21010001)==4670 and count(21000003)==4670)
elseif mode=="hold" or mode=="locked" then
  hold()
elseif mode=="outfit" then
  -- Switch the selected member after building the carousel. Keep the other
  -- rows, the sorted order, and the separate home display unchanged.
  local selected = 10000223
  local target = assert(CardData.GetCardDataById(selected))
  local original = ActorData.UpdateCard
  local homeFace = ActorData.GetActorInfo().faceId
  local position
  for i, row in ipairs(list) do if row.cardId==selected then position=i end end
  assert(position and target==list[position])
  CardMgr.InitData(selected)
  if not restart then
    assert(target.fashionId==12002231)
    local broadcast, seen = UIMgr.SendBroadcastMessage, 0
    WindowMsgEnum.Common.E_MSG_CARD_CHANGE = "card-change"
    local expected
    UIMgr.SendBroadcastMessage=function(self, msg, ...)
      if msg==WindowMsgEnum.Common.E_MSG_CARD_CHANGE and expected then
        assert(target.fashionId==expected and CardMgr.cardInfoData==target)
        seen=seen+1
      end
      return broadcast(self,msg,...)
    end
    for _, face in ipairs({12002233,12002231,12002233}) do
      expected=face
      local before=seen
      CardService.ChangeCardFashionReq(selected,face)
      flush()
      assert(seen>before and original==ActorData.UpdateCard)
      assert(CardData.GetDetailsSortData()[position]==target and target.fashionId==face)
      assert(CardData.GetCardDataById(selected)==target and displayed.fashionId==12001011)
    end
    UIMgr.SendBroadcastMessage=broadcast
  end
  assert(target.fashionId==12002233 and ActorData.GetActorInfo().faceId==homeFace)
  CardMgr.InitData(id)
  visible()
elseif mode=="watch" or mode=="legacy" or mode=="playlist" then
  watch()
elseif mode=="breach" then
  if not restart then
    reject("LevelupCardReq",{cardId=id,itemUid2Count={[103]=831}})
    gain(830)
    assert(card().level==30)
    reject("LevelupCardReq",{cardId=id,itemUid2Count={[103]=120}})
    CardService.QualityUpCardReq(id)
    flush()
    assert(card().level==31 and card().quality==1 and card().skill2Level[41019101]==1)
    assert(CardMgr.cardLevelUpData.level_show==1 and count(21030201)==0 and count(21020002)==0)
    gain(120)
    CardService.StarUpCardReq(id)
    flush()
    assert(card().grade == 1 and count(21070101)==4 and card().skill2Level[41014101]==1)
    CardService.MultiGradeUpCardReq(id)
    flush()
    CardService.LevelupCardSkillReq(id,41011101)
    flush()
    CardService.LevelupCardSkillReq(id,41001101)
    flush()
    reject("MultiGradeUpCardReq",{cardId=id})
    reject("LevelupCardSkillReq",{cardId=id,skillId=41011102})
  end
  assert(card().level==32 and card().quality==1 and card().grade==5 and count(21070101)==0)
  assert(card().gradeUpSkills[41013101]==2 and card().skill2Level[41011101]==2)
  assert(card().skill2Level[41001101]==1 and count(21040001)==0)
  assert(count(21000003)==96050 and count(21010001)==4050)
elseif mode=="fashion" then
  if not restart then
    reject("ChangeCardFashionReq",{cardId=id,fashionId=12001012})
    CardService.QualityUpCardReq(id)
    flush()
    assert(CardData.FashionIsContain(12001012))
    for _, face in ipairs({12001012,12001011,12001012}) do
      CardService.ChangeCardFashionReq(id,face)
      flush()
      assert(card().fashionId==face)
      visible()
    end
    reject("ChangeCardFashionReq",{cardId=id,fashionId=12001041})
    visible()
    ActorService.SetCardFashionShowReq({12001012})
    flush()
    reject("SetCardFashionShowReq",{showFashionIds={12001012,12001012}})
  end
  assert(card().level==71 and card().quality==2 and card().fashionId==12001012)
  assert(ActorData.GetActorInfo().showFashionIds[1]==12001012 and card().ownFashionIds[12001012])
elseif mode=="reject" then
  if not restart then
    reject("LevelupCardReq",{cardId=id,itemUid2Count={[103]=99}})
    reject("LevelupCardReq",{cardId=id,itemUid2Count={[102]=100}})
    reject("LevelupCardReq",{cardId=id,itemUid2Count={[103]=-1}})
    reject("QualityUpCardReq",{cardId=id})
    reject("GradeUpCardReq",{cardId=id})
    reject("ChangeCardFashionReq",{cardId=id,fashionId=12001041})
    reject("LevelupCardSkillReq",{cardId=id,skillId=41011101})
  end
  assert(card().level==1 and card().grade==0 and count(21000003)==5000 and count(21010001)==5000)
end
if mode=="tap" or mode=="fashion" or mode=="breach" then visible() end
assert(card().cardUid==1 and CardMgr.cardInfoData.cardUid==1)
clean()
