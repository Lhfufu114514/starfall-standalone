-- Binary protobuf for the music host fixture when the native module is unavailable.
-- Field layout comes from the original Protoc parser and the locked client's schema.
local fields, maps, pb, useDefaults = {}, {}, {}, false
local function varint(value)
  local bytes = {}
  repeat
    local byte = value & 127
    value = value >> 7
    bytes[#bytes + 1] = string.char(value == 0 and byte or (byte | 128))
  until value == 0
  return table.concat(bytes)
end

local function readInt(bytes, index)
  local value = 0
  for shift = 0, 63, 7 do
    local byte = assert(bytes:byte(index), "incomplete protobuf varint")
    index = index + 1
    value = value | ((byte & 127) << shift)
    if byte < 128 then return value, index end
  end
  error("invalid protobuf varint")
end

function pb.option(name)
  if name == "use_default_values" then useDefaults = true end
end

local function isNumber(field)
  return field.type == 3 or field.type == 4 or field.type == 5 or field.type == 8 or field.type == 13 or field.type == 14
end

function pb.encode(name, data)
  local parts = {}
  assert(type(data) == "table")
  for _, field in ipairs(assert(fields[name], name)) do
    local value = data[field.name]
    if value ~= nil then
      if field.type == 8 then value = value and 1 or 0 end
      local wire = isNumber(field) and 0 or 2
      local tag = varint((field.number << 3) | wire)
      if maps[field.type_name] then
        for key, item in pairs(value) do
          local entry = pb.encode(field.type_name, {key = key, value = item})
          parts[#parts + 1] = tag .. varint(#entry) .. entry
        end
        value = ""
      elseif field.label == 3 and (field.type == 11 or field.type == 9) then
        -- Each repeated string has its own length, including empty strings.
        -- CardInfo.badgeAttributes is a list of colon-separated modifiers.
        for _, item in ipairs(value) do
          local entry = field.type == 11 and pb.encode(field.type_name, item) or item
          parts[#parts + 1] = tag .. varint(#entry) .. entry
        end
        value = ""
      elseif field.label == 3 then
        local packed = {}
        for index, item in ipairs(value) do packed[index] = varint(item) end
        value, wire = table.concat(packed), 2
      elseif field.type == 11 then
        value = pb.encode(field.type_name, value)
      end
      if value ~= 0 and value ~= "" then
        parts[#parts + 1] = varint((field.number << 3) | wire)
        parts[#parts + 1] = wire == 0 and varint(value) or (varint(#value) .. value)
      end
    end
  end
  return table.concat(parts)
end

function pb.decode(name, bytes)
  local byNumber, data = {}, {}
  for _, field in ipairs(assert(fields[name], name)) do
    byNumber[field.number] = field
    if useDefaults then
      if field.label == 3 then data[field.name] = {}
      elseif field.type == 8 then data[field.name] = false
      elseif isNumber(field) then data[field.name] = 0
      elseif field.type == 9 or field.type == 12 then data[field.name] = "" end
    end
  end
  local index = 1
  while index <= #bytes do
    local tag, value
    tag, index = readInt(bytes, index)
    local field, wire = byNumber[tag >> 3], tag & 7
    if wire == 0 then
      value, index = readInt(bytes, index)
    else
      assert(wire == 2, "unexpected protobuf wire type")
      local length
      length, index = readInt(bytes, index)
      assert(index + length - 1 <= #bytes, "incomplete protobuf field")
      value, index = bytes:sub(index, index + length - 1), index + length
    end
    if field then
      if field.label == 3 then
        local list = data[field.name] or {}
        data[field.name] = list
        if maps[field.type_name] then
          local entry = pb.decode(field.type_name, value)
          list[entry.key] = entry.value
        elseif field.type == 9 then
          list[#list + 1] = value
        elseif field.type == 11 then
          list[#list + 1] = pb.decode(field.type_name, value)
        elseif wire == 0 then
          list[#list + 1] = value
        else
          local offset, item = 1
          while offset <= #value do
            item, offset = readInt(value, offset)
            list[#list + 1] = item
          end
        end
      elseif field.type == 11 then data[field.name] = pb.decode(field.type_name, value)
      elseif field.type == 8 then data[field.name] = value ~= 0
      else data[field.name] = value end
    end
  end
  return data
end

return function(parser)
  local loadedSchema
  return pb, {load = function(_, schema)
    if loadedSchema == schema then return true end
    local function register(msg, name)
      local layout = msg.field or {}
      fields[name], fields[name:sub(2)] = layout, layout
      if msg.options and msg.options.map_entry then maps[name] = true end
      for _, child in ipairs(msg.nested_type or {}) do register(child, name .. "." .. child.name) end
    end
    for _, msg in ipairs(parser:parse(schema).message_type) do register(msg, "." .. msg.name) end
    loadedSchema = schema
    return true
  end}
end
