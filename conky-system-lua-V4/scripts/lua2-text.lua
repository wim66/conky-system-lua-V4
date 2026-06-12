-- lua2-text.lua
-- conky-system-lua V4.2 (improved)
--
-- Fixes vs V4.1:
--   - update_cache() no longer blocks the render thread (delegated to ${execi} in conky.conf)
--   - Package-update count read from a simple cache file written by conky.conf execi
--   - load_package_lines() result cached in-memory; file only re-read when mtime changes
--   - Duplicate 'local status' variable renamed to avoid confusion
--   - rgb conversion uses shared utils
--   - generate_text_settings() result cached between frames (rebuilt only on first call)

local utils = require("utils")
utils.setup_cairo()

-- Settings are loaded by widget.lua before this module runs; read globals here.
local CONFIG = {
    NET_INTERFACE    = var_NETWORK or "eth0",
    FONT_DEFAULT     = "Dejavu Sans Mono",
    FONT_SIZE        = 14,
    UPDATE_INTERVAL  = 3,   -- skip first N updates (let conky stabilise)
    TEXT_MARGIN      = 20,
    TEXT_WIDTH       = 240,
}

local COLORS = {
    PRIMARY   = {{0, 0xE7660B, 1}},
    SECONDARY = {{0, 0xFAAD3E, 1}},
    HIGHLIGHT = {{0, 0xDCE142, 1}},
    SUCCESS   = {{0, 0x42E147, 1}},
    PROCESS   = {{0, 0x42E147, 1}},
    GRADIENT  = {{0, 0xE7660B, 1}, {0.5, 0xDCE142, 1}, {1, 0xE7660B, 1}},
}

local NET_VARS = {
    UP         = "${upspeed "   .. CONFIG.NET_INTERFACE .. "}",
    DOWN       = "${downspeed " .. CONFIG.NET_INTERFACE .. "}",
    TOTAL_UP   = "${totalup "   .. CONFIG.NET_INTERFACE .. "}",
    TOTAL_DOWN = "${totaldown " .. CONFIG.NET_INTERFACE .. "}",
}

-- === Helpers ===

local function concat_tables(tables)
    local out = {}
    for _, t in ipairs(tables) do
        if type(t) == "function" then t = t() end
        for _, v in ipairs(t) do out[#out+1] = v end
    end
    return out
end

local function set_font(cr, t)
    local slant  = t.italic  and CAIRO_FONT_SLANT_ITALIC  or CAIRO_FONT_SLANT_NORMAL
    local weight = t.bold    and CAIRO_FONT_WEIGHT_BOLD   or CAIRO_FONT_WEIGHT_NORMAL
    if t.oblique then slant = CAIRO_FONT_SLANT_OBLIQUE end
    cairo_select_font_face(cr, t.font_name or CONFIG.FONT_DEFAULT, slant, weight)
    cairo_set_font_size(cr, t.font_size or CONFIG.FONT_SIZE)
end

local function set_color(cr, t, te)
    if #t.colour == 1 then
        cairo_set_source_rgba(cr, utils.rgb_to_rgba3(t.colour[1]))
    else
        local pat = cairo_pattern_create_linear(0, 0, te.width, 0)
        for _, c in ipairs(t.colour) do
            cairo_pattern_add_color_stop_rgba(pat, c[1], utils.rgb_to_rgba3(c))
        end
        cairo_set_source(cr, pat)
        cairo_pattern_destroy(pat)
    end
end

function display_text(cr, t)
    if t.draw_me and conky_parse(tostring(t.draw_me)) ~= "1" then return end

    -- Apply defaults
    t.text      = t.text      or "Conky"
    t.x         = t.x         or conky_window.width / 2
    t.y         = t.y         or conky_window.height / 2
    t.colour    = t.colour    or COLORS.PRIMARY
    t.h_align   = t.h_align   or "l"
    t.v_align   = t.v_align   or "b"
    t.angle     = t.angle     or 0

    t.text = conky_parse(t.text)

    -- Truncate to max_width chars if specified
    if t.max_width then
        t.text = t.text:sub(1, tonumber(t.max_width))
    end

    cairo_save(cr)
    cairo_translate(cr, t.x, t.y)
    cairo_rotate(cr, t.angle * math.pi / 180)

    set_font(cr, t)

    local te = cairo_text_extents_t:create()
    if tolua and tolua.takeownership then tolua.takeownership(te) end
    cairo_text_extents(cr, t.text, te)
    t.te = te

    set_color(cr, t, te)

    local mx = t.h_align == "c" and -te.width/2
            or t.h_align == "r" and -te.width
            or 0
    local my = t.v_align == "m" and -te.height/2
            or t.v_align == "t" and 0
            or -te.y_bearing

    cairo_move_to(cr, mx, my)
    cairo_show_text(cr, t.text)
    cairo_restore(cr)
end

-- === Package update count ===
-- Instead of calling apt/checkupdates inside Lua (which blocks), we read
-- a file that conky.conf populates via ${execi 3600 ...}.
-- Expected file: /tmp/conky_update_count.txt  (one integer on first line)
--
-- Add to conky-system.conf:
--   ${execi 3600 (apt list --upgradable 2>/dev/null | grep -c '/') > /tmp/conky_update_count.txt || (checkupdates 2>/dev/null | wc -l) > /tmp/conky_update_count.txt}

local _pkg_cache       = nil   -- cached count string
local _pkg_cache_mtime = 0
local UPDATE_COUNT_FILE = "/tmp/conky_update_count.txt"

local function get_update_count()
    -- Check file mtime; only re-read when changed
    local mtime = 0
    local h = io.popen("stat -c %Y " .. UPDATE_COUNT_FILE .. " 2>/dev/null")
    if h then mtime = tonumber(h:read("*a")) or 0; h:close() end

    if mtime ~= _pkg_cache_mtime then
        _pkg_cache_mtime = mtime
        local f = io.open(UPDATE_COUNT_FILE, "r")
        if f then
            local n = tonumber(f:read("*l") or "") or 0
            f:close()
            _pkg_cache = (n == 0) and "System is up-to-date"
                                   or tostring(n) .. " updates available"
        else
            _pkg_cache = "Updates: N/A"
        end
    end
    return _pkg_cache or "Updates: N/A"
end

-- === Content blocks ===

local function cpu_block(xc)
    return {
        {
            text = "${execi 6000 cat /proc/cpuinfo | grep -i 'Model name' -m 1 | cut -c13- | sed 's/CPU.*$//' | sed 's/  */ /g'}",
            font_size = CONFIG.FONT_SIZE,
            x = CONFIG.TEXT_MARGIN, y = 87,
            colour = COLORS.SECONDARY
        },
        {
            text = "CPU: ${execi 5 sensors|grep 'Package'|awk '{print $4}'} ${cpu cpu1}%",
            font_size = CONFIG.FONT_SIZE, bold = true,
            h_align = "c", x = xc, y = 112,
            colour = COLORS.HIGHLIGHT
        },
    }
end

local function memory_block(xc)
    local y = 195
    return {
        {text="Memory",       h_align="c", x=xc,                  y=y+9,  colour=COLORS.HIGHLIGHT},
        {text="Used",                      x=CONFIG.TEXT_MARGIN,   y=y,    colour=COLORS.SECONDARY},
        {text="${mem}",                    x=CONFIG.TEXT_MARGIN,   y=y+18, colour=COLORS.SUCCESS},
        {text="Free",         h_align="r", x=CONFIG.TEXT_WIDTH,    y=y,    colour=COLORS.SECONDARY},
        {text="${memeasyfree}",h_align="r", x=CONFIG.TEXT_WIDTH,    y=y+18, colour=COLORS.SUCCESS},
    }
end

local function disk_block(xc)
    local y = 261
    return {
        {text="Disks",            h_align="c", x=xc,               y=y,    colour=COLORS.HIGHLIGHT},
        {text="Used",                          x=CONFIG.TEXT_MARGIN,y=y,    colour=COLORS.SECONDARY},
        {text="${fs_used /}",                  x=CONFIG.TEXT_MARGIN,y=y+19, colour=COLORS.SUCCESS},
        {text="ROOT",             h_align="c", x=xc,               y=y+19, colour=COLORS.SECONDARY},
        {text="Free",             h_align="r", x=CONFIG.TEXT_WIDTH, y=y,    colour=COLORS.SECONDARY},
        {text="${fs_free /}",     h_align="r", x=CONFIG.TEXT_WIDTH, y=y+19, colour=COLORS.SUCCESS},
        {text="Home",             h_align="c", x=xc,               y=y+54, colour=COLORS.SECONDARY},
        {text="${fs_used /home/}",             x=CONFIG.TEXT_MARGIN,y=y+54, colour=COLORS.SUCCESS},
        {text="${fs_free /home/}",h_align="r", x=CONFIG.TEXT_WIDTH, y=y+54, colour=COLORS.SUCCESS},
    }
end

local function network_block(xc)
    local y = 355
    return {
        {text="Network speed",   h_align="c", x=xc,   y=y,    colour=COLORS.HIGHLIGHT},
        {text="Up",                           x=CONFIG.TEXT_MARGIN+3, y=y+20, colour=COLORS.SECONDARY},
        {text=NET_VARS.UP,       h_align="r", x=120,  y=y+20, colour=COLORS.SUCCESS},
        {text="Down",                         x=142,  y=y+20, colour=COLORS.SECONDARY},
        {text=NET_VARS.DOWN,     h_align="r", x=CONFIG.TEXT_WIDTH, y=y+20, colour=COLORS.SUCCESS},
        {text="Session",                      x=CONFIG.TEXT_MARGIN+3, y=y+82, colour=COLORS.SECONDARY},
        {text=NET_VARS.TOTAL_UP, h_align="r", x=124,  y=y+82, colour=COLORS.SUCCESS},
        {text=NET_VARS.TOTAL_DOWN,h_align="r",x=CONFIG.TEXT_WIDTH, y=y+82, colour=COLORS.SUCCESS},
    }
end

local function processes_block(xc)
    local y = 459
    local entries = {{text="Processes", h_align="c", x=xc, y=y, colour=COLORS.HIGHLIGHT}}
    for i = 1, 6 do
        local alpha = 1 - (i-1)*0.15
        local col   = {{0, COLORS.PROCESS[1][2], alpha}}
        local row_y = y + 16 + (i-1)*18
        entries[#entries+1] = {
            text      = "${top name "..i.."}",
            font_size = 16,
            x         = CONFIG.TEXT_MARGIN,
            y         = row_y,
            colour    = col,
            max_width = 17,
        }
        entries[#entries+1] = {
            text      = "${top cpu "..i.."}%",
            font_size = 16,
            x         = 228,
            y         = row_y,
            h_align   = "r",
            colour    = col,
        }
    end
    return entries
end

local function updates_block(xc)
    return {{
        text      = get_update_count(),
        font_size = 12,
        bold      = true,
        h_align   = "c",
        x         = xc,
        y         = 595,
        colour    = COLORS.HIGHLIGHT,
    }}
end

-- Disabled by default; enable by uncommenting in generate_text_settings()
local function bitcoin_price_block(xc)
    local y = 615
    return {
        {text="Bitcoin Price",                    h_align="c", x=xc, y=y,    colour=COLORS.HIGHLIGHT},
        {text="${cat ./bitcoin_price.txt}", h_align="c", x=xc, y=y+15, colour=COLORS.SUCCESS},
    }
end

-- === Text settings (built once, reused every frame) ===
-- Conky variables inside text strings are parsed via conky_parse() in display_text(),
-- so the table itself can be safely cached.

local _text_settings_cache = nil

local function generate_text_settings(xc)
    if _text_settings_cache then return _text_settings_cache end

    _text_settings_cache = concat_tables({
        {{  -- header: OS, kernel, uptime
            text      = "${if_existing /usr/bin/lsb_release}${execi 10000 lsb_release -d | cut -f 2}${else}$distribution${endif}",
            font_size = 22, bold = true,
            h_align   = "c", x = xc, y = 25,
            colour    = COLORS.GRADIENT
        }, {
            text   = "$sysname ${kernel}",
            x      = CONFIG.TEXT_MARGIN, y = 50,
            colour = COLORS.SECONDARY
        }, {
            text   = "Uptime: ${uptime}",
            x      = CONFIG.TEXT_MARGIN, y = 67,
            colour = COLORS.SECONDARY
        }},
        cpu_block(xc),
        memory_block(xc),
        disk_block(xc),
        network_block(xc),
        processes_block(xc),
        updates_block(xc),
        -- bitcoin_price_block(xc),  -- uncomment to enable
    })
    return _text_settings_cache
end

-- === Main function ===
function conky_draw_text()
    local updates = tonumber(conky_parse("$updates")) or 0
    if updates < CONFIG.UPDATE_INTERVAL then return end
    if not conky_window then return end

    local xc = conky_window.width / 2
    local cs, cr = utils.create_surface()

    for _, v in ipairs(generate_text_settings(xc)) do
        display_text(cr, v)
    end

    utils.destroy_surface(cs, cr)
end
