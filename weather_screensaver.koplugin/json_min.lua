--[[--
Minimal pure-Lua JSON decoder (decode only).

Used as a fallback when KOReader's bundled JSON libraries are unavailable:
http_adapter.lua tries `rapidjson`, then `json`, and only then this module.
It is deliberately small and dependency-free so it runs on plain Lua 5.1 /
LuaJIT (KOReader) and Lua 5.4 (tests/CI) alike.

Supports objects, arrays, strings (incl. \uXXXX escapes, surrogate pairs),
numbers, true/false/null (null -> the sentinel json_min.null).
Returns: value|nil, err|nil.
--]]--

local json_min = {}
json_min.null = {}

local function utf8_encode(code)
    if code < 0x80 then
        return string.char(code)
    elseif code < 0x800 then
        return string.char(0xC0 + math.floor(code / 0x40),
                           0x80 + (code % 0x40))
    elseif code < 0x10000 then
        return string.char(0xE0 + math.floor(code / 0x1000),
                           0x80 + (math.floor(code / 0x40) % 0x40),
                           0x80 + (code % 0x40))
    else
        return string.char(0xF0 + math.floor(code / 0x40000),
                           0x80 + (math.floor(code / 0x1000) % 0x40),
                           0x80 + (math.floor(code / 0x40) % 0x40),
                           0x80 + (code % 0x40))
    end
end

local Parser = {}
Parser.__index = Parser

function Parser.new(text)
    return setmetatable({ text = text, pos = 1, len = #text }, Parser)
end

function Parser:error(msg)
    return nil, "JSON parse error at byte " .. self.pos .. ": " .. msg
end

function Parser:skip_ws()
    while self.pos <= self.len do
        local c = string.sub(self.text, self.pos, self.pos)
        if c ~= " " and c ~= "\t" and c ~= "\n" and c ~= "\r" then break end
        self.pos = self.pos + 1
    end
end

function Parser:peek()
    return string.sub(self.text, self.pos, self.pos)
end

function Parser:parse_value()
    self:skip_ws()
    local c = self:peek()
    if c == "{" then return self:parse_object() end
    if c == "[" then return self:parse_array() end
    if c == '"' then return self:parse_string() end
    if c == "t" then return self:parse_literal("true", true) end
    if c == "f" then return self:parse_literal("false", false) end
    if c == "n" then return self:parse_literal("null", json_min.null) end
    if c == "-" or (c >= "0" and c <= "9") then return self:parse_number() end
    return self:error("unexpected character '" .. c .. "'")
end

function Parser:parse_literal(word, value)
    if string.sub(self.text, self.pos, self.pos + #word - 1) ~= word then
        return self:error("invalid literal")
    end
    self.pos = self.pos + #word
    return value
end

function Parser:parse_number()
    local start = self.pos
    if self:peek() == "-" then self.pos = self.pos + 1 end
    while self.pos <= self.len do
        local c = self:peek()
        if not ((c >= "0" and c <= "9") or c == "." or c == "e" or c == "E"
                or c == "+" or c == "-") then break end
        self.pos = self.pos + 1
    end
    local num = tonumber(string.sub(self.text, start, self.pos - 1))
    if num == nil then return self:error("invalid number") end
    return num
end

local ESCAPES = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/",
                  b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

function Parser:parse_string()
    -- assumes current char is '"'
    self.pos = self.pos + 1
    local parts = {}
    while self.pos <= self.len do
        local c = self:peek()
        if c == '"' then
            self.pos = self.pos + 1
            return table.concat(parts)
        elseif c == "\\" then
            self.pos = self.pos + 1
            local e = self:peek()
            if e == "u" then
                local hex = string.sub(self.text, self.pos + 1, self.pos + 4)
                local code = tonumber(hex, 16)
                if code == nil then return self:error("invalid \\u escape") end
                self.pos = self.pos + 5
                -- surrogate pair?
                if code >= 0xD800 and code <= 0xDBFF
                   and string.sub(self.text, self.pos, self.pos + 1) == "\\u" then
                    local hex2 = string.sub(self.text, self.pos + 2, self.pos + 5)
                    local lo = tonumber(hex2, 16)
                    if lo and lo >= 0xDC00 and lo <= 0xDFFF then
                        code = 0x10000 + (code - 0xD800) * 0x400 + (lo - 0xDC00)
                        self.pos = self.pos + 6
                    end
                end
                parts[#parts + 1] = utf8_encode(code)
            elseif ESCAPES[e] then
                parts[#parts + 1] = ESCAPES[e]
                self.pos = self.pos + 1
            else
                return self:error("invalid escape \\" .. e)
            end
        elseif c == "" then
            return self:error("unterminated string")
        else
            parts[#parts + 1] = c
            self.pos = self.pos + 1
        end
    end
    return self:error("unterminated string")
end

function Parser:parse_array()
    self.pos = self.pos + 1 -- '['
    local out = {}
    self:skip_ws()
    if self:peek() == "]" then self.pos = self.pos + 1 return out end
    while true do
        local v, err = self:parse_value()
        if err then return nil, err end
        out[#out + 1] = v
        self:skip_ws()
        local c = self:peek()
        if c == "," then
            self.pos = self.pos + 1
        elseif c == "]" then
            self.pos = self.pos + 1
            return out
        else
            return self:error("expected ',' or ']' in array")
        end
    end
end

function Parser:parse_object()
    self.pos = self.pos + 1 -- '{'
    local out = {}
    self:skip_ws()
    if self:peek() == "}" then self.pos = self.pos + 1 return out end
    while true do
        self:skip_ws()
        if self:peek() ~= '"' then
            return self:error("expected string key in object")
        end
        local key, err = self:parse_string()
        if err then return nil, err end
        self:skip_ws()
        if self:peek() ~= ":" then
            return self:error("expected ':' in object")
        end
        self.pos = self.pos + 1
        local v, verr = self:parse_value()
        if verr then return nil, verr end
        out[key] = v
        self:skip_ws()
        local c = self:peek()
        if c == "," then
            self.pos = self.pos + 1
        elseif c == "}" then
            self.pos = self.pos + 1
            return out
        else
            return self:error("expected ',' or '}' in object")
        end
    end
end

function json_min.decode(text)
    if type(text) ~= "string" then
        return nil, "JSON input must be a string"
    end
    local p = Parser.new(text)
    local value, err = p:parse_value()
    if err then return nil, err end
    p:skip_ws()
    if p.pos <= p.len then
        return nil, "JSON parse error at byte " .. p.pos .. ": trailing data"
    end
    return value
end

return json_min
