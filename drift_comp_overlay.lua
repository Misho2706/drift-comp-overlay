-- Drift Comp Overlay - ONLINE SCRIPT for AssettoServer (CSP)
--
-- The server sends this script to every player with Custom Shaders Patch when they join,
-- so nobody has to install anything. Players see the start lights, LEAD / CHASE names and
-- the judges' decision at the top of their screen.
--
-- Admin: log in with  /admin <password>  in chat, then open the chat app's extras menu and
-- choose "Drift Comp Overlay (admin)". Everything is sent as hidden online messages, so
-- nothing shows in chat.
--
-- Players can hide or show the overlay for themselves from the same extras menu.

-- ============================================================== settings (edit these)

local CONFIG = {
  -- web address of the folder with the images (must end with "/")
  imageBaseUrl = 'https://raw.githubusercontent.com/Misho2706/drift-comp-overlay/main/img/',

  -- driver names allowed to use the panel besides server admins (lower or upper case is fine)
  admins = {},
  -- true = only accept semaphore messages from drivers in "admins" above
  onlyListedAdmins = false,

  -- position and size on screen
  size = 1.0,             -- 1.0 = designed for 1080p; it scales with screen height automatically
  topOffset = 20,         -- pixels from the top of the screen
  horizontalOffset = 0,   -- pixels from the centre (negative = left)
  showBackground = true,

  -- font (a font built into Windows, so every player has it)
  font = 'Bahnschrift',
  fontOptions = 'Stretch=Condensed',
  boldWeight = 'Bold',
  regularWeight = 'Regular',

  -- lights
  stepTime = 1.0,         -- seconds between r1 -> r2 -> r3 -> green
  greenOffAfter = 3.0,    -- seconds green stays on before the lights turn off
  pitBlink = 0.5,

  -- driver names
  nameFont = 26,
  uppercase = true,
  nameColor = rgb(1, 1, 1),
  fadeTime = 0.35,
  slide = 16,
  showTags = true,
  tagTexts = { 'LEAD', 'CHASE' },
  tagFont = 12,

  -- judges
  judges = { 'Judge 1', 'Judge 2', 'Judge 3' },
  revealDelay = 0.6,
  cardTime = 0.35,
  cardHold = 0.3,
  cardMove = 0.6,
  hideAfter = 0,          -- seconds before the decision hides by itself, 0 = until hidden
  dimLoser = true,
  dimAmount = 0.35,
  winnerPulse = true,
  judgeFont = 15,
  verdictFont = 21,
  judgeColor = rgb(200 / 255, 204 / 255, 212 / 255),
  verdictColor = rgb(1, 1, 1),
  omtText = 'OMT',
}

local cfg = CONFIG
for i, name in ipairs(cfg.admins) do cfg.admins[i] = name:lower() end

local function fontSpec(weight)
  local spec = cfg.font .. ':@System;Weight=' .. weight
  if cfg.fontOptions ~= '' then spec = spec .. ';' .. cfg.fontOptions end
  return spec
end
local FONT_BOLD = fontSpec(cfg.boldWeight)
local FONT_REGULAR = fontSpec(cfg.regularWeight)

-- ============================================================== layout (sizes at size 1.0)

local LAMP_W, LAMP_H = 334, 100
local LAMP_CONTENT = { 13, 30, 649, 187 }  -- visible part of the light images, in image pixels (668x201)
local BG_W, BG_H = 360, 120
local PLATE_W, PLATE_H = 280, 60
local PLATE_ACCENT = 6
local PLATE_GAP = 10
local TAG_W, TAG_H, TAG_INSET = 76, 22, 14
local CARD_W, CARD_H, CARD_GAP = 220, 74, 6   -- judge cards (images are 440x148)
local CARD_TOP_GAP = 10
local CARD_ARROW = 40
local CARD_SLIDE = 12
local PULSE_TIME = 0.9

local screenScale = 1          -- updated every frame from the screen height
local OX, OY = 0, 0            -- top-left corner of the semaphore on screen
local function S(v) return v * cfg.size * screenScale end

local function layout()
  local pw, ph, gap = S(PLATE_W), S(PLATE_H), S(PLATE_GAP)
  local bw, bh = S(BG_W), S(BG_H)
  local bgX = pw + gap
  local appW = pw + gap + bw + gap + pw
  local lw, lh = S(LAMP_W), S(LAMP_H)
  local cx = (LAMP_CONTENT[1] + LAMP_CONTENT[3]) / 2 * lw / 668
  local cy = (LAMP_CONTENT[2] + LAMP_CONTENT[4]) / 2 * lh / 201
  local cw, ch, cgap = S(CARD_W), S(CARD_H), S(CARD_GAP)
  local cardsX = appW / 2 - cw / 2
  local cardsY = bh + S(CARD_TOP_GAP)
  local L = {
    app = vec2(appW, cardsY + 3 * ch + 2 * cgap + S(CARD_SLIDE)),
    bg = { bgX, 0, bw, bh },
    lamp = { bgX + bw / 2 - cx, bh / 2 - cy, lw, lh },
    plates = { { 0, (bh - ph) / 2, pw, ph }, { bgX + bw + gap, (bh - ph) / 2, pw, ph } },
    cards = {},
    cardsSide = { {}, {} },
  }
  for i = 1, 3 do
    L.cards[i] = { cardsX, cardsY + (i - 1) * (ch + cgap), cw, ch }
    for side = 1, 2 do
      local px = L.plates[side][1]
      L.cardsSide[side][i] = { px + pw / 2 - cw / 2, (bh + ph) / 2 + cgap + S(4) + (i - 1) * (ch + cgap), cw, ch }
    end
  end
  return L
end

-- ============================================================== helpers

local function ease(a) return a * a * (3 - 2 * a) end

local function easeOutBack(t)
  local c1 = 1.70158
  local c3 = c1 + 1
  t = t - 1
  return 1 + c3 * t * t * t + c1 * t * t
end

local function approach(value, target, step)
  if value < target then return math.min(target, value + step) end
  return math.max(target, value - step)
end

local function img(name) return cfg.imageBaseUrl .. name .. '.png' end

local function drawImage(name, r, alpha)
  if alpha <= 0.005 then return end
  ui.drawImage(img(name), vec2(OX + r[1], OY + r[2]), vec2(OX + r[1] + r[3], OY + r[2] + r[4]), rgbm(1, 1, 1, alpha))
end

-- draws text centred in a box, shrinking it if it does not fit (font must be pushed already)
-- removes the last letter, keeping multi-byte (UTF-8) letters whole
local function dropLastLetter(text)
  local n = #text
  while n > 1 do
    local b = text:byte(n)
    if b < 128 or b >= 192 then break end   -- found the first byte of the last letter
    n = n - 1
  end
  return text:sub(1, n - 1)
end

local function drawText(text, size, x, y, w, h, col, alpha)
  if text == '' or alpha <= 0.005 then return end
  -- keep a margin on both sides and never let the text be taller than the box
  local usable = w - 2 * S(8)
  local minSize = S(8)
  size = math.min(size, h * 0.85)
  for _ = 1, 8 do
    local width = ui.measureDWriteText(text, size).x
    if width <= usable or size <= minSize then break end
    size = math.max(minSize, size * usable / width * 0.96)
  end
  -- still too long at the smallest size: cut it and add "…"
  if ui.measureDWriteText(text, size).x > usable then
    while #text > 0 and ui.measureDWriteText(text .. '…', size).x > usable do
      text = dropLastLetter(text)
    end
    text = text .. '…'
  end
  ui.dwriteDrawTextClipped(text, size, vec2(OX + x, OY + y), vec2(OX + x + w, OY + y + h),
    ui.Alignment.Center, ui.Alignment.Center, false, rgbm(col.r, col.g, col.b, alpha))
end

local function trim(s) return (s or ''):match('^%s*(.-)%s*$') end

-- ============================================================== shared state
-- Everything the admin controls. A copy of it is sent to every driver.

local LIGHT_NONE, LIGHT_START, LIGHT_STOP, LIGHT_WAIT, LIGHT_OFF, LIGHT_PIT = 0, 1, 2, 3, 4, 5
local VERDICT_NONE, VERDICT_LEAD, VERDICT_CHASE, VERDICT_OMT = 0, 1, 2, 3

local shared = {
  light = LIGHT_NONE, lightSeq = 0, repeatEvery = 0,
  lead = '', chase = '',
  verdicts = { 0, 0, 0 }, decSeq = 0, decOn = false,
  judges = { cfg.judges[1], cfg.judges[2], cfg.judges[3] },
}

-- ============================================================== display state

local lamp = 'off'
local lightMode = 'idle'   -- idle | countdown | green | pit
local lightTimer, lightStep = 0, 0
local repeatEvery, repeatTimer = 0, 0
local pitOn = false

local tagged = { '', '' }  -- names the admin wants on the plates
local shown = { '', '' }   -- names currently on the plates (they fade before changing)
local alpha = { 0, 0 }

local decision = nil       -- { 'L', 'R', 'O' } kept while the cards fade out
local decisionOn = false
local decisionTimer = 0
local cardAlpha = { 0, 0, 0 }
local cardMove = { 0, 0, 0 }
local pulseTimer = -1
local judgeNames = { shared.judges[1], shared.judges[2], shared.judges[3] }

local function startCountdown()
  lightMode, lightTimer, lightStep = 'countdown', 0, 0
  lamp = 'r1'
end

local function applyLight(cmd, every, instant)
  repeatEvery, repeatTimer = 0, 0
  if cmd == LIGHT_START then
    repeatEvery = every or 0
    if instant then lightMode, lamp = 'idle', 'off' else startCountdown() end
  elseif cmd == LIGHT_STOP then lightMode, lamp = 'idle', 'red'
  elseif cmd == LIGHT_WAIT then lightMode, lamp = 'idle', 'r4'
  elseif cmd == LIGHT_OFF then lightMode, lamp = 'idle', 'off'
  elseif cmd == LIGHT_PIT then lightMode, lightTimer, pitOn, lamp = 'pit', 0, true, 'red'
  end
end

local function cardMoveStart(i) return (i - 1) * cfg.revealDelay + cfg.cardTime + cfg.cardHold end
local function allCardsRevealed() return decisionTimer >= cardMoveStart(3) + cfg.cardMove end

local function decisionWinner()
  if not decision then return nil end
  local l, r = 0, 0
  for i = 1, 3 do
    if decision[i] == 'L' then l = l + 1 elseif decision[i] == 'R' then r = r + 1 end
  end
  if l >= 2 then return 1 end
  if r >= 2 then return 2 end
  return nil
end

local function showDecision(verdicts, instant)
  local letters = { [VERDICT_LEAD] = 'L', [VERDICT_CHASE] = 'R', [VERDICT_OMT] = 'O' }
  decision = {}
  for i = 1, 3 do decision[i] = letters[verdicts[i]] or 'O' end
  decisionOn = true
  decisionTimer = instant and 1000 or 0
  pulseTimer = instant and PULSE_TIME + 1 or -1
  for i = 1, 3 do
    cardAlpha[i] = instant and 1 or 0
    cardMove[i] = instant and 1 or 0
  end
end

local function hideDecision() decisionOn = false end

-- applies a state received from the admin (or set by the admin locally)
local lastApplied = nil
local function applyShared(st, instant)
  local prev = lastApplied
  if not prev or prev.lightSeq ~= st.lightSeq then
    applyLight(st.light, st.repeatEvery, instant)
  end
  tagged[1], tagged[2] = st.lead, st.chase
  for i = 1, 3 do judgeNames[i] = st.judges[i] end
  if not prev or prev.decSeq ~= st.decSeq or prev.decOn ~= st.decOn then
    if st.decOn then showDecision(st.verdicts, instant) else hideDecision() end
  end
  lastApplied = {
    lightSeq = st.lightSeq, decSeq = st.decSeq, decOn = st.decOn,
  }
end

-- ============================================================== online messages

local receivedAny = false
local pendingSend = false
local sendCooldown = 0

local function isListedAdmin(name)
  name = (name or ''):lower()
  for _, a in ipairs(cfg.admins) do
    if a == name then return true end
  end
  return false
end

local semaphoreEvent = ac.OnlineEvent({
  ac.StructItem.key('semaphoreAwiteks_online_v1'),
  sentAt = ac.StructItem.int32(),
  light = ac.StructItem.uint8(),
  lightSeq = ac.StructItem.uint8(),
  repeatEvery = ac.StructItem.float(),
  lead = ac.StructItem.string(24),
  chase = ac.StructItem.string(24),
  v1 = ac.StructItem.uint8(),
  v2 = ac.StructItem.uint8(),
  v3 = ac.StructItem.uint8(),
  decSeq = ac.StructItem.uint8(),
  decOn = ac.StructItem.boolean(),
  j1 = ac.StructItem.string(20),
  j2 = ac.StructItem.string(20),
  j3 = ac.StructItem.string(20),
}, function(sender, data)
  -- our own messages come back to us too: we already applied them when sending
  if not sender or sender.index == 0 then return end
  if cfg.onlyListedAdmins and #cfg.admins > 0 and not isListedAdmin(ac.getDriverName(sender.index)) then return end

  local st = {
    light = data.light, lightSeq = data.lightSeq, repeatEvery = data.repeatEvery,
    lead = data.lead, chase = data.chase,
    verdicts = { data.v1, data.v2, data.v3 }, decSeq = data.decSeq, decOn = data.decOn,
    judges = { data.j1, data.j2, data.j3 },
  }
  -- the server re-sends the latest state to drivers who join later: show it without
  -- replaying the countdown or the card animations
  local instant = not receivedAny and math.abs(os.time() - data.sentAt) > 4
  receivedAny = true
  for k, v in pairs(st) do shared[k] = v end
  applyShared(st, instant)
end)

local function sendShared()
  pendingSend = true
end

local function trySend(dt)
  sendCooldown = math.max(0, sendCooldown - dt)
  if not pendingSend or sendCooldown > 0 then return end
  if not ac.getSim().isOnlineRace then
    pendingSend = false
    return
  end
  local ok = semaphoreEvent({
    sentAt = os.time(),
    light = shared.light, lightSeq = shared.lightSeq, repeatEvery = shared.repeatEvery,
    lead = shared.lead:sub(1, 23), chase = shared.chase:sub(1, 23),
    v1 = shared.verdicts[1], v2 = shared.verdicts[2], v3 = shared.verdicts[3],
    decSeq = shared.decSeq, decOn = shared.decOn,
    j1 = shared.judges[1]:sub(1, 19), j2 = shared.judges[2]:sub(1, 19), j3 = shared.judges[3]:sub(1, 19),
  }, true)  -- true: the server repeats it for drivers who connect later
  if ok then pendingSend = false end
  sendCooldown = 0.25   -- the original AC server needs at least 200 ms between messages
end

-- admin actions: change the shared state, show it here at once, then send it to everyone
local function adminChanged()
  applyShared(shared, false)
  sendShared()
end

local function adminLight(cmd, every)
  shared.light = cmd
  shared.lightSeq = (shared.lightSeq + 1) % 256
  shared.repeatEvery = every or 0
  adminChanged()
end

-- ============================================================== update (runs every frame)

local function updateLights(dt)
  if repeatEvery > 0 then
    repeatTimer = repeatTimer + dt
    if repeatTimer >= repeatEvery then
      repeatTimer = 0
      startCountdown()
    end
  end
  if lightMode == 'countdown' then
    lightTimer = lightTimer + dt
    if lightTimer >= cfg.stepTime then
      lightTimer = 0
      lightStep = lightStep + 1
      if lightStep == 1 then lamp = 'r2'
      elseif lightStep == 2 then lamp = 'r3'
      else lamp, lightMode = 'green', 'green' end
    end
  elseif lightMode == 'green' then
    lightTimer = lightTimer + dt
    if lightTimer >= cfg.greenOffAfter then
      lightMode, lamp = 'idle', 'off'   -- all lights off, semaphore stays visible
    end
  elseif lightMode == 'pit' then
    lightTimer = lightTimer + dt
    if lightTimer >= cfg.pitBlink then
      lightTimer = 0
      pitOn = not pitOn
      lamp = pitOn and 'red' or 'off'
    end
  end
end

local function plateTarget(i)
  if shown[i] == '' then return 0 end
  if cfg.dimLoser and decisionOn and allCardsRevealed() then
    local w = decisionWinner()
    if w and w ~= i then return cfg.dimAmount end
  end
  return 1
end

local function updatePlates(dt)
  local step = dt / cfg.fadeTime
  for i = 1, 2 do
    if shown[i] ~= tagged[i] then
      -- fade the old name out first, then swap in the new one
      alpha[i] = math.max(0, alpha[i] - step)
      if alpha[i] <= 0 then shown[i] = tagged[i] end
    else
      alpha[i] = approach(alpha[i], plateTarget(i), step)
    end
  end
end

local function updateCards(dt)
  local step = dt / cfg.cardTime
  if decisionOn then
    decisionTimer = decisionTimer + dt
    if allCardsRevealed() and cfg.winnerPulse then
      if pulseTimer < 0 then pulseTimer = 0
      elseif pulseTimer <= PULSE_TIME then pulseTimer = pulseTimer + dt end
    end
    if cfg.hideAfter > 0 and decisionTimer >= cfg.hideAfter + cardMoveStart(3) + cfg.cardMove then
      hideDecision()
    end
  end
  for i = 1, 3 do
    local want = (decisionOn and decisionTimer >= (i - 1) * cfg.revealDelay) and 1 or 0
    if decisionOn then
      cardMove[i] = math.clamp((decisionTimer - cardMoveStart(i)) / cfg.cardMove, 0, 1)
    end
    cardAlpha[i] = approach(cardAlpha[i], want, step)
  end
  if not decisionOn and math.max(cardAlpha[1], cardAlpha[2], cardAlpha[3]) <= 0 then
    decision = nil
  end
end

-- ============================================================== admin detection
-- CSP's own admin check (ac.getSim().isAdmin) does not understand every server's replies,
-- so the app also checks by itself: it sends "/ballast" (an admin-only command) and reads
-- the server's answer. Admins get a usage error, everyone else gets "not admin".
-- The answer is hidden from chat.

local localAdmin = false
local adminCheck = { active = false, timer = 0, autoIn = -1, result = '' }

local function startAdminCheck()
  if not ac.getSim().isOnlineRace then return end
  ac.checkAdminPrivileges()
  if ac.sendChatMessage('/ballast') then
    adminCheck.active, adminCheck.timer, adminCheck.result = true, 4, ''
  else
    adminCheck.autoIn = 1   -- sending too often: try again in a second
  end
end

ac.onChatMessage(function(message, senderCarIndex)
  if senderCarIndex ~= -1 or not adminCheck.active then return false end
  local m = message:lower()
  if m:find('not admin') or m:find('not an admin') then
    localAdmin, adminCheck.active, adminCheck.result = false, false, 'Not admin on this server.'
    return true
  elseif m:find('ballast') or m:find('syntax error') then
    localAdmin, adminCheck.active, adminCheck.result = true, false, ''
    return true
  end
  return false
end)

-- check again shortly after the user logs in with /admin <password>
ac.onOutgoingChatMessage(function(message)
  if message:lower():match('^%s*/admin') then adminCheck.autoIn = 1.5 end
  return false
end)

local function updateAdminCheck(dt)
  if adminCheck.autoIn >= 0 then
    adminCheck.autoIn = adminCheck.autoIn - dt
    if adminCheck.autoIn < 0 then startAdminCheck() end
  end
  if adminCheck.active then
    adminCheck.timer = adminCheck.timer - dt
    if adminCheck.timer <= 0 then
      adminCheck.active = false
      adminCheck.result = 'No answer from the server, try again.'
    end
  end
end

-- the first time the panel is opened, check once (admin rights can carry over from earlier)
local panelCheckedOnce = false

function script.update(dt)
  updateAdminCheck(dt)
  updateLights(dt)
  updatePlates(dt)
  updateCards(dt)
  trySend(dt)
end

-- ============================================================== drawing

local function plateRect(L, i)
  local r = L.plates[i]
  local x, y, w, h = r[1], r[2], r[3], r[4]
  local slide = (1 - ease(math.min(1, alpha[i]))) * S(cfg.slide)
  x = i == 1 and x - slide or x + slide
  -- the winner's plate beats twice when the decision is complete
  if pulseTimer >= 0 and decisionOn and decisionWinner() == i then
    local u = math.min(1, pulseTimer / PULSE_TIME)
    local grow = 1 + 0.08 * math.abs(math.sin(u * 2 * math.pi))
    x, y = x - w * (grow - 1) / 2, y - h * (grow - 1) / 2
    w, h = w * grow, h * grow
  end
  return { x, y, w, h }
end

local function displayName(i)
  return cfg.uppercase and shown[i]:upper() or shown[i]
end

local function cardRect(L, i)
  local r = L.cards[i]
  local x, y = r[1], r[2] + (1 - ease(cardAlpha[i])) * S(CARD_SLIDE)
  local v = decision and decision[i] or 'O'
  if v == 'L' or v == 'R' then
    -- stack cards on the same side one under another, without gaps
    local slot = 1
    for k = 1, i - 1 do if decision[k] == v then slot = slot + 1 end end
    local t = L.cardsSide[v == 'L' and 1 or 2][slot]
    local m = easeOutBack(cardMove[i])
    x = x + (t[1] - x) * m
    y = y + (t[2] - y) * math.min(1, m)
  end
  return { x, y, r[3], r[4] }
end

local function verdictText(i)
  if not decision then return '' end
  local v = decision[i]
  if v == 'O' then return cfg.omtText end
  local side = v == 'L' and 1 or 2
  local name = shown[side] ~= '' and shown[side] or tagged[side]
  if name == '' then return cfg.tagTexts[side] end
  return cfg.uppercase and name:upper() or name
end

local hiddenByPlayer = false

function script.drawUI()
  if hiddenByPlayer then return end
  local screen = ui.windowSize()
  screenScale = screen.y / 1080
  local L = layout()
  OX = (screen.x - L.app.x) / 2 + cfg.horizontalOffset * screenScale
  OY = cfg.topOffset * screenScale

  -- semaphore
  if cfg.showBackground then drawImage('semaphore_bg', L.bg, 1) end
  drawImage(lamp, L.lamp, 1)

  -- driver name plates with LEAD / CHASE badges
  ui.pushDWriteFont(FONT_BOLD)
  for i = 1, 2 do
    local a = ease(math.min(1, alpha[i]))
    if a > 0.005 then
      local r = plateRect(L, i)
      drawImage(i == 1 and 'name_left' or 'name_right', r, a)
      local accent = S(PLATE_ACCENT)
      local tx = i == 1 and r[1] + accent or r[1]
      drawText(displayName(i), S(cfg.nameFont), tx, r[2], r[3] - accent, r[4], cfg.nameColor, a)

      if cfg.showTags and cfg.tagTexts[i] ~= '' then
        local tw, th = S(TAG_W), S(TAG_H)
        local bx = i == 1 and r[1] + S(TAG_INSET) or r[1] + r[3] - S(TAG_INSET) - tw
        local tag = { bx, r[2] - th / 2, tw, th }
        drawImage(i == 1 and 'tag_left' or 'tag_right', tag, a)
        drawText(cfg.tagTexts[i], S(cfg.tagFont), tag[1], tag[2], tag[3], tag[4], rgb(1, 1, 1), a)
      end
    end
  end
  ui.popDWriteFont()

  -- judges' cards
  if decision then
    for i = 1, 3 do
      local a = ease(cardAlpha[i])
      if a > 0.005 then
        local r = cardRect(L, i)
        local v = decision[i]
        drawImage(v == 'L' and 'judge_left' or v == 'R' and 'judge_right' or 'judge_omt', r, a)

        -- text area skips the chevrons
        local arrow = S(CARD_ARROW)
        local tx, tw = r[1], r[3]
        if v == 'L' then tx, tw = r[1] + arrow, r[3] - arrow elseif v == 'R' then tw = r[3] - arrow end
        local bar = S(4)
        local topH = (r[4] - bar) * 0.42
        ui.pushDWriteFont(FONT_REGULAR)
        drawText(judgeNames[i], S(cfg.judgeFont), tx, r[2] + S(2), tw, topH, cfg.judgeColor, a)
        ui.popDWriteFont()
        ui.pushDWriteFont(FONT_BOLD)
        drawText(verdictText(i), S(cfg.verdictFont), tx, r[2] + topH, tw, r[4] - bar - topH, cfg.verdictColor, a)
        ui.popDWriteFont()
      end
    end
  end
end

-- ============================================================== admin control panel

local store = ac.storage({
  judge1 = cfg.judges[1], judge2 = cfg.judges[2], judge3 = cfg.judges[3],
  repeatSeconds = '30',
})
local panel = {
  lead = '', chase = '',
  judges = { store.judge1, store.judge2, store.judge3 },
  verdicts = { VERDICT_LEAD, VERDICT_LEAD, VERDICT_LEAD },
  repeatSeconds = store.repeatSeconds,
}
shared.judges = { panel.judges[1], panel.judges[2], panel.judges[3] }
judgeNames = { panel.judges[1], panel.judges[2], panel.judges[3] }

local function canControl()
  local sim = ac.getSim()
  if not sim.isOnlineRace then return true end   -- offline: everything works locally for practice
  if sim.isAdmin or localAdmin then return true end
  return isListedAdmin(ac.getDriverName(0))
end

local function connectedDrivers()
  local names = {}
  for i = 0, ac.getSim().carsCount - 1 do
    local car = ac.getCar(i)
    if car and car.isConnected then
      local n = ac.getDriverName(i)
      if n and n ~= '' then names[#names + 1] = n end
    end
  end
  table.sort(names, function(a, b) return a:lower() < b:lower() end)
  return names
end

local function driverField(label, value, id)
  ui.pushID(id)
  ui.setNextItemWidth(210)
  local v = ui.inputText(label, value)
  ui.sameLine(0, 4)
  ui.setNextItemWidth(26)
  ui.combo('##pick', '', ui.ComboFlags.NoPreview, function()
    for _, n in ipairs(connectedDrivers()) do
      if ui.selectable(n, n == v) then v = n end
    end
  end)
  if ui.itemHovered() then ui.setTooltip('Pick a connected driver') end
  ui.popID()
  return v
end

local function sendJudgeNames()
  for i = 1, 3 do
    local n = trim(panel.judges[i])
    if n == '' then n = 'Judge ' .. i end
    shared.judges[i] = n
  end
  store.judge1, store.judge2, store.judge3 = shared.judges[1], shared.judges[2], shared.judges[3]
end

local function panelUI()
  if not panelCheckedOnce and ac.getSim().isOnlineRace then
    panelCheckedOnce = true
    if not canControl() then startAdminCheck() end
  end
  if not canControl() then
    ui.textWrapped('Only the server admin can control the semaphore.')
    ui.textWrapped('Log in by typing  /admin <password>  in chat, then press the button below.')
    if adminCheck.active then
      ui.textDisabled('Checking…')
    elseif adminCheck.result ~= '' then
      ui.textDisabled(adminCheck.result)
    end
    if ui.button('Check admin status') then startAdminCheck() end
    return false
  end

  local sim = ac.getSim()
  if not sim.isOnlineRace then
    ui.textDisabled('Offline: changes only show on your screen.')
  elseif pendingSend then
    ui.textDisabled('Sending…')
  else
    ui.textDisabled('Everyone on the server sees your changes. Nothing shows in chat.')
  end

  -- lights
  ui.header('Lights')
  local bw = vec2(72, 0)
  if ui.button('START', bw) then adminLight(LIGHT_START, 0) end
  ui.sameLine(0, 4)
  if ui.button('STOP', bw) then adminLight(LIGHT_STOP) end
  ui.sameLine(0, 4)
  if ui.button('WAIT', bw) then adminLight(LIGHT_WAIT) end
  ui.sameLine(0, 4)
  if ui.button('OFF', bw) then adminLight(LIGHT_OFF) end
  ui.sameLine(0, 4)
  if ui.button('PIT', bw) then adminLight(LIGHT_PIT) end

  ui.setNextItemWidth(60)
  local newRepeat = ui.inputText('seconds##repeat', panel.repeatSeconds)
  if newRepeat ~= panel.repeatSeconds then
    panel.repeatSeconds = newRepeat
    store.repeatSeconds = newRepeat
  end
  ui.sameLine(0, 6)
  local every = tonumber(panel.repeatSeconds)
  if not every or every <= 0 then ui.pushDisabled() end
  if ui.button('Start repeating countdown') then adminLight(LIGHT_START, every) end
  if not every or every <= 0 then ui.popDisabled() end

  -- drivers
  ui.header('Drivers')
  panel.lead = driverField(cfg.tagTexts[1] ~= '' and cfg.tagTexts[1] or 'LEAD', panel.lead, 'lead')
  panel.chase = driverField(cfg.tagTexts[2] ~= '' and cfg.tagTexts[2] or 'CHASE', panel.chase, 'chase')
  if ui.button('Show names') then
    shared.lead, shared.chase = trim(panel.lead), trim(panel.chase)
    adminChanged()
  end
  ui.sameLine(0, 4)
  if ui.button('Swap') then
    panel.lead, panel.chase = panel.chase, panel.lead
    shared.lead, shared.chase = trim(panel.lead), trim(panel.chase)
    adminChanged()
  end
  ui.sameLine(0, 4)
  if ui.button('Hide names') then
    shared.lead, shared.chase = '', ''
    adminChanged()
  end

  -- judges
  ui.header('Judges')
  for i = 1, 3 do
    ui.pushID(i)
    ui.setNextItemWidth(140)
    panel.judges[i] = ui.inputText('##judge', panel.judges[i])
    ui.sameLine(0, 8)
    if ui.radioButton('Lead', panel.verdicts[i] == VERDICT_LEAD) then panel.verdicts[i] = VERDICT_LEAD end
    ui.sameLine(0, 8)
    if ui.radioButton('Chase', panel.verdicts[i] == VERDICT_CHASE) then panel.verdicts[i] = VERDICT_CHASE end
    ui.sameLine(0, 8)
    if ui.radioButton('OMT', panel.verdicts[i] == VERDICT_OMT) then panel.verdicts[i] = VERDICT_OMT end
    ui.popID()
  end
  if ui.button('Show decision') then
    sendJudgeNames()
    for i = 1, 3 do shared.verdicts[i] = panel.verdicts[i] end
    shared.decOn = true
    shared.decSeq = (shared.decSeq + 1) % 256
    adminChanged()
  end
  ui.sameLine(0, 4)
  if ui.button('Hide decision') then
    shared.decOn = false
    adminChanged()
  end

  ui.offsetCursorY(8)
  if ui.button('Clear all (names and decision)', vec2(-1, 0)) then
    shared.lead, shared.chase = '', ''
    shared.decOn = false
    adminChanged()
  end
  return false   -- keep the tool window open
end

-- admin panel: chat app -> extras menu -> "Drift Comp Overlay (admin)"
ui.registerOnlineExtra(ui.Icons.TrafficLight, 'Drift Comp Overlay (admin)',
  function() return canControl() or ac.getSim().sentAdminCommand end,
  panelUI, nil, ui.OnlineExtraFlags.Tool, ui.WindowFlags.AlwaysAutoResize, vec2(440, 600))

-- every player: chat app -> extras menu -> "Drift Comp Overlay: show / hide"
ui.registerOnlineExtra(ui.Icons.TrafficLight, 'Drift Comp Overlay: show / hide', nil, nil,
  function(ok) if ok then hiddenByPlayer = not hiddenByPlayer end end, ui.OnlineExtraFlags.None)
