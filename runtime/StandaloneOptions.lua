-- Use the original account, game, battle and audio panels. The local profile's
-- settings string remains the source of player-bound prefs on every login.
local Options={}
local codec,log
local limits={
  UI_HIGH_FPS_ENABLE=1, ANNOUNCEMENT_ALWAYS_ENABLE=1, SHOW_SPINE_LIGHT=1,
  HOME_ROLE_TEXT_ENABLE=1, WEATHER_SHOW_TYPE=3, BATTLE_BUFF_ENABLE=1,
  BATTLE_BLOOD_ENABLE=1, NORMAL_HURT_NUMBER=1, BATTLE_BURST_CARD_SHOW=1,
  BATTLE_BURST_ANIM_SHOW=1, SFX_ENABLE=1, MUSIC_ENABLE=1, VOICE_ENABLE=1,
  SFX_VOLUME=100, MUSIC_VOLUME=100, VOICE_VOLUME=100,
}
local function positions(s)
  if s=="" then return true end
  if type(s)~="string" or #s>200 then return false end
  local count=0
  for v in (s.."|"):gmatch("([^|]*)|") do
    count=count+1
    if v~="" then
      local x,y,z=v:match("^(%-?%d+):(%-?%d+):(%d+%.?%d*)$")
      if not x or not tonumber(z) or tonumber(z)<.5 or tonumber(z)>1.5
          or math.abs(tonumber(x))>100000 or math.abs(tonumber(y))>100000 then return false end
    end
  end
  return count==5
end

local function allowed(k,v)
  if limits[k] then
    local n=tonumber(v)
    return n and n%1==0 and n>=0 and n<=limits[k]
  end
  if k=="HOME_LOOK_ROLE" then return positions(v) end
  return type(v)=="number" or type(v)=="string" or type(v)=="boolean"
end

function Options.valid(p)
  -- No new record. A legacy preference must never disable the entire save.
  return p.settings==nil or type(p.settings)=="string"
end

function Options.bind(replies,p,write,json,shared)
  codec,log=json,shared.trace
  local save=replies.SaveSettingsReq
  if not save then return end
  replies.SaveSettingsReq=function(q,ctx)
    if type(q.settings)~="string" or #q.settings>65536 then return nil,"INVALID_SETTINGS" end
    local ok,values=pcall(json.decode,q.settings)
    if not ok or not json.isObject(values) then return nil,"INVALID_SETTINGS" end
    for k,v in pairs(values) do if not allowed(k,v) then return nil,"INVALID_SETTINGS" end end
    return save(q,ctx)
  end
end

local function hint(message)
  FloatTipsUtil.ShowWarnTips(message)
end

local function installPrefs(settings)
  settings.ChangeAccount=function() hint("切换存档请使用主页左上方的「管理」") end
  settings.AccountCenter=function() hint("单机账号仅保存在本机，没有在线账号中心") end
  settings.CloseAccount=function() hint("单机版未绑定平台账号，存档可在主页管理") end
  settings.CustomService=function() hint("单机版无法提交在线反馈，未发送任何内容") end
  if not settings.ParseSetting or not settings.UpdateSetting then return end
  local original=settings.ParseSetting
  settings.ParseSetting=function(raw)
    if not PlayerPrefsUtil or not PLAYER_PREF_DEFAULT_VALUE then return original(raw) end
    -- All slots may have uin=10001. Reset just the player-bound controls
    -- before the original parser restores this slot. Device-wide display
    -- adaptation and language are deliberately left to Unity.
    local defaults={}
    for k in pairs(limits) do defaults[k]=PLAYER_PREF_DEFAULT_VALUE[k] end
    defaults.HOME_LOOK_ROLE=""
    settings.savedSetting=defaults
    for k,v in pairs(defaults) do PlayerPrefsUtil.SetString(k,v) end
    settings.savedSetting={}
    local ok,values=pcall(codec.decode,raw)
    if not ok or not codec.isObject(values) then return original("{}") end
    for k,v in pairs(values) do if not allowed(k,v) then values[k]=nil end end
    return original(codec.encode(values))
  end
end

local function complete(path)
  local f=io.open(path,"rb")
  if not f then return false end
  local ok=f:read(8)=="\137PNG\r\n\26\n" and f:seek("end",-8) and f:read(8)=="IEND\174\066\096\130"
  f:close()
  return ok
end

-- HomeWindow.UpdateBackground creates a separate weather camera. The
-- FairyGUI camera alone contains the actor and a transparent background.
local function backdrop(engine)
  local path=HomeData.GetWeatherBackground()
  local stem=path:match("([^/]+)%.prefab$")
  local function camera(obj)
    if obj then return obj:GetComponentInChildren(typeof(Camera),true) end
  end
  local active=camera(GameObject.Find(stem.."(Clone)")) or camera(GameObject.Find(stem))
  if active then return active,nil,"home" end
  -- Some resource loaders rename instantiated prefabs. A camera with
  -- AutoAdaptScreen is the one configured by HomeWindow.UpdateBackground.
  local ok,existing=pcall(function()
    local list=engine.Camera.allCameras
    for i=0,list.Length-1 do
      local cam=list[i]
      if cam~=UICamera and cam:GetComponent(typeof(CS.AutoAdaptScreen)) then return cam end
    end
  end)
  if ok and existing then return existing,nil,"adapted" end
  -- If enumeration was stripped, instantiate only the selected local
  -- weather prefab, render synchronously and release it in this same tick.
  local obj=ResourceManager.Instantiate(path)
  local found,cam=pcall(camera,obj)
  if found and cam then return cam,obj,"temporary" end
  if obj then ResourceManager.DestroyGameObject(obj,false) end
  error("home weather camera unavailable")
end

-- Render the stage over the weather texture without clearing its color.
-- Restore both camera properties before PNG encoding, even on render error.
local function cameraPhoto(engine,path)
  local scene,temp,method=backdrop(engine)
  local previous=engine.RenderTexture.active
  local oldTarget,oldFlags=UICamera.targetTexture,UICamera.clearFlags
  local texture,source
  local ok,err=pcall(function()
    source=assert(LuaUtil.GetCameraRenderTexture(scene),"no weather texture")
    local w,h=source.width,source.height
    assert(w>0 and h>0)
    if log then log("photo-layers "..method.." "..w.."x"..h) end
    local rendered,reason=pcall(function()
      UICamera.targetTexture=source
      UICamera.clearFlags=engine.CameraClearFlags.Depth
      UICamera:Render()
    end)
    UICamera.targetTexture=oldTarget
    UICamera.clearFlags=oldFlags
    if not rendered then error(reason) end
    engine.RenderTexture.active=source
    texture=engine.Texture2D(w,h,engine.TextureFormat.RGB24,false)
    texture:ReadPixels(engine.Rect(0,0,w,h),0,0)
    texture:Apply()
    local bytes=engine.ImageConversion.EncodeToPNG(texture)
    if type(bytes)=="string" then
      local f=assert(io.open(path,"wb"))
      f:write(bytes)
      f:close()
    else
      CS.System.IO.File.WriteAllBytes(path,bytes)
    end
  end)
  pcall(function() engine.RenderTexture.active=previous end)
  if texture then pcall(function() engine.Object.Destroy(texture) end) end
  if source then LuaUtil.ReleaseTexture(source) end
  if temp then ResourceManager.DestroyGameObject(temp,false) end
  if not ok and log then log("photo-render-error "..tostring(err)) end
  return ok and complete(path)
end

local function capture(engine,done)
  local dir=engine.Application.persistentDataPath.."/"
  local prefix="StarfallStandalone/portrait-"..os.date("%Y%m%d-%H%M%S")
  local name=prefix..".png"
  local i=0
  while true do
    local existing=io.open(dir..name,"rb")
    if not existing then break end
    existing:close()
    i=i+1
    name=prefix.."-"..i..".png"
  end
  local path=dir..name
  local function fallback()
    local ok,saved=pcall(cameraPhoto,engine,path)
    if not ok and log then log("photo-camera-error "..tostring(saved)) end
    done(ok and saved and name)
  end
  -- Android resolves relative screenshot names below persistentDataPath.
  local ok,err=pcall(function() engine.ScreenCapture.CaptureScreenshot(name) end)
  if not ok then
    if log then log("photo-capture-fallback "..tostring(err)) end
    return fallback()
  end
  local function check(left)
    if complete(path) then return done(name) end
    if left==0 then return fallback() end
    LeanTween.delayedCall(.2,function() check(left-1) end)
  end
  check(15)
end

local function attach(parent,main)
  if not main or not main.c1Ctr or parent:GetChild("standalone-photo") then return end
  local ctr=main.c1Ctr
  local gui,engine=CS.FairyGUI,CS.UnityEngine
  local frame=gui.GComponent()
  frame.name,frame.opaque="standalone-photo",true
  frame:SetSize(250,54)
  frame:SetXY((parent.width-250)/2,20)
  local bg=gui.UIObjectFactory.NewObject(gui.ObjectType.Graph)
  local dark,gold=engine.Color(.06,.11,.17,.93),engine.Color(.94,.82,.58,1)
  bg:DrawRect(250,54,1,gold,dark)
  bg.touchable=false
  frame:AddChild(bg)
  local label=gui.UIObjectFactory.NewObject(gui.ObjectType.Text)
  label.autoSize=gui.AutoSizeType.None
  label:SetSize(250,54)
  label.align,label.verticalAlign=gui.AlignType.Center,gui.VertAlignType.Middle
  local format=label.textFormat
  format.font,format.size="SOURCEHANSANSSC-NORMAL-2",22
  label.textFormat,label.color,label.touchable=format,gold,false
  label.text="单机摆拍 · 保存照片"
  frame:AddChild(label)
  local busy=false
  local hidden={}
  local function update()
    frame.visible=not busy and ctr.selectedIndex==1
    local saves=parent:GetChild("manage-saves")
    if saves then saves.visible=ctr.selectedIndex==0 end
    -- Position mode only toggles Position and PositionMask in D415.
    -- Suppress the other home groups without reviving locked entrances.
    if ctr.selectedIndex==0 then
      for item,visible in pairs(hidden) do item.visible=visible end
      hidden={}
    else
      for i=0,main.root.numChildren-1 do
        local item=main.root:GetChildAt(i)
        if item.name~="CardShow" and item.name~="Position" and item.name~="PositionMask" then
          if hidden[item]==nil then hidden[item]=item.visible end
          item.visible=false
        end
      end
    end
  end
  ctr.onChanged:Add(update)
  parent:AddChild(frame)
  update()
  frame.onClick:Set(function()
    if busy or ctr.selectedIndex~=1 then return end
    busy=true
    ctr.selectedIndex=2
    update()
    local mask=main.PositionMask and main.PositionMask.root
    local old=mask and mask.touchable
    if mask then mask.touchable=false end
    local function finish(name)
      if not busy then return end
      busy=false
      if mask then mask.touchable=old end
      ctr.selectedIndex=1
      update()
      if name then hint("照片已保存 · "..name)
      else hint("本机未能保存照片，可点空白处全屏后使用系统截图") end
    end
    -- Let FairyGUI hide the editing controls before asking Unity to draw.
    LeanTween.delayedCall(.35,function()
      if not pcall(capture,engine,finish) then finish() end
    end)
  end)
end

local prefsHook,homeHook
function Options.install()
  if SettingUtil and prefsHook~=SettingUtil then
    installPrefs(SettingUtil)
    prefsHook=SettingUtil
  end
  local original=GetHome_HomeWindowUis
  if type(original)=="function" and original~=homeHook then
    homeHook=function(parent)
      local controls=original(parent)
      local ok,err=pcall(attach,parent,controls.Main)
      if not ok and log then log("photo-controls-error "..tostring(err)) end
      return controls
    end
    GetHome_HomeWindowUis=homeHook
  end
end

return Options
