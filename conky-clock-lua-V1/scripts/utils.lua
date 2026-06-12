-- utils.lua
-- conky-system-lua V4.2 (improved)
-- Shared utilities: cairo setup, color parsing, RGB conversion
-- Used by all widget scripts to eliminate code duplication

local M = {}

-- === Cairo setup ===
-- Call once per widget; returns cairo_xlib module (real or fallback)
function M.setup_cairo()
    require 'cairo'
    local ok, cairo_xlib = pcall(require, 'cairo_xlib')
    if not ok then
        cairo_xlib = setmetatable({}, { __index = function(_, k) return _G[k] end })
    end
    return cairo_xlib
end

-- Create a cairo surface + context from the current conky window.
-- Returns cs, cr  — caller must call M.destroy_surface(cs, cr) when done.
function M.create_surface()
    local cw = conky_window
    local cs = cairo_xlib_surface_create(cw.display, cw.drawable, cw.visual, cw.width, cw.height)
    local cr = cairo_create(cs)
    return cs, cr
end

function M.destroy_surface(cs, cr)
    cairo_destroy(cr)
    cairo_surface_destroy(cs)
end

-- === Settings loader ===
-- Loads settings.lua from the widget's parent directory (one level up from scripts/).
-- Call once at module load time.
function M.load_settings()
    -- utils.lua zit in  <widget>/scripts/utils.lua
    -- settings.lua zit in <widget>/settings.lua  (één map hoger)
    local utils_src = debug.getinfo(1, 'S').source:match("^@(.+)$") or ""
    local scripts_dir = utils_src:match("^(.*/)") or "./"
    -- één niveau omhoog: scripts/ -> widget-map
    local widget_dir = scripts_dir:match("^(.*/)%w+/$") or scripts_dir

    local settings_path = widget_dir .. "?.lua"
    if not package.path:find(settings_path, 1, true) then
        package.path = package.path .. ";" .. settings_path
    end

    local ok, err = pcall(require, "settings")
    if not ok then
        error("utils: Error loading settings.lua: " .. tostring(err), 2)
    end
    if type(conky_vars) ~= "function" then
        error("utils: conky_vars() not defined in settings.lua", 2)
    end
    conky_vars()
end

-- === Color conversion ===
-- Converts a packed hex color + alpha to r,g,b,a (0..1 each)
function M.hex_to_rgba(hex, alpha)
    return ((hex >> 16) & 0xFF) / 255,
           ((hex >> 8)  & 0xFF) / 255,
           ( hex        & 0xFF) / 255,
           alpha
end

-- Legacy-style RGB conversion used by older widget code (colour table {hex, alpha})
function M.rgb_to_rgba(col_a)
    local c = col_a[1]
    return ((c / 0x10000) % 0x100) / 255,
           ((c / 0x100)   % 0x100) / 255,
           ( c            % 0x100) / 255,
           col_a[2]
end

-- Three-element colour table {pos, hex, alpha} (used in gradient stops)
function M.rgb_to_rgba3(tcolour)
    local c = tcolour[2]
    return ((c / 0x10000) % 0x100) / 255,
           ((c / 0x100)   % 0x100) / 255,
           ( c            % 0x100) / 255,
           tcolour[3]
end

-- === Color parsers ===
-- Parse "pos,0xHEX,alpha[,pos,0xHEX,alpha,...]" into a gradient table
function M.parse_color_gradient(str, default)
    if type(str) ~= "string" then return default end
    local g = {}
    for pos, hex, alpha in str:gmatch("([%d%.]+),0x(%x+),([%d%.]+)") do
        g[#g+1] = { tonumber(pos), tonumber(hex, 16), tonumber(alpha) }
    end
    return (#g >= 2) and g or default
end

-- Parse "0xHEX,alpha" into a single-stop colour table
function M.parse_solid_color(str, default)
    if type(str) ~= "string" then return default end
    local hex, alpha = str:match("0x(%x+),([%d%.]+)")
    if hex and alpha then
        return { { 1, tonumber(hex, 16), tonumber(alpha) } }
    end
    return default
end

-- === Misc ===
M.unpack = table.unpack or unpack   -- Lua 5.1/5.2+ compat

return M
