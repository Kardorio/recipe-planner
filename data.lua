data:extend {
  {
    type = "custom-input",
    name = "recipe-planner-toggle",
    key_sequence = "SHIFT + ALT + R",
    include_selected_prototype = true,
    action = "lua",
    consuming = "none",
  },
  {
    type = "shortcut",
    name = "recipe-planner-toggle",
    order = "r[recipe-planner]",
    action = "lua",
    associated_control_input = "recipe-planner-toggle",
    icon = "__recipe-planner__/graphics/shortcut.png",
    icon_size = 32,
    small_icon = "__recipe-planner__/graphics/shortcut-small.png",
    small_icon_size = 24,
  },
}
