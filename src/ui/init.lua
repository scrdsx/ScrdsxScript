-- Feyzi UI library (entry point). The look (v1.1, dashboard): one rounded window with a header (mark, name, "N active", search,
-- close), a sidebar of tabs grouped by section, module cards in a grid and a settings pane that slides in on the right; quiet silver
-- accent, toasts bottom right, a translucent module list top right. Nothing runs per frame.
--   ui/theme.lua        colour tokens + palette maths
--   ui/base.lua         helpers, row shapes, settings registry
--   ui/window.lua       window, tabs, search, toasts, module list, configs, theme switching
--   ui/controls.lua     Section, Label, Button, TextBox, Choice, Toggle, Slider, Keybind
--   ui/module.lua       module cards
--   ui/colorpicker.lua  colour picker
local UI = __import("ui/window")
local M = __import("ui/controls")
__import("ui/module")(M)
__import("ui/colorpicker")(M)
UI.TabMethods = M
return UI
