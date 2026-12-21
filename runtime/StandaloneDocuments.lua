-- The document provider owns all public paths. The game uses four fixed,
-- app-private names and accepts a result only for the current transaction.
local Documents = {}
local limit = 16 * 1024 * 1024

local function write(path, bytes)
  local f = io.open(path, "wb")
  if not f then return false end
  local ok = f:write(bytes)
  return f:close() and ok
end

function Documents.new(directory, show)
  local base = directory .. "save-file."
  local api, serial, watch = {}, 0
  function api.cancel()
    if watch then UpdateManager.RemoveUpdateHandler(watch); watch = nil end
    for _, name in ipairs({"request","input","output","result"}) do os.remove(base..name) end
  end
  api.cancel()
  function api.start(bytes, slot, done)
    api.cancel()
    if bytes and #bytes > limit then return done("FILE_LARGE") end
    local start, nextCheck = os.time(), 0
    serial = serial + 1
    local key = table.concat({start,serial,bytes and "write" or "read",slot},"-")
    if (bytes and not write(base.."output",bytes)) or not write(base.."request",key) then
      api.cancel()
      return done("FILE_ERROR")
    end
    watch = function()
      local now = os.time()
      if now < nextCheck then return end
      nextCheck = now+1
      local result = io.open(base.."result","rb")
      if not result then
        if now-start < 600 then return end
        api.cancel()
        return done("FILE_TIMEOUT")
      end
      local line = result:read(120)
      result:close()
      local status = "FILE_ERROR"
      local raw
      if line == key.." cancel" then status = "cancel"
      elseif line == key.." denied" then status = "FILE_DENIED"
      elseif line == key.." large" then status = "FILE_LARGE"
      elseif bytes and line == key.." saved" then status = "saved"
      elseif not bytes and line == key.." loaded" then
        local f = io.open(base.."input","rb")
        if f then
          raw = f:read(limit+1)
          f:close()
          status = raw and (#raw <= limit and "loaded" or "FILE_LARGE") or "FILE_INVALID"
        end
      end
      api.cancel()
      done(status,raw)
    end
    UpdateManager.AddUpdateHandler(watch)
    if not pcall(show) then api.cancel(); done("FILE_ERROR") end
  end
  return api
end

return Documents
