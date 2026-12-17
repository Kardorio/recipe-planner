local Canvas = require("scripts.canvas")
local G = require("scripts.gui")
local I = require("scripts.index")
local U = require("scripts.util")

local function open_from_selection(event)
  local player = game.get_player(event.player_index)
  local selected = event.selected_prototype
  local target
  if selected and (selected.base_type == "item" or selected.base_type == "fluid") then
    target = U.key(selected.base_type, selected.name)
  elseif selected and selected.base_type == "recipe" then
    local recipe = prototypes.recipe[selected.name]
    local main = recipe and recipe.main_product
    if main then target = U.key(main.type, main.name) end
  end
  G.toggle(player, target)
end

script.on_init(function()
  storage.players = {}
  storage.canvas = {}
end)

script.on_configuration_changed(function()
  I.reset()
  storage.players = storage.players or {}
  storage.canvas = storage.canvas or {}
  for _, player in pairs(game.players) do
    G.sanitize(player)
    G.close(player)
  end
end)

script.on_event("recipe-planner-toggle", open_from_selection)

script.on_event(defines.events.on_lua_shortcut, function(event)
  if event.prototype_name == "recipe-planner-toggle" then
    G.toggle(game.get_player(event.player_index))
  end
end)

script.on_event(defines.events.on_gui_click, G.on_click)
script.on_event(defines.events.on_gui_elem_changed, G.on_elem_changed)
script.on_event(defines.events.on_gui_text_changed, G.on_text_changed)
script.on_event(defines.events.on_gui_checked_state_changed, G.on_checked)
script.on_event(defines.events.on_gui_selection_state_changed, G.on_selection_changed)
script.on_event(defines.events.on_gui_switch_state_changed, G.on_switch_changed)
script.on_event(defines.events.on_gui_closed, G.on_closed)

script.on_event({ defines.events.on_research_finished, defines.events.on_research_reversed }, function(event)
  G.refresh_force(event.research.force)
end)

script.on_event(defines.events.on_force_created, function(event)
  Canvas.on_force_created(event.force)
end)

script.on_event(defines.events.on_player_display_scale_changed, function(event)
  local player = game.get_player(event.player_index)
  if player.gui.screen.rp_main then G.open(player) end
end)

script.on_event(defines.events.on_player_removed, function(event)
  Canvas.clear(event.player_index)
  if storage.players then storage.players[event.player_index] = nil end
end)
