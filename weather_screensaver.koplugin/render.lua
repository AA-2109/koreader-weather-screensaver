--[[--
E-ink image renderer (pure Lua — no KOReader APIs).

Builds a grayscale canvas (0 = black, 255 = white), draws a weather
dashboard with the built-in 5x7 bitmap font (font5x7.lua) and simple
geometric weather icons, and encodes it with png.lua.

Layout (default 1072x1448, Kindle Paperwhite 4) is computed by
render.layout() first: every text line is measured and its scale is
reduced until it fits inside the margins. render() then draws exactly
that layout, so text can never overflow the image at any configured size.

Canvas pixels are a flat 1-based table, row-major (pixels[y*w+x]).
--]]--

local font = require("font5x7")
local i18n = require("i18n")
local png = require("png")
local weather = require("weather")
local weather_codes = require("weather_codes")

local render = {}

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
function render.draw_icon(canvas, icon, cx, cy, size, color)
    color = color or render.BLACK
    local half = math.floor(size / 2)
    if icon == "sun" then
        local r = math.floor(size / 4)
        canvas:circle(cx, cy, r, color, true)
        for i = 0, 7 do
            local a = i * math.pi / 4
            local x0 = cx + math.floor(math.cos(a) * (r + 6))
            local y0 = cy + math.floor(math.sin(a) * (r + 6))
            local x1 = cx + math.floor(math.cos(a) * (r + half - 6))
            local y1 = cy + math.floor(math.sin(a) * (r + half - 6))
            canvas:line(x0, y0, x1, y1, color)
        end
    elseif icon == "partly" then
        local r = math.floor(size / 6)
        canvas:circle(cx - math.floor(size / 5), cy - math.floor(size / 5), r, color, true)
        draw_cloud(canvas, cx + math.floor(size / 8), cy + math.floor(size / 8),
                   math.floor(size * 0.6), color)
    elseif icon == "cloud" then
        draw_cloud(canvas, cx, cy, size, color)
    elseif icon == "fog" then
        draw_cloud(canvas, cx, cy - math.floor(size / 6), math.floor(size * 0.7), color)
        for i = 0, 2 do
            canvas:hline(cx - half, cy + math.floor(size / 6) + i * 10, size, color)
        end
    elseif icon == "drizzle" or icon == "rain" then
        draw_cloud(canvas, cx, cy - math.floor(size / 5), math.floor(size * 0.7), color)
        for i = -1, 1 do
            local x = cx + i * math.floor(size / 4)
            canvas:line(x, cy + math.floor(size / 6), x - 6, cy + math.floor(size / 3), color)
        end
    elseif icon == "snow" then
        draw_cloud(canvas, cx, cy - math.floor(size / 5), math.floor(size * 0.7), color)
        for i = -1, 1 do
            local x = cx + i * math.floor(size / 4)
            canvas:circle(x, cy + math.floor(size / 4), 4, color, true)
        end
    elseif icon == "storm" then
        draw_cloud(canvas, cx, cy - math.floor(size / 5), math.floor(size * 0.7), color)
        local x = cx
        local y = cy + math.floor(size / 8)
        canvas:line(x, y, x - 8, y + 18, color)
        canvas:line(x - 8, y + 18, x + 4, y + 18, color)
        canvas:line(x + 4, y + 18, x - 4, y + 38, color)
    else -- "unknown"
        font.draw(canvas, "?", cx - 10, cy - 20, 5, color)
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
    add("location", cfg.location_name, 4, y, "left")
    y = y + 4 * 7 + 14
    local when = weather.format_time(w.time) or ""
    local date = ""
    if type(w.time) == "string" then date = string.sub(w.time, 1, 10) end
    local sub = date
    if when ~= "" then sub = sub .. "  " .. when end
    if sub ~= "" then add("datetime", sub, 2, y, "left") end

    local icon_y = math.floor(H * 0.20)
    local icon_size = math.floor(W * 0.30)
    L[#L + 1] = { kind = "icon", icon = weather_codes.icon_for(w.weather_code),
                  cx = math.floor(W / 2), cy = icon_y, size = icon_size }

    local temp_y = math.floor(H * 0.36)
    add("temp", weather.format_temperature(w.temperature, cfg.temperature_unit),
        12, temp_y, "center")
    local cond_y = temp_y + 12 * 7 + 26
    add("condition", weather.describe(w, lang), 4, cond_y, "center")

    local feels_y = cond_y + 4 * 7 + 22
    if w.apparent_temperature ~= nil then
        local feels_label = i18n.labels(lang).feels_like
        add("feels", feels_label .. " " ..
            weather.format_temperature(w.apparent_temperature, cfg.temperature_unit),
            3, feels_y, "center")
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
    local row_y = divider_y + 34
    local row_h = 3 * 7 + 26
    for _, row in ipairs(rows) do
        add("detail_label", row[1], 3, row_y, "left")
        add("detail_value", row[2], 3, row_y, "right")
        row_y = row_y + row_h
    end
    -- Bottom edge of the detail rows (or the divider, when there are none).
    local details_bottom = divider_y
    if #rows > 0 then
        details_bottom = divider_y + 34 + (#rows - 1) * row_h + 3 * 7
    end

    -- Daily strip (3 days) + footer, anchored from the bottom so the
    -- credit can never sit on top of the forecast. The strip's content
    -- spans strip_y .. strip_y+152 (date, icon, temps, precip %); the
    -- footer sits 10 px below it and 8 px above the 6 px bottom frame.
    -- Previously the footer was placed at a fixed H-44, which landed on
    -- the middle day's temps at 1072x1448.
    local footer_scale = 2
    local footer_h = footer_scale * 7 -- 14 px
    local footer_y = H - 6 - 8 - footer_h
    local strip_y = nil
    if cfg.show_daily and w.daily then
        local anchored_y = footer_y - 10 - 152
        if anchored_y - 26 >= details_bottom + 20 then
            strip_y = anchored_y
        else
            -- Screen too short for the anchored strip (e.g. 320x240):
            -- keep the legacy positions. The footer at H-44 stays clear
            -- of the forecast boxes there (the strip is pushed mostly
            -- below the fold), so this fallback keeps that guarantee.
            strip_y = H - math.floor(H * 0.115)
            footer_y = H - 44
        end
        L[#L + 1] = { kind = "divider", y = strip_y - 26, x1 = margin, x2 = W - margin }
        local n = math.min(#w.daily, 3)
        local col_w = math.floor(inner / n)
        for i = 1, n do
            local day = w.daily[i]
            local cx = margin + math.floor((i - 0.5) * col_w)
            local dlabel = weather.format_day(day.date)
            local s1, tw1 = fit_text(dlabel, 2, col_w)
            L[#L + 1] = { kind = "day_date", text = dlabel, scale = s1,
                          x = cx - math.floor(tw1 / 2), y = strip_y, width = tw1 }
            local ic = day.weather_code and weather_codes.icon_for(day.weather_code) or "unknown"
            L[#L + 1] = { kind = "day_icon", icon = ic, cx = cx,
                          cy = strip_y + 62, size = 64 }
            local temps = ""
            if day.temp_max ~= nil and day.temp_min ~= nil then
                temps = weather.format_temperature(day.temp_max, cfg.temperature_unit)
                    .. " / " .. weather.format_temperature(day.temp_min, cfg.temperature_unit)
            end
            local s2, tw2 = fit_text(temps, 3, col_w)
            L[#L + 1] = { kind = "day_temps", text = temps, scale = s2,
                          x = cx - math.floor(tw2 / 2), y = strip_y + 104, width = tw2 }
            if day.precip_probability ~= nil then
                local pp = tostring(math.floor(day.precip_probability + 0.5)) .. "%"
                local s3, tw3 = fit_text(pp, 2, col_w)
                L[#L + 1] = { kind = "day_precip", text = pp, scale = s3,
                              x = cx - math.floor(tw3 / 2), y = strip_y + 138, width = tw3 }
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
                  lang = cfg.language, L = {}, overflow = {} }
    function ctx.add(kind, text, scale, y, align)
        local s, tw = fit_text(text, scale, ctx.inner)
        if tw > ctx.inner then ctx.overflow[#ctx.overflow + 1] = text end
        local x = ctx.margin
        if align == "center" then x = math.floor((ctx.W - tw) / 2)
        elseif align == "right" then x = ctx.W - ctx.margin - tw end
        ctx.L[#ctx.L + 1] = { kind = kind, text = text, scale = s, x = x, y = y, width = tw }
        return ctx.L[#ctx.L]
    end
    function ctx.header()
        local y = math.floor(ctx.H * 0.033)
        ctx.add("location", cfg.location_name, 4, y, "left")
        y = y + 4 * 7 + 14
        local when = weather.format_time(w.time) or ""
        local date = ""
        if type(w.time) == "string" then date = string.sub(w.time, 1, 10) end
        local sub = date
        if when ~= "" then sub = sub .. "  " .. when end
        if sub ~= "" then ctx.add("datetime", sub, 2, y, "left") end
        return y + 2 * 7 + 14
    end
    function ctx.footer()
        local fs, fw = fit_text("Open-Meteo", 2, ctx.inner)
        ctx.L[#ctx.L + 1] = { kind = "footer", text = "Open-Meteo", scale = fs,
                      x = math.floor((ctx.W - fw) / 2),
                      y = ctx.H - 6 - 8 - 2 * 7, width = fw }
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

local function daily_strip(ctx, w, cfg, y, icon_size, date_scale, temp_scale, precip_scale)
    local W, margin, inner = ctx.W, ctx.margin, ctx.inner
    ctx.L[#ctx.L + 1] = { kind = "divider", y = y - 26, x1 = margin, x2 = W - margin }
    if not (cfg.show_daily and w.daily) then return y end
    local n = math.min(#w.daily, 3)
    local col_w = math.floor(inner / n)
    for i = 1, n do
        local day = w.daily[i]
        local cx = margin + math.floor((i - 0.5) * col_w)
        local dlabel = weather.format_day(day.date)
        local s1, tw1 = fit_text(dlabel, date_scale, col_w)
        ctx.L[#ctx.L + 1] = { kind = "day_date", text = dlabel, scale = s1,
                      x = cx - math.floor(tw1 / 2), y = y, width = tw1 }
        local ic = day.weather_code and weather_codes.icon_for(day.weather_code) or "unknown"
        ctx.L[#ctx.L + 1] = { kind = "day_icon", icon = ic, cx = cx,
                      cy = y + 30 + math.floor(icon_size / 2), size = icon_size }
        local temps = ""
        if day.temp_max ~= nil and day.temp_min ~= nil then
            temps = weather.format_temperature(day.temp_max, cfg.temperature_unit)
                .. " / " .. weather.format_temperature(day.temp_min, cfg.temperature_unit)
        end
        local s2, tw2 = fit_text(temps, temp_scale, col_w)
        ctx.L[#ctx.L + 1] = { kind = "day_temps", text = temps, scale = s2,
                      x = cx - math.floor(tw2 / 2), y = y + 30 + icon_size + 10, width = tw2 }
        if day.precip_probability ~= nil then
            local pp = tostring(math.floor(day.precip_probability + 0.5)) .. "%"
            local s3, tw3 = fit_text(pp, precip_scale, col_w)
            ctx.L[#ctx.L + 1] = { kind = "day_precip", text = pp, scale = s3,
                          x = cx - math.floor(tw3 / 2),
                          y = y + 30 + icon_size + 10 + temp_scale * 7 + 12, width = tw3 }
        end
    end
    return y + 30 + icon_size + 10 + temp_scale * 7 + 12 + precip_scale * 7
end

--- Minimal: location + date, one big icon, one huge temperature,
-- condition and feels-like. No detail rows, no forecast strip.
local function layout_minimal(w, cfg)
    local ctx = new_ctx(w, cfg)
    ctx.header()
    local W, H = ctx.W, ctx.H
    local icon_size = math.floor(W * 0.38)
    ctx.L[#ctx.L + 1] = { kind = "icon", icon = weather_codes.icon_for(w.weather_code),
                  cx = math.floor(W / 2), cy = math.floor(H * 0.27), size = icon_size }
    local temp_y = math.floor(H * 0.47)
    ctx.add("temp", weather.format_temperature(w.temperature, cfg.temperature_unit),
        16, temp_y, "center")
    local cond_y = temp_y + 16 * 7 + 30
    ctx.add("condition", weather.describe(w, cfg.language), 5, cond_y, "center")
    if w.apparent_temperature ~= nil then
        local feels_y = cond_y + 5 * 7 + 24
        ctx.add("feels", i18n.labels(cfg.language).feels_like .. " " ..
            weather.format_temperature(w.apparent_temperature, cfg.temperature_unit),
            3, feels_y, "center")
    end
    ctx.footer()
    return { width = W, height = H, elements = ctx.L, overflow = ctx.overflow }
end

--- Forecast: current conditions as a compact header, the 3-day strip
-- as the main element, detail rows below it.
local function layout_forecast(w, cfg)
    local ctx = new_ctx(w, cfg)
    local y = ctx.header()
    local W, H, margin = ctx.W, ctx.H, ctx.margin
    local icon_size = math.floor(W * 0.22)
    local icon_cx = margin + math.floor(icon_size / 2)
    local icon_cy = y + math.floor(icon_size / 2) + 10
    ctx.L[#ctx.L + 1] = { kind = "icon", icon = weather_codes.icon_for(w.weather_code),
                  cx = icon_cx, cy = icon_cy, size = icon_size }
    local tx = margin + icon_size + 20
    local temp = weather.format_temperature(w.temperature, cfg.temperature_unit)
    local s, tw = fit_text(temp, 8, W - tx - margin)
    ctx.L[#ctx.L + 1] = { kind = "temp", text = temp, scale = s, x = tx,
                  y = y + 10, width = tw }
    local cond_y = y + 10 + 8 * 7 + 16
    local cs, ctw = fit_text(weather.describe(w, cfg.language), 3, W - tx - margin)
    ctx.L[#ctx.L + 1] = { kind = "condition", text = weather.describe(w, cfg.language),
                  scale = cs, x = tx, y = cond_y, width = ctw }
    local below = y + icon_size + 30
    if w.apparent_temperature ~= nil then
        ctx.add("feels", i18n.labels(cfg.language).feels_like .. " " ..
            weather.format_temperature(w.apparent_temperature, cfg.temperature_unit),
            2, below, "left")
        below = below + 2 * 7 + 14
    end
    local strip_bottom = daily_strip(ctx, w, cfg, below + 26, 110, 3, 4, 3)
    local rows = detail_rows_for(w, cfg)
    local row_y = strip_bottom + 30
    -- Only as many detail rows as fit above the footer.
    local footer_top = H - 6 - 8 - 2 * 7 - 10
    local row_h = 2 * 7 + 18
    for _, row in ipairs(rows) do
        if row_y + row_h > footer_top then break end
        ctx.add("detail_label", row[1], 2, row_y, "left")
        ctx.add("detail_value", row[2], 2, row_y, "right")
        row_y = row_y + row_h
    end
    ctx.footer()
    return { width = W, height = H, elements = ctx.L, overflow = ctx.overflow }
end

--- Compact: icon + temperature side by side, detail rows in two
-- columns, a smaller daily strip — everything on one screen.
local function layout_compact(w, cfg)
    local ctx = new_ctx(w, cfg)
    local y = ctx.header()
    local W, H, margin, inner = ctx.W, ctx.H, ctx.margin, ctx.inner
    local icon_size = math.floor(W * 0.20)
    local icon_cx = margin + math.floor(icon_size / 2)
    local icon_cy = y + math.floor(icon_size / 2) + 6
    ctx.L[#ctx.L + 1] = { kind = "icon", icon = weather_codes.icon_for(w.weather_code),
                  cx = icon_cx, cy = icon_cy, size = icon_size }
    local tx = margin + icon_size + 16
    local temp = weather.format_temperature(w.temperature, cfg.temperature_unit)
    local s, tw = fit_text(temp, 9, W - tx - margin)
    ctx.L[#ctx.L + 1] = { kind = "temp", text = temp, scale = s, x = tx,
                  y = y + 6, width = tw }
    local cond_y = y + 6 + 9 * 7 + 12
    local cs, ctw = fit_text(weather.describe(w, cfg.language), 3, W - tx - margin)
    ctx.L[#ctx.L + 1] = { kind = "condition", text = weather.describe(w, cfg.language),
                  scale = cs, x = tx, y = cond_y, width = ctw }
    local rows = detail_rows_for(w, cfg)
    local row_y = y + icon_size + 26
    ctx.L[#ctx.L + 1] = { kind = "divider", y = row_y - 14, x1 = margin, x2 = W - margin }
    -- Two columns of detail rows.
    local half = math.floor(inner / 2)
    local row_h = 2 * 7 + 16
    local col_y = { row_y, row_y }
    for i, row in ipairs(rows) do
        local col = (i - 1) % 2
        local x0 = margin + col * (half + 20)
        local max_w = half - 20
        local ls, lw = fit_text(row[1], 2, max_w)
        ctx.L[#ctx.L + 1] = { kind = "detail_label", text = row[1], scale = ls,
                      x = x0, y = col_y[col + 1], width = lw }
        local vs, vw = fit_text(row[2], 2, max_w)
        ctx.L[#ctx.L + 1] = { kind = "detail_value", text = row[2], scale = vs,
                      x = x0 + max_w - vw, y = col_y[col + 1], width = vw }
        col_y[col + 1] = col_y[col + 1] + row_h
    end
    local details_bottom = math.max(col_y[1], col_y[2])
    local strip_bottom = daily_strip(ctx, w, cfg, details_bottom + 26, 64, 2, 3, 2)
    ctx.footer()
    return { width = W, height = H, elements = ctx.L, overflow = ctx.overflow }
end

--- Compute the layout for a weather table + config, in the configured
-- design (cfg.design: "classic", "minimal", "forecast" or "compact").
-- Returns a table of drawn elements; `overflow` lists any line that still
-- does not fit even at scale 1 (should be empty at every supported size).
function render.layout(w, cfg)
    local design = (cfg and cfg.design) or "classic"
    if design == "minimal" then return layout_minimal(w, cfg) end
    if design == "forecast" then return layout_forecast(w, cfg) end
    if design == "compact" then return layout_compact(w, cfg) end
    return layout_classic(w, cfg)
end

--- Render a weather table + config into {width, height, pixels, png, layout}.
function render.render(w, cfg)
    local layout = render.layout(w, cfg)
    local canvas = render.new_canvas(layout.width, layout.height)
    -- Frame.
    canvas:fill_rect(1, 1, layout.width, 6, render.BLACK)
    canvas:fill_rect(1, layout.height - 5, layout.width, 6, render.BLACK)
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
