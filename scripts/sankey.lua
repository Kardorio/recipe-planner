-- Lays a solved chain out as a flow diagram: inputs on the left, the target on the
-- right, ribbon thickness proportional to the amount carried.
local Canvas = require("scripts.canvas")
local U = require("scripts.util")

local S = {}

local COLUMN = 210
local BAR_W = 14
local LABEL_H = 18
local ICON = 32
-- The bar starts level with the icon, which sits just right of it: a thin bar
-- then reads as belonging to its own label, not to the next one down.
local HEAD = LABEL_H
local BLOCK = ICON + 20
local BLOCK_W = COLUMN - 75
local GAP = 28
local MARGIN = 24
local HEADER = 26
local MAX_BAR = 120
local MIN_BAR = 6
local MIN_RIBBON = 2
local BACKGROUND = { 0.14, 0.14, 0.15, 1 }

local STYLE = {
  target = "slot_button", expanded = "slot_button", raw = "slot_button",
  have = "slot_button", open = "yellow_slot_button", byproduct = "slot_button",
}

local function build(result)
  local nodes, list, links = {}, {}, {}
  local deepest = 0
  for _, key in ipairs(result.order) do deepest = math.max(deepest, result.nodes[key].depth) end
  for _, key in ipairs(result.order) do
    local n = result.nodes[key]
    local node = { id = key, key = key, data = n, kind = key == result.target and "target" or n.kind,
      col = deepest - n.depth, own = U.visual_weight(key, n.amount), ins = {}, outs = {} }
    nodes[key] = node
    list[#list + 1] = node
  end
  for _, e in ipairs(result.edges) do
    local a, b = nodes[e.from], nodes[e.to]
    if a and b then
      local l = { a = a, b = b, key = e.from, amount = e.amount, weight = U.visual_weight(e.from, e.amount) }
      links[#links + 1] = l
      a.outs[#a.outs + 1] = l
      b.ins[#b.ins + 1] = l
    end
  end
  -- Each item sits just left of its first consumer, so no ribbon has to cross the
  -- whole diagram. result.order lists consumers before producers.
  local first = deepest
  for _, key in ipairs(result.order) do
    local node = nodes[key]
    if key ~= result.target and #node.outs > 0 then
      local col = math.huge
      for _, l in ipairs(node.outs) do col = math.min(col, l.b.col - 1) end
      node.col = col
    end
    first = math.min(first, node.col)
  end
  for _, node in ipairs(list) do node.col = node.col - first end
  -- Every result of the chain shares the target's column: by-products have to leave
  -- the factory too. One that the target's own recipe makes hangs off the target.
  local target, last = nodes[result.target], deepest - first
  for _, e in ipairs(result.byproduct_edges) do
    local producer = nodes[e.from]
    if producer then
      local id = "by:" .. e.to
      local node = nodes[id]
      if not node then
        node = { id = id, key = e.to, kind = "byproduct", col = last, data = { amount = 0, recipes = {} },
          own = 0, ins = {}, outs = {} }
        nodes[id] = node
        list[#list + 1] = node
      end
      node.data.amount = node.data.amount + e.amount
      node.own = U.visual_weight(e.to, node.data.amount)
      node.data.recipes[#node.data.recipes + 1] = producer.data.recipe
      if producer == target then
        node.parent = target
      else
        local l = { a = producer, b = node, key = e.to, amount = e.amount, weight = U.visual_weight(e.to, e.amount) }
        links[#links + 1] = l
        producer.outs[#producer.outs + 1] = l
        node.ins[#node.ins + 1] = l
      end
    end
  end
  return nodes, list, links, deepest - first
end

local function sizes(list, links)
  local heaviest = 0
  for _, node in ipairs(list) do heaviest = math.max(heaviest, node.own) end
  for _, l in ipairs(links) do heaviest = math.max(heaviest, l.weight) end
  local scale = heaviest > 0 and MAX_BAR / heaviest or 1
  for _, l in ipairs(links) do l.thickness = math.max(MIN_RIBBON, l.weight * scale) end
  for _, node in ipairs(list) do
    local ins, outs = 0, 0
    for _, l in ipairs(node.ins) do ins = ins + l.thickness end
    for _, l in ipairs(node.outs) do outs = outs + l.thickness end
    node.bar = math.max(MIN_BAR, node.own * scale, ins, outs)
    node.height = HEAD + math.max(node.bar, BLOCK)
  end
end

local function centre(node) return node.y + HEAD + node.bar / 2 end

local function stack(columns)
  local tallest = 0
  for _, column in pairs(columns) do
    local y = MARGIN + HEADER
    for _, node in ipairs(column) do
      node.y = y
      y = y + node.height + GAP
    end
    tallest = math.max(tallest, y)
  end
  return tallest
end

-- A few barycentre sweeps keep connected nodes level and cut ribbon crossings.
local function order(columns, last)
  stack(columns)
  local function sweep(col, use_ins)
    local column = columns[col]
    if not column then return end
    for _, node in ipairs(column) do
      if node.kind == "target" then
        node.rank = -math.huge
      elseif not node.parent or #node.ins > 0 then
        local sum, weight = 0, 0
        for _, l in ipairs(use_ins and node.ins or node.outs) do
          local other = use_ins and l.a or l.b
          sum = sum + centre(other) * l.thickness
          weight = weight + l.thickness
        end
        node.rank = weight > 0 and sum / weight or centre(node)
      end
    end
    for i, node in ipairs(column) do
      if node.parent and #node.ins == 0 then node.rank = -1e12 + i end
    end
    table.sort(column, function(a, b)
      if a.rank ~= b.rank then return a.rank < b.rank end
      return a.id < b.id
    end)
    stack(columns)
  end
  for _ = 1, 8 do
    for col = last - 1, 0, -1 do sweep(col, false) end
    for col = 1, last do sweep(col, true) end
  end
  return stack(columns)
end

local function ports(list)
  for _, node in ipairs(list) do
    table.sort(node.outs, function(p, q) return centre(p.b) < centre(q.b) end)
    table.sort(node.ins, function(p, q) return centre(p.a) < centre(q.a) end)
    local top = node.y + HEAD
    local offset = 0
    for _, l in ipairs(node.outs) do l.ya = top + offset; offset = offset + l.thickness end
    offset = 0
    for _, l in ipairs(node.ins) do l.yb = top + offset; offset = offset + l.thickness end
  end
end

local function place(e, x, y, w, h)
  local s = e.style
  s.width, s.height = w, h
  s.left_margin, s.right_margin = x, 0
  s.top_margin, s.bottom_margin = y, -(y + h)
end

local function subtitle(node, rate)
  local n = node.data
  if node.kind == "byproduct" then
    local icons = ""
    for _, recipe in ipairs(n.recipes) do icons = icons .. "[recipe=" .. recipe .. "]" end
    return { "recipe-planner.kind-byproduct", icons }
  end
  if n.kind == "expanded" then
    local text = "[recipe=" .. n.recipe .. "]"
    if n.machine then
      text = text .. " [entity=" .. n.machine .. "]" .. (rate and (" ×" .. U.number(n.machine_count)) or "")
    end
    return text .. (n.locked and " [img=utility/warning_icon]" or "")
  end
  return { "recipe-planner.kind-" .. n.kind }
end

function S.tooltip(node, rate)
  local n = node.data
  local lines = { "", { "recipe-planner.tip-amount", U.name(node.key), U.number(n.amount) } }
  if node.kind == "byproduct" then return lines end
  if n.kind == "expanded" then
    lines[#lines + 1] = { "", "\n", { "recipe-planner.tip-recipe", "[recipe=" .. n.recipe .. "]", prototypes.recipe[n.recipe].localised_name, U.number(n.crafts) } }
    if n.machine then
      lines[#lines + 1] = { "", "\n", rate and { "recipe-planner.tip-machine", "[entity=" .. n.machine .. "]", U.number(n.machine_count) }
        or { "recipe-planner.tip-machine-ratio", "[entity=" .. n.machine .. "]", U.number(n.machine_seconds) } }
    end
    local e = n.effects
    if e and (e.productivity ~= 0 or e.speed ~= 0) then
      lines[#lines + 1] = { "", "\n", { e.turd and "recipe-planner.tip-effects-turd" or "recipe-planner.tip-effects",
        U.number(e.productivity * 100), U.number(e.speed * 100) } }
    end
    if n.tech then
      lines[#lines + 1] = { "", "\n", { "recipe-planner.tip-tech", "[technology=" .. n.tech .. "]" } }
    end
    if n.turd then
      lines[#lines + 1] = { "", "\n", { "recipe-planner.turd-choice", "[technology=" .. n.turd.master .. "]", { "technology-name." .. n.turd.sub } } }
    end
    -- A localised string takes at most 20 parameters.
    for key, amount in pairs(n.cycle_inputs or {}) do
      if #lines >= 16 then break end
      lines[#lines + 1] = { "", "\n", { "recipe-planner.tip-cycle", U.rich(key), U.number(amount) } }
    end
  end
  lines[#lines + 1] = { "", "\n\n", { "recipe-planner.tip-node-controls" } }
  return lines
end

function S.draw(player, parent, result, rate)
  parent.clear()
  if not next(result.nodes) then
    Canvas.clear(player.index)
    parent.add { type = "label", caption = { "recipe-planner.empty" } }
    return
  end
  local nodes, list, links, last = build(result)
  sizes(list, links)
  local columns = {}
  for _, node in ipairs(list) do
    columns[node.col] = columns[node.col] or {}
    table.insert(columns[node.col], node)
  end
  for col = 0, last do columns[col] = columns[col] or {} end
  local height = order(columns, last) + MARGIN
  for _, node in ipairs(list) do node.x = MARGIN + node.col * COLUMN end
  ports(list)
  local width = MARGIN * 2 + last * COLUMN + 200

  local P = Canvas.begin(player, width, height, BACKGROUND)
  local divider = MARGIN + last * COLUMN - 28
  if last > 0 then P.line(divider, MARGIN - 8, divider, height - 8, { 0.45, 0.45, 0.48, 1 }, 2) end
  for _, l in ipairs(links) do
    P.ribbon(l.a.x + BAR_W, l.ya, l.b.x, l.yb, l.thickness, U.tint(U.color(l.key), 0.5))
  end
  for _, node in ipairs(list) do
    if node.parent then
      local x, top, bottom = node.x - 6, node.parent.y + HEAD + node.parent.bar, node.y + HEAD
      local colour = U.tint(U.color(node.key), 0.9)
      P.line(x, top - 2, x, bottom + 3, colour, 2)
      P.line(x, top - 2, node.x, top - 2, colour, 2)
      P.line(x, bottom + 2, node.x, bottom + 2, colour, 2)
    end
    P.rect(node.x + BAR_W, node.y + HEAD, BLOCK_W, BLOCK, { 0.1, 0.1, 0.11, 0.6 })
    P.rect(node.x, node.y + HEAD, BAR_W, node.bar, U.tint(U.color(node.key), 1))
    if node.data.cycle_inputs and next(node.data.cycle_inputs) then
      P.line(node.x - 6, node.y + HEAD, node.x - 6, node.y + HEAD + node.bar, { 0.9, 0.3, 0.3, 1 }, 2, true)
    end
  end

  local canvas = parent.add { type = "flow", direction = "vertical", name = "rp_canvas" }
  canvas.style.vertical_spacing = 0
  canvas.style.width, canvas.style.height = width, height
  local camera = Canvas.camera(canvas, player, P)
  place(camera, 0, 0, width, height)

  local header = canvas.add { type = "label", caption = { "recipe-planner.results" }, ignored_by_interaction = true }
  header.style.font = "default-large-bold"
  header.style.font_color = { 1, 0.85, 0.6 }
  place(header, MARGIN + last * COLUMN, MARGIN - 8, COLUMN, 24)
  for _, node in ipairs(list) do
    local name = canvas.add { type = "label", caption = U.name(node.key), ignored_by_interaction = true }
    name.style.font = "default-bold"
    name.style.font_color = { 0.9, 0.9, 0.9 }
    place(name, node.x, node.y, COLUMN - 30, LABEL_H)

    local cycle = node.data.cycle_inputs and next(node.data.cycle_inputs)
    local button = canvas.add {
      type = "sprite-button", sprite = node.key,
      style = cycle and "red_slot_button" or STYLE[node.kind] or "slot_button",
      tooltip = S.tooltip(node, rate),
      tags = { rp = node.kind == "byproduct" and "focus" or "node", key = node.key },
      toggled = node.kind == "have",
    }
    place(button, node.x + BAR_W + 4, node.y + LABEL_H + 2, ICON, ICON)

    local amount = canvas.add { type = "label", caption = U.number(node.data.amount), ignored_by_interaction = true }
    amount.style.font = "default-bold"
    place(amount, node.x + BAR_W + ICON + 10, node.y + LABEL_H + 1, BLOCK_W - ICON - 12, 17)
    local sub = canvas.add { type = "label", caption = subtitle(node, rate), ignored_by_interaction = true }
    sub.style.font = "default-small"
    sub.style.font_color = { 0.7, 0.7, 0.7 }
    place(sub, node.x + BAR_W + ICON + 10, node.y + LABEL_H + 18, BLOCK_W - ICON - 12, 17)
  end
end

return S
