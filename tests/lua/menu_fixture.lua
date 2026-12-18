-- Lightweight host substitutes for FairyGUI view objects only. All menu,
-- persistence, callbacks and the original login consumers run unmodified.
return function(directory)
  local function newObject(kind)
    local node = {kind = kind, textFormat = {}, children = {}, onClick = {}, onSubmit = {},
      inputTextField = {textField = {}}, width = 1334, height = 750}
    function node.onClick:Set(handler) self.handler = handler end
    function node.onSubmit:Set(handler) self.handler = handler end
    function node:SetXY(x, y) self.x, self.y = x, y end
    function node:SetSize(w, h) self.width, self.height = w, h end
    function node:SetScale(x, y) self.scaleX, self.scaleY = x, y end
    function node:DrawRect() end
    function node:AddChild(child)
      table.insert(self.children, child)
      child.parent = self
      return child
    end
    function node:GetChild(name)
      for _, child in ipairs(self.children) do
        if child.name == name then return child end
      end
    end
    function node:RemoveFromParent()
      if not self.parent then return end
      for i, child in ipairs(self.parent.children) do
        if child == self then table.remove(self.parent.children, i); break end
      end
      self.parent = nil
    end
    function node:Dispose() self:RemoveFromParent(); self.disposed = true end
    return node
  end
  local root, home = newObject("root"), newObject("home")
  local ui = {quit = false}
  local enums = setmetatable({}, {__index = function(_, name) return name end})
  CS.FairyGUI = {GRoot = {inst = root}, GComponent = function() return newObject("component") end,
    UIObjectFactory = {NewObject = newObject}, ObjectType = enums, AlignType = enums,
    VertAlignType = {Middle = "Middle"}, AutoSizeType = enums}
  CS.UnityEngine.Color = function(...) return {...} end
  CS.UnityEngine.Application.Quit = function() ui.quit = true end
  -- The target IL2CPP build can create directories but listing them through
  -- System.IO is unavailable. Do not model an API the device cannot use.
  CS.System.IO.Directory.GetDirectories = nil
  -- Load the original account settings controller with the generated
  -- FairyGUI component dependency stubbed in the host environment.
  package.preload.ActorInfo_ActorInfoWindowByName = function() return {} end
  package.preload.Home_HomeWindowByName = function()
    GetHome_HomeWindowUis = function(parent)
      local adventure = newObject("button")
      adventure:AddChild(newObject("label")).name = "PlotNameTxt"
      return {root = parent, Main = {MiddleZone = {AdventureBtn = adventure}}}
    end
    return true
  end
  local settings = {}
  -- Stand in for the native row renderer only. The real controller and
  -- both the account and workshop wrappers are loaded by bindHome.
  local function draw(button,row)
    button.text,button.title,button.tips = row.btnTxt,row.name,row.tips
    button.onClick:Set(row.clickFunc)
  end
  function ui.attach()
    home = newObject("home")
    local win = require("ActorInfoWindow")
    if not settings.center then win.UpdateSetTips=draw end
    ui.controls = GetHome_HomeWindowUis(home)
    assert(not home:GetChild("manage-saves") and not home:GetChild("open-books"))
    for i,name in ipairs({"center","manage-saves","open-books","game-option"}) do
      local button = newObject("setting")
      local row = {iconName=i==4 and "Game_1" or "Account_"..i,name=name,btnTxt=name}
      win.UpdateSetTips(button,row)
      assert(row.name==name, "recycled row modified")
      if i==2 then
        assert(button.title=="存档管理" and button.text=="存档管理" and button.tips:find("当前存档"))
      elseif i==1 or i==4 then assert(button.text==name) end
      settings[name]=button
    end
  end
  local function search(node, name)
    if node.disposed then return end
    if node.name == name then return node end
    for _, child in ipairs(node.children) do
      local found = search(child, name)
      if found then return found end
    end
  end
  function ui.get(name) return search(root, name) or search(home, name) or settings[name] end
  function ui.click(name)
    local button = assert(ui.get(name), "missing control: " .. name)
    assert(button.onClick.handler, "no click for " .. name)()
  end
  function ui.choose()
    assert(ui.get("save-manager"), "no slot selection before login")
    ui.click("play")
  end
  function ui.create(name)
    ui.click("create")
    ui.get("label-input").text = name
    ui.click("confirm")
  end
  return ui
end
