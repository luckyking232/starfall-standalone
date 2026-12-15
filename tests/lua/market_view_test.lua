-- Use the real file and D415 window. Substitute Unity's texture handles only.
local reference, apk, offset = table.unpack(arg)
package.path="runtime/?.lua;"..reference.."/?.lua;"..package.path
package.loaded.Shop_ShopWindowByName=true
local view = require("StandaloneMarketView")
local shop = require("ShopWindow")
local loads, releases = 0, 0
local ue = {Application={dataPath=apk},AssetBundle={},Texture2D={}}
local gui = {FillType={ScaleFree=4}}
CS = {UnityEngine=ue,FairyGUI=gui}
function typeof(x) return x end
function ue.AssetBundle.LoadFromFile(path, crc, at)
  assert(path==apk and crc==0 and at==tonumber(offset))
  loads=loads+1
  return {
    LoadAsset=function(_,name,kind)
      assert(kind==ue.Texture2D and name=="assets/fairygui/ui/shoppic_atlas0_1.png")
      return {width=2048,height=2048}
    end,
    Unload=function(_, destroy) assert(not destroy); releases=releases+1 end,
  }
end
function ue.Rect(...) return {...} end
function ue.Vector2(...) return {...} end
function gui.NTexture(root, region, rotated) return {root=root,region=region,rotated=rotated} end
UIMgr = {LoadPackages=function(_,list) assert(list[1]=="PassportPic") end}
UIUtil = {GetResUrl=function(res) return "local/"..res end}
view.prepare(error)
view.prepare(error)
local function load(key, x, y, w, h, rotated)
  local loader={image={SetSkipFairyBatching=function() end}}
  shop.LoadTexture(loader,"ShopPic:"..key)
  local image=loader.texture
  assert(image.rotated==rotated and image.root.root.width==2048)
  for i,v in ipairs({x,y,w,h}) do assert(image.region[i]==v) end
end
load("ShopPicMonth_1000",0,1124,1028,560,false)
load("ShopPicFirst_1000",1030,0,560,1028,true)
load("ShopPicOneYuan_1000",0,562,1028,560,false)
assert(loads==1 and releases==1)
local loader={SetSize=function(_,w,h) assert(w==1028 and h==560) end}
shop.LoadTexture(loader,"PassportPic:PassportBanner_1028")
assert(loader.url=="local/PassportPic:PassportBanner_1028" and loader.fill==4)
print("ATLAS_OK")
