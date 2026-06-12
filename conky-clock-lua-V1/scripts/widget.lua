-- widget.lua
-- conky-clock-lua V4.2 (improved)
-- Main entry point for the clock widget.

local _src = debug.getinfo(1, "S").source:match("^@(.+)$") or ""
local _dir = _src:match("^(.*/)") or "./"
package.path = _dir .. "?.lua;" .. package.path

local utils = require("utils")
utils.setup_cairo()

package.path = "./scripts/?.lua;" .. package.path

local function try_require(name)
    local ok, err = pcall(require, name)
    if not ok then
        print("clock/widget: Error loading " .. name .. ": " .. tostring(err))
    end
end

try_require("text")
try_require("clock")

utils.load_settings()

local unpack = utils.unpack

local DEFAULT_BORDER = { {0, 0x003E00, 1}, {0.5, 0x03F404, 1}, {1, 0x003E00, 1} }
local DEFAULT_BG     = { {1, 0x000000, 0.5} }
local DEFAULT_LAYER2 = { {0, 0x55007f, 0.5}, {0.5, 0xff69ff, 0.5}, {1, 0x55007f, 0.5} }

local border_color = utils.parse_color_gradient(border_COLOR, DEFAULT_BORDER)
local bg_color     = utils.parse_solid_color(bg_COLOR, DEFAULT_BG)
local layer2_color = utils.parse_color_gradient(layer_2, DEFAULT_LAYER2)

local layout      = require("background-layout")
local boxes       = layout.boxes_settings

local function get_centered_x(canvas_width, box_width)
    return (canvas_width - box_width) / 2
end

local function draw_rounded_rect(cr, x, y, w, h, r)
    local tl, tr, br, bl = unpack(r)
    cairo_new_path(cr)
    cairo_move_to(cr, x+tl, y)
    cairo_line_to(cr, x+w-tr, y)
    if tr>0 then cairo_arc(cr, x+w-tr,y+tr,tr,-math.pi/2,0) else cairo_line_to(cr,x+w,y) end
    cairo_line_to(cr, x+w, y+h-br)
    if br>0 then cairo_arc(cr, x+w-br,y+h-br,br,0,math.pi/2) else cairo_line_to(cr,x+w,y+h) end
    cairo_line_to(cr, x+bl, y+h)
    if bl>0 then cairo_arc(cr, x+bl,y+h-bl,bl,math.pi/2,math.pi) else cairo_line_to(cr,x,y+h) end
    cairo_line_to(cr, x, y+tl)
    if tl>0 then cairo_arc(cr, x+tl,y+tl,tl,math.pi,3*math.pi/2) else cairo_line_to(cr,x,y) end
    cairo_close_path(cr)
end

local function draw_background()
    if not conky_window then return end
    local cs, cr = utils.create_surface()
    local cw = conky_window.width

    for _, box in ipairs(boxes) do
        if not box.draw_me then goto continue end
        local x, y, w, h = box.x, box.y, box.w, box.h
        if box.centre_x then x = get_centered_x(cw, w) end
        local cx, cy = x+w/2, y+h/2
        local angle  = (box.rotation or 0) * math.pi / 180

        if box.type == "background" then
            cairo_save(cr)
            cairo_translate(cr,cx,cy); cairo_rotate(cr,angle); cairo_translate(cr,-cx,-cy)
            cairo_set_source_rgba(cr, utils.hex_to_rgba(box.colour[1][2], box.colour[1][3]))
            draw_rounded_rect(cr,x,y,w,h,box.corners); cairo_fill(cr)
            cairo_restore(cr)

        elseif box.type == "layer2" then
            local grad = cairo_pattern_create_linear(unpack(box.linear_gradient))
            for _,c in ipairs(box.colours) do
                cairo_pattern_add_color_stop_rgba(grad,c[1],utils.hex_to_rgba(c[2],c[3]))
            end
            cairo_save(cr)
            cairo_translate(cr,cx,cy); cairo_rotate(cr,angle); cairo_translate(cr,-cx,-cy)
            cairo_set_source(cr,grad); draw_rounded_rect(cr,x,y,w,h,box.corners); cairo_fill(cr)
            cairo_restore(cr); cairo_pattern_destroy(grad)

        elseif box.type == "border" then
            local grad = cairo_pattern_create_linear(unpack(box.linear_gradient))
            for _,c in ipairs(box.colour) do
                cairo_pattern_add_color_stop_rgba(grad,c[1],utils.hex_to_rgba(c[2],c[3]))
            end
            local b = box.border
            cairo_save(cr)
            cairo_translate(cr,cx,cy); cairo_rotate(cr,angle); cairo_translate(cr,-cx,-cy)
            cairo_set_source(cr,grad); cairo_set_line_width(cr,b)
            draw_rounded_rect(cr,x+b/2,y+b/2,w-b,h-b,{
                math.max(0,box.corners[1]-b/2), math.max(0,box.corners[2]-b/2),
                math.max(0,box.corners[3]-b/2), math.max(0,box.corners[4]-b/2)})
            cairo_stroke(cr)
            cairo_restore(cr); cairo_pattern_destroy(grad)
        end
        ::continue::
    end
    utils.destroy_surface(cs, cr)
end

function conky_main()
    if not conky_window then return end
    draw_background()
    conky_draw_text()
    conky_main_clock()
end
