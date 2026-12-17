-- A programmatic FairyGUI overlay. No extra resource packages or network UI.
local View = {}
local layer
local ink, surface, line = 0x101B2C, 0x19293E, 0x38485C
local ivory, muted, gold, danger = 0xF3F2EA, 0xB3C3D5, 0xF0D095, 0xFFAAA5
local W, H = 984, 584

local function color(hex, opacity)
  return CS.UnityEngine.Color((hex // 65536) / 255, (hex // 256 % 256) / 255, (hex % 256) / 255, opacity or 1)
end

local function place(parent, item, x, y, w, h)
  item:SetSize(w, h)
  item:SetXY(x, y)
  parent:AddChild(item)
  return item
end

local function container(parent, name, x, y, w, h)
  local item = CS.FairyGUI.GComponent()
  item.name, item.opaque = name, true
  return place(parent, item, x, y, w, h)
end

local function block(parent, x, y, w, h, shade, opacity)
  local gui = CS.FairyGUI
  local item = gui.UIObjectFactory.NewObject(gui.ObjectType.Graph)
  local tint = color(shade, opacity)
  item.touchable = false
  item:DrawRect(w, h, 0, tint, tint)
  return place(parent, item, x, y, w, h)
end

local function text(parent, value, x, y, w, h, size, shade, align, editable)
  local gui = CS.FairyGUI
  local kind = editable and gui.ObjectType.InputText or gui.ObjectType.Text
  local item = gui.UIObjectFactory.NewObject(kind)
  item.autoSize = gui.AutoSizeType.None
  item.align = gui.AlignType[align or "Left"]
  item.verticalAlign = gui.VertAlignType.Middle
  local format = item.textFormat
  format.font, format.size = "SOURCEHANSANSSC-NORMAL-2", size
  item.textFormat = format
  item.color = color(shade)
  item.touchable = editable == true
  if editable then
    item.name, item.maxLength = "label-input", 12
    item.inputTextField.textField.singleLine = true
  else
    item.singleLine = true
  end
  item.text = tostring(value)
  return place(parent, item, x, y, w, h)
end

local function button(parent, name, title, x, y, w, h, click, style)
  local item = container(parent, name, x, y, w, h)
  local accent = style == "primary" and gold or style == "danger" and danger or ivory
  local filled = style == "primary" or style == "destructive"
  block(item, 0, 0, w, h, filled and (style == "primary" and gold or danger) or line)
  if not filled then block(item, 1, 1, w - 2, h - 2, surface) end
  text(item, title, 4, 0, w - 8, h, h >= 54 and 23 or 19, filled and ink or accent, "Center")
  item.onClick:Set(function() click(name) end)
  return item
end

local function diamond(parent, x, y, size, shade)
  local mark = block(parent, x, y, size, size, shade)
  mark.rotation = 45
end

local function stamp(value)
  if math.type(value) ~= "integer" or value <= 0 then return "尚未进入" end
  local ok, date = pcall(os.date, "%Y-%m-%d  %H:%M", value)
  return ok and date or "暂无记录"
end

local function status(row)
  if row.purging then return "清理中断，可继续删除" end
  if row.error == "STORAGE_NEWER_VERSION" then return "请更新应用" end
  if row.error then return "存档不可用" end
  if row.recovered then return "有可用备份" end
  if not row.lastPlayed and (row.created or 0) > 0 then return "已有进度" end
  return stamp(row.lastPlayed)
end

local dialogs = {
  create = {"新建存档", "请输入存档名，留空使用默认名称", "新建"},
  rename = {"重命名存档", "仅修改存档名称，最多 12 个字符", "保存"},
  delete = {"删除存档", "移入回收站后，仍可恢复这份存档。", "移入回收站"},
  restore = {"恢复存档", "恢复后可在存档列表中选择它。", "恢复"},
  purge = {"永久删除", "主档与备份都会删除，无法撤销。", "永久删除"},
  switch = {"切换存档", "退出当前存档，加载选中的进度。", "确认切换"},
  logout = {"返回登录", "退出当前存档，返回存档选择界面。", "退出存档"},
  quit = {"退出游戏", "已保存的本地进度将在下次进入时保留。", "退出游戏"},
}

local function dialog(panel, state, send)
  local op, row = state.dialog, state.row
  local copy = dialogs[op]
  local shade = container(panel, "confirmation", 0, 0, W, H)
  block(shade, 0, 0, W, H, 0x060D17, .78)
  local card = container(shade, "dialog", 202, 132, 580, 320)
  block(card, 0, 0, 580, 320, line)
  block(card, 1, 1, 578, 318, ink)
  block(card, 0, 0, 580, 3, op == "purge" and danger or gold)
  text(card, copy[1], 36, 23, 508, 50, 30, ivory)
  text(card, copy[2], 36, 76, 508, 40, 20, muted)
  local input
  if op == "create" or op == "rename" then
    block(card, 36, 138, 508, 62, surface)
    block(card, 36, 198, 508, 2, gold)
    input = text(card, op == "rename" and row.name or "", 50, 141, 478, 55, 24, ivory, "Left", true)
  elseif op ~= "quit" and op ~= "logout" then
    text(card, ("%02d    %s"):format(row.id, row.name), 36, 133, 508, 64, 25, gold)
  end
  button(card, "cancel", "取消", 36, 230, 240, 56, send)
  button(card, "confirm", copy[3], 292, 230, 252, 56, function()
    send("confirm", input and input.text)
  end, (op == "delete" or op == "purge") and "destructive" or "primary")
end

local function list(panel, state, send)
  local start = (state.page - 1) * state.pageSize
  for offset = 1, state.pageSize do
    local row = state.items[start + offset]
    if not row then break end
    local selected = row == state.row
    local entry = container(panel, "slot-" .. row.id, 38, 119 + (offset - 1) * 102, 468, 92)
    block(entry, 0, 0, 468, 92, selected and 0x30435A or surface)
    if selected then block(entry, 0, 0, 4, 92, gold) end
    text(entry, ("%02d"):format(row.id), 12, 0, 72, 92, 27, selected and gold or muted, "Center")
    block(entry, 86, 22, 1, 48, selected and gold or line, .72)
    text(entry, row.name, 104, 9, 276, 40, 22, ivory)
    text(entry, status(row), 104, 48, 270, 31, 17, row.error and danger or muted)
    local badge = row.id == state.active and "当前" or row.level and ("Lv." .. row.level) or ""
    text(entry, badge, 369, 10, 81, 38, 18, gold, "Right")
    entry.onClick:Set(function() send("select", row) end)
  end
  if state.pages > 1 then
    if state.page > 1 then button(panel, "prev", "上一页", 38, 429, 118, 44, send) end
    text(panel, state.page .. "  /  " .. state.pages, 156, 429, 232, 44, 19, muted, "Center")
    if state.page < state.pages then button(panel, "next", "下一页", 388, 429, 118, 44, send) end
  end
end

local function detail(panel, state, send)
  local row = state.row
  block(panel, 534, 119, 1, 351, line)
  text(panel, "存档信息", 570, 114, 360, 36, 18, gold)
  text(panel, row.name, 570, 155, 380, 53, 28, ivory)
  local details = {
    {"账号等级", row.level and ("Lv." .. row.level) or "—"},
    {"成员数量", row.members and tostring(row.members) or "—"},
    {"创建时间", stamp(row.created)},
    {"上次进入", status(row)},
  }
  for i, pair in ipairs(details) do
    local y = 220 + (i - 1) * 44
    text(panel, pair[1], 571, y, 110, 40, 18, muted)
    text(panel, pair[2], 683, y, 262, 40, 19, ivory, "Right")
  end
  if state.bin and (not row.error or row.error == "STORAGE_INVALID_PROFILE") then
    if not row.purging then button(panel, "restore", "恢复存档", 572, 421, 171, 49, send) end
    button(panel, "purge", "永久删除", 765, 421, 180, 49, send, "danger")
  elseif not state.bin then
    if not row.error and not row.recovered then button(panel, "rename", "重命名", 572, 421, 171, 49, send) end
    if row.id ~= state.active and (not row.error or row.error == "STORAGE_INVALID_PROFILE") then
      button(panel, "delete", "删除", 765, 421, 180, 49, send, "danger")
    end
    local title = state.active and (row.id == state.active and "继续游戏" or "切换存档") or "进入游戏"
    button(panel, "play", row.error and "查看原因" or title, 685, 498, 260, 58, send, "primary")
  end
end

function View.close()
  if not layer then return end
  local old = layer
  layer = nil
  old:RemoveFromParent()
  old:Dispose()
end

function View.render(state, send)
  View.close()
  local root = CS.FairyGUI.GRoot.inst
  local w, h = root.width, root.height
  local scale = math.min(w / (W + 68), h / (H + 48), 1.14)
  layer = container(root, "save-manager", 0, 0, w, h)
  layer.sortingOrder = 12000
  block(layer, 0, 0, w, h, 0x040C19, .68)
  local panel = container(layer, "save-card", (w - W * scale) / 2, (h - H * scale) / 2, W, H)
  panel:SetScale(scale, scale)
  block(panel, 0, 0, W, H, line)
  block(panel, 1, 1, W - 2, H - 2, ink)
  block(panel, 38, 93, 907, 1, line)
  block(panel, 38, 93, 136, 2, gold)
  diamond(panel, 55, 39, 17, gold)
  diamond(panel, 55, 44, 10, ink)
  text(panel, state.bin and "回收站" or state.active and "存档管理" or "选择存档", 86, 18, 186, 66, 31, ivory)
  text(panel, ("本机  /  %d 份"):format(#state.items), 280, 24, 216, 57, 18, muted)
  button(panel, "bin", state.bin and "存档列表" or ("回收站  " .. state.binCount), 570, 26, 154, 48, send)
  if state.failure then
    button(panel, "retry", "重试", 737, 26, 148, 48, send)
  elseif not state.bin then
    button(panel, "create", "＋ 新建存档", 737, 26, 148, 48, send)
  end
  button(panel, "close", "×", 898, 26, 48, 48, send)
  if state.row then
    list(panel, state, send)
    detail(panel, state, send)
  elseif state.failure then
    text(panel, "无法读取存档", 60, 210, 864, 60, 30, ivory, "Center")
    button(panel, "retry-list", "重新读取", 366, 330, 252, 56, function() send("retry") end, "primary")
  else
    diamond(panel, 492, 177, 34, gold)
    diamond(panel, 492, 184, 24, ink)
    text(panel, state.bin and "回收站为空" or "暂无本地存档", 60, 245, 864, 60, 30, ivory, "Center")
    text(panel, state.bin and "删除的存档会保留在这里，直到你手动清除。" or "新建一份存档，开始自己的旅程。",
      60, 302, 864, 42, 20, muted, "Center")
    button(panel, "empty-action", state.bin and "返回列表" or "新建存档", 366, 372, 252, 56,
      function() send(state.bin and "bin" or "create") end, "primary")
  end
  button(panel, "quit", "退出游戏", 38, 503, 143, 48, send)
  if state.active then button(panel, "logout", "退出存档", 193, 503, 147, 48, send) end
  if state.error then
    text(panel, state.error, 350, 504, 329, 46, 17, danger, "Center").name = "slot-error"
  end
  if state.dialog then dialog(panel, state, send) end
end

-- Optional locally supplied text archive. Never modifies main story progress.
-- Decode only the open chapter. One opaque layer owns every click and is
-- disposed before the next page, on return and on switching save slots.
local bookmark={}
local function library(slots,openBook,chapter,page,tab)
  local books=View.books
  local key="cn-reader-slot-"..tostring(slots.active)
  local saved=bookmark[key] or 0
  pcall(function() saved=CS.UnityEngine.PlayerPrefs.GetInt(key,saved) end)
  local last=saved//10000
  if not books[last] then last=1 end
  chapter=chapter or last
  tab=tab or ((chapter-1)//12+1)
  View.close()
  local root=CS.FairyGUI.GRoot.inst
  local w,h=root.width,root.height
  local scale=math.min(w/(W+48),h/(H+42),1.17)
  layer=container(root,"story-library",0,0,w,h)
  layer.sortingOrder=12000
  block(layer,0,0,w,h,0x040C19,.84)
  local panel=container(layer,"reader",(w-W*scale)/2,(h-H*scale)/2,W,H)
  panel:SetScale(scale,scale)
  block(panel,0,0,W,H,line)
  block(panel,1,1,W-2,H-2,ink)
  block(panel,36,84,912,1,line)
  block(panel,36,84,144,2,gold)
  block(panel,36,484,912,1,line)
  local function nav(title,x,y,width,callback,primary,height)
    return button(panel,"book-"..title,title,x,y,width,height or 54,callback,primary and "primary")
  end
  local function close()
    pcall(function() CS.UnityEngine.PlayerPrefs.Save() end)
    View.close()
  end
  if not openBook then
    text(panel,"剧情原文",38,15,226,58,31,ivory)
    text(panel,"主线 01 – 30   /   含预载剧本及附录",224,19,450,52,19,muted)
    nav("返回设置",782,17,164,close)
    for i=(tab-1)*12+1,math.min(tab*12,#books) do
      local j=(i-1)%12
      local name=(i==31 and "" or ("%02d   "):format(i))..books[i][1]
      if i>=26 and i<=30 then name=name.."  · 预载" end
      nav(name,38+(j%3)*308,112+(j//3)*92,290,function() library(slots,true,i,1) end,false,72)
    end
    if tab>1 then nav("上一页",38,506,144,function()library(slots,false,nil,nil,tab-1)end) end
    text(panel,tab.."   /   3",200,506,105,54,21,muted,"Center")
    if tab<3 then nav("下一页",320,506,144,function()library(slots,false,nil,nil,tab+1)end) end
    nav(saved>0 and ("继续阅读  ·  "..books[last][1]) or "从第一幕开始",548,506,398,
      function()library(slots,true,last,math.max(1,saved%10000))end,true)
    return
  end
  local item=books[chapter]
  if View.bookCache~=item then
    View.lines=View.parsePages(item[2])
    View.bookCache=item
  end
  local pages=View.lines
  page=math.max(1,math.min(page,#pages))
  local title=(chapter==31 and "" or ("%02d   "):format(chapter))..item[1]
  if chapter>=26 and chapter<=30 then title=title.."    ·    预载剧本" end
  text(panel,title,38,13,610,60,27,ivory)
  nav("返回目录",655,16,142,function()library(slots,false,chapter)end)
  nav("关闭",813,16,133,close)
  for i,value in ipairs(pages[page]) do
    local tint=value:sub(1,3)=="【" and gold or ivory
    text(panel,value,45,99+(i-1)*37,900,37,22,tint)
  end
  local function move(n) return function()library(slots,true,chapter,page+n)end end
  if page>1 then
    nav("前十页",38,506,147,move(-10))
    nav("上一页",198,506,147,move(-1))
  end
  text(panel,("%d    /    %d"):format(page,#pages),352,506,280,54,22,muted,"Center")
  if page<#pages then
    nav("下一页",638,506,147,move(1),true)
    nav("后十页",798,506,147,move(10))
  elseif chapter<#books then
    nav("下一章",638,506,307,function()library(slots,true,chapter+1,1)end,true)
  end
  bookmark[key]=chapter*10000+page
  pcall(function() CS.UnityEngine.PlayerPrefs.SetInt(key,bookmark[key]) end)
end

-- Give the activity a persistent, distinct tab even for the nine targets
-- which only have a generic D415 cover. Keep the original item click handler.
local function bindBanner(trace)
  local ok, window=pcall(require,"LotteryWindow")
  if not ok or type(window)~="table" or not window.InitBannerList or not GetLottery_LotteryWindowUis then return end
  local original,init=GetLottery_LotteryWindowUis,window.InitBannerList
  local refs=setmetatable({},{__mode="v"})
  GetLottery_LotteryWindowUis=function(parent)
    local controls=original(parent)
    refs.panel=parent
    return controls
  end
  local function decorate()
    local root=refs.panel
    if not root then return end
    local region=root:GetChild("Main"):GetChild("CardShowRegion")
    local list=region:GetChild("BannerList")
    local item=list:GetChildAt(list.numChildren-1)
    if not item or item:GetChild("cn-choice") then return end
    local w,h=item.width,item.height
    local tab=container(item,"cn-choice",0,0,w,h)
    tab.touchable=false
    block(tab,2,2,w-4,h-4,ink,.89)
    block(tab,2,2,3,h-4,gold)
    text(tab,"五星自选",0,0,w,h,22,gold,"Center")
  end
  window.InitBannerList=function(...)
    init(...)
    local good,why=pcall(decorate)
    if not good then trace("selector-label "..tostring(why)) end
  end
end

-- Reuse Home.AcPicLoaderBtn and the original ScheduleWindow. The picker
-- changes only the active exhibition. It never completes a manor quest.
local function festivalPicker(slots,selected,update,page)
  local events=View.festivals
  local all=events.catalog()
  local pages=(#all+8)//9
  if not page then
    page=1
    for i,v in ipairs(all) do if v.id==selected.id then page=(i-1)//9+1 end end
  end
  View.close()
  local root=CS.FairyGUI.GRoot.inst
  local w,h=root.width,root.height
  local scale=math.min(w/(W+60),h/(H+50),1.18)
  layer=container(root,"festival-archive",0,0,w,h)
  layer.sortingOrder=12000
  block(layer,0,0,w,h,0x090A12,.78)
  local panel=container(layer,"festival-list",(w-W*scale)/2,(h-H*scale)/2,W,H)
  panel:SetScale(scale,scale)
  block(panel,0,0,W,H,0x897754)
  block(panel,1,1,W-2,H-2,0x181820)
  diamond(panel,49,35,14,gold)
  text(panel,"切换活动",76,15,195,54,31,ivory)
  text(panel,"当前活动　"..selected.name(),279,17,560,51,21,gold)
  button(panel,"close","×",899,16,52,48,View.close)
  block(panel,34,80,916,1,0x695D4F)
  local function show(n) festivalPicker(slots,selected,update,n) end
  for i=(page-1)*9+1,math.min(#all,page*9) do
    local event=all[i]
    local k=(i-1)%9
    local chosen=event.id==selected.id
    local card=container(panel,"event-"..event.id,35+k%3*309,95+(k//3)*134,296,124)
    block(card,0,0,296,124,chosen and gold or 0x48434B)
    block(card,2,2,292,120,chosen and 0x3B3129 or 0x22232C)
    local art=CS.FairyGUI.UIObjectFactory.NewObject(CS.FairyGUI.ObjectType.Loader)
    art.fill=CS.FairyGUI.FillType.Scale
    art.align=CS.FairyGUI.AlignType.Center
    art.verticalAlign=CS.FairyGUI.VertAlignType.Middle
    art.touchable=false
    place(card,art,6,4,284,88)
    art.url=UIUtil.GetResUrl(event.art)
    text(card,(chosen and "◆   " or "")..event.name(),4,89,288,31,19,chosen and gold or ivory,"Center")
    card.onClick:Set(function()
      if not chosen then
        local saved=events.select(slots.session,event.id)
        if not saved then FloatTipsUtil.ShowWarnTips("切换未保存，请重试");return end
        update(event)
      end
      View.close()
    end)
  end
  block(panel,34,502,916,1,0x695D4F)
  button(panel,"prev","上一页",36,517,137,49,function() show((page-2)%pages+1) end)
  text(panel,page.."  /  "..pages,179,516,112,50,20,gold,"Center")
  button(panel,"next","下一页",295,517,137,49,function() show(page%pages+1) end)
  text(panel,"切换后保留各活动进度",450,516,498,50,19,muted,"Right")
end

-- Seven events normally open a separate network-driven manor. Their
-- D415 sign-in, challenge, task and exchange windows can run independently.
local function mapMenu(event)
  View.close()
  local root=CS.FairyGUI.GRoot.inst
  local w,h=root.width,root.height
  local scale=math.min(w/906,h/546,1.2)
  layer=container(root,"event-journey",0,0,w,h)
  layer.sortingOrder=12000
  block(layer,0,0,w,h,0x080811,.76)
  local panel=container(layer,"event-route",(w-830*scale)/2,(h-454*scale)/2,830,454)
  panel:SetScale(scale,scale)
  block(panel,0,0,830,454,0x947954)
  block(panel,1,1,828,452,0x16151C)
  local art=CS.FairyGUI.UIObjectFactory.NewObject(CS.FairyGUI.ObjectType.Loader)
  place(panel,art,2,2,826,450)
  art.fill=CS.FairyGUI.FillType.ScaleNoBorder
  art.touchable=false
  art.url=UIUtil.GetResUrl(event.config.bg_task)
  art.alpha=.40
  block(panel,1,1,828,452,0x0E0D14,.47)
  text(panel,"活动旅程",49,22,201,52,25,gold)
  button(panel,"close","×",751,21,52,48,View.close)
  local title=CS.FairyGUI.UIObjectFactory.NewObject(CS.FairyGUI.ObjectType.Loader)
  place(panel,title,64,83,318,123)
  title.fill=CS.FairyGUI.FillType.Scale
  title.align=CS.FairyGUI.AlignType.Center
  title.url=UIUtil.GetResUrl(event.art)
  local info=ActivityDungeonData.GetActivityInfo()
  text(panel,event.name(),395,94,411,54,32,ivory)
  text(panel,"已通关  "..#info.finishStages.."  关",395,148,398,38,20,gold)
  local function enter(kind)
    local win=WinResConfig["Activity"..event.show..kind.."Window"]
    if not win then FloatTipsUtil.ShowWarnTips("此活动没有对应的窗口");return end
    View.close()
    OpenWindow(win.name)
  end
  local function route(name,label,x,y,allowed)
    button(panel,"route-"..name,label,x,y,227,70,function()
      if not allowed then FloatTipsUtil.ShowWarnTips("请先通关前置活动关卡");return end
      enter(name)
    end, name=="Challenge" and "primary")
  end
  route("Challenge","活动关卡",50,247,true)
  route("Sign","活动签到",300,247,true)
  route("Shop","活动集市",550,247,true)
  route("Task","活动委托",50,338,true)
  route("Material",next(info.creamChapter) and "材料关卡" or "材料关卡 · 未解锁",300,338,next(info.creamChapter))
  route("BossBattle",next(info.bossChapter) and "首领挑战" or "首领挑战 · 未解锁",550,338,next(info.bossChapter))
end

local function bindEventRoutes(events)
  if not ActivityDungeonMgr or not ActivityDungeonMgr.OpenWindow then return end
  if ActivityDungeonMgr.OpenWindow==View.openEvent then return end
  local original=ActivityDungeonMgr.OpenWindow
  View.openEvent=function(show,...)
    for _,event in ipairs(events.catalog()) do
      if event.show==show and event.map and ActivityDungeonData.GetActivityStageByShowId(show) then
        ActivityDungeonData.SaveShowId(show)
        local ok,why=pcall(mapMenu,event)
        if not ok then
          View.close()
          FloatTipsUtil.ShowWarnTips("无法载入活动菜单，请重新进入")
          if View.trace then View.trace("event-menu "..tostring(why)) end
        end
        return
      end
    end
    return original(show,...)
  end
  ActivityDungeonMgr.OpenWindow=View.openEvent
end

-- The D415 dispatch renderer normally runs only after level 40. Before
-- level 30 the absent dispatch record otherwise looks like an open task.
local function scheduleLabels(trace)
  local win=require("ScheduleWindow")
  if not win.InitMap or win.InitMap==View.drawSchedule then return end
  local original,draw=GetSchedule_ScheduleWindowUis,win.InitMap
  local refs=setmetatable({},{__mode="v"})
  GetSchedule_ScheduleWindowUis=function(parent)
    local controls=original(parent)
    refs.ui=controls
    return controls
  end
  local function locked()
    if not refs.ui or ActorData.GetLevel()>=30 then return end
    local head=refs.ui.Main.ScheduleTips.RightRegion.RightRegionList:GetChildAt(0)
    local entry=head:GetChild("ModuleList"):GetChildAt(4):GetChild("Explore")
    UIUtil.SetText(entry:GetChild("Lock"),"团队达30级开启","WordTxt")
    local title=head:GetChild("Title")
    local a,b=title:GetChild("WordTxt").text:match("(%d+)%s*/%s*(%d+)")
    if a and b then
      UIUtil.SetText(title,T(1748,math.max(0,tonumber(a)-1),math.max(0,tonumber(b)-1)),"WordTxt")
    end
  end
  View.drawSchedule=function(...)
    draw(...)
    local ok,why=pcall(locked)
    if not ok then trace("schedule-count "..tostring(why)) end
  end
  win.InitMap=View.drawSchedule
end

local function homeEvents(bottom,slots,trace)
  local home=require("HomeWindow")
  local events=View.festivals
  if not events or not slots.session or not home.ShowSchedule then return end
  View.trace=trace
  local snap=slots.session:read()
  local selected=events.current(snap.profile)
  if not selected then return end
  local banner=UIMgr:CreateObject("Home","AcPicLoaderBtn")
  local origin=bottom.root
  origin:AddChild(banner)
  banner:SetXY(115,2)
  ChangeUIController(banner,"lock",0)
  local switch=container(origin,"change-event",130+banner.width,30,132,53)
  block(switch,0,0,132,53,0xAE9366,.9)
  block(switch,1,1,130,51,0x18151B,.94)
  diamond(switch,17,21,8,gold)
  text(switch,"切换活动",23,0,105,53,21,ivory,"Center")
  switch.onClick:Set(function()
    local ok,err=pcall(festivalPicker,slots,selected,function(nextEvent)
      selected=nextEvent
      home.ShowActivityDungeon()
      ActivityDungeonData.ClearData()
      ActivityDungeonService.GetActivityAllReq()
    end)
    if not ok then View.close();trace("event-picker "..tostring(err)) end
  end)
  local function show()
    ChangeController(bottom.ScheduleCtr,1)
    UIUtil.SetText(bottom.ScheduleBtn,T(1731),"NameTxt")
    bottom.ScheduleBtn.onClick:Set(function()
      ld("Schedule",function()
        local ok,why=pcall(scheduleLabels,trace)
        if not ok then trace("schedule-labels "..tostring(why)) end
        OpenWindow(WinResConfig.ScheduleWindow.name)
      end)
    end)
  end
  home.ShowSchedule=show
  home.ShowActivityDungeon=function()
    bindEventRoutes(events)
    local art=banner:GetChild("PicLoader")
    art.url=UIUtil.GetResUrl(selected.art)
    UIUtil.SetText(banner,"活动开启中","TimeTxt")
    banner.onClick:Set(function()
      ld("ActivityDungeon",function()
        bindEventRoutes(events)
        ActivityDungeonService.GetActivityAllReq(function()
          if not ActivityDungeonData.GetActivityStageByShowId(selected.show) then
            FloatTipsUtil.ShowWarnTips("活动数据加载中，请重试")
            return
          end
          ActivityDungeonMgr.OpenWindow(selected.show)
        end)
      end)
    end)
  end
  show()
  home.ShowActivityDungeon()
end

-- Keep D415's pooled rows, icon controllers, button skin, and tab behaviour.
-- The renderer receives (component, definition) for every settings category.
local function bindAccount(open, trace, slots)
  local window = require("ActorInfoWindow")
  if window.UpdateSetTips == View.drawSetting then return end
  local draw = assert(window.UpdateSetTips)
  local function read()
    if not slots.active then return end
    local ok, err = pcall(library, slots, false)
    if not ok then
      View.close()
      trace("story-reader " .. tostring(err))
      FloatTipsUtil.ShowWarnTips("剧情原文打开失败，请重试")
    end
  end
  View.drawSetting = function(item, definition, ...)
    local icon = definition.iconName
    if icon == "Account_2" or (icon == "Account_3" and View.books) then
      local row = {}
      for k,v in pairs(definition) do row[k] = v end
      if icon == "Account_2" then
        row.name, row.btnTxt, row.clickFunc = "存档管理", "存档管理", open
        row.tips = ("当前存档 %02d，可新建、切换或管理本地存档。"):format(slots.active or 1)
      else
        row.name, row.btnTxt, row.clickFunc = "剧情原文", "剧情原文", read
        row.tips = "阅读主线剧情原文，继续上次的阅读进度。"
      end
      definition = row
    end
    return draw(item, definition, ...)
  end
  window.UpdateSetTips = View.drawSetting
end

function View.bindHome(open, trace, slots)
  bindBanner(trace)
  require("Home_HomeWindowByName")
  local original = GetHome_HomeWindowUis
  GetHome_HomeWindowUis = function(parent)
    local controls = original(parent)
    local ok, message = pcall(bindAccount, open, trace, slots)
    if not ok then trace("account-settings-error " .. tostring(message)) end
    local bottom = controls.Main and controls.Main.BottomLeft
    if bottom and not bottom.root:GetChild("change-event") then
      ok, message = pcall(homeEvents, bottom, slots, trace)
      if not ok then trace("home-events-error " .. tostring(message)) end
    end
    return controls
  end
end

return View
