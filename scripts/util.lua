local U = {}

function U.key(kind, name) return kind .. "/" .. name end

function U.split(key)
  local kind, name = key:match("^([^/]+)/(.+)$")
  return kind, name
end

function U.proto(key)
  local kind, name = U.split(key)
  if kind == "fluid" then return prototypes.fluid[name] end
  return prototypes.item[name]
end

function U.valid(key)
  return key ~= nil and U.proto(key) ~= nil
end

function U.rich(key)
  local kind, name = U.split(key)
  return "[" .. kind .. "=" .. name .. "]"
end

function U.sprite(key)
  return key -- "item/iron-plate" is already a valid sprite path
end

function U.name(key)
  local proto = U.proto(key)
  return proto and proto.localised_name or key
end

-- Fluids come in amounts ten times larger than items; the diagram scales them down
-- so a water ribbon does not flatten every item ribbon.
function U.visual_weight(key, amount)
  return key:sub(1, 6) == "fluid/" and amount / 10 or amount
end

local function trim(s)
  if s:find("%.") then s = s:gsub("0+$", ""):gsub("%.$", "") end
  return s
end

function U.number(n)
  if n == nil then return "-" end
  local a = math.abs(n)
  if a >= 1e9 then return trim(string.format("%.2f", n / 1e9)) .. "G" end
  if a >= 1e6 then return trim(string.format("%.2f", n / 1e6)) .. "M" end
  if a >= 1e4 then return trim(string.format("%.1f", n / 1e3)) .. "k" end
  if a >= 100 then return string.format("%.0f", n) end
  if a >= 10 then return trim(string.format("%.1f", n)) end
  if a >= 0.01 or a == 0 then return trim(string.format("%.2f", n)) end
  if a >= 0.0001 then return trim(string.format("%.4f", n)) end
  return "< 0.0001"
end

local function scaled(n, unit)
  local prefixes = { "", "k", "M", "G", "T", "P" }
  local i = 1
  while math.abs(n) >= 1000 and i < #prefixes do n = n / 1000; i = i + 1 end
  return trim(string.format(math.abs(n) >= 100 and "%.0f" or "%.2f", n)) .. " " .. prefixes[i] .. unit
end

function U.joules(n) return scaled(n, "J") end
function U.watts(n) return scaled(n, "W") end

local PALETTE = {
  { 0.86, 0.55, 0.36 }, { 0.42, 0.68, 0.45 }, { 0.40, 0.58, 0.86 }, { 0.80, 0.44, 0.62 },
  { 0.85, 0.75, 0.40 }, { 0.45, 0.78, 0.78 }, { 0.66, 0.52, 0.85 }, { 0.70, 0.62, 0.50 },
  { 0.88, 0.47, 0.42 }, { 0.55, 0.75, 0.35 }, { 0.50, 0.50, 0.75 }, { 0.80, 0.65, 0.70 },
}

function U.color(key)
  local proto = U.proto(key)
  local h = 0
  for i = 1, #key do h = (h * 31 + key:byte(i)) % 2147483647 end
  if proto and proto.object_name == "LuaFluidPrototype" then
    local c = proto.base_color
    return { c.r * 0.6 + 0.3, c.g * 0.6 + 0.3, c.b * 0.6 + 0.3 }
  end
  return PALETTE[h % #PALETTE + 1]
end

-- LuaRendering blends premultiplied colours.
function U.tint(rgb, alpha)
  return { rgb[1] * alpha, rgb[2] * alpha, rgb[3] * alpha, alpha }
end

function U.copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = U.copy(v) end
  return c
end

function U.sorted_keys(map, less)
  local keys = {}
  for k in pairs(map) do keys[#keys + 1] = k end
  table.sort(keys, less)
  return keys
end

return U
