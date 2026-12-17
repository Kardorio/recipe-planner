-- Py driver for tests/visual.py (RP_VISUAL_LUA): the coke and iron plate cases.
local Chain = require("scripts.chain")
local G = require("scripts.gui")
local I = require("scripts.index")
local T = require("scripts.turd")

local function expand(player, s, levels)
  local _, ps = G.project(player)
  for _ = 1, levels do
    local r = Chain.solve({ target = s.target, amount = s.amount, seconds = s.seconds, future = s.future,
      choices = s.choices, have = ps.have, machines = s.machines, fuels = s.fuels }, player.force)
    for key in pairs(r.open) do
      local c = I.candidates(player.force, key, s.future)[1]
      if c then s.choices[key] = c.name end
    end
  end
end

local function report(player, key)
  local list = I.candidates(player.force, key, true)
  local parts = {}
  for _, c in ipairs(list) do
    local turd = I.missing_turd(player.force, c.name)
    parts[#parts + 1] = c.name .. (c.enabled and "" or turd and " (turd " .. turd.sub .. ")" or " (locked)")
  end
  log("RP " .. key .. " -> " .. #list .. ": " .. table.concat(parts, ", "))
end

local function shot(name)
  return function(player)
    game.take_screenshot { player = player, resolution = { 1600, 1000 }, show_gui = true, path = name, force_render = true }
  end
end

local steps = {
  function(player)
    local turd_recipes = 0
    for name in pairs(prototypes.recipe) do if T.source(name) then turd_recipes = turd_recipes + 1 end end
    log("RP turd active=" .. tostring(T.active) .. " recipes=" .. turd_recipes
      .. " iface=" .. tostring(remote.interfaces["fp-integration-pyalienlife"] ~= nil))
    report(player, "item/coke")
    report(player, "item/iron-plate")
    local s = G.project(player)
    s.future = true
    s.target = "item/coke"
    expand(player, s, 3)
    G.open(player)
  end,
  shot("py-coke-diagram.png"),
  function(player) G.open_picker(player, "item/coke") end,
  shot("py-coke-picker.png"),
  function(player)
    player.gui.screen.rp_picker.destroy()
    local s = G.project(player)
    s.target = "item/iron-plate"
    expand(player, s, 4)
    G.open(player)
  end,
  shot("py-iron-diagram.png"),
  function(player) G.open_picker(player, "item/iron-plate") end,
  shot("py-iron-picker.png"),
  function() helpers.write_file("rp-visual-result.txt", "RP VISUAL OK\n", false) end,
}

script.on_event(defines.events.on_tick, function(event)
  local player = game.get_player(1)
  if not player or event.tick % 30 ~= 0 then return end
  local step = steps[event.tick / 30]
  if step then step(player) end
end)
