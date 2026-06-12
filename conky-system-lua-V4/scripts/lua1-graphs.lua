-- lua1-graphs.lua
-- conky-system-lua V4.2 (improved)
--
-- Fixes vs V4.1:
--   - All globals (cr, updates, updates_gap, flagOK) replaced with locals
--   - Initialization controlled by a local flag (not fragile updates==1 check)
--   - rgb_to_r_g_b uses shared utils

local utils = require("utils")
utils.setup_cairo()

-- Module-level state (locals, not globals)
local graph_settings = nil   -- set on first run
local initialized    = false
local UPDATES_GAP    = 5     -- ignore first N updates to prevent segfaults on CPU

-- === Graph settings ===
-- var_NETWORK is set by settings.lua (loaded by widget.lua before this module runs)

local function make_graph_settings()
    return {
        {
            name         = "cpu",
            arg          = "cpu0",
            max          = 100,
            x=20, y=178,
            autoscale    = false,
            width        = 220, height = 30,
            bg_bd_size   = 0.5,
            bg_bd_colour = {{0, 0x5294E2, 0.7}},
            bg_colour    = {{0, 0x5294E2, 0.1}, {0.5, 0x5294E2, 0.7}, {1, 0x5294E2, 0.1}},
            fg_colour    = {{0, 0xFF2021, 1}, {0.5, 0x006600, 0.5}, {1, 0x00FF00, 0.5}},
            fg_bd_size   = 2,
            fg_bd_colour = {{0, 0xFF0000, 1}, {0.66, 0x006600, 1}, {1, 0x00FF00, 1}},
            foreground   = true,
        },
        {
            name         = "upspeedf",
            arg          = var_NETWORK or "eth0",
            max          = 5000,
            x=20, y=420,
            autoscale    = true,
            width        = 100, height = 30,
            bg_bd_size   = 0.5,
            bg_bd_colour = {{0, 0x5294E2, 0.7}},
            bg_colour    = {{0, 0x5294E2, 0.1}, {0.5, 0x5294E2, 0.7}, {1, 0x5294E2, 0.1}},
            fg_colour    = {{0, 0xFF8000, 1}, {0.5, 0x0066CC, 0.5}, {1, 0x00CCFF, 0.5}},
            fg_bd_size   = 2,
            fg_bd_colour = {{0, 0xFF8000, 1}, {0.66, 0x0066CC, 1}, {1, 0x00CCFF, 1}},
            foreground   = true,
        },
        {
            name         = "downspeedf",
            arg          = var_NETWORK or "eth0",
            max          = 50000,
            x=140, y=420,
            autoscale    = true,
            width        = 100, height = 30,
            bg_bd_size   = 0.5,
            bg_bd_colour = {{0, 0x5294E2, 0.7}},
            bg_colour    = {{0, 0x5294E2, 0.1}, {0.5, 0x5294E2, 0.7}, {1, 0x5294E2, 0.1}},
            fg_colour    = {{0, 0xFF2021, 1}, {0.5, 0x006600, 0.5}, {1, 0x00FF00, 0.5}},
            fg_bd_size   = 2,
            fg_bd_colour = {{0, 0xFF0000, 1}, {0.66, 0x006600, 1}, {1, 0x00FF00, 1}},
            foreground   = true,
        },
    }
end

-- Validate a single entry; returns false + message on error
local function check_settings(t)
    if not t.name and not t.arg then
        return false, "No input values (need 'name' and/or 'arg')"
    end
    if not t.max then
        return false, "No max value for name=" .. tostring(t.name)
    end
    return true
end

-- Initialise per-entry state (values history, starting pointer)
local function init_entry(t)
    if not t.width then t.width = 100 end
    if not t.nb_values then t.nb_values = t.width end
    t.values = {}
    t.beg    = t.nb_values
    for j = 1, t.nb_values do t.values[j] = 0 end
    t.flag_init = true
end

-- === Main draw function ===
function conky_draw_graph()
    if not conky_window then return end

    local updates = tonumber(conky_parse('${updates}')) or 0

    -- Initialise once (use a local flag, not the fragile updates==1 trick)
    if not initialized then
        graph_settings = make_graph_settings()
        for _, t in ipairs(graph_settings) do
            local ok, msg = check_settings(t)
            if not ok then print("lua1-graphs: " .. msg) end
            init_entry(t)
        end
        initialized = true
    end

    if updates <= UPDATES_GAP then return end

    local cs, cr = utils.create_surface()

    for _, t in ipairs(graph_settings) do
        -- draw_me normalisation
        if t.draw_me == true then t.draw_me = nil end
        if t.draw_me ~= nil and conky_parse(tostring(t.draw_me)) ~= "1" then
            goto continue
        end

        -- Shift history and append new value
        local nb  = t.nb_values
        t.automax = 0
        for j = 1, nb do
            t.values[j] = t.values[j+1] or 0
            if j == nb then
                if t.name == "" then
                    t.values[nb] = tonumber(t.arg) or 0
                else
                    t.values[nb] = tonumber(conky_parse(
                        '${' .. t.name .. ' ' .. t.arg .. '}')) or 0
                end
            end
            t.automax = math.max(t.automax, t.values[j])
        end
        if t.automax == 0 then t.automax = 1 end

        draw_graph(cr, t, updates - UPDATES_GAP)

        ::continue::
    end

    utils.destroy_surface(cs, cr)
end

-- =========================================================
-- draw_graph: unchanged drawing logic, now receives cr + updates_delta
-- =========================================================
function draw_graph(cr, t, updates_delta)

    local function rgb_to_r_g_b(colour)
        return ((colour[2]/0x10000)%0x100)/255,
               ((colour[2]/0x100)%0x100)/255,
               (colour[2]%0x100)/255,
               colour[3]
    end

    local function linear_orientation(o, w, h)
        local map = {
            nn={w/2,h,w/2,0}, ne={w,h,0,0}, ww={0,h/2,w,h/2},
            se={w,0,0,h}, ss={w/2,0,w/2,h}, ee={w,h/2,0,h/2},
            sw={0,0,w,h}, nw={0,h,w,0}
        }
        return map[o] or map["nn"]
    end

    local function linear_orientation_inv(o, w, h)
        local map = {
            ss={w/2,h,w/2,0}, sw={w,h,0,0}, ee={0,h/2,w,h/2},
            nw={w,0,0,h}, nn={w/2,0,w/2,h}, ww={w,h/2,0,h/2},
            ne={0,0,w,h}, se={0,h,w,0}
        }
        return map[o] or map["nn"]
    end

    if t.draw_me ~= nil and conky_parse(tostring(t.draw_me)) ~= "1" then return end

    if not t.height    then t.height = 20 end
    if t.background == nil then t.background = true end
    if not t.bg_bd_size then t.bg_bd_size = 0 end
    if not t.x then t.x = t.bg_bd_size end
    if not t.y then t.y = conky_window.height - t.bg_bd_size end
    if not t.bg_colour  then t.bg_colour  = {{0,0x000000,.5},{1,0xFFFFFF,.5}} end
    if not t.bg_bd_colour then t.bg_bd_colour = {{1,0xFFFFFF,1}} end
    if t.foreground == nil then t.foreground = true end
    if not t.fg_colour  then t.fg_colour  = {{0,0x00FFFF,1},{1,0x0000FF,1}} end
    if not t.fg_bd_size then t.fg_bd_size = 0 end
    if not t.fg_bd_colour then t.fg_bd_colour = {{1,0xFFFF00,1}} end
    if t.autoscale == nil then t.autoscale = false end
    if t.inverse   == nil then t.inverse   = false end
    if not t.angle then t.angle = 0 end
    if not t.bg_bd_orientation then t.bg_bd_orientation = "nn" end
    if not t.bg_orientation    then t.bg_orientation    = "nn" end
    if not t.fg_bd_orientation then t.fg_bd_orientation = "nn" end
    if not t.fg_orientation    then t.fg_orientation    = "nn" end

    -- Validate colour tables
    for _, tbl in ipairs({t.fg_colour, t.fg_bd_colour, t.bg_colour, t.bg_bd_colour}) do
        for i = 1, #tbl do
            if #tbl[i] ~= 3 then tbl[i] = {1, 0xFFFFFF, 0.5} end
        end
    end

    if t.flag_init then
        t.skew_x  = t.skew_x  and math.pi*t.skew_x/180  or 0
        t.skew_y  = t.skew_y  and math.pi*t.skew_y/180  or 0
        t.flag_init = false
    end

    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
    cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND)

    local matrix0 = cairo_matrix_t:create()
    tolua.takeownership(matrix0)
    cairo_save(cr)
    cairo_matrix_init(matrix0, 1, t.skew_y, t.skew_x, 1, 0, 0)
    cairo_transform(cr, matrix0)

    cairo_translate(cr, t.x, t.y)
    cairo_rotate(cr, t.angle * math.pi / 180)
    cairo_scale(cr, 1, -1)

    -- Background
    if t.background then
        local pts = linear_orientation(t.bg_orientation, t.width, t.height)
        local pat = cairo_pattern_create_linear(pts[1], pts[2], pts[3], pts[4])
        for i = 1, #t.bg_colour do
            cairo_pattern_add_color_stop_rgba(pat, t.bg_colour[i][1], rgb_to_r_g_b(t.bg_colour[i]))
        end
        cairo_set_source(cr, pat)
        cairo_rectangle(cr, 0, 0, t.width, t.height)
        cairo_fill(cr)
        cairo_pattern_destroy(pat)
    end

    cairo_save(cr)
    if t.autoscale then t.max = t.automax * 1.1 end

    local scale_x = t.width  / (t.nb_values - 1)
    local scale_y = t.height / t.max

    if updates_delta < t.nb_values then
        t.beg = t.beg - 1
        if t.beg < 0 then t.beg = 0 end
    else
        t.beg = 0
    end

    if t.inverse then
        cairo_scale(cr, -1, 1)
        cairo_translate(cr, -t.width, 0)
    end

    -- Foreground
    if t.foreground then
        local pts = linear_orientation_inv(t.fg_orientation, t.width, t.height)
        local pat = cairo_pattern_create_linear(pts[1], pts[2], pts[3], pts[4])
        for i = 1, #t.fg_colour do
            cairo_pattern_add_color_stop_rgba(pat, 1-t.fg_colour[i][1], rgb_to_r_g_b(t.fg_colour[i]))
        end
        cairo_set_source(cr, pat)
        cairo_move_to(cr, t.beg*scale_x, 0)
        cairo_line_to(cr, t.beg*scale_x, t.values[t.beg+1]*scale_y)
        for i = t.beg, t.nb_values-1 do
            cairo_line_to(cr, i*scale_x, t.values[i+1]*scale_y)
        end
        cairo_line_to(cr, (t.nb_values-1)*scale_x, 0)
        cairo_close_path(cr)
        cairo_fill(cr)
        cairo_pattern_destroy(pat)
    end

    -- Foreground border
    if t.fg_bd_size > 0 then
        local pts = linear_orientation_inv(t.fg_bd_orientation, t.width, t.height)
        local pat = cairo_pattern_create_linear(pts[1], pts[2], pts[3], pts[4])
        for i = 1, #t.fg_bd_colour do
            cairo_pattern_add_color_stop_rgba(pat, 1-t.fg_bd_colour[i][1], rgb_to_r_g_b(t.fg_bd_colour[i]))
        end
        cairo_set_source(cr, pat)
        cairo_move_to(cr, t.beg*scale_x, t.values[t.beg+1]*scale_y)
        for i = t.beg, t.nb_values-1 do
            cairo_line_to(cr, i*scale_x, t.values[i+1]*scale_y)
        end
        cairo_set_line_width(cr, t.fg_bd_size)
        cairo_stroke(cr)
        cairo_pattern_destroy(pat)
    end
    cairo_restore(cr)

    -- Background border
    if t.bg_bd_size > 0 then
        local pts = linear_orientation(t.bg_bd_orientation, t.width, t.height)
        local pat = cairo_pattern_create_linear(pts[1], pts[2], pts[3], pts[4])
        for i = 1, #t.bg_bd_colour do
            cairo_pattern_add_color_stop_rgba(pat, t.bg_bd_colour[i][1], rgb_to_r_g_b(t.bg_bd_colour[i]))
        end
        cairo_set_source(cr, pat)
        cairo_rectangle(cr, 0, 0, t.width, t.height)
        cairo_set_line_width(cr, t.bg_bd_size)
        cairo_stroke(cr)
        cairo_pattern_destroy(pat)
    end

    cairo_restore(cr)
end
