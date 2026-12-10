--[[--
E-ink image renderer (pure Lua — no KOReader APIs).

Builds a grayscale canvas (0 = black, 255 = white), draws a weather
dashboard with the built-in 5x7 bitmap font (font5x7.lua) and simple
geometric weather icons, and encodes it with png.lua.

Layout (default 1072x1448, Kindle Paperwhite 4) is computed by
render.layout() first: every text line is measured and its scale is
reduced until it fits inside the margins. render() then draws exactly
that layout, so text can never overflow the image at any configured size.

The designs are tuned at 1072 px (the smaller side of a Paperwhite 4
screen). render.unit() scales fixed gaps and font scales proportionally
to the smaller screen side, so the same design keeps its proportions on
a 600x800 reader and on a 1404x1872 one. At 1072x1448 the unit is 1, so
the classic design renders exactly as before; margins and vertical
positions were already proportional (percentages of W/H).

Canvas pixels are a flat 1-based table, row-major (pixels[y*w+x]).
--]]--

local font = require("font5x7")
local i18n = require("i18n")
local png = require("png")
local weather = require("weather")
local weather_codes = require("weather_codes")

local render = {}

--- Layout scale unit for a config: smaller screen side / 1072,
-- clamped to [0.25, 2]. 1 at Paperwhite 4 size, ~0.56 at 600x800,
-- ~1.31 at 1404x1872.
function render.unit(cfg)
    local m = math.min(cfg.screen_width, cfg.screen_height)
    local u = m / 1072
    if u < 0.25 then u = 0.25 elseif u > 2 then u = 2 end
    return u
end

-- Scale a fixed pixel gap by the layout unit (at least 1 px).
local function px(n, u) return math.max(1, math.floor(n * u + 0.5)) end
-- Scale a font scale by the layout unit (at least scale 1).
local function sc(s, u) return math.max(1, math.floor(s * u + 0.5)) end

render.BLACK = 0
render.WHITE = 255
render.GRAY = 128

-- ------------------------------------------------------------------ canvas
function render.new_canvas(width, height)
    local pixels = {}
    for i = 1, width * height do pixels[i] = 255 end
    local canvas = { w = width, h = height, pixels = pixels }
    function canvas:set(x, y, color)
        x, y = math.floor(x), math.floor(y)
        if x >= 1 and x <= self.w and y >= 1 and y <= self.h then
            self.pixels[(y - 1) * self.w + x] = color
        end
    end
    function canvas:get(x, y)
        x, y = math.floor(x), math.floor(y)
        if x >= 1 and x <= self.w and y >= 1 and y <= self.h then
            return self.pixels[(y - 1) * self.w + x]
        end
        return nil
    end
    function canvas:fill_rect(x, y, w, h, color)
        for yy = y, y + h - 1 do
            for xx = x, x + w - 1 do self:set(xx, yy, color) end
        end
    end
    function canvas:hline(x, y, w, color)
        for xx = x, x + w - 1 do self:set(xx, y, color) end
    end
    function canvas:vline(x, y, h, color)
        for yy = y, y + h - 1 do self:set(x, yy, color) end
    end
    -- Bresenham line.
    function canvas:line(x0, y0, x1, y1, color)
        local dx, dy = math.abs(x1 - x0), -math.abs(y1 - y0)
        local sx, sy = x0 < x1 and 1 or -1, y0 < y1 and 1 or -1
        local err = dx + dy
        while true do
            self:set(x0, y0, color)
            if x0 == x1 and y0 == y1 then break end
            local e2 = 2 * err
            if e2 >= dy then err, x0 = err + dy, x0 + sx end
            if e2 <= dx then err, y0 = err + dx, y0 + sy end
        end
    end
    function canvas:circle(cx, cy, r, color, filled)
        local x, y, err = 0, r, 1 - r
        while x <= y do
            if filled then
                for xx = cx - x, cx + x do
                    self:set(xx, cy + y, color) self:set(xx, cy - y, color)
                end
                for xx = cx - y, cx + y do
                    self:set(xx, cy + x, color) self:set(xx, cy - x, color)
                end
            else
                self:set(cx + x, cy + y, color) self:set(cx - x, cy + y, color)
                self:set(cx + x, cy - y, color) self:set(cx - x, cy - y, color)
                self:set(cx + y, cy + x, color) self:set(cx - y, cy + x, color)
                self:set(cx + y, cy - x, color) self:set(cx - y, cy - x, color)
            end
            x = x + 1
            if err < 0 then err = err + 2 * x + 1
            else y = y - 1 err = err + 2 * (x - y) + 1 end
        end
    end
    return canvas
end

-- ------------------------------------------------------------------- icons
local function draw_cloud(canvas, cx, cy, size, color)
    local r = math.floor(size / 4)
    canvas:circle(cx - r, cy, r, color, true)
    canvas:circle(cx + r, cy - math.floor(r / 2), r, color, true)
    canvas:circle(cx, cy - r, r, color, true)
    canvas:fill_rect(cx - 2 * r, cy, 4 * r, r, color)
end

--- Draw a weather icon centred at (cx, cy); `size` is its bounding box.
-- Every element scales with `size` (no fixed pixel sizes): the icon
-- looks the same at 64 px in a strip and at 365 px as a hero.
-- Drizzle and rain are different icons (short vertical dashes vs
-- long slanted lines); the snow dots, the storm bolt, the fog lines
-- and the "?" all scale with `size`.
function render.draw_icon(canvas, icon, cx, cy, size, color)
    color = color or render.BLACK
    if icon == "sun" then
        -- Small disc (size/5) and short rays: the old rays reached
        -- r + half - gap, sticking out past the icon's own box.
        -- Rays are now short stubs, roughly like the small ° ring
        -- next to the temperature digits.
        local r = math.floor(size / 5)
        local gap = math.max(2, math.floor(size / 20))
        local ray_len = math.max(3, math.floor(size / 8))
        canvas:circle(cx, cy, r, color, true)
        for i = 0, 7 do
            local a = i * math.pi / 4
            local x0 = cx + math.floor(math.cos(a) * (r + gap))
            local y0 = cy + math.floor(math.sin(a) * (r + gap))
            local x1 = cx + math.floor(math.cos(a) * (r + gap + ray_len))
            local y1 = cy + math.floor(math.sin(a) * (r + gap + ray_len))
            canvas:line(x0, y0, x1, y1, color)
        end
    elseif icon == "partly" then
        -- Small sun with rays, top-left, behind a cloud.
        local sr = math.floor(size / 8)
        local scx, scy = cx - math.floor(size / 5), cy - math.floor(size / 5)
        local gap = math.max(2, math.floor(size / 24))
        canvas:circle(scx, scy, sr, color, true)
        for i = 0, 7 do
            local a = i * math.pi / 4
            local x0 = scx + math.floor(math.cos(a) * (sr + gap))
            local y0 = scy + math.floor(math.sin(a) * (sr + gap))
            local x1 = scx + math.floor(math.cos(a) * (sr + math.floor(size / 14)))
            local y1 = scy + math.floor(math.sin(a) * (sr + math.floor(size / 14)))
            canvas:line(x0, y0, x1, y1, color)
        end
        draw_cloud(canvas, cx + math.floor(size / 8), cy + math.floor(size / 8),
                   math.floor(size * 0.6), color)
    elseif icon == "cloud" then
        draw_cloud(canvas, cx, cy, size, color)
    elseif icon == "fog" then
        draw_cloud(canvas, cx, cy - math.floor(size / 6), math.floor(size * 0.7), color)
        local step = math.max(4, math.floor(size / 12))
        local len = math.floor(size * 0.9)
        for i = 0, 2 do
            canvas:hline(cx - math.floor(len / 2),
                         cy + math.floor(size / 6) + i * step, len, color)
        end
    elseif icon == "drizzle" then
        -- Light drizzle: short vertical dashes (rain has long slanted lines).
        draw_cloud(canvas, cx, cy - math.floor(size / 5), math.floor(size * 0.7), color)
        local len = math.max(3, math.floor(size / 10))
        for i = -1, 1 do
            local x = cx + i * math.floor(size / 4)
            canvas:vline(x, cy + math.floor(size / 6), len, color)
        end
    elseif icon == "rain" then
        draw_cloud(canvas, cx, cy - math.floor(size / 5), math.floor(size * 0.7), color)
        local slant = math.max(2, math.floor(size / 16))
        local len = math.floor(size / 4)
        for i = -1, 1 do
            local x = cx + i * math.floor(size / 4)
            canvas:line(x, cy + math.floor(size / 8),
                        x - slant, cy + math.floor(size / 8) + len, color)
        end
    elseif icon == "snow" then
        draw_cloud(canvas, cx, cy - math.floor(size / 5), math.floor(size * 0.7), color)
        local r = math.max(2, math.floor(size / 24))
        for i = -1, 1 do
            local x = cx + i * math.floor(size / 4)
            canvas:circle(x, cy + math.floor(size / 4), r, color, true)
        end
    elseif icon == "storm" then
        draw_cloud(canvas, cx, cy - math.floor(size / 5), math.floor(size * 0.7), color)
        local x = cx
        local y = cy + math.floor(size / 8)
        local dx = math.max(2, math.floor(size / 20))
        local dy = math.max(4, math.floor(size / 9))
        canvas:line(x, y, x - dx, y + dy, color)
        canvas:line(x - dx, y + dy, x + math.floor(dx / 2), y + dy, color)
        canvas:line(x + math.floor(dx / 2), y + dy,
                    x - math.floor(dx / 2), y + 2 * dy, color)
    else -- "unknown"
        local s = math.max(2, math.floor(size / 36))
        local w = font.text_width("?", s)
        font.draw(canvas, "?", cx - math.floor(w / 2),
                  cy - math.floor(s * 7 / 2), s, color)
    end
end

-- ------------------------------------------------------------------ layout
-- Fit `text` into `max_width` by shrinking the scale from `scale` down to 1.
local function fit_text(text, scale, max_width)
    while scale > 1 and font.text_width(text, scale) > max_width do
        scale = scale - 1
    end
    return scale, font.text_width(text, scale)
end

local function layout_classic(w, cfg)
    local W, H = cfg.screen_width, cfg.screen_height
    local u = render.unit(cfg)
    local margin = math.floor(W * 0.052) -- ~56 px at 1072 wide
    local inner = W - 2 * margin
    local lang = cfg.language
    local L = {}
    local overflow = {}

    local function add(kind, text, scale, y, align)
        local s, tw = fit_text(text, scale, inner)
        if tw > inner then overflow[#overflow + 1] = text end
        local x = margin
        if align == "center" then x = math.floor((W - tw) / 2)
        elseif align == "right" then x = W - margin - tw end
        L[#L + 1] = { kind = kind, text = text, scale = s, x = x, y = y, width = tw }
        return L[#L]
    end

    local y = math.floor(H * 0.033)
    local s_loc = sc(4, u)
    add("location", cfg.location_name, s_loc, y, "left")
    y = y + s_loc * 7 + px(14, u)
    local when = weather.format_time(w.time) or ""
    local date = ""
    if type(w.time) == "string" then date = string.sub(w.time, 1, 10) end
    local sub = date
    if when ~= "" then sub = sub .. "  " .. when end
    if sub ~= "" then add("datetime", sub, sc(2, u), y, "left") end

    local icon_y = math.floor(H * 0.20)
    local icon_size = math.floor(W * 0.30)
    L[#L + 1] = { kind = "icon", icon = weather_codes.icon_for(w.weather_code),
                  cx = math.floor(W / 2), cy = icon_y, size = icon_size }

    local temp_y = math.floor(H * 0.36)
    local s_temp = sc(12, u)
    add("temp", weather.format_temperature(w.temperature, cfg.temperature_unit),
        s_temp, temp_y, "center")
    local cond_y = temp_y + s_temp * 7 + px(26, u)
    local s_cond = sc(4, u)
    add("condition", weather.describe(w, lang), s_cond, cond_y, "center")

    local feels_y = cond_y + s_cond * 7 + px(22, u)
    if w.apparent_temperature ~= nil then
        local feels_label = i18n.labels(lang).feels_like
        add("feels", feels_label .. " " ..
            weather.format_temperature(w.apparent_temperature, cfg.temperature_unit),
            sc(3, u), feels_y, "center")
    end

    local divider_y = math.floor(H * 0.58)
    L[#L + 1] = { kind = "divider", y = divider_y, x1 = margin, x2 = W - margin }

    -- Detail rows: label left, value right.
    local labels = i18n.labels(lang)
    local rows = {}
    if w.humidity ~= nil then
        rows[#rows + 1] = { labels.humidity, tostring(math.floor(w.humidity + 0.5)) .. "%" }
    end
    if w.wind_speed ~= nil then
        local v = weather.format_wind_speed(w.wind_speed, cfg.wind_speed_unit)
        local dir = weather.wind_compass(w.wind_direction)
        if dir then v = v .. " " .. dir end
        rows[#rows + 1] = { labels.wind, v }
    end
    if w.pressure ~= nil then
        rows[#rows + 1] = { labels.pressure, tostring(math.floor(w.pressure + 0.5)) .. " hPa" }
    end
    if w.cloud_cover ~= nil then
        rows[#rows + 1] = { labels.cloud, tostring(math.floor(w.cloud_cover + 0.5)) .. "%" }
    end
    if w.precipitation ~= nil then
        rows[#rows + 1] = { labels.precip, string.format("%.1f mm", w.precipitation) }
    end
    if w.wind_gusts ~= nil then
        rows[#rows + 1] = { labels.gusts, weather.format_wind_speed(w.wind_gusts, cfg.wind_speed_unit) }
    end
    local row_y = divider_y + px(34, u)
    local s_row = sc(3, u)
    local row_h = s_row * 7 + px(26, u)
    for _, row in ipairs(rows) do
        add("detail_label", row[1], s_row, row_y, "left")
        add("detail_value", row[2], s_row, row_y, "right")
        row_y = row_y + row_h
    end
    -- Bottom edge of the detail rows (or the divider, when there are none).
    local details_bottom = divider_y
    if #rows > 0 then
        details_bottom = divider_y + px(34, u) + (#rows - 1) * row_h + s_row * 7
    end

    -- Daily strip (3 days) + footer, anchored from the bottom so the
    -- credit can never sit on top of the forecast. The strip's content
    -- spans strip_y .. strip_y+152*u (date, icon, temps, precip %); the
    -- footer sits 10 px below it and 8 px above the 6 px bottom frame.
    -- Previously the footer was placed at a fixed H-44, which landed on
    -- the middle day's temps at 1072x1448.
    local footer_scale = sc(2, u)
    local footer_h = footer_scale * 7 -- 14 px at u == 1
    local footer_y = H - px(6, u) - px(8, u) - footer_h
    local strip_y = nil
    if cfg.show_daily and w.daily then
        local anchored_y = footer_y - px(10, u) - px(152, u)
        if anchored_y - px(26, u) >= details_bottom + px(20, u) then
            strip_y = anchored_y
        else
            -- Screen too short for the anchored strip (e.g. 320x240):
            -- keep the legacy positions. The footer at H-44 stays clear
            -- of the forecast boxes there (the strip is pushed mostly
            -- below the fold), so this fallback keeps that guarantee.
            -- H-44 is deliberately absolute, not scaled: scaling it down
            -- would push the footer into the strip's icons.
            strip_y = H - math.floor(H * 0.115)
            footer_y = H - 44
        end
        L[#L + 1] = { kind = "divider", y = strip_y - px(26, u), x1 = margin, x2 = W - margin }
        local n = math.min(#w.daily, 3)
        local col_w = math.floor(inner / n)
        for i = 1, n do
            local day = w.daily[i]
            local cx = margin + math.floor((i - 0.5) * col_w)
            local dlabel = weather.format_day(day.date)
            local s1, tw1 = fit_text(dlabel, sc(2, u), col_w)
            L[#L + 1] = { kind = "day_date", text = dlabel, scale = s1,
                          x = cx - math.floor(tw1 / 2), y = strip_y, width = tw1 }
            local ic = day.weather_code and weather_codes.icon_for(day.weather_code) or "unknown"
            L[#L + 1] = { kind = "day_icon", icon = ic, cx = cx,
                          cy = strip_y + px(62, u), size = px(64, u) }
            local temps = ""
            if day.temp_max ~= nil and day.temp_min ~= nil then
                temps = weather.format_temperature(day.temp_max, cfg.temperature_unit)
                    .. " / " .. weather.format_temperature(day.temp_min, cfg.temperature_unit)
            end
            local s2, tw2 = fit_text(temps, sc(3, u), col_w)
            L[#L + 1] = { kind = "day_temps", text = temps, scale = s2,
                          x = cx - math.floor(tw2 / 2), y = strip_y + px(104, u), width = tw2 }
            if day.precip_probability ~= nil then
                local pp = tostring(math.floor(day.precip_probability + 0.5)) .. "%"
                local s3, tw3 = fit_text(pp, sc(2, u), col_w)
                L[#L + 1] = { kind = "day_precip", text = pp, scale = s3,
                              x = cx - math.floor(tw3 / 2), y = strip_y + px(138, u), width = tw3 }
            end
        end
    end

    local footer = "Open-Meteo"
    local fs, fw = fit_text(footer, footer_scale, inner)
    L[#L + 1] = { kind = "footer", text = footer, scale = fs,
                  x = math.floor((W - fw) / 2), y = footer_y, width = fw }

    return { width = W, height = H, elements = L, overflow = overflow }
end


--- Shared layout context for the alternative designs.
local function new_ctx(w, cfg)
    local W, H = cfg.screen_width, cfg.screen_height
    local margin = math.floor(W * 0.052)
    local inner = W - 2 * margin
    local ctx = { W = W, H = H, margin = margin, inner = inner,
                  u = render.unit(cfg),
                  lang = cfg.language, L = {}, overflow = {} }
    function ctx.add(kind, text, scale, y, align)
        -- Scales are given at the 1072 px reference size and scaled
        -- to this screen here, so callers pass plain numbers.
        local s, tw = fit_text(text, sc(scale, ctx.u), ctx.inner)
        if tw > ctx.inner then ctx.overflow[#ctx.overflow + 1] = text end
        local x = ctx.margin
        if align == "center" then x = math.floor((ctx.W - tw) / 2)
        elseif align == "right" then x = ctx.W - ctx.margin - tw end
        ctx.L[#ctx.L + 1] = { kind = kind, text = text, scale = s, x = x, y = y, width = tw }
        return ctx.L[#ctx.L]
    end
    function ctx.header()
        local y = math.floor(ctx.H * 0.033)
        local loc = ctx.add("location", cfg.location_name, 4, y, "left")
        y = y + loc.scale * 7 + px(14, ctx.u)
        local when = weather.format_time(w.time) or ""
        local date = ""
        if type(w.time) == "string" then date = string.sub(w.time, 1, 10) end
        local sub = date
        if when ~= "" then sub = sub .. "  " .. when end
        if sub ~= "" then ctx.add("datetime", sub, 2, y, "left") end
        return y + sc(2, ctx.u) * 7 + px(14, ctx.u)
    end
    function ctx.footer()
        local fs, fw = fit_text("Open-Meteo", sc(2, ctx.u), ctx.inner)
        ctx.L[#ctx.L + 1] = { kind = "footer", text = "Open-Meteo", scale = fs,
                      x = math.floor((ctx.W - fw) / 2),
                      y = ctx.H - px(6, ctx.u) - px(8, ctx.u) - fs * 7, width = fw }
    end
    function ctx.detail_rows(rows, y, scale, row_h)
        for _, row in ipairs(rows) do
            ctx.add("detail_label", row[1], scale, y, "left")
            ctx.add("detail_value", row[2], scale, y, "right")
            y = y + row_h
        end
        return y
    end
    return ctx
end

local function detail_rows_for(w, cfg)
    local labels = i18n.labels(cfg.language)
    local rows = {}
    if w.humidity ~= nil then
        rows[#rows + 1] = { labels.humidity, tostring(math.floor(w.humidity + 0.5)) .. "%" }
    end
    if w.wind_speed ~= nil then
        local v = weather.format_wind_speed(w.wind_speed, cfg.wind_speed_unit)
        local dir = weather.wind_compass(w.wind_direction)
        if dir then v = v .. " " .. dir end
        rows[#rows + 1] = { labels.wind, v }
    end
    if w.pressure ~= nil then
        rows[#rows + 1] = { labels.pressure, tostring(math.floor(w.pressure + 0.5)) .. " hPa" }
    end
    if w.cloud_cover ~= nil then
        rows[#rows + 1] = { labels.cloud, tostring(math.floor(w.cloud_cover + 0.5)) .. "%" }
    end
    if w.precipitation ~= nil then
        rows[#rows + 1] = { labels.precip, string.format("%.1f mm", w.precipitation) }
    end
    if w.wind_gusts ~= nil then
        rows[#rows + 1] = { labels.gusts, weather.format_wind_speed(w.wind_gusts, cfg.wind_speed_unit) }
    end
    return rows
end

local function daily_strip(ctx, w, cfg, y, icon_size, date_scale, temp_scale, precip_scale, first, count)
    local u = ctx.u
    icon_size = px(icon_size, u)
    date_scale = sc(date_scale, u)
    temp_scale = sc(temp_scale, u)
    precip_scale = sc(precip_scale, u)
    local W, margin, inner = ctx.W, ctx.margin, ctx.inner
    ctx.L[#ctx.L + 1] = { kind = "divider", y = y - px(26, u), x1 = margin, x2 = W - margin }
    if not (cfg.show_daily and w.daily) then return y end
    first = first or 1
    count = count or 3
    local n = math.min(count, #w.daily - first + 1)
    if n <= 0 then return y end
    local col_w = math.floor(inner / n)
    for i = 1, n do
        local day = w.daily[first + i - 1]
        local cx = margin + math.floor((i - 0.5) * col_w)
        local dlabel = weather.format_day(day.date)
        local s1, tw1 = fit_text(dlabel, date_scale, col_w - px(16, u))
        ctx.L[#ctx.L + 1] = { kind = "day_date", text = dlabel, scale = s1,
                      x = cx - math.floor(tw1 / 2), y = y, width = tw1 }
        local ic = day.weather_code and weather_codes.icon_for(day.weather_code) or "unknown"
        ctx.L[#ctx.L + 1] = { kind = "day_icon", icon = ic, cx = cx,
                      cy = y + px(38, u) + math.floor(icon_size / 2), size = icon_size }
        local temps = ""
        if day.temp_max ~= nil and day.temp_min ~= nil then
            temps = weather.format_temperature(day.temp_max, cfg.temperature_unit)
                .. " / " .. weather.format_temperature(day.temp_min, cfg.temperature_unit)
        end
        local s2, tw2 = fit_text(temps, temp_scale, col_w - px(16, u))
        ctx.L[#ctx.L + 1] = { kind = "day_temps", text = temps, scale = s2,
                      x = cx - math.floor(tw2 / 2), y = y + px(38, u) + icon_size + px(10, u), width = tw2 }
        if day.precip_probability ~= nil then
            local pp = tostring(math.floor(day.precip_probability + 0.5)) .. "%"
            local s3, tw3 = fit_text(pp, precip_scale, col_w - px(16, u))
            ctx.L[#ctx.L + 1] = { kind = "day_precip", text = pp, scale = s3,
                          x = cx - math.floor(tw3 / 2),
                          y = y + px(38, u) + icon_size + px(10, u) + temp_scale * 7 + px(12, u), width = tw3 }
        end
    end
    return y + px(38, u) + icon_size + px(10, u) + temp_scale * 7 + px(12, u) + precip_scale * 7
end

--- Minimal: location + date, one big icon, one huge temperature,
-- condition and feels-like. No detail rows, no forecast strip.
local function layout_minimal(w, cfg)
    local ctx = new_ctx(w, cfg)
    ctx.header()
    local W, H = ctx.W, ctx.H
    local u = ctx.u
    local icon_size = math.floor(W * 0.38)
    ctx.L[#ctx.L + 1] = { kind = "icon", icon = weather_codes.icon_for(w.weather_code),
                  cx = math.floor(W / 2), cy = math.floor(H * 0.27), size = icon_size }
    local temp_y = math.floor(H * 0.47)
    local temp_el = ctx.add("temp", weather.format_temperature(w.temperature, cfg.temperature_unit),
        16, temp_y, "center")
    local cond_y = temp_y + temp_el.scale * 7 + px(30, u)
    local cond_el = ctx.add("condition", weather.describe(w, cfg.language), 5, cond_y, "center")
    if w.apparent_temperature ~= nil then
        local feels_y = cond_y + cond_el.scale * 7 + px(24, u)
        ctx.add("feels", i18n.labels(cfg.language).feels_like .. " " ..
            weather.format_temperature(w.apparent_temperature, cfg.temperature_unit),
            3, feels_y, "center")
    end
    ctx.footer()
    return { width = W, height = H, elements = ctx.L, overflow = ctx.overflow }
end

--- Forecast: one big "today" (current conditions, centred, huge)
-- and a 4-day grid below it — each of the next 4 days takes a
-- quarter of the width. The strip is the whole point of this design:
-- no detail rows, just 5 days of icons.
local function layout_forecast(w, cfg)
    local ctx = new_ctx(w, cfg)
    local header_bottom = ctx.header()
    local W, H, margin = ctx.W, ctx.H, ctx.margin
    local u = ctx.u
    -- The 4-day grid is anchored at the bottom; its height is fixed
    -- by its element sizes, so compute it first.
    local footer_top = H - px(6, u) - px(8, u) - sc(2, u) * 7 - px(10, u)
    local grid_h = px(38, u) + px(140, u) + px(10, u)
        + sc(4, u) * 7 + px(12, u) + sc(3, u) * 7
    local grid_y = footer_top - px(10, u) - grid_h
    local band_top = header_bottom
    local band_bottom = grid_y - px(26, u)  -- daily_strip draws its divider there
    local band_h = band_bottom - band_top
    -- Today, big and centred. The icon is sized to the band, so a
    -- short screen cannot push the hero into the grid, and the
    -- temperature sits at 60% of the band, always above the icon.
    local icon_size = math.floor(W * 0.34)
    local max_icon = math.floor(band_h * 0.45)
    if icon_size > max_icon then icon_size = math.max(1, max_icon) end
    local icon_cy = band_top + math.floor(band_h * 0.30)
    ctx.L[#ctx.L + 1] = { kind = "icon", icon = weather_codes.icon_for(w.weather_code),
                  cx = math.floor(W / 2), cy = icon_cy, size = icon_size }
    local temp_y = band_top + math.floor(band_h * 0.60)
    local temp_el = ctx.add("temp", weather.format_temperature(w.temperature, cfg.temperature_unit),
        14, temp_y, "center")
    local cond_y = temp_y + temp_el.scale * 7 + px(28, u)
    local cond_el = ctx.add("condition", weather.describe(w, cfg.language), 5, cond_y, "center")
    if w.apparent_temperature ~= nil then
        local feels_y = cond_y + cond_el.scale * 7 + px(22, u)
        if feels_y + sc(3, u) * 7 <= band_bottom then
            ctx.add("feels", i18n.labels(cfg.language).feels_like .. " " ..
                weather.format_temperature(w.apparent_temperature, cfg.temperature_unit),
                3, feels_y, "center")
        end
    end
    -- The next 4 days (daily[2..5]), one quarter of the width each.
    daily_strip(ctx, w, cfg, grid_y, 140, 4, 4, 3, 2, 4)
    ctx.footer()
    return { width = W, height = H, elements = ctx.L, overflow = ctx.overflow }
end

--- Compute the layout for a weather table + config, in the configured
-- design (cfg.design: "classic", "minimal" or "forecast").
-- Returns a table of drawn elements; `overflow` lists any line that still
-- does not fit even at scale 1 (should be empty at every supported size).
function render.layout(w, cfg)
    local design = (cfg and cfg.design) or "classic"
    if design == "minimal" then return layout_minimal(w, cfg) end
    if design == "forecast" then return layout_forecast(w, cfg) end
    return layout_classic(w, cfg)
end

--- Render a weather table + config into {width, height, pixels, png, layout}.
function render.render(w, cfg)
    local layout = render.layout(w, cfg)
    local canvas = render.new_canvas(layout.width, layout.height)
    -- Frame (thickness scales with the layout unit, 6 px at u == 1).
    local frame = px(6, render.unit(cfg))
    canvas:fill_rect(1, 1, layout.width, frame, render.BLACK)
    canvas:fill_rect(1, layout.height - frame + 1, layout.width, frame, render.BLACK)
    for _, el in ipairs(layout.elements) do
        if el.kind == "icon" or el.kind == "day_icon" then
            render.draw_icon(canvas, el.icon, el.cx, el.cy, el.size, render.BLACK)
        elseif el.kind == "divider" then
            canvas:hline(el.x1, el.y, el.x2 - el.x1, render.BLACK)
            canvas:hline(el.x1, el.y + 1, el.x2 - el.x1, render.BLACK)
        elseif el.text then
            font.draw(canvas, el.text, el.x, el.y, el.scale, render.BLACK)
        end
    end
    local png_bytes = png.encode(layout.width, layout.height, canvas.pixels)
    return { width = layout.width, height = layout.height,
             pixels = canvas.pixels, png = png_bytes, layout = layout }
end

return render
