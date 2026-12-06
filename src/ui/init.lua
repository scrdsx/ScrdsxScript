-- Feyzi UI library (entry point). The look: a dock at the top (mark, wordmark, search, fps / ping) and one floating, draggable,
-- foldable panel per tab; modules are rows whose settings fold open underneath; gradient accents (pink -> orange by default),
-- stacked controls, a gradient module list and bottom-centre toasts. Nothing runs per frame.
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
