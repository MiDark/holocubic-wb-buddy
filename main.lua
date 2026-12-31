-- WorkBuddy 全息 AI 搭子（WB Buddy）
-- 官方原生动作帧（RGB565 预载零解码、按原版时长原速播放）+ 主题色 HUD；支持伴航 / 能量积分 / 趋势 / 纯享四套布局。
-- 交互：LEFT/RIGHT 换形象，UP 切布局，DOWN/轻敲顶部投喂；前后往复晃动换布局、左右往复晃动换喵，HOME 退出。

local APP_KEY = "WB_BUDDY_APP"
local prev = rawget(_G, APP_KEY)
if prev and prev.stop then pcall(function() prev.stop("reload") end) end

local DEFAULT_BRIDGE = ""
local CAT_COUNT = 23
local ANIM_FRAMES = 12
local LAYOUTS = { "split", "credits", "curve", "focus" }

local cur_app = (app and app.current and app.current()) or nil
local entry_path = (cur_app and cur_app.entry) or "/sd/apps/wb_buddy/main.lua"
local dir_sd = entry_path:match("^(.*)/[^/]*$") or "/sd/apps/wb_buddy"
local dir_lv = "S:/" .. dir_sd:sub(5)
local BRIDGE_BASE = DEFAULT_BRIDGE
local DEVICE_IP = ""
do
  local raw = file and file.getcontents and file.getcontents(dir_sd .. "/config.json")
  if raw and sjson then
    local ok_c, cfg = pcall(sjson.decode, raw)
    if ok_c and type(cfg) == "table" then
      if type(cfg.bridge_url) == "string" and cfg.bridge_url ~= "" then BRIDGE_BASE = cfg.bridge_url end
      if type(cfg.device_ip) == "string" then DEVICE_IP = cfg.device_ip end
    end
  end
end
local BRIDGE_URL = BRIDGE_BASE .. "/device_state"

local RARITY_COLOR = { UR = 0xFFD166, SSR = 0xD896FF, SR = 0x62B6FF, R = 0x4ADBA8 }
local MODE_LED = {
  idle = "#0A3B33", working = "#0D6B5B", thinking = "#144F80",
  success = "#147A44", error = "#8A1E2D", pet = "#A87722",
}
local MODE_COLOR = {
  idle = 0x4ADBA8, working = 0x3DE6C4, thinking = 0x62B6FF,
  success = 0x4ADBA8, error = 0xFF6473, pet = 0xF5B95F,
}
local LAYOUT_ZH = { split = "伴航", credits = "积分", curve = "趋势", focus = "纯享" }
local hero_cvs = nil
local start_cat_preload = nil
local CAT_MOOD = {
  [1]  = { idle = "悠闲",   working = "推演中", thinking = "演算中" },
  [2]  = { idle = "发甜中", working = "烘焙中", thinking = "想配方" },
  [3]  = { idle = "挂机中", working = "敲码中", thinking = "读档中" },
  [4]  = { idle = "放松",   working = "冲煮中", thinking = "闻香中" },
  [5]  = { idle = "晒太阳", working = "培育中", thinking = "修枝中" },
  [6]  = { idle = "隐匿中", working = "巡逻中", thinking = "追踪中" },
  [7]  = { idle = "漫游",   working = "航行中", thinking = "测星轨" },
  [8]  = { idle = "蓄能",   working = "锻造中", thinking = "聚焰中" },
  [9]  = { idle = "打盹",   working = "降妖中", thinking = "探路中" },
  [10] = { idle = "瞌睡",   working = "硬撑中", thinking = "犯困中" },
  [11] = { idle = "躺赚",   working = "掘金中", thinking = "算收益" },
  [12] = { idle = "喝茶",   working = "算账中", thinking = "看盘中" },
  [13] = { idle = "取景",   working = "拍摄中", thinking = "调光圈" },
  [14] = { idle = "预习",   working = "刷题中", thinking = "记笔记" },
  [15] = { idle = "整理",   working = "归档中", thinking = "校对错" },
  [16] = { idle = "跨界",   working = "多线忙", thinking = "连思路" },
  [17] = { idle = "热身",   working = "冲刺中", thinking = "找路线" },
  [18] = { idle = "摸鱼中", working = "暗中忙", thinking = "走神中" },
  [19] = { idle = "监听中", working = "定位中", thinking = "分析中" },
  [20] = { idle = "找灵感", working = "抠细节", thinking = "画草图" },
  [21] = { idle = "冥想中", working = "施法中", thinking = "念咒中" },
  [22] = { idle = "攒好运", working = "送好事", thinking = "沾喜气" },
  [23] = { idle = "蹲草中", working = "刚枪中", thinking = "看地图" },
}
local CAT_FRAME_MS = {
  [1] = 333,
  [2] = 333,
  [3] = 333,
  [4] = 333,
  [5] = 333,
  [6] = 333,
  [7] = 166,
  [8] = 334,
  [9] = 334,
  [10] = 418,
  [11] = 334,
  [12] = 333,
  [13] = 333,
  [14] = 333,
  [15] = 333,
  [16] = 334,
  [17] = 334,
  [18] = 334,
  [19] = 334,
  [20] = 332,
  [21] = 332,
  [22] = 166,
  [23] = 208,
}
local CAT_STYLE = {
  [1]  = { fx = "shimmer", pool = { "gem", "bolt", "star", "planet" },  tip = "量子充能" },
  [2]  = { fx = "pulse",   pool = { "heart", "candy", "flower", "cookie_s" }, tip = "甜心暴击" },
  [3]  = { fx = "shimmer", pool = { "gem", "star", "bolt", "gold" },    tip = "像素宝藏" },
  [4]  = { fx = "pulse",   pool = { "coffee", "cookie", "cookie_s", "heart" }, tip = "咖啡续杯" },
  [5]  = { fx = "wave",    pool = { "flower", "clover", "heart", "star" }, tip = "花开好运" },
  [6]  = { fx = "pulse",   pool = { "moon", "gem", "star", "bolt" },    tip = "暗影庇护" },
  [7]  = { fx = "shimmer", pool = { "planet", "star", "moon", "bolt" }, tip = "星际补给" },
  [8]  = { fx = "wave",    pool = { "bolt", "gold", "gem", "star" },    tip = "龙焰爆发" },
  [9]  = { fx = "wave",    pool = { "peach", "gold", "star", "ingot" }, tip = "蟠桃献瑞" },
  [10] = { fx = "pulse",   pool = { "moon", "coffee", "star", "cookie_s" }, tip = "熬夜能量" },
  [11] = { fx = "wave",    pool = { "gold", "ingot", "packet", "gold" }, tip = "暴富金币雨" },
  [12] = { fx = "shimmer", pool = { "gold", "ingot", "gem", "medal" },  tip = "财源广进" },
  [13] = { fx = "shimmer", pool = { "star", "heart", "gem", "flower" }, tip = "闪光定格" },
  [14] = { fx = "shimmer", pool = { "star", "medal", "flower", "cookie_s" }, tip = "智慧加持" },
  [15] = { fx = "pulse",   pool = { "gem", "medal", "star", "cookie" }, tip = "秩序归档" },
  [16] = { fx = "wave",    pool = { "bolt", "candy", "star", "heart" }, tip = "灵感跨界" },
  [17] = { fx = "wave",    pool = { "bolt", "candy", "star", "gem" },   tip = "风速加速" },
  [18] = { fx = "wave",    pool = { "fish", "fish", "heart", "cookie_s" }, tip = "摸鱼投喂" },
  [19] = { fx = "shimmer", pool = { "bolt", "gem", "star", "medal" },   tip = "信号锁定" },
  [20] = { fx = "pulse",   pool = { "flower", "candy", "heart", "gem" }, tip = "灵感调色" },
  [21] = { fx = "shimmer", pool = { "star", "gem", "moon", "flower" },  tip = "咒语生效" },
  [22] = { fx = "wave",    pool = { "packet", "clover", "heart", "flower", "ingot" }, tip = "好事发生" },
  [23] = { fx = "wave",    pool = { "medal", "bolt", "gold", "star" },  tip = "精英补给" },
}
local FW_PRONE = { [1] = true, [7] = true, [8] = true, [9] = true, [11] = true, [21] = true, [22] = true }

local CAT_META = {
  [1] = {"量子喵", "R"}, [2] = {"甜心喵", "R"}, [3] = {"像素喵", "R"}, [4] = {"拿铁喵", "R"},
  [5] = {"花艺喵", "R"}, [6] = {"暗影喵", "SR"}, [7] = {"星际喵", "SR"}, [8] = {"龙焰喵", "SSR"},
  [9] = {"大圣喵", "UR"}, [10] = {"熬夜喵", "R"}, [11] = {"暴富喵", "UR"}, [12] = {"金算喵", "R"},
  [13] = {"镜头喵", "R"}, [14] = {"学院喵", "R"}, [15] = {"档案喵", "R"}, [16] = {"斜杠喵", "R"},
  [17] = {"滑板喵", "R"}, [18] = {"摸鱼喵", "R"}, [19] = {"雷达喵", "R"}, [20] = {"设计喵", "R"},
  [21] = {"咒语喵", "R"}, [22] = {"好事喵", "R"}, [23] = {"和平精英喵", "R"},
}

local APP = {
  tick = 0, anim_frame = 1, cat_id = 21, cat_name = "咒语喵", rarity = "R",
  layout = "split", ui_seq = 0, show_footer = true, show_hook = true,
  mode = "idle", net_mode = "idle", inbox = nil, timers = {}, scroll_on = true, last_status_zh = "休息中", hc_pos_cache = {},
  color_tags = {}, text_cache = {}, font12 = nil, font16 = nil,
  last_clock = "--:--",
  feed_until = 0, feed_start = 0, last_feed_ms = 0, feed_total = 0,
  pellets_active = false, last_feed_seq = nil, want_shot = false, local_pet_until = 0,
}
_G[APP_KEY] = APP

do
  local s = file and file.getcontents and file.getcontents("/sd/apps/settings.json")
  if s then APP.old_led = s:match('"led_color"%s*:%s*"(#%x%x%x%x%x%x)"') end
end

local function now_ms() return (millis and millis()) or 0 end
local function set_led(hex) if sys and sys.setled then pcall(function() sys.setled(hex) end) end end

local function u8_prefix(s, max_chars)
  s = tostring(s or "")
  local i, cnt = 1, 0
  while i <= #s and cnt < max_chars do
    local b = s:byte(i)
    local step = 1
    if b >= 240 then step = 4 elseif b >= 224 then step = 3 elseif b >= 192 then step = 2 end
    i = i + step
    cnt = cnt + 1
  end
  return s:sub(1, i - 1), (i > #s)
end

local function u8_cut(s, max_chars)
  local p, complete = u8_prefix(s, max_chars)
  if complete then return p end
  return p .. "…"
end

local MAIN = LV_PART_MAIN | LV_STATE_DEFAULT
local CENTER_TEXT = LV_TEXT_ALIGN_CENTER or 2
local RIGHT_TEXT = LV_TEXT_ALIGN_RIGHT or 2
local NO_SCROLL = LV_OBJ_FLAG_SCROLLABLE or 2
local HIDDEN = LV_OBJ_FLAG_HIDDEN or 1

local function no_scroll(o) if lv_obj_clear_flag then pcall(lv_obj_clear_flag, o, NO_SCROLL) end end

local function set_visible(obj, visible)
  if not obj or not lv_obj_add_flag or not lv_obj_clear_flag then return end
  pcall(function()
    if visible then lv_obj_clear_flag(obj, HIDDEN) else lv_obj_add_flag(obj, HIDDEN) end
  end)
end

local function tag_color(obj, role, kind)
  APP.color_tags[#APP.color_tags + 1] = { obj = obj, role = role, kind = kind }
  return obj
end

local function make_panel(parent, w, h, x, y)
  local o = lv_obj_create(parent)
  no_scroll(o)
  lv_obj_set_size(o, w, h)
  lv_obj_set_pos(o, x, y)
  lv_obj_set_style_bg_opa(o, 0, MAIN)
  lv_obj_set_style_border_width(o, 0, MAIN)
  lv_obj_set_style_radius(o, 0, MAIN)
  if lv_obj_set_style_pad_all then lv_obj_set_style_pad_all(o, 0, MAIN) end
  return o
end

local function make_rect(parent, w, h, x, y, color, role)
  local o = lv_obj_create(parent)
  no_scroll(o)
  lv_obj_set_size(o, w, h)
  lv_obj_set_pos(o, x, y)
  lv_obj_set_style_bg_color(o, color or 0xFFFFFF, MAIN)
  lv_obj_set_style_bg_opa(o, 255, MAIN)
  lv_obj_set_style_border_width(o, 0, MAIN)
  lv_obj_set_style_radius(o, 1, MAIN)
  if role then tag_color(o, role, "bg") end
  return o
end

local function make_label(parent, font, color, x, y, w, align, role)
  local l = lv_label_create(parent)
  lv_label_set_text(l, "")
  if font then lv_obj_set_style_text_font(l, font, MAIN) end
  lv_obj_set_style_text_color(l, color or 0xEEF5F4, MAIN)
  lv_obj_set_style_text_opa(l, 255, MAIN)
  if align then lv_obj_set_style_text_align(l, align, MAIN) end
  if w then lv_obj_set_width(l, w) end
  lv_obj_set_pos(l, x, y)
  if role then tag_color(l, role, "text") end
  return l
end

local function make_static(parent, txt, x, y, w, align)
  local l = make_label(parent, APP.font12 or LV_FONT_MONTSERRAT_12, 0x8BA5A6, x, y, w, align, "muted")
  lv_label_set_text(l, txt)
  return l
end

local function make_bar(parent, x, y, w, h, role)
  local tr = make_rect(parent, w, h, x, y, 0x102624, "track")
  lv_obj_set_style_radius(tr, h, MAIN)
  local fl = make_rect(parent, 2, h, x, y, 0x4ADBA8, role or "c1")
  lv_obj_set_style_radius(fl, h, MAIN)
  return tr, fl
end

local function set_text(lbl, key, text)
  text = text or ""
  if APP.text_cache[key] ~= text then
    APP.text_cache[key] = text
    lv_label_set_text(lbl, text)
  end
end

local root = lv_scr_act()
lv_obj_clean(root)
lv_obj_set_style_bg_color(root, 0x000000, MAIN)
lv_obj_set_style_bg_opa(root, 255, MAIN)

local zh12, zh16 = LV_FONT_MONTSERRAT_12, LV_FONT_MONTSERRAT_16
if lv_font_load then
  local ok1, f1 = pcall(lv_font_load, dir_sd .. "/font/zh_12.bin")
  if ok1 and f1 then APP.font12 = f1; zh12 = f1 end
  local ok2, f2 = pcall(lv_font_load, dir_sd .. "/font/zh_16.bin")
  if ok2 and f2 then APP.font16 = f2; zh16 = f2 end
end
local EN10 = LV_FONT_MONTSERRAT_10 or 10
local EN12 = LV_FONT_MONTSERRAT_12 or 12
local EN14 = LV_FONT_MONTSERRAT_14 or 14
local EN16 = LV_FONT_MONTSERRAT_16 or 16
local EN20 = LV_FONT_MONTSERRAT_20 or 20

local function measure_px(s, font)
  local base = (font == EN14 and 14) or (font == EN10 and 10) or (font == EN16 and 16) or (font == EN20 and 20) or (font == zh16 and 16) or (font == zh12 and 12) or 12
  local w, idx, n = 0, 1, #s
  while idx <= n do
    local b = s:byte(idx)
    local step = 1
    if b >= 240 then step = 4 elseif b >= 224 then step = 3 elseif b >= 192 then step = 2 end
    if step > 1 then w = w + (font == zh12 and 12 or font == zh16 and 16 or base * 0.98)
    else
      local ch = s:sub(idx, idx)
      local k = 0.58
      if ch:match("[iljtfI1.,:;|!'`%-]") then k = 0.33
      elseif ch:match("[mMwW@%&]") then k = 0.89
      elseif ch:match("[A-Z]") then k = 0.68
      elseif ch == " " then k = 0.32 end
      w = w + base * k
    end
    idx = idx + step
  end
  return math.floor(w + 0.5)
end

local function fit_px_text(s, font, max_w)
  s = tostring(s or "")
  if measure_px(s, font) <= max_w then return s end
  local lo, hi, best = 1, #s, "…"
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    local cand = u8_prefix(s, mid) .. "…"
    if measure_px(cand, font) <= max_w then best = cand; lo = mid + 1 else hi = mid - 1 end
  end
  return best
end

local function mix_col(a, b, u)
  local ar, ag, ab = math.floor(a / 65536) % 256, math.floor(a / 256) % 256, a % 256
  local br, bg, bb = math.floor(b / 65536) % 256, math.floor(b / 256) % 256, b % 256
  local r = math.floor(ar + (br - ar) * u + 0.5)
  local g = math.floor(ag + (bg - ag) * u + 0.5)
  local bl = math.floor(ab + (bb - ab) * u + 0.5)
  return r * 65536 + g * 256 + bl
end


-- 公共极简顶栏（时间 y=5 底部收在 y=26 分隔线上方，避免数字下沿压线）
local top_dot = make_rect(root, 6, 6, 10, 10, 0x4ADBA8)
lv_obj_set_style_radius(top_dot, 6, MAIN)
local status_label = make_label(root, zh12, 0xEEF5F4, 22, 6, 172, nil, "text")
if lv_label_set_long_mode then pcall(lv_label_set_long_mode, status_label, rawget(_G, "LV_LABEL_LONG_CLIP") or 4) end
local time_label = make_label(root, EN16, 0xEEF5F4, 200, 4, 110, RIGHT_TEXT, "text")
if lv_label_set_long_mode then pcall(lv_label_set_long_mode, time_label, rawget(_G, "LV_LABEL_LONG_CLIP") or 4) end
local top_line = make_rect(root, 300, 1, 10, 26, 0x0F2422, "line")

-- 单一共享原生动画角色（永不形变）
local hero_img = lv_img_create(root) -- 角色统一由预载 BMP 画布绘制，避免 JPG 解码
lv_obj_set_pos(hero_img, -200, -200)

-- 四个布局面板（纯透明容器，仅承载信息组件）
local P = {
  split = make_panel(root, 320, 240, 0, 0),
  credits = make_panel(root, 320, 240, 0, 0),
  curve = make_panel(root, 320, 240, 0, 0),
  focus = make_panel(root, 320, 240, 0, 0),
}
local U = { tiers = {}, dots = {}, xlabs = {} }

local function clip_label(o)
  if o and lv_label_set_long_mode then
    pcall(lv_label_set_long_mode, o, rawget(_G, "LV_LABEL_LONG_CLIP") or 4)
  end
  return o
end

-- 天气三值放在形象正下方（替代原来的名字与稀有度标签）
local weather_label = make_label(root, zh16, 0xEEF5F4, 10, 214, 164, nil, "text")
clip_label(weather_label)

-- ---------- 1. 伴航状态舱 ----------
do
  local g = P.split
  make_static(g, "模型", 172, 33, 70)
  U.s_model = make_label(g, EN14, 0x4ADBA8, 172, 50, 138, nil, "c1")
  clip_label(U.s_model)
  make_rect(g, 138, 1, 172, 68, 0x102624, "line")
  make_static(g, "上下文", 172, 78, 70)
  U.s_pct = clip_label(make_label(g, EN20, 0xEEF5F4, 230, 78, 80, RIGHT_TEXT, "text"))
  U.s_tr, U.s_fl = make_bar(g, 172, 100, 138, 4, "c1")
  U.s_ctx = clip_label(make_label(g, EN12, 0x8BA5A6, 172, 111, 138, nil, "muted"))
  U.s_hook = make_label(g, zh16, 0x4ADBA8, 172, 141, 138, CENTER_TEXT, "c1")
  lv_obj_set_size(U.s_hook, 138, 26)
  set_visible(U.s_hook, false)
  U.hook_chars = {}
  for i = 1, 12 do
    local hc = make_label(g, zh16, 0x4ADBA8, -60, 141, 22, CENTER_TEXT, nil)
    lv_obj_set_size(hc, 22, 24)
    clip_label(hc)
    set_visible(hc, false)
    U.hook_chars[i] = hc
  end
  U.s_line = make_label(g, zh12, 0xEEF5F4, 172, 175, 138, nil, "text")
  lv_obj_set_size(U.s_line, 138, 18)
  if lv_label_set_long_mode then
    pcall(lv_label_set_long_mode, U.s_line, rawget(_G, "LV_LABEL_LONG_SCROLL_CIRCULAR") or 2)
  end
  make_static(g, "运行中", 172, 196, 62, CENTER_TEXT)
  U.run_v = clip_label(make_label(g, EN20, 0x4ADBA8, 172, 212, 62, CENTER_TEXT, "c1"))
  make_static(g, "待查看", 238, 196, 72, CENTER_TEXT)
  U.unread_v = clip_label(make_label(g, EN20, 0xF5B95F, 238, 212, 72, CENTER_TEXT, "amber"))
end

-- ---------- 2. 能量积分舱（三档，整组在顶线 y=26 与底栏 y=214 之间居中展开） ----------
do
  local g = P.credits
  local roles = { "c1", "amber", "green" }
  for i = 1, 3 do
    local y = 40 + (i - 1) * 58
    local nm = clip_label(make_static(g, "", 172, y, 72))
    local pct = clip_label(make_label(g, EN16, 0xEEF5F4, 228, y - 2, 82, RIGHT_TEXT, "text"))
    local tr, fl = make_bar(g, 172, y + 22, 138, 4, roles[i])
    local val = clip_label(make_label(g, EN12, 0x8BA5A6, 172, y + 30, 78, nil, "muted"))
    local rst = clip_label(make_label(g, zh12, 0x8BA5A6, 252, y + 30, 58, RIGHT_TEXT, "muted"))
    U.tiers[i] = { nm = nm, pct = pct, tr = tr, fl = fl, val = val, rst = rst }
  end
end

-- ---------- 3. Token 趋势舱（网格暗色弱化、图表区整体下移与页脚对称） ----------
do
  local g = P.curve
  U.v_label = clip_label(make_label(g, zh12, 0xEEF5F4, 170, 40, 74, nil, "text"))
  U.v_note = clip_label(make_label(g, zh12, 0x8BA5A6, 230, 40, 80, RIGHT_TEXT, "muted"))
  U.v_peak = clip_label(make_label(g, zh12, 0x4ADBA8, 170, 64, 140, nil, "c1"))
  for _, gy in ipairs({ 96, 122, 148 }) do make_rect(g, 140, 1, 170, gy, 0x102624, "track") end
  U.line = lv_line_create(g)
  lv_obj_set_pos(U.line, 0, 0)
  lv_obj_set_style_line_width(U.line, 2, MAIN)
  tag_color(U.line, "c1", "line")
  for i = 1, 5 do
    local d = make_rect(g, 5, 5, 170, 130, 0x4ADBA8, "c1")
    lv_obj_set_style_radius(d, 5, MAIN)
    U.dots[i] = d
  end
  for i = 1, 3 do
    local al = (i == 2) and CENTER_TEXT or (i == 3 and RIGHT_TEXT or nil)
    U.xlabs[i] = clip_label(make_label(g, EN12, 0x8BA5A6, (i == 1 and 170 or (i == 2 and 215 or 264)), 157, (i == 2 and 50 or 46), al, "muted"))
  end
  make_rect(g, 140, 1, 170, 196, 0x102624, "track")
  make_static(g, "上下文", 170, 216, 50)
  U.v_doing = clip_label(make_label(g, zh12, 0xEEF5F4, 222, 216, 88, RIGHT_TEXT, "text"))
end

-- ---------- 4. 纯享悬浮舱 ----------
U.f_line = make_label(P.focus, EN12, 0x4ADBA8, 146, 216, 164, RIGHT_TEXT, "c1")

-- 18 种掉落图标预载（启动一次读入内存句柄）
local DROP_DEFS = {
  cookie = { file = "cookie565.bmp", half = 22 },
  cookie_s = { file = "cookie_s565.bmp", half = 14 },
  gold = { file = "drop_gold.bmp", half = 14 }, ingot = { file = "drop_ingot.bmp", half = 14 },
  packet = { file = "drop_packet.bmp", half = 14 }, heart = { file = "drop_heart.bmp", half = 14 },
  flower = { file = "drop_flower.bmp", half = 14 }, star = { file = "drop_star.bmp", half = 14 },
  gem = { file = "drop_gem.bmp", half = 14 }, moon = { file = "drop_moon.bmp", half = 14 },
  bolt = { file = "drop_bolt.bmp", half = 14 }, coffee = { file = "drop_coffee.bmp", half = 14 },
  fish = { file = "drop_fish.bmp", half = 14 }, peach = { file = "drop_peach.bmp", half = 14 },
  candy = { file = "drop_candy.bmp", half = 14 }, planet = { file = "drop_planet.bmp", half = 14 },
  clover = { file = "drop_clover.bmp", half = 14 }, medal = { file = "drop_medal.bmp", half = 14 },
}
local ITEM_ZH = {
  cookie = "曲奇投喂", cookie_s = "小饼干脆", gold = "金币雨", ingot = "元宝雨", packet = "红包雨",
  heart = "桃心雨", flower = "花瓣雨", star = "星光雨", gem = "魔晶雨", moon = "月光雨",
  bolt = "闪电充能", coffee = "咖啡雨", fish = "锦鲤雨", peach = "仙桃雨", candy = "糖果雨",
  planet = "星球雨", clover = "幸运草雨", medal = "勋章雨",
}
local drop_src = {}
local drop_handles = {}
if lv_img_load_bmp565 then
  for k, def in pairs(DROP_DEFS) do
    local ok, h = pcall(lv_img_load_bmp565, dir_lv .. "/assets/" .. def.file)
    if ok and type(h) == "number" and h > 0 then
      drop_src[k] = { handle = h, half = def.half }
      drop_handles[#drop_handles + 1] = h
    end
  end
end
APP.drop_handles = drop_handles

-- 两张独立不透明 RGB565 画布（黑底在棱镜下即透明；内部纯内存 blit，无 JPG 解码与跨层键控混合）
if lv_canvas_create then
  local ok1, cv1 = pcall(lv_canvas_create, root, 168, 186, LV_IMG_CF_TRUE_COLOR or 0)
  if ok1 and cv1 then
    hero_cvs = cv1
    lv_obj_set_pos(hero_cvs, 0, 24)
    lv_canvas_fill_bg(hero_cvs, 0x000000, 255)
  end
end
-- 顶栏与分隔线置于不透明角色画布之上，避免左半段分隔线被画布黑底遮住
if lv_obj_move_foreground then
  for _, o in ipairs({ top_line, status_label, time_label, top_dot }) do pcall(lv_obj_move_foreground, o) end
end

-- 当前喵 12 帧 BMP 句柄分片预载：首帧立即加载上屏，其余 11 帧在画布定时器里每帧补 1 张（单次约几十 ms 不卡）
APP.anim_handles = {}
local preload_q = nil
local function free_anim_handles()
  local old = APP.anim_handles or {}
  APP.anim_handles = {}
  if lv_img_free_handle then
    for _, h in pairs(old) do pcall(lv_img_free_handle, h) end
  end
end
start_cat_preload = function(cat_id)
  free_anim_handles()
  preload_q = nil
  APP.perf_preload_start = now_ms()
  if lv_img_load_bmp565 then
    local ok, h = pcall(lv_img_load_bmp565, dir_lv .. string.format("/assets/c%02d_1.bmp", cat_id))
    if ok and type(h) == "number" and h > 0 then APP.anim_handles[1] = h end
    preload_q = { cat_id = cat_id, next_idx = 2 }
  end
  APP.canvas_dirty = true
end

local function tick_preload(now)
  if not preload_q or preload_q.cat_id ~= APP.cat_id then return end
  local idx = preload_q.next_idx
  if idx > 12 then
    APP.perf_preload_ms = now - (APP.perf_preload_start or now)
    preload_q = nil
    return
  end
  local ok, h = pcall(lv_img_load_bmp565, dir_lv .. string.format("/assets/c%02d_%d.bmp", preload_q.cat_id, idx))
  if ok and type(h) == "number" and h > 0 then
    APP.anim_handles[idx] = h
    preload_q.next_idx = idx + 1
    APP.canvas_dirty = true
  else
    preload_q = nil -- 文件缺失则安全终止，不反复重试
  end
end

local function current_cat_handle(t, animating)
  if not animating then return APP.anim_handles[1] end
  -- 预载进行中也按原帧号顺序播放（未就绪帧回退最近已加载的前序帧），不因已加载数量取模而乱序跳帧
  local idx = math.max(1, math.min(ANIM_FRAMES, APP.anim_frame or 1))
  while idx > 1 and not APP.anim_handles[idx] do idx = idx - 1 end
  return APP.anim_handles[idx] or APP.anim_handles[1]
end

-- 单次投喂只掉一种物品（或一轮纯烟花秀），绝不混杂
local drops = {}
local FW_COLS = { 0xFFD43B, 0xFF4D8D, 0x2DE5C0, 0x4DC3FF, 0xC77DFF, 0xFF8A3D }
local feed_active = false

local function build_drops(mini)
  drops = {}
  local st = CAT_STYLE[APP.cat_id] or CAT_STYLE[21]
  local pool = st.pool
  local cand = {}
  for _, k in ipairs(pool) do cand[#cand + 1] = k end
  if not mini then
    cand[#cand + 1] = "fw"
    if FW_PRONE[APP.cat_id] then cand[#cand + 1] = "fw" end
  end
  math.randomseed(math.floor(now_ms() % 2147483646) + math.floor(APP.cat_id * 97))
  local pick = cand[math.random(#cand)]
  local is_wide = (APP.layout == "focus")
  local screen_cx = (APP.layout == "focus" and 160 or 84)
  APP.drop_screen_cx = screen_cx
  if pick == "fw" then
    APP.feed_drop_kind = "fw"
    APP.feed_tip = "烟花盛宴"
    local xs = is_wide and { 96, 224, 160 } or { 48, 120, 82 }
    local ys = is_wide and { 56, 52, 46 } or { 58, 54, 48 }
    for f = 1, 3 do
      drops[#drops + 1] = {
        kind = "fw", delay = 40 + (f - 1) * 480, rise = 380,
        fx = xs[f] + math.random(-4, 4), fy = ys[f] + math.random(-3, 3),
        seed = math.random() * 3.14, col_off = math.random(0, 5),
      }
    end
  else
    APP.feed_drop_kind = pick
    APP.feed_tip = ITEM_ZH[pick] or "投喂中"
    local src = drop_src[pick] or drop_src.cookie_s or drop_src.cookie
    local n_img = mini and 4 or (pick == "cookie" and 6 or 9)
    for i = 1, n_img do
      drops[#drops + 1] = {
        kind = "img", src = src,
        delay = math.floor(math.random() * 700),
        dur = math.random(1180, 1550),
        cx0 = screen_cx + math.random(-66, 66),
        drift = math.random(-16, 16),
        swing = (pick == "flower" or pick == "heart" or pick == "fish" or pick == "candy") and math.random(7, 11) or math.random(3, 7),
        ph = math.random() * 6.28,
      }
    end
  end
end

local function cvs_rect(cvs, w_lim, h_lim, x, y, w, h, color)
  x, y = math.floor(x), math.floor(y)
  if x < 0 or y < 0 or x + w > w_lim or y + h > h_lim then return end
  local ok = pcall(lv_canvas_draw_rect, cvs, x, y, w, h, color, 255)
  if not ok then
    pcall(lv_canvas_draw_rect, cvs, x, y, w, h, { bg_color = color, bg_opa = 255, radius = 0, border_width = 0 })
  end
end


local function cvs_streak(cvs, x1, y1, x2, y2, color)
  local ok = pcall(lv_canvas_draw_line, cvs, math.floor(x1), math.floor(y1), math.floor(x2), math.floor(y2), color, 255, 2)
  if not ok then cvs_rect(cvs, 9999, 9999, x1, y1, 3, 3, color) end
end

-- el 为投喂经过毫秒；ox, oy 为画布左上角的屏幕坐标
local function draw_drops_into(cvs, w_lim, h_lim, el, ox, oy, oy_base)
  for _, d in ipairs(drops) do
    local let = el - d.delay
    if let >= 0 then
      if d.kind == "img" and d.src then
        local prog = let / d.dur
        if prog <= 1 then
          local half = d.src.half
          local top_cy = oy_base + 6 + half
          local bot_cy = oy_base + 170 - half
          local cy = top_cy + (bot_cy - top_cy) * prog
          local x = d.cx0 + math.sin(prog * 5.6 + d.ph) * d.swing + d.drift * prog * 0.4
          local px = math.floor(x - half - ox + 0.5)
          local py = math.floor(cy - half - oy + 0.5)
          if px >= 0 and py >= 0 and px + half * 2 <= w_lim and py + half * 2 <= h_lim then
            lv_canvas_draw_img(cvs, px, py, d.src, { opa = 255 })
          end
        end
      elseif d.kind == "fw" then
        local fx_l, fy_l = d.fx - ox, d.fy - oy
        if let < d.rise then
          local u = let / d.rise
          local py = (h_lim - 20) - u * ((h_lim - 20) - fy_l)
          cvs_rect(cvs, w_lim, h_lim, fx_l - 1, py, 3, 3, 0xFFF6C8)
          cvs_rect(cvs, w_lim, h_lim, fx_l, py + 4, 2, 2, 0xFFB347)
        else
          local bt = (let - d.rise) / 1350
          if bt <= 1 then
            local c1 = (APP.colors and APP.colors.c1) or 0x3DE6C4
            local ease = 1 - (1 - bt) * (1 - bt)
            for i = 0, 19 do
              if bt < 0.62 or (math.floor(el / 80) + i) % 2 == 0 then
                local ang = i * 0.314159 + d.seed
                local head_r = math.min(ease * (28 + (i % 3) * 5), math.max(10, fy_l - 8))
                local tail_r = math.max(2, head_r - 10)
                local x2 = fx_l + math.cos(ang) * head_r
                local y2 = math.min(h_lim - 5, fy_l + math.sin(ang) * head_r + bt * bt * 20)
                local x1 = fx_l + math.cos(ang) * tail_r
                local y1 = math.min(h_lim - 4, fy_l + math.sin(ang) * tail_r + bt * bt * 20)
                local col = (i % 6 == 0) and c1 or FW_COLS[(i + d.col_off) % #FW_COLS + 1]
                cvs_streak(cvs, x1, y1, x2, y2, col)
                if bt < 0.6 then cvs_rect(cvs, w_lim, h_lim, x2 - 1, y2 - 1, 3, 3, col) end
              end
            end
          end
        end
      end
    end
  end
end


local APP_CACHE_INIT = true
local function draw_hero_plane(t, eff_mode)
  if not hero_cvs then return end
  lv_canvas_frame_begin(hero_cvs)
  lv_canvas_fill_bg(hero_cvs, 0x000000, 255)
  local animating = (eff_mode == "working" or eff_mode == "thinking")
  local h = current_cat_handle(t, animating)
  if h then
    -- focus 布局猫居中（屏幕 x 中心 160 -> 但 hero_cvs 位于屏幕 x=0 宽168；focus 时把画布移到 x=76）
    lv_canvas_draw_img(hero_cvs, 2, 4, { handle = h }, { opa = 255 })
  end
  local el = t - (APP.feed_start or t)
  local cox = (APP.layout == "focus") and 76 or 0
  draw_drops_into(hero_cvs, 168, 186, el, cox, 24, 24)
  lv_canvas_frame_end(hero_cvs)
end

local hd_sz = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0}
local hd_ci = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0}
local hd_x = {-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999}
local hd_y = {-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999,-999}

local ring_w_cache = {0,0,0}

local function apply_theme(C)
  if type(C) ~= "table" or not C.c1 then return end
  APP.colors = C
  APP.hc_col_dirty = true
  APP.last_h3tip = nil
  APP.canvas_dirty = true
  for _, t in ipairs(APP.color_tags) do
    local col = C[t.role]
    if col then
      if t.kind == "text" then pcall(lv_obj_set_style_text_color, t.obj, col, MAIN)
      elseif t.kind == "bg" then pcall(lv_obj_set_style_bg_color, t.obj, col, MAIN)
      elseif t.kind == "line" then pcall(lv_obj_set_style_line_color, t.obj, col, MAIN) end
    end
  end
end

local function refresh_vis()
  set_visible(U.s_line, APP.show_footer)
  set_visible(U.s_hook, false)
  for k, pnl in pairs(P) do set_visible(pnl, k == APP.layout) end
  set_visible(status_label, true)
  set_visible(time_label, true)
  set_visible(top_dot, true)
  set_visible(top_line, true)
  set_visible(weather_label, true)
  set_visible(hero_img, false)
  if hero_cvs then
    set_visible(hero_cvs, true)
    pcall(lv_obj_set_pos, hero_cvs, (APP.layout == "focus") and 76 or 0, 24)
  end
  APP.canvas_dirty = true
end

local function apply_layout(layout)
  local ok = false
  for _, l in ipairs(LAYOUTS) do if l == layout then ok = true end end
  if not ok then layout = "split" end
  APP.layout = layout
  APP.anim_t0 = now_ms()
  refresh_vis()
end

local function apply_cat(cat_id, cat_name, rarity)
  cat_id = tonumber(cat_id) or APP.cat_id
  if cat_id < 1 or cat_id > CAT_COUNT then cat_id = APP.cat_id end
  local changed = (cat_id ~= APP.cat_id)
  APP.cat_id = cat_id
  if (not cat_name or not rarity) and CAT_META[cat_id] then
    cat_name = cat_name or CAT_META[cat_id][1]
    rarity = rarity or CAT_META[cat_id][2]
  end
  APP.cat_name = cat_name or ""
  APP.rarity = rarity or "R"
  APP.anim_frame = 1
  APP.anim_t0 = now_ms()
  APP.next_anim_ms = APP.anim_t0 + (CAT_FRAME_MS[cat_id] or 333)
  APP.hc_col_dirty = true
  if start_cat_preload then start_cat_preload(cat_id) end
  APP.canvas_dirty = true
end

local function apply_anim_src()
  -- 角色绘制由画布内存 BMP 句柄负责，旧 JPG 控件保持隐藏
end

local function sync_ui_to_bridge()
  if BRIDGE_BASE == "" or not http or not http.post then return end
  local body = sjson.encode({ cat_id = APP.cat_id, layout = APP.layout })
  pcall(function() http.post(BRIDGE_BASE .. "/ui_sync", {}, body, function() end) end)
end

local function start_feed_anim(notify_bridge, mode)
  local t = now_ms()
  APP.feed_local_seq = (APP.feed_local_seq or 0) + 1
  local mini = (mode == "mini")
  APP.feed_start, APP.feed_until = t, t + (mini and 1700 or 2550)
  APP.last_feed_ms = t
  build_drops(mini)
  feed_active = true
  APP.canvas_dirty = true
  if notify_bridge and not mini then
    APP.feed_total = (APP.feed_total or 0) + 1
    if BRIDGE_BASE ~= "" and http and http.get then pcall(function() http.get(BRIDGE_BASE .. "/fed", { timeout = 800 }, function() end) end) end
  end
end

-- 统一画布帧体（由单一主节拍器每 40ms 顺序调用，与 UI 更新同拍，杜绝多定时器交错抢拍）
local function run_canvas_step(t)
  if (APP.tick or 0) % 3 == 1 then tick_preload(t) end
  local eff_mode = (t < (APP.local_pet_until or 0)) and "pet" or (APP.net_mode or "idle")
  local feeding = feed_active and t < (APP.feed_until or 0)
  if feed_active and not feeding then
    feed_active = false
    APP.canvas_dirty = true
  end
  local drew = false
  local d0 = now_ms()
  -- 仅在投喂掉落动画进行、显式脏标记（换喵/换主题/布局/预载新帧）或帧号实际变化时才重绘画布；
  -- 不再因为「工作中」状态本身无条件 25fps 重绘静止帧
  if feeding or APP.canvas_dirty or APP.last_drawn_frame ~= (APP.anim_frame or 1) then
    draw_hero_plane(t, eff_mode)
    APP.last_drawn_frame = APP.anim_frame or 1
    APP.canvas_dirty = false
    drew = true
  end
  local dms = now_ms() - d0
  local pr = APP.perf_draw
  if not pr then
    pr = { last_t = t, n = 0, draw_n = 0, sum_ms = 0, max_ms = 0, sum_dt = 0, slow = 0 }
    APP.perf_draw = pr
  end
  if pr.last_t then
    local iv = t - pr.last_t
    pr.sum_dt = pr.sum_dt + iv
    if iv > 62 then pr.slow = pr.slow + 1 end
  end
  pr.last_t = t
  pr.n = pr.n + 1
  -- 单帧绘制耗时只在真正发生画布绘制的帧上统计，不被 25Hz 空节拍稀释
  if drew then pr.draw_n = (pr.draw_n or 0) + 1; pr.sum_ms = pr.sum_ms + dms end
  if drew and dms > pr.max_ms then pr.max_ms = dms end
end

-- 独立原速报帧器（仅 20ms 微秒级改帧号，不被画布渲染阻塞；严格按官方 APNG T_loop/12 间隔推进）
APP.next_anim_ms = now_ms() + (CAT_FRAME_MS[APP.cat_id] or 333)
local anim_timer = tmr.create()
APP.timers[#APP.timers + 1] = anim_timer
anim_timer:alarm(20, tmr.ALARM_AUTO, function()
  if APP.stopped or (app and app.exiting and app.exiting()) then return end
  local t = now_ms()
  local eff = (t < (APP.local_pet_until or 0)) and "pet" or (APP.net_mode or "idle")
  local animating = (eff == "working" or eff == "thinking")
  if animating then
    if not APP.next_anim_ms or t - APP.next_anim_ms > 1000 then APP.next_anim_ms = t end
    if t >= APP.next_anim_ms then
      APP.anim_frame = ((APP.anim_frame or 1) % ANIM_FRAMES) + 1
      APP.anim_adv_n = (APP.anim_adv_n or 0) + 1
      local fms = CAT_FRAME_MS[APP.cat_id] or 333
      APP.next_anim_ms = APP.next_anim_ms + fms
      if APP.next_anim_ms < t then APP.next_anim_ms = t + fms end
    end
  else
    APP.anim_frame = 1
    APP.next_anim_ms = t + (CAT_FRAME_MS[APP.cat_id] or 333)
  end
end)

local function exit_app_safe(reason)
  if APP.stopped then return end
  pcall(APP.stop, reason or "user")
  pcall(function() if app and app.exit then app.exit() end end)
end

if app and app.set_home_exit then pcall(app.set_home_exit, false) end -- 接管 HOME，确保先走完资源清理再退出
key.on(key.HOME, function(evt_type)
  if APP.stopped then return end
  if evt_type == key.SHORT then
    exit_app_safe("home")
  elseif evt_type == key.LONG_START then
    exit_app_safe("home_long")
  end
end)
key.on(key.LEFT, function(evt_type)
  if APP.stopped then return end
  if evt_type == key.SHORT then
    apply_cat(((APP.cat_id - 2) % CAT_COUNT) + 1)
    sync_ui_to_bridge()
  end
end)
key.on(key.RIGHT, function(evt_type)
  if APP.stopped then return end
  if evt_type == key.SHORT then
    apply_cat((APP.cat_id % CAT_COUNT) + 1)
    sync_ui_to_bridge()
  end
end)
key.on(key.UP, function(evt_type)
  if APP.stopped then return end
  if evt_type == key.SHORT then
    local idx = 1
    for i, l in ipairs(LAYOUTS) do if l == APP.layout then idx = i end end
    apply_layout(LAYOUTS[idx % #LAYOUTS + 1])
    sync_ui_to_bridge()
  end
end)
key.on(key.DOWN, function(evt_type)
  if APP.stopped then return end
  if evt_type == key.SHORT then start_feed_anim(true) end
end)

-- BLE 手柄标准轮询（对齐官方 20+ 示例：读 controller.state 算按下沿，忽略启动/重连时已按住的键）
-- hidpad 位映射：UP1 DOWN2 LEFT4 RIGHT8 A16 B32 SELECT4096 START8192 HOME32768
local function poll_gamepad()
  if APP.stopped or not (controller and controller.state) then return end
  local ok, pad = pcall(function() return controller.state("ble-main") end)
  if not ok or type(pad) ~= "table" or pad.connected == false then
    APP.pad_last = 0
    return
  end
  local b = math.floor(tonumber(pad.buttons) or 0)
  if APP.pad_last == nil then APP.pad_last = b; return end -- 首次采样忽略当前按住状态
  local pressed = b & ~APP.pad_last
  APP.pad_last = b
  if pressed == 0 then return end
  local function bit(m) return math.floor(pressed / m) % 2 == 1 end
  if bit(4096) or bit(32768) then
    exit_app_safe("pad")
  elseif bit(8192) or bit(1) then
    local idx = 1
    for i, l in ipairs(LAYOUTS) do if l == APP.layout then idx = i end end
    apply_layout(LAYOUTS[idx % #LAYOUTS + 1])
    sync_ui_to_bridge()
  elseif bit(2) then
    start_feed_anim(true)
  elseif bit(16) or bit(32) then
    start_feed_anim(true)
  elseif bit(4) then
    apply_cat(((APP.cat_id - 2) % CAT_COUNT) + 1); sync_ui_to_bridge()
  elseif bit(8) then
    apply_cat((APP.cat_id % CAT_COUNT) + 1); sync_ui_to_bridge()
  end
end

local polling = false
local poll_timer = tmr.create()
APP.timers[#APP.timers + 1] = poll_timer
poll_timer:alarm(1200, tmr.ALARM_AUTO, function()
  if APP.stopped then return end
  if polling or BRIDGE_BASE == "" or not http or not http.get then return end
  polling = true
  local ok = pcall(function()
    http.get(BRIDGE_URL, { timeout = 1000 }, function(code, body)
      polling = false
      if APP.stopped then return end
      if code == 200 and type(body) == "string" and sjson then
        local ok_dec, data = pcall(sjson.decode, body)
        if ok_dec and type(data) == "table" then APP.inbox = data end
      end
    end)
  end)
  if not ok then polling = false end
end)

-- 文本宽度估算与按像素宽度自适应（Montserrat 字形宽校准误差 <3%，阈值预留安全边距避免折行/切字）


local function choose_model_fit(s)
  s = (s and s ~= "") and s or "--"
  for _, f in ipairs({ EN14, EN12, EN10 }) do
    if measure_px(s, f) <= 130 then return s, f end
  end
  return fit_px_text(s, EN10, 130), EN10
end

local function fit_model_font_text(s)
  local txt, f = choose_model_fit(s)
  if APP.model_font ~= f then lv_obj_set_style_text_font(U.s_model, f, MAIN); APP.model_font = f end
  return txt
end

-- 伴航大字短语逐字动效（按喵职业分流光 shimmer / 跳动 wave / 呼吸变色 pulse）
local function split_u8(s)
  local out, i, n = {}, 1, #s
  while i <= n and #out < 10 do
    local b = s:byte(i)
    local step = (b >= 240 and 4) or (b >= 224 and 3) or (b >= 192 and 2) or 1
    out[#out + 1] = s:sub(i, i + step - 1)
    i = i + step
  end
  return out
end


local function layout_hook_pool(txt)
  APP.hook_chars_txt = txt or ""
  local chars = split_u8(APP.hook_chars_txt)
  APP.hook_chars_n = #chars
  local ws, total = {}, 0
  for i, ch in ipairs(chars) do
    local w = (#ch > 1) and 17 or ((ch == " ") and 5 or 9)
    ws[i] = w
    total = total + w
  end
  local x = 172 + math.floor((138 - total) / 2)
  if x < 171 then x = 171 end
  APP.hc_base_x = {}
  for i = 1, 12 do
    local lbl = U.hook_chars and U.hook_chars[i]
    if lbl then
      if i <= #chars then
        APP.hc_base_x[i] = x
        x = x + ws[i]
        set_text(lbl, "hc" .. i, chars[i])
      else
        set_visible(lbl, false)
      end
    end
  end
  APP.hc_static_sig = nil
  APP.hc_pos_cache = {}
  APP.hc_col_dirty = true
end

local function set_hc(i, x, y, col)
  local lbl = U.hook_chars[i]
  if not lbl then return end
  local key = x * 100000 + y
  if APP.hc_pos_cache[i] ~= key then
    APP.hc_pos_cache[i] = key
    pcall(lv_obj_set_pos, lbl, x, y)
  end
  local ck = "hcc" .. i
  if APP.text_cache[ck] ~= col then
    APP.text_cache[ck] = col
    pcall(lv_obj_set_style_text_color, lbl, col, MAIN)
  end
end

local function tick_hook_fx(t, eff_mode)
  if APP.layout ~= "split" then return end
  if APP.show_hook == false then
    if not APP.hc_all_hidden then
      for i = 1, 12 do set_visible(U.hook_chars[i], false) end
      APP.hc_all_hidden = true
    end
    APP.hc_static_sig = nil
    return
  end
  local n = APP.hook_chars_n or 0
  if n == 0 then
    if not APP.hc_all_hidden then
      for i = 1, 12 do set_visible(U.hook_chars[i], false) end
      APP.hc_all_hidden = true
    end
    return
  end
  APP.hc_all_hidden = false
  local active = (eff_mode == "working" or eff_mode == "thinking")
  local c1 = (APP.colors and APP.colors.c1) or 0x4ADBA8
  local c2 = (APP.colors and APP.colors.c2) or 0x62B6FF
  local style = (CAT_STYLE[APP.cat_id] and CAT_STYLE[APP.cat_id].fx) or "shimmer"

  if not active then
    -- 休息等非工作状态：静态纯色、居中归位（不跳动也不变色，只在需要时写一次 LVGL）
    local sig = n * 1000000 + c1 + (APP.hc_base_x[1] or 0)
    if APP.hc_static_sig ~= sig or APP.hc_col_dirty then
      APP.hc_static_sig, APP.hc_col_dirty = sig, false
      for i = 1, 12 do
        if i <= n then
          set_visible(U.hook_chars[i], true)
          set_hc(i, APP.hc_base_x[i] or 172, 141, c1)
        else
          set_visible(U.hook_chars[i], false)
        end
      end
    end
    return
  end

  APP.hc_static_sig = nil
  for i = 1, n do
    set_visible(U.hook_chars[i], true)
    local bx = APP.hc_base_x[i] or 172
    local y, col = 141, c1
    if style == "shimmer" then
      local pos = (t / 105) % (n + 5) - 1.5
      local dist = math.abs(i - pos)
      if dist < 0.85 then col = 0xFFF8DE
      elseif dist < 1.8 then col = mix_col(c1, 0xFFFFFF, 0.55)
      else col = mix_col(c1, c2, 0.22) end
    elseif style == "wave" then
      local ph = t / 120 - (i - 1) * 0.72
      local sv = math.sin(ph)
      local dy = 0
      if sv > 0 then dy = math.floor(sv * 4.5 + 0.5) end
      y = 141 - dy
      col = (sv > 0.72) and 0xFFE066 or mix_col(c1, c2, 0.28)
    else
      local u = (math.sin(t / 230 - (i - 1) * 0.48) + 1) * 0.5
      col = mix_col(c1, c2, u)
      if u > 0.86 then col = mix_col(col, 0xFFFFFF, 0.5) end
      y = 141 + math.floor(math.sin(t / 230 - (i - 1) * 0.48) * 1.2)
    end
    set_hc(i, bx, y, col)
  end
  for i = n + 1, 12 do set_visible(U.hook_chars[i], false) end
end

-- 体感手势状态机（融合加速度冲击 + 零校准姿态 roll/pitch + 陀螺仪辅助，30ms 定时器驱动）
local function peak_turns(vals, min_span)
  if #vals < 3 then return 0, 0, 0 end
  local vmin, vmax = vals[1], vals[1]
  for _, v in ipairs(vals) do if v < vmin then vmin = v end; if v > vmax then vmax = v end end
  local span = vmax - vmin
  if span < min_span then return 0, 0, span end
  local dir, ext, turns, last_dir = 0, vals[1], 0, 0
  for i = 2, #vals do
    local v = vals[i]
    if dir == 0 then
      if v > vals[1] then dir = 1; ext = v elseif v < vals[1] then dir = -1; ext = v end
    elseif dir == 1 then
      if v > ext then ext = v elseif ext - v >= min_span then turns = turns + 1; last_dir = 1; dir = -1; ext = v end
    else
      if v < ext then ext = v elseif v - ext >= min_span then turns = turns + 1; last_dir = -1; dir = 1; ext = v end
    end
  end
  return turns, last_dir, span
end

local function gesture_feedback_layout()
  local idx = 1
  for i, l in ipairs(LAYOUTS) do if l == APP.layout then idx = i end end
  local nxt = LAYOUTS[idx % #LAYOUTS + 1]
  pcall(apply_layout, nxt)
  pcall(sync_ui_to_bridge)
  APP.gesture_tip = "体感 · 布局：" .. (LAYOUT_ZH[nxt] or nxt)
  APP.gesture_tip_until = now_ms() + 1700
end

local function gesture_feedback_cat(dir)
  local next_id = ((APP.cat_id - 1 + dir) % CAT_COUNT) + 1
  pcall(apply_cat, next_id)
  APP.active_img_path = nil
  pcall(sync_ui_to_bridge)
  APP.gesture_tip = "伙伴 · " .. tostring(APP.cat_name or "")
  APP.gesture_tip_until = now_ms() + 1800
  pcall(start_feed_anim, true, "mini")
end

local function process_imu_sample(t, gx, gy, gz, wx, wy, wz, roll, pitch)
  if t < 2200 then return end
  local st = APP.imu_st
  if not st then
    st = { hist = {}, lx = nil, ly = nil, lz = nil, cd_until = 0, pending_tap = nil }
    APP.imu_st = st
  end
  st.hist[#st.hist + 1] = { t = t, x = gx, y = gy, z = gz, r = roll }
  while #st.hist > 0 and t - st.hist[1].t > 540 do table.remove(st.hist, 1) end

  local turns_x_all = 0
  if st.lx ~= nil and t >= st.cd_until then
    local dx, dy, dz = gx - st.lx, gy - st.ly, gz - st.lz
    local delta = math.sqrt(dx * dx + dy * dy + dz * dz)
    local adz, adx, ady = math.abs(dz), math.abs(dx), math.abs(dy)
    -- 垂直轴冲击（敲顶部）：adz 主导且超 0.21g 立即投喂，手感零延迟
    if adz >= 0.21 and adz >= math.max(adx, ady) * 0.85 and delta >= 0.23 then
      st.cd_until = t + 780
      st.hist = {}; st.pending_tap = nil
      st.lx, st.ly, st.lz = gx, gy, gz
      start_feed_anim(true)
      return
    elseif delta >= 0.30 and math.max(adx, ady) < 0.55 then
      -- 非垂直孤立冲击：挂起 220ms，若随后出现往复转向则归为换布局/换喵，否则确认为拍桌/侧面敲击
      st.pending_tap = t
    end
  end
  st.lx, st.ly, st.lz = gx, gy, gz
  if t < st.cd_until then return end

  local xs, ys = {}, {}
  for _, h in ipairs(st.hist) do xs[#xs + 1] = h.x; ys[#ys + 1] = h.y end
  local tx, _, span_x = peak_turns(xs, 0.22)
  local ty, _, span_y = peak_turns(ys, 0.22)
  if tx >= 1 or ty >= 1 then st.pending_tap = nil end

  local rmn, rmx = 999, -999
  for _, h in ipairs(st.hist) do
    local rvv = h.r or APP.imu_roll or 0
    if rvv < rmn then rmn = rvv end
    if rvv > rmx then rmx = rvv end
  end
  local roll_span = (#st.hist >= 4) and (rmx - rmn) or 0
  local span_t = (#st.hist >= 2) and (t - st.hist[1].t) or 0

  if span_t >= 170 and #st.hist >= 4 then
    local fb_ok = (ty >= 2 and span_y >= 0.38 and span_y > span_x * 1.18) or (roll_span >= 16 and ty >= 1 and span_y >= 0.28 and span_y >= span_x * 1.05)
    local lr_ok = (tx >= 2 and span_x >= 0.38 and span_x > span_y * 1.18)
    if fb_ok and not lr_ok then
      st.cd_until = t + 1400
      st.hist = {}; st.pending_tap = nil
      gesture_feedback_layout()
      return
    elseif lr_ok and not fb_ok then
      local h_n = #st.hist
      local dir = (st.hist[h_n].x >= st.hist[math.max(1, h_n - 2)].x) and 1 or -1
      st.cd_until = t + 1400
      st.hist = {}; st.pending_tap = nil
      gesture_feedback_cat(dir)
      return
    end
  end

  -- 非垂直孤立冲击确认：220ms 内无往复反转则投喂
  if st.pending_tap and t - st.pending_tap >= 220 and t >= st.cd_until then
    st.pending_tap = nil
    st.cd_until = t + 800
    st.hist = {}
    start_feed_anim(true)
    return
  end

  -- 无方向整体摇晃投喂：多轴冲击能量累计（不单独看角速度，防止甩腕换喵被抢判）
  local energy = 0
  for i = 2, #st.hist do
    local ddx = st.hist[i].x - st.hist[i - 1].x
    local ddy = st.hist[i].y - st.hist[i - 1].y
    local ddz = st.hist[i].z - st.hist[i - 1].z
    energy = energy + math.sqrt(ddx * ddx + ddy * ddy + ddz * ddz)
  end
  if energy >= 2.5 and #st.hist >= 5 and span_t <= 500 then
    st.cd_until = t + 950
    st.hist = {}; st.pending_tap = nil
    start_feed_anim(true)
  end
end


if app and app.on then
  pcall(function()
    app.on("imu", function(_, roll, pitch)
      if type(roll) == "number" then APP.imu_roll = roll end
      if type(pitch) == "number" then APP.imu_pitch = pitch end
    end)
  end)
end

local imu_timer = tmr.create()
APP.timers[#APP.timers + 1] = imu_timer
imu_timer:alarm(30, tmr.ALARM_AUTO, function()
  if APP.stopped then return end
  local ok_t, err_t = pcall(function()
    poll_gamepad()
    local now = now_ms()
    if not (imu and imu.raw) then return end
    local ok_i, ax, ay, az, gx0, gy0, gz0, ts_ms, seq = pcall(imu.raw)
    if ok_i and type(ax) == "number" and seq and seq ~= APP.last_seq then
      APP.last_seq = seq
      process_imu_sample(now, ax / 4096, ay / 4096, az / 4096,
        (tonumber(gx0) or 0) / 64, (tonumber(gy0) or 0) / 64, (tonumber(gz0) or 0) / 64,
        APP.imu_roll, APP.imu_pitch)
    end
  end)
  if not ok_t then print("wb_buddy imu err:", err_t) end
end)

local function consume_inbox(d)
  if type(d.ui_seq) == "number" and d.ui_seq ~= APP.ui_seq then
    APP.ui_seq = d.ui_seq
    if type(d.layout) == "string" and d.layout ~= APP.layout then apply_layout(d.layout) end
  end
  if tonumber(d.cat_id) ~= APP.cat_id or d.cat_name ~= APP.cat_name then
    apply_cat(d.cat_id or APP.cat_id, d.cat_name, d.rarity)
  end
  local old_footer, old_hook = APP.show_footer, APP.show_hook
  APP.show_footer = d.show_footer ~= false
  APP.show_hook = d.show_hook ~= false
  if old_footer ~= APP.show_footer or old_hook ~= APP.show_hook then refresh_vis() end
  local cols = d.colors
  if type(cols) == "table" then
    local sig = table.concat({ tostring(cols.c1), tostring(cols.c2), tostring(cols.dim), tostring(cols.line), tostring(cols.track), tostring(cols.text), tostring(cols.muted), tostring(cols.amber), tostring(cols.green) }, ",")
    if APP.colors_sig ~= sig then APP.colors_sig = sig; apply_theme(cols) end
  end

  APP.net_mode = d.mode or "idle"
  local sz = d.status_zh or "休息中"
  if sz == "待机中" then sz = "休息中" end
  APP.last_status_zh = sz
  APP.last_clock = d.clock or "--:--"

  APP.last_model = tostring(d.model or "--")
  local m = fit_model_font_text(d.model)
  set_text(U.s_model, "model", m)
  local pct = math.max(0, math.min(100, math.floor((tonumber(d.ctx_pct) or 0) + 0.5)))
  APP.last_pct = pct
  set_text(U.s_pct, "pct", tostring(pct) .. "%")
  set_text(U.s_ctx, "ctx", d.ctx_detail or d.ctx_text or "")
  local bw = math.floor(pct * 138 / 100)
  if pct > 0 and bw < 3 then bw = 3 end
  if APP.text_cache.bw ~= bw then APP.text_cache.bw = bw; lv_obj_set_width(U.s_fl, bw) end

  local hook_txt = (type(d.hook_line) == "string" and d.hook_line ~= "") and d.hook_line or (d.doing_short or "")
  local fitted_hook = fit_px_text(hook_txt, zh16, 132)
  set_text(U.s_hook, "hook", fitted_hook)
  if APP.hook_chars_txt ~= fitted_hook then layout_hook_pool(fitted_hook) end
  APP.last_gline_txt = tostring(d.group_merged_text or d.group_text or "")
  set_text(U.s_line, "gline", APP.last_gline_txt)
  APP.last_weather = tostring(d.weather_bottom_text or "")
  set_text(weather_label, "wbot", APP.last_weather)
  APP.last_run_n = math.floor(tonumber(d.running_count) or 0)
  set_text(U.run_v, "runv", tostring(APP.last_run_n))
  APP.last_unread_n = math.floor(tonumber(d.unread_count) or 0)
  set_text(U.unread_v, "unreadv", tostring(APP.last_unread_n))
  APP.top_time_text = d.top_time_text or d.time_hm or ""

  local tiers = type(d.tiers) == "table" and d.tiers or {}
  for i = 1, 3 do
    local t = tiers[i] or {}
    local w = U.tiers[i]
    set_text(w.nm, "tn" .. i, fit_px_text(t.name or "", zh12, 70))
    set_text(w.pct, "tp" .. i, fit_px_text(t.pct_text or "--", EN16, 80))
    set_text(w.val, "tv" .. i, fit_px_text(t.val_text or "", EN12, 76))
    local rt = tostring(t.reset_text or ""):gsub("天后重置", "天重置")
    set_text(w.rst, "tr" .. i, fit_px_text(rt, zh12, 56))
    local tp = tonumber(t.pct) or 0
    local tw = math.floor(tp * 138 / 100)
    if tp > 0 and tw < 3 then tw = 3 end
    if tw > 138 then tw = 138 end
    if APP.text_cache["tw" .. i] ~= tw then APP.text_cache["tw" .. i] = tw; lv_obj_set_width(w.fl, tw) end
  end

  local s = d.series
  if type(s) == "table" and type(s.ys) == "table" and #s.ys >= 3 then
    set_text(U.v_label, "slab", fit_px_text(s.label or "", zh12, 72))
    set_text(U.v_note, "snote", fit_px_text(s.note or "", zh12, 78))
    set_text(U.v_peak, "peak", fit_px_text(s.peak_text or "", zh12, 138))
    set_text(U.v_doing, "vdo", fit_px_text(d.ctx_detail or "", zh12, 88))
    local xl = s.x_labels or {}
    for i = 1, 3 do set_text(U.xlabs[i], "xl" .. i, fit_px_text(xl[i] or "", EN12, i == 2 and 48 or 44)) end
    local sig = table.concat(s.ys, ",") .. tostring(s.label) .. "/" .. table.concat(xl, ",")
    if APP.series_sig ~= sig then
      APP.series_sig = sig
      local n = #s.ys
      local flat, coords = {}, {}
      for i = 1, n do
        local px = 170 + math.floor((i - 1) * 140 / math.max(1, n - 1) + 0.5)
        local val = math.max(0, math.min(100, tonumber(s.ys[i]) or 0))
        local py = 144 - math.floor(val * 0.44 + 0.5)
        flat[#flat + 1] = px; flat[#flat + 1] = py
        coords[i] = { px, py }
      end
      pcall(lv_line_set_points, U.line, flat, n)
      -- 5 个标记点沿折线等距插值，避免点数非 5 时出现两点重叠在同一数据点
      for i = 1, 5 do
        local seg_f = (i - 1) * (n - 1) / 4
        local i0 = math.floor(seg_f)
        local frac = seg_f - i0
        local a, b = coords[i0 + 1], coords[math.min(n, i0 + 2)]
        local dx = a[1] + (b[1] - a[1]) * frac
        local dy = a[2] + (b[2] - a[2]) * frac
        lv_obj_set_pos(U.dots[i], math.floor(dx + 0.5) - 2, math.floor(dy + 0.5) - 2)
      end
    end
  end

  local mf = tostring(d.model or "--")
  local ftxt = fit_px_text(mf .. " · " .. tostring(pct) .. "%", EN12, 162)
  set_text(U.f_line, "fline", ftxt)

  if type(d.feed_seq) == "number" then
    if APP.last_feed_seq == nil then
      APP.last_feed_seq = d.feed_seq
      APP.feed_total = d.feed_count or APP.feed_total
    elseif d.feed_seq ~= APP.last_feed_seq then
      APP.last_feed_seq = d.feed_seq
      APP.feed_total = d.feed_count or APP.feed_total
      if now_ms() - (APP.feed_start or 0) > 900 then start_feed_anim(false) end
    end
  end
  if d.shot == true then APP.want_shot = true end
end

-- 性能监控：帧间隔分布/慢帧率/分阶段耗时/CPU 与内存占用（常驻低开销，供桥接/网页读取）
local PERF = {
  t_last = 0, win_start = now_ms(), frames = 0,
  sum_dt = 0, max_dt = 0, slow = 0, last_fps = 0, last_avg_dt = 0, last_max_dt = 0,
  t_consume_sum = 0, t_consume_max = 0, t_hud_sum = 0, t_anim_sum = 0, t_anim_max = 0,
  t_fx_sum = 0, t_fx_max = 0, t_draw_sum = 0, t_draw_max = 0, drop_frames = 0,
  cpu_mhz = (sys and sys.getcpufreq) and sys.getcpufreq() or 0,
}
APP.perf = PERF
if sys and sys.usage then
  local ok_u, uu = pcall(sys.usage)
  if ok_u and type(uu) == "table" then APP.sys_usage_cache = uu end
end
local function perf_summary()
  local pr = APP.perf_draw or {}
  local el = math.max(1, now_ms() - PERF.win_start)
  local c_fps = (pr.sum_dt and pr.sum_dt > 0 and (pr.n or 0) > 2) and (pr.n * 1000 / pr.sum_dt) or 0
  if c_fps > 0 then APP.last_good_c_fps = c_fps else c_fps = APP.last_good_c_fps or 0 end
  local dt_n = math.max(1, (pr.n or 1) - 1)
  return {
    canvas_fps = math.floor(c_fps * 10 + 0.5) / 10,
    canvas_avg_dt = math.floor(((pr.sum_dt or 0) / dt_n) * 10 + 0.5) / 10,
    canvas_slow_pct = math.floor((pr.slow or 0) * 100 / dt_n + 0.5),
    draw_avg_ms = math.floor(((pr.sum_ms or 0) / math.max(1, pr.draw_n or 0)) * 100 + 0.5) / 100,
    draw_max_ms = pr.max_ms or 0,
    ui_timer_fps = math.floor(PERF.frames * 1000 / el * 10 + 0.5) / 10,
    anim_fps = (function()
      local n = APP.anim_adv_n or 0
      local tnow = now_ms()
      if not PERF.fps_sample_t then PERF.fps_sample_t, PERF.fps_sample_n = tnow, n end
      local span = tnow - PERF.fps_sample_t
      if span >= 800 then
        APP.perf_anim_fps = math.floor((n - (PERF.fps_sample_n or n)) * 10000 / span + 0.5) / 10
        PERF.fps_sample_t, PERF.fps_sample_n = tnow, n
      end
      return APP.perf_anim_fps or 0
    end)(),
    preload_ms = APP.perf_preload_ms or 0,
    cpu_mhz = PERF.cpu_mhz, sys = APP.sys_usage_cache or nil,
    frame_ms = (CAT_FRAME_MS[APP.cat_id] or 333), anim_frame = APP.anim_frame,
  }
end
APP.perf_summary = perf_summary
local function perf_reset_win()
  PERF.t_last = 0; PERF.win_start = now_ms(); PERF.frames = 0
  PERF.sum_dt = 0; PERF.max_dt = 0; PERF.slow = 0
  PERF.t_consume_sum = 0; PERF.t_consume_max = 0; PERF.t_consume_n = 0
  PERF.t_anim_sum = 0; PERF.t_anim_max = 0; PERF.t_fx_sum = 0; PERF.t_fx_max = 0
  PERF.t_draw_sum = 0; PERF.t_draw_max = 0; PERF.drop_frames = 0
  local t = now_ms()
  APP.perf_draw = { last_t = t, n = 0, draw_n = 0, sum_ms = 0, max_ms = 0, sum_dt = 0, slow = 0 }
end
APP.perf_reset = perf_reset_win

local render_timer = tmr.create()
APP.timers[#APP.timers + 1] = render_timer
render_timer:alarm(40, tmr.ALARM_AUTO, function()
  if APP.stopped or (app and app.exiting and app.exiting()) then return end
  APP.tick = (APP.tick or 0) + 1
  if APP.tick % 25 == 0 then pcall(collectgarbage, "step", 20) end
  local t = now_ms()
  -- 性能指标采用最近 10 秒滚动窗口，避免启动预载的历史峰值永久卡住「流畅」徽章
  if t - PERF.win_start >= 10000 then perf_reset_win() end
  if PERF.t_last > 0 then
    local dt = t - PERF.t_last
    PERF.frames = PERF.frames + 1; PERF.sum_dt = PERF.sum_dt + dt
    if dt > PERF.max_dt then PERF.max_dt = dt end
    if dt > 65 then PERF.slow = PERF.slow + 1 end
  end
  PERF.t_last = t

  if APP.inbox then
    local d = APP.inbox
    APP.inbox = nil
    local c0 = now_ms()
    local ok_c, err_c = pcall(consume_inbox, d)
    local cdt = now_ms() - c0
    PERF.t_consume_sum = PERF.t_consume_sum + cdt; PERF.t_consume_n = (PERF.t_consume_n or 0) + 1
    if cdt > PERF.t_consume_max then PERF.t_consume_max = cdt end
    if not ok_c then print("wb_buddy inbox err:", err_c) end
  end

  if APP.local_queue and #APP.local_queue > 0 then
    local c = table.remove(APP.local_queue, 1)
    local touched = false
    if type(c.cat_id) == "number" then pcall(apply_cat, c.cat_id); touched = true end
    if type(c.layout) == "string" and c.layout ~= APP.layout then pcall(apply_layout, c.layout); touched = true end
    if c.act == "perf_reset" then perf_reset_win() end

    if c.act == "feed" then pcall(start_feed_anim, true) end
    if c.act == "shot" then APP.want_shot = true end
    if c.act == "exit" then
      -- APP.stop 会释放画布/句柄/字体并清屏，必须立刻结束本帧回调，绝不再触碰任何已释放 LVGL 对象
      pcall(function() APP.stop("local_web"); app.exit() end)
      return
    end
    if touched and BRIDGE_BASE ~= "" then pcall(sync_ui_to_bridge) end
  end
  if APP.stopped then return end


  local is_feed = t < APP.feed_until
  local eff_mode = (t < APP.local_pet_until) and "pet" or (APP.net_mode or "idle")
  local should_scroll = (eff_mode ~= "idle")
  if should_scroll ~= APP.scroll_on then
    APP.scroll_on = should_scroll
    if lv_label_set_long_mode then
      local mode_flag = should_scroll and (rawget(_G, "LV_LABEL_LONG_SCROLL_CIRCULAR") or 2) or (rawget(_G, "LV_LABEL_LONG_CLIP") or 4)
      pcall(lv_label_set_long_mode, U.s_line, mode_flag)
    end
    pcall(lv_label_set_text, U.s_line, "")
    APP.text_cache.gline = nil
    set_text(U.s_line, "gline", APP.last_gline_txt or "")
  end

  local st_col, dot_col, st_txt
  local cm = CAT_MOOD[APP.cat_id]
  local mood = (cm and (cm[eff_mode] or cm.idle)) or APP.last_status_zh or "休息中"
  local raw_st
  if t < (APP.gesture_tip_until or 0) then
    raw_st, st_col, dot_col = APP.gesture_tip or "", 0xFFE066, 0xFFE066
  elseif is_feed then
    raw_st, st_col, dot_col = APP.feed_tip or "好耶", 0xF5B95F, 0xF5B95F
    if APP.tick % 10 == 1 then set_led("#B87A1E") end
  else
    raw_st = (BRIDGE_BASE == "" and APP.last_clock == "--:--") and "待配对" or (tostring(APP.cat_name or "") .. "：" .. tostring(mood))
    st_col, dot_col = 0xEEF5F4, (MODE_COLOR[eff_mode] or MODE_COLOR.idle)
    if APP.tick % 40 == 1 then set_led(MODE_LED[eff_mode] or MODE_LED.idle) end
  end
  if APP.last_raw_st ~= raw_st then APP.last_raw_st = raw_st; APP.fitted_st = fit_px_text(raw_st, zh12, 170) end
  st_txt = APP.fitted_st or ""
  set_text(status_label, "st", st_txt)
  if APP.last_st_col ~= st_col then APP.last_st_col = st_col; pcall(lv_obj_set_style_text_color, status_label, st_col, MAIN) end
  if APP.last_dot_col ~= dot_col then APP.last_dot_col = dot_col; pcall(lv_obj_set_style_bg_color, top_dot, dot_col, MAIN) end
  set_text(time_label, "tm", APP.top_time_text or "")
  if APP.tick % 40 == 5 and sys and sys.usage then
    local ok_u, uu = pcall(sys.usage)
    if ok_u and type(uu) == "table" then APP.sys_usage_cache = uu end
  end

  -- 角色动作帧号由独立原速报帧器推进；此处仅画兼容占位（零耗时）
  local a0 = now_ms()
  apply_anim_src()
  local adt = now_ms() - a0
  PERF.t_anim_sum = PERF.t_anim_sum + adt
  if adt > PERF.t_anim_max then PERF.t_anim_max = adt end
  local f0 = now_ms()
  pcall(tick_hook_fx, t, eff_mode)
  local fdt = now_ms() - f0
  if fdt > PERF.t_fx_max then PERF.t_fx_max = fdt end

  pcall(run_canvas_step, t)

  if APP.want_shot and (APP.tick - (APP.last_shot_tick or -100)) > 20 then
    APP.want_shot = false
    APP.last_shot_tick = APP.tick
    if lv_snapshot_take and lv_snapshot_save_to_png then
      pcall(function()
        local snap = lv_snapshot_take(root, LV_IMG_CF_TRUE_COLOR or 2)
        if snap then
          local ok_sv = lv_snapshot_save_to_png(snap, "/sd/data/wb_shot.png")
          lv_snapshot_free(snap)
          if ok_sv ~= false then APP.shot_seq = (APP.shot_seq or 0) + 1 end
        end
      end)
    end
  end
end)

function APP.stop(reason)
  if APP.stopped then return end
  APP.stopped = true
  for _, item in ipairs(APP.http_routes or {}) do
    if httpd and httpd.unregister then pcall(httpd.unregister, item.method, item.route) end
  end
  APP.http_routes = {}
  for _, tm in ipairs(APP.timers) do
    pcall(function() tm:stop() end)
    pcall(function() tm:unregister() end)
  end
  APP.timers = {}
  pcall(function() key.off() end)
  pcall(function() if controller and controller.on then controller.on("ble-main", nil) end end)
  pcall(function() if app and app.on then app.on("imu", nil) end end)
  if app and app.set_home_exit then pcall(app.set_home_exit, true) end
  feed_active = false
  -- 先清空屏幕控件断开字体/画布引用，再释放图像句柄，最后释放字库（对齐 2048/CyberAquarium 官方退出顺序）
  if lv_obj_clean then pcall(lv_obj_clean, lv_scr_act()) end
  free_anim_handles()
  if lv_img_free_handle and APP.drop_handles then
    for _, h in ipairs(APP.drop_handles) do pcall(lv_img_free_handle, h) end
  end
  APP.drop_handles = {}
  if APP.font12 and lv_font_free then pcall(lv_font_free, APP.font12); APP.font12 = nil end
  if APP.font16 and lv_font_free then pcall(lv_font_free, APP.font16); APP.font16 = nil end
  if APP.old_led then set_led(APP.old_led) else set_led("#0A3B33") end
  if rawget(_G, APP_KEY) == APP then _G[APP_KEY] = nil end
end
APP.shutdown = APP.stop

-- 注册设备原生 WebUI：路由挂载后固件自动识别 WebUI，应用卡片出现「应用页面」「退出应用」
APP.http_routes = {}
do
  if httpd and httpd.dynamic then
    local route_base = (app and app.route_base and app.route_base()) or "/wb_buddy"
    local html_cache = nil
    -- 固件动态 handler 拿不到 Origin/自定义头且不支持 OPTIONS 预检；写操作改用页面内随机令牌防跨站伪造（CSRF）
    local seed_tick = (tmr and tmr.now and tmr.now()) or ((millis and millis()) or 1)
    math.randomseed(math.floor(seed_tick % 1073741823) + math.floor(now_ms() % 100000))
    local UI_TOKEN = string.format("%08x%08x%08x%08x", math.random(0, 1073741823), math.random(0, 1073741823), math.random(0, 1073741823), math.random(0, 1073741823))
    local function read_body(req, max_bytes)
      if not (req and req.getbody) then return "" end
      local parts, total = {}, 0
      for _ = 1, 32 do
        local ok, chunk = pcall(function() return req.getbody() end)
        if not ok or type(chunk) ~= "string" or chunk == "" then break end
        total = total + #chunk
        if total > max_bytes then return nil, "too large" end
        parts[#parts + 1] = chunk
      end
      return table.concat(parts), nil
    end
    local function url_decode(v)
      return tostring(v or ""):gsub("+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
    end
    local function read_html()
      if html_cache then return html_cache end
      local raw = file and file.getcontents and file.getcontents(dir_sd .. "/web.html")
      if type(raw) ~= "string" or raw == "" then return nil end
      local inject = '<script>window.WB_BRIDGE=' .. string.format("%q", BRIDGE_BASE)
        .. ';window.PRISM_DEVICE_IP=' .. string.format("%q", DEVICE_IP)
        .. ';window.PRISM_ROUTE_BASE=' .. string.format("%q", route_base)
        .. ';window.PRISM_UI_TOKEN=' .. string.format("%q", UI_TOKEN) .. ';</script>'
      raw = raw:gsub("<head>", "<head>" .. inject, 1)
      html_cache = raw
      return raw
    end
    local function handler()
      local body = read_html()
      if not body then
        return { status = "404 Not Found", type = "text/plain; charset=utf-8", body = "web.html not deployed" }
      end
      return {
        status = "200 OK",
        type = "text/html; charset=utf-8",
        -- 管理页不开放跨域读取（防外部网站读到页面内管理令牌），并禁止被第三方 iframe 嵌套点击劫持
        headers = { ["cache-control"] = "no-store", ["connection"] = "close", ["x-content-type-options"] = "nosniff", ["x-frame-options"] = "SAMEORIGIN" },
        body = body,
      }
    end
    -- 跨域响应不带凭证、仅允许简单请求；真正的写权限由 body 中的 UI_TOKEN 守护
    local function web_cors()
      return {
        ["cache-control"] = "no-store", ["connection"] = "close",
        ["access-control-allow-origin"] = "*",
        ["access-control-allow-methods"] = "GET, POST",
        ["access-control-allow-headers"] = "Content-Type",
        ["x-content-type-options"] = "nosniff",
      }
    end
    local function json_resp_h(tbl, status)
      tbl = tbl or {}; if tbl.ok == nil then tbl.ok = false end
      return { status = status or "200 OK", type = "application/json; charset=utf-8", headers = web_cors(), body = sjson.encode(tbl) }
    end
    local function json_ok_fields(t)
      t = t or {}; t.ok = true
      return json_resp_h(t, "200 OK")
    end
    local function read_param(req, key_name)
      local q = req and req.query
      if type(q) == "table" then
        local v = q[key_name]
        if v ~= nil then return tostring(v) end
      elseif type(q) == "string" then
        for pair in q:gmatch("([^&]+)") do
          local k, v = pair:match("^([^=]*)=(.*)$")
          if k == key_name and v then return url_decode(v) end
        end
      end
      local uri = tostring((req and (req.uri or req.path)) or "")
      local qs = uri:match("%?(.*)$")
      if qs then
        for pair in qs:gmatch("([^&]+)") do
          local k, v = pair:match("^([^=]*)=(.*)$")
          if k == key_name and v then return url_decode(v) end
        end
      end
      return nil
    end
    local function valid_lan_bridge(url)
      if not url:match("^http://") then return false, "桥接地址请使用 http:// 开头（本机桥接不启用 https）" end
      local ip_s, port_s = url:match("^http://([%d%.]+):(%d+)$")
      if not ip_s then ip_s = url:match("^http://([%d%.]+)$"); port_s = "8765" end
      if not ip_s then return false, "请输入形如 http://192.168.1.50:8765 的电脑局域网 IPv4 地址" end
      local a, b, c, d = ip_s:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
      a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
      if not a or a > 255 or b > 255 or c > 255 or d > 255 then return false, "IP 地址段超出范围" end
      local is_lan = (a == 10) or (a == 192 and b == 168) or (a == 172 and b >= 16 and b <= 31)
      if not is_lan or a == 127 then
        return false, "不能填 127.0.0.1 或公网地址：127.0.0.1 对棱镜指向它自己，请填电脑在 Wi-Fi 下的局域网 IP"
      end
      local port = tonumber(port_s) or 0
      if port < 1 or port > 65535 then return false, "端口号需在 1~65535 之间" end
      return true, string.format("http://%d.%d.%d.%d:%d", a, b, c, d, port)
    end
    local function save_bridge(req)
      local url = read_param(req, "url")
      local token = read_param(req, "token")
      local raw, berr = read_body(req, 2048)
      if berr then return json_resp_h({ ok = false, message = "请求体过大" }, "413 Payload Too Large") end
      if type(raw) == "string" and raw ~= "" and sjson then
        local ok_j, d = pcall(sjson.decode, raw)
        if ok_j and type(d) == "table" then
          url = d.url or d.bridge_url or url
          token = d.token or token
        end
      end
      if token ~= UI_TOKEN then return json_resp_h({ ok = false, message = "管理令牌无效，请刷新棱镜管理页后重试" }, "403 Forbidden") end
      url = tostring(url or ""):gsub("%s+", ""):gsub("/+$", "")
      local valid, norm_or_err = valid_lan_bridge(url)
      if not valid then return json_resp_h({ ok = false, message = norm_or_err }, "400 Bad Request") end
      url = norm_or_err
      local host = DEVICE_IP
      local written = false
      if file and file.putcontents and sjson then
        local ok_w, res = pcall(file.putcontents, dir_sd .. "/config.json", sjson.encode({ bridge_url = url, device_ip = host }))
        written = (ok_w and res ~= false and res ~= nil)
      end
      if not written then
        return json_resp_h({ ok = false, message = "写入配置失败，请检查存储空间后重试" }, "500 Internal Server Error")
      end
      BRIDGE_BASE = url
      BRIDGE_URL = BRIDGE_BASE .. "/device_state"
      html_cache = nil
      return json_ok_fields({ ok = true, message = "配对已保存", bridge_url = BRIDGE_BASE, device_ip = DEVICE_IP })
    end
    local function bridge_info()
      return json_ok_fields({ bridge_url = BRIDGE_BASE, device_ip = DEVICE_IP, shot_seq = APP.shot_seq or 0, cat_id = APP.cat_id, layout = APP.layout, drop_kind = APP.feed_drop_kind or "", feed_seq = APP.feed_local_seq or 0, perf = perf_summary() })
    end
    local function asset_file(req)
      local fname = tostring(read_param(req, "f") or "")
      if fname:find("%.%.", 1, true) or (not fname:match("^[%w_%-]+%.bmp$") and not fname:match("^[%w_%-]+%.png$")) then
        return { status = "400 Bad Request", type = "text/plain; charset=utf-8", body = "bad file" }
      end
      local data = file and file.getcontents and file.getcontents(dir_sd .. "/assets/" .. fname)
      if not data or #data == 0 then
        return { status = "404 Not Found", type = "text/plain; charset=utf-8", body = "not found" }
      end
      if #data > 200000 then
        return { status = "413 Payload Too Large", type = "text/plain; charset=utf-8", body = "file too large" }
      end
      local mime = fname:sub(-4) == ".png" and "image/png" or "image/bmp"
      return { status = "200 OK", type = mime,
        headers = { ["cache-control"] = "public, max-age=3600", ["connection"] = "close", ["access-control-allow-origin"] = "*", ["x-content-type-options"] = "nosniff" },
        body = data }
    end
    local function local_ui_cmd(req)
      local cmd = {}
      for _, key_name in ipairs({ "cat_id", "layout", "act", "token" }) do
        local v = read_param(req, key_name)
        if v ~= nil then cmd[key_name] = v end
      end
      local raw, berr = read_body(req, 4096)
      if berr then return json_resp_h({ ok = false, message = "请求体过大" }, "413 Payload Too Large") end
      if type(raw) == "string" and raw ~= "" and sjson then
        local ok_j, d = pcall(sjson.decode, raw)
        if ok_j and type(d) == "table" then
          for k, v in pairs(d) do cmd[k] = v end
        end
      end
      if type(cmd.token) ~= "string" or cmd.token ~= UI_TOKEN then
        return json_resp_h({ ok = false, message = "管理令牌无效，请刷新棱镜管理页后重试" }, "403 Forbidden")
      end
      local item = {}
      if cmd.cat_id ~= nil then
        local cid = tonumber(cmd.cat_id)
        if not cid or cid < 1 or cid > 23 then return json_resp_h({ ok = false, message = "cat_id 需在 1~23 之间" }, "400 Bad Request") end
        item.cat_id = math.floor(cid)
      end
      if cmd.layout ~= nil and cmd.layout ~= "" then
        if type(cmd.layout) ~= "string" or not LAYOUT_ZH[cmd.layout] then return json_resp_h({ ok = false, message = "未知布局" }, "400 Bad Request") end
        item.layout = cmd.layout
      end
      if cmd.act ~= nil and cmd.act ~= "" then
        if cmd.act == "feed" or cmd.act == "shot" or cmd.act == "exit" or cmd.act == "perf_reset" then
          item.act = cmd.act
        else
          return json_resp_h({ ok = false, message = "不支持的操作" }, "400 Bad Request")
        end
      end
      if next(item) == nil then return json_resp_h({ ok = false, message = "空指令" }, "400 Bad Request") end
      APP.local_queue = APP.local_queue or {}
      if #APP.local_queue >= 20 then return json_resp_h({ ok = false, message = "指令队列已满，请稍后再试" }, "429 Too Many Requests") end
      table.insert(APP.local_queue, item)
      return json_ok_fields({ queued = true })
    end
    local function shot_file()
      return { status = "302 Found", type = "text/plain; charset=utf-8",
        headers = { ["location"] = "/api/system/fs/file?path=/sd/data/wb_shot.png", ["cache-control"] = "no-store", ["access-control-allow-origin"] = "*" },
        body = "" }
    end
    local method = httpd.GET or "GET"
    local post_method = httpd.POST or "POST"
    local function reg(m, r, fn)
      local ok_call, err = pcall(httpd.dynamic, m, r, fn)
      if ok_call and not err then APP.http_routes[#APP.http_routes + 1] = { method = m, route = r } end
    end
    reg(method, route_base, handler)
    reg(method, route_base .. "/", handler)
    local function about_page()
      local raw = file.getcontents and file.getcontents(dir_sd .. "/info.html")
      if not raw then return { status = "404 Not Found", type = "text/plain; charset=utf-8", body = "info.html missing" } end
      if #raw > 160000 then
        -- 固件自定义路由直接返回 body 有大小上限（约 256KB），超限时改走原生静态文件接口避免 500
        return { status = "302 Found", type = "text/plain; charset=utf-8",
          headers = { ["location"] = "/api/system/fs/file?path=" .. dir_sd .. "/info.html", ["cache-control"] = "no-store" }, body = "" }
      end
      return { status = "200 OK", type = "text/html; charset=utf-8", headers = { ["cache-control"] = "no-store", ["connection"] = "close" }, body = raw }
    end
    reg(method, route_base .. "/about", about_page)
    reg(method, route_base .. "/asset", asset_file)
    reg(post_method, route_base .. "/api/local_ui", local_ui_cmd)
    reg(method, route_base .. "/api/shot_file", shot_file)
    reg(method, route_base .. "/api/info", bridge_info)
    reg(post_method, route_base .. "/api/bridge", save_bridge)
  end
end

apply_cat(21, "咒语喵", "R")
apply_layout(APP.layout or "split")
apply_anim_src()
set_led(MODE_LED.idle)
-- 启动一次性回收初始化临时字符串/表，避免刚开放 HTTP 路由时采样到未回收的初始化垃圾
pcall(collectgarbage, "collect")
return APP
