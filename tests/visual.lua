-- Appended to control.lua by tests/visual.py: drives the real GUI in a standalone
-- client, checks the solver's numbers and takes screenshots. A screenshot shows the
-- state at the end of its tick, so each step acts first and shoots on a later tick.
local G = require("scripts.gui")
local Chain = require("scripts.chain")

local function near(a, b) return a and math.abs(a - b) < 1e-6 end

local function check_solver(player)
  local plan = { target = "item/electronic-circuit", amount = 10, seconds = 60, future = false,
    choices = { ["item/electronic-circuit"] = "electronic-circuit", ["item/copper-cable"] = "copper-cable",
      ["item/iron-plate"] = "iron-plate", ["item/copper-plate"] = "copper-plate" },
    have = {}, machines = {}, fuels = {} }
  local r = Chain.solve(plan, player.force)
  assert(near(r.raw["item/iron-ore"], 10), "iron ore " .. tostring(r.raw["item/iron-ore"]))
  assert(near(r.raw["item/copper-ore"], 15), "copper ore " .. tostring(r.raw["item/copper-ore"]))
  assert(r.nodes["item/copper-cable"].amount == 30)
  assert(r.electric > 0 and next(r.fuel) ~= nil, "assemblers draw power, furnaces burn fuel")
  plan.have["item/copper-cable"] = true
  r = Chain.solve(plan, player.force)
  assert(near(r.have["item/copper-cable"], 30) and r.raw["item/copper-ore"] == nil)
end

local function shot(name)
  return function(player)
    game.take_screenshot { player = player, resolution = { 1600, 1000 }, show_gui = true, path = name, force_render = true }
  end
end

local steps = {
  function(player)
    check_solver(player)
    player.force.research_all_technologies()
    local p = G.project(player)
    p.choices = { ["item/electronic-circuit"] = "electronic-circuit", ["item/copper-cable"] = "copper-cable",
      ["item/iron-plate"] = "iron-plate", ["item/copper-plate"] = "copper-plate", ["item/steel-plate"] = "steel-plate",
      ["item/advanced-circuit"] = "advanced-circuit", ["item/plastic-bar"] = "plastic-bar",
      ["fluid/petroleum-gas"] = "advanced-oil-processing" }
    G.open(player, "item/advanced-circuit")
  end,
  shot("rp-diagram.png"),
  function(player) G.open_picker(player, "fluid/petroleum-gas") end,
  shot("rp-picker.png"),
  function(player)
    player.gui.screen.rp_picker.destroy()
    G.project(player).view = "tree"
    G.open(player)
  end,
  shot("rp-tree.png"),
  function(player)
    local p = G.project(player)
    G.on_click { player_index = 1, button = defines.mouse_button_type.left,
      element = { valid = true, tags = { rp = "save_variant" } } }
    p.choices["fluid/petroleum-gas"] = "basic-oil-processing"
    local click = function(tags)
      G.on_click { player_index = 1, button = defines.mouse_button_type.left, element = { valid = true, tags = tags } }
    end
    click { rp = "save_variant" }
    click { rp = "save_variant" }
    assert(#p.variants == 2, "saving the same chain twice keeps one variant")
    click { rp = "move_variant", index = 2, delta = -1 }
    assert(p.variants[1].plan.choices["fluid/petroleum-gas"] == "basic-oil-processing", "variant moved left")
    p.view = "compare"
    G.open(player)
  end,
  shot("rp-compare.png"),
  function(player)
    G.open(player, "item/sulfur")
    local p, ps = G.project(player)
    assert(#ps.projects == 2 and ps.active == 2, "a new target opens a second project")
    p.choices = { ["item/sulfur"] = "sulfur", ["fluid/petroleum-gas"] = "advanced-oil-processing" }
    G.open(player)
  end,
  shot("rp-project2.png"),
  function(player)
    G.project(player).mode = "rate"
    G.open(player)
  end,
  shot("rp-rate.png"),
  function() helpers.write_file("rp-visual-result.txt", "RP VISUAL OK\n", false) end,
}

script.on_event(defines.events.on_tick, function(event)
  local player = game.get_player(1)
  if not player or event.tick % 30 ~= 0 then return end
  local step = steps[event.tick / 30]
  if step then step(player) end
end)
