-- Build 23 retains the D105 ShopPic atlas at the original PlayerAssets
-- offset. D415 still uses the same Month / Template1 controls but its ShopPic
-- no longer exports the three static banners. Do not replace the live package.
local MarketView = {}
local installed, atlas
local sprites = {
  ["ShopPic:ShopPicMonth_1000"]    = {0,1124,1028,560,false},
  ["ShopPic:ShopPicFirst_1000"]    = {1030,0,560,1028,true},
  ["ShopPic:ShopPicOneYuan_1000"]  = {0,562,1028,560,false},
}

local UI = require("StandaloneTheme")
local line, ivory, muted, gold = UI.line, UI.ivory, UI.muted, UI.gold
local container, block, text, button = UI.container, UI.block, UI.text, UI.button
local PW, PH, PAGE = 760, 560, 7
local picker = {layer=nil, parent=nil, page=1, selected=nil, rows=nil, shared=nil, trace=nil}
local entryButton, entryShared, entryTrace
local uiHook, uiShared, uiTrace, uiPatched

local function hint(message)
  if FloatTipsUtil and FloatTipsUtil.ShowWarnTips then FloatTipsUtil.ShowWarnTips(message) end
end

local function closePicker()
  if not picker.layer then return end
  local old = picker.layer
  picker.layer = nil
  pcall(function() old:RemoveFromParent() end)
  pcall(function() old:Dispose() end)
end

function MarketView.refreshEntry()
  if not entryButton then return end
  local shared = entryShared
  local passport = shared and shared.passport
  local profile = passport and passport.profile
  local name = "选择往期"
  if profile then
    local ok, rows = pcall(passport.catalog, profile, shared.clock:now())
    if ok and type(rows) == "table" then
      for _, row in ipairs(rows) do
        if row.active then name = row.name break end
      end
    end
  end
  pcall(function()
    local label = entryButton:GetChild("period-name")
    if label then label.text = name end
  end)
end

local renderPicker

local function confirmPick()
  local shared, trace = picker.shared, picker.trace
  local id = picker.selected
  if not shared or not id then return end
  local row
  for _, item in ipairs(picker.rows or {}) do if item.id == id then row = item end end
  if row and row.active then
    hint("当前已是这一期凭证")
    closePicker()
    return
  end
  if type(shared.localRequest) ~= "function" then
    hint("本地服务尚未就绪，请重新进入")
    return
  end
  local ok, result, reason = pcall(shared.localRequest, "PassportSelectPhase", {phaseId=id})
  if not ok then
    if trace then trace("passport-select-error " .. tostring(result)) end
    hint("切换期次失败，请重试")
    return
  end
  if not result then
    if trace then trace("passport-select-rejected " .. tostring(reason)) end
    hint(reason == "PASSPORT_LOCKED" and "账号达到 3 级后可开启凭证"
      or reason == "INVALID_PASSPORT_PHASE" and "该期次不可用"
      or reason == "SESSION_CLOSED" and "请重新进入存档后再试"
      or "切换期次失败，请重试")
    return
  end
  closePicker()
  if trace then trace("passport-selected " .. id) end
  MarketView.refreshEntry()
  hint("已切换到「" .. (row and row.name or "所选期次") .. "」")
end

renderPicker = function()
  closePicker()
  local parent, shared = picker.parent, picker.shared
  if not parent or not shared then return end
  local rows = picker.rows or {}
  local pages = math.max(1, (#rows + PAGE - 1) // PAGE)
  if picker.page > pages then picker.page = pages end
  local w, h = parent.width, parent.height
  if not w or w <= 0 or not h or h <= 0 then
    w, h = CS.FairyGUI.GRoot.inst.width, CS.FairyGUI.GRoot.inst.height
  end
  local scale = math.min(w / (PW + 48), h / (PH + 32), 1.1)
  local layer = container(parent, "passport-picker", 0, 0, w, h)
  picker.layer = layer
  layer.sortingOrder = 12000
  block(layer, 0, 0, w, h, 0x070607, .68)
  local panel = container(layer, "passport-card", (w - PW * scale) / 2, (h - PH * scale) / 2, PW, PH)
  panel:SetScale(scale, scale)
  UI.panel(panel,PW,PH)
  UI.heading(panel,34,16,342)
  block(panel, 30, 84, 700, 1, line)
  text(panel, "选择凭证期次", 52, 6, 380, 54, 28, ivory)
  text(panel, "每期独立保存进度 · 选定后 42 天", 52, 50, 480, 26, 15, muted)
  button(panel, "close", "×", PW - 76, 18, 46, 44, function() closePicker() end)
  local now = shared.clock and shared.clock:now() or os.time()
  local start = (picker.page - 1) * PAGE
  for offset = 1, PAGE do
    local row = rows[start + offset]
    if not row then break end
    local chosen = row.id == picker.selected
    local entry = container(panel, "phase-" .. row.id, 30, 92 + (offset - 1) * 54, 700, 48)
    UI.row(entry,700,48,chosen)
    text(entry, row.name, 14, 0, 420, 28, 20, chosen and gold or ivory)
    local note = "期号 " .. row.id
    if row.finish then
      local days = math.max(0, (row.finish - now) // 86400)
      note = note .. "  ·  剩余 " .. days .. " 天"
    end
    text(entry, note, 14, 26, 420, 20, 14, muted)
    local badge = row.active and "当前" or (row.level and ("Lv." .. row.level)) or ""
    text(entry, badge, 556, 0, 130, 48, 17, row.active and gold or muted, "Right")
    entry.onClick:Set(function()
      picker.selected = row.id
      renderPicker()
    end)
  end
  if pages > 1 then
    if picker.page > 1 then
      button(panel, "prev", "上一页", 30, PH - 64, 118, 44, function()
        picker.page = picker.page - 1
        renderPicker()
      end)
    end
    text(panel, picker.page .. "  /  " .. pages, 152, PH - 64, 116, 44, 18, muted, "Center")
    if picker.page < pages then
      button(panel, "next", "下一页", 272, PH - 64, 118, 44, function()
        picker.page = picker.page + 1
        renderPicker()
      end)
    end
  end
  button(panel, "cancel", "取消", PW - 340, PH - 64, 150, 48, function() closePicker() end)
  button(panel, "confirm", "确认切换", PW - 180, PH - 64, 150, 48, confirmPick, "primary")
end

local function openPicker(parent, shared, trace)
  local passport = shared and shared.passport
  if not passport or type(passport.catalog) ~= "function" then return end
  local profile = passport.profile
  if not profile then
    hint("请先进入存档")
    return
  end
  if not passport.unlocked(profile) then
    hint("账号达到 3 级后可开启凭证")
    return
  end
  local ok, rows = pcall(passport.catalog, profile, shared.clock:now())
  if not ok or type(rows) ~= "table" or #rows == 0 then
    if trace then trace("passport-catalog-error " .. tostring(rows)) end
    hint("凭证期次配置不可用")
    return
  end
  picker.parent, picker.shared, picker.trace = parent, shared, trace
  picker.rows, picker.page, picker.selected = rows, 1, nil
  for index, row in ipairs(rows) do
    if row.active then
      picker.selected = row.id
      picker.page = (index - 1) // PAGE + 1
    end
  end
  renderPicker()
  if trace then trace("passport-picker-open " .. #rows) end
end

local function attachEntry(parent, controls, shared, trace)
  if not parent or not controls or not shared then return end
  if parent:GetChild("passport-period") then
    MarketView.refreshEntry()
    return
  end
  local passport = shared.passport
  local profile = passport and passport.profile
  if not profile then return end
  local main = controls.Main
  -- Requested corner: the free area at the top right of the recommend page.
  -- Style follows the original sidebar tabs: plain text plus a hairline, with
  -- no filled plate of its own.
  local w, h = 190, 64
  local x = parent.width and parent.width - w - 28 or 38
  local y = 10
  local ceiling = parent.height and parent.height * 0.62
  if ceiling and ceiling > 0 and y + h > ceiling then y = math.floor(ceiling) - h end
  if y < 0 then y = 0 end
  if x < 0 then x = 38 end
  local item = container(parent, "passport-period", x, y, w, h)
  text(item, "凭证期次", 0, 0, w, 30, 21, gold, "Center")
  text(item, "", 0, 28, w, 22, 14, muted, "Center").name = "period-name"
  block(item, 28, h - 5, w - 56, 1, line, .85)
  item.onClick:Set(function()
    local ok, err = pcall(openPicker, parent, shared, trace)
    if not ok then
      if trace then trace("passport-picker-error " .. tostring(err)) end
      hint("凭证期次界面异常，请重试")
    end
  end)
  entryButton, entryShared, entryTrace = item, shared, trace
  MarketView.refreshEntry()
  local region = main and main.TabRegion
  local ctr = region and region.c1Ctr
  if ctr then
    -- ShopWindow.TabOnClick stores the 1-based page, so 推荐 is index 1.
    local function update()
      local profile = passport.profile
      local shown = ctr.selectedIndex == 1 and profile ~= nil and passport.unlocked(profile)
      item.visible = shown
      if not shown then closePicker() end
    end
    ctr.onChanged:Add(update)
    update()
  end
  if trace then trace("passport-entry-attached " .. math.floor(x) .. "," .. math.floor(y)) end
end

-- The binder that defines GetShop_ShopWindowUis ships with the client Lua.
-- Wrap it first; the ShopWindow patch below is a fallback for builds where the
-- global only appears when the window package loads.
local function hookUi()
  local original = rawget(_G, "GetShop_ShopWindowUis")
  if uiHook and original == uiHook then return true end
  if type(original) ~= "function" then return false end
  uiHook = function(parent)
    local controls = original(parent)
    local ok, err = pcall(attachEntry, parent, controls, uiShared, uiTrace)
    if not ok and uiTrace then uiTrace("passport-entry-error " .. tostring(err)) end
    return controls
  end
  _G.GetShop_ShopWindowUis = uiHook
  return true
end

function MarketView.install(shared, trace)
  if shared then uiShared, uiTrace = shared, trace or uiTrace end
  if not uiShared or not uiShared.passport then return end
  if not hookUi() then
    if pcall(require, "Shop_ShopWindowByName") then hookUi() end
  end
  if uiPatched then return end
  local ok, window = pcall(require, "ShopWindow")
  if ok and type(window) == "table" and type(window.OnInit) == "function" then
    local original = window.OnInit
    window.OnInit = function(bridgeObj)
      hookUi()
      return original(bridgeObj)
    end
    uiPatched = true
  end
end

-- The packed APK is ZIP32, without data descriptors. Signing and alignment
-- change the outer offset. Read local headers and skip compressed payloads.
local function findAtlas(file)
  for _ = 1, 4096 do
    local header = file:read(30)
    if not header or header:sub(1,4) ~= "PK\3\4" then break end
    local flags, method, size, nameLen, extraLen = string.unpack("<I2I2xxxxxxxxI4xxxxI2I2", header, 7)
    if flags & 8 ~= 0 then break end
    local name = file:read(nameLen)
    local start = file:seek("cur",extraLen)
    if name == "assets/PlayerAssets/playerassets.assets" then
      assert(method==0 and size >= 1392850075+1102926)
      local offset = file:seek("set",start+1392850075)
      assert(file:read(8) == "UnityFS\0")
      return offset
    end
    assert(file:seek("cur",size))
  end
  error("original shop atlas not present")
end

local function loadAtlas()
  local ue = CS.UnityEngine
  local path = ue.Application.dataPath
  local file = assert(io.open(path,"rb"))
  local ok, offset = pcall(findAtlas,file)
  file:close()
  assert(ok,offset)
  local bundle = assert(ue.AssetBundle.LoadFromFile(path,0,offset),"ShopPic atlas load failed")
  local resource = "assets/fairygui/ui/shoppic_atlas0_1.png"
  local success,texture = pcall(function()
    return bundle:LoadAsset(resource,typeof(ue.Texture2D))
  end)
  if not success or not texture then
    local first = tostring(texture)
    success,texture = pcall(function()
      return bundle:LoadAllAssets(typeof(ue.Texture2D))[0]
    end)
    if not success or not texture then
      local second = tostring(texture)
      success,texture = pcall(function() return bundle:LoadAsset(resource) end)
      if not success or not texture then
        bundle:Unload(false)
        error(first.." / "..second.." / "..tostring(texture))
      end
    end
  end
  bundle:Unload(false)
  assert(texture.width==2048 and texture.height==2048, tostring(texture).." "..tostring(texture.width))
  return CS.FairyGUI.NTexture(texture)
end

local function show(loader, sprite)
  if not atlas then atlas = loadAtlas() end
  local x,y,w,h,rotated = table.unpack(sprite)
  local ue = CS.UnityEngine
  local region = ue.Rect(x,y,w,h)
  local ok, texture = pcall(function()
    return CS.FairyGUI.NTexture(atlas,region,rotated,ue.Vector2(1028,560),ue.Vector2(0,0))
  end)
  if not ok then texture = CS.FairyGUI.NTexture(atlas,region,rotated) end
  loader.texture = texture
  loader.image:SetSkipFairyBatching()
end

function MarketView.prepare(trace, shared)
  if shared then
    local ok, err = pcall(MarketView.install, shared, trace)
    if not ok and trace then trace("market-install-error " .. tostring(err)) end
  end
  if not UIMgr or not UIMgr.LoadPackages then return end
  local window = require("ShopWindow")
  if installed == window then return end
  UIMgr:LoadPackages({"PassportPic"})
  local original = window.LoadTexture
  window.LoadTexture = function(loader, resource)
    local sprite = sprites[resource]
    if sprite and loader then
      local ok, reason = pcall(show,loader,sprite)
      if not ok then trace("market-display-error "..tostring(reason)) end
      return
    end
    original(loader,resource)
    if loader and resource:match("^PassportPic:PassportBanner_") then
      loader.autoSize = false
      loader:SetSize(1028,560)
      loader.fill = CS.FairyGUI.FillType.ScaleFree
    end
  end
  installed = window
end

return MarketView
