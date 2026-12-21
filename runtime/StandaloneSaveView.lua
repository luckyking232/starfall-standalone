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
  ["file-wait"] = {"存档文件", "请在系统文件选择器中选择文件或保存位置。"},
  ["file-load"] = {"确认导入文件", "将创建一份独立存档，保留所有现有存档。", "新建并导入"},
  preset = {"创建满配测试档", "独立新建一份测试进度，不会覆盖已有存档。", "创建"},
  waiting = {"等待授权", "请在授权页完成登录，返回后可核对进度。"},
  import = {"确认导入", "将另存为新档，已有进度保持不变。", "新建并导入"},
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
  elseif op == "file-wait" then
    text(card,"请只使用自己的存档文件。",36,133,508,64,20,gold)
    button(card,"cancel","取消",170,230,240,56,send)
    return
  elseif op == "file-load" then
    local p=state.preview.profile
    text(card,("%s    Lv.%d"):format(state.preview.slotName,p.actor.level),36,120,508,38,22,gold)
    text(card,("成员 %d   物品 %d   徽章 %d"):format(#p.cards,#p.items,#p.badges),36,166,508,38,18,ivory)
  elseif op == "import" then
    local p=state.preview
    text(card, ("%s    Lv.%d"):format(p.actor.name,p.actor.level),36,120,508,38,22,gold)
    text(card, ("成员 %d   物品 %d   徽章 %d   主线 %d 关"):format(#p.cards,#p.items,#p.badges,p.scenes[1].totalPassed),
      36,166,508,38,18,ivory)
    if p.importReserve then
      local jobs=0
      for _ in pairs(p.importReserve.sealAmplification) do jobs=jobs+1 end
      local details={}
      if #p.importReserve.items>0 then details[#details+1]=#p.importReserve.items.." 项物品" end
      if jobs>0 then details[#details+1]=jobs.." 个职介的刻印增幅" end
      text(card,table.concat(details,"、").."将保留，暂不生效",36,198,508,26,15,gold)
    end
  elseif op == "waiting" then
    text(card, "可取消并重新发起，不会写入已有档案。",36,131,508,68,20,gold)
    button(card, "cancel", "取消导入", 170, 230, 240, 56, send)
    return
  elseif op == "preset" then
    text(card, "全流程  /  全员满级满技能  /  不穿徽章", 36, 133, 508, 64, 22, gold)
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
    local portable = state.files and not row.error and not row.recovered
    if not row.error and not row.recovered then button(panel,"rename","重命名",572,421,portable and 114 or 171,49,send) end
    if portable then button(panel,"file-export","导出文件",698,421,126,49,send) end
    if row.id ~= state.active and (not row.error or row.error == "STORAGE_INVALID_PROFILE") then
      button(panel,"delete","删除",portable and 836 or 765,421,portable and 109 or 180,49,send,"danger")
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
  text(panel, ("本机  /  %d 份"):format(#state.items), 275, 24, 126, 57, 18, muted)
  if state.preset and not state.bin and not state.failure and not state.error and not state.fileSaved then
    button(panel, "preset", "满配测试", 405, (state.canImport or state.files) and 503 or 26, 152, 48, send)
  end
  if state.files and not state.bin and not state.failure then
    button(panel,"file-import","文件导入",405,26,110,48,send)
  end
  if state.canImport and not state.bin and not state.failure then
    button(panel,"import","在线导入",state.files and 526 or 405,26,110,48,send)
  end
  button(panel,"bin",state.bin and "存档列表" or ("回收站 "..state.binCount),647,26,112,48,send)
  if state.failure then
    button(panel, "retry", "重试", 770, 26, 115, 48, send)
  elseif not state.bin then
    button(panel, "create", "新建存档", 770, 26, 115, 48, send)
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
  elseif state.fileSaved then
    text(panel,"存档文件已导出",350,504,329,46,18,gold,"Center").name="file-saved"
  end
  if state.dialog then dialog(panel, state, send) end
end

-- HomeWindow reuses its controls when returning from a stage. At the first
-- stage of a new chapter, UpdateAdventureInfo finds no (currentStage - 1)
-- row and leaves the previous chapter's subtitle untouched. Restore the
-- empty subtitle used on cold entry without keeping a closed view alive.
local home = setmetatable({}, {__mode="v"})
function View.clearHomeStage()
  local controls = home[1]
  if controls then controls.Main.MiddleZone.AdventureBtn:GetChild("PlotNameTxt").text = "" end
end

-- Local panels in the account menu. Never mount a button on HomeWindow.
local function workshop(slots,trace,forge)
  local session=slots.session
  if not session or not session:isCurrent() then return end
  local G=slots.workshop
  local rows,suits
  if forge~="rotation" then rows,suits=G.list() end
  local sw,sh=1160,638
  local amber,dim,white,acid,bg,strip,edge=0xF3DA93,0xBDC0BB,0xF4F2E9,0xECF769,0x16171A,0x232528,0x494944
  local s={page=1,group=1,query="",quantity="1",suit=1,star=4,part=3,level=12,sub={},points={}}
  local render,modal,searchBox,qtyBox
  local function toast(t) FloatTipsUtil.ShowWarnTips(t) end
  local function label(p,str,x,y,w,h,size,c,align)
    local a=text(p,str,x,y,w,h,size or 20,c or white,align)
    pcall(function() a.autoSize=CS.FairyGUI.AutoSizeType.Shrink end)
    return a
  end
  local function lineAt(p,x,y,w) block(p,x,y,w,1,edge,.78) end
  local function input(p,name,value,x,y,w,h,limit,prompt)
    block(p,x,y,w,h,0x0F1011)
    block(p,x,y+h-2,w,2,0x9D906F)
    local a=text(p,value,x+10,y,w-20,h,21,white,"Left",true)
    a.name=name
    a.maxLength=limit
    pcall(function() a.promptText=prompt end)
    return a
  end
  local function action(f)
    return function()
      if s.busy or not session:isCurrent() or slots.session~=session then return end
      local ok,err=xpcall(function()
        if qtyBox then s.quantity=qtyBox.text or "" end
        if searchBox then s.typed=searchBox.text or "" end
        f()
      end,debug.traceback)
      if not ok then
        trace("workshop-ui "..tostring(err))
        s.busy=false
        View.close()
        toast("窗口已关闭，请重新进入")
      end
    end
  end
  local function tile(p,x,y,w,h,fn,style)
    local row=container(p,"entry",x,y,w,h)
    local chosen=style=="on"
    local hot=style=="go"
    block(row,0,0,w,h,hot and acid or chosen and amber or edge)
    if not hot then
      block(row,1,1,w-2,h-2,chosen and 0x423B2C or strip)
      if chosen then block(row,0,0,4,h,amber) end
    end
    if fn then row.onClick:Set(action(fn)) end
    return row
  end
  local function btn(p,str,x,y,w,h,fn,style,size)
    local row=tile(p,x,y,w,h,fn,style)
    label(row,str,3,0,w-6,h,size or 20,style=="go" and bg or style=="on" and amber or (fn and white or 0x777979),"Center")
    return row
  end
  local function icon(p,url,x,y,size)
    if not url or url=="" then return end
    pcall(function()
      local a=CS.FairyGUI.UIObjectFactory.NewObject(CS.FairyGUI.ObjectType.Loader)
      a.fill=CS.FairyGUI.FillType.Scale
      a.align=CS.FairyGUI.AlignType.Center
      a.verticalAlign=CS.FairyGUI.VertAlignType.Middle
      a.touchable=false
      place(p,a,x,y,size,size)
      a.url=UIUtil.GetResUrl(url)
    end)
  end
  local function quantity(p,x,y,w,row)
    local function step(n)
      local num=tonumber(s.quantity) or 0
      s.quantity=tostring(math.max(1,math.min(row.limit,math.floor(num)+n)))
      qtyBox.text=s.quantity
    end
    btn(p,"−",x,y,52,46,function() step(-1) end,nil,28)
    qtyBox=input(p,"gm-count",s.quantity,x+58,y,w-116,46,10,"输入数量")
    pcall(function() qtyBox.align=CS.FairyGUI.AlignType.Center;qtyBox.restrict="0-9";qtyBox.keyboardType=2 end)
    btn(p,"+",x+w-52,y,52,46,function() step(1) end,nil,26)
  end
  local function checked(row,design)
    if not row then toast("请先选择物品") return end
    if not s.quantity:match("^%d+$") or tonumber(s.quantity)<1 or tonumber(s.quantity)>row.limit then
      toast("请输入 1 至 "..row.limit.." 的整数") return
    end
    if design and s.left~=0 then toast("还有 "..s.left.." 点强化待分配") return end
    modal={row=row,design=design,n=tonumber(s.quantity)}
    render()
  end
  local errors={BADGE_FULL="徽章仓库空间不足，请先整理背包或领取邮件",ITEM_OVERFLOW="含待领取邮件的总量已超上限，请减少数量",
    BAD_COUNT="请核对数量",INVALID_BADGE="请核对徽章属性与点数",SESSION_CLOSED="存档已切换，请重新进入",
    FASHION_OWNED="已拥有该衣装或邮箱中已有一件",REVISION_CONFLICT="进度已更新，请重新进入存档"}
  local function submit()
    local order=modal
    if not order or order.sent then return end
    s.busy=true
    local uid,reason=slots.deliver(session,{key=order.row.key,count=order.n,design=order.design})
    s.busy=false
    if uid then
      order.sent=uid
      order.refresh=reason
      trace(("workshop-mail slot=%s uid=%s"):format(slots.active,uid))
    else
      trace("workshop-rejected "..tostring(reason))
      modal=nil
      toast(errors[reason] or "发放失败，请检查存档与剩余空间")
    end
    render()
  end
  local function cover(p,w,h,title)
    local shade=container(p,"chooser",0,0,sw,sh)
    block(shade,0,0,sw,sh,0x030404,.81)
    local c=container(shade,"sheet",(sw-w)/2,(sh-h)/2,w,h)
    block(c,0,0,w,h,edge)
    block(c,1,1,w-2,h-2,bg)
    block(c,0,0,w,3,amber)
    diamond(c,32,38,10,amber)
    label(c,title,56,14,w-94,54,25)
    lineAt(c,26,76,w-52)
    return c
  end
  local function confirm(p)
    local row=modal.row
    local info=G.describe(row,modal.design)
    local h=modal.design and 436 or 328
    local c=cover(p,690,h,modal.sent and "邮件已发送" or "确认发放")
    icon(c,row.icon,34,91,65)
    label(c,row.name.."    × "..modal.n,119,85,534,48,24,amber)
    label(c,("存档 %02d   /   %s"):format(slots.active,modal.sent and "请前往主页邮箱领取" or "领取后才会入账"),119,128,529,33,19,dim)
    if modal.design then
      local r=modal.design
      label(c,info:match("^.-\n(.-)\n").."     Lv."..r.level,40,177,606,38,21,white)
      for i,id in ipairs(r.subs) do
        local a,b=G.attribute(id,r.plus[i])
        label(c,("%s  %s  (%d次)"):format(a,b,r.plus[i]),40+((i-1)%2)*314,225+((i-1)//2)*43,300,40,19,dim)
      end
    else
      label(c,row.tag.."   /   编号 "..row.id,36,175,620,42,20,dim)
    end
    lineAt(c,30,h-101,630)
    btn(c,modal.sent and "继续发放" or "返回修改",34,h-78,292,53,function() modal=nil;render() end)
    btn(c,modal.sent and "返回设置" or "发送到邮箱",350,h-78,305,53,modal.sent and View.close or submit,"go",22)
  end
  local categories={"全部","货币","信物","刻印","礼包","成员","衣装","徽章"}
  local function filter()
    s.filtered={}
    local q=(s.query or ""):lower():gsub("^%s+",""):gsub("%s+$","")
    for _,item in ipairs(rows) do
      if (s.group==1 or item.tag==categories[s.group]) and (q=="" or item.search:find(q,1,true)) then
        s.filtered[#s.filtered+1]=item
      end
    end
    s.page=1
    s.row=s.filtered[1]
  end
  local function inventory(p)
    if not s.filtered then filter() end
    searchBox=input(p,"gm-query",s.typed or s.query,32,88,471,46,48,"输入物品名称、角色名或编号")
    local function search()
      s.query=s.typed or ""
      s.group=1;filter();render()
    end
    btn(p,"搜索",513,88,108,46,search,"on")
    btn(p,"清空",630,88,104,46,function() s.typed="";search() end)
    for i,name in ipairs(categories) do
      btn(p,name,32+(i-1)*88,150,84,39,function()
        s.query=s.typed or "";s.group=i;filter();render()
      end,i==s.group and "on" or nil,18)
    end
    for i=1,12 do
      local x,y=32+((i-1)%2)*354,202+((i-1)//2)*58
      local row=s.filtered[(s.page-1)*12+i]
      if row then
        local a=tile(p,x,y,347,53,function()s.row=row;render()end,row==s.row and "on" or nil)
        icon(a,row.icon,9,5,43)
        label(a,row.name,59,0,275,31,19,row==s.row and amber or white)
        label(a,row.tag.."   ·   "..row.id,60,28,273,22,14,dim)
      end
    end
    if #s.filtered==0 then label(p,"未找到物品，试试名称或编号",40,312,684,70,24,dim,"Center") end
    local pages=math.max(1,(#s.filtered+11)//12)
    local function jump(n) s.page=n;s.row=s.filtered[(n-1)*12+1];render() end
    btn(p,"上一页",32,565,135,44,s.page>1 and function()jump(s.page-1)end)
    btn(p,"下一页",594,565,138,44,s.page<pages and function()jump(s.page+1)end)
    label(p,("%d / %d     共 %d 项"):format(s.page,pages,#s.filtered),170,565,421,44,19,dim,"Center")
    block(p,754,89,1,520,edge)
    local row=s.row
    if not row then return end
    icon(p,row.icon,906,94,100)
    label(p,row.name,778,203,350,45,25,amber,"Center")
    label(p,row.tag.."   /   "..row.id,778,244,350,33,18,dim,"Center")
    lineAt(p,783,291,342)
    label(p,"发放数量",783,307,125,38,21)
    label(p,"单封上限 "..row.limit,910,307,216,38,17,dim,"Right")
    quantity(p,783,355,343,row)
    for i,n in ipairs({1,10,100,1000}) do
      btn(p,tostring(n),783+87*(i-1),413,81,39,n<=row.limit and function()s.quantity=tostring(n);qtyBox.text=s.quantity end or nil,nil,18)
    end
    local tip=({[2]="重复成员按游戏规则转换为信物等物资",[3]="随机属性，如需指定词条请用徽章制作",[4]="已拥有的衣装无法重复发放"})[row.k] or (row.id==21000005 and "领取后将计入团队资历，最高 60 级" or "输入数量并确认后，在本档邮箱领取")
    label(p,tip,778,472,352,44,18,dim,"Center")
    btn(p,"发送到邮箱",783,544,343,61,function()checked(row)end,"go",23)
  end
  local function loadDesign()
    local base=suits[s.suit].map[s.star*10+s.part]
    s.base=base
    s.level=math.max(0,math.min(base.level_max,s.level))
    local pool=G.pool(base,s.level,s.main)
    if not pool then s.main=nil end
    if not s.main then
      s.main=G.pool(base,s.level).mains[1]
      pool=G.pool(base,s.level,s.main)
    end
    local allowed={}
    for _,id in ipairs(pool.subs) do allowed[id]=true end
    local list,plus={},{}
    local left=pool.points
    local function add(id,n)
      if allowed[id] and #list<pool.n then
        allowed[id]=nil
        list[#list+1]=id
        plus[#list]=math.min(n or 0,left)
        left=left-plus[#list]
      end
    end
    for i,id in ipairs(s.sub) do add(id,s.points[i]) end
    for _,k in ipairs({8,4,2,3}) do
      for _,id in ipairs(pool.subs) do
        if TableData.GetConfig(id,"BaseBadgeAttribute",true).type==k then add(id) end
      end
    end
    for _,id in ipairs(pool.subs) do add(id) end
    s.sub,s.points,s.pool,s.left=list,plus,pool,left
  end
  local function picker(p,index)
    local main=index==0
    local options=main and s.pool.mains or s.pool.subs
    local c=cover(p,884,480,main and "选择主属性" or ("选择副属性 "..index))
    for i,id in ipairs(options) do
      local occupied
      for n,key in ipairs(s.sub) do if id==key then occupied=n end end
      local on=main and id==s.main or occupied==index
      local name,value=G.attribute(id,main and s.level or s.points[index])
      local tag=on and "  ✓" or occupied and ("  ·  换位 "..occupied) or ""
      btn(c,name.."  "..value..tag,28+((i-1)%3)*278,100+((i-1)//3)*70,270,59,function()
        if main then s.main=id
        else
          if occupied then s.sub[occupied]=s.sub[index] end
          s.sub[index]=id
        end
        s.picker=nil
        render()
      end,on and "on" or nil,19)
    end
    label(c,"每种属性只能选一次，点已选词条可交换位置",30,394,594,56,18,dim)
    btn(c,"返回制作",659,398,193,48,function() s.picker=nil;render() end)
  end
  local function craft(p)
    loadDesign()
    local base=s.base
    local row=G.lookup("3:"..base.id)
    local pool=s.pool
    label(p,"选择套装",33,82,284,40,22,amber)
    for i,suit in ipairs(suits) do
      local x,y=32+((i-1)%2)*193,130+((i-1)//2)*46
      local t=tile(p,x,y,186,41,function() s.suit=i;render() end,i==s.suit and "on" or nil)
      icon(t,suit.icon,9,4,33)
      label(t,suit.name,49,0,132,41,19,i==s.suit and amber or white)
    end
    for i,title in ipairs({"一号位","二号位","三号位"}) do
      btn(p,title,32+(i-1)*129,425,121,46,function() s.part=i;s.main=nil;render() end,s.part==i and "on" or nil)
    end
    for i=1,4 do
      btn(p,i.." 星",32+(i-1)*96,485,90,45,function()
        if s.level==s.base.level_max then s.level=12 end
        s.star=i;s.main=nil;render()
      end,s.star==i and "on" or nil)
    end
    label(p,"等级",33,554,64,45,20)
    btn(p,"−",100,553,48,46,s.level>0 and function()s.level=s.level-1;render()end,nil,26)
    btn(p,s.level.." / "..base.level_max,154,553,116,46,function()s.levelPicker=true;render()end)
    btn(p,"+",276,553,48,46,s.level<base.level_max and function()s.level=s.level+1;render()end,nil,25)
    btn(p,"满级",330,553,81,46,function()s.level=base.level_max;render()end)
    block(p,434,90,1,520,edge)
    icon(p,base.icon,461,84,65)
    label(p,row.name.."     Lv."..s.level,541,84,425,38,25,amber)
    label(p,suits[s.suit].name.."   /   "..s.part.." 号位",543,121,397,32,18,dim)
    btn(p,"清空加点",969,93,152,45,function() s.points={};render() end)
    local name,val=G.attribute(s.main,s.level)
    label(p,"主属性",464,168,116,51,20,dim)
    btn(p,name.."    "..val.."          选择  ›",594,167,529,50,function()s.picker=0;render()end,"on",21)
    lineAt(p,465,232,658)
    label(p,"副属性    "..pool.n.." 条",464,241,292,40,20)
    label(p,"可分配强化     "..s.left.." / "..pool.points,757,241,365,40,21,s.left>0 and amber or acid,"Right")
    for i=1,4 do
      local y=292+(i-1)*52
      local id=s.sub[i]
      if id then
        local a,v=G.attribute(id,s.points[i])
        btn(p,a.."    "..v.."     ›",464,y,382,44,function()s.picker=i;render()end,nil,20)
        btn(p,"−",863,y,60,44,s.points[i]>0 and function()s.points[i]=s.points[i]-1;render()end,nil,26)
        label(p,"+"..s.points[i],930,y,123,44,22,s.points[i]>0 and amber or white,"Center")
        btn(p,"+",1061,y,62,44,s.left>0 and function()s.points[i]=s.points[i]+1;render()end,nil,25)
      else
        label(p,"提升等级后解锁",464,y,381,44,18,dim,"Center")
      end
    end
    lineAt(p,464,510,658)
    label(p,"制作数量",465,518,250,34,18,dim)
    quantity(p,465,554,287,row)
    btn(p,"发送到邮箱",787,546,336,55,function()
      checked(row,{main=s.main,level=s.level,subs=s.sub,plus=s.points})
    end,"go",23)
    if s.picker then picker(p,s.picker) end
    if s.levelPicker then
      local c=cover(p,728,394,"选择强化等级")
      for n=0,base.level_max do
        btn(c,"Lv."..n,30+(n%5)*135,95+(n//5)*67,125,57,function()s.level=n;s.levelPicker=nil;render()end,n==s.level and "on" or nil)
      end
      btn(c,"返回制作",495,313,200,52,function()s.levelPicker=nil;render()end)
    end
  end
  local function rotation(p)
    s.mode=s.mode or "world"
    s.catalog=s.catalog or assert(slots.rotationView(session))
    local k=s.mode
    local opt=s.catalog[k]
    local function identify(id)
      for _,v in ipairs(opt.rows) do if v.id==id then return v.name end end
    end
    s.pick=s.pick or opt.selected
    local pending=s.pick~=opt.selected
    local function apply(id)
      s.busy=true
      local result,reason=slots.changeRotation(session,k,id)
      s.busy=false
      if not result then
        toast(reason=="IN_BATTLE" and "请先结束当前战斗" or "未能保存，请重新打开首领轮换")
        return
      end
      s.catalog=result
      s.pick=nil
      render()
      toast(id==0 and "已恢复自动轮换" or k=="fault" and "已切换灾兆断层" or "已切换首领")
    end
    local function openMode()
      if opt.locked then toast(opt.locked) return end
      local function ready()
        return session:isCurrent() and slots.session==session
      end
      View.close()
      if k=="fault" then
        ld("TimeLimitedTower",function()
          if not ready() then return end
          TimeLimitedTowerService.GetTimeLimitedTowerInfoReq(function()
            if ready() then OpenWindow(WinResConfig.TimeLimitedTowerWindow.name) end
          end)
        end)
      elseif k=="world" then
        ld("WorldBoss")
        if EnterClampUtil.WhetherToEnter(FEATURE_ENUM.WORLD_BOSS,true) then
          WorldBossService.GetWorldBossAllInfoReq(function()
            if ready() then OpenWindow(WinResConfig.WorldBossWindow.name) end
          end)
        end
      elseif k=="raid" then
        ld("RaidBoss")
        if EnterClampUtil.WhetherToEnter(FEATURE_ENUM.ADVENTURE_RAID,true) then
          RaidBossService.GetRaidBossInfoReq(function()
            if ready() then OpenWindow(WinResConfig.RaidBossWindow.name) end
          end)
        end
      else
        ld("GuildWar")
        if EnterClampUtil.WhetherToEnter(FEATURE_ENUM.HOME_GUILD_WAR,true) then GuildWarMgr.OpenGuildWarWindow() end
      end
    end
    local tabs={{"world","噩梦投影"},{"raid","幻象禁地"},{"war","强敌来袭"}}
    if s.catalog.fault then tabs[4]={"fault","灾兆断层"} end
    local width=1110//#tabs
    for i,tab in ipairs(tabs) do
      btn(p,tab[2],30+(i-1)*width,82,width-10,52,function()
        s.mode,s.pick=tab[1],nil
        render()
      end,k==tab[1] and "on" or nil,23)
    end
    if k=="fault" then
      label(p,"选择期数",33,149,300,38,21,amber)
      label(p,"本周已通关层数",475,149,215,38,18,dim,"Right")
      for i,row in ipairs(opt.rows) do
        local pane=tile(p,30+((i-1)%5)*135,194+((i-1)//5)*79,126,70,
          function() s.pick=row.id;render() end,s.pick==row.id and "on" or nil)
        local active=row.id==opt.current
        label(pane,(active and "◆ " or "")..row.name,1,4,124,33,19,active and acid or white,"Center")
        label(pane,("%d / 10"):format(row.passed),1,36,124,28,17,dim,"Center")
      end
    else
      label(p,k=="war" and "选择首领阵容" or "选择首领",33,149,300,38,21,amber)
      label(p,(k=="war" and "%d 组可选" or "%d 位可选"):format(#opt.rows),519,149,171,38,18,dim,"Right")
      local stride=k=="raid" and 79 or 106
      for i,row in ipairs(opt.rows) do
        local h=stride-10
        local pane=tile(p,30,194+(i-1)*stride,666,h,function() s.pick=row.id;render() end,
          s.pick==row.id and "on" or nil)
        local c=s.pick==row.id and amber or dim
        label(pane,("%02d"):format(i),7,0,70,h,24,c,"Center")
        block(pane,74,14,1,h-28,edge)
        label(pane,row.name,96,h/2-32,412,35,23,white)
        label(pane,row.note,96,h/2+3,549,29,17,dim)
        if row.id==opt.current then
          label(pane,"生效中",532,h/2-31,111,33,18,acid,"Right")
        elseif row.id==s.pick then
          label(pane,"已选",536,h/2-31,107,33,18,amber,"Right")
        end
      end
      if k~="raid" then
        label(p,k=="war" and "选择阵容后，可在会战地图中挑选目标。" or "最高伤害与出战阵容按首领分别记录。",
          32,531,656,44,19,dim)
      end
    end
    block(p,720,157,410,432,0x1D1F22)
    diamond(p,748,187,8,amber)
    label(p,opt.selected==0 and "自动轮换" or "手动指定",769,167,318,41,20,amber)
    label(p,identify(opt.current) or "本期首领",746,218,365,52,29,white)
    label(p,"自动模式  ·  "..(identify(opt.automatic) or "本期首领"),746,274,361,35,17,dim)
    lineAt(p,745,322,362)
    local explanation=label(p,opt.info,744,334,363,70,18,dim)
    explanation.singleLine=false
    explanation.text=opt.info
    label(p,pending and ("待切换至  "..(identify(s.pick) or "")) or opt.locked or "当前存档已生效",
        745,409,364,36,18,(pending or opt.locked) and amber or acid)
    btn(p,"恢复自动轮换",744,461,362,45,(opt.selected~=0 or pending) and function()
      if opt.selected==0 then s.pick=0;render() else apply(0) end
    end or nil)
    btn(p,pending and "应用切换" or "前往挑战",744,520,362,52,
        pending and function()apply(s.pick)end or openMode,(pending or not opt.locked) and "go" or nil,22)
    label(p,"轮换选择仅对本存档生效。切换不会补充次数或重置奖励。",32,593,1096,32,17,dim)
  end


  render=function()
    qtyBox,searchBox=nil,nil
    View.close()
    local root=CS.FairyGUI.GRoot.inst
    local w,h=root.width,root.height
    local scale=math.min(w/(sw+44),h/(sh+34),1.25)
    layer=container(root,"local-workshop",0,0,w,h)
    layer.sortingOrder=12000
    block(layer,0,0,w,h,0x040509,.82)
    local p=container(layer,"workshop",(w-sw*scale)/2,(h-sh*scale)/2,sw,sh)
    p:SetScale(scale,scale)
    block(p,0,0,sw,sh,edge)
    block(p,1,1,sw-2,sh-2,bg,.99)
    block(p,2,2,sw-4,64,0x0C0D0E)
    diamond(p,35,33,11,amber)
    label(p,forge=="rotation" and "首领轮换" or forge and "徽章制作" or "GM 物品发放",59,7,350,53,27)
    label(p,("当前存档  %02d"):format(slots.active),737,8,216,51,19,dim,"Right")
    btn(p,"返回设置",977,12,153,42,View.close)
    if forge=="rotation" then rotation(p) elseif forge then craft(p) else inventory(p) end
    if modal then confirm(p) end
  end
  render()
end

local function attachWorkshop(slots,trace)
  local window=require("ActorInfoWindow")
  if View.workshopWindow==window then return end
  local fill=assert(window.UpdateTipsList)
  local normalGap,normalY,normalHeight
  window.UpdateTipsList=function(...)
    local rows,uis
    for i=1,12 do
      local k,v=debug.getupvalue(fill,i)
      if not k then break end
      if k=="curSettingList" then rows=v elseif k=="uis" then uis=v end
    end
    if type(rows)=="table" and rows[3] and rows[3].iconName=="Account_3" and not rows[#rows].localEntry then
      local function add(template,name,action,tips,forge)
        local item={}
        for k,v in pairs(template) do item[k]=v end
        item.localEntry=true
        item.name,item.btnTxt,item.tips=name,action,tips
        item.clickFunc=function()
          local ok,err=xpcall(function()
            if forge=="festival" then return View.openFestival() end
            workshop(slots,trace,forge)
          end,debug.traceback)
          if not ok then View.close();trace("workshop-open "..tostring(err));FloatTipsUtil.ShowWarnTips("打开失败，请重试") end
        end
        rows[#rows+1]=item
      end
      add(rows[1],"GM 物品发放","GM 入口","搜索物品并指定数量，发送至本档邮箱。",false)
      add(rows[3],"徽章制作","制作徽章","选择套装、位置与属性，分配强化点数后通过邮件领取。",true)
      add(rows[2],"首领轮换","切换首领","切换噩梦投影、幻象禁地、强敌来袭和灾兆断层。","rotation")
      add(rows[1],"活动切换","切换活动","选择主页展示的活动，各活动的进度独立保留。","festival")
    end
    -- Leave the original settings rows intact. Keep their descriptions
    -- clear of the bottom fade on the seven-row account page only.
    if uis then
      local ok,err=pcall(function()
        local list=uis.Main.GameSet.SetUI.SetTipsList
        normalGap=normalGap or list.lineGap
        normalY,normalHeight=normalY or list.y,normalHeight or list.height
        local account=type(rows)=="table" and rows[6] and rows[6].localEntry
        list.lineGap=account and normalGap-25 or normalGap
        list.y=normalY-(account and 35 or 0)
        list.height=normalHeight+(account and 68 or 0)
      end)
      if not ok then trace("workshop-spacing "..tostring(err)) end
    end
    return fill(...)
  end
  View.workshopWindow=window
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
    if list.numChildren==0 then return end
    -- D415 recycles the buttons. Clear stale labels even when the order changes.
    for i=0,list.numChildren-1 do
      local old=list:GetChildAt(i):GetChild("cn-choice")
      if old then old:Dispose() end
    end
    local activity=70060295
    local index
    for i,row in ipairs(window.SortGacha()) do
      if row.actId==activity then index=i-1;break end
    end
    if not index or index>=list.numChildren then return end
    local item=list:GetChildAt(index)
    local choice=LotteryData.GetGachaPoolByActId(activity)
    local pool=choice and (choice.poolId or 0)>0 and TableData.GetConfig(choice.poolId,"BaseGacha")
    local w,h=item.width,item.height
    local tab=container(item,"cn-choice",0,0,w,h)
    tab.touchable=false
    if not pool then
      block(tab,2,2,w-4,h-4,ink)
      block(tab,2,2,3,h-4,gold)
      text(tab,"五星自选",0,0,w,h,22,gold,"Center")
      return
    end
    -- A refresh can leave the last 25 pixels of the portrait outside the list.
    if LotteryData.curPage==index and list.scrollPane then
      list:ScrollToView(index,false)
    end
    local loader=item:GetChild("BannerLoader")
    loader.url=UIUtil.GetResUrl(pool.banner)
    if pool.banner==TableData.GetConfig(24000002,"BaseGacha").banner then
      local card=TableData.GetConfig(pool.main_card_ids[1],"BaseCard")
      local portrait=CS.FairyGUI.UIObjectFactory.NewObject(CS.FairyGUI.ObjectType.Loader)
      block(tab,2,2,w-4,h-4,ink)
      block(tab,2,2,3,h-4,gold)
      -- The rectangular head is designed for the wide UP strip. A square
      -- portrait fits this shorter tile without cropping or covering the face.
      local side=h-8
      portrait.fill=CS.FairyGUI.FillType.Scale
      portrait.align=CS.FairyGUI.AlignType.Center
      portrait.verticalAlign=CS.FairyGUI.VertAlignType.Middle
      place(tab,portrait,w-side-5,4,side,side)
      UIUtil.SetHeadByFaceId(card.fashion_id+1,portrait,HEAD_ICON_TYPE_ENUM.SQUARE)
      text(tab,card.name(),6,22,w-side-14,h-26,21,ivory,"Center")
    end
    block(tab,2,2,46,23,ink,.8)
    text(tab,"自选",2,2,46,23,15,gold,"Center")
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

local function festivalWindow(event,kind)
  return WinResConfig["Activity"..(event.show==1 and "" or event.show)..kind.."Window"]
end

local function openFestivalPass(event)
  ld("Passport",function()
    PassportService.GetBattlePassInfoReq(function()
      if ActivityDungeonData.GetShowId()~=event.show then return end
      local pass=PassportData.GetActivityPassport()
      if not pass or pass.passPortId~=event.config.pass_port_id then
        FloatTipsUtil.ShowWarnTips("当前活动凭证尚未解锁")
        return
      end
      ActivityDungeonMgr.activityIndex=0
      OpenWindow(festivalWindow(event,"Passport").name)
    end)
  end)
end

-- The first four D415 controllers hide the native PassBtn when setting
-- up the active event. Story review skips InitBtnTxt and stays unchanged.
local function bindEarlyPass(event)
  local entry=festivalWindow(event,"Dungeon")
  local window=require(entry.name)
  local init=window.InitBtnTxt
  if window.localPassInit==init then return end
  local getter="Get"..entry.package.."_ActivityDungeonWindowUis"
  local create=_G[getter]
  local refs=setmetatable({},{__mode="v"})
  _G[getter]=function(...)
    local controls=create(...)
    refs.controls=controls
    return controls
  end
  window.InitBtnTxt=function(...)
    init(...)
    local pass=refs.controls and refs.controls.Main.PassBtn
    if not pass then return end
    pass.visible=true
    UIUtil.SetText(pass,TableData.GetConfig(event.config.pass_port_id,"BaseBattlePassport").name())
    pass.onClick:Set(function() openFestivalPass(event) end)
  end
  window.localPassInit=window.InitBtnTxt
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
  button(panel,"route-Passport","活动凭证",395,191,227,45,function()
    View.close()
    openFestivalPass(event)
  end)
  local function enter(kind)
    local win=festivalWindow(event,kind)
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
      if event.show==show and show<=4 then
        bindEarlyPass(event)
        break
      end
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
  banner.name="local-festival"
  View.openFestival=function()
    festivalPicker(slots,events.current(slots.session:read().profile),function(nextEvent)
      selected=nextEvent
      home.ShowActivityDungeon()
      ActivityDungeonData.ClearData()
      ActivityDungeonService.GetActivityAllReq()
      if PassportService and PassportService.GetBattlePassInfoReq then
        PassportService.GetBattlePassInfoReq()
      end
    end)
  end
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
  local tipY
  View.drawSetting = function(item, definition, ...)
    local icon = definition.iconName
    if not definition.localEntry and (icon == "Account_2" or (icon == "Account_3" and View.books)) then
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
    local result = draw(item, definition, ...)
    -- Row objects are reused on other tabs. Restore their normal text baseline.
    if item and item.GetChild then
      local tips = item:GetChild("TipsTxt")
      if tips then
        tipY = tipY or tips.y
        local account = definition.localEntry or (icon and icon:match("^Account_"))
        tips.y = tipY - (account and 6 or 0)
      end
    end
    return result
  end
  window.UpdateSetTips = View.drawSetting
end

function View.bindHome(open, trace, slots)
  bindBanner(trace)
  require("Home_HomeWindowByName")
  local original = GetHome_HomeWindowUis
  GetHome_HomeWindowUis = function(parent)
    local controls = original(parent)
    home[1] = controls
    if slots.workshop then
      local ok, err = pcall(attachWorkshop, slots, trace)
      if not ok then trace("account-settings-error " .. tostring(err)) end
    end
    local ok, message = pcall(bindAccount, open, trace, slots)
    if not ok then trace("account-settings-error " .. tostring(message)) end
    local bottom = controls.Main and controls.Main.BottomLeft
    if bottom and not bottom.root:GetChild("local-festival") then
      ok, message = pcall(homeEvents, bottom, slots, trace)
      if not ok then trace("home-events-error " .. tostring(message)) end
    end
    return controls
  end
end

return View
