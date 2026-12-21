local Menu = {}
local messages = {
  INVALID_SLOT_NAME = "请输入 1 至 12 个字符",
  ACTIVE_SLOT = "请先退出当前存档",
  RECOVER_FIRST = "请先进入游戏恢复备份",
  REVISION_CONFLICT = "进度已变化，请重新选择",
  SLOT_CHANGED = "存档已变化，请重新选择",
  STORAGE_NEWER_VERSION = "存档版本较高，请更新应用",
  STORAGE_INVALID_PROFILE = "存档和备份不可用，已保留原件",
  STORAGE_MIGRATION_FAILED = "升级失败，已保留原件",
  PROFILE_UNINITIALIZED = "存档已不存在",
  STORAGE_ERROR = "读写失败，请检查可用空间",
  IMPORT_FAILED = "未能获取存档，请重新授权",
  IMPORT_TIMEOUT = "授权超时，请重试",
  IMPORT_INVALID = "数据缺失或版本不兼容，未导入",
  IMPORT_ACTOR = "角色信息不完整，未导入",
  IMPORT_CARDS = "成员或衣装与本地配置不兼容",
  IMPORT_ITEMS = "背包数据异常，未导入",
  IMPORT_BADGES = "徽章数据异常，未导入",
  IMPORT_TEAMS = "队伍数据异常，未导入",
  IMPORT_SEALS = "刻印数据异常，未导入",
  IMPORT_STORY = "事迹数据异常，未导入",
  IMPORT_MAINLINE = "主线关卡与本地配置不兼容",
  IMPORT_PROFILE = "角色已读取，未通过存档校验",
  FILE_INVALID = "文件损坏或不是单机存档",
  FILE_LARGE = "文件超过 16 MiB 限制",
  FILE_DENIED = "目录拒绝访问，请改选 Documents",
  FILE_ERROR = "无法读写文件，请重试",
  FILE_TIMEOUT = "文件操作超时，请重试",
}

function Menu.new(slots, view, trace)
  local menu = {slots = slots}
  local state, serial = nil, 0
  local pageSize = 3
  local onChoose

  local function protect(fn)
    return function(...)
      local ok, err = xpcall(fn, debug.traceback, ...)
      if not ok then
        -- A failed widget constructor can leave an opaque, buttonless modal.
        -- Invalidate its callbacks and let the player reopen the chooser.
        pcall(menu.close, menu)
        trace("slot-menu-error " .. tostring(err))
        FloatTipsUtil.ShowWarnTips("存档界面异常，请重试")
      end
    end
  end

  function menu:close()
    if slots.documents then slots.documents.cancel() end
    if slots.importer then slots.importer.cancel() end
    state, serial = nil, serial + 1
    view.close()
  end

  local action
  local function render()
    serial = serial + 1
    local current = serial
    view.render(state, protect(function(name, value)
      if state and serial == current then action(name, value) end
    end))
  end

  local function refresh(selected, deleted, reason)
    local rows, failure, highest = slots:list()
    if slots.testProfile and highest == 0 and not failure and not deleted and not reason then
      local initial, why = slots:create("全流程满配", true)
      if initial then rows = {initial} else reason = why end
    end
    local items, index, last = {}, 1, -1
    local binCount = 0
    for _, row in ipairs(rows or {}) do
      if row.deleted then binCount = binCount + 1 end
      if (row.deleted == true) == deleted then
        items[#items + 1] = row
        if row.id == selected then index = #items end
        local stamp = math.type(row.lastPlayed) == "integer" and row.lastPlayed or 0
        if not selected and not row.error and stamp > last then
          index, last = #items, stamp
        end
      end
    end
    state = {canImport = slots.importer ~= nil, files = slots.documents ~= nil, preset = slots.testProfile ~= nil, items = items, row = items[index], active = slots.active, bin = deleted,
      failure = failure, binCount = binCount, pageSize = pageSize, page = (index - 1) // pageSize + 1,
      pages = math.max(1, (#items + pageSize - 1) // pageSize),
      error = messages[reason or failure] or ((reason or failure) and "操作失败，请重试")}
    render()
  end

  function menu:show(reason)
    protect(function()
      refresh(slots.active, false, reason)
      trace("slots-visible " .. #state.items .. " " .. (state.failure or "ok"))
    end)()
  end

  function menu:bind(choose)
    onChoose = choose
    view.bindHome(function()
      if slots.active then protect(function() self:show() end)() end
    end, trace, slots)
  end

  local function launch(id)
    if id then
      local valid, reason = slots:check(id)
      if not valid then return refresh(id, false, reason) end
    end
    menu:close()
    onChoose(id)
  end

  action = function(name, value)
    local row = state.row
    state.error, state.fileSaved = nil, nil
    if name == "close" then
      menu:close()
    elseif name == "retry" then
      refresh(nil, state.bin)
    elseif name == "bin" then
      refresh(nil, not state.bin)
    elseif name == "prev" or name == "next" then
      local p = state.page + (name == "next" and 1 or -1)
      if p < 1 or p > state.pages then return end
      state.page = p
      state.row = state.items[(p - 1) * pageSize + 1]
      render()
    elseif name == "select" then
      state.row = value
      render()
    elseif name == "play" then
      if row.error then return refresh(row.id, false, row.error) end
      if row.id == slots.active then return menu:close() end
      if not slots.active then return launch(row.id) end
      state.dialog = "switch"
      render()
    elseif (name == "file-import" or name == "file-export") and slots.documents and not state.bin and not state.failure then
      local outgoing, reason
      if name == "file-export" then
        outgoing, reason = slots:exportFile(row)
        if not outgoing then return refresh(row and row.id,false,reason) end
      end
      state.dialog = "file-wait"
      render()
      local waiting = state
      slots.documents.start(outgoing, row and row.id or 0, protect(function(status, bytes)
        if state ~= waiting or state.dialog ~= "file-wait" then return end
        if status == "loaded" then
          local preview, failure = slots:previewFile(bytes)
          if not preview then return refresh(row and row.id,false,failure) end
          state.document, state.preview, state.dialog = bytes, preview, "file-load"
        elseif status == "saved" or status == "cancel" then
          state.dialog, state.fileSaved = nil, status == "saved"
        else
          return refresh(row and row.id,false,status)
        end
        render()
      end))
    elseif name == "import" and slots.importer and not state.bin and not state.failure then
      state.dialog = "waiting"
      render()
      local waiting=state
      slots.importer.start(function(profile, reason)
        if state~=waiting or state.dialog~="waiting" then return end
        if not profile then return refresh(row and row.id, false, reason) end
        state.preview=profile
        state.dialog="import"
        render()
      end)
    elseif name == "cancel" then
      if slots.documents then slots.documents.cancel() end
      state.document=nil
      if slots.importer then slots.importer.cancel() end
      state.preview=nil
      state.dialog = nil
      render()
    elseif name == "confirm" then
      local op = state.dialog
      if op == "switch" then return launch(row.id) end
      if op == "logout" then return launch(nil) end
      if op == "quit" then
        menu:close()
        return CS.UnityEngine.Application.Quit()
      end
      local result, reason
      if op=="file-load" and state.document then
        result,reason=slots:importFile(state.document,state.preview.slotName)
      elseif op=="import" and state.preview then
        local profile=state.preview
        result,reason=slots:create("导入档 "..(#state.items+1),function() return profile end)
      elseif op == "create" then
        result, reason = slots:create(value ~= "" and value or nil)
      elseif op == "preset" then
        result, reason = slots:create("全流程满配", true)
      elseif op == "rename" then
        result, reason = slots:rename(row, value)
      elseif op == "delete" then
        result, reason = slots:trash(row)
      elseif op == "restore" then
        result, reason = slots:restore(row)
      elseif op == "purge" then
        result, reason = slots:purge(row)
      end
      if not result then return refresh(row and row.id, state.bin, reason) end
      trace("slot-" .. op .. " " .. tostring(type(result) == "table" and result.id or row.id))
      local focus = type(result) == "table" and result.id or (op == "restore" and row.id or nil)
      refresh(focus, op == "purge")
    else
      state.dialog = name
      render()
    end
  end
  return menu
end

return Menu
