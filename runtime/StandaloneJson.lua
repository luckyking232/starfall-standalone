local Json = {null = {}}
local object, array = {}, {}
local escapes = {['"'] = '"', ['\\'] = '\\', ['/'] = '/', b = '\b', f = '\f', n = '\n', r = '\r', t = '\t'}

function Json.isObject(value)
  return type(value) == "table" and getmetatable(value) == object
end

function Json.array()
  return setmetatable({}, array)
end

function Json.isArray(value)
  return type(value) == "table" and getmetatable(value) == array
end

function Json.decode(input)
  assert(type(input) == "string", "JSON input must be a string")
  local pos = 1
  local function fail()
    error("invalid JSON at byte " .. pos, 0)
  end
  local function space()
    pos = input:match("^[ \t\n\r]*()", pos)
  end
  local function take(token)
    if input:sub(pos, pos + #token - 1) ~= token then return false end
    pos = pos + #token
    return true
  end
  local function hexUnit()
    local digits = input:match("^(%x%x%x%x)", pos)
    if not digits then fail() end
    pos = pos + 4
    return tonumber(digits, 16)
  end
  local function parseString()
    local parts
    while true do
      local delimiter = input:find('["\\%z\1-\31]', pos)
      if not delimiter then fail() end
      -- Most inventory keys and strings contain no escaped characters.
      if not parts and input:byte(delimiter)==34 then
        local value=input:sub(pos,delimiter-1)
        pos=delimiter+1
        return value
      end
      parts=parts or {}
      parts[#parts + 1] = input:sub(pos, delimiter - 1)
      pos = delimiter
      if take('"') then return table.concat(parts) end
      if not take('\\') then fail() end
      if take('u') then
        local code = hexUnit()
        if code >= 0xd800 and code <= 0xdbff then
          if not take('\\u') then fail() end
          local low = hexUnit()
          if low < 0xdc00 or low > 0xdfff then fail() end
          code = 0x10000 + (code - 0xd800) * 1024 + low - 0xdc00
        elseif code >= 0xdc00 and code <= 0xdfff then
          fail()
        end
        parts[#parts + 1] = utf8.char(code)
      else
        local escaped = escapes[input:sub(pos, pos)]
        if not escaped then fail() end
        parts[#parts + 1] = escaped
        pos = pos + 1
      end
    end
  end
  local function parseNumber()
    local start = pos
    take('-')
    local digits = input:match('^%d+()', pos)
    if not digits or (input:sub(pos, pos) == '0' and digits > pos + 1) then fail() end
    pos = digits
    local fraction = take('.')
    if fraction then
      pos = input:match('^%d+()', pos) or fail()
    end
    local exponent = take('e') or take('E')
    if exponent then
      if not take('+') then take('-') end
      pos = input:match('^%d+()', pos) or fail()
    end
    local number = tonumber(input:sub(start, pos - 1))
    if not number or number == math.huge or number == -math.huge then fail() end
    if not (fraction or exponent) and math.type(number) ~= 'integer' then fail() end
    return number
  end
  local parseValue
  local function parseCollection(isObject, closing, depth)
    local result = setmetatable({}, isObject and object or array)
    space()
    if take(closing) then return result end
    repeat
      space()
      local key
      if isObject then
        if not take('"') then fail() end
        key = parseString()
        if result[key] ~= nil then fail() end
        space()
        if not take(':') then fail() end
      else
        key = #result + 1
      end
      result[key] = parseValue(depth + 1)
      space()
      if take(closing) then return result end
    until not take(',')
    fail()
  end
  parseValue = function(depth)
    if depth > 64 then fail() end
    space()
    if take('"') then return parseString() end
    if take('{') then return parseCollection(true, '}', depth) end
    if take('[') then return parseCollection(false, ']', depth) end
    if take('true') then return true end
    if take('false') then return false end
    if take('null') then return Json.null end
    return parseNumber()
  end
  local value = parseValue(0)
  space()
  if pos <= #input then fail() end
  return value
end

local function quote(value)
  return '"' .. value:gsub('["\\%z\1-\31]', function(character)
    if character == '"' or character == '\\' then return '\\' .. character end
    return ('\\u%04x'):format(character:byte())
  end) .. '"'
end

function Json.encode(root)
  local visited = {}
  local function encode(value, depth)
    if value == Json.null then return 'null' end
    local kind = type(value)
    if kind == 'string' then return quote(value) end
    if kind == 'boolean' then return tostring(value) end
    if kind == 'number' then
      assert(value == value and value ~= math.huge and value ~= -math.huge, "non-finite JSON number")
      if math.type(value) == 'integer' then return tostring(value) end
      local representation = ('%.17g'):format(value)
      -- Preserve the numeric kind even when a float happens to be integral.
      return representation:find('[%.eE]') and representation or representation .. '.0'
    end
    assert(kind == 'table' and depth <= 64 and not visited[value], "invalid JSON value")
    visited[value] = true
    local count, maxIndex, dense = 0, 0, true
    for key in pairs(value) do
      count = count + 1
      if math.type(key) == 'integer' and key > 0 then
        maxIndex = math.max(maxIndex, key)
      else
        dense = false
      end
    end
    local shape = getmetatable(value)
    assert(shape ~= array or (dense and count == maxIndex), "invalid JSON array indices")
    local useArray = shape ~= object and dense and count == maxIndex and (count > 0 or shape == array)
    local parts = {}
    if useArray then
      for index = 1, count do parts[index] = encode(value[index], depth + 1) end
    else
      local keys, contents = {}, {}
      for key, member in pairs(value) do
        assert(type(key) == 'string' or math.type(key) == 'integer', "invalid JSON object key")
        key = tostring(key)
        assert(contents[key] == nil, "duplicate JSON object key")
        keys[#keys + 1] = key
        contents[key] = member
      end
      table.sort(keys)
      for index, key in ipairs(keys) do
        parts[index] = quote(key) .. ':' .. encode(contents[key], depth + 1)
      end
    end
    visited[value] = nil
    if useArray then return '[' .. table.concat(parts, ',') .. ']' end
    return '{' .. table.concat(parts, ',') .. '}'
  end
  return encode(root, 0)
end

return Json
