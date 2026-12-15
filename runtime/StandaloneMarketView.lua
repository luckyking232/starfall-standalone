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

function MarketView.prepare(trace)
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
