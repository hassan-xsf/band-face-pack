-- Calculator watchface: plain AMOLED-dark, pure Lua (works on any firmware).
-- Keys: AC/C, backspace, %, ÷ × - +, =, ., ±. Chains left to right; = repeats.
-- All text is PNG glyphs from gen_assets.py: lvgl fonts are missing on some
-- devices (Redmi Watch 4 showed every label blank).

local lvgl = require("lvgl")

local W, H = lvgl.HOR_RES(), lvgl.VER_RES() -- 336 x 480

local BG      = 0x000000
local DIGIT   = 0x1C1C1E
local FUNC    = 0x3A3A3C
local ACCENT  = 0xFF9F0A
local DIR     = SCRIPT_PATH or "/"
local HIDDEN  = lvgl.FLAG.HIDDEN

-- GLYPHS (written by gen_assets.py)
local GW = {
    d60 = { ["0"] = 38, ["1"] = 26, ["2"] = 34, ["3"] = 36, ["4"] = 36, ["5"] = 36, ["6"] = 37, ["7"] = 32, ["8"] = 38, ["9"] = 37, [","] = 17, ["."] = 17, ["-"] = 28, ["+"] = 37, ["e"] = 34, ["E"] = 36, ["r"] = 24, ["o"] = 35 },
    d50 = { ["0"] = 32, ["1"] = 22, ["2"] = 29, ["3"] = 30, ["4"] = 30, ["5"] = 30, ["6"] = 31, ["7"] = 27, ["8"] = 32, ["9"] = 30, [","] = 14, ["."] = 14, ["-"] = 23, ["+"] = 31, ["e"] = 28, ["E"] = 30, ["r"] = 20, ["o"] = 29 },
    d42 = { ["0"] = 27, ["1"] = 18, ["2"] = 24, ["3"] = 25, ["4"] = 25, ["5"] = 26, ["6"] = 26, ["7"] = 22, ["8"] = 27, ["9"] = 26, [","] = 12, ["."] = 12, ["-"] = 19, ["+"] = 26, ["e"] = 24, ["E"] = 25, ["r"] = 17, ["o"] = 25 },
    d34 = { ["0"] = 22, ["1"] = 15, ["2"] = 20, ["3"] = 20, ["4"] = 20, ["5"] = 20, ["6"] = 21, ["7"] = 18, ["8"] = 22, ["9"] = 21, [","] = 10, ["."] = 10, ["-"] = 16, ["+"] = 21, ["e"] = 19, ["E"] = 20, ["r"] = 14, ["o"] = 20 },
    x = { ["0"] = 14, ["1"] = 10, ["2"] = 13, ["3"] = 13, ["4"] = 13, ["5"] = 13, ["6"] = 14, ["7"] = 12, ["8"] = 14, ["9"] = 14, [","] = 6, ["."] = 6, ["-"] = 10, ["+"] = 14, ["e"] = 12, ["/"] = 14, ["x"] = 14, ["="] = 14, [" "] = 6 },
    t = { ["0"] = 13, ["1"] = 9, ["2"] = 12, ["3"] = 12, ["4"] = 12, ["5"] = 12, ["6"] = 12, ["7"] = 11, ["8"] = 13, ["9"] = 12, [":"] = 6 },
}
-- /GLYPHS

local root = lvgl.Object(nil, {
    w = W, h = H, bg_color = BG, bg_opa = lvgl.OPA(100), border_width = 0, pad_all = 0,
})
root:clear_flag(lvgl.FLAG.SCROLLABLE)
root:add_flag(lvgl.FLAG.EVENT_BUBBLE)
root:clear_flag(lvgl.FLAG.CLICKABLE) -- empty space must reach the band (long-press = switch watchface)

-- ------------------------------------------------------------------ display
-- sprite text: n glyph images; glyph files are <set><byte>.png
local function sprite_text(n)
    local t = { objs = {}, srcs = {}, text = "" }
    for i = 1, n do
        t.objs[i] = root:Image { src = DIR .. "t48.png" }
        t.objs[i]:add_flag(HIDDEN)
    end
    return t
end
-- x is the right edge ("right") or the centre ("center"); y the top
local function draw(t, s, set, x, y, align)
    t.text = s
    local gw = GW[set]
    local w = 0
    for i = 1, #s do w = w + (gw[s:sub(i, i)] or 0) end
    local cx = align == "center" and x - w // 2 or x - w
    for i, o in ipairs(t.objs) do
        local c = s:sub(i, i)
        if gw[c] and c ~= " " then
            local f = set .. c:byte() .. ".png"
            if t.srcs[i] ~= f then o:set { src = DIR .. f }; t.srcs[i] = f end
            o:set { x = cx, y = y }
            o:clear_flag(HIDDEN)
        else
            o:add_flag(HIDDEN)
        end
        cx = cx + (gw[c] or 0)
    end
end

local clock = sprite_text(5)        -- 12:34
local expr_label = sprite_text(40)  -- "-123,456,789,012 x -123,456,789,012 ="
local display = sprite_text(16)     -- "-123,456,789,012"

-- ------------------------------------------------------------------ logic
-- acc <op> cur ; fresh = next digit starts a new number
local acc, op, cur, fresh = nil, nil, "0", true
local last_op, last_b = nil, nil -- for repeated =
local SYM = { ["/"] = "/", ["x"] = "x", ["-"] = "-", ["+"] = "+" } -- glyph set "x" draws / and x as ÷ ×

local function fmt(v)
    if v ~= v or v == math.huge or v == -math.huge then return "Error" end
    if v == 0 then return "0" end -- also turns -0 into 0
    local s = string.format("%.10g", v)
    if #s > 12 then s = string.format("%.6g", v) end
    return s
end

local function apply(a, o, b)
    if o == "+" then return a + b end
    if o == "-" then return a - b end
    if o == "x" then return a * b end
    if o == "/" then return b == 0 and 0 / 0 or a / b end
    return b
end

-- "1234567.5" -> "1,234,567.5" (plain digits only; leaves "1e+20" alone)
local function pretty(s)
    local sign, int, rest = s:match("^(%-?)(%d+)(.*)$")
    if not int or rest:find("e") then return s end
    int = int:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return sign .. int .. rest
end

local function refresh()
    local text = pretty(cur)
    local n = #text
    local size = n <= 7 and 60 or n <= 9 and 50 or n <= 11 and 42 or 34
    -- keep the number's baseline at the same place whatever the size
    draw(display, text, "d" .. size, W - 24, 62 + (60 - size), "right")
end

local set_expr, update_keys -- defined below / after the keys exist

local function press(k)
    if cur == "Error" and k ~= "AC" then return end
    if k:match("^%d$") then
        if fresh or cur == "0" then cur = k
        elseif #cur:gsub("[^%d]", "") < 12 then cur = cur .. k end
        if fresh and not op then set_expr("") end
        fresh = false
    elseif k == "." then
        if fresh then cur = "0." elseif not cur:find(".", 1, true) then cur = cur .. "." end
        if fresh and not op then set_expr("") end
        fresh = false
    elseif k == "AC" then
        if not fresh and cur ~= "0" then cur, fresh = "0", true -- C: clear entry only
        else acc, op, cur, fresh, last_op = nil, nil, "0", true, nil; set_expr("") end
    elseif k == "<" then
        if not fresh then
            cur = cur:sub(1, -2)
            if cur == "" or cur == "-" then cur, fresh = "0", true end
        end
    elseif k == "+/-" then
        if cur ~= "0" then cur = cur:sub(1, 1) == "-" and cur:sub(2) or "-" .. cur end
    elseif k == "%" then
        local v = tonumber(cur)
        -- 200 + 10% = 220 ; 50 x 10% = 5
        cur = fmt((acc and (op == "+" or op == "-")) and acc * v / 100 or v / 100)
        fresh = true
    elseif k == "=" then
        local a, o, b
        if op then a, o, b = acc, op, tonumber(cur)
        elseif last_op then a, o, b = tonumber(cur), last_op, last_b
        else return update_keys() end
        cur = fmt(apply(a, o, b))
        set_expr(pretty(fmt(a)) .. " " .. SYM[o] .. " " .. pretty(fmt(b)) .. " =")
        acc, op, fresh, last_op, last_b = nil, nil, true, o, b
    else -- operator
        if op and not fresh then
            cur = fmt(apply(acc, op, tonumber(cur)))
            if cur == "Error" then acc, op = nil, nil; set_expr(""); refresh(); return update_keys() end
        end
        acc, op, fresh, last_op = tonumber(cur), k, true, nil
        set_expr(pretty(cur) .. " " .. SYM[k])
    end
    refresh()
    update_keys()
end

function set_expr(t) draw(expr_label, t, "x", W - 26, 44, "right") end

-- ------------------------------------------------------------------ keys
local KEYS = {
    { "AC", "<", "%", "/" },
    { "7", "8", "9", "x" },
    { "4", "5", "6", "-" },
    { "1", "2", "3", "+" },
    { "+/-", "0", ".", "=" },
}
-- label image per key: k_<id>.png (operators also k_<id>_on.png, accent on white)
local LABEL = { ["<"] = "bs", ["%"] = "pct", ["+/-"] = "pm", ["."] = "dot", ["="] = "eq",
    ["/"] = "div", ["x"] = "mul", ["-"] = "sub", ["+"] = "add" }
-- 4 x 5 pills, 72 x 60, gaps 8: 312 wide (12 px sides), rows from y=134 to 466
local BW, BH, GX, GY, X0, Y0 = 72, 60, 8, 8, 12, 134

local function lighten(c)
    local r, g, b = (c >> 16) & 255, (c >> 8) & 255, c & 255
    r, g, b = math.min(255, r + 48), math.min(255, g + 48), math.min(255, b + 48)
    return (r << 16) | (g << 8) | b
end

local keys = {} -- k -> { obj, label, bg, fg }

local function paint(key, pressed)
    local bg = pressed and lighten(key.bg) or key.bg
    if key.shown ~= bg then key.obj:set { bg_color = bg }; key.shown = bg end
    if key.shown_fg ~= key.fg then
        key.label:set { src = DIR .. "k_" .. key.id .. (key.fg == ACCENT and "_on" or "") .. ".png" }
        key.shown_fg = key.fg
    end
end

for r, row in ipairs(KEYS) do
    for c, k in ipairs(row) do
        local is_op = SYM[k] ~= nil or k == "="
        local is_fn = k == "AC" or k == "<" or k == "%" or k == "+/-"
        local bg = is_op and ACCENT or is_fn and FUNC or DIGIT
        local obj = lvgl.Object(root, {
            w = BW, h = BH, radius = BH // 2, bg_color = bg, bg_opa = lvgl.OPA(100),
            border_width = 0, pad_all = 0,
            align = { type = lvgl.ALIGN.TOP_LEFT, x_ofs = X0 + (c - 1) * (BW + GX), y_ofs = Y0 + (r - 1) * (BH + GY) },
        })
        obj:clear_flag(lvgl.FLAG.SCROLLABLE)
        obj:add_flag(lvgl.FLAG.EVENT_BUBBLE)
        obj:add_flag(lvgl.FLAG.CLICKABLE)
        local id = LABEL[k] or k
        local label = obj:Image { src = DIR .. "k_" .. id .. ".png", align = lvgl.ALIGN.CENTER }
        local key = { obj = obj, label = label, id = id, bg = bg, base_bg = bg, fg = 0xFFFFFF, shown = bg, shown_fg = 0xFFFFFF }
        keys[k] = key
        obj:onevent(lvgl.EVENT.ALL, function(_, code)
            if code == lvgl.EVENT.PRESSED then paint(key, true)
            elseif code == lvgl.EVENT.RELEASED or code == lvgl.EVENT.PRESS_LOST then paint(key, false)
            elseif code == lvgl.EVENT.CLICKED then
                local ok, err = pcall(press, k)
                if not ok then cur = "Error"; set_expr(""); refresh() end -- glyphs cannot spell err
            end
        end)
    end
end

-- the chosen operator turns white (until the next number starts); AC shows "C" mid-entry
function update_keys()
    for k in pairs(SYM) do
        local key, on = keys[k], (op == k and fresh)
        key.bg, key.fg = on and 0xFFFFFF or key.base_bg, on and ACCENT or 0xFFFFFF
        paint(key, false)
    end
    local ac = (not fresh and cur ~= "0") and "C" or "AC"
    if keys.AC.text ~= ac then keys.AC.label:set { src = DIR .. "k_" .. ac .. ".png" }; keys.AC.text = ac end
end

refresh()
update_keys()

-- ------------------------------------------------------------------ clock
local ok_dm, dataman = pcall(require, "dataman")
if ok_dm and dataman then
    local hh, mm = 0, 0
    local function show() draw(clock, string.format("%02d:%02d", hh, mm), "t", W // 2, 14, "center") end
    pcall(dataman.subscribe, "timeHour", root, function(_, v) hh = v // 256; show() end)
    pcall(dataman.subscribe, "timeMinute", root, function(_, v) mm = v // 256; show() end)
end

if CALC_TEST then CALC_TEST.press, CALC_TEST.display, CALC_TEST.expr, CALC_TEST.keys = press, display, expr_label, keys end
