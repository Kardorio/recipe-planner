local Canvas = require("scripts.canvas")
local Chain = require("scripts.chain")
local I = require("scripts.index")
local Sankey = require("scripts.sankey")
local U = require("scripts.util")

local G = {}

local MAIN = "rp_main"
local PICKER = "rp_picker"

-- State ---------------------------------------------------------------------

function G.state(player)
  storage.players = storage.players or {}
  local s = storage.players[player.index]
  if not s then
    s = { amount = 10, seconds = 60, future = false, view = "diagram",
      choices = {}, have = {}, machines = {}, fuels = {}, variants = {} }
    storage.players[player.index] = s
  end
  return s
end

local function plan_of(s)
  return { target = s.target, amount = s.amount, seconds = s.seconds, future = s.future,
    choices = s.choices, have = s.have, machines = s.machines, fuels = s.fuels }
end

-- Drops references to prototypes a mod update removed.
function G.sanitize(s)
  if s.target and not U.valid(s.target) then s.target = nil end
  for _, map in pairs { s.choices, s.have } do
    for key in pairs(map) do if not U.valid(key) then map[key] = nil end end
  end
  for key, recipe in pairs(s.choices) do if not I.recipe(recipe) then s.choices[key] = nil end end
  for recipe, machine in pairs(s.machines) do
    if not prototypes.recipe[recipe] or not prototypes.entity[machine] then s.machines[recipe] = nil end
  end
  for machine, fuel in pairs(s.fuels) do
    if not prototypes.entity[machine] or not prototypes.item[fuel] then s.fuels[machine] = nil end
  end
  for i = #s.variants, 1, -1 do
    local v = s.variants[i]
    if not (v.target and U.valid(v.target)) then table.remove(s.variants, i) end
  end
end

-- Small builders ------------------------------------------------------------

local function titlebar(frame, caption, close_action)
  local bar = frame.add { type = "flow", direction = "horizontal" }
  bar.drag_target = frame
  bar.style.horizontal_spacing = 8
  bar.add { type = "label", caption = caption, style = "frame_title", ignored_by_interaction = true }
  local filler = bar.add { type = "empty-widget", style = "draggable_space_header", ignored_by_interaction = true }
  filler.style.horizontally_stretchable = true
  filler.style.height = 24
  bar.add { type = "sprite-button", style = "frame_action_button", sprite = "utility/close",
    tooltip = { "gui.close" }, tags = { rp = close_action } }
  return bar
end

local function heading(parent, caption)
  local label = parent.add { type = "label", caption = caption }
  label.style.font = "default-bold"
  label.style.top_margin = 6
  return label
end

local function small_button(parent, key, tags, number, tooltip)
  local b = parent.add { type = "sprite-button", sprite = key, style = "slot_button", tags = tags,
    number = number, tooltip = tooltip }
  b.style.size = 28
  return b
end

local function item_row(parent, key, amount, tags)
  local row = parent.add { type = "flow", direction = "horizontal" }
  row.style.vertical_align = "center"
  small_button(row, key, tags or { rp = "node", key = key }, nil, U.name(key))
  row.add { type = "label", caption = { "recipe-planner.item-amount", U.name(key), U.number(amount) } }
  return row
end

local function sorted_by_amount(map)
  return U.sorted_keys(map, function(a, b)
    if map[a] ~= map[b] then return map[a] > map[b] end
    return a < b
  end)
end

-- Totals --------------------------------------------------------------------

local function totals(parent, result, s)
  parent.clear()
  if not next(result.nodes) then return end
  local sections = {
    { "recipe-planner.total-raw", result.raw, "node" },
    { "recipe-planner.total-have", result.have, "node" },
    { "recipe-planner.total-open", result.open, "node" },
    { "recipe-planner.total-byproducts", result.byproducts, "focus" },
    { "recipe-planner.total-cycles", result.cycles, "node" },
  }
  for _, section in ipairs(sections) do
    if next(section[2]) then
      heading(parent, { section[1] })
      for _, key in ipairs(sorted_by_amount(section[2])) do
        item_row(parent, key, section[2][key], { rp = section[3], key = key })
      end
    end
  end

  heading(parent, { "recipe-planner.total-machines" })
  parent.add { type = "label", caption = { "recipe-planner.machine-time", U.number(result.machine_seconds), U.number(s.seconds) } }
  local machines = {}
  for _, key in ipairs(result.order) do
    local n = result.nodes[key]
    if n.machine then machines[n.machine] = (machines[n.machine] or 0) + n.machine_count end
  end
  for _, name in ipairs(sorted_by_amount(machines)) do
    parent.add { type = "label", caption = { "", "[entity=", name, "] ", { "recipe-planner.item-amount", prototypes.entity[name].localised_name, U.number(machines[name]) } } }
  end

  heading(parent, { "recipe-planner.total-energy" })
  local any = false
  if result.electric > 0 then
    any = true
    parent.add { type = "label", caption = { "recipe-planner.electric", U.joules(result.electric), U.watts(result.electric / s.seconds) } }
  end
  for _, fuel in ipairs(sorted_by_amount(result.fuel)) do
    any = true
    item_row(parent, U.key("item", fuel), result.fuel[fuel], { rp = "node", key = U.key("item", fuel) })
  end
  for kind, joules in pairs(result.other_energy) do
    any = true
    parent.add { type = "label", caption = { "recipe-planner.energy-" .. kind, U.joules(joules) } }
  end
  if not any then parent.add { type = "label", caption = { "recipe-planner.none" } } end

  if next(result.techs) then
    heading(parent, { "recipe-planner.total-techs" })
    for _, tech in ipairs(U.sorted_keys(result.techs)) do
      parent.add { type = "label", caption = { "", "[technology=", tech, "] ", prototypes.technology[tech].localised_name } }
    end
  end
  if next(result.turds) then
    heading(parent, { "recipe-planner.total-turds" })
    for _, sub in ipairs(U.sorted_keys(result.turds)) do
      parent.add { type = "label", caption = { "recipe-planner.turd-choice", "[technology=" .. result.turds[sub] .. "]", { "technology-name." .. sub } } }
    end
  end
end

-- Tree view -----------------------------------------------------------------

local function tree(parent, result)
  parent.clear()
  if not next(result.nodes) then
    parent.add { type = "label", caption = { "recipe-planner.empty" } }
    return
  end
  local seen = {}
  local children = {}
  for _, e in ipairs(result.edges) do
    children[e.to] = children[e.to] or {}
    table.insert(children[e.to], e)
  end
  local function row(key, amount, depth)
    local n = result.nodes[key]
    local line = parent.add { type = "flow", direction = "horizontal" }
    line.style.vertical_align = "center"
    line.style.left_padding = depth * 24
    local style = n.kind == "open" and "yellow_slot_button" or "slot_button"
    if n.cycle_inputs and next(n.cycle_inputs) then style = "red_slot_button" end
    local b = line.add { type = "sprite-button", sprite = key, style = style, toggled = n.kind == "have",
      tags = { rp = "node", key = key }, tooltip = Sankey.tooltip { key = key, kind = n.kind, data = n } }
    b.style.size = 32
    local caption = { "", U.name(key), "  [font=default-bold]", U.number(amount), "[/font]" }
    line.add { type = "label", caption = caption }
    local detail
    if n.kind == "expanded" then
      detail = "[recipe=" .. n.recipe .. "] ×" .. U.number(n.crafts * amount / n.amount)
      if n.machine then detail = detail .. "   [entity=" .. n.machine .. "] ×" .. U.number(n.machine_count * amount / n.amount) end
      if n.tech then detail = detail .. "   [technology=" .. n.tech .. "]" end
    else
      detail = { "recipe-planner.kind-" .. n.kind }
    end
    local d = line.add { type = "label", caption = detail }
    d.style.font_color = { 0.7, 0.7, 0.7 }
    if seen[key] and children[key] then
      line.add { type = "label", caption = { "recipe-planner.see-above" } }.style.font_color = { 0.6, 0.6, 0.6 }
      return
    end
    seen[key] = true
    -- Children are shown pro rata when the item feeds several consumers.
    local share = n.amount > 0 and amount / n.amount or 0
    for _, e in ipairs(children[key] or {}) do row(e.from, e.amount * share, depth + 1) end
  end
  row(result.target, result.nodes[result.target].amount, 0)
end

-- Comparison ----------------------------------------------------------------

local function compare(parent, player, s, current)
  parent.clear()
  local columns = { { name = { "recipe-planner.current" }, metrics = Chain.metrics(current), target = s.target } }
  for i, v in ipairs(s.variants) do
    local result = Chain.solve(v.plan, player.force)
    columns[#columns + 1] = { name = v.name, metrics = Chain.metrics(result), index = i, target = v.plan.target,
      amount = v.plan.amount }
  end
  if #columns == 1 then
    parent.add { type = "label", caption = { "recipe-planner.no-variants" } }
    return
  end
  local t = parent.add { type = "table", column_count = #columns + 1, draw_horizontal_lines = true, draw_vertical_lines = true }
  t.style.horizontal_spacing = 12
  t.add { type = "label", caption = "" }
  for _, c in ipairs(columns) do
    local head = t.add { type = "flow", direction = "vertical" }
    head.add { type = "label", caption = c.name }.style.font = "default-bold"
    if c.target then head.add { type = "label", caption = U.rich(c.target) .. " ×" .. U.number(c.amount or s.amount) } end
    if c.index then
      local buttons = head.add { type = "flow", direction = "horizontal" }
      buttons.add { type = "sprite-button", style = "tool_button", sprite = "utility/import", tooltip = { "recipe-planner.load-variant" },
        tags = { rp = "load_variant", index = c.index } }
      buttons.add { type = "sprite-button", style = "tool_button_red", sprite = "utility/trash", tooltip = { "recipe-planner.delete-variant" },
        tags = { rp = "delete_variant", index = c.index } }
    end
  end

  local function metric_row(caption, values, lower_is_better, format)
    t.add { type = "label", caption = caption }
    local best
    for i = 1, #columns do
      local v = values[i]
      if v and (not best or v < best) then best = v end
    end
    for i = 1, #columns do
      local v = values[i]
      local label = t.add { type = "label", caption = v and (format or U.number)(v) or "-" }
      if lower_is_better and v and best and v == best then label.style.font_color = { 0.5, 0.9, 0.5 } end
    end
  end
  local function keyed(field, caption_prefix)
    local keys = {}
    for _, c in ipairs(columns) do for k in pairs(c.metrics[field]) do keys[k] = true end end
    for _, k in ipairs(U.sorted_keys(keys)) do
      local values = {}
      for i, c in ipairs(columns) do values[i] = c.metrics[field][k] end
      metric_row({ "", caption_prefix, U.rich(k), " ", U.name(k) }, values, field ~= "byproducts")
    end
  end
  keyed("raw", "")
  keyed("have", "")
  keyed("open", "")
  keyed("byproducts", "+ ")
  local fuels = {}
  for _, c in ipairs(columns) do for k in pairs(c.metrics.fuel) do fuels[k] = true end end
  for _, k in ipairs(U.sorted_keys(fuels)) do
    local values = {}
    for i, c in ipairs(columns) do values[i] = c.metrics.fuel[k] end
    metric_row({ "", "[item=", k, "] ", prototypes.item[k].localised_name }, values, true)
  end
  local values = {}
  for i, c in ipairs(columns) do values[i] = c.metrics.electric end
  metric_row({ "recipe-planner.compare-electric" }, values, true, U.joules)
  for i, c in ipairs(columns) do values[i] = c.metrics.machine_seconds end
  metric_row({ "recipe-planner.compare-machine-time" }, values, true)
  for i, c in ipairs(columns) do values[i] = c.metrics.techs end
  metric_row({ "recipe-planner.compare-techs" }, values, true)
end

-- Main window ---------------------------------------------------------------

local function window_size(player)
  local scale = player.display_scale
  local res = player.display_resolution
  return math.min(1500, math.floor(res.width / scale) - 60), math.min(900, math.floor(res.height / scale) - 80)
end

local function view_button(parent, s, view)
  local b = parent.add { type = "button", caption = { "recipe-planner.view-" .. view }, tags = { rp = "view", view = view } }
  b.enabled = s.view ~= view
  b.style.minimal_width = 90
  return b
end

local function build_main(player)
  local s = G.state(player)
  local width, height = window_size(player)
  local frame = player.gui.screen.add { type = "frame", name = MAIN, direction = "vertical" }
  frame.style.width, frame.style.height = width, height
  titlebar(frame, { "recipe-planner.title" }, "close")

  local bar = frame.add { type = "frame", style = "subheader_frame", direction = "horizontal" }
  bar.style.horizontally_stretchable = true
  bar.style.vertical_align = "center"
  local kind, target_name
  if s.target then kind, target_name = U.split(s.target) end
  bar.add { type = "choose-elem-button", elem_type = "item", name = "rp_target_item", tags = { rp = "target", kind = "item" },
    item = kind == "item" and target_name or nil, tooltip = { "recipe-planner.pick-item" } }
  bar.add { type = "choose-elem-button", elem_type = "fluid", name = "rp_target_fluid", tags = { rp = "target", kind = "fluid" },
    fluid = kind == "fluid" and target_name or nil, tooltip = { "recipe-planner.pick-fluid" } }
  bar.add { type = "label", caption = { "recipe-planner.amount" } }
  local amount = bar.add { type = "textfield", name = "rp_amount", text = tostring(s.amount), numeric = true,
    allow_decimal = true, style = "short_number_textfield", tags = { rp = "amount" } }
  amount.style.width = 70
  bar.add { type = "label", caption = { "recipe-planner.in" } }
  local seconds = bar.add { type = "textfield", name = "rp_seconds", text = tostring(s.seconds), numeric = true,
    allow_decimal = true, style = "short_number_textfield", tags = { rp = "seconds" } }
  seconds.style.width = 60
  bar.add { type = "label", caption = { "recipe-planner.seconds" } }
  bar.add { type = "checkbox", caption = { "recipe-planner.future" }, state = s.future, tooltip = { "recipe-planner.future-tip" },
    tags = { rp = "future" } }
  local spacer = bar.add { type = "empty-widget" }
  spacer.style.horizontally_stretchable = true
  for _, view in ipairs { "diagram", "tree", "compare" } do view_button(bar, s, view) end
  bar.add { type = "sprite-button", style = "tool_button", sprite = "utility/export", tooltip = { "recipe-planner.save-variant" },
    tags = { rp = "save_variant" } }
  bar.add { type = "sprite-button", style = "tool_button_red", sprite = "utility/reset", tooltip = { "recipe-planner.reset" },
    tags = { rp = "reset" } }

  local body = frame.add { type = "flow", direction = "horizontal", name = "rp_body" }
  body.style.horizontal_spacing = 8
  body.style.horizontally_stretchable = true
  body.style.vertically_stretchable = true
  local content_frame = body.add { type = "frame", style = "inside_deep_frame", direction = "vertical" }
  content_frame.style.width = width - 340
  content_frame.style.vertically_stretchable = true
  local content = content_frame.add { type = "scroll-pane", name = "rp_content", horizontal_scroll_policy = "auto",
    vertical_scroll_policy = "auto" }
  content.style.horizontally_stretchable = true
  content.style.vertically_stretchable = true
  content.style.padding = 0

  local side_frame = body.add { type = "frame", style = "inside_shallow_frame", direction = "vertical" }
  side_frame.style.width = 300
  side_frame.style.vertically_stretchable = true
  local side = side_frame.add { type = "scroll-pane", name = "rp_totals", vertical_scroll_policy = "auto" }
  side.style.padding = 8
  side.style.horizontally_stretchable = true
  side.style.vertically_stretchable = true

  frame.auto_center = true
  player.opened = frame
  return frame
end

local function content_of(frame)
  return frame.rp_body.children[1].rp_content
end

local function totals_of(frame)
  return frame.rp_body.children[2].rp_totals
end

function G.refresh(player)
  local frame = player.gui.screen[MAIN]
  if not frame then return end
  local s = G.state(player)
  local result = Chain.solve(plan_of(s), player.force)
  local content = content_of(frame)
  if s.view == "diagram" then
    Sankey.draw(player, content, result)
  else
    Canvas.clear(player.index)
    content.clear()
    if s.view == "tree" then
      local pad = content.add { type = "flow", direction = "vertical" }
      pad.style.padding = 8
      tree(pad, result)
    else
      local pad = content.add { type = "flow", direction = "vertical" }
      pad.style.padding = 8
      compare(pad, player, s, result)
    end
  end
  totals(totals_of(frame), result, s)
end

function G.open(player, target)
  local s = G.state(player)
  if target then s.target = target end
  local frame = player.gui.screen[MAIN]
  if frame then frame.destroy() end
  build_main(player)
  G.refresh(player)
end

function G.close(player)
  local frame = player.gui.screen[MAIN]
  if frame then frame.destroy() end
  local picker = player.gui.screen[PICKER]
  if picker then picker.destroy() end
  Canvas.clear(player.index)
end

function G.toggle(player, target)
  if player.gui.screen[MAIN] and not target then G.close(player) else G.open(player, target) end
end

function G.rebuild_all()
  for _, player in pairs(game.players) do
    if player.gui.screen[MAIN] then G.open(player) end
  end
end

function G.refresh_force(force)
  for _, player in pairs(force.players) do
    if player.gui.screen[MAIN] then G.refresh(player) end
    if player.gui.screen[PICKER] then G.open_picker(player, player.gui.screen[PICKER].tags.key) end
  end
end

-- Recipe picker -------------------------------------------------------------

local function recipe_line(parent, s, force, key, candidate)
  local info = I.recipe(candidate.name)
  local recipe = prototypes.recipe[candidate.name]
  local row = parent.add { type = "frame", style = "inside_shallow_frame", direction = "horizontal" }
  row.style.padding = 4
  row.style.horizontally_stretchable = true
  row.style.vertical_align = "center"
  local chosen = s.choices[key] == candidate.name
  local pick = row.add { type = "sprite-button", sprite = "recipe/" .. candidate.name,
    style = chosen and "yellow_slot_button" or "slot_button",
    tooltip = { "recipe-planner.pick-recipe", recipe.localised_name }, tags = { rp = "pick", key = key, recipe = candidate.name } }
  pick.style.size = 36
  local meta = row.add { type = "flow", direction = "vertical" }
  meta.style.width = 90
  meta.style.left_margin = 6
  meta.style.vertical_spacing = 0
  meta.add { type = "label", caption = "[img=utility/clock] " .. U.number(info.energy) .. " s" }
  local turd = not candidate.enabled and I.missing_turd(force, candidate.name)
  if turd then
    meta.add { type = "label", caption = "[technology=" .. turd.master .. "] TURD",
      tooltip = { "recipe-planner.turd-choice", "[technology=" .. turd.master .. "]", { "technology-name." .. turd.sub } } }
  elseif not candidate.enabled then
    local tech = I.missing_tech(force, candidate.name)
    meta.add { type = "label", caption = tech and ("[technology=" .. tech .. "]") or "[img=utility/warning_icon]",
      tooltip = tech and { "recipe-planner.tip-tech", prototypes.technology[tech].localised_name } or nil }
  end
  local flow = row.add { type = "table", column_count = 12 }
  flow.style.horizontal_spacing = 2
  flow.style.vertical_spacing = 2
  for _, k in ipairs(U.sorted_keys(info.net)) do
    if info.net[k] < 0 then small_button(flow, k, { rp = "none" }, -info.net[k], U.name(k)) end
  end
  flow.add { type = "label", caption = " → " }.style.height = 28
  for _, k in ipairs(U.sorted_keys(info.net, function(a, b)
    if (a == key) ~= (b == key) then return a == key end
    return a < b
  end)) do
    if info.net[k] > 0 then
      local b = small_button(flow, k, { rp = "none" }, info.net[k], U.name(k))
      if k ~= key then b.style = "red_slot_button"; b.style.size = 28; b.tooltip = { "recipe-planner.byproduct-tip", U.name(k) } end
    end
  end
end

local function machine_section(parent, s, force, key)
  local recipe = s.choices[key]
  if not recipe or not I.recipe(recipe) then return end
  local machines = I.machines(recipe, force)
  if #machines == 0 then return end
  local current = s.machines[recipe]
  if not (current and prototypes.entity[current]) then current = I.default_machine(force, recipe) end
  heading(parent, { "recipe-planner.machine" })
  local row = parent.add { type = "flow", direction = "horizontal" }
  for _, name in ipairs(machines) do
    local b = row.add { type = "sprite-button", sprite = "entity/" .. name, style = "slot_button", toggled = name == current,
      tooltip = { "recipe-planner.machine-tip", prototypes.entity[name].localised_name, U.number(prototypes.entity[name].get_crafting_speed() or 1) },
      tags = { rp = "machine", recipe = recipe, machine = name, key = key } }
    b.style.size = 36
  end
  local fuels = I.fuels(current)
  if #fuels > 0 then
    local fuel = s.fuels[current]
    if not (fuel and prototypes.item[fuel]) then fuel = I.default_fuel(current) end
    heading(parent, { "recipe-planner.fuel" })
    local frow = parent.add { type = "table", column_count = 10 }
    for _, name in ipairs(fuels) do
      local b = frow.add { type = "sprite-button", sprite = "item/" .. name, style = "slot_button", toggled = name == fuel,
        tooltip = { "recipe-planner.fuel-tip", prototypes.item[name].localised_name, U.joules(prototypes.item[name].fuel_value) },
        tags = { rp = "fuel", machine = current, fuel = name, key = key } }
      b.style.size = 32
    end
  end
end

function G.open_picker(player, key)
  local old = player.gui.screen[PICKER]
  local location = old and old.location
  if old then old.destroy() end
  local s = G.state(player)
  local frame = player.gui.screen.add { type = "frame", name = PICKER, direction = "vertical", tags = { key = key } }
  frame.style.width = 720
  frame.style.maximal_height = 700
  titlebar(frame, { "recipe-planner.picker-title", U.rich(key), U.name(key) }, "picker_close")
  local inner = frame.add { type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" }
  inner.style.horizontally_stretchable = true

  local actions = inner.add { type = "flow", direction = "horizontal" }
  actions.style.vertical_align = "center"
  actions.style.horizontal_spacing = 12
  if key ~= s.target then
    actions.add { type = "checkbox", caption = { "recipe-planner.have" }, state = s.have[key] == true,
      tooltip = { "recipe-planner.have-tip" }, tags = { rp = "have", key = key } }
  end
  local leaf = actions.add { type = "button", caption = { "recipe-planner.leaf" }, tooltip = { "recipe-planner.leaf-tip" },
    tags = { rp = "unpick", key = key } }
  leaf.enabled = s.choices[key] ~= nil
  if key ~= s.target then
    actions.add { type = "button", caption = { "recipe-planner.focus" }, tooltip = { "recipe-planner.focus-tip" },
      tags = { rp = "focus", key = key } }
  end

  local candidates = I.candidates(player.force, key, s.future)
  heading(inner, { "recipe-planner.recipes", #candidates })
  if #candidates == 0 then
    inner.add { type = "label", caption = I.is_raw(key) and { "recipe-planner.no-recipe-raw" } or { "recipe-planner.no-recipe" } }
  end
  local list = inner.add { type = "scroll-pane", vertical_scroll_policy = "auto" }
  list.style.maximal_height = 420
  list.style.horizontally_stretchable = true
  for _, candidate in ipairs(candidates) do recipe_line(list, s, player.force, key, candidate) end
  machine_section(inner, s, player.force, key)

  if location then frame.location = location else frame.auto_center = true end
  frame.bring_to_front()
end

-- Events --------------------------------------------------------------------

local function parse(text)
  local n = tonumber(text)
  if n and n > 0 and n < 1e12 then return n end
end

function G.on_click(event)
  local element = event.element
  if not (element and element.valid) then return end
  local tags = element.tags
  local action = tags and tags.rp
  if not action then return end
  local player = game.get_player(event.player_index)
  local s = G.state(player)

  if action == "close" then
    G.close(player)
  elseif action == "picker_close" then
    player.gui.screen[PICKER].destroy()
  elseif action == "node" then
    if event.button == defines.mouse_button_type.right and tags.key ~= s.target then
      s.have[tags.key] = (not s.have[tags.key]) or nil
      G.refresh(player)
    else
      G.open_picker(player, tags.key)
    end
  elseif action == "focus" then
    s.target = tags.key
    if player.gui.screen[PICKER] then player.gui.screen[PICKER].destroy() end
    G.open(player)
  elseif action == "pick" then
    s.choices[tags.key] = tags.recipe
    G.refresh(player)
    G.open_picker(player, tags.key)
  elseif action == "unpick" then
    s.choices[tags.key] = nil
    G.refresh(player)
    G.open_picker(player, tags.key)
  elseif action == "machine" then
    s.machines[tags.recipe] = tags.machine
    G.refresh(player)
    G.open_picker(player, tags.key)
  elseif action == "fuel" then
    s.fuels[tags.machine] = tags.fuel
    G.refresh(player)
    G.open_picker(player, tags.key)
  elseif action == "view" then
    s.view = tags.view
    G.open(player)
  elseif action == "save_variant" then
    if s.target then
      s.variants[#s.variants + 1] = { name = { "recipe-planner.variant-name", #s.variants + 1 }, plan = U.copy(plan_of(s)) }
      player.print({ "recipe-planner.variant-saved", #s.variants })
      if s.view == "compare" then G.refresh(player) end
    end
  elseif action == "load_variant" then
    local v = s.variants[tags.index]
    if v then
      local p = U.copy(v.plan)
      s.target, s.amount, s.seconds, s.future = p.target, p.amount, p.seconds, p.future
      s.choices, s.machines, s.fuels = p.choices, p.machines, p.fuels
      s.view = "diagram"
      G.open(player)
    end
  elseif action == "delete_variant" then
    table.remove(s.variants, tags.index)
    G.refresh(player)
  elseif action == "reset" then
    s.choices, s.machines, s.fuels = {}, {}, {}
    if player.gui.screen[PICKER] then player.gui.screen[PICKER].destroy() end
    G.refresh(player)
  end
end

function G.on_elem_changed(event)
  local element = event.element
  if not (element and element.valid and element.tags.rp == "target") then return end
  local player = game.get_player(event.player_index)
  local s = G.state(player)
  local value = element.elem_value
  if value then
    s.target = U.key(element.tags.kind, type(value) == "table" and value.name or value)
  elseif s.target and U.split(s.target) == element.tags.kind then
    s.target = nil
  end
  G.open(player)
end

function G.on_text_changed(event)
  local element = event.element
  if not (element and element.valid) then return end
  local action = element.tags.rp
  if action ~= "amount" and action ~= "seconds" then return end
  local value = parse(element.text)
  if not value then return end
  local player = game.get_player(event.player_index)
  G.state(player)[action] = value
  G.refresh(player)
end

function G.on_checked(event)
  local element = event.element
  if not (element and element.valid) then return end
  local player = game.get_player(event.player_index)
  local s = G.state(player)
  if element.tags.rp == "future" then
    s.future = element.state
    G.refresh(player)
    if player.gui.screen[PICKER] then G.open_picker(player, player.gui.screen[PICKER].tags.key) end
  elseif element.tags.rp == "have" then
    s.have[element.tags.key] = element.state or nil
    G.refresh(player)
  end
end

function G.on_closed(event)
  local element = event.element
  if element and element.valid and element.name == MAIN then
    G.close(game.get_player(event.player_index))
  end
end

return G
