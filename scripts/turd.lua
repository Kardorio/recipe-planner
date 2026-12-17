-- Pyanodon's TURD: each upgrade lets the player pick one option that swaps recipes,
-- unlocks recipes, replaces machines or grants machine bonuses through hidden
-- beacons. Picking an option enables and disables the recipes on the force, so the
-- unlocked list is already right; the rest is read through the interfaces Py gives
-- planners (fp-integration-pyalienlife) and its own upgrade table.
local T = {}

T.active = script.active_mods["pyalienlife"] ~= nil

local upgrades = {}
if T.active then
  local ok, t = pcall(require, "__pyalienlife__/prototypes/turd")
  if ok and type(t) == "table" and type(t[1]) == "table" then upgrades = t[1] end
end

local function effects_of(sub)
  local e = sub and sub.effects
  if type(e) == "function" then
    local ok, r = pcall(e)
    e = ok and r or nil
  end
  return type(e) == "table" and e or {}
end

-- recipe -> { master =, sub = } for recipes only a TURD option provides.
local sources
function T.source(recipe)
  if not sources then
    sources = {}
    for master, up in pairs(upgrades) do
      for sub_name, sub in pairs(up.sub_techs or {}) do
        for _, e in pairs(effects_of(sub)) do
          if not e.also_unlocked_by_techs then
            local name = (e.type == "unlock-recipe" and e.recipe) or (e.type == "recipe-replacement" and e.new)
            if name then sources[name] = { master = master, sub = sub_name } end
          end
        end
      end
    end
  end
  return sources[recipe]
end

local cache = {}
local function call(force, method)
  local iface = remote.interfaces["fp-integration-pyalienlife"]
  if not (force and iface and iface[method]) then return {} end
  local entry = cache[method]
  if entry and entry.tick == game.tick and entry.force == force.index then return entry.value end
  local value = {}
  local ok, r = pcall(remote.call, "fp-integration-pyalienlife", method, force.index)
  if ok and type(r) == "table" and r.version == 1 then
    value = r.effects or r.substitutions or {}
  end
  cache[method] = { tick = game.tick, force = force.index, value = value }
  return value
end

-- Module effects TURD grants a machine: { speed =, productivity =, consumption = }.
function T.machine_effects(force, machine)
  return call(force, "machine_effects")[machine]
end

-- Recipes the force cannot use because a TURD option replaced them -> their stand-in.
function T.recipe_substitutions(force)
  return call(force, "recipe_substitutions")
end

-- Machines the force cannot use (a TURD variant stands in, or the reverse).
function T.machine_substitutions(force)
  return call(force, "machine_substitutions")
end

function T.selection(force, master)
  local iface = remote.interfaces["pywiki_turd_page"]
  if not (iface and iface.get_turd_selection) then return nil end
  local ok, r = pcall(remote.call, "pywiki_turd_page", "get_turd_selection", force.index, master)
  return ok and type(r) == "string" and r or nil
end

return T
