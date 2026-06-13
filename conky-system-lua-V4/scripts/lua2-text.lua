-- lua2-text.lua
-- conky-system-lua V4.2 (improved)
-- by @wim66 / verbeterd door Claude

local utils = require("utils")
utils.setup_cairo()

local function get_config()
    return {
        NET_INTERFACE = (type(var_NETWORK) == "string" and var_NETWORK ~= "") and var_NETWORK or "eth0",
        FONT_DEFAULT  = "Dejavu Sans Mono",
        FONT_SIZE     = 14,
        MIN_UPDATES   = 5,
        TEXT_MARGIN   = 20,
        TEXT_WIDTH    = 240,
    }
end

local COLORS = {
    PRIMARY   = {{0, 0xE7660B, 1}},
    SECONDARY = {{0, 0xFAAD3E, 1}},
    HIGHLIGHT = {{0, 0xDCE142, 1}},
    SUCCESS   = {{0, 0x42E147, 1}},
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

-- Teken één tekst-item. t.text mag een conky-variabele string zijn,
-- of t._dynamic een functie die de tekst levert (voor niet-conky dynamische waarden).
function display_text(cr, t, cfg)
    if not cfg then cfg = get_config() end
    if t.draw_me and conky_parse(tostring(t.draw_me)) ~= "1" then return end

    -- Bepaal de tekst: conky-variabele of dynamische functie
    local text
    if t._dynamic then
        text = t._dynamic()
    else
        text = conky_parse(t.text or "")
    end

    -- Trunceer op max_width tekens (procesnamen)
    if t.max_width then
        text = text:sub(1, tonumber(t.max_width))
    end

    -- Verwijder leading/trailing whitespace
    text = text:match("^%s*(.-)%s*$") or text

    if text == "" then return end

    local x = t.x or (conky_window.width / 2)
    local y = t.y or (conky_window.height / 2)

    cairo_save(cr)
    cairo_translate(cr, x, y)
    cairo_rotate(cr, (t.angle or 0) * math.pi / 180)

    set_font(cr, t, cfg.FONT_DEFAULT, cfg.FONT_SIZE)

    local te = cairo_text_extents_t:create()
    if tolua and tolua.takeownership then tolua.takeownership(te) end
    cairo_text_extents(cr, text, te)

    set_color(cr, t, te)

    local h_align = t.h_align or "l"
    local v_align = t.v_align or "b"

    local mx = h_align == "c" and (-te.width/2 - te.x_bearing)
            or h_align == "r" and (-te.width - te.x_bearing)
            or 0
    local my = v_align == "m" and (-te.height/2 - te.y_bearing)
            or v_align == "t" and -te.y_bearing
            or -te.y_bearing

    cairo_move_to(cr, mx, my)
    cairo_show_text(cr, text)
    cairo_restore(cr)
end

-- === Package update count ===
-- Cache-bestanden in /tmp worden ververst via os.execute() op de achtergrond (&).
-- Zo blokkeert de render-thread nooit; de eerste run kan even leeg zijn.

local cache_file_apt    = "/tmp/package_updates_cache_apt.txt"
local cache_file_pacman = "/tmp/package_updates_cache_pacman.txt"
local cache_file_aur    = "/tmp/package_updates_cache_aur.txt"
local cache_duration    = 3600  -- 1 uur

local function last_modified(file)
    local h = io.popen("stat -c %Y " .. file .. " 2>/dev/null")
    local t = tonumber(h:read("*a")) or 0
    h:close()
    return t
end

local function file_exists(path)
    local f = io.open(path, "r")
    if f then f:close(); return true end
    return false
end

local function update_cache()
    -- Eerste keer (bestand bestaat niet): synchroon wachten zodat de cache
    -- direct beschikbaar is. Bij verversen (bestand oud): achtergrond (&).
    local function needs_update(path)
        return not file_exists(path) or (os.time() - last_modified(path)) > cache_duration
    end
    local function run(cmd, is_first_run)
        if is_first_run then
            os.execute(cmd)           -- synchroon: wacht tot klaar
        else
            os.execute(cmd .. " &")   -- achtergrond: blokkeert niet
        end
    end

    local apt_first    = not file_exists(cache_file_apt)
    local pacman_first = not file_exists(cache_file_pacman)
    local aur_first    = not file_exists(cache_file_aur)

    if needs_update(cache_file_apt) then
        run("apt list --upgradable > " .. cache_file_apt .. " 2>/dev/null", apt_first)
    end
    if needs_update(cache_file_pacman) then
        run("checkupdates > " .. cache_file_pacman .. " 2>/dev/null", pacman_first)
    end
    if needs_update(cache_file_aur) then
        local aur = "none"
        for _, path in ipairs({"/usr/bin/yay", "/usr/local/bin/yay", "/usr/bin/paru", "/usr/local/bin/paru"}) do
            local f = io.open(path, "r")
            if f then
                f:close()
                aur = path:match("([^/]+)$")
                break
            end
        end
        if aur == "yay" then
            run("yay -Qua > " .. cache_file_aur .. " 2>/dev/null", aur_first)
        elseif aur == "paru" then
            run("paru -Qua > " .. cache_file_aur .. " 2>/dev/null", aur_first)
        end
    end
end

-- In-memory cache: bestanden alleen herlezen als mtime veranderd is
local _updates_cache            = nil
local _updates_cache_apt_mtime    = 0
local _updates_cache_pacman_mtime = 0
local _updates_cache_aur_mtime    = 0

local function load_package_lines()
    update_cache()

    local apt_mt    = last_modified(cache_file_apt)
    local pacman_mt = last_modified(cache_file_pacman)
    local aur_mt    = last_modified(cache_file_aur)

    if _updates_cache
        and apt_mt    == _updates_cache_apt_mtime
        and pacman_mt == _updates_cache_pacman_mtime
        and aur_mt    == _updates_cache_aur_mtime
    then
        return _updates_cache
    end

    _updates_cache_apt_mtime    = apt_mt
    _updates_cache_pacman_mtime = pacman_mt
    _updates_cache_aur_mtime    = aur_mt

    local lines = {}

    -- Detecteer package manager via bestandssysteem (betrouwbaarder dan command -v)
    local pm = "pacman"
    local apt_f = io.open("/usr/bin/apt", "r")
    if apt_f then apt_f:close(); pm = "apt" end

    if pm == "apt" then
        local f = io.open(cache_file_apt, "r")
        if f then
            for line in f:lines() do
                if not line:match("^Listing") then
                    local name = line:match("^(%S+)/")
                    if name then
                        if #name > 20 then name = name:sub(1, 17) .. "..." end
                        lines[#lines+1] = name
                    end
                end
            end
            f:close()
        end
    else
        local f = io.open(cache_file_pacman, "r")
        if f then
            for line in f:lines() do
                local name = line:match("([^ ]+)")
                if name then lines[#lines+1] = name end
            end
            f:close()
        end
        local fa = io.open(cache_file_aur, "r")
        if fa then
            for line in fa:lines() do
                local name = line:match("([^ ]+)")
                if name then lines[#lines+1] = name end
            end
            fa:close()
        end
    end

    local count = #lines
    local text  = (count == 0) and "System is up-to-date"
                                 or tostring(count) .. " updates available"
    _updates_cache = {{
        text      = text,
        font_size = 12,
        bold      = true,
        h_align   = "c",
        colour    = COLORS.HIGHLIGHT,
    }}
    return _updates_cache
end

-- === Content blocks ===

local function header_block(xc)
    return {
        {
            text      = "${if_existing /usr/bin/lsb_release}${execi 10000 lsb_release -d | cut -f2- | sed 's/^ //'}${else}${distribution}${endif}",
            font_size = 22, bold = true,
            h_align   = "c", x = xc, y = 25,
            colour    = COLORS.GRADIENT,
        },
        {
            text   = "$sysname ${kernel}",
            x = 20, y = 50,
            colour = COLORS.SECONDARY,
        },
        {
            text   = "Uptime: ${uptime}",
            x = 20, y = 67,
            colour = COLORS.SECONDARY,
        },
    }
end

local function cpu_block(xc, cfg)
    return {
        {
            text      = "${execi 6000 cat /proc/cpuinfo | grep -i 'model name' -m 1 | cut -c13- | sed 's/^[^I]*Intel/Intel/' | sed 's/CPU.*$//' | sed 's/@.*$//' | sed 's/  */ /g'}",
            font_size = cfg.FONT_SIZE,
            x = cfg.TEXT_MARGIN, y = 87,
            colour = COLORS.SECONDARY,
        },
        {
            -- grep pakt Package id 0 (Intel/Debian), Tdie of Tctl (AMD/Arch)
            -- xargs verwijdert leading/trailing whitespace incl. het '+' teken via sed
            text      = "CPU: ${execi 5 sensors 2>/dev/null | grep -E 'Package id 0:|Tdie:|Tctl:' | head -1 | awk '{print $4}' | sed 's/+//g'} ${cpu cpu0}%",
            font_size = cfg.FONT_SIZE, bold = true,
            h_align   = "c", x = xc, y = 112,
            colour    = COLORS.HIGHLIGHT,
        },
    }
end

local function memory_block(xc, cfg)
    local y = 195
    return {
        {text = "Memory",        h_align = "c", x = xc,             y = y+9,  colour = COLORS.HIGHLIGHT},
        {text = "Used",                         x = cfg.TEXT_MARGIN, y = y,    colour = COLORS.SECONDARY},
        {text = "${mem}",                       x = cfg.TEXT_MARGIN, y = y+18, colour = COLORS.SUCCESS},
        {text = "Free",          h_align = "r", x = cfg.TEXT_WIDTH,  y = y,    colour = COLORS.SECONDARY},
        {text = "${memeasyfree}",h_align = "r", x = cfg.TEXT_WIDTH,  y = y+18, colour = COLORS.SUCCESS},
    }
end

local function disk_block(xc, cfg)
    local y = 261
    return {
        {text = "Disks",             h_align = "c", x = xc,             y = y,    colour = COLORS.HIGHLIGHT},
        {text = "Used",                             x = cfg.TEXT_MARGIN, y = y,    colour = COLORS.SECONDARY},
        {text = "${fs_used /}",                     x = cfg.TEXT_MARGIN, y = y+19, colour = COLORS.SUCCESS},
        {text = "ROOT",              h_align = "c", x = xc,             y = y+19, colour = COLORS.SECONDARY},
        {text = "Free",              h_align = "r", x = cfg.TEXT_WIDTH,  y = y,    colour = COLORS.SECONDARY},
        {text = "${fs_free /}",      h_align = "r", x = cfg.TEXT_WIDTH,  y = y+19, colour = COLORS.SUCCESS},
        {text = "Home",              h_align = "c", x = xc,             y = y+54, colour = COLORS.SECONDARY},
        {text = "${fs_used /home/}",                x = cfg.TEXT_MARGIN, y = y+54, colour = COLORS.SUCCESS},
        {text = "${fs_free /home/}", h_align = "r", x = cfg.TEXT_WIDTH,  y = y+54, colour = COLORS.SUCCESS},
    }
end

local function network_block(xc, cfg)
    local y   = 355
    local net = cfg.NET_INTERFACE
    return {
        {text = "Network speed",           h_align = "c", x = xc,               y = y,    colour = COLORS.HIGHLIGHT},
        {text = "Up",                                     x = cfg.TEXT_MARGIN+3, y = y+20, colour = COLORS.SECONDARY},
        {text = "${upspeed "   ..net.."}",  h_align = "r", x = 120,               y = y+20, colour = COLORS.SUCCESS},
        {text = "Down",                                   x = 142,               y = y+20, colour = COLORS.SECONDARY},
        {text = "${downspeed " ..net.."}",  h_align = "r", x = cfg.TEXT_WIDTH,    y = y+20, colour = COLORS.SUCCESS},
        {text = "Session",                                x = cfg.TEXT_MARGIN+3, y = y+82, colour = COLORS.SECONDARY},
        {text = "${totalup "   ..net.."}",  h_align = "r", x = 124,               y = y+82, colour = COLORS.SUCCESS},
        {text = "${totaldown " ..net.."}",  h_align = "r", x = cfg.TEXT_WIDTH,    y = y+82, colour = COLORS.SUCCESS},
    }
end

local function processes_block(xc, cfg)
    local y = 459
    local entries = {{text = "Processes", h_align = "c", x = xc, y = y, colour = COLORS.HIGHLIGHT}}
    for i = 1, 6 do
        local alpha = math.max(0.35, 1 - (i-1) * 0.13)
        local col   = {{0, 0x42E147, alpha}}
        local row_y = y + 16 + (i-1) * 18
        -- Naam: links uitgelijnd, afgekapt op 17 tekens
        entries[#entries+1] = {
            text      = "${top name "..i.."}",
            font_size = cfg.FONT_SIZE,
            x         = cfg.TEXT_MARGIN,
            y         = row_y,
            colour    = col,
            max_width = 17,
        }
        -- Percentage: rechts uitgelijnd op TEXT_WIDTH
        entries[#entries+1] = {
            text      = "${top cpu "..i.."}%",
            font_size = cfg.FONT_SIZE,
            x         = cfg.TEXT_WIDTH,
            y         = row_y,
            h_align   = "r",
            colour    = col,
        }
    end
    return entries
end

local function updates_block(xc)
    local t = load_package_lines()
    t[1].x = xc
    t[1].y = 595
    return t
end

-- Bitcoin price function
local function bitcoin_price_block(xc)
    local base_y = 615
    return {
        {
            text = "Bitcoin Price",
            h_align = "c",
            x = xc,
            y = base_y,
            colour = COLORS.HIGHLIGHT
        },
        {
            text = "${execi 300 ./scripts/get_bitcoin_price.sh}${cat ./bitcoin_price.txt}",
            h_align = "c",
            x = xc,
            y = base_y + 15,
            colour = COLORS.SUCCESS
        }
    }
end

-- === Text settings cache ===

local _cache    = nil
local _cache_xc = nil

local function generate_text_settings(xc, cfg)
    if _cache and _cache_xc == xc then return _cache end
    _cache_xc = xc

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
    append(updates_block(xc))
    append(bitcoin_price_block(xc))

    _cache = t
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
        display_text(cr, v, cfg)
    end

    utils.destroy_surface(cs, cr)
end
