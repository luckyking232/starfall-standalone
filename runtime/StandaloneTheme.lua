-- Standalone screens use the game's persistent FairyGUI packages. Loaders
-- reference atlas entries directly so the package owns their texture lifetime.
local UI = {
  ink=0x171718, surface=0x252426, line=0x65605A, ivory=0xFBF9F3,
  muted=0xC5C2BF, gold=0xF2CB87, accent=0xE7F954, danger=0xFF9D87,
}

function UI.color(hex, opacity)
  return CS.UnityEngine.Color((hex // 65536) / 255, (hex // 256 % 256) / 255, (hex % 256) / 255, opacity or 1)
end

function UI.place(parent, item, x, y, w, h)
  item:SetSize(w, h)
  item:SetXY(x, y)
  parent:AddChild(item)
  return item
end

function UI.container(parent, name, x, y, w, h)
  local item = CS.FairyGUI.GComponent()
  item.name, item.opaque = name, true
  return UI.place(parent, item, x, y, w, h)
end

function UI.block(parent, x, y, w, h, shade, opacity)
  local gui = CS.FairyGUI
  local item = gui.UIObjectFactory.NewObject(gui.ObjectType.Graph)
  local tint = UI.color(shade, opacity)
  item.touchable = false
  item:DrawRect(w, h, 0, tint, tint)
  return UI.place(parent, item, x, y, w, h)
end

-- The account menu also opens during early login. A missing atlas or loader
-- must never hide a hit target or leave an opaque layer blocking the login.
function UI.art(parent, key, x, y, w, h, alpha, packageId)
  local gui = CS.FairyGUI
  if not gui.FillType then return end
  local url = "ui://" .. (packageId or "tey9g4p9") .. key
  local loader
  local ok = pcall(function()
    local package = gui.UIPackage
    if package and package.GetItemByURL and not package.GetItemByURL(url) then return end
    loader = gui.UIObjectFactory.NewObject(gui.ObjectType.Loader)
    loader.touchable, loader.fill = false, gui.FillType.ScaleFree
    loader.alpha = alpha or 1
    loader:SetSize(w,h)
    loader:SetXY(x,y)
    loader.url = url
    parent:AddChild(loader)
  end)
  if ok then return loader end
  if loader then pcall(function() loader:Dispose() end) end
end

function UI.backdrop(parent,w,h,scene)
  local k = math.max(w/1668, h/1004)
  UI.art(parent,scene,(w-1668*k)/2,(h-1004*k)/2,1668*k,1004*k,1,"rdayg2mz")
  UI.block(parent,0,0,w,h,0x070608,.42)
end

function UI.panel(parent,w,h,alpha)
  UI.block(parent,0,0,w,h,UI.ink,alpha or .95)
  UI.art(parent,"v3tgrmdd",0,0,w,h,alpha or 1)
end

function UI.heading(parent,x,y,w)
  UI.art(parent,"s9wgnrmfq",x,y,w or 258,48)
end

function UI.row(parent,w,h,selected)
  UI.block(parent,0,0,w,h,selected and 0x514934 or 0x0D0D0E,.60)
  UI.art(parent,selected and "xzk6nrmi9" or "xzk6nrmie",0,0,w,h,selected and .81 or .58)
  if selected then UI.block(parent,0,0,3,h,UI.accent) end
end

function UI.text(parent, value, x, y, w, h, size, shade, align, editable)
  local gui = CS.FairyGUI
  local kind = editable and gui.ObjectType.InputText or gui.ObjectType.Text
  local item = gui.UIObjectFactory.NewObject(kind)
  item.autoSize = gui.AutoSizeType.None
  item.align = gui.AlignType[align or "Left"]
  item.verticalAlign = gui.VertAlignType.Middle
  local format = item.textFormat
  format.font = size >= 27 and "思源宋体SC-Heavy" or "SOURCEHANSANSSC-NORMAL-2"
  format.size = size
  item.textFormat = format
  item.color = UI.color(shade)
  item.touchable = editable == true
  if editable then
    item.name, item.maxLength = "label-input", 12
    item.inputTextField.textField.singleLine = true
  else
    item.singleLine = true
    if gui.AutoSizeType.Shrink then item.autoSize = gui.AutoSizeType.Shrink end
  end
  item.text = tostring(value)
  return UI.place(parent, item, x, y, w, h)
end

function UI.key(parent,w,h,style)
  local primary = style=="primary"
  local id = primary and (w>=200 and "ket6rm4b" or "ket6rm4e")
    or style=="destructive" and "v3tgrmdl" or "v3tgrmds"
  if not UI.art(parent,id,0,0,w,h) then
    UI.block(parent,0,0,w,h,primary and UI.accent or UI.surface)
  end
  if not primary then UI.block(parent,0,h-1,w,1,style=="danger" and UI.danger or UI.line,.58) end
end

function UI.button(parent, name, title, x, y, w, h, click, style)
  local item = UI.container(parent, name, x, y, w, h)
  local shade = style=="primary" and UI.ink or style=="danger" and UI.danger or UI.ivory
  if title=="×" then
    UI.text(item,title,0,-3,w,h,40,UI.ivory,"Center")
  else
    UI.key(item,w,h,style)
    UI.text(item,title,5,-1,w-10,h,h>=54 and 23 or 19,shade,"Center")
  end
  item.onClick:Set(function() click(name) end)
  return item
end

return UI
