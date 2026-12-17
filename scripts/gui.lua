local Canvas = require("scripts.canvas")
local Chain = require("scripts.chain")
local I = require("scripts.index")
local Sankey = require("scripts.sankey")
local U = require("scripts.util")

local G = {}

local MAIN = "rp_main"
local PICKER = "rp_picker"

-- State ---------------------------------------------------------------------
-- One player owns several projects (iron, copper...), each with its own target,
-- recipe choices and variants. "Already produced" marks are shared by all of them.

local PROJECT_FIELDS = { "target", "mode", "amount", "seconds", "future", "view", "choices", "machines", "fuels", "variants" }

local function new_project(target)
  return { target = target, mode = "ratio", amount = 10, seconds = 60, future = false, view = "diagram",
    choices = {}, machines = {}, fuels = {}, variants = {} }
end

function G.player_state(player)
  storage.players = storage.players or {}
  local ps = storage.players[player.index]
  if not ps then
    ps = { projects = { new_project() }, active = 1, have = {} }
    storage.players[player.index] = ps
  elseif not ps.projects then
    -- Development saves kept a single chain at the top level.
    local project = new_project()
    for _, field in ipairs(PROJECT_FIELDS) do
      if ps[field] ~= nil then project[field] = ps[field] end
    end
    project.mode = "rate"
    ps = { projects = { project }, active = 1, have = ps.have or {} }
    storage.players[player.index] = ps
  end
  if not ps.projects[ps.active] then ps.active = 1 end
  return ps
end

function G.project(player)
  local ps = G.player_state(player)
  return ps.projects[ps.active], ps
end

-- In ratio mode the chain is solved for one craft of the target's recipe: "what
-- does this recipe give me, and for what".
local function ratio_amount(p)
  local info = p.target and p.choices[p.target] and I.recipe(p.choices[p.target])
  local amount = info and info.net[p.target]
  return amount and amount > 0 and amount or 1
end

local function plan_of(p, ps)
  local rate = p.mode == "rate"
  return { target = p.target, amount = rate and p.amount or ratio_amount(p), seconds = rate and p.seconds or 60,
    mode = p.mode, future = p.future, choices = p.choices, have = ps.have, machines = p.machines, fuels = p.fuels }
end

-- Drops references to prototypes a mod update removed.
local function sanitize_project(p)
  if p.target and not U.valid(p.target) then p.target = nil end
  for key, recipe in pairs(p.choices) do
    if not U.valid(key) or not I.recipe(recipe) then p.choices[key] = nil end
  end
  for recipe, machine in pairs(p.machines) do
    if not prototypes.recipe[recipe] or not prototypes.entity[machine] then p.machines[recipe] = nil end
  end
  for machine, fuel in pairs(p.fuels) do
    if not prototypes.entity[machine] or not prototypes.item[fuel] then p.fuels[machine] = nil end
  end
  for i = #p.variants, 1, -1 do
    local v = p.variants[i]
    if not (v.plan and v.plan.target and U.valid(v.plan.target)) then table.remove(p.variants, i) end
  end
end

function G.sanitize(player)
  local ps = G.player_state(player)
  for key in pairs(ps.have) do if not U.valid(key) then ps.have[key] = nil end end
  for _, p in ipairs(ps.projects) do sanitize_project(p) end
end

-- Small builders ------------------------------------------------------------

local function titlebar(frame, caption, close_action, extra)
  local bar = frame.add { type = "flow", direction = "horizontal" }
  bar.drag_target = frame
  bar.style.horizontal_spacing = 8
  bar.add { type = "label", caption = caption, style = "frame_title", ignored_by_interaction = true }
  local filler = bar.add { type = "empty-widget", style = "draggable_space_header", ignored_by_interaction = true }
  filler.style.horizontally_stretchable = true
  filler.style.height = 24
  if extra then extra(bar) end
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

local function small_button(parent, key, tags, number, tooltip, style)
  local b = parent.add { type = "sprite-button", sprite = key, style = style or "slot_button", tags = tags,
    number = number, tooltip = tooltip }
  b.style.size = 28
  return b
end

local function item_row(parent, key, amount, tags, style, toggled, note)
  local row = parent.add { type = "flow", direction = "horizontal" }
  row.style.vertical_align = "center"
  local b = small_button(row, key, tags or { rp = "node", key = key }, nil, U.name(key), style)
  b.toggled = toggled == true
  row.add { type = "label", caption = { "recipe-planner.item-amount", U.name(key), U.number(amount) } }
  if note then
    local l = row.add { type = "label", caption = note }
    l.style.font_color = { 0.65, 0.65, 0.65 }
  end
  return row
end

local function sorted_by_amount(map)
  return U.sorted_keys(map, function(a, b)
    if map[a] ~= map[b] then return map[a] > map[b] end
    return a < b
  end)
end

local function project_caption(p, index)
  if p.target then return { "", U.rich(p.target), " ", U.name(p.target) } end
  return { "recipe-planner.project-empty", index }
end

-- Totals --------------------------------------------------------------------

local function totals(parent, result, p)
  parent.clear()
  if not next(result.nodes) then return end
  local rate = p.mode == "rate"

  -- Everything the chain takes in, whatever the reason it stops there.
  local inputs, kind = {}, {}
  for _, source in ipairs { { result.raw, "raw" }, { result.have, "have" }, { result.open, "open" } } do
    for key, amount in pairs(source[1]) do
      inputs[key] = (inputs[key] or 0) + amount
      kind[key] = source[2]
    end
  end
  heading(parent, rate and { "recipe-planner.total-inputs" } or { "recipe-planner.total-inputs-ratio", U.rich(p.target), U.number(result.nodes[p.target].amount) })
  for _, key in ipairs(sorted_by_amount(inputs)) do
    local k = kind[key]
    item_row(parent, key, inputs[key], { rp = "node", key = key }, k == "open" and "yellow_slot_button" or nil, k == "have",
      k ~= "raw" and { "recipe-planner.input-" .. k } or nil)
  end
  heading(parent, { "recipe-planner.results" })
  item_row(parent, p.target, result.nodes[p.target].amount, { rp = "node", key = p.target })
  if next(result.byproducts) then
    for _, key in ipairs(sorted_by_amount(result.byproducts)) do
      item_row(parent, key, result.byproducts[key], { rp = "focus", key = key })
    end
  end
  if next(result.cycles) then
    heading(parent, { "recipe-planner.total-cycles" })
    for _, key in ipairs(sorted_by_amount(result.cycles)) do
      item_row(parent, key, result.cycles[key], { rp = "node", key = key })
    end
  end

  heading(parent, { "recipe-planner.total-machines" })
  local machines = {}
  for _, key in ipairs(result.order) do
    local n = result.nodes[key]
    if n.machine then
      machines[n.machine] = (machines[n.machine] or 0) + (rate and n.machine_count or n.machine_seconds)
    end
  end
  if rate then
    parent.add { type = "label", caption = { "recipe-planner.machine-time", U.number(result.machine_seconds), U.number(p.seconds) } }
  else
    parent.add { type = "label", caption = { "recipe-planner.machine-time-ratio", U.number(result.machine_seconds) } }
  end
  for _, name in ipairs(sorted_by_amount(machines)) do
    local value = rate and U.number(machines[name]) or { "recipe-planner.seconds-value", U.number(machines[name]) }
    parent.add { type = "label", caption = { "", "[entity=", name, "] ", { "recipe-planner.item-amount", prototypes.entity[name].localised_name, value } } }
  end

  heading(parent, { "recipe-planner.total-energy" })
  local any = false
  if result.electric > 0 then
    any = true
    if rate then
      parent.add { type = "label", caption = { "recipe-planner.electric", U.joules(result.electric), U.watts(result.electric / p.seconds) } }
    else
      parent.add { type = "label", caption = { "recipe-planner.electric-ratio", U.joules(result.electric) } }
    end
  end
  for _, fuel in ipairs(sorted_by_amount(result.fuel)) do
    any = true
    item_row(parent, U.key("item", fuel), result.fuel[fuel], { rp = "node", key = U.key("item", fuel) })
  end
  for energy_kind, joules in pairs(result.other_energy) do
    any = true
    parent.add { type = "label", caption = { "recipe-planner.energy-" .. energy_kind, U.joules(joules) } }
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

local function tree(parent, result, rate)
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
      tags = { rp = "node", key = key }, tooltip = Sankey.tooltip({ key = key, kind = n.kind, data = n }, rate) }
    b.style.size = 32
    line.add { type = "label", caption = { "", U.name(key), "  [font=default-bold]", U.number(amount), "[/font]" } }
    local detail
    local share = n.amount > 0 and amount / n.amount or 0
    if n.kind == "expanded" then
      detail = "[recipe=" .. n.recipe .. "] ×" .. U.number(n.crafts * share)
      if n.machine then
        detail = detail .. "   [entity=" .. n.machine .. "]" .. (rate and (" ×" .. U.number(n.machine_count * share)) or "")
      end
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
    for _, e in ipairs(children[key] or {}) do row(e.from, e.amount * share, depth + 1) end
  end
  row(result.target, result.nodes[result.target].amount, 0)
end

-- Comparison ----------------------------------------------------------------

-- Two routes are the same when they solve to the same recipes, machines and fuels,
-- whatever explicit-but-default settings either one stored.
local function route_signature(result)
  local parts = {}
  for _, key in ipairs(result.order) do
    local n = result.nodes[key]
    parts[#parts + 1] = key .. "=" .. n.kind .. ":" .. (n.recipe or "") .. ":" .. (n.machine or "")
  end
  for _, fuel in ipairs(U.sorted_keys(result.fuel)) do parts[#parts + 1] = "fuel=" .. fuel end
  return table.concat(parts, ";")
end

local function variant_plan(v, ps, current_plan)
  -- Every variant is solved for the current amount, so the routes compare like for like.
  local plan = U.copy(v.plan)
  plan.have = ps.have
  if plan.target == current_plan.target then plan.amount, plan.seconds = current_plan.amount, current_plan.seconds end
  return plan
end

local function matching_variant(player, p, ps, current_plan, current)
  local signature = route_signature(current)
  for i, v in ipairs(p.variants) do
    if v.plan.target == current_plan.target
      and route_signature(Chain.solve(variant_plan(v, ps, current_plan), player.force)) == signature then
      return i
    end
  end
end

local function compare(parent, player, p, ps, current_plan, current)
  parent.clear()
  local same = matching_variant(player, p, ps, current_plan, current)
  local columns = {}
  if not same then
    columns[1] = { name = { "recipe-planner.current" }, metrics = Chain.metrics(current), recipe = p.choices[p.target] }
  end
  for i, v in ipairs(p.variants) do
    local plan = variant_plan(v, ps, current_plan)
    columns[#columns + 1] = { name = i == same and { "recipe-planner.variant-current", v.name } or v.name,
      metrics = Chain.metrics(Chain.solve(plan, player.force)), index = i, recipe = plan.choices[plan.target] }
  end
  if #p.variants == 0 then
    parent.add { type = "label", caption = { "recipe-planner.no-variants" } }
    return
  end
  parent.add { type = "label", caption = { "recipe-planner.compare-for", U.rich(current_plan.target), U.number(current_plan.amount) } }
  local t = parent.add { type = "table", column_count = #columns + 1, draw_horizontal_lines = true, draw_vertical_lines = true }
  t.style.horizontal_spacing = 12
  t.add { type = "label", caption = "" }
  for _, c in ipairs(columns) do
    local head = t.add { type = "flow", direction = "vertical" }
    head.add { type = "label", caption = c.name }.style.font = "default-bold"
    if c.recipe then head.add { type = "label", caption = "[recipe=" .. c.recipe .. "]" } end
    if c.index then
      local buttons = head.add { type = "flow", direction = "horizontal" }
      buttons.style.horizontal_spacing = 2
      local left = buttons.add { type = "sprite-button", style = "tool_button", sprite = "utility/left_arrow",
        tooltip = { "recipe-planner.move-left" }, tags = { rp = "move_variant", index = c.index, delta = -1 } }
      left.enabled = c.index > 1
      local right = buttons.add { type = "sprite-button", style = "tool_button", sprite = "utility/right_arrow",
        tooltip = { "recipe-planner.move-right" }, tags = { rp = "move_variant", index = c.index, delta = 1 } }
      right.enabled = c.index < #p.variants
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
      local label = t.add { type = "label", caption = v and v ~= 0 and (format or U.number)(v) or "-" }
      if lower_is_better and v and best and v == best then label.style.font_color = { 0.5, 0.9, 0.5 } end
    end
  end
  local function keyed(field, caption_prefix, lower_is_better)
    local keys = {}
    for _, c in ipairs(columns) do for k in pairs(c.metrics[field]) do keys[k] = true end end
    for _, k in ipairs(U.sorted_keys(keys)) do
      local values = {}
      -- An input a route does not use costs it nothing: zero, not missing.
      for i, c in ipairs(columns) do values[i] = c.metrics[field][k] or 0 end
      metric_row({ "", caption_prefix, U.rich(k), " ", U.name(k) }, values, lower_is_better)
    end
  end
  local function section(caption)
    local label = t.add { type = "label", caption = caption }
    label.style.font = "default-bold"
    label.style.font_color = { 1, 0.85, 0.6 }
    for _ = 1, #columns do t.add { type = "empty-widget" } end
  end
  section({ "recipe-planner.total-inputs" })
  keyed("inputs", "", true)
  section({ "recipe-planner.results" })
  local produced = {}
  for i = 1, #columns do produced[i] = current_plan.amount end
  metric_row({ "", U.rich(current_plan.target), " ", U.name(current_plan.target) }, produced, false)
  keyed("byproducts", "", false)
  section({ "recipe-planner.compare-costs" })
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

local function view_button(parent, p, view)
  local b = parent.add { type = "button", caption = { "recipe-planner.view-" .. view }, tags = { rp = "view", view = view } }
  b.enabled = p.view ~= view
  b.style.minimal_width = 90
  return b
end

local function spacer(parent)
  local s = parent.add { type = "empty-widget" }
  s.style.horizontally_stretchable = true
end

local function build_main(player)
  local p, ps = G.project(player)
  local width, height = window_size(player)
  local frame = player.gui.screen.add { type = "frame", name = MAIN, direction = "vertical" }
  frame.style.width, frame.style.height = width, height
  titlebar(frame, { "recipe-planner.title" }, "close", function(bar)
    bar.add { type = "sprite-button", style = "frame_action_button", sprite = "utility/technology_white",
      toggled = p.future, tooltip = { "recipe-planner.future-tip" }, tags = { rp = "future" } }
  end)

  local projects = frame.add { type = "frame", style = "subheader_frame", direction = "horizontal" }
  projects.style.horizontally_stretchable = true
  projects.style.vertical_align = "center"
  projects.add { type = "label", caption = { "recipe-planner.project" } }.style.left_margin = 8
  local items = {}
  for i, project in ipairs(ps.projects) do items[i] = project_caption(project, i) end
  local dropdown = projects.add { type = "drop-down", items = items, selected_index = ps.active, tags = { rp = "project" } }
  dropdown.style.minimal_width = 220
  projects.add { type = "sprite-button", style = "tool_button", sprite = "utility/add", tooltip = { "recipe-planner.new-project" },
    tags = { rp = "new_project" } }
  local delete = projects.add { type = "sprite-button", style = "tool_button_red", sprite = "utility/trash",
    tooltip = { "recipe-planner.delete-project" }, tags = { rp = "delete_project" } }
  delete.enabled = #ps.projects > 1
  spacer(projects)
  for _, view in ipairs { "diagram", "tree", "compare" } do view_button(projects, p, view) end

  local bar = frame.add { type = "flow", direction = "horizontal" }
  bar.style.vertical_align = "center"
  bar.style.horizontal_spacing = 8
  bar.style.padding = { 6, 8, 6, 8 }
  bar.add { type = "label", caption = { "recipe-planner.produce" } }.style.font = "default-bold"
  local signal
  if p.target then
    local kind, name = U.split(p.target)
    signal = { type = kind, name = name }
  end
  bar.add { type = "choose-elem-button", elem_type = "signal", signal = signal, tags = { rp = "target" },
    tooltip = { "recipe-planner.pick-target" } }
  bar.add { type = "switch", switch_state = p.mode == "rate" and "right" or "left",
    left_label_caption = { "recipe-planner.mode-ratio" }, left_label_tooltip = { "recipe-planner.mode-ratio-tip" },
    right_label_caption = { "recipe-planner.mode-rate" }, right_label_tooltip = { "recipe-planner.mode-rate-tip" },
    tags = { rp = "mode" } }
  if p.mode == "rate" then
    local amount = bar.add { type = "textfield", text = tostring(p.amount), numeric = true,
      allow_decimal = true, style = "short_number_textfield", tags = { rp = "amount" } }
    amount.style.width = 70
    bar.add { type = "label", caption = { "recipe-planner.in" } }
    local seconds = bar.add { type = "textfield", text = tostring(p.seconds), numeric = true,
      allow_decimal = true, style = "short_number_textfield", tags = { rp = "seconds" } }
    seconds.style.width = 60
    bar.add { type = "label", caption = { "recipe-planner.seconds" } }
  end
  spacer(bar)
  bar.add { type = "button", caption = { "recipe-planner.save-variant" }, tooltip = { "recipe-planner.save-variant-tip" },
    tags = { rp = "save_variant" } }
  bar.add { type = "sprite-button", style = "tool_button_red", sprite = "utility/reset", tooltip = { "recipe-planner.reset" },
    tags = { rp = "reset" } }

  local body = frame.add { type = "flow", direction = "horizontal", name = "rp_body" }
  body.style.horizontal_spacing = 8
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

function G.refresh(player)
  local frame = player.gui.screen[MAIN]
  if not frame then return end
  local p, ps = G.project(player)
  local plan = plan_of(p, ps)
  local result = Chain.solve(plan, player.force)
  local content = frame.rp_body.children[1].rp_content
  local rate = p.mode == "rate"
  if p.view == "diagram" then
    Sankey.draw(player, content, result, rate)
  else
    Canvas.clear(player.index)
    content.clear()
    local pad = content.add { type = "flow", direction = "vertical" }
    pad.style.padding = 8
    if p.view == "tree" then tree(pad, result, rate) else compare(pad, player, p, ps, plan, result) end
  end
  totals(frame.rp_body.children[2].rp_totals, result, p)
end

function G.open(player, target)
  local p, ps = G.project(player)
  if target and target ~= p.target then
    -- Opening on an item reuses the project already planning it, or starts one.
    local found
    for i, project in ipairs(ps.projects) do if project.target == target then found = i end end
    if found then
      ps.active = found
    elseif p.target == nil then
      p.target = target
    else
      ps.projects[#ps.projects + 1] = new_project(target)
      ps.active = #ps.projects
    end
  end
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

function G.refresh_force(force)
  for _, player in pairs(force.players) do
    if player.gui.screen[MAIN] then G.refresh(player) end
    if player.gui.screen[PICKER] then G.open_picker(player, player.gui.screen[PICKER].tags.key) end
  end
end

-- Recipe picker -------------------------------------------------------------

local function recipe_line(parent, p, force, key, candidate)
  local info = I.recipe(candidate.name)
  local recipe = prototypes.recipe[candidate.name]
  local row = parent.add { type = "frame", style = "inside_shallow_frame", direction = "horizontal" }
  row.style.padding = 4
  row.style.horizontally_stretchable = true
  row.style.vertical_align = "center"
  local chosen = p.choices[key] == candidate.name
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
      if k == key then
        small_button(flow, k, { rp = "none" }, info.net[k], U.name(k))
      else
        small_button(flow, k, { rp = "none" }, info.net[k], { "recipe-planner.byproduct-tip", U.name(k) }, "red_slot_button")
      end
    end
  end
end

local function machine_section(parent, p, force, key)
  local recipe = p.choices[key]
  if not recipe or not I.recipe(recipe) then return end
  local machines = I.machines(recipe, force)
  if #machines == 0 then return end
  local current = p.machines[recipe]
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
    local fuel = p.fuels[current]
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
  local p, ps = G.project(player)
  local frame = player.gui.screen.add { type = "frame", name = PICKER, direction = "vertical", tags = { key = key } }
  frame.style.width = 720
  frame.style.maximal_height = 700
  titlebar(frame, { "recipe-planner.picker-title", U.rich(key), U.name(key) }, "picker_close")
  local inner = frame.add { type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" }
  inner.style.horizontally_stretchable = true

  local actions = inner.add { type = "flow", direction = "horizontal" }
  actions.style.vertical_align = "center"
  actions.style.horizontal_spacing = 12
  if key ~= p.target then
    actions.add { type = "checkbox", caption = { "recipe-planner.have" }, state = ps.have[key] == true,
      tooltip = { "recipe-planner.have-tip" }, tags = { rp = "have", key = key } }
  end
  local leaf = actions.add { type = "button", caption = { "recipe-planner.leaf" }, tooltip = { "recipe-planner.leaf-tip" },
    tags = { rp = "unpick", key = key } }
  leaf.enabled = p.choices[key] ~= nil
  if key ~= p.target then
    actions.add { type = "button", caption = { "recipe-planner.focus" }, tooltip = { "recipe-planner.focus-tip" },
      tags = { rp = "focus", key = key } }
  end

  local candidates = I.candidates(player.force, key, p.future)
  heading(inner, { "recipe-planner.recipes", #candidates })
  if #candidates == 0 then
    inner.add { type = "label", caption = I.is_raw(key) and { "recipe-planner.no-recipe-raw" } or { "recipe-planner.no-recipe" } }
  end
  local list = inner.add { type = "scroll-pane", vertical_scroll_policy = "auto" }
  list.style.maximal_height = 420
  list.style.horizontally_stretchable = true
  for _, candidate in ipairs(candidates) do recipe_line(list, p, player.force, key, candidate) end
  machine_section(inner, p, player.force, key)

  if location then frame.location = location else frame.auto_center = true end
  frame.bring_to_front()
end

-- Events --------------------------------------------------------------------

local function parse(text)
  local n = tonumber(text)
  if n and n > 0 and n < 1e12 then return n end
end

local function close_picker(player)
  if player.gui.screen[PICKER] then player.gui.screen[PICKER].destroy() end
end

function G.on_click(event)
  local element = event.element
  if not (element and element.valid) then return end
  local tags = element.tags
  local action = tags and tags.rp
  if not action then return end
  local player = game.get_player(event.player_index)
  local p, ps = G.project(player)

  if action == "close" then
    G.close(player)
  elseif action == "picker_close" then
    close_picker(player)
  elseif action == "node" then
    if event.button == defines.mouse_button_type.right and tags.key ~= p.target then
      ps.have[tags.key] = (not ps.have[tags.key]) or nil
      G.refresh(player)
    else
      G.open_picker(player, tags.key)
    end
  elseif action == "focus" then
    close_picker(player)
    G.open(player, tags.key)
  elseif action == "pick" then
    p.choices[tags.key] = tags.recipe
    G.refresh(player)
    G.open_picker(player, tags.key)
  elseif action == "unpick" then
    p.choices[tags.key] = nil
    G.refresh(player)
    G.open_picker(player, tags.key)
  elseif action == "machine" then
    p.machines[tags.recipe] = tags.machine
    G.refresh(player)
    G.open_picker(player, tags.key)
  elseif action == "fuel" then
    p.fuels[tags.machine] = tags.fuel
    G.refresh(player)
    G.open_picker(player, tags.key)
  elseif action == "future" then
    p.future = not p.future
    G.open(player)
    if player.gui.screen[PICKER] then G.open_picker(player, player.gui.screen[PICKER].tags.key) end
  elseif action == "view" then
    p.view = tags.view
    G.open(player)
  elseif action == "new_project" then
    close_picker(player)
    ps.projects[#ps.projects + 1] = new_project()
    ps.active = #ps.projects
    G.open(player)
  elseif action == "delete_project" then
    if #ps.projects > 1 then
      close_picker(player)
      table.remove(ps.projects, ps.active)
      ps.active = math.min(ps.active, #ps.projects)
      G.open(player)
    end
  elseif action == "move_variant" then
    local from, to = tags.index, tags.index + tags.delta
    if p.variants[from] and p.variants[to] then
      p.variants[from], p.variants[to] = p.variants[to], p.variants[from]
      G.refresh(player)
    end
  elseif action == "save_variant" then
    local current_plan = plan_of(p, ps)
    local same = p.target and matching_variant(player, p, ps, current_plan, Chain.solve(current_plan, player.force))
    if same then
      player.print({ "recipe-planner.variant-exists", p.variants[same].name })
    elseif p.target then
      local plan = U.copy(current_plan)
      plan.have = nil
      p.variants[#p.variants + 1] = { name = { "recipe-planner.variant-name", #p.variants + 1 }, plan = plan }
      player.print({ "recipe-planner.variant-saved", #p.variants })
      if p.view == "compare" then G.refresh(player) end
    end
  elseif action == "load_variant" then
    local v = p.variants[tags.index]
    if v then
      local plan = U.copy(v.plan)
      p.choices, p.machines, p.fuels, p.future = plan.choices, plan.machines, plan.fuels, plan.future
      p.view = "diagram"
      G.open(player)
    end
  elseif action == "delete_variant" then
    table.remove(p.variants, tags.index)
    G.refresh(player)
  elseif action == "reset" then
    p.choices, p.machines, p.fuels = {}, {}, {}
    close_picker(player)
    G.refresh(player)
  end
end

function G.on_elem_changed(event)
  local element = event.element
  if not (element and element.valid and element.tags.rp == "target") then return end
  local player = game.get_player(event.player_index)
  local p = G.project(player)
  local value = element.elem_value
  if value then
    local kind = value.type or "item"
    if kind == "item" or kind == "fluid" then p.target = U.key(kind, value.name) end
  else
    p.target = nil
  end
  close_picker(player)
  G.open(player)
end

function G.on_selection_changed(event)
  local element = event.element
  if not (element and element.valid and element.tags.rp == "project") then return end
  local player = game.get_player(event.player_index)
  local ps = G.player_state(player)
  if ps.projects[element.selected_index] then
    ps.active = element.selected_index
    close_picker(player)
    G.open(player)
  end
end

function G.on_switch_changed(event)
  local element = event.element
  if not (element and element.valid and element.tags.rp == "mode") then return end
  local player = game.get_player(event.player_index)
  G.project(player).mode = element.switch_state == "right" and "rate" or "ratio"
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
  G.project(player)[action] = value
  G.refresh(player)
end

function G.on_checked(event)
  local element = event.element
  if not (element and element.valid) then return end
  local player = game.get_player(event.player_index)
  local p, ps = G.project(player)
  if element.tags.rp == "have" then
    ps.have[element.tags.key] = element.state or nil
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
