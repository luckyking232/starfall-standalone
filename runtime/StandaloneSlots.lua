-- Slot 1 keeps the original two files in place. Later IDs are directory
-- names, never derived from the display label or a user-supplied path.
local Slots = {}

local function validId(id)
  return math.type(id) == "integer" and id > 0
end

local function cleanName(name)
  if type(name) ~= "string" then return nil end
  name = name:match("^%s*(.-)%s*$")
  local length = utf8.len(name)
  if not length or length < 1 or length > 12 or name:find("[%c]") then return nil end
  return name
end

function Slots.new(factory)
  local slots = {}

  local function describe(id)
    local row, reason = factory(id):inspect()
    if not row then row = {error = reason} end
    row.id = id
    row.name = cleanName(row.name) or ("存档 %02d"):format(id)
    return row
  end

  function slots:list()
    -- Slots are allocated consecutively. Purge retires the number by keeping
    -- the marker. A failed creation reserves nothing until its main is visible.
    -- This only needs the same file API as loading a profile on the device.
    local rows, id = {}, 1
    while true do
      local row = describe(id)
      if row.error == "STORAGE_ERROR" or row.error == "STORAGE_BUSY" then
        return rows, row.error
      end
      if row.error == "PROFILE_UNINITIALIZED" and not row.deleted then return rows, nil, id - 1 end
      if row.error ~= "PROFILE_UNINITIALIZED" then rows[#rows + 1] = row end
      if id == math.maxinteger then return rows, nil, id end
      id = id + 1
    end
  end

  function slots:create(name)
    local rows, failure, max = self:list()
    if failure then return nil, failure end
    if max == math.maxinteger then return nil, "COUNTER_EXHAUSTED" end
    local id = max + 1
    local label = cleanName(name or ("存档 %02d"):format(id))
    if not label then return nil, "INVALID_SLOT_NAME" end
    local new, reason = factory(id):create(label)
    if not new then return nil, reason end
    return describe(id)
  end

  function slots:rename(row, name)
    if not validId(row.id) then return nil, "INVALID_SLOT" end
    local label = cleanName(name)
    if not label then return nil, "INVALID_SLOT_NAME" end
    local saved, failure = factory(row.id):rename(label, row.revision)
    if not saved then return nil, failure end
    return describe(row.id)
  end

  function slots:check(id)
    if not validId(id) then return nil, "INVALID_SLOT" end
    local store = factory(id)
    local row, reason = store:inspect()
    if not row then return nil, reason end
    if row.deleted then return nil, "SLOT_DELETED" end
    if row.error then return nil, row.error end
    return store
  end

  function slots:open(id)
    if self.active and self.active ~= id then return nil, "ACTIVE_SLOT" end
    local store, failure = self:check(id)
    if not store then return nil, failure end
    self.active = id
    return store
  end

  function slots:close()
    self.active = nil
  end

  for _, action in ipairs({"trash", "restore", "purge"}) do
    slots[action] = function(self, row)
      if not validId(row.id) then return nil, "INVALID_SLOT" end
      if self.active == row.id then return nil, "ACTIVE_SLOT" end
      return factory(row.id):changeDeletion(action, row)
    end
  end
  return slots
end

return Slots
