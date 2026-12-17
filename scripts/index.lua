-- Prototype index, rebuilt lazily: prototypes are identical on every peer, so the
-- cache never needs to live in storage.
local T = require("scripts.turd")
local U = require("scripts.util")

local I = {}
local cache

local EPSILON = 1e-9
local CRAFTERS = { "assembling-machine", "furnace", "rocket-silo" }

local function expected_amount(p)
  local amount = p.amount or ((p.amount_min or 0) + (p.amount_max or 0)) / 2
  local probability = p.independent_probability or 1
  if p.shared_probability then
    probability = probability * (p.shared_probability.max - p.shared_probability.min)
  end
  return (amount + (p.extra_count_fraction or 0)) * probability
end

local function is_barrel(name)
  return name == "barrel" or name:sub(-7) == "-barrel"
end

local function is_noise(recipe)
  if recipe.hidden or recipe.parameter then return true end
  if recipe.name:sub(-10) == "-recycling" then return true end
  for _, category in pairs(recipe.categories) do
    if category:find("recycling", 1, true) then return true end
  end
  local subgroup = recipe.subgroup and recipe.subgroup.name
  if subgroup == "fill-barrel" or subgroup == "empty-barrel" then return true end
  -- Barrelling recipes from other mods: one fluid, one barrel, nothing else of note.
  local fluid, barrel, count = false, false, 0
  for _, list in pairs { recipe.ingredients, recipe.products } do
    for _, entry in pairs(list) do
      count = count + 1
      if entry.type == "fluid" then fluid = true elseif is_barrel(entry.name) then barrel = true end
    end
  end
  return fluid and barrel and count <= 4
end

local function build()
  local unlocked_by = {}
  for name, tech in pairs(prototypes.technology) do
    for _, effect in pairs(tech.effects or {}) do
      if effect.type == "unlock-recipe" then
        local list = unlocked_by[effect.recipe] or {}
        list[#list + 1] = name
        unlocked_by[effect.recipe] = list
      end
    end
  end

  local recipes, producers = {}, {}
  for name, recipe in pairs(prototypes.recipe) do
    if not is_noise(recipe) then
      local net, inputs, outputs, productive = {}, {}, {}, {}
      for _, ingredient in pairs(recipe.ingredients) do
        local k = U.key(ingredient.type, ingredient.name)
        inputs[k] = (inputs[k] or 0) + ingredient.amount
        net[k] = (net[k] or 0) - ingredient.amount
      end
      for _, product in pairs(recipe.products) do
        local amount = expected_amount(product)
        if amount > 0 then
          local k = U.key(product.type, product.name)
          outputs[k] = (outputs[k] or 0) + amount
          net[k] = (net[k] or 0) + amount
          local ignored = (product.ignored_by_productivity or 0) * (product.independent_probability or 1)
          productive[k] = (productive[k] or 0) + math.max(0, amount - ignored)
        end
      end
      if next(outputs) then
        local info = {
          name = name,
          net = net,
          inputs = inputs,
          outputs = outputs,
          productive = productive,
          allowed = recipe.allowed_effects,
          max_productivity = recipe.maximum_productivity,
          energy = recipe.energy,
          categories = recipe.categories,
          reachable = recipe.enabled or unlocked_by[name] ~= nil or T.source(name) ~= nil,
          techs = unlocked_by[name] or {},
        }
        recipes[name] = info
        for k, amount in pairs(net) do
          if amount > EPSILON then
            local list = producers[k] or {}
            list[#list + 1] = name
            producers[k] = list
          end
        end
      end
    end
  end

  local raw = {}
  for _, entity in pairs(prototypes.get_entity_filtered { { filter = "type", type = "resource" } }) do
    local mineable = entity.mineable_properties
    for _, product in pairs(mineable and mineable.products or {}) do
      raw[U.key(product.type, product.name)] = true
    end
  end
  for _, tile in pairs(prototypes.tile) do
    if tile.fluid then raw[U.key("fluid", tile.fluid.name)] = true end
  end

  local by_category = {}
  local filters = {}
  for _, kind in ipairs(CRAFTERS) do filters[#filters + 1] = { filter = "type", type = kind, mode = "or" } end
  for name, entity in pairs(prototypes.get_entity_filtered(filters)) do
    if not entity.hidden and entity.items_to_place_this and #entity.items_to_place_this > 0 then
      for category in pairs(entity.crafting_categories or {}) do
        local list = by_category[category] or {}
        list[#list + 1] = name
        by_category[category] = list
      end
    end
  end
  for _, list in pairs(by_category) do
    table.sort(list, function(a, b)
      local sa = prototypes.entity[a].get_crafting_speed() or 0
      local sb = prototypes.entity[b].get_crafting_speed() or 0
      if sa ~= sb then return sa > sb end
      return a < b
    end)
  end

  local fuels = {}
  for name, item in pairs(prototypes.item) do
    if item.fuel_value and item.fuel_value > 0 and not item.hidden then
      for _, category in pairs(item.fuel_categories or {}) do
        local list = fuels[category] or {}
        list[#list + 1] = name
        fuels[category] = list
      end
    end
  end
  for _, list in pairs(fuels) do
    table.sort(list, function(a, b) return prototypes.item[a].fuel_value < prototypes.item[b].fuel_value end)
  end

  return { recipes = recipes, producers = producers, raw = raw, by_category = by_category, fuels = fuels }
end

function I.get()
  if not cache then cache = build() end
  return cache
end

function I.reset() cache = nil end

function I.recipe(name) return I.get().recipes[name] end

function I.is_raw(key) return I.get().raw[key] == true end

function I.enabled(force, recipe)
  local r = force.recipes[recipe]
  return r ~= nil and r.enabled
end

-- Recipes that produce key, unlocked ones first; future ones only on request.
-- A recipe a TURD option swapped out is gone for good: its stand-in replaces it.
local function swapped_out(force, name)
  return T.recipe_substitutions(force)[name] ~= nil and not T.source(name)
end

function I.candidates(force, key, future)
  local list = {}
  for _, name in ipairs(I.get().producers[key] or {}) do
    local info = I.get().recipes[name]
    local enabled = I.enabled(force, name)
    if enabled or (future and info.reachable and not swapped_out(force, name)) then
      list[#list + 1] = { name = name, enabled = enabled }
    end
  end
  table.sort(list, function(a, b)
    if a.enabled ~= b.enabled then return a.enabled end
    local oa, ob = prototypes.recipe[a.name].order, prototypes.recipe[b.name].order
    if oa ~= ob then return oa < ob end
    return a.name < b.name
  end)
  return list
end

function I.has_candidates(force, key, future)
  for _, name in ipairs(I.get().producers[key] or {}) do
    if I.enabled(force, name) or (future and I.get().recipes[name].reachable and not swapped_out(force, name)) then
      return true
    end
  end
  return false
end

-- The TURD option that would give this recipe, when no research does.
function I.missing_turd(force, recipe)
  if I.enabled(force, recipe) then return nil end
  return T.source(recipe)
end

function I.missing_tech(force, recipe)
  local info = I.recipe(recipe)
  if not info or I.enabled(force, recipe) then return nil end
  local fallback
  for _, name in ipairs(info.techs) do
    local tech = force.technologies[name]
    if tech and not tech.researched then
      if tech.enabled then return name end
      fallback = fallback or name
    end
  end
  return fallback
end

local function machine_available(force, name)
  for _, place in pairs(prototypes.entity[name].items_to_place_this or {}) do
    for _, recipe in ipairs(I.get().producers[U.key("item", place.name)] or {}) do
      if I.enabled(force, recipe) then return true end
    end
  end
  return false
end

function I.machines(recipe, force)
  local info = I.recipe(recipe)
  local unusable = force and T.machine_substitutions(force) or {}
  local seen, list = {}, {}
  for _, category in pairs(info and info.categories or {}) do
    for _, name in ipairs(I.get().by_category[category] or {}) do
      local fixed = prototypes.entity[name].fixed_recipe
      if not seen[name] and not unusable[name] and (not fixed or fixed.name == recipe) then
        seen[name] = true
        list[#list + 1] = name
      end
    end
  end
  table.sort(list, function(a, b)
    local sa = prototypes.entity[a].get_crafting_speed() or 0
    local sb = prototypes.entity[b].get_crafting_speed() or 0
    if sa ~= sb then return sa > sb end
    return a < b
  end)
  return list
end

function I.default_machine(force, recipe)
  local list = I.machines(recipe, force)
  for _, name in ipairs(list) do
    if machine_available(force, name) then return name end
  end
  return list[1]
end

-- Built-in bonus of the machine plus what TURD grants it, limited to what the recipe
-- allows.
function I.effects(force, machine, recipe)
  local e = { speed = 0, productivity = 0, consumption = 0 }
  local proto = prototypes.entity[machine]
  local base = proto.effect_receiver and proto.effect_receiver.base_effect
  local turd = T.machine_effects(force, machine)
  for _, source in pairs { base or {}, turd or {} } do
    for k in pairs(e) do e[k] = e[k] + (source[k] or 0) end
  end
  local info = I.recipe(recipe)
  local allowed = info and info.allowed
  if allowed then
    if allowed.productivity == false then e.productivity = 0 end
    if allowed.speed == false then e.speed = 0 end
    if allowed.consumption == false then e.consumption = 0 end
  end
  if info and info.max_productivity then e.productivity = math.min(e.productivity, info.max_productivity) end
  e.productivity = math.max(0, e.productivity)
  e.turd = turd ~= nil
  return e
end

function I.fuels(machine)
  local burner = prototypes.entity[machine].burner_prototype
  local seen, list = {}, {}
  for category in pairs(burner and burner.fuel_categories or {}) do
    for _, name in ipairs(I.get().fuels[category] or {}) do
      if not seen[name] then seen[name] = true; list[#list + 1] = name end
    end
  end
  return list
end

function I.default_fuel(machine)
  local list = I.fuels(machine)
  for _, name in ipairs(list) do if name == "coal" then return name end end
  for _, name in ipairs(list) do if I.is_raw(U.key("item", name)) then return name end end
  return list[#list]
end

return I
