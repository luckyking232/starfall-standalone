-- Unity bridge to the one fixed importer packaged in the signed APK.
-- No path, class name or code can be supplied by the network, a save or an intent.
local panels = {}
return function(trace, documents)
  local key = documents and "documents" or "import"
  local panel = panels[key]
  local engine = CS.UnityEngine
  local J = engine.AndroidJNI
  local stage = "unity"
  local frame, player, input, close
  local function required(ref)
    if ref == nil or ref == CS.System.IntPtr.Zero then error("missing Android binding") end
    return ref
  end
  local function args(...)
    local n = select("#", ...)
    local a = CS.System.Array.CreateInstance(typeof(engine.jvalue), n)
    for i=1,n do
      local item = select(i,...)
      local v = engine.jvalue()
      if type(item) == "number" then v.i=item else v.l=required(item) end
      a[i-1]=v
    end
    return a
  end
  local function method(obj, name, sig)
    return required(J.GetMethodID(required(J.GetObjectClass(obj)),name,sig))
  end
  local function get(obj, name, sig, ...)
    return required(J.CallObjectMethod(obj,method(obj,name,sig),args(...)))
  end
  local function start()
    assert(J.PushLocalFrame(64)==0)
    frame=true
    player=engine.AndroidJavaClass("com.unity3d.player.UnityPlayer")
    local cls=required(player:GetRawClass())
    local field=required(J.GetStaticFieldID(cls,"currentActivity","Landroid/app/Activity;"))
    local activity=required(J.GetStaticObjectField(cls,field))
    if not panel then
      stage="asset"
      local assets=get(activity,"getAssets","()Landroid/content/res/AssetManager;")
      input=get(assets,"open","(Ljava/lang/String;)Ljava/io/InputStream;",J.NewStringUTF("standalone/"..key..".dex"))
      close=method(input,"close","()V")
      local size=J.CallIntMethod(input,method(input,"available","()I"),args())
      assert(size>0 and size<2097152)
      stage="buffer"
      local bufferClass=required(J.FindClass("java/nio/ByteBuffer"))
      local allocate=required(J.GetStaticMethodID(bufferClass,"allocate","(I)Ljava/nio/ByteBuffer;"))
      local buffer=required(J.CallStaticObjectMethod(bufferClass,allocate,args(size)))
      local bytes=get(buffer,"array","()[B")
      local reader=required(J.FindClass("java/io/DataInputStream"))
      local init=required(J.GetMethodID(reader,"<init>","(Ljava/io/InputStream;)V"))
      local stream=required(J.NewObject(reader,init,args(input)))
      J.CallVoidMethod(stream,method(stream,"readFully","([B)V"),args(bytes))
      J.CallVoidMethod(input,close,args())
      input=nil
      stage="module"
      local parent=get(activity,"getClassLoader","()Ljava/lang/ClassLoader;")
      local loader=required(J.FindClass("dalvik/system/InMemoryDexClassLoader"))
      local create=required(J.GetMethodID(loader,"<init>","(Ljava/nio/ByteBuffer;Ljava/lang/ClassLoader;)V"))
      local app=required(J.NewObject(loader,create,args(buffer,parent)))
      local view=get(app,"loadClass","(Ljava/lang/String;)Ljava/lang/Class;",
        J.NewStringUTF(documents and "dev.fallstar.storage.SaveDocuments" or "cn.starfall.gacha.local.ImportPanel"))
      panel=required(J.NewGlobalRef(view))
      panels[key]=panel
    end
    stage="open"
    local open=required(J.GetStaticMethodID(panel,"open","(Landroid/app/Activity;)V"))
    J.CallStaticVoidMethod(panel,open,args(activity))
  end
  local ok,failure=pcall(start)
  if not ok then
    pcall(function() J.ExceptionClear() end)
    if input and close then pcall(function() J.CallVoidMethod(input,close,args()) end) end
  end
  if player then player:Dispose() end
  if frame then J.PopLocalFrame(CS.System.IntPtr.Zero) end
  if not ok then
    trace("import-ui-error "..stage.." "..tostring(failure):sub(1,140))
    error("Android import window unavailable")
  end
end
