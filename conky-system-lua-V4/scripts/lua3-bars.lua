-- lua3-bars.lua
-- conky-system-lua V4.2 (improved)
--
-- Fixes vs V4.1:
--   - 'pts' in reflection section is now local (was an accidental global)
--   - rgb_to_r_g_b uses shared utils
--   - conky_window nil-check moved before surface creation

local utils = require("utils")
utils.setup_cairo()

-- Default values for bar settings
local DEFAULTS = {
    x              = 0,
    y              = 0,
    blocks         = 10,
    height         = 10,
    width          = 20,
    space          = 2,
    angle          = 0,
    cap            = "b",
    bg_colour      = {0x00FF00, 0.5},
    fg_colour      = {0x00FF00, 1},
    alarm_colour   = nil,
    smooth         = false,
    led_effect     = nil,
    radius         = 0,
    angle_bar      = 0,
    skew_x         = 0,
    skew_y         = 0,
    reflection_alpha  = 0,
    reflection_length = 1,
    reflection_scale  = 1,
}

local function merge(defaults, user)
    local t = {}
    for k, v in pairs(defaults) do t[k] = v end
    for k, v in pairs(user)     do t[k] = v end
    return t
end

-- === Main entry ===
function conky_main_bars()
    if not conky_window then return end
    if tonumber(conky_parse('${updates}')) <= 3 then return end

    local bars_settings = {
        {
            name="cpu", arg="cpu0", max=100, alarm=90,
            bg_colour={0xE6E6E6, 0.3}, fg_colour={0x00FF00, 1},
            mid_colour={{0.25,0x137333,1},{0.8,0x083015,1},{0.9,0xFF0000,1}},
            alarm_colour={0xff0000,0.5},
            smooth=true, led_effect="r",
            x=26, y=136, height=10, width=0, blocks=20, space=1, cap="r", angle=90,
        },
        {
            name="memperc", arg='', max=100, alarm=90,
            bg_colour={0xE6E6E6, 0.3}, fg_colour={0x00FF00, 1},
            mid_colour={{0.25,0x137333,1},{0.8,0x083015,1},{0.9,0xFF0000,1}},
            alarm_colour={0xff0000,0.5},
            smooth=true, led_effect="r",
            x=20, y=230, height=5, width=15, blocks=32, space=2, cap="r", angle=90,
        },
        {
            name="fs_used_perc", arg="/", max=100,
            bg_colour={0x005C00, 0.15}, fg_colour={0x005C00, 1},
            x=25, y=298, blocks=17, space=1, height=12, width=12, angle=90,
            led_effect="r", bg_led={0x00ff00,0.5}, fg_led={0x02FA02,1},
        },
        {
            name="fs_used_perc", arg="/home/", max=100,
            bg_colour={0x005C00, 0.15}, fg_colour={0x005C00, 1},
            x=25, y=332, blocks=17, space=1, height=12, width=12, angle=90,
            led_effect="r", bg_led={0x00ff00,0.5}, fg_led={0x02FA02,1},
        },
    }

    local cs, cr = utils.create_surface()
    for _, t in ipairs(bars_settings) do
        draw_multi_bar_graph(cr, t)
    end
    utils.destroy_surface(cs, cr)
end

-- === Bar drawing ===
function draw_multi_bar_graph(cr, t)
    cairo_save(cr)
    t = merge(DEFAULTS, t)

    if t.draw_me == true then t.draw_me = nil end
    if t.draw_me ~= nil and conky_parse(tostring(t.draw_me)) ~= "1" then
        cairo_restore(cr)
        return
    end
    if not t.name and not t.arg then
        print("lua3-bars: No input values")
        cairo_restore(cr)
        return
    end
    if not t.max then
        print("lua3-bars: No max value")
        cairo_restore(cr)
        return
    end
    if not t.name then t.name = "" end
    if not t.arg  then t.arg  = "" end

    -- Line cap
    local cap_str = t.cap or "b"
    local cap
    if cap_str == "s" then cap = CAIRO_LINE_CAP_SQUARE
    elseif cap_str == "r" then cap = CAIRO_LINE_CAP_ROUND
    else cap = CAIRO_LINE_CAP_BUTT end

    local delta = (cap_str == "r" or cap_str == "s") and t.height or 0

    -- Validate colours
    if #t.bg_colour ~= 2 then t.bg_colour = {0x00FF00, 0.5} end
    if #t.fg_colour ~= 2 then t.fg_colour = {0x00FF00, 1}   end
    if not t.alarm_colour then t.alarm_colour = t.fg_colour end
    if #t.alarm_colour ~= 2 then t.alarm_colour = t.fg_colour end

    if t.mid_colour then
        for i = 1, #t.mid_colour do
            if #t.mid_colour[i] ~= 3 then t.mid_colour[i] = {1, 0xFFFFFF, 1} end
        end
    end

    if t.bg_led  and #t.bg_led  ~= 2 then t.bg_led  = t.bg_colour  end
    if t.fg_led  and #t.fg_led  ~= 2 then t.fg_led  = t.fg_colour  end
    if t.alarm_led and #t.alarm_led ~= 2 then t.alarm_led = t.fg_led end

    if t.led_effect then
        t.bg_led    = t.bg_led    or t.bg_colour
        t.fg_led    = t.fg_led    or t.fg_colour
        t.alarm_led = t.alarm_led or t.fg_led
    end

    if not t.alarm then t.alarm = t.max end
    t.angle     = t.angle     * math.pi / 180
    t.angle_bar = t.angle_bar * math.pi / 360
    t.skew_x    = math.pi * t.skew_x / 180
    t.skew_y    = math.pi * t.skew_y / 180

    local function rgb(col_a)
        return utils.rgb_to_rgba(col_a)
    end

    local function smooth_linear(x0, y0, x1, y1)
        local pat = cairo_pattern_create_linear(x0, y0, x1, y1)
        cairo_pattern_add_color_stop_rgba(pat, 0, rgb(t.fg_colour))
        cairo_pattern_add_color_stop_rgba(pat, 1, rgb(t.alarm_colour))
        if t.mid_colour then
            for _, mc in ipairs(t.mid_colour) do
                cairo_pattern_add_color_stop_rgba(pat, mc[1], rgb({mc[2], mc[3]}))
            end
        end
        return pat
    end

    local function smooth_radial(x0,y0,r0,x1,y1,r1)
        local pat = cairo_pattern_create_radial(x0,y0,r0,x1,y1,r1)
        cairo_pattern_add_color_stop_rgba(pat, 0, rgb(t.fg_colour))
        cairo_pattern_add_color_stop_rgba(pat, 1, rgb(t.alarm_colour))
        if t.mid_colour then
            for _, mc in ipairs(t.mid_colour) do
                cairo_pattern_add_color_stop_rgba(pat, mc[1], rgb({mc[2], mc[3]}))
            end
        end
        return pat
    end

    local function led_linear(x0,y0,x1,y1,col,led)
        local pat = cairo_pattern_create_linear(x0,y0,x1,y1)
        cairo_pattern_add_color_stop_rgba(pat, 0.0, rgb(col))
        cairo_pattern_add_color_stop_rgba(pat, 0.5, rgb(led))
        cairo_pattern_add_color_stop_rgba(pat, 1.0, rgb(col))
        return pat
    end

    local function led_radial(x0,y0,r0,x1,y1,r1,col,led,mode)
        local pat = cairo_pattern_create_radial(x0,y0,r0,x1,y1,r1)
        if mode == 3 then
            cairo_pattern_add_color_stop_rgba(pat, 0,   rgb(col))
            cairo_pattern_add_color_stop_rgba(pat, 0.5, rgb(led))
            cairo_pattern_add_color_stop_rgba(pat, 1,   rgb(col))
        else
            cairo_pattern_add_color_stop_rgba(pat, 0, rgb(led))
            cairo_pattern_add_color_stop_rgba(pat, 1, rgb(col))
        end
        return pat
    end

    local function draw_single_bar(pct)
        local function make_pat(col, led, bg)
            if not t.smooth then
                if t.led_effect == "e" then
                    return led_linear(-delta,0, delta+t.width,0, col,led)
                elseif t.led_effect == "a" then
                    return led_linear(t.width/2,0, t.width/2,-t.height, col,led)
                elseif t.led_effect == "r" then
                    return led_radial(t.width/2,-t.height/2,0, t.width/2,-t.height/2,t.height/1.5, col,led,2)
                else
                    return cairo_pattern_create_rgba(rgb(col))
                end
            else
                if bg then return cairo_pattern_create_rgba(rgb(t.bg_colour)) end
                return smooth_linear(t.width/2,0, t.width/2,-t.height)
            end
        end

        local y1 = -t.height * pct / 100
        local y2, y3
        if pct > (100 * t.alarm / t.max) then
            y1 = -t.height * t.alarm / 100
            y2 = -t.height * pct / 100
            if t.smooth then y1 = y2 end
        end

        if t.angle_bar == 0 then
            local pat = make_pat(t.fg_colour, t.fg_led, false)
            cairo_set_source(cr, pat); cairo_rectangle(cr,0,0,t.width,y1); cairo_fill(cr); cairo_pattern_destroy(pat)
            if not t.smooth and y2 then
                pat = make_pat(t.alarm_colour, t.alarm_led, false)
                cairo_set_source(cr, pat); cairo_rectangle(cr,0,y1,t.width,y2-y1); cairo_fill(cr)
                y3 = y2; cairo_pattern_destroy(pat)
            else
                y2, y3 = y1, y1
            end
            cairo_rectangle(cr,0,y2,t.width,-t.height-y3)
            pat = make_pat(t.bg_colour, t.bg_led, true)
            cairo_set_source(cr, pat); cairo_pattern_destroy(pat); cairo_fill(cr)
        end
    end

    local function draw_multi_bar(pct, pcb)
        for pt = 1, t.blocks do
            local y1       = -(pt-1)*(t.height+t.space)
            local col      = t.bg_colour
            local led      = t.bg_led
            local light_on = false

            if pct >= (100/t.blocks) or pct > 0 then
                if pct >= (pcb*(pt-1)) then
                    light_on = true; col = t.fg_colour; led = t.fg_led
                    if pct >= (100*t.alarm/t.max) and (pcb*pt) > (100*t.alarm/t.max) then
                        col = t.alarm_colour; led = t.alarm_led
                    end
                end
            end

            local pat
            if not t.smooth then
                if t.angle_bar == 0 then
                    if t.led_effect == "e" then
                        pat = led_linear(-delta,0, delta+t.width,0, col,led)
                    elseif t.led_effect == "a" then
                        pat = led_linear(t.width/2,-t.height/2+y1, t.width/2,t.height/2+y1, col,led)
                    elseif t.led_effect == "r" then
                        pat = led_radial(t.width/2,y1,0, t.width/2,y1,t.width/1.5, col,led,2)
                    else
                        pat = cairo_pattern_create_rgba(rgb(col))
                    end
                else
                    if t.led_effect == "a" then
                        pat = led_radial(0,0,t.radius+(t.height+t.space)*(pt-1),
                                         0,0,t.radius+(t.height+t.space)*pt, col,led,3)
                    else
                        pat = cairo_pattern_create_rgba(rgb(col))
                    end
                end
            else
                if light_on then
                    if t.angle_bar == 0 then
                        pat = smooth_linear(t.width/2,t.height/2, t.width/2,-(t.blocks-0.5)*(t.height+t.space))
                    else
                        pat = smooth_radial(0,0,t.height+t.space, 0,0,(t.blocks+1)*(t.height+t.space), 2)
                    end
                else
                    pat = cairo_pattern_create_rgba(rgb(t.bg_colour))
                end
            end

            cairo_set_source(cr, pat); cairo_pattern_destroy(pat)

            if t.angle_bar == 0 then
                cairo_move_to(cr, 0, y1); cairo_line_to(cr, t.width, y1)
            else
                cairo_arc(cr, 0, 0,
                    t.radius+(t.height+t.space)*pt - t.height/2,
                    -t.angle_bar - math.pi/2,
                     t.angle_bar - math.pi/2)
            end
            cairo_stroke(cr)
        end
    end

    -- Setup and dispatch
    if t.blocks ~= 1 then t.y = t.y - t.height/2 end

    local value = 0
    if t.name ~= "" then
        value = tonumber(conky_parse(string.format('${%s %s}', t.name, t.arg))) or 0
    else
        value = tonumber(t.arg) or 0
    end

    local pct = 100 * value / t.max
    local pcb = 100 / t.blocks

    cairo_set_line_width(cr, t.height)
    cairo_set_line_cap(cr, cap)
    cairo_translate(cr, t.x, t.y)
    cairo_rotate(cr, t.angle)

    local matrix0 = cairo_matrix_t:create()
    tolua.takeownership(matrix0)
    cairo_matrix_init(matrix0, 1, t.skew_y, t.skew_x, 1, 0, 0)
    cairo_transform(cr, matrix0)

    if t.blocks == 1 and t.angle_bar == 0 then
        draw_single_bar(pct)
    else
        draw_multi_bar(pct, pcb)
    end

    -- Reflection
    if t.reflection_alpha > 0 and t.angle_bar == 0 then
        local matrix1 = cairo_matrix_t:create()
        tolua.takeownership(matrix1)
        -- NOTE: 'pts' is explicitly local here (was a global in V4.1)
        local pts
        local pat2
        if t.reflection == "t" then
            cairo_matrix_init(matrix1, 1,0,0,-t.reflection_scale, 0,
                -(t.height+t.space)*(t.blocks-0.5)*2*(t.reflection_scale+1)/2)
            pat2 = cairo_pattern_create_linear(t.width/2,-(t.height+t.space)*t.blocks,
                                               t.width/2, (t.height+t.space)/2)
            pts  = {-delta/2,(t.height+t.space)/2, t.width+delta,-(t.height+t.space)*t.blocks}
        elseif t.reflection == "r" then
            cairo_matrix_init(matrix1,-t.reflection_scale,0,0,1, delta+2*t.width,0)
            pat2 = cairo_pattern_create_linear(delta/2+t.width,0, -delta/2,0)
            pts  = {-delta/2,(t.height+t.space)/2, t.width+delta,-(t.height+t.space)*t.blocks}
        elseif t.reflection == "l" then
            cairo_matrix_init(matrix1,-t.reflection_scale,0,0,1,-delta,0)
            pat2 = cairo_pattern_create_linear(-delta/2,0, delta/2+t.width,0)
            pts  = {-delta/2,(t.height+t.space)/2, t.width+delta,-(t.height+t.space)*t.blocks}
        else
            cairo_matrix_init(matrix1,1,0,0,-t.reflection_scale,0,
                (t.height+t.space)*(t.reflection_scale+1)/2)
            pat2 = cairo_pattern_create_linear(t.width/2,(t.height+t.space)/2,
                                               t.width/2,-(t.height+t.space)*t.blocks)
            pts  = {-delta/2,(t.height+t.space)/2, t.width+delta,-(t.height+t.space)*t.blocks}
        end

        cairo_transform(cr, matrix1)
        if t.blocks == 1 then draw_single_bar(pct) else draw_multi_bar(pct, pcb) end

        cairo_set_line_width(cr, 0.01)
        cairo_pattern_add_color_stop_rgba(pat2, 0, 0,0,0, 1-t.reflection_alpha)
        cairo_pattern_add_color_stop_rgba(pat2, t.reflection_length, 0,0,0,1)
        cairo_rectangle(cr, pts[1], pts[2], pts[3], pts[4])
        cairo_clip_preserve(cr)
        cairo_set_operator(cr, CAIRO_OPERATOR_CLEAR)
        cairo_stroke(cr)
        cairo_mask(cr, pat2)
        cairo_pattern_destroy(pat2)
        cairo_set_operator(cr, CAIRO_OPERATOR_OVER)
    end

    cairo_restore(cr)
end
