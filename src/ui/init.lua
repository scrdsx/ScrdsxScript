-- Scrdsx UI library v8 "Carbon" (entry point). The look: a slim icon rail with tooltips, a header with breadcrumb + big title, search
-- and live fps / ping, modules as squared tiles in two columns whose settings open in a drawer from the right, page settings as
-- grouped lists, dropdowns, a module list panel and bottom-right toasts. Nothing runs per frame.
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
