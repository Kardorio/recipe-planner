-- The GUI cannot draw curves. The diagram is drawn with LuaRendering on a hidden
-- surface and shown through a camera element; icons and buttons are ordinary GUI
-- elements laid over it. One layout pixel = 1/32 tile, and a camera zoom equal to
-- the player's display scale maps it to exactly one GUI pixel.
local C = {}

C.SURFACE = "recipe-planner-canvas"
local PX = 1 / 32
local REGION = 512 -- tiles between player regions

local function surface()
  local s = game.get_surface(C.SURFACE)
  if s then return s end
  s = game.create_surface(C.SURFACE, {
    width = 0, height = 0,
    default_enable_all_autoplace_controls = false,
    autoplace_settings = {
      tile = { treat_missing_as_default = false, settings = {} },
      entity = { treat_missing_as_default = false, settings = {} },
      decorative = { treat_missing_as_default = false, settings = {} },
    },
    peaceful_mode = true, no_enemies_mode = true,
  })
  s.generate_with_lab_tiles = true
  s.always_day = true
  s.freeze_daytime = true
  s.show_clouds = false
  for _, force in pairs(game.forces) do force.set_surface_hidden(s, true) end
  return s
end

function C.on_force_created(force)
  local s = game.get_surface(C.SURFACE)
  if s then force.set_surface_hidden(s, true) end
end

local function objects(player_index)
  storage.canvas = storage.canvas or {}
  local list = storage.canvas[player_index]
  if not list then list = {}; storage.canvas[player_index] = list end
  return list
end

function C.clear(player_index)
  local list = storage.canvas and storage.canvas[player_index]
  if not list then return end
  for _, object in pairs(list) do
    if object.valid then object.destroy() end
  end
  storage.canvas[player_index] = {}
end

-- A camera only shows generated, charted chunks.
local function prepare(player, s, x0, y0, x1, y1)
  local cx0, cy0 = math.floor(x0 / 32), math.floor(y0 / 32)
  local cx1, cy1 = math.floor(x1 / 32), math.floor(y1 / 32)
  local requested = false
  for cx = cx0, cx1 do
    for cy = cy0, cy1 do
      if not s.is_chunk_generated { cx, cy } then
        s.request_to_generate_chunks({ cx * 32 + 16, cy * 32 + 16 }, 0)
        requested = true
      end
    end
  end
  if requested then s.force_generate_chunk_requests() end
  player.force.chart(s, { { cx0 * 32, cy0 * 32 }, { (cx1 + 1) * 32, (cy1 + 1) * 32 } })
end

local function bezier(u) return u * u * (3 - 2 * u) end

function C.begin(player, width, height, background)
  local pi = player.index
  C.clear(pi)
  local s = surface()
  local ox, oy = pi * REGION, 0
  prepare(player, s, ox - 2, oy - 2, ox + width * PX + 2, oy + height * PX + 2)
  local list = objects(pi)
  local players = { pi }
  local function keep(o) list[#list + 1] = o; return o end
  local function wp(x, y) return { ox + x * PX, oy + y * PX } end

  local P = { width = width, height = height, surface = s, ox = ox, oy = oy }

  function P.rect(x, y, w, h, color)
    return keep(rendering.draw_rectangle { surface = s, players = players, filled = true,
      left_top = wp(x, y), right_bottom = wp(x + w, y + h), color = color })
  end

  -- S-shaped ribbon from (xa, ya) to (xb, yb) with a constant vertical thickness,
  -- drawn as one triangle strip.
  function P.ribbon(xa, ya, xb, yb, thickness, color)
    local w = xb - xa
    if w <= 0 then return end
    local steps = math.max(12, math.min(64, math.ceil(math.max(w, math.abs(yb - ya)) / 8)))
    local vertices = {}
    for i = 0, steps do
      local u = i / steps
      local x = xa + w * u
      local y = ya + (yb - ya) * bezier(u)
      vertices[#vertices + 1] = wp(x, y)
      vertices[#vertices + 1] = wp(x, y + thickness)
    end
    return keep(rendering.draw_polygon { surface = s, players = players, vertices = vertices, color = color })
  end

  function P.line(x1, y1, x2, y2, color, width_px, dashed)
    return keep(rendering.draw_line { surface = s, players = players, color = color, width = width_px,
      from = wp(x1, y1), to = wp(x2, y2), dash_length = dashed and 6 * PX or 0, gap_length = dashed and 4 * PX or 0 })
  end

  if background then P.rect(-64, -64, width + 128, height + 128, background) end
  return P
end

function C.camera(parent, player, P)
  local camera = parent.add {
    type = "camera",
    position = { P.ox + P.width * PX / 2, P.oy + P.height * PX / 2 },
    surface_index = P.surface.index,
    zoom = player.display_scale,
  }
  camera.ignored_by_interaction = true
  camera.style.width, camera.style.height = P.width, P.height
  return camera
end

return C
