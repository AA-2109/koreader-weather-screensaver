local _ = require("gettext")
return {
    name = "weather_screensaver",
    fullname = _("Weather Screensaver"),
    description = _([[Fetches the current weather from Open-Meteo (no API key) and saves it as a grayscale PNG you can use as a KOReader sleep-screen image. Default: Warsaw, Kindle Paperwhite 4 (1072x1448).]]),
}
