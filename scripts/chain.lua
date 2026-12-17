-- Solves one production chain: from the chosen recipe of each item, works out how
-- much of everything flows, what it costs, and what is left over. No linear solver:
-- by-products are reported, never credited back.
local I = require("scripts.index")
local U = require("scripts.util")

local C = {}

local EPSILON = 1e-9

local function expansion(plan, key)
  if key ~= plan.target and plan.have[key] then return nil end
  local recipe = plan.choices[key]
  local info = recipe and I.recipe(recipe)
  if not info or (info.net[key] or 0) <= EPSILON then return nil end
  return info
end

local function energy_of(plan, machine_name, seconds, consumption)
  local machine = prototypes.entity[machine_name]
  local usage = (machine.energy_usage or 0) * consumption
  local electric = machine.electric_energy_source_prototype
  if electric then
    return { kind = "electric", joules = seconds * 60 * (usage + (electric.drain or 0)) }
  end
  local burner = machine.burner_prototype
  if burner then
    local joules = seconds * 60 * usage / (burner.effectivity > 0 and burner.effectivity or 1)
    local fuel = plan.fuels[machine_name]
    if not (fuel and prototypes.item[fuel]) then fuel = I.default_fuel(machine_name) end
    local value = fuel and prototypes.item[fuel].fuel_value or 0
    return { kind = "burner", joules = joules, fuel = fuel, fuel_count = value > 0 and joules / value or nil }
  end
  local kind = machine.fluid_energy_source_prototype and "fluid"
    or machine.heat_energy_source_prototype and "heat" or "void"
  return { kind = kind, joules = seconds * 60 * usage }
end

function C.solve(plan, force)
  local result = {
    target = plan.target, nodes = {}, order = {}, edges = {}, byproduct_edges = {},
    raw = {}, have = {}, open = {}, cycles = {}, byproducts = {},
    electric = 0, fuel = {}, other_energy = {}, machine_seconds = 0, techs = {}, turds = {},
  }
  if not (plan.target and U.valid(plan.target)) then return result end

  -- Depth-first pass: post-order gives producers before consumers; a back edge is a
  -- loop (catalysts, recycled water...) and is cut there.
  local state, post, cut = {}, {}, {}
  local function visit(key)
    state[key] = 1
    local info = expansion(plan, key)
    if info then
      for ingredient, amount in pairs(info.net) do
        if amount < -EPSILON then
          if state[ingredient] == 1 then
            cut[key .. "\n" .. ingredient] = true
          elseif not state[ingredient] then
            visit(ingredient)
          end
        end
      end
    end
    state[key] = 2
    post[#post + 1] = key
  end
  visit(plan.target)

  local demand = { [plan.target] = plan.amount }
  local depth = { [plan.target] = 0 }
  for i = #post, 1, -1 do
    local key = post[i]
    local amount = demand[key] or 0
    local info = expansion(plan, key)
    local node = { key = key, amount = amount, depth = depth[key] or 0, cycle_inputs = {} }
    result.nodes[key] = node
    result.order[#result.order + 1] = key
    if info then
      local machine = plan.machines[info.name]
      if not (machine and prototypes.entity[machine]) then machine = I.default_machine(force, info.name) end
      local effects = machine and I.effects(force, machine, info.name)
        or { speed = 0, productivity = 0, consumption = 0 }
      local net = {}
      for k, n in pairs(info.net) do net[k] = n + effects.productivity * (info.productive[k] or 0) end
      local crafts = amount / net[key]
      node.kind = "expanded"
      node.recipe = info.name
      node.crafts = crafts
      node.effects = effects
      node.locked = not I.enabled(force, info.name)
      if node.locked then
        local tech = I.missing_tech(force, info.name)
        if tech then result.techs[tech] = true; node.tech = tech end
        local turd = I.missing_turd(force, info.name)
        if turd then result.turds[turd.sub] = turd.master; node.turd = turd end
      end
      if machine then
        local speed = (prototypes.entity[machine].get_crafting_speed() or 1) * math.max(0.2, 1 + effects.speed)
        local seconds = crafts * info.energy / (speed > 0 and speed or 1)
        node.machine = machine
        node.machine_seconds = seconds
        node.machine_count = seconds / plan.seconds
        node.energy = energy_of(plan, machine, seconds, math.max(0.2, 1 + effects.consumption))
        result.machine_seconds = result.machine_seconds + seconds
        local energy = node.energy
        if energy.kind == "electric" then
          result.electric = result.electric + energy.joules
        elseif energy.kind == "burner" and energy.fuel and energy.fuel_count then
          result.fuel[energy.fuel] = (result.fuel[energy.fuel] or 0) + energy.fuel_count
        elseif energy.kind ~= "void" then
          result.other_energy[energy.kind] = (result.other_energy[energy.kind] or 0) + energy.joules
        end
      end
      for other, n in pairs(net) do
        if n < -EPSILON then
          local flow = crafts * -n
          if cut[key .. "\n" .. other] then
            node.cycle_inputs[other] = flow
            result.cycles[other] = (result.cycles[other] or 0) + flow
          else
            demand[other] = (demand[other] or 0) + flow
            depth[other] = math.max(depth[other] or 0, node.depth + 1)
            result.edges[#result.edges + 1] = { from = other, to = key, amount = flow }
          end
        elseif n > EPSILON and other ~= key then
          local flow = crafts * n
          result.byproducts[other] = (result.byproducts[other] or 0) + flow
          result.byproduct_edges[#result.byproduct_edges + 1] = { from = key, to = other, amount = flow }
        end
      end
    elseif key ~= plan.target and plan.have[key] then
      node.kind = "have"
      result.have[key] = amount
    elseif I.is_raw(key) then
      node.kind = "raw"
      result.raw[key] = amount
    else
      node.kind = I.has_candidates(force, key, plan.future) and "open" or "raw"
      if node.kind == "open" then result.open[key] = amount else result.raw[key] = amount end
    end
  end
  return result
end

-- Plain numbers for side-by-side comparison of saved variants.
function C.metrics(result)
  local inputs = {}
  for _, source in pairs { result.raw, result.have, result.open } do
    for k, v in pairs(source) do inputs[k] = (inputs[k] or 0) + v end
  end
  local m = { inputs = inputs, byproducts = result.byproducts,
    fuel = result.fuel, electric = result.electric, machine_seconds = result.machine_seconds,
    techs = 0 }
  for _ in pairs(result.techs) do m.techs = m.techs + 1 end
  for _ in pairs(result.turds) do m.techs = m.techs + 1 end
  return m
end

return C
