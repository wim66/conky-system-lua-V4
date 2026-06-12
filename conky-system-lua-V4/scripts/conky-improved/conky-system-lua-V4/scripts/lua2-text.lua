-- lua2-text.lua
-- conky-system-lua V4.2 (improved)
--
-- Fixes vs V4.1:
--   - update_cache() blokkeert niet meer de render thread
--   - Package-update count gelezen uit cache-bestand (geschreven door execi in conky.conf)
--   - Alle conky variabelen correct dynamisch geparsed elke frame
--   - CPU temperatuur werkt op zowel Arch (coretemp) als Debian/Ubuntu (Package id 0)
--   - Process namen correct weergegeven
--   - Memory timing fix: cache pas gebouwd na voldoende updates

local utils = require("utils")
utils.setup_cairo()

-- CONFIG wordt ingesteld nadat settings.lua geladen is door widget.lua
local function get_config()
    return {
        NET_INTERFACE = (type(var_NETWORK) == "string" and var_NETWORK ~= "") and var_NETWORK or "eth0",
        FONT_DEFAULT  = "Dejavu Sans Mono",
        FONT_SIZE     = 14,
        MIN_UPDATES   = 5,    -- wacht N updates zodat conky-waarden stabiel zijn
        TEXT_MARGIN   = 20,
        TEXT_WIDTH    = 240,
    }
end

local COLORS = {
    PRIMARY   = {{0, 0xE7660B, 1}},
    SECONDARY = {{0, 0xFAAD3E, 1}},
    HIGHLIGHT = {{0, 0xDCE142, 1}},
    SUCCESS   = {{0, 0x42E147, 1}},
    PROCESS   = {{0, 0x42E147, 1}},
    GRADIENT  = {{0, 0xE7660B, 1}, {0.5, 0xDCE142, 1}, {1, 0xE7660B, 1}},
}

-- === Helpers ===

local function set_font(cr, t, font_default, font_size_default)
    local slant  = t.italic  and CAIRO_FONT_SLANT_ITALIC  or CAIRO_FONT_SLANT_NORMAL
    local weight = t.bold    and CAIRO_FONT_WEIGHT_BOLD   or CAIRO_FONT_WEIGHT_NORMAL
    if t.oblique then slant = CAIRO_FONT_SLANT_OBLIQUE end
    cairo_select_font_face(cr, t.font_name or font_default, slant, weight)
    cairo_set_font_size(cr, t.font_size or font_size_default)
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

function display_text(cr, t, cfg)
    if not cfg then cfg = get_config() end
    if t.draw_me and conky_parse(tostring(t.draw_me)) ~= "1" then return end

    t.colour  = t.colour  or COLORS.PRIMARY
    t.h_align = t.h_align or "l"
    t.v_align = t.v_align or "b"
    t.angle   = t.angle   or 0

    -- Evalueer de conky variabelen elke frame
    local text = conky_parse(t.text or "")

    -- Trunceer op max_width tekens (voor procesnamen)
    if t.max_width then
        text = text:sub(1, tonumber(t.max_width))
    end

    -- Sla lege strings over (bijv. onbeschikbare sensors)
    if text == "" then return end

    local x = t.x or (conky_window.width / 2)
    local y = t.y or (conky_window.height / 2)

    cairo_save(cr)
    cairo_translate(cr, x, y)
    cairo_rotate(cr, t.angle * math.pi / 180)

    set_font(cr, t, cfg.FONT_DEFAULT, cfg.FONT_SIZE)

    local te = cairo_text_extents_t:create()
    if tolua and tolua.takeownership then tolua.takeownership(te) end
    cairo_text_extents(cr, text, te)

    set_color(cr, t, te)

    local mx = t.h_align == "c" and (-te.width/2 - te.x_bearing)
            or t.h_align == "r" and -te.width
            or 0
    local my = t.v_align == "m" and (-te.height/2 - te.y_bearing)
            or t.v_align == "t" and -te.y_bearing
            or -te.y_bearing

    cairo_move_to(cr, mx, my)
    cairo_show_text(cr, text)
    cairo_restore(cr)
end

-- === Package update count ===
-- Lees een bestand dat door ${execi} in conky-system.conf gevuld wordt.
-- Voeg toe aan conky.text in conky-system.conf:
--
-- ${execi 3600 (apt list --upgradable 2>/dev/null | grep -vc '^Listing') > /tmp/conky_pkg_updates.txt 2>/dev/null || (checkupdates 2>/dev/null | wc -l) > /tmp/conky_pkg_updates.txt 2>/dev/null}

local _pkg_cache       = nil
local _pkg_cache_mtime = 0
local UPDATE_COUNT_FILE = "/tmp/conky_pkg_updates.txt"

local function get_update_count()
    local mtime = 0
    local h = io.popen("stat -c %Y " .. UPDATE_COUNT_FILE .. " 2>/dev/null")
    if h then
        mtime = tonumber(h:read("*a") or "") or 0
        h:close()
    end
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
-- Alle text-strings bevatten conky-variabelen die elke frame geparsed worden
-- door display_text(). De tabellen zelf worden eenmalig gecached.

local function header_block(xc)
    return {
        {
            -- Probeer lsb_release, anders gebruik $distribution
            text      = "${if_existing /usr/bin/lsb_release}${execi 10000 lsb_release -d | cut -f2- | sed 's/^ //'}${else}${distribution}${endif}",
            font_size = 22, bold = true,
            h_align   = "c", x = xc, y = 25,
            colour    = COLORS.GRADIENT,
        },
        {
            text   = "$sysname ${kernel}",
            x      = 20, y = 50,
            colour = COLORS.SECONDARY,
        },
        {
            text   = "Uptime: ${uptime}",
            x      = 20, y = 67,
            colour = COLORS.SECONDARY,
        },
    }
end

local function cpu_block(xc, cfg)
    return {
        {
            -- CPU model: verwijder "CPU" suffix en dubbele spaties
            text      = "${execi 60000 grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //;s/ CPU.*//;s/  */ /g'}",
            font_size = cfg.FONT_SIZE,
            x         = cfg.TEXT_MARGIN, y = 87,
            colour    = COLORS.SECONDARY,
        },
        {
            -- Temperatuur: werkt op Arch (coretemp) én Debian/Ubuntu (Package id 0)
            -- Valt terug op lege string als sensors niet beschikbaar is
            text      = "CPU: ${execi 5 sensors 2>/dev/null | grep -E 'Package id 0|Tdie|Tctl' | head -1 | awk '{print $4}' | tr -d '+' } ${cpu cpu0}%",
            font_size = cfg.FONT_SIZE, bold = true,
            h_align   = "c", x = xc, y = 112,
            colour    = COLORS.HIGHLIGHT,
        },
    }
end

local function memory_block(xc, cfg)
    local y = 195
    return {
        {text="Memory",        h_align="c", x=xc,             y=y+9,  colour=COLORS.HIGHLIGHT},
        {text="Used",                       x=cfg.TEXT_MARGIN, y=y,    colour=COLORS.SECONDARY},
        {text="${mem}",                     x=cfg.TEXT_MARGIN, y=y+18, colour=COLORS.SUCCESS},
        {text="Free",          h_align="r", x=cfg.TEXT_WIDTH,  y=y,    colour=COLORS.SECONDARY},
        {text="${memeasyfree}",h_align="r", x=cfg.TEXT_WIDTH,  y=y+18, colour=COLORS.SUCCESS},
    }
end

local function disk_block(xc, cfg)
    local y = 261
    return {
        {text="Disks",             h_align="c", x=xc,             y=y,    colour=COLORS.HIGHLIGHT},
        {text="Used",                           x=cfg.TEXT_MARGIN, y=y,    colour=COLORS.SECONDARY},
        {text="${fs_used /}",                   x=cfg.TEXT_MARGIN, y=y+19, colour=COLORS.SUCCESS},
        {text="ROOT",              h_align="c", x=xc,             y=y+19, colour=COLORS.SECONDARY},
        {text="Free",              h_align="r", x=cfg.TEXT_WIDTH,  y=y,    colour=COLORS.SECONDARY},
        {text="${fs_free /}",      h_align="r", x=cfg.TEXT_WIDTH,  y=y+19, colour=COLORS.SUCCESS},
        {text="Home",              h_align="c", x=xc,             y=y+54, colour=COLORS.SECONDARY},
        {text="${fs_used /home/}", h_align="l", x=cfg.TEXT_MARGIN, y=y+54, colour=COLORS.SUCCESS},
        {text="${fs_free /home/}", h_align="r", x=cfg.TEXT_WIDTH,  y=y+54, colour=COLORS.SUCCESS},
    }
end

local function network_block(xc, cfg)
    local y   = 355
    local net = cfg.NET_INTERFACE
    return {
        {text="Network speed",                        h_align="c", x=xc,               y=y,    colour=COLORS.HIGHLIGHT},
        {text="Up",                                                x=cfg.TEXT_MARGIN+3, y=y+20, colour=COLORS.SECONDARY},
        {text="${upspeed "   ..net.."}",               h_align="r", x=120,               y=y+20, colour=COLORS.SUCCESS},
        {text="Down",                                              x=142,               y=y+20, colour=COLORS.SECONDARY},
        {text="${downspeed " ..net.."}",               h_align="r", x=cfg.TEXT_WIDTH,    y=y+20, colour=COLORS.SUCCESS},
        {text="Session",                                           x=cfg.TEXT_MARGIN+3, y=y+82, colour=COLORS.SECONDARY},
        {text="${totalup "   ..net.."}",               h_align="r", x=124,               y=y+82, colour=COLORS.SUCCESS},
        {text="${totaldown " ..net.."}",               h_align="r", x=cfg.TEXT_WIDTH,    y=y+82, colour=COLORS.SUCCESS},
    }
end

local function processes_block(xc, cfg)
    local y = 459
    local entries = {{text="Processes", h_align="c", x=xc, y=y, colour=COLORS.HIGHLIGHT}}
    for i = 1, 6 do
        local alpha = math.max(0.3, 1 - (i-1) * 0.14)
        local col   = {{0, 0x42E147, alpha}}
        local row_y = y + 16 + (i-1) * 18
        entries[#entries+1] = {
            text      = "${top name "..i.."}",
            font_size = 16,
            x         = cfg.TEXT_MARGIN,
            y         = row_y,
            colour    = col,
            max_width = 17,
        }
        entries[#entries+1] = {
            text      = "${top cpu "..i.."}%",
            font_size = 16,
            x         = 234,
            y         = row_y,
            h_align   = "r",
            colour    = col,
        }
    end
    return entries
end

-- updates_block gebruikt een functie als text zodat get_update_count()
-- elke frame opnieuw aangeroepen wordt (niet eenmalig bij cache-opbouw)
local function updates_block(xc)
    return {{
        -- Speciale marker: text is een functie die elke frame aangeroepen wordt
        text      = "${lua_parse get_update_count_conky}",
        font_size = 12, bold = true,
        h_align   = "c", x = xc, y = 595,
        colour    = COLORS.HIGHLIGHT,
        _update_fn = true,   -- markering zodat we weten dit is dynamisch
    }}
end

-- Exporteer get_update_count als conky_get_update_count_conky zodat
-- ${lua_parse} het kan aanroepen — OF gebruik gewoon de directe functie
-- We gebruiken een eenvoudigere aanpak: sla de tekst op als een callable
local function updates_block_direct(xc)
    return {{
        _dynamic  = get_update_count,   -- wordt per frame aangeroepen
        font_size = 12, bold = true,
        h_align   = "c", x = xc, y = 595,
        colour    = COLORS.HIGHLIGHT,
    }}
end

-- === Text settings cache ===
-- De tabel wordt eenmalig opgebouwd (structuur + vaste teksten).
-- Dynamische waarden (conky vars) worden elke frame in display_text() geparsed.
-- updates_block heeft een _dynamic functie die elke frame aangeroepen wordt.

local _text_settings_cache = nil
local _cached_xc           = nil

local function generate_text_settings(xc, cfg)
    -- Herbouw als xc veranderd is (bijv. bij venster resize)
    if _text_settings_cache and _cached_xc == xc then
        return _text_settings_cache
    end
    _cached_xc = xc

    local t = {}
    local function append(block)
        for _, v in ipairs(block) do t[#t+1] = v end
    end

    append(header_block(xc))
    append(cpu_block(xc, cfg))
    append(memory_block(xc, cfg))
    append(disk_block(xc, cfg))
    append(network_block(xc, cfg))
    append(processes_block(xc, cfg))
    append(updates_block_direct(xc))
    -- append(bitcoin_price_block(xc))  -- uncomment om Bitcoin te tonen

    _text_settings_cache = t
    return t
end

-- === Main function ===
function conky_draw_text()
    if not conky_window then return end
    local updates = tonumber(conky_parse("$updates")) or 0
    local cfg = get_config()
    if updates < cfg.MIN_UPDATES then return end

    local xc = conky_window.width / 2
    local cs, cr = utils.create_surface()

    for _, v in ipairs(generate_text_settings(xc, cfg)) do
        if v._dynamic then
            -- Maak een tijdelijke kopie met de dynamische tekst ingevuld
            local dv = {}
            for k, val in pairs(v) do dv[k] = val end
            dv.text = v._dynamic()
            display_text(cr, dv, cfg)
        else
            display_text(cr, v, cfg)
        end
    end

    utils.destroy_surface(cs, cr)
end
