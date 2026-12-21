-- D415 configuration, real module handlers, isolated disposable profiles.
package.path="runtime/?.lua;.local/reference/?.lua;"..package.path
Proto,TableData=require("Proto"),require("TableData")
function T(id) return tostring(id) end
local json=require("StandaloneJson")
local seed=assert(io.open("config/local-seed.json","rb"))
local source=seed:read("a")
seed:close()
local p=json.decode(source)
p.actor.level=60
local now=1797516000
local shared={json=json,clock=require("StandaloneClock").new{now=function() return now end}}
for _,name in ipairs({"Guild","Encounters","Teams","Mail","Items","Wallet","Rewards","Badges"}) do
  shared[name:lower()]=require("Standalone"..name)
end
local E,GM=shared.encounters,shared.mail.workshop
local ctx={session={},now=now}
local api,uid={},12000
local function allocate() uid=uid+1;return uid end
local function write(name,apply,after,project)
  api[name]=function(req,c)
    local v,err=apply(p,req,c.session,allocate,c.now)
    if not v then return nil,err end
    return project and project(v,p) or v,nil,nil,{receipt={result=v},profile=p}
  end
end
local function reload()
  p=json.decode(json.encode(p))
  api={}
  for _,name in ipairs({"teams","guild","mail","encounters","badges"}) do
    local mod=shared[name]
    assert(mod.valid(p,json),name)
    if name~="badges" then mod.bind(api,p,write,json,shared) end
  end
end
local function selectBoss(kind,id)
  assert(E.rotation.change(p,shared,now,kind,id))
  reload()
  assert(E.rotation.view(p,shared,now)[kind].selected==id)
end
E.settle(p,shared,now)
reload()
local view=E.rotation.view(p,shared,now)
assert(#view.world.rows==3 and #view.raid.rows==5 and #view.war.rows==3)
assert(not E.rotation.change(p,shared,now,"raid",50007001))
local raid=assert(api.GetBossInfoReq({},ctx))
local nextId=view.raid.current==50003062 and 50003063 or 50003062
assert(api.StartBossChallengeReq({},ctx))
p.encounters.raid.normal=2
selectBoss("raid",nextId)
local second=assert(api.GetBossInfoReq({},ctx))
assert(not second.isStart and second.curChapter==nextId and second.fighterCount==2)
p.encounters.raid.normal=1
selectBoss("raid",view.raid.current)
local old=assert(api.GetBossInfoReq({},ctx))
assert(old.curStage==raid.curStage and old.isStart and old.fighterCount==1)
selectBoss("raid",0)
assert(api.GetBossInfoReq({},ctx).isStart)
selectBoss("world",1)
local w=p.encounters.world
w.best,w.count=72000,1
w.formation={damage=w.best,cardInfoList={{cardId=p.cards[1].cardId}}}
selectBoss("world",2)
assert(p.encounters.world.best==0 and api.GetWorldBossAllInfoReq({},ctx).Info.leftDailyRewardCnt==1)
assert(api.FetchWorldBossDailyRewardReq({},ctx))
selectBoss("world",1)
assert(not api.FetchWorldBossDailyRewardReq({},ctx))
assert(api.GetWorldBossAllInfoReq({},ctx).Info.formation.damage==72000)
selectBoss("world",3)
assert(api.QuickJoinGuildReq({},ctx))
selectBoss("war",28)
assert(api.SetGuildWarAssistCardReq({cardIds=json.array()},ctx))
local war=assert(api.GetGuildWarAllInfoReq({},ctx))
assert(war.inGuild and war.schedule.state==2 and war.schedule.phase==28)
p.guild.war.bosses["1"]={round=1,percent=73,states=json.array()}
assert(api.ManorReportPositionReq({mapId=75000101,coordinate="2:-2"},ctx))
assert(not api.ManorReportPositionReq({mapId=75000001,coordinate="2:-2"},ctx))
selectBoss("war",29)
local changed=api.GetGuildWarAllInfoReq({},ctx).progress.allBoss[1]
assert(changed.stageId~=war.progress.allBoss[1].stageId and changed.leftHpPercent==100)
selectBoss("war",28)
assert(api.GetGuildWarAllInfoReq({},ctx).progress.allBoss[1].leftHpPercent==73)
assert(api.GetManorInfoReq({mapId=75000101},ctx).manorInfo.guildWarCoordinate=="2:-2")
selectBoss("war",0)
local rows,suits=GM.list()
assert(#rows>1000 and #suits==12)
local recipe={main=40005604,level=12,subs={40005708,40005704,40005702,40005703},plus={0,3,3,0}}
local req={key="3:21080043",count=2,design=recipe}
local before,n=shared.items.count(p.items,21000001),#p.badges
recipe.plus[1]=1
assert(not GM.post(p,req,shared,now))
recipe.plus[1]=0
local letter=assert(GM.post(p,req,shared,now))
assert(not GM.post(p,{key="1:21000001",count=-1},shared,now))
assert(GM.post(p,{key="1:21000001",count=1234},shared,now))
assert(before==shared.items.count(p.items,21000001) and #p.badges==n)
reload()
for _,m in ipairs(api.GetAllMailsReq({},ctx).mails) do assert(not m.localForge) end
local result=assert(api.FetchMailAttachmentReq({mailUid=0},ctx))
assert(#result.fetchedUidLst==2 and #result.items==3)
reload()
assert(#p.badges==n+2 and shared.items.count(p.items,21000001)==before+1234)
assert(p.badges[n+1].badgeUid~=p.badges[n+2].badgeUid)
for i=n+1,n+2 do
  local b=p.badges[i]
  assert(b.mainAttribute==recipe.main and b.level==12 and b.wearCardId==0)
  for k,key in ipairs(recipe.subs) do assert(b.attributeLevels[tostring(key)]==recipe.plus[k]) end
end
assert(not api.FetchMailAttachmentReq({mailUid=letter.mailUid},ctx))
local count=#p.mail.mails
E.settle(p,shared,now+604800)
E.settle(p,shared,now+604800)
assert(#p.mail.mails==count+1 and p.encounters.world.best==0 and not p.encounters.worldHistory)
assert(not json.decode(source).localBossPick)
reload()

-- The account page reuses the same list when another settings tab is opened.
CS={UnityEngine={Application={}},System={IO={Directory={}}}}
local ui=dofile("tests/lua/menu_fixture.lua")(".")
local list={lineGap=20,y=40,height=400}
local uis={Main={GameSet={SetUI={SetTipsList=list}}}}
local curSettingList={{iconName="Account_1"},{iconName="Account_2"},{iconName="Account_3"}}
local window={UpdateTipsList=function()return curSettingList,uis end}
package.loaded.ActorInfoWindow=window
local slots={active=2,workshop=GM,session={isCurrent=function()return true end},
  rotationView=function()return E.rotation.view(p,shared,now) end}
-- Reuse a single selector button, including transitions to a generic cover.
local function child(parent,name)
  local node=CS.FairyGUI.GComponent()
  node.name=name
  return parent:AddChild(node)
end
local panel=CS.FairyGUI.GComponent()
local banners=child(child(child(panel,"Main"),"CardShowRegion"),"BannerList")
local tab=child(banners,"selector")
local loader=child(tab,"BannerLoader")
banners.numChildren=2
child(banners,"regular")
function banners:GetChildAt(i)return self.children[i+1] end
local pool=0
local catalog=require("StandaloneGachaCatalog")
catalog.install()
local lottery={InitBannerList=function()end,SortGacha=function()return {{actId=catalog.activity},{}} end}
package.loaded.LotteryWindow=lottery
GetLottery_LotteryWindowUis=function() return {} end
local scrolled=0
banners.scrollPane=true
function banners:ScrollToView(i)assert(i==0);scrolled=scrolled+1 end
LotteryData={curPage=0,GetGachaPoolByActId=function(id)assert(id==catalog.activity);return {poolId=pool} end}
HEAD_ICON_TYPE_ENUM={SQUARE=1}
CS.FairyGUI.FillType={Scale=1}
local face
UIUtil={GetResUrl=function(resource) return resource end,SetHeadByFaceId=function(id,portrait,kind)
  assert(kind==1 and portrait.width==portrait.height)
  face=id
end}
local v=require("StandaloneSaveView")
v.books={{"章节","[]"}}
v.bindHome(function()end,function(t)assert(not t:find("error"),t) end,slots)
GetLottery_LotteryWindowUis(panel)
lottery.InitBannerList()
assert(tab:GetChild("cn-choice") and #tab.children==2)
for i=0,54 do
  pool=catalog.first+i
  lottery.InitBannerList()
  local expected=TableData.GetConfig(pool,"BaseGacha")
  assert(loader.url==expected.banner and #tab.children==2 and not tab:GetChild("cn-choice").touchable)
  if i>=46 then
    assert(face==TableData.GetConfig(expected.main_card_ids[1],"BaseCard").fashion_id+1)
  end
end
assert(scrolled==55 and not banners:GetChildAt(1):GetChild("cn-choice"))
ui.attach()
window.UpdateTipsList()
window.UpdateTipsList()
assert(#curSettingList==7 and list.height>400)
local picked=false
v.openFestival=function()picked=true end
assert(curSettingList[7].btnTxt=="切换活动")
curSettingList[7].clickFunc()
assert(picked)
for i=4,6 do
  local button={onClick={Set=function(self,f) self.handler=f end}}
  window.UpdateSetTips(button,curSettingList[i])
  assert(button.title==curSettingList[i].name)
  button.onClick.handler()
  assert(ui.get("local-workshop"))
  if i==4 then assert(ui.get("gm-query") and ui.get("gm-count")) end
  v.close()
end
curSettingList={}
window.UpdateTipsList()
assert(list.height==400 and list.y==40 and list.lineGap==20)
print("ACCOUNT_TOOLS_OK")
