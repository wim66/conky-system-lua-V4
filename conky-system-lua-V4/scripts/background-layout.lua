-- background-layout.lua
-- conky-system-lua V4.2 (improved)
-- Defines box layout for background, layer2, and border.
-- Requires settings.lua to be loaded before this module (done by widget.lua).

local utils = require("utils")

local DEFAULT_BORDER = { {0, 0x003E00, 1}, {0.5, 0x03F404, 1}, {1, 0x003E00, 1} }
local DEFAULT_BG     = { {1, 0x1D1D2E, 0.9} }
local DEFAULT_LAYER2 = { {0, 0xFFFFFF, 0.05}, {0.33, 0xC2C2C2, 0.2}, {0.66, 0x666666, 0.15}, {1, 0xFFFFFF, 0.05} }

local border_color = utils.parse_color_gradient(border_COLOR or "", DEFAULT_BORDER)
local bg_color     = utils.parse_solid_color(bg_COLOR or "", DEFAULT_BG)
local layer2_color = utils.parse_color_gradient(layer_2 or "", DEFAULT_LAYER2)

local M = {}

M.boxes_settings = {
    {
        type = "background",
        x = 0, y = 6, w = 242, h = 638,
        centre_x = true,
        corners = {0, 0, 0, 0},
        rotation = 0,
        draw_me = true,
        colour = bg_color
    },
    {
        type = "layer2",
        x = 0, y = 6, w = 242, h = 638,
        centre_x = true,
        corners = {0, 0, 0, 0},
        rotation = 0,
        draw_me = true,
        linear_gradient = {0, 6, 0, 638},
        colours = layer2_color,
    },
    {
        type = "border",
        x = 0, y = 0, w = 254, h = 650,
        centre_x = true,
        corners = {0, 0, 0, 0},
        rotation = 0,
        draw_me = true,
        border = 4,
        colour = border_color,
        linear_gradient = {0, 0, 0, 650}
    }
}

return M
