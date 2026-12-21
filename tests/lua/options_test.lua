package.path="runtime/?.lua;"..package.path
local json=dofile("runtime/StandaloneJson.lua")
local Options=dofile("runtime/StandaloneOptions.lua")
local original=arg[2] and arg[2]~=""
local prefs,output={},{}
local path=arg[1]
local function event()
  return {Set=function(self,f) self.f=f end,Add=function(self,f) self.f=f end}
end
local function dummy()
  return {onClick=event(),textFormat={},SetSize=function() end,SetXY=function() end,
    AddChild=function(o,v) o[v.name or "child"]=v end,DrawRect=function() end,
    GetChild=function(o,key) return o[key] end}
end
local engine={PlayerPrefs={SetString=function(k,v) prefs[k]=tostring(v) end,
    SetInt=function(k,v) prefs[k]=v end,GetString=function(k,v) return prefs[k] or v end},
  Application={persistentDataPath=path},Color=function() return {} end,ScreenCapture={}}
local ctr={onChanged=event(),selectedIndex=0}
local parent=dummy()
parent.width=1500
parent["manage-saves"]={visible=true}
CS={UnityEngine=engine,FairyGUI={GComponent=dummy,UIObjectFactory={NewObject=dummy},ObjectType={},
  AutoSizeType={},AlignType={},VertAlignType={}}}
local children={}
for _,name in ipairs({"CardShow","Position","PositionMask","MiddleZone","PlayerInformation","AssetsTipsGroup","BottomArea","Sign","DayBtn"}) do
  children[#children+1]={name=name,visible=name~="DayBtn",touchable=true}
end
local root={numChildren=#children,GetChildAt=function(_,i) return children[i+1] end}
GetHome_HomeWindowUis=function() return {Main={c1Ctr=ctr,root=root,PositionMask={root=children[3]}}} end
UIMgr={ScreenAdaptRatioKey="adapt"}
Application=engine.Application
GetDefaultScreenAdaptRatio=function() return 0 end
GetDefaultPlatformFPSLevel=function() return 1 end
FormatUin=function(k) return "10001_"..k end
LoginData={openId="local"}
FloatTipsUtil={ShowWarnTips=function(v) output[#output+1]=v end}
LeanTween={delayedCall=function(_,fn) fn(); return {setIgnoreTimeScale=function() end} end}
Const={LowFPS=30,HighFPS=60}
Json=json
local p={settings="{}"}
local replies={SaveSettingsReq=function(q) p.settings=q.settings; return {} end}
local shared={}
Options.bind(replies,p,nil,json,shared)
assert(Options.valid(p,json))
assert(Options.valid({settings='{"WEATHER_SHOW_TYPE":9,"MUSIC_VOLUME":200,"legacy":"keep"}'},json))
local function reject(raw)
  local r,reason=replies.SaveSettingsReq({settings=raw})
  assert(not r and reason=="INVALID_SETTINGS",raw)
end
reject('{"SFX_VOLUME":101}')
reject('{"BATTLE_BUFF_ENABLE":-1}')
reject('{"WEATHER_SHOW_TYPE":5}')
reject('{"HOME_LOOK_ROLE":"1:9:nan||||"}')
assert(replies.SaveSettingsReq({settings='{"MUSIC_VOLUME":45,"SFX_ENABLE":1,"HOME_LOOK_ROLE":"-99:0:1.5||||"}'}))
ActorService={SaveSettingsReq=function(raw,op,v)
  assert(replies.SaveSettingsReq({settings=raw,opType=op,value=tostring(v)}))
end}
if original then
  PlayerPrefsUtil=dofile(arg[2].."/PlayerPrefsUtil.lua")
  SettingUtil=dofile(arg[2].."/SettingUtil.lua")
  SoundManager=setmetatable({},{__index=function(_,k)
    return function(_,v) output[k]=v end
  end})
else SettingUtil={} end
Options.install()
local fn=GetHome_HomeWindowUis
Options.install()
assert(GetHome_HomeWindowUis==fn)
SettingUtil.ChangeAccount()
SettingUtil.AccountCenter()
SettingUtil.CloseAccount()
SettingUtil.CustomService()
assert(#output==4)
if original then
  SettingUtil.ParseSetting('{"MUSIC_VOLUME":200,"VOICE_VOLUME":47,"legacy":"keep"}')
  assert(output.SetMusicVolume==100 and output.SetVoiceVolume==47 and SettingUtil.savedSetting.legacy=="keep")
  SettingUtil.ParseSetting(p.settings)
  assert(output.SetMusicVolume==45 and output.SetSfxEnable)
  PlayerPrefsUtil.SetInt("BATTLE_BUFF_ENABLE",0)
  PlayerPrefsUtil.SetInt("UI_HIGH_FPS_ENABLE",0)
  SettingUtil.UpdateFPS()
  assert(Application.targetFrameRate==30)
  SettingUtil.UpdateVoiceVolume(26,true)
  local saved=p.settings
  assert(json.decode(saved).VOICE_VOLUME==26 and output.SetVoiceVolume==26)
  SettingUtil.ParseSetting("{}")
  assert(output.SetMusicVolume==100 and output.SetVoiceVolume==100)
  assert(PlayerPrefsUtil.GetInt("BATTLE_BUFF_ENABLE")==1)
  assert(PlayerPrefsUtil.GetString("HOME_LOOK_ROLE")=="")
  SettingUtil.ParseSetting(saved)
  assert(output.SetVoiceVolume==26 and PlayerPrefsUtil.GetInt("BATTLE_BUFF_ENABLE")==0)
end
GetHome_HomeWindowUis(parent)
local button=assert(parent["standalone-photo"])
assert(not button.visible)
ctr.selectedIndex=1
ctr.onChanged.f()
assert(button.visible and not parent["manage-saves"].visible)
assert(not children[4].visible and not children[5].visible and not children[8].visible)
assert(children[1].visible and children[3].visible)
local file
engine.ScreenCapture.CaptureScreenshot=function(name)
  assert(ctr.selectedIndex==2 and not button.visible and not parent["manage-saves"].visible)
  assert(children[1].visible and not children[4].visible and not children[6].visible)
  file=path.."/"..name
  local f=assert(io.open(file,"wb"))
  f:write("\137PNG\r\n\26\n",string.rep("\0",50),"IEND\174\066\096\130")
  f:close()
end
button.onClick.f()
assert(file and output[#output]:find("已保存") and ctr.selectedIndex==1 and button.visible)
engine.ScreenCapture.CaptureScreenshot=nil
button.onClick.f()
assert(ctr.selectedIndex==1 and button.visible and not output[#output]:find("已保存"))
local renderTarget={width=1280,height=720}
local released,destroyed,composed=0,0,0
local scene={name="mainbg"}
HomeData={GetWeatherBackground=function() return "Assets/Art/Effects/Prefab/Mainbg_02_night.prefab" end}
typeof=function(t) return t end
Camera={}
GameObject={Find=function(name)
  if name=="Mainbg_02_night(Clone)" then
    return {GetComponentInChildren=function(_,t) assert(t==Camera); return scene end}
  end
end}
engine.CameraClearFlags={Depth=3}
UICamera={targetTexture="old-target",clearFlags=2,Render=function(self)
  assert(self.targetTexture==renderTarget and self.clearFlags==3)
  assert(renderTarget.base==scene and not children[4].visible and children[1].visible)
  composed=composed+1
end}
LuaUtil={GetCameraRenderTexture=function(cam) assert(cam==scene);renderTarget.base=cam;return renderTarget end,
  ReleaseTexture=function(rt) assert(rt==renderTarget);released=released+1 end}
engine.RenderTexture={active="prior"}
engine.Rect=function(x,y,w,h) return {w,h} end
engine.TextureFormat={RGB24=3}
engine.Texture2D=function()
  return {ReadPixels=function(_,rect) assert(engine.RenderTexture.active==renderTarget and rect[1]==1280) end,
    Apply=function() end}
end
engine.Object={Destroy=function() destroyed=destroyed+1 end}
engine.ImageConversion={EncodeToPNG=function()
  return "\137PNG\r\n\26\n"..string.rep("\0",50).."IEND\174\066\096\130"
end}
button.onClick.f()
assert(engine.RenderTexture.active=="prior" and released==1 and destroyed==1)
assert(composed==1 and UICamera.targetTexture=="old-target" and UICamera.clearFlags==2)
assert(output[#output]:find("已保存") and ctr.selectedIndex==1)
-- Simulate the client renaming its clone and stripping camera enumeration.
GameObject.Find=function() end
local temporary={GetComponentInChildren=function() return scene end}
local disposed=0
ResourceManager={Instantiate=function(path)
    assert(path=="Assets/Art/Effects/Prefab/Mainbg_02_night.prefab")
    return temporary
  end,DestroyGameObject=function(obj)
    assert(obj==temporary)
    disposed=disposed+1
  end}
engine.ImageConversion.EncodeToPNG=function() error("test failure") end
button.onClick.f()
assert(engine.RenderTexture.active=="prior" and released==2 and destroyed==2)
assert(disposed==1 and composed==2)
assert(not output[#output]:find("已保存") and ctr.selectedIndex==1 and button.visible)
UICamera.Render=function() error("render failed") end
button.onClick.f()
assert(released==3 and UICamera.targetTexture=="old-target" and UICamera.clearFlags==2)
assert(disposed==2 and engine.RenderTexture.active=="prior")
assert(not output[#output]:find("已保存") and ctr.selectedIndex==1 and children[3].touchable)
ResourceManager.Instantiate=function() return nil end
button.onClick.f()
assert(not output[#output]:find("已保存") and released==3 and ctr.selectedIndex==1)
ctr.selectedIndex=2
ctr.onChanged.f()
assert(not children[4].visible and not button.visible and children[1].visible)
ctr.selectedIndex=0
ctr.onChanged.f()
assert(not button.visible and parent["manage-saves"].visible)
assert(children[4].visible and children[5].visible and children[8].visible and not children[9].visible)
print("OPTIONS_OK")
