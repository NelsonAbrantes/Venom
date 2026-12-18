-- Venom: a button for each weapon with its poison and the time left.
-- Left click puts the poison on that weapon again, right click picks
-- another one. Drops of the poison's color run down the button as it lands.

-- The key bindings' names (Bindings.xml), under AddOns > Venom
BINDING_HEADER_VENOM = "Venom"
_G["BINDING_NAME_CLICK VenomButton16:LeftButton"] = "Apply main hand poison"
_G["BINDING_NAME_CLICK VenomButton17:LeftButton"] = "Apply off hand poison"
_G["BINDING_NAME_CLICK VenomStealth:LeftButton"] = "Stealth"
BINDING_NAME_VENOM_SET1 = "Load poison set 1"
BINDING_NAME_VENOM_SET2 = "Load poison set 2"
BINDING_NAME_VENOM_SET3 = "Load poison set 3"

local _, playerClass = UnitClass("player")
if playerClass ~= "ROGUE" then return end

local Venom = {}
_G.Venom = Venom

local SIZE, GAP = 40, 10
local MENU_SIZE = 34 -- the buttons of the list of poisons

-- The options (Esc > Options > AddOns > Venom), kept in VenomDB
local DEFAULTS = {
  size = 100, -- the buttons' size, in percent
  opacity = 100,
  layout = "side", -- "side": side by side, "above": one above the other
  locked = false, -- Shift + drag doesn't move it
  animation = true, -- the drops as a poison lands
  warn = true, -- the red line blinking while a weapon has no poison
  showTime = true,
  showCharges = true,
  showHand = true, -- "MH" / "OH" over each button
  -- Where each text is on its button ("default": time under, charges in
  -- the corner, hand over) and how far it's moved from there
  timePos = "default", timeX = 0, timeY = 0,
  chargesPos = "default", chargesX = 0, chargesY = 0,
  handPos = "default", handX = 0, handY = 0,
  -- Each text's own font ("default": the font above) and size (in percent
  -- of the text size above)
  timeFont = "default", timeSize = 100,
  chargesFont = "default", chargesSize = 100,
  handFont = "default", handSize = 100,
  countFont = "default", countSize = 100,
  countPos = "default", countX = 0, countY = 0,
  showCount = true, -- how many of the poison are in the bags
  lowCount = 5, -- the count turns orange at this many or fewer (0: never)
  visibility = "always", -- "always" or "needed": only with no poison or low time
  remind = true, -- a reminder entering a dungeon or raid, and on ready checks
  remindTime = 10, -- minutes: a poison with less than this is in the reminder
  useSets = true, -- the poison sets' buttons in the right-click list
  shadows = true, -- in stealth the buttons sink into the shadows
  smoke = "linger", -- smoke from the unit frame entering stealth: "off", "burst", "linger" (and a purple glow)
  ghost = 40, -- the unit frame's opacity while in stealth (100: unchanged)
  stealthColor = "purple", -- the glow and wisps in stealth: "purple" or "smoke" (grey)
  notes = true, -- a line about each poison in the tooltip
  stealthButton = true, -- a Stealth button beside the poisons
  hideStance = true, -- the game's stance bar hidden while it's shown
  stealthRemind = true, -- after a fight, it breathes once Stealth is ready
  safeStealth = true, -- pressing Stealth again in stealth doesn't leave it
  stealthDock = "frame", -- where the Stealth eye is: "frame" (on your unit frame's portrait) or "buttons"
  shop = true, -- at a vendor of poison materials, what's missing and a Buy button
  autoBuy = false, -- buy the missing materials on opening the vendor
  shopStyle = "game", -- its window: "game" (like the game's) or "glass" (dark)
  lowTime = 5, -- minutes left when the time turns orange (0: never)
  autoReplace = true, -- yes to "Replace?" after Venom's own clicks
  effect = "drip", -- the animation: drip, shine, cloud, burst, boil or random
  font = "default", -- the font of the time and charges ("default": the game's)
  textSize = 100, -- in percent of the game's size
  outline = "default", -- "default", "none", "OUTLINE" or "THICKOUTLINE"
}
local function Option(key)
  local value = VenomDB and VenomDB[key]
  if value == nil then return DEFAULTS[key] end
  return value
end
local MAIN, OFF = 16, 17

-- The game's poisons (all ranks); others are found by their name
local POISONS = {
  6947, 6949, 6950, 8926, 8927, 8928, -- Instant
  2892, 2893, 8984, 8985, 20844, -- Deadly
  3775, 3776, -- Crippling
  5237, 6951, 9186, -- Mind-numbing
  10918, 10920, 10921, 10922, -- Wound
}
local IS_POISON = {}
for _, id in ipairs(POISONS) do IS_POISON[id] = true end

-- Each kind by a word of its name, and its color
local KINDS = {
  { word = "instant", color = { 0.5, 1, 0.3 }, note = "Fast-acting. Ask no questions." },
  { word = "deadly", color = { 0.7, 0.4, 1 }, note = "Two drops in the soup. Then wait." },
  { word = "crippling", color = { 0.35, 0.75, 1 }, note = "They can walk it off. Slowly." },
  { word = "mind", color = { 1, 0.5, 0.85 }, note = "Makes them forget their spells. And your face." },
  { word = "wound", color = { 1, 0.3, 0.25 }, note = "Healers hate this one." },
}
local DEFAULT_COLOR = KINDS[1].color
-- (the kind tried first when nothing was picked yet)
local FIRST_KIND = { [MAIN] = "instant", [OFF] = "deadly" }


local function Readable(value)
  return value ~= nil and not (issecretvalue and issecretvalue(value))
end

local function ItemName(id)
  return id and C_Item.GetItemNameByID(id)
end

local function Kind(id)
  local name = ItemName(id)
  if not name then return end
  name = name:lower()
  for _, kind in ipairs(KINDS) do
    if name:find(kind.word, 1, true) then return kind end
  end
end

local function ColorOf(id)
  local kind = Kind(id)
  return kind and kind.color or DEFAULT_COLOR
end

local function IsPoison(id)
  if IS_POISON[id] then return true end
  local name = ItemName(id)
  local classID = select(6, C_Item.GetItemInfoInstant(id))
  return name ~= nil and classID == 0 and name:find("Poison", 1, true) ~= nil
end

---
-- The poisons in the bags
local inBags, order = {}, {} -- itemID -> count; itemIDs by name

local function ScanBags()
  wipe(inBags)
  wipe(order)
  for bag = 0, _G.NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local id = C_Container.GetContainerItemID(bag, slot)
      if id and not inBags[id] and IsPoison(id) then
        inBags[id] = C_Item.GetItemCount(id)
        order[#order + 1] = id
      end
    end
  end
  -- (by name: the ranks of a kind come together, the best last)
  table.sort(order, function (a, b) return (ItemName(a) or "") < (ItemName(b) or "") end)
end

---
-- What's on a weapon: has a poison, seconds left, charges
-- (nil: the game doesn't say right now)
local function Enchant(slot)
  if _G.GetWeaponEnchantInfo then
    local hasMain, mainMs, mainCharges, _, hasOff, offMs, offCharges = _G.GetWeaponEnchantInfo()
    local has, ms, charges = hasMain, mainMs, mainCharges
    if slot == OFF then has, ms, charges = hasOff, offMs, offCharges end
    if not Readable(has) then return end
    return has and true or false, Readable(ms) and ms and ms / 1000, Readable(charges) and charges
  end
  if C_Item.GetWeaponEnchantInfo and Enum.WeaponSlot then
    local list = C_Item.GetWeaponEnchantInfo(slot == MAIN and Enum.WeaponSlot.MainHand or Enum.WeaponSlot.OffHand)
    if type(list) ~= "table" then return end
    local permanent = Enum.ItemEnchantType and Enum.ItemEnchantType.Permanent
    for _, e in ipairs(list) do
      if Readable(e.hasEnchant) and e.hasEnchant and Readable(e.enchantType) and e.enchantType ~= permanent then
        return true, Readable(e.timeLeft) and e.timeLeft and e.timeLeft / 1000, Readable(e.charges) and e.charges
      end
    end
    return false
  end
end

-- Which poison is on a weapon, read from its tooltip: "Instant Poison VI (30 min)"
local function PoisonOn(slot)
  if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then return end
  local data = C_TooltipInfo.GetInventoryItem("player", slot)
  if not (data and data.lines) then return end
  for _, line in ipairs(data.lines) do
    local text = line.leftText
    if Readable(text) and type(text) == "string" and text:find("(", 1, true) then
      local function Match(id)
        local name = ItemName(id)
        return name and (text == name or text:sub(1, #name + 2) == name.." (")
      end
      for _, id in ipairs(order) do
        if Match(id) then return id end
      end
      for _, id in ipairs(POISONS) do
        if Match(id) then return id end
      end
    end
  end
end

local function HasWeapon(slot)
  local id = GetInventoryItemID("player", slot)
  if not id then return false end
  if slot == MAIN then return true end
  return select(6, C_Item.GetItemInfoInstant(id)) == 2 -- a weapon, not something held in the off hand
end

local function TimeText(seconds)
  if seconds >= 60 then return math.floor(seconds / 60).."m" end
  return math.floor(seconds).."s"
end

---
-- Frames
local holder = CreateFrame("Frame", "VenomFrame", UIParent)
holder:SetSize(SIZE * 2 + GAP, SIZE)
holder:SetMovable(true)
holder:SetClampedToScreen(true)
holder:SetPoint("CENTER", 0, -180)

local buttons = {}
local pending -- secure changes left for the end of the fight

-- Putting a poison on while one is there asks "Replace?": Venom's own
-- clicks say yes
local clicked = 0
local function Clicked() clicked = GetTime() end

-- The animation as a poison lands: the poison runs down over the icon in
-- drips, bubbles rise in it and pop, and thick drops swell under the
-- button, fall and land in a ripple. Each kind of poison does it its own
-- way (STYLES). One driver moves everything while there's something to move.
local ASSETS = "Interface\\AddOns\\Venom\\Assets\\"
local particles, spare = {}, {}
local coating = {} -- buttons being coated
local driver = CreateFrame("Frame")
driver:Hide()

local S = SIZE / 40 -- (sizes below are for a 40 wide button)
local GRAVITY = 240 * S
local GLOW = 0.9

-- coat, hold, fade: the poison running down, staying, fading (seconds)
-- drops: how many; width: how thick; hang: seconds hanging; neck: how far
-- it stretches; gravity: how fast it falls; bubbles: how many; splash: little
-- drops as it lands; pool: the ripple's size. Extras: smoke, spiral, shake,
-- strand (long thin drips)
local STYLES = {
  default = { coat = 0.6, hold = 0.2, fade = 0.9, drops = 3, width = 1, hang = 0.6, neck = 1, gravity = 1,
    bubbles = 6, splash = 2, pool = 1 },
  -- (quick: down at once, falls fast, splashes a lot)
  instant = { coat = 0.3, hold = 0.1, fade = 0.7, drops = 3, width = 0.9, hang = 0.3, neck = 0.8, gravity = 1.7,
    bubbles = 4, splash = 4, pool = 0.9 },
  -- (thick and slow, a smoke rising from it)
  deadly = { coat = 0.85, hold = 0.3, fade = 1.0, drops = 3, width = 1.25, hang = 0.9, neck = 1.3, gravity = 0.75,
    bubbles = 5, splash = 1, pool = 1.2, smoke = 6 },
  -- (heavy: two big drops, very slow, a wide pool)
  crippling = { coat = 0.95, hold = 0.4, fade = 1.0, drops = 2, width = 1.5, hang = 1.1, neck = 0.9, gravity = 0.6,
    bubbles = 3, splash = 1, pool = 1.9 },
  -- (dizzy: bubbles going round, the icon shaking)
  mind = { coat = 0.6, hold = 0.25, fade = 0.9, drops = 3, width = 1, hang = 0.6, neck = 1, gravity = 1,
    bubbles = 10, splash = 2, pool = 1, spiral = true, shake = true },
  -- (blood: long thin strands)
  wound = { coat = 0.75, hold = 0.2, fade = 0.9, drops = 4, width = 0.7, hang = 0.8, neck = 2.4, gravity = 0.9,
    bubbles = 2, splash = 2, pool = 0.8, strand = true },
}

local function StyleOf(id)
  local kind = Kind(id)
  return kind and STYLES[kind.word] or STYLES.default
end

local function Lighter(c, k)
  return c[1] + (1 - c[1]) * k, c[2] + (1 - c[2]) * k, c[3] + (1 - c[3]) * k
end

-- (the kinds that add light instead of covering)
local GLOWING = { smoke = true, star = true, ring = true, pop = true, flash = true }

local function Particle(layer, kind, texture)
  local p = table.remove(spare)
  if not p then p = { texture = layer:CreateTexture(nil, "OVERLAY") } end
  p.texture:SetParent(layer)
  p.texture:SetDrawLayer("OVERLAY", kind == "drop" and 3 or 2)
  p.texture:SetTexture(ASSETS..texture)
  p.texture:SetBlendMode(GLOWING[kind] and "ADD" or "BLEND")
  p.texture:SetRotation(0)
  -- (a particle can be drawn on one frame and placed by another)
  for key in pairs(p) do
    if key ~= "texture" then p[key] = nil end
  end
  p.layer, p.kind, p.age = layer, kind, 0
  particles[#particles + 1] = p
  return p
end

local function Place(p, x, y, w, h, alpha, r, g, b, point)
  local texture = p.texture
  texture:SetVertexColor(r, g, b)
  texture:ClearAllPoints()
  texture:SetPoint(point or "CENTER", p.anchor or p.layer, "CENTER", x, y)
  texture:SetSize(math.max(0.5, w), math.max(0.5, h))
  texture:SetAlpha(math.max(0, math.min(1, alpha)))
  texture:Show()
end

local function Land(p)
  local layer, c, style = p.layer, p.color, p.style
  local ripple = Particle(layer, "ripple", "ripple")
  ripple.x, ripple.y, ripple.w, ripple.color = p.x, p.floor, p.w * style.pool, c
  ripple.life = 0.5 + 0.25 * style.pool
  for i = 1, style.splash do
    local side = (i % 2 == 0) and 1 or -1
    local s = Particle(layer, "spark", "drop")
    s.x, s.y = p.x + side * p.w * 0.2, p.floor + 2 * S
    s.vx = side * (18 + math.random() * 18 + (i > 2 and 15 or 0)) * S
    s.vy = (55 + math.random() * 40) * S
    s.w, s.life, s.color = p.w * 0.3, 0.45, c
  end
end

-- One step of a particle; returns true when it's gone
local function Step(p, elapsed)
  p.age = p.age + elapsed
  local t = p.age
  if t < 0 then
    p.texture:Hide()
    return false
  end
  local c = p.color
  if p.kind == "drop" then
    local style = p.style
    if t < p.hang then
      -- (hanging from the button's edge: it swells, and its neck stretches)
      local k = t / p.hang
      local ease = 1 - (1 - k) * (1 - k)
      local w = p.w * (0.35 + 0.65 * ease)
      local h = w * (1.1 + 1.1 * style.neck * k * k)
      Place(p, p.x, -SIZE / 2 + 2 * S, w, h, 0.6 + 0.4 * ease, c[1], c[2], c[3], "TOP")
      p.y = -SIZE / 2 + 2 * S - h * 0.75
      return false
    end
    -- (it lets go and falls, a little longer the faster it goes; from the
    -- button's edge if a slow frame skipped its hanging)
    p.y = p.y or -SIZE / 2 + 2 * S - p.w * 0.75
    p.vy = (p.vy or 0) - GRAVITY * style.gravity * elapsed
    p.y = p.y + p.vy * elapsed
    if p.y <= p.floor then
      Land(p)
      return true
    end
    local long = style.strand and 2.4 or 1.4
    local h = p.w * (long + math.min(0.5, -p.vy / (400 * S)))
    Place(p, p.x, p.y, p.w, h, 1, c[1], c[2], c[3])
    return false
  elseif p.kind == "bubble" then
    local k = t / p.life
    if k >= 1 then
      if p.popRing then
        local ring = Particle(p.layer, "pop", "ring")
        ring.x, ring.y, ring.w, ring.life, ring.color = p.lastX or p.x, p.y, p.w, 0.22, c
      end
      return true
    end
    p.y = p.y + p.vy * elapsed
    local x
    if p.spiral then
      -- (round and round as it rises)
      x = p.x + math.cos(t * 7 + p.phase) * SIZE * 0.22 * (1 - k * 0.5)
    else
      x = p.x + math.sin(t * 11 + p.phase) * 1.4 * S
    end
    local w, alpha = p.w * math.min(1, t / 0.12), 0.95
    if k > 0.82 then
      -- (it pops: bigger and gone)
      local pop = (k - 0.82) / 0.18
      w, alpha = p.w * (1 + pop * 0.7), 0.95 * (1 - pop)
    end
    local r, g, b = Lighter(c, 0.45)
    p.lastX = x
    Place(p, x, p.y, w, w, alpha, r, g, b)
    return false
  elseif p.kind == "smoke" then
    local k = t / p.life
    if k >= 1 then return true end
    p.y = p.y + p.vy * elapsed
    local x = p.x + math.sin(t * 3 + p.phase) * 4 * S
    local w = p.w * (0.6 + 1.2 * k)
    local alpha = (k < 0.2 and k / 0.2 or 1 - (k - 0.2) / 0.8) * 0.55
    Place(p, x, p.y, w, w, alpha, c[1], c[2], c[3])
    return false
  elseif p.kind == "spark" then
    local k = t / p.life
    if k >= 1 then return true end
    p.vy = p.vy - GRAVITY * 1.5 * elapsed
    p.x, p.y = p.x + p.vx * elapsed, p.y + p.vy * elapsed
    Place(p, p.x, p.y, p.w, p.w * 1.6, 1 - k * k, c[1], c[2], c[3])
    return false
  elseif p.kind == "star" then
    -- (a sparkle: grows, turns and shrinks away)
    local k = t / p.life
    if k >= 1 then return true end
    local size = p.w * math.sin(k * math.pi)
    local r, g, b = Lighter(c, 0.6)
    Place(p, p.x, p.y, size, size, 1, r, g, b)
    p.texture:SetRotation(t * p.spin)
    return false
  elseif p.kind == "puff" then
    -- (smoke going out and up, slower and slower, bigger and fainter)
    local k = t / p.life
    if k >= 1 then return true end
    local out = 1 - (1 - math.min(1, k * 1.4)) ^ 2
    local x = p.x + p.dx * p.speed * out * 0.9
    local y = p.y + p.dy * p.speed * out * 0.9 + 20 * S * k
    local size = p.w * (0.6 + 0.9 * out)
    local alpha = (k < 0.2 and k / 0.2 or 1 - (k - 0.2) / 0.8) * 0.8
    local r, g, b = c[1], c[2], c[3]
    if p.dark then r, g, b = r * 0.6, g * 0.6, b * 0.6 end
    Place(p, x, y, size, size, alpha, r, g, b)
    p.texture:SetRotation(p.rot + p.spin * t)
    return false
  elseif p.kind == "shard" then
    -- (a drop flying off, its round end first, falling as it goes)
    local k = t / p.life
    if k >= 1 then return true end
    p.vy = p.vy - GRAVITY * 1.4 * elapsed
    p.vx = p.vx * (1 - 1.2 * elapsed)
    p.x, p.y = p.x + p.vx * elapsed, p.y + p.vy * elapsed
    local speed = math.sqrt(p.vx * p.vx + p.vy * p.vy)
    local long = p.w * (1.3 + math.min(1.2, speed / (120 * S)))
    Place(p, p.x, p.y, p.w, long, 1 - k * k, c[1], c[2], c[3])
    p.texture:SetRotation(math.atan2(p.vy, p.vx) + math.pi / 2)
    return false
  elseif p.kind == "flash" then
    -- (a quick bright light, big and gone)
    local k = t / p.life
    if k >= 1 then return true end
    local size = SIZE * (1 + 1.6 * k)
    local r, g, b = Lighter(c, 0.6)
    Place(p, p.x, p.y, size, size, 1 - k * k, r, g, b)
    return false
  elseif p.kind == "ring" then
    local k = t / p.life
    if k >= 1 then return true end
    local grow = 1 - (1 - k) * (1 - k)
    local size = SIZE * (0.6 + 1.7 * grow)
    local r, g, b = Lighter(c, 0.3)
    Place(p, p.x, p.y, size, size, 1 - k, r, g, b)
    return false
  elseif p.kind == "pop" then
    local k = t / p.life
    if k >= 1 then return true end
    local size = p.w * (1 + 1.4 * k)
    local r, g, b = Lighter(c, 0.5)
    Place(p, p.x, p.y, size, size, 0.9 * (1 - k), r, g, b)
    return false
  elseif p.kind == "ripple" then
    local k = t / p.life
    if k >= 1 then return true end
    local grow = 1 - (1 - k) * (1 - k)
    local r, g, b = Lighter(c, 0.2)
    Place(p, p.x, p.y, p.w * (1 + 3 * grow), p.w * (0.5 + 1.4 * grow) * 0.5, 0.9 * (1 - k), r, g, b)
    return false
  end
  return true
end

local function PlaceIcon(button, dx, dy)
  button.icon:ClearAllPoints()
  button.icon:SetPoint("TOPLEFT", dx, dy)
  button.icon:SetPoint("BOTTOMRIGHT", dx, dy)
end

-- The icon taking the poison's color (amount 0 to 1)
local function Stain(button, amount, c)
  local r, g, b = Lighter(c, 0.35)
  button.icon:SetVertexColor(1 + (r - 1) * amount, 1 + (g - 1) * amount, 1 + (b - 1) * amount)
end

-- A soft light behind the button, rising fast and opening out
local function Light(button, t, c, duration, from, to, strength)
  local k = math.min(1, t / duration)
  local alpha = t < 0.15 and t / 0.15 or 1 - (t - 0.15) / (duration - 0.15)
  if k >= 1 then alpha = 0 end
  local size = SIZE * (from + (to - from) * (1 - (1 - k) * (1 - k)))
  button.light:SetVertexColor(c[1], c[2], c[3])
  button.light:SetSize(size, size)
  button.light:SetAlpha(math.max(0, strength * alpha))
  button.light:Show()
end

-- In and out: 0 to 1 over `rise`, 1 until `hold`, back to 0 over `fall`
local function InOut(t, rise, hold, fall)
  if t < rise then return t / rise end
  if t < hold then return 1 end
  return math.max(0, 1 - (t - hold) / fall)
end

local function Ease(k)
  k = math.max(0, math.min(1, k))
  return k * k * (3 - 2 * k)
end

---
-- The animations to choose from. Each: start(button, color, style) puts its
-- particles out and returns how long it lasts; update(button, t, color)
-- moves what belongs to the button itself.
local EFFECTS = {}

-- Drip: the poison runs down the icon, bubbles, and drops fall (each poison
-- its own way)
EFFECTS.drip = {
  start = function (button, color, style)
    local COAT = style.coat
    for i = 1, style.bubbles do
      local p = Particle(button.inside, "bubble", "bubble")
      p.age = -COAT * 0.6 - (i - 1) * (0.5 / style.bubbles) - math.random() * 0.06
      p.x = style.spiral and 0 or (math.random() - 0.5) * SIZE * 0.7
      p.y = -SIZE / 2 + (3 + math.random() * 8) * S
      p.vy = (style.spiral and 22 or 28 + math.random() * 22) * S
      p.w = (5 + math.random() * 4) * S
      p.life = (style.spiral and 1.1 or 0.5) + math.random() * 0.3
      p.phase = style.spiral and (i * 2.4) or math.random() * 6
      p.spiral = style.spiral
      p.color = color
    end
    for i = 1, style.smoke or 0 do
      local p = Particle(button.drops, "smoke", "glow")
      p.age = -COAT * 0.5 - (i - 1) * 0.12 - math.random() * 0.05
      p.x = (math.random() - 0.5) * SIZE * 0.6
      p.y = SIZE * 0.3
      p.vy = (18 + math.random() * 12) * S
      p.w = (16 + math.random() * 8) * S
      p.life = 1 + math.random() * 0.4
      p.phase = math.random() * 6
      p.color = color
    end
    for i = 1, style.drops do
      local p = Particle(button.drops, "drop", "drop")
      local at = style.drops == 1 and 0 or -0.3 + 0.6 * (i - 1) / (style.drops - 1)
      p.age = -COAT * 0.9 - (i - 1) * 0.2 - math.random() * 0.12
      p.x = (at + (math.random() - 0.5) * 0.08) * SIZE
      p.w = (9 + math.random() * 3) * S * style.width
      p.hang = style.hang * (0.85 + math.random() * 0.3)
      p.vy = 0
      p.floor = -SIZE / 2 - (28 + math.random() * 8) * S
      p.color, p.style = color, style
    end
    return style.coat + style.hold + style.fade
  end,
  update = function (button, t, c, style)
    local COAT, HOLD, FADE = style.coat, style.hold, style.fade
    local down = math.min(1, t / COAT)
    down = 1 - (1 - down) * (1 - down) * (1 - down)
    local fade = 1
    if t > COAT + HOLD then fade = 1 - (t - COAT - HOLD) / FADE end
    -- (a tall sheet with drips at its lower edge, slid down inside the button)
    local height = SIZE * 2
    button.coat:ClearAllPoints()
    button.coat:SetPoint("TOPLEFT", button.clip, "TOPLEFT", 0, height * (1 - down))
    button.coat:SetPoint("TOPRIGHT", button.clip, "TOPRIGHT", 0, height * (1 - down))
    button.coat:SetHeight(height)
    button.coat:SetVertexColor(c[1], c[2], c[3])
    button.coat:SetAlpha(0.8 * fade)
    button.coat:Show()
    Stain(button, math.min(1, down * 1.2) * fade * 0.55, c)
    -- (dizzy: the icon trembles while the poison is on it, less and less)
    if style.shake then
      local shake = math.max(0, 1 - t / (COAT + HOLD + FADE * 0.5)) * 1.5 * S
      PlaceIcon(button, math.sin(t * 47) * shake, math.cos(t * 39) * shake)
    end
    Light(button, t, c, GLOW, 1.25, 1.7, 0.6)
  end,
}

-- Blade: a streak of light crosses the icon corner to corner, as if the
-- blade were wiped through the poison, and leaves sparkles behind
local SWEEP = 0.5
EFFECTS.shine = {
  start = function (button, color)
    for i = 1, 11 do
      local along = (i - 0.5) / 11 + (math.random() - 0.5) * 0.06
      local across = (math.random() - 0.5) * 0.6
      local p = Particle(button.drops, "star", "star")
      -- (from the top left corner to the bottom right one, as the light passes)
      local d = (-1 + 2 * along) * SIZE * 0.45
      p.x = d + across * SIZE * 0.4
      p.y = -d + across * SIZE * 0.4
      p.age = -SWEEP * along - 0.03 - math.random() * 0.08
      p.w = (14 + math.random() * 12) * S
      p.life = 0.5 + math.random() * 0.25
      p.spin = (math.random() < 0.5 and -1 or 1) * (1.5 + math.random() * 2)
      p.color = color
    end
    -- (a big glint where the light leaves the blade)
    local glint = Particle(button.drops, "star", "star")
    glint.x, glint.y = SIZE * 0.42, -SIZE * 0.42
    glint.age, glint.w, glint.life, glint.spin, glint.color = -SWEEP * 0.95, SIZE * 1.3, 0.6, 2.5, color
    return 1.6
  end,
  update = function (button, t, c)
    local r, g, b = Lighter(c, 0.5)
    -- (the wide light across, then a thin one back the other way)
    local k = math.min(1, t / SWEEP)
    local e = Ease(k)
    local off = (-1 + 2 * e) * SIZE * 0.95
    local wide, core = button.streaks[1], button.streaks[2]
    wide:ClearAllPoints()
    wide:SetPoint("CENTER", button.clip, "CENTER", off, -off)
    wide:SetRotation(math.pi / 4)
    wide:SetSize(SIZE * 2.2, SIZE * 1.1)
    wide:SetVertexColor(r, g, b)
    wide:SetAlpha(k < 1 and 1 or 0)
    wide:Show()
    local back = math.min(1, math.max(0, (t - SWEEP * 0.7) / (SWEEP * 0.8)))
    local backOff = (1 - 2 * Ease(back)) * SIZE * 0.95
    core:ClearAllPoints()
    core:SetPoint("CENTER", button.clip, "CENTER", -backOff, -backOff)
    core:SetRotation(-math.pi / 4)
    core:SetSize(SIZE * 2, SIZE * 0.35)
    core:SetVertexColor(1, 1, 1)
    core:SetAlpha((back > 0 and back < 1) and 0.9 or 0)
    core:Show()
    -- (the icon stained where the light has been, then clean again)
    Stain(button, math.min(1, e * 1.4) * InOut(t, 0.01, 0.75, 0.85) * 0.75, c)
    Light(button, t, c, 1.1, 1.2, 1.9, 0.8)
  end,
}

-- Toxic cloud: puffs of smoke billow out around the button, turning slowly,
-- and drift up
EFFECTS.cloud = {
  start = function (button, color)
    for i = 1, 16 do
      local back = i % 2 == 0
      -- (half of them behind the button)
      local p = Particle(back and holder or button.drops, "puff", "smoke")
      p.anchor = button
      local angle = (i / 16) * math.pi * 2 + math.random() * 0.4
      p.dx, p.dy = math.cos(angle), math.sin(angle)
      p.x, p.y = p.dx * SIZE * 0.1, p.dy * SIZE * 0.1
      p.speed = (20 + math.random() * 16) * S
      p.age = -math.random() * 0.3
      p.w = SIZE * (0.75 + math.random() * 0.45)
      p.life = 1.2 + math.random() * 0.4
      p.rot, p.spin = math.random() * 6, (math.random() - 0.5) * 1.6
      p.dark = not back and math.random() < 0.5
      p.color = color
    end
    return 1.6
  end,
  update = function (button, t, c)
    Stain(button, InOut(t, 0.2, 0.7, 0.8) * 0.55, c)
    Light(button, t, c, 1.2, 1.1, 1.8, 0.45)
  end,
}

-- Splash: a ring bursts out of the icon and drops fly off every way
EFFECTS.burst = {
  start = function (button, color)
    -- (a flash in the middle, two rings out)
    local flash = Particle(button.drops, "flash", "glow")
    flash.x, flash.y, flash.life, flash.color = 0, 0, 0.35, color
    local ring = Particle(button.drops, "ring", "ring")
    ring.x, ring.y, ring.life, ring.color = 0, 0, 0.5, color
    local second = Particle(button.drops, "ring", "ring")
    second.x, second.y, second.life, second.color, second.age = 0, 0, 0.6, color, -0.12
    -- (drops flying off every way: big ones, then a second burst of small ones)
    for i = 1, 22 do
      local small = i > 14
      local p = Particle(button.drops, "shard", "drop")
      local count = small and 8 or 14
      local angle = ((small and i - 14 or i) / count) * math.pi * 2 + (math.random() - 0.5) * 0.4
      local speed = (small and 90 or 140) * S + math.random() * 80 * S
      p.x, p.y = math.cos(angle) * SIZE * 0.25, math.sin(angle) * SIZE * 0.25
      p.vx, p.vy = math.cos(angle) * speed, math.sin(angle) * speed + 40 * S
      p.w = (small and 4 or 6.5) * S + math.random() * 3 * S
      p.life = 0.6 + math.random() * 0.3
      p.age = small and -0.1 - math.random() * 0.05 or -math.random() * 0.03
      p.color = color
    end
    return 1.1
  end,
  update = function (button, t, c)
    -- (the icon is hit: it shrinks and springs back)
    local punch = t < 0.3 and math.sin(t / 0.3 * math.pi) * (1 - t / 0.3 * 0.5) or 0
    local inset = punch * 3.5 * S
    button.icon:ClearAllPoints()
    button.icon:SetPoint("TOPLEFT", inset, -inset)
    button.icon:SetPoint("BOTTOMRIGHT", -inset, inset)
    Stain(button, InOut(t, 0.05, 0.3, 0.8) * 0.8, c)
    Light(button, t, c, 0.7, 1.0, 2.3, 1)
  end,
}

-- Boiling: the poison boils on the icon, bubbles rising past its top and
-- popping in little rings
EFFECTS.boil = {
  start = function (button, color)
    for i = 1, 20 do
      local p = Particle(button.drops, "bubble", "bubble")
      p.age = -(i - 1) * 0.05 - math.random() * 0.05
      p.x = (math.random() - 0.5) * SIZE * 0.75
      p.y = -SIZE * (0.2 + math.random() * 0.25)
      p.vy = (40 + math.random() * 30) * S
      p.w = (7 + math.random() * 6) * S
      p.life = 0.7 + math.random() * 0.35
      p.phase = math.random() * 6
      p.popRing = true
      p.color = color
    end
    return 1.6
  end,
  update = function (button, t, c)
    -- (the stain throbs as it boils)
    Stain(button, InOut(t, 0.15, 0.9, 0.6) * (0.7 + 0.2 * math.sin(t * 18)), c)
    Light(button, t, c, 1.3, 1.15, 1.6, 0.5)
  end,
}

local CHOICES = { "drip", "shine", "cloud", "burst", "boil" }

-- Back to how it was after an animation
local function Clean(button)
  button.coat:Hide()
  button.light:Hide()
  for _, streak in ipairs(button.streaks) do streak:Hide() end
  button.icon:SetVertexColor(1, 1, 1)
  PlaceIcon(button, 0, 0)
end

driver:SetScript("OnUpdate", function (_, elapsed)
  local now = GetTime()
  for i = #particles, 1, -1 do
    local p = particles[i]
    if Step(p, elapsed) then
      p.texture:Hide()
      table.remove(particles, i)
      table.insert(spare, p)
    end
  end
  for button in pairs(coating) do
    local t = now - button.fxStart
    if t >= button.fxTime then
      Clean(button)
      coating[button] = nil
    else
      button.fx.update(button, t, button.fxColor, button.fxStyle)
    end
  end
  if #particles == 0 and not next(coating) then driver:Hide() end
end)

-- The poison (item `id`) lands on a weapon: the animation picked in the
-- options, in its color. `kind`: a poison's word, to show its own way
-- without the item; `effect`: an animation to show instead of the one picked
local function Drip(button, id, kind, effect)
  local style = kind and STYLES[kind] or StyleOf(id)
  local color = DEFAULT_COLOR
  for _, k in ipairs(KINDS) do
    if k.word == kind then color = k.color end
  end
  if not kind then color = ColorOf(id) end
  effect = effect or Option("effect")
  if effect == "random" or not EFFECTS[effect] then effect = CHOICES[math.random(#CHOICES)] end
  if coating[button] then Clean(button) end
  button.fx = EFFECTS[effect]
  button.fxStart, button.fxColor, button.fxStyle = GetTime(), color, style
  button.fxTime = button.fx.start(button, color, style)
  coating[button] = true
  driver:Show()
end
Venom.Drip = Drip

local function SetAction(button)
  if InCombatLockdown() then
    pending = true
    return
  end
  local id = button.choice
  button:SetAttribute("type1", "macro")
  button:SetAttribute("macrotext1", id and ("/use item:"..id.."\n/use "..button.slot) or nil)
  -- (shift: moving it, nothing used)
  button:SetAttribute("shift-type1", "venommove")
end

---
-- Which poison the left click puts on: the one picked, the one on the
-- weapon, or the best rank of its kind in the bags
local function Pick(button)
  local slot = button.slot
  local picked = VenomDB.choice[slot]
  if picked and inBags[picked] then return picked end
  if button.on and inBags[button.on] then return button.on end
  local kind = Kind(picked or button.on)
  local best
  for _, id in ipairs(order) do
    local idKind = Kind(id)
    if (kind and idKind == kind) or (not kind and idKind and idKind.word == FIRST_KIND[slot]) then best = id end
  end
  if not best and not kind then best = order[1] end
  return best or picked or button.on
end

local menuOwner -- the button whose list of poisons is open

-- "Only when needed": with no poison, with low time, while the mouse is on
-- it, its list is open or a poison has just landed (for the animation)
local function Needed(button, now)
  if Option("visibility") ~= "needed" then return true end
  if not button.has or button.hover or menuOwner == button then return true end
  if button.showUntil and now < button.showUntil then return true end
  local left = button.endTime and button.endTime - now
  return left ~= nil and left < Option("lowTime") * 60
end

local function UpdateLook(button)
  local id = button.choice
  local icon = id and C_Item.GetItemIconByID(id) or GetInventoryItemTexture("player", button.slot)
  button.icon:SetTexture(icon or 134400)
  -- (grey: none left to put on; not while the weapon still has its poison,
  -- the orange 0 says it then)
  button.icon:SetDesaturated(not (id and inBags[id]) and not button.has)
  local now = GetTime()
  local count = id and inBags[id] or 0
  -- (only when it's low, if a low count is set)
  local low = Option("lowCount")
  if Option("showCount") and id and (low == 0 or count <= low) then
    button.count:SetText(count)
    if Option("lowCount") > 0 and count <= Option("lowCount") then button.count:SetTextColor(1, 0.55, 0.1) else button.count:SetTextColor(1, 1, 1) end
  else
    button.count:SetText("")
  end
  -- (alpha, not hiding: it can change in combat)
  button:SetAlpha(Needed(button, now) and 1 or 0)
  if button.has then
    local left = button.endTime and button.endTime - now
    if left and left > 0 then
      button.time:SetText(Option("showTime") and TimeText(left) or "")
      if left < Option("lowTime") * 60 then button.time:SetTextColor(1, 0.55, 0.1) else button.time:SetTextColor(1, 1, 1) end
    else
      button.time:SetText("")
    end
    button.charges:SetText(Option("showCharges") and button.chargesLeft and button.chargesLeft > 0
      and button.chargesLeft or "")
    if button.pulse:IsPlaying() then
      button.pulse:Stop()
      button.glow:Hide()
    end
  else
    button.time:SetText("")
    button.charges:SetText("")
    -- (not for an off hand with no weapon: its button isn't shown)
    if not (Option("warn") and HasWeapon(button.slot)) then
      button.pulse:Stop()
      button.glow:Hide()
    elseif not button.pulse:IsPlaying() then
      button.glow:Show()
      button.pulse:Play()
    end
  end
end

-- Reads a weapon again; `quiet`: no drops (the first look, or a weapon changed)
local function Refresh(button, quiet)
  local has, left, charges = Enchant(button.slot)
  if has == nil then return end
  local now = GetTime()
  local endTime = has and left and now + left or nil
  local fresh = has and (not button.has or (endTime and button.endTime and endTime > button.endTime + 5))
  -- (read again when it changed, or now and then while it isn't known)
  if has ~= button.has or fresh or (has and not button.on and now - (button.lookedAt or 0) > 30) then
    button.on = has and PoisonOn(button.slot) or nil
    button.lookedAt = now
  end
  button.has, button.endTime, button.chargesLeft = has, endTime, charges
  if fresh and not quiet and button.seen then
    button.showUntil = now + 3
    if button.on then VenomDB.choice[button.slot] = button.on end
    if Option("animation") then Drip(button, button.on or button.choice) end
  end
  button.seen = true
  local choice = Pick(button)
  if choice ~= button.choice then
    button.choice = choice
    SetAction(button)
  end
  UpdateLook(button)
end

local sneak -- the Stealth button (made further down)
local function Layout()
  if InCombatLockdown() then
    pending = true
    return
  end
  local shown = {}
  for _, button in ipairs(buttons) do
    if HasWeapon(button.slot) then
      button:Show()
      shown[#shown + 1] = button
    else
      button:Hide()
    end
  end
  if sneak then
    if not (Option("stealthButton") and sneak.known) then
      sneak:Hide()
    else
      -- (on the unit frame, or else with the poisons)
      local ok, docked = pcall(sneak.Dock, sneak)
      if not (ok and docked) then
        sneak:Show()
        shown[#shown + 1] = sneak
      end
    end
  end
  local n = #shown
  local vertical = Option("layout") == "above"
  -- (one above the other: room for the time under each)
  local step = vertical and SIZE + GAP + math.floor(12 * Option("textSize") / 100 * Option("timeSize") / 100) or SIZE + GAP
  for i, button in ipairs(shown) do
    button:ClearAllPoints()
    if vertical then
      button:SetPoint("TOP", holder, "TOP", 0, -(i - 1) * step)
    else
      button:SetPoint("LEFT", holder, "LEFT", (i - 1) * step, 0)
    end
  end
  local long = math.max(1, n * step - (step - SIZE))
  if vertical then holder:SetSize(SIZE, long) else holder:SetSize(long, SIZE) end
  holder:SetScale(Option("size") / 100)
  holder:SetAlpha(Option("opacity") / 100)
end

---
-- The list of poisons a right click opens, above the button
local menu = CreateFrame("Frame", nil, UIParent)
menu:SetFrameStrata("DIALOG")
menu:Hide()
local menuButtons = {}

local function HideMenu()
  if not InCombatLockdown() then menu:Hide() end
end
menu:SetScript("OnHide", function (self)
  local owner = menuOwner
  menuOwner = nil
  if owner then UpdateLook(owner) end
end)

-- The poison sets' buttons, over the list: a click loads that set
local setButtons = {}
local function SetButton(i)
  if setButtons[i] then return setButtons[i] end
  local set = CreateFrame("Button", nil, menu)
  set:SetSize(MENU_SIZE, 18)
  set.back = set:CreateTexture(nil, "BACKGROUND")
  set.back:SetAllPoints()
  set.back:SetColorTexture(0, 0, 0, 0.75)
  local highlight = set:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetAllPoints()
  highlight:SetColorTexture(1, 1, 1, 0.2)
  set.text = set:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  set.text:SetPoint("CENTER")
  set:SetScript("OnEnter", function (self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Venom.SetName(i), 1, 1, 1)
    GameTooltip:AddLine(Venom.SetText(i), 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Click: load this set", 0.5, 1, 0.5)
    GameTooltip:Show()
  end)
  set:SetScript("OnLeave", function () GameTooltip:Hide() end)
  set:SetScript("OnClick", function ()
    Venom.LoadSet(i)
    HideMenu()
  end)
  setButtons[i] = set
  return set
end

local function MenuButton(i)
  local item = menuButtons[i]
  if item then return item end
  item = CreateFrame("Button", nil, menu, "SecureActionButtonTemplate")
  item:SetSize(MENU_SIZE, MENU_SIZE)
  item:RegisterForClicks("AnyUp", "AnyDown")
  item.border = item:CreateTexture(nil, "BACKGROUND")
  item.border:SetPoint("TOPLEFT", -1, 1)
  item.border:SetPoint("BOTTOMRIGHT", 1, -1)
  item.border:SetColorTexture(0, 0, 0, 0.85)
  item.icon = item:CreateTexture(nil, "ARTWORK")
  item.icon:SetAllPoints()
  item.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local highlight = item:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetAllPoints()
  highlight:SetColorTexture(1, 1, 1, 0.2)
  item.count = item:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  item.count:SetPoint("BOTTOMRIGHT", -1, 1)
  item:SetScript("OnEnter", function (self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(self.id)
    GameTooltip:Show()
  end)
  item:SetScript("OnLeave", function () GameTooltip:Hide() end)
  item:HookScript("PreClick", function (self)
    Clicked()
    self.owner.lastClicked = GetTime()
  end)
  item:HookScript("OnClick", function (self, _, down)
    if down then return end
    VenomDB.choice[self.slot] = self.id
    self.owner.choice = self.id
    SetAction(self.owner)
    UpdateLook(self.owner)
    HideMenu()
  end)
  menuButtons[i] = item
  return item
end

local function ShowMenu(owner)
  if InCombatLockdown() then return end
  if menu:IsShown() and menu.owner == owner then
    menu:Hide()
    return
  end
  menu.owner = owner
  menuOwner = owner
  for i, id in ipairs(order) do
    local item = MenuButton(i)
    item.id, item.slot, item.owner = id, owner.slot, owner
    item.icon:SetTexture(C_Item.GetItemIconByID(id))
    item.count:SetText(inBags[id] or "")
    item:SetAttribute("type1", "macro")
    item:SetAttribute("macrotext1", "/use item:"..id.."\n/use "..owner.slot)
    item:ClearAllPoints()
    item:SetPoint("BOTTOM", menu, "BOTTOM", 0, (i - 1) * (MENU_SIZE + 4))
    item:Show()
  end
  for i = #order + 1, #menuButtons do menuButtons[i]:Hide() end
  if #order == 0 then
    menuOwner = nil
    UIErrorsFrame:AddMessage("Venom: No poisons in your bags.", 1, 0.3, 0.3)
    return
  end
  local height = #order * (MENU_SIZE + 4)
  for i = 1, 3 do
    local set = SetButton(i)
    if Option("useSets") then
      set.text:SetText(Venom.SetName(i))
      set:SetWidth(math.max(MENU_SIZE, set.text:GetStringWidth() + 10))
      set:ClearAllPoints()
      set:SetPoint("BOTTOM", menu, "BOTTOM", 0, height + (i - 1) * 20)
      set:Show()
    else
      set:Hide()
    end
  end
  if Option("useSets") then height = height + 3 * 20 end
  menu:SetSize(MENU_SIZE, height)
  menu:ClearAllPoints()
  menu:SetPoint("BOTTOM", owner, "TOP", 0, 18)
  menu.away = 0
  menu:Show()
end

-- (it closes a little after the mouse leaves it)
menu:SetScript("OnUpdate", function (self, elapsed)
  if self:IsMouseOver(4, -4, -4, 4) or (self.owner and self.owner:IsMouseOver()) then
    self.away = 0
  else
    self.away = self.away + elapsed
    if self.away > 1.5 then HideMenu() end
  end
end)

local function Tooltip(button)
  GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
  GameTooltip:AddLine(button.slot == MAIN and "Main hand" or "Off hand", 1, 1, 1)
  if button.has then
    local name = ItemName(button.on) or "Poison"
    local c = ColorOf(button.on)
    GameTooltip:AddLine(name, c[1], c[2], c[3])
    local kind = Kind(button.on)
    if Option("notes") and kind and kind.note then
      GameTooltip:AddLine("\""..kind.note.."\"", 0.6, 0.6, 0.6, true)
    end
    local left = button.endTime and button.endTime - GetTime()
    if left and left > 0 then GameTooltip:AddLine(TimeText(left).." remaining", 0.8, 0.8, 0.8) end
    if button.chargesLeft and button.chargesLeft > 0 then
      GameTooltip:AddLine(button.chargesLeft..(button.chargesLeft == 1 and " charge" or " charges"), 0.8, 0.8, 0.8)
    end
  else
    GameTooltip:AddLine("No poison", 1, 0.3, 0.3)
  end
  GameTooltip:AddLine(" ")
  if button.choice then
    GameTooltip:AddLine("Left-click: apply "..(ItemName(button.choice) or "poison").." ("..(inBags[button.choice] or 0)..")", 0.5, 1, 0.5)
  end
  GameTooltip:AddLine("Right-click: choose another poison", 0.5, 1, 0.5)
  GameTooltip:AddLine("Shift + drag: move", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

local function CreateButton(slot)
  local button = CreateFrame("Button", "VenomButton"..slot, holder, "SecureActionButtonTemplate")
  button.slot = slot
  button:SetSize(SIZE, SIZE)
  button:RegisterForClicks("AnyUp", "AnyDown")
  button:RegisterForDrag("LeftButton")

  -- Red, blinking, while the weapon has no poison: a thin line
  -- around the icon (four edges on a frame over the button)
  button.glow = CreateFrame("Frame", nil, button)
  button.glow:SetPoint("TOPLEFT", -2, 2)
  button.glow:SetPoint("BOTTOMRIGHT", 2, -2)
  button.glow:SetFrameLevel(button:GetFrameLevel() + 3)
  button.glow:Hide()
  local LINE = 2
  local function Edge(a1, a2, w, h)
    local edge = button.glow:CreateTexture(nil, "OVERLAY")
    edge:SetColorTexture(1, 0.15, 0.1, 1)
    edge:SetPoint(a1)
    edge:SetPoint(a2)
    if w then edge:SetWidth(w) else edge:SetHeight(h) end
  end
  Edge("TOPLEFT", "TOPRIGHT", nil, LINE)
  Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, LINE)
  Edge("TOPLEFT", "BOTTOMLEFT", LINE)
  Edge("TOPRIGHT", "BOTTOMRIGHT", LINE)
  button.pulse = button.glow:CreateAnimationGroup()
  button.pulse:SetLooping("BOUNCE")
  local pulse = button.pulse:CreateAnimation("Alpha")
  pulse:SetFromAlpha(0.15)
  pulse:SetToAlpha(1)
  pulse:SetDuration(1.5)
  pulse:SetSmoothing("IN_OUT")

  -- A thin dark frame around the icon, the Glass way
  button.border = button:CreateTexture(nil, "BACKGROUND")
  button.border:SetPoint("TOPLEFT", -1, 1)
  button.border:SetPoint("BOTTOMRIGHT", 1, -1)
  button.border:SetColorTexture(0, 0, 0, 0.85)
  button.icon = button:CreateTexture(nil, "ARTWORK")
  button.icon:SetAllPoints()
  button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local highlight = button:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetAllPoints()
  highlight:SetColorTexture(1, 1, 1, 0.15)
  -- The texts, on their own frame: over the red line and the poison's coat,
  -- under the flying drops
  button.texts = CreateFrame("Frame", nil, button)
  button.texts:SetAllPoints()
  button.texts:SetFrameLevel(button:GetFrameLevel() + 5)
  button.charges = button.texts:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  button.charges:SetPoint("BOTTOMRIGHT", -1, 2)
  button.time = button.texts:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  button.time:SetPoint("TOP", button, "BOTTOM", 0, -3)
  button.time:SetShadowOffset(1, -1)
  button.time:SetShadowColor(0, 0, 0, 1)
  -- (the game's own font of each, for the "Default" choices)
  -- Which hand: "MH" or "OH", over the button
  button.hand = button.texts:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  button.hand:SetText(slot == 16 and "MH" or "OH")
  button.hand:SetShadowOffset(1, -1)
  button.hand:SetShadowColor(0, 0, 0, 1)
  button.hand.base = { button.hand:GetFont() }
  -- How many of the poison are in the bags
  button.count = button.texts:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  button.count:SetShadowOffset(1, -1)
  button.count:SetShadowColor(0, 0, 0, 1)
  button.count.base = { button.count:GetFont() }
  button.charges.base = { button.charges:GetFont() }
  button.time.base = { button.time:GetFont() }
  -- (the cast bar's own cooldown swirl while it's being put on)
  button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
  button.cooldown:SetAllPoints()
  button.cooldown:SetDrawEdge(false)

  -- The poison running down over the icon as it lands, kept inside it
  button.clip = CreateFrame("Frame", nil, button)
  button.clip:SetAllPoints()
  button.clip:SetClipsChildren(true)
  button.clip:SetFrameLevel(button:GetFrameLevel() + 4)
  button.coat = button.clip:CreateTexture(nil, "OVERLAY")
  button.coat:SetTexture("Interface\\AddOns\\Venom\\Assets\\coat")
  button.coat:Hide()
  -- (the streaks of light of the Blade animation, inside it too)
  button.streaks = {}
  for n = 1, 2 do
    local streak = button.clip:CreateTexture(nil, "OVERLAY", nil, n)
    streak:SetTexture(ASSETS.."streak")
    streak:SetBlendMode("ADD")
    streak:Hide()
    button.streaks[n] = streak
  end
  -- (the bubbles rise inside it too)
  button.inside = CreateFrame("Frame", nil, button.clip)
  button.inside:SetAllPoints()
  -- The soft light behind the button
  button.light = button:CreateTexture(nil, "BACKGROUND", nil, -7)
  button.light:SetTexture("Interface\\AddOns\\Venom\\Assets\\glow")
  button.light:SetBlendMode("ADD")
  button.light:SetPoint("CENTER")
  button.light:Hide()
  -- (the drops run below the button)
  button.drops = CreateFrame("Frame", nil, button)
  button.drops:SetAllPoints()
  button.drops:SetFrameLevel(button:GetFrameLevel() + 6)

  -- Shadow mode: in stealth the button sinks into a breathing dark haze,
  -- and a flash of steel as you step out of it
  local shade = CreateFrame("Frame", nil, button)
  shade:SetAllPoints()
  shade:SetFrameLevel(button:GetFrameLevel() + 2)
  shade:Hide()
  button.shade = shade
  local haze = shade:CreateTexture(nil, "BACKGROUND")
  haze:SetTexture(ASSETS.."glow")
  haze:SetPoint("TOPLEFT", -10, 10)
  haze:SetPoint("BOTTOMRIGHT", 10, -10)
  haze:SetVertexColor(0.25, 0.05, 0.4, 0.9)
  local dark = shade:CreateTexture(nil, "OVERLAY")
  dark:SetAllPoints()
  dark:SetColorTexture(0.04, 0, 0.08, 1)
  shade.breathe = dark:CreateAnimationGroup()
  shade.breathe:SetLooping("BOUNCE")
  local a = shade.breathe:CreateAnimation("Alpha")
  a:SetFromAlpha(0.4)
  a:SetToAlpha(0.65)
  a:SetDuration(2)
  a:SetSmoothing("IN_OUT")
  shade.drift = haze:CreateAnimationGroup()
  shade.drift:SetLooping("BOUNCE")
  local d = shade.drift:CreateAnimation("Scale")
  d:SetScaleFrom(0.9, 0.9)
  d:SetScaleTo(1.15, 1.15)
  d:SetDuration(3)
  d:SetSmoothing("IN_OUT")
  shade.fadeIn = shade:CreateAnimationGroup()
  local i = shade.fadeIn:CreateAnimation("Alpha")
  i:SetFromAlpha(0)
  i:SetToAlpha(1)
  i:SetDuration(0.6)
  shade.fadeOut = shade:CreateAnimationGroup()
  local o = shade.fadeOut:CreateAnimation("Alpha")
  o:SetFromAlpha(1)
  o:SetToAlpha(0)
  o:SetDuration(0.3)
  shade.fadeOut:SetScript("OnFinished", function () shade:Hide() end)
  -- (the flash, over everything)
  local strike = button.drops:CreateTexture(nil, "OVERLAY", nil, 7)
  strike:SetTexture(ASSETS.."glow")
  strike:SetBlendMode("ADD")
  strike:SetVertexColor(0.8, 0.7, 1)
  strike:SetPoint("TOPLEFT", -14, 14)
  strike:SetPoint("BOTTOMRIGHT", 14, -14)
  strike:SetAlpha(0)
  button.strike = strike:CreateAnimationGroup()
  local f = button.strike:CreateAnimation("Alpha")
  f:SetFromAlpha(1)
  f:SetToAlpha(0)
  f:SetDuration(0.5)
  f:SetSmoothing("OUT")
  local g = button.strike:CreateAnimation("Scale")
  g:SetScaleFrom(0.5, 0.5)
  g:SetScaleTo(1.3, 1.3)
  g:SetDuration(0.5)
  g:SetSmoothing("OUT")

  button:SetScript("OnEnter", function (self)
    self.hover = true
    UpdateLook(self)
    Tooltip(self)
  end)
  button:SetScript("OnLeave", function (self)
    self.hover = nil
    UpdateLook(self)
    GameTooltip:Hide()
  end)
  button:HookScript("OnClick", function (self, mouse, down)
    if mouse == "RightButton" and not down then ShowMenu(self) end
  end)
  button:SetScript("OnDragStart", function ()
    if IsShiftKeyDown() and not Option("locked") and not InCombatLockdown() then holder:StartMoving() end
  end)
  button:SetScript("OnDragStop", function ()
    holder:StopMovingOrSizing()
    local point, _, relative, x, y = holder:GetPoint()
    VenomDB.point = { point, relative, x, y }
  end)
  buttons[#buttons + 1] = button
  return button
end

CreateButton(MAIN)
CreateButton(OFF)

local function RefreshAll(quiet)
  for _, button in ipairs(buttons) do Refresh(button, quiet) end
end

---
-- Poison sets: the poisons chosen for both weapons, saved under a number
-- and loaded again (the best rank in the bags of each kind)
local function Notice(text)
  UIErrorsFrame:AddMessage("Venom: "..text, 1, 0.3, 0.3)
end
function Venom.SetText(i)
  local set = VenomDB.sets and VenomDB.sets[i]
  if not (set and (set[MAIN] or set[OFF])) then return "Empty" end
  return (ItemName(set[MAIN]) or "None").." / "..(ItemName(set[OFF]) or "None")
end
-- A set's name: the one given, or "Set 1"
function Venom.SetName(i)
  local set = VenomDB.sets and VenomDB.sets[i]
  return set and set.name or "Set "..i
end
local function NameBindings()
  for i = 1, 3 do
    _G["BINDING_NAME_VENOM_SET"..i] = "Load poison set: "..Venom.SetName(i)
  end
end
Venom.NameBindings = NameBindings

function Venom.SaveSet(i, name)
  VenomDB.sets = VenomDB.sets or {}
  local old = VenomDB.sets[i]
  if name then
    name = strtrim(name)
    if name == "" then name = nil end
  else
    name = old and old.name
  end
  VenomDB.sets[i] = { [MAIN] = buttons[1].choice, [OFF] = buttons[2].choice, name = name }
  NameBindings()
  print("|cff7ee05aVenom|r: "..Venom.SetName(i).." saved: "..Venom.SetText(i)..".")
end

function Venom.RenameSet(i, name)
  VenomDB.sets = VenomDB.sets or {}
  VenomDB.sets[i] = VenomDB.sets[i] or {}
  name = name and strtrim(name) or ""
  VenomDB.sets[i].name = name ~= "" and name or nil
  NameBindings()
end

-- Saving from the options asks for the set's name
StaticPopupDialogs.VENOM_SAVE_SET = {
  text = "Save the poisons currently chosen as set %d.\nName:",
  button1 = SAVE or "Save",
  button2 = CANCEL or "Cancel",
  hasEditBox = true,
  maxLetters = 24,
  OnShow = function (self, data)
    local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
    if box then
      box:SetText(Venom.SetName(data or self.data))
      box:HighlightText()
      box:SetFocus()
    end
  end,
  OnAccept = function (self, data)
    local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
    Venom.SaveSet(data or self.data, box and box:GetText() or nil)
  end,
  EditBoxOnEnterPressed = function (box)
    local popup = box:GetParent()
    Venom.SaveSet(popup.data, box:GetText())
    popup:Hide()
  end,
  EditBoxOnEscapePressed = function (box) box:GetParent():Hide() end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
}
function Venom.AskSaveSet(i)
  StaticPopup_Show("VENOM_SAVE_SET", i, nil, i)
end
function Venom.LoadSet(i)
  local set = VenomDB.sets and VenomDB.sets[i]
  if not (set and (set[MAIN] or set[OFF])) then
    Notice(Venom.SetName(i).." is empty. Save it in the options first.")
    return
  end
  if InCombatLockdown() then
    Notice("Poison sets can't be changed in combat.")
    return
  end
  for _, button in ipairs(buttons) do
    if set[button.slot] then VenomDB.choice[button.slot] = set[button.slot] end
    button.choice = Pick(button)
    SetAction(button)
    UpdateLook(button)
  end
  print("|cff7ee05aVenom|r: "..Venom.SetName(i).." loaded: "..Venom.SetText(i)..". Click the buttons to apply.")
end

-- Before a dungeon, a raid or a ready check: which poisons are missing or
-- running out (on the screen, no sound)
local function Remind()
  if not Option("remind") then return end
  local limit = Option("remindTime") * 60
  local lines = {}
  for _, button in ipairs(buttons) do
    if HasWeapon(button.slot) then
      local has, left = Enchant(button.slot)
      local hand = button.slot == MAIN and "Main hand" or "Off hand"
      if has == false then
        lines[#lines + 1] = hand..": no poison"
      elseif has and left and left < limit then
        lines[#lines + 1] = hand..": "..TimeText(left).." remaining"
      end
    end
  end
  if #lines == 0 then return end
  local text = "Venom: "..table.concat(lines, ", ")
  if RaidNotice_AddMessage and RaidWarningFrame then
    RaidNotice_AddMessage(RaidWarningFrame, text, { r = 0.5, g = 1, b = 0.3 })
  else
    UIErrorsFrame:AddMessage(text, 0.5, 1, 0.3)
  end
end

-- The time left, once a second
C_Timer.NewTicker(1, function ()
  if not holder:IsVisible() then return end
  for _, button in ipairs(buttons) do
    if button.has then
      -- (the game's own count: it can be read again whenever it's readable)
      Refresh(button)
    end
  end
end)

-- The fonts to choose from: the game's, and any other addon's shared fonts
local GAME_FONTS = {
  { "Friz Quadrata", "Fonts\\FRIZQT__.TTF" },
  { "Arial Narrow", "Fonts\\ARIALN.TTF" },
  { "Skurri", "Fonts\\skurri.ttf" },
  { "Morpheus", "Fonts\\MORPHEUS.ttf" },
}
local function FontList()
  local list, seen = {}, {}
  for _, font in ipairs(GAME_FONTS) do
    list[#list + 1] = font
    seen[font[2]:lower()] = true
    seen[font[1]:lower()] = true
  end
  local media = LibStub and LibStub("LibSharedMedia-3.0", true)
  if media then
    for _, name in ipairs(media:List("font")) do
      local path = media:Fetch("font", name)
      -- (the same font may come under another path or name)
      if path and not seen[path:lower()] and not seen[name:lower()] then
        list[#list + 1] = { name, path }
        seen[path:lower()] = true
        seen[name:lower()] = true
      end
    end
  end
  return list
end

local function SetTextFont(text, key)
  local base = text.base
  if not base or not base[1] then return end
  local font = Option(key.."Font")
  if font == "default" then font = Option("font") end
  if font == "default" then font = base[1] end
  local outline = Option("outline")
  if outline == "default" then outline = base[3] or "" elseif outline == "none" then outline = "" end
  local size = math.max(6, (base[2] or 10) * Option("textSize") / 100 * Option(key.."Size") / 100)
  -- (a font that's gone falls back to the game's)
  if not text:SetFont(font, size, outline) then text:SetFont(base[1], size, outline) end
end

-- The places a text can be: its point, the button's point, and a gap
local TEXT_PLACES = {
  top = { "BOTTOM", "TOP", 0, 3 },
  bottom = { "TOP", "BOTTOM", 0, -3 },
  left = { "RIGHT", "LEFT", -4, 0 },
  right = { "LEFT", "RIGHT", 4, 0 },
  center = { "CENTER", "CENTER", 0, 0 },
  topleft = { "TOPLEFT", "TOPLEFT", 2, -2 },
  topright = { "TOPRIGHT", "TOPRIGHT", -1, -2 },
  bottomleft = { "BOTTOMLEFT", "BOTTOMLEFT", 2, 2 },
  bottomright = { "BOTTOMRIGHT", "BOTTOMRIGHT", -1, 2 },
}
local function PlaceText(button, text, key, default)
  local place = Option(key.."Pos")
  if not TEXT_PLACES[place] then place = default end
  local spot = TEXT_PLACES[place]
  text:ClearAllPoints()
  text:SetPoint(spot[1], button, spot[2], spot[3] + Option(key.."X"), spot[4] + Option(key.."Y"))
end

local function SetFonts()
  -- (one above the other: the hand at the left, the time of the one above is over it)
  local handDefault = Option("layout") == "above" and "left" or "top"
  for _, button in ipairs(buttons) do
    SetTextFont(button.time, "time")
    SetTextFont(button.charges, "charges")
    SetTextFont(button.hand, "hand")
    SetTextFont(button.count, "count")
    button.hand:SetShown(Option("showHand"))
    PlaceText(button, button.time, "time", "bottom")
    PlaceText(button, button.charges, "charges", "bottomright")
    PlaceText(button, button.hand, "hand", handDefault)
    PlaceText(button, button.count, "count", "topright")
  end
end

---
-- "The usual?": at a vendor of poison materials, you pick how many of each
-- poison you want to make; it lists the materials missing and buys them.
-- The recipes are learned from your Poisons window; the order is kept.
local SHADY = {
  "%s slips it to you under the table. Nobody saw anything.",
  "%s counts your coins twice. Pleasure doing business.",
  "No questions asked, no receipts given.",
  "%s glances around, then nods. The deal is done.",
  [[%s wraps it in an old rag. "You didn't get this from me."]],
}

local function Money(copper)
  if _G.GetMoneyString then return _G.GetMoneyString(copper, true) end
  return C_CurrencyInfo.GetCoinTextureString(copper)
end

local learnQueued
-- (only: just that recipe, the one just learned)
local function LearnRecipes(only)
  learnQueued = nil
  local C = C_TradeSkillUI
  if not (C and C.GetAllRecipeIDs) then return end
  VenomDB.recipes = VenomDB.recipes or {}
  for _, recipe in ipairs(only and { only } or C.GetAllRecipeIDs() or {}) do
    local info = C.GetRecipeInfo and C.GetRecipeInfo(recipe)
    if info and (info.learned or only) then
      local ok, schematic = pcall(C.GetRecipeSchematic, recipe, false)
      local out = ok and schematic and schematic.outputItemID
      if out and (IsPoison(out) or (schematic.name and schematic.name:lower():find("poison", 1, true))) then
        local mats = {}
        for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
          local reagent = slot.reagents and slot.reagents[1]
          if reagent and reagent.itemID and (slot.quantityRequired or 0) > 0 and slot.required ~= false then
            mats[#mats + 1] = { reagent.itemID, slot.quantityRequired }
          end
        end
        if #mats > 0 then
          VenomDB.recipes[out] = { makes = math.max(1, schematic.quantityMin or 1), mats = mats }
        end
      end
    end
  end
end

-- The materials missing to make the poisons picked
local function ShoppingList()
  local recipes = VenomDB.recipes or {}
  local need = {}
  for id, count in pairs(VenomDB.make or {}) do
    local recipe = recipes[id]
    if recipe and count > 0 then
      local crafts = math.ceil(count / recipe.makes)
      for _, mat in ipairs(recipe.mats) do need[mat[1]] = (need[mat[1]] or 0) + crafts * mat[2] end
    end
  end
  local list = {}
  for mat, count in pairs(need) do
    local short = count - C_Item.GetItemCount(mat)
    if short > 0 then list[#list + 1] = { id = mat, count = short } end
  end
  table.sort(list, function (a, b) return (ItemName(a.id) or "") < (ItemName(b.id) or "") end)
  return list
end

-- Vials are sold by many vendors: they don't make one a poison vendor
local VIALS = { [3371] = true, [3372] = true, [8925] = true, [18256] = true }
local function IsVial(id)
  local name = ItemName(id)
  return VIALS[id] or (name and name:find("Vial", 1, true)) and true or false
end
-- Only poison vendors have these (before any recipe is learned): Dust of Decay,
-- Essence of Pain, Deathweed, Essence of Agony, Dust of Deterioration
local POISON_MATS = { 2928, 2930, 5173, 8923, 8924 }

-- What this vendor sells for gold: itemID -> index, price, bundle size
local function MerchantItems()
  local sold = {}
  for i = 1, GetMerchantNumItems() do
    local id = GetMerchantItemID(i)
    if id then
      local price, stack, available, extended
      if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(i)
        if info then price, stack, available, extended = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost end
      elseif _G.GetMerchantItemInfo then
        local _
        _, _, price, stack, available, _, _, extended = _G.GetMerchantItemInfo(i)
      end
      if price and price > 0 and not extended and available ~= 0 then
        sold[id] = { index = i, price = price, stack = math.max(1, stack or 1) }
      end
    end
  end
  return sold
end

local shop = CreateFrame("Frame", "VenomShop", UIParent)
shop:SetSize(240, 100)
shop:SetFrameStrata("HIGH")
shop:SetFrameLevel(10)
shop:Hide()
-- Two looks: the game's own window, or dark like Glass
shop.glass = CreateFrame("Frame", nil, shop, "BackdropTemplate")
shop.glass:SetAllPoints()
shop.glass:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8x8", edgeFile = "Interface/Buttons/WHITE8x8", edgeSize = 1 })
shop.glass:SetBackdropColor(0.04, 0.04, 0.05, 0.92)
shop.glass:SetBackdropBorderColor(0, 0, 0, 1)
do
local ok, game = pcall(CreateFrame, "Frame", nil, shop, "ButtonFrameTemplate")
if ok and game then
  shop.game = game
  game:SetAllPoints()
  if _G.ButtonFrameTemplate_HidePortrait then _G.ButtonFrameTemplate_HidePortrait(game) end
  if game.SetTitle then game:SetTitle("The usual?") end
  if game.Inset then
    game.Inset:ClearAllPoints()
    game.Inset:SetPoint("TOPLEFT", 4, -24)
    game.Inset:SetPoint("BOTTOMRIGHT", -6, 28)
  end
  if game.CloseButton then game.CloseButton:SetScript("OnClick", function () shop:Hide() end) end
end
end
-- (what's in it, over both)
local body = CreateFrame("Frame", nil, shop)
body:SetAllPoints()
body:SetFrameLevel(20)
shop.title = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
shop.title:SetPoint("TOPLEFT", 10, -9)
shop.title:SetTextColor(0.5, 0.88, 0.35)
shop.title:SetText("The usual?")
shop.sub = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
shop.sub:SetWidth(220)
shop.sub:SetJustifyH("LEFT")
shop.sub:SetTextColor(0.65, 0.65, 0.65)
shop.total = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
shop.buy = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
shop.buy:SetSize(90, 22)
shop.buy:SetText("Buy")
shop.rows = {}

local function ShopRow(i)
  local row = shop.rows[i]
  if row then return row end
  row = {}
  row.icon = body:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(16, 16)
  row.name = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
  row.name:SetJustifyH("LEFT")
  row.cost = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.cost:SetPoint("RIGHT", shop, "RIGHT", -10, 0)
  row.cost:SetPoint("TOP", row.icon, "TOP", 0, -2)
  shop.rows[i] = row
  return row
end

shop.mats = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
shop.mats:SetTextColor(0.65, 0.65, 0.65)

local shopping -- what the Buy button buys
local buyingUntil = 0
local UpdateShop

-- A poison to make: its name, how many you have, and how many to make
local makeRows = {}
local function SetMake(id, value)
  VenomDB.make = VenomDB.make or {}
  VenomDB.make[id] = math.max(0, math.min(999, math.floor(tonumber(value) or 0)))
end
local function MakeRow(i)
  if makeRows[i] then return makeRows[i] end
  local row = CreateFrame("Frame", nil, body)
  row:SetSize(220, 20)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(16, 16)
  row.icon:SetPoint("LEFT")
  row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
  row.name:SetWidth(108)
  row.name:SetJustifyH("LEFT")
  row.name:SetWordWrap(false)
  row.plus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  row.plus:SetSize(20, 18)
  row.plus:SetPoint("RIGHT")
  row.plus:SetText("+")
  row.box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
  row.box:SetSize(30, 18)
  row.box:SetPoint("RIGHT", row.plus, "LEFT", -4, 0)
  row.box:SetAutoFocus(false)
  row.box:SetNumeric(true)
  row.box:SetMaxLetters(3)
  row.box:SetJustifyH("CENTER")
  row.minus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  row.minus:SetSize(20, 18)
  row.minus:SetPoint("RIGHT", row.box, "LEFT", -6, 0)
  row.minus:SetText("-")
  row.box:SetScript("OnTextChanged", function (box, typed)
    if typed then
      SetMake(row.id, box:GetText())
      UpdateShop()
    end
  end)
  row.box:SetScript("OnEnterPressed", function (box) box:ClearFocus() end)
  row.box:SetScript("OnEscapePressed", function (box) box:ClearFocus() end)
  local function Step(by)
    SetMake(row.id, (VenomDB.make and VenomDB.make[row.id] or 0) + by)
    row.box:SetText(VenomDB.make[row.id])
    UpdateShop()
  end
  local function Tip(button, text)
    button:SetScript("OnEnter", function (self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(text, 1, 1, 1)
      GameTooltip:AddLine("Shift-click: 1 at a time", 0.6, 0.6, 0.6)
      GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function () GameTooltip:Hide() end)
  end
  row.plus:SetScript("OnClick", function () Step(IsShiftKeyDown() and 1 or 5) end)
  row.minus:SetScript("OnClick", function () Step(IsShiftKeyDown() and -1 or -5) end)
  Tip(row.plus, "5 more")
  Tip(row.minus, "5 fewer")
  makeRows[i] = row
  return row
end

function UpdateShop()
  local merchant = _G.MerchantFrame
  if not (merchant and merchant:IsShown()) or not Option("shop") then
    shop:Hide()
    return
  end
  local sold = MerchantItems()
  local recipes = VenomDB.recipes
  local matVendor, poisonVendor = false, false
  for _, recipe in pairs(recipes or {}) do
    for _, mat in ipairs(recipe.mats) do
      if sold[mat[1]] and not IsVial(mat[1]) then matVendor = true end
    end
  end
  for _, id in ipairs(POISON_MATS) do
    if sold[id] then poisonVendor = true end
  end
  for _, row in ipairs(shop.rows) do
    row.icon:Hide()
    row.name:SetText("")
    row.cost:SetText("")
  end
  shopping = nil
  -- (the look: the game's window has its title in its top bar)
  local game = Option("shopStyle") == "game" and shop.game ~= nil
  local top = game and 6 or 0
  shop.glass:SetShown(not game)
  if shop.game then shop.game:SetShown(game) end
  shop.title:SetShown(not game)
  shop.sub:ClearAllPoints()
  shop.sub:SetPoint("TOPLEFT", 10, game and -30 or -26)
  shop.total:ClearAllPoints()
  shop.total:SetPoint("BOTTOMLEFT", game and 12 or 10, game and 10 or 14)
  shop.buy:ClearAllPoints()
  shop.buy:SetPoint("BOTTOMRIGHT", game and -6 or -8, game and 4 or 8)
  local height = 70
  if not (recipes and next(recipes)) then
    -- (nothing learned yet: only said at a poison vendor)
    if not poisonVendor then shop:Hide() return end
    shop.sub:SetText("Open your Poisons window once so Venom can learn your recipes.")
    for _, row in ipairs(makeRows) do row:Hide() end
    shop.mats:SetText("")
    shop.total:SetText("")
    shop.buy:Disable()
    height = 80 + top
  elseif not matVendor then
    shop:Hide()
    return
  else
    shop.sub:SetText("How many do you want to make?")
    local ids, picked = {}, false
    for id in pairs(recipes) do ids[#ids + 1] = id end
    table.sort(ids, function (a, b) return (ItemName(a) or "") < (ItemName(b) or "") end)
    local y = -44 - top
    for i, id in ipairs(ids) do
      local row = MakeRow(i)
      row.id = id
      row.icon:SetTexture(C_Item.GetItemIconByID(id))
      row.name:SetText((ItemName(id) or "...").." |cff999999("..C_Item.GetItemCount(id)..")|r")
      local count = VenomDB.make and VenomDB.make[id] or 0
      if count > 0 then picked = true end
      -- (not while it's being typed in)
      if not row.box:HasFocus() then row.box:SetText(count) end
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 10, y)
      row:Show()
      y = y - 22
    end
    for i = #ids + 1, #makeRows do makeRows[i]:Hide() end
    local list = ShoppingList()
    y = y - 6
    shop.mats:ClearAllPoints()
    shop.mats:SetPoint("TOPLEFT", 10, y)
    shop.mats:SetText(#list > 0 and "You need:" or picked and "You have everything you need." or "")
    y = y - 18
    local total = 0
    shopping = { total = 0 }
    for i, item in ipairs(list) do
      local row = ShopRow(i)
      local name = ItemName(item.id) or "..."
      row.icon:SetTexture(C_Item.GetItemIconByID(item.id))
      row.icon:ClearAllPoints()
      row.icon:SetPoint("TOPLEFT", 10, y)
      row.icon:Show()
      local offer = sold[item.id]
      if offer then
        local bundles = math.ceil(item.count / offer.stack)
        local count = bundles * offer.stack
        local cost = bundles * offer.price
        total = total + cost
        shopping[#shopping + 1] = { index = offer.index, count = count, stack = offer.stack, name = name }
        row.name:SetText(count.."x "..name)
        row.name:SetTextColor(1, 1, 1)
        row.cost:SetText(Money(cost))
      else
        row.name:SetText(item.count.."x "..name)
        row.name:SetTextColor(0.5, 0.5, 0.5)
        row.cost:SetText("|cff808080Not sold here|r")
      end
      y = y - 20
    end
    shopping.total = total
    shop.total:SetText(total > 0 and "Total: "..Money(total) or "")
    if total > 0 and GetMoney() < total then shop.total:SetText("|cffff4040Total: "..Money(total).."|r") end
    shop.buy:SetEnabled(total > 0 and GetMoney() >= total and GetTime() > buyingUntil)
    height = 40 - y + (game and 4 or 0)
  end
  shop:SetHeight(height)
  shop:ClearAllPoints()
  shop:SetPoint("TOPLEFT", merchant, "TOPRIGHT", game and 2 or 4, 0)
  shop:Show()
end

local function BuyUsual()
  if not shopping or #shopping == 0 or GetTime() < buyingUntil then return end
  if GetMoney() < shopping.total then
    Notice("Not enough gold.")
    return
  end
  local names, delay = {}, 0
  for _, item in ipairs(shopping) do
    local most = math.max(item.stack, GetMerchantItemMaxStack(item.index) or item.stack)
    -- (whole bundles only)
    most = math.max(item.stack, most - most % item.stack)
    local left = item.count
    while left > 0 do
      local count, index = math.min(left, most), item.index
      C_Timer.After(delay, function ()
        if _G.MerchantFrame and _G.MerchantFrame:IsShown() then BuyMerchantItem(index, count) end
      end)
      delay = delay + 0.2
      left = left - count
    end
    names[#names + 1] = item.count.." "..item.name
  end
  buyingUntil = GetTime() + delay + 1
  shop.buy:Disable()
  C_Timer.After(delay + 1.1, UpdateShop)
  local line = SHADY[math.random(#SHADY)]:format(UnitName("npc") or "The dealer")
  print("|cff7ee05aVenom|r: Bought "..table.concat(names, ", ").." ("..Money(shopping.total)..")."
    .." |cff999999"..line.."|r")
  shopping = nil
end
shop.buy:SetScript("OnClick", BuyUsual)

-- Smoke bomb: slipping into stealth, a burst of dark, thick smoke out of
-- your unit frame; while you're hidden the frame fades like a ghost and
-- ("linger") its outline shimmers purple, a faint light drifting off it
local UNIT_FRAMES = { "ElvUF_Player", "SUFUnitplayer", "UUF_Player", "oUF_Player", "PitBull4_Frames_Player", "PlayerFrame" }
local function PlayerUnitFrame()
  for _, name in ipairs(UNIT_FRAMES) do
    local frame = _G[name]
    if type(frame) == "table" and frame.IsVisible and frame:IsVisible() then return frame end
  end
end

local bomb = CreateFrame("Frame", nil, UIParent)
bomb:SetFrameStrata("HIGH")
bomb:SetSize(1, 1)
bomb:Hide()
-- (the smoke while hidden)
local mistLayer = CreateFrame("Frame", nil, UIParent)
mistLayer:SetSize(1, 1)
local puffs, sparePuffs = {}, {}
local bombW, bombH = 120, 40 -- the unit frame's size
local unitFrame -- the frame faded while hidden
local ghost, ghostTarget = 1, 1 -- its alpha now and where it's going
local mistAlpha, mistTarget = 0, 0
local clock = 0

-- (while hidden: the frame's outline glows purple, shimmering slowly, and
-- a faint purple light drifts off it like smoke. The outline follows the
-- frame's own art, the game's or BetterBlizzFrames' classic one: copies of
-- its border, grey then lit purple, moved a little every way round)
local GLOW_COLOR = { 0.4, 0.18, 1 } -- (little red: added over warm colors it turns pink)
local artL, artR, artT, artB = 0, 100, 40, 0 -- what's drawn of the frame
local aura = CreateFrame("Frame", nil, mistLayer)
aura:SetAlpha(0)
local outline = CreateFrame("Frame", nil, aura)
outline:SetAllPoints()
local shape = {}
local RINGS = { { 0, 0.5 }, { 1.5, 0.16 }, { 3, 0.1 }, { 4.5, 0.06 } }
for _, step in ipairs(RINGS) do
  local count = step[1] == 0 and 1 or 8
  for n = 1, count do
    local angle = (n - 1) / count * math.pi * 2 + step[1] * 0.3
    local texture = outline:CreateTexture(nil, "OVERLAY")
    texture:SetBlendMode("ADD")
    texture:SetVertexColor(GLOW_COLOR[1], GLOW_COLOR[2], GLOW_COLOR[3], step[2])
    texture:Hide()
    shape[#shape + 1] = { texture = texture, x = math.cos(angle) * step[1], y = math.sin(angle) * step[1], alpha = step[2] }
  end
end

-- The border art: BetterBlizzFrames' classic one, or the game's
local function FrameArt(frame)
  local classic = frame.ClassicFrame and frame.ClassicFrame.Texture
  if classic and classic:IsVisible() then return classic, frame.ClassicFrame end
  local container = frame.PlayerFrameContainer
  local art = container and container.FrameTexture
  if art and art:IsVisible() then return art, container end
end

-- The light drifting off the outline like smoke: wisps rising and curling,
-- each playing the 32 pictures of a smoke simulation (Assets\wisp, made
-- by wisp_sim.py) over its life, each picture fading into the next
local WISP_COLS, WISP_ROWS, WISP_FRAMES = 8, 4, 32
local lights, spareLights = {}, {}
local nextLight = 0
local ring, bar -- the portrait's circle and the bars' box, to rise from
-- (delay: born that much later; big: a bigger wisp)
local function Light(delay, big)
  -- (two pictures at once: this one and the next, crossfading)
  local pair = table.remove(spareLights)
  if not pair then
    pair = {}
    for n = 1, 2 do
      local texture = aura:CreateTexture(nil, "ARTWORK")
      texture:SetTexture(ASSETS.."wisp")
      texture:SetBlendMode("ADD")
      pair[n] = texture
    end
  end
  local light = math.random()
  -- (purple light, or grey smoke: drawn over, not added, so it can be darker)
  local smoke = Option("stealthColor") == "smoke"
  for _, texture in ipairs(pair) do
    if smoke then
      local g = 0.62 + 0.15 * light
      texture:SetBlendMode("BLEND")
      texture:SetVertexColor(g, g, g * 1.05)
    else
      texture:SetBlendMode("ADD")
      texture:SetVertexColor(0.36 + 0.1 * light, 0.14 + 0.1 * light, 1)
    end
    texture:Hide()
  end
  -- (off the top: smoke rises)
  local x, y
  if ring and (not bar or math.random() < 0.35) then
    local angle = math.pi * (0.15 + math.random() * 0.7)
    x, y = ring.x + math.cos(angle) * ring.r, ring.y + math.sin(angle) * ring.r
  else
    local box = bar or { l = artL, r = artR, t = artT }
    x, y = box.l + (box.r - box.l) * (0.05 + math.random() * 0.9), box.t
  end
  lights[#lights + 1] = { pair = pair, x = x, y = y, age = -(delay or 0), life = 2.4 + math.random() * 0.8,
    w = (big and 22 or 16) + math.random() * 8, flip = math.random() < 0.5, peak = 0.7 + math.random() * 0.25 }
end

-- (in UIParent's units: a region's box)
-- (nil if it can't be read: in a fight the game hides where some of the
-- unit frame's parts are, as the health bar, and sums on them failed)
local function Box(region)
  if type(region) ~= "table" or not (region.IsVisible and region:IsVisible()) then return end
  local l, r, t, b = region:GetLeft(), region:GetRight(), region:GetTop(), region:GetBottom()
  local k = region:GetEffectiveScale()
  if not (Readable(l) and Readable(r) and Readable(t) and Readable(b) and Readable(k)) then return end
  k = k / UIParent:GetEffectiveScale()
  return { l = l * k, r = r * k, t = t * k, b = b * k }
end

local function PlaceAura(frame)
  aura:ClearAllPoints()
  aura:SetAllPoints(frame)
  aura:SetFrameStrata(frame:GetFrameStrata())
  aura:SetFrameLevel(math.min(10000, frame:GetFrameLevel() + 30))
  local portrait = Box(frame.portrait)
  ring = portrait and { x = (portrait.l + portrait.r) / 2, y = (portrait.t + portrait.b) / 2,
    r = (portrait.r - portrait.l) / 2 } or nil
  bar = Box(frame.healthbar)
  local mana = Box(frame.manabar)
  if bar and mana then
    bar.l, bar.r = math.min(bar.l, mana.l), math.max(bar.r, mana.r)
    bar.b = math.min(bar.b, mana.b)
  end
  local art = FrameArt(frame)
  local smoke = Option("stealthColor") == "smoke"
  for _, piece in ipairs(shape) do
    if smoke then
      piece.texture:SetVertexColor(0.55, 0.55, 0.6, piece.alpha)
    else
      piece.texture:SetVertexColor(GLOW_COLOR[1], GLOW_COLOR[2], GLOW_COLOR[3], piece.alpha)
    end
  end
  if art then
    -- (over the art: BetterBlizzFrames draws it very high)
    local holder = art:GetParent()
    aura:SetFrameStrata(holder:GetFrameStrata())
    aura:SetFrameLevel(math.min(10000, holder:GetFrameLevel() + 1))
    local atlas = art.GetAtlas and art:GetAtlas()
    -- (in the glow's own scale: the frame may be scaled)
    local k = art:GetEffectiveScale() / aura:GetEffectiveScale()
    local w, h = art:GetWidth() * k, art:GetHeight() * k
    for _, piece in ipairs(shape) do
      local texture = piece.texture
      if atlas then
        texture:SetAtlas(atlas)
      else
        texture:SetTexture(art:GetTexture())
        texture:SetTexCoord(art:GetTexCoord())
      end
      texture:SetDesaturated(true)
      texture:ClearAllPoints()
      texture:SetPoint("CENTER", art, "CENTER", piece.x, piece.y)
      texture:SetSize(w, h)
      texture:Show()
    end
  else
    for _, piece in ipairs(shape) do piece.texture:Hide() end
  end
end

-- (dx, dy: how far it goes in its life; grow: how much bigger it gets)
-- (tint: the color its shade is multiplied by)
local function Puff(x, y, dx, dy, size, grow, life, delay, shade, alpha, tint)
  local texture = table.remove(sparePuffs)
  if not texture then
    texture = bomb:CreateTexture(nil, "ARTWORK")
    texture:SetTexture(ASSETS.."smoke")
  end
  tint = tint or { 1, 0.95, 1.15 }
  texture:SetVertexColor(math.min(1, shade * tint[1]), math.min(1, shade * tint[2]), math.min(1, shade * tint[3]))
  texture:Hide()
  puffs[#puffs + 1] = { texture = texture, x = x, y = y, dx = dx, dy = dy, size = size, grow = grow,
    life = life, age = -delay, rot = math.random() * 6.28, spin = (math.random() - 0.5) * 1.4, alpha = alpha }
end

local function Toward(value, target, step)
  if value < target then return math.min(target, value + step) end
  return math.max(target, value - step)
end

bomb:SetScript("OnUpdate", function (self, elapsed)
  clock = clock + elapsed
  -- The unit frame fading in and out
  if ghost ~= ghostTarget and unitFrame then
    ghost = Toward(ghost, ghostTarget, elapsed * 2.5)
    unitFrame:SetAlpha(ghost)
  end
  -- The outline, shimmering slowly, and the light drifting off it
  mistAlpha = Toward(mistAlpha, mistTarget, elapsed * 1.5)
  aura:SetAlpha(mistAlpha)
  outline:SetAlpha(0.6 + 0.4 * math.sin(clock * 1.3) ^ 2)
  if mistAlpha > 0 then
    nextLight = nextLight - elapsed
    while nextLight <= 0 do
      nextLight = nextLight + 0.3 + math.random() * 0.2
      Light()
    end
  end
  for i = #lights, 1, -1 do
    local p = lights[i]
    p.age = p.age + elapsed
    if p.age >= p.life then
      p.pair[1]:Hide()
      p.pair[2]:Hide()
      table.remove(lights, i)
      spareLights[#spareLights + 1] = p.pair
    elseif p.age < 0 then
      p.pair[1]:Hide()
      p.pair[2]:Hide()
    else
      local k = p.age / p.life
      local alpha = p.peak * math.min(1, k / 0.1) * math.min(1, (1 - k) / 0.35)
      local at = k * (WISP_FRAMES - 1)
      local first = math.floor(at)
      local blend = at - first
      for n = 1, 2 do
        local frame = math.min(WISP_FRAMES - 1, first + n - 1)
        local col, row = frame % WISP_COLS, math.floor(frame / WISP_COLS)
        local l, r = col / WISP_COLS, (col + 1) / WISP_COLS
        if p.flip then l, r = r, l end
        local texture = p.pair[n]
        texture:SetTexCoord(l, r, row / WISP_ROWS, (row + 1) / WISP_ROWS)
        texture:ClearAllPoints()
        -- (the smoke starts near the bottom of its picture)
        texture:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", p.x, p.y - p.w * 0.15)
        texture:SetSize(p.w, p.w * 2)
        texture:SetAlpha(alpha * (n == 1 and 1 - blend or blend))
        texture:Show()
      end
    end
  end
  -- The burst
  for i = #puffs, 1, -1 do
    local p = puffs[i]
    p.age = p.age + elapsed
    local texture = p.texture
    if p.age >= p.life then
      texture:Hide()
      table.remove(puffs, i)
      sparePuffs[#sparePuffs + 1] = texture
    elseif p.age >= 0 then
      local k = p.age / p.life
      -- (fast out, then slowing down, and rising a little)
      local ease = 1 - (1 - k) ^ 3
      local size = p.size + p.grow * ease
      texture:ClearAllPoints()
      texture:SetPoint("CENTER", self, "CENTER", p.x + p.dx * ease, p.y + p.dy * ease + bombH * 0.3 * k * k)
      texture:SetSize(size, size)
      texture:SetRotation(p.rot + p.spin * p.age)
      texture:SetAlpha(p.alpha * math.min(1, p.age / 0.06) * (1 - k) ^ 1.2)
      texture:Show()
    end
  end
  if #puffs == 0 and #lights == 0 and mistAlpha == 0 and mistTarget == 0 and ghost == ghostTarget then self:Hide() end
end)

-- (burst: "vanish", the smoke bomb; "stealth", a puff of wisps; nil: none)
local function SmokeBomb(on, burst)
  local style = Option("smoke")
  local frame = PlayerUnitFrame()
  -- (leaving: the frame back, the mist away)
  if not on or not frame then
    mistTarget = 0
    ghostTarget = 1
    if unitFrame and ghost ~= 1 then bomb:Show() end
    return
  end
  local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local width, height = frame:GetWidth(), frame:GetHeight()
  -- (in a fight it may not be told: the size from before)
  if Readable(width) and Readable(height) and Readable(scale) then
    bombW, bombH = width * scale, math.max(30, height * scale)
  end
  bomb:ClearAllPoints()
  bomb:SetPoint("CENTER", frame, "CENTER")
  mistLayer:ClearAllPoints()
  mistLayer:SetPoint("CENTER", frame, "CENTER")
  -- (where it's drawn: the portrait and bars, not the frame's empty corners)
  local left, right, top, bottom
  for _, region in ipairs({ frame.portrait, frame.healthbar, frame.manabar }) do
    local box = Box(region)
    if box then
      left = math.min(left or math.huge, box.l)
      right = math.max(right or -math.huge, box.r)
      top = math.max(top or -math.huge, box.t)
      bottom = math.min(bottom or math.huge, box.b)
    end
  end
  if not left then
    local box = Box(frame)
    if box then left, right, top, bottom = box.l, box.r, box.t, box.b end
  end
  if left then artL, artR, artT, artB = left, right, top, bottom end
  mistLayer:SetFrameStrata(frame:GetFrameStrata())
  mistLayer:SetFrameLevel(frame:GetFrameLevel() + 20)
  PlaceAura(frame)
  if unitFrame and unitFrame ~= frame then unitFrame:SetAlpha(1) end
  unitFrame = frame
  ghostTarget = Option("ghost") / 100
  if not burst then ghost = ghostTarget; frame:SetAlpha(ghost) end
  mistTarget = style == "linger" and 1 or 0
  if not burst then mistAlpha = mistTarget end
  if burst == "stealth" and style ~= "off" then
    -- Slipping into stealth: wisps rising off the frame all at once
    for n = 1, 10 do Light(n * 0.05, true) end
  elseif burst == "vanish" and style ~= "off" then
    -- Vanish: thick smoke hiding the frame, then billows rolling out. Purple: dark,
    -- shadowy purple; smoke: a grey smoke bomb
    local grey = Option("stealthColor") == "smoke"
    local tint = grey and { 1, 1, 1.04 } or { 1.1, 0.55, 2 }
    for i = 1, 36 do
      local outer = i > 22
      local angle = math.random() * math.pi * 2
      local reach = outer and 0.45 + math.random() * 0.4 or 0.1 + math.random() * 0.3
      local shade
      if grey then
        shade = outer and 0.6 + math.random() * 0.15 or 0.38 + math.random() * 0.14
      else
        shade = outer and 0.2 + math.random() * 0.12 or 0.07 + math.random() * 0.1
      end
      Puff(math.cos(angle) * bombW * 0.15, math.sin(angle) * bombH * 0.15,
        math.cos(angle) * bombW * reach, math.sin(angle) * bombH * reach * 1.6,
        bombH * (0.9 + math.random() * 0.4), bombH * (0.8 + math.random() * 0.9),
        1.4 + math.random() * 0.9, outer and 0.05 + math.random() * 0.12 or math.random() * 0.06,
        shade, outer and 0.85 or 0.97, tint)
    end
  end
  bomb:Show()
end

local inStealth
local lastVanish, enteredAt, lastFight, enteredKind = 0, 0, 0, nil
local function Smoke(quiet)
  local now = IsStealthed() and true or false
  if now == inStealth and not quiet then return end
  -- (only slipping into stealth, not on a reload already in it; the smoke
  -- bomb if it's a Vanish)
  local kind
  if now and inStealth == false and not quiet then
    enteredAt = GetTime()
    -- (in a fight, stealth can only come from Vanish: its spell may not be
    -- told then, or the fight ends with it a moment before)
    local fight = UnitAffectingCombat("player") or GetTime() - lastFight < 1
    kind = (GetTime() - lastVanish < 1 or fight) and "vanish" or "stealth"
    enteredKind = kind
  end
  inStealth = now
  SmokeBomb(now, kind)
end

-- Vanish: its ranks, or by its name
local VANISH = { [1856] = true, [1857] = true, [11327] = true, [11329] = true, [26888] = true, [26889] = true }
local function IsVanish(spellID)
  local ok, yes = pcall(function ()
    if VANISH[spellID] then return true end
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
    return name ~= nil and name == C_Spell.GetSpellName(1856)
  end)
  return ok and yes
end
local function Vanished()
  lastVanish = GetTime()
  -- (if the stealth came first: the smoke bomb now)
  -- (only once: not if it already came as one)
  if inStealth and GetTime() - enteredAt < 1 and enteredKind ~= "vanish" then
    enteredKind = "vanish"
    SmokeBomb(true, "vanish")
  end
end

-- Shadow mode on or off with stealth (quiet: no fade, no flash)
local stealthed
local function ShadowMode(quiet)
  local now = Option("shadows") and IsStealthed() and true or false
  if now == stealthed then return end
  local was = stealthed
  stealthed = now
  for _, button in ipairs(buttons) do
    local shade = button.shade
    shade.fadeIn:Stop()
    shade.fadeOut:Stop()
    if now then
      shade:Show()
      shade.breathe:Play()
      shade.drift:Play()
      if not quiet then shade.fadeIn:Play() end
    elseif quiet or not was then
      shade.breathe:Stop()
      shade.drift:Stop()
      shade:Hide()
    else
      shade.fadeOut:Play()
      button.strike:Stop()
      button.strike:Play()
    end
  end
end

---
-- The Stealth button, beside the poisons: it glows while you're hidden,
-- fills with smoke from the bottom while Stealth recharges, and after a
-- fight, with Stealth ready, it breathes, calling you back to the shadows.
-- Safe: pressing Stealth again while hidden doesn't step out of it (the
-- button's right click does); the keys of Stealth on the action bars and
-- the stance bar are sent through it.
local STEALTH = { [1784] = true, [1785] = true, [1786] = true, [1787] = true }
local function StealthName()
  return C_Spell.GetSpellName(1784)
end
local function IsStealthSpell(id)
  if not id then return false end
  if STEALTH[id] then return true end
  local name = C_Spell.GetSpellName(id)
  return name ~= nil and name == StealthName()
end
local function KnowsStealth()
  if not IsPlayerSpell then return true end
  for id in pairs(STEALTH) do
    if IsPlayerSpell(id) then return true end
  end
  return false
end
local sneakPending -- secure changes left for the end of the fight

sneak = CreateFrame("Button", "VenomStealth", holder, "SecureActionButtonTemplate")
sneak:SetSize(SIZE, SIZE)
sneak:RegisterForClicks("AnyUp", "AnyDown")
sneak:RegisterForDrag("LeftButton")
sneak:SetAttribute("type", "macro")
sneak:Hide()
-- (the soft light behind it: in stealth, and breathing after a fight)
sneak.on = sneak:CreateTexture(nil, "BACKGROUND", nil, -7)
sneak.on:SetTexture(ASSETS.."glow")
sneak.on:SetBlendMode("ADD")
sneak.on:SetPoint("TOPLEFT", -14, 14)
sneak.on:SetPoint("BOTTOMRIGHT", 14, -14)
sneak.on:Hide()
sneak.call = sneak:CreateTexture(nil, "BACKGROUND", nil, -6)
sneak.call:SetTexture(ASSETS.."glow")
sneak.call:SetBlendMode("ADD")
sneak.call:SetPoint("TOPLEFT", -16, 16)
sneak.call:SetPoint("BOTTOMRIGHT", 16, -16)
sneak.call:Hide()
sneak.breathe = sneak.call:CreateAnimationGroup()
sneak.breathe:SetLooping("BOUNCE")
do
  local a = sneak.breathe:CreateAnimation("Alpha")
  a:SetFromAlpha(0.1)
  a:SetToAlpha(0.9)
  a:SetDuration(1.4)
  a:SetSmoothing("IN_OUT")
end
-- The eye (Assets\eye_stealth and eye_stealth_glow, made by eye_gen.py:
-- 32 pictures of its lids closing): open while you're seen, closed to a
-- glowing slit in stealth and while Stealth recharges, blinking now and
-- then, and as it's ready again. (Two of each, each picture fading into
-- the next.)
local EYE_COLS, EYE_ROWS, EYE_FRAMES = 8, 4, 32
sneak.eye = sneak:CreateTexture(nil, "ARTWORK", nil, 0)
sneak.eye:SetTexture(ASSETS.."eye_stealth")
sneak.eye:SetPoint("CENTER")
sneak.eye2 = sneak:CreateTexture(nil, "ARTWORK", nil, 1)
sneak.eye2:SetTexture(ASSETS.."eye_stealth")
sneak.eye2:SetAllPoints(sneak.eye)
sneak.eyeGlow = sneak:CreateTexture(nil, "OVERLAY")
sneak.eyeGlow:SetTexture(ASSETS.."eye_stealth_glow")
sneak.eyeGlow:SetBlendMode("ADD")
sneak.eyeGlow:SetAllPoints(sneak.eye)
sneak.eyeGlow2 = sneak:CreateTexture(nil, "OVERLAY")
sneak.eyeGlow2:SetTexture(ASSETS.."eye_stealth_glow")
sneak.eyeGlow2:SetBlendMode("ADD")
sneak.eyeGlow2:SetAllPoints(sneak.eye)
-- While Stealth recharges: a light running round inside the ring, like a
-- clock (the game's cooldown swipe, with a ring for a picture), a brighter
-- spark at its head. Under it a dark shadow running with it, a little
-- wider on both sides, so it shows on light ground too.
local function RingCooldown(parent)
  local cd = CreateFrame("Cooldown", nil, parent, "CooldownFrameTemplate")
  cd:SetPoint("CENTER", sneak.eye)
  cd:SetSwipeTexture(ASSETS.."eye_ring")
  cd:SetReverse(true)
  cd:SetDrawEdge(false)
  cd:SetDrawBling(false)
  cd:SetHideCountdownNumbers(true)
  return cd
end
sneak.shades = { RingCooldown(sneak), RingCooldown(sneak) }
for _, shade in ipairs(sneak.shades) do shade:SetSwipeColor(0, 0, 0, 0.55) end
-- (inside a shadow: always drawn over them)
sneak.cd = RingCooldown(sneak.shades[2])
sneak.spark = sneak.cd:CreateTexture(nil, "OVERLAY")
sneak.spark:SetTexture(ASSETS.."glow")
sneak.spark:SetBlendMode("ADD")
sneak.spark:Hide()
-- Its size: the button, the eye in the ring's hole
function sneak:Resize(size)
  self:SetSize(size, size)
  self.eye:SetSize(size * 0.78, size * 0.78)
  self.cd:SetSize(size * 0.86, size * 0.86)
  self.shades[1]:SetSize(size * 0.80, size * 0.80)
  self.shades[2]:SetSize(size * 0.92, size * 0.92)
  self.spark:SetSize(size * 0.35, size * 0.35)
end
sneak:Resize(SIZE)
do
  local highlight = sneak:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetTexture(ASSETS.."glow")
  highlight:SetBlendMode("ADD")
  highlight:SetPoint("TOPLEFT", -6, 6)
  highlight:SetPoint("BOTTOMRIGHT", 6, -6)
  highlight:SetVertexColor(1, 1, 1, 0.25)
end
-- (a flash as it's ready again)
sneak.flash = sneak:CreateTexture(nil, "OVERLAY", nil, 2)
sneak.flash:SetTexture(ASSETS.."glow")
sneak.flash:SetBlendMode("ADD")
sneak.flash:SetPoint("TOPLEFT", -8, 8)
sneak.flash:SetPoint("BOTTOMRIGHT", 8, -8)
sneak.flash:SetAlpha(0)
sneak.ready = sneak.flash:CreateAnimationGroup()
do
  local f = sneak.ready:CreateAnimation("Alpha")
  f:SetFromAlpha(0.8)
  f:SetToAlpha(0)
  f:SetDuration(0.6)
  f:SetSmoothing("OUT")
end
local function Cell(texture, f)
  local col, row = f % EYE_COLS, math.floor(f / EYE_COLS)
  texture:SetTexCoord(col / EYE_COLS, (col + 1) / EYE_COLS, row / EYE_ROWS, (row + 1) / EYE_ROWS)
end
-- (k: 0 open, 1 closed; light: the glow's strength)
local function ShowEye(k, light)
  local at = math.max(0, math.min(1, k)) * (EYE_FRAMES - 1)
  local f = math.min(math.floor(at), EYE_FRAMES - 2)
  local blend = at - f
  Cell(sneak.eye, f)
  Cell(sneak.eyeGlow, f)
  Cell(sneak.eye2, f + 1)
  Cell(sneak.eyeGlow2, f + 1)
  -- (the next picture over the first, fading in; the light shared out)
  sneak.eye2:SetAlpha(blend)
  sneak.eyeGlow:SetAlpha((light or 1) * (1 - blend))
  sneak.eyeGlow2:SetAlpha((light or 1) * blend)
end
ShowEye(0)

local function StealthColor()
  if Option("stealthColor") == "smoke" then return 0.75, 0.75, 0.8 end
  return GLOW_COLOR[1], GLOW_COLOR[2], GLOW_COLOR[3]
end

-- Stealth's recharge (start, duration), or 0, 0 (not the global cooldown;
-- nothing if the game won't tell)
local function StealthCooldown()
  local ok, start, duration = pcall(function ()
    local info = C_Spell.GetSpellCooldown(StealthName() or 1784)
    if not info then return 0, 0 end
    local s, d = info.startTime, info.duration
    if s and d and s > 0 and d > 1.5 then return s, d end
    return 0, 0
  end)
  if ok then return start, duration end
  return 0, 0
end

local callUntil = 0 -- it breathes until then, after a fight
local eyeK = 0 -- how closed the eye is (0 open, 1 closed)
local blinkAt -- a blink playing since then
local BLINK = 0.24
-- (one driver while the eye moves; idle, it's hidden)
local sneakDriver = CreateFrame("Frame")
sneakDriver:Hide()

local function UpdateSneak()
  local now = GetTime()
  local hidden = IsStealthed()
  local r, g, b = StealthColor()
  sneak.eyeGlow:SetVertexColor(r, g, b)
  sneak.eyeGlow2:SetVertexColor(r, g, b)
  sneak.on:SetVertexColor(r, g, b, 0.45)
  sneak.on:SetShown(hidden)
  -- (fading into the shadows with your unit frame)
  sneak:SetAlpha(hidden and Option("ghost") / 100 or 1)
  local start, duration = StealthCooldown()
  -- (only out of stealth: here its recharge may start as you enter it)
  local cooling = not hidden and duration > 0 and start + duration > now
  if cooling and sneak.coolStart ~= start then
    sneak.cd:SetSwipeColor(r, g, b, 0.9)
    sneak.cd:SetCooldown(start, duration)
    for _, shade in ipairs(sneak.shades) do shade:SetCooldown(start, duration) end
  elseif not cooling and sneak.coolStart then
    sneak.cd:Clear()
    for _, shade in ipairs(sneak.shades) do shade:Clear() end
    sneak.spark:Hide()
  end
  sneak.coolStart = cooling and start or nil
  sneak.coolEnd = cooling and start + duration or nil
  sneak.hidden = hidden
  sneakDriver:Show()
  local call = Option("stealthRemind") and not hidden and not cooling and now < callUntil
    and not UnitAffectingCombat("player") and not UnitIsDeadOrGhost("player")
  if call then
    sneak.call:SetVertexColor(r, g, b)
    if not sneak.breathe:IsPlaying() then
      sneak.call:Show()
      sneak.breathe:Play()
    end
  elseif sneak.breathe:IsPlaying() or sneak.call:IsShown() then
    sneak.breathe:Stop()
    sneak.call:Hide()
  end
end

-- Now and then, while it's open and nothing else goes on: a blink
local function Blink()
  if not sneak:IsVisible() or sneak.hidden or sneak.coolEnd or eyeK > 0 then return end
  blinkAt = GetTime()
  sneakDriver:Show()
end
local function NextBlink()
  C_Timer.After(5 + math.random() * 9, function ()
    Blink()
    NextBlink()
  end)
end
NextBlink()

sneakDriver:SetScript("OnUpdate", function (self, elapsed)
  local now = GetTime()
  local busy, light
  if sneak.coolEnd and now >= sneak.coolEnd then
    -- (ready again: a flash and a blink)
    sneak.coolEnd = nil
    sneak.spark:Hide()
    sneak.ready:Stop()
    sneak.ready:Play()
    blinkAt = now
    UpdateSneak()
  end
  if sneak.hidden then
    -- closing, then the slit breathing slowly
    eyeK = math.min(1, eyeK + elapsed / 0.45)
    light = 0.65 + 0.35 * math.sin(now * 1.6) ^ 2
    busy = true
  elseif sneak.coolEnd then
    -- closed while Stealth recharges; the spark running round
    eyeK = math.min(1, eyeK + elapsed / 0.3)
    light = 0.6
    local a = (now - sneak.coolStart) / (sneak.coolEnd - sneak.coolStart) * 2 * math.pi
    local radius = sneak.cd:GetWidth() * 0.44
    local r, g, b = StealthColor()
    sneak.spark:ClearAllPoints()
    sneak.spark:SetPoint("CENTER", sneak.cd, "CENTER", math.sin(a) * radius, math.cos(a) * radius)
    sneak.spark:SetVertexColor(r, g, b)
    sneak.spark:Show()
    busy = true
  else
    eyeK = math.max(0, eyeK - elapsed / 0.3)
    light = 1
    busy = eyeK > 0
  end
  local k = eyeK
  if blinkAt then
    local t = (now - blinkAt) / BLINK
    if t >= 1 or sneak.hidden then
      blinkAt = nil
    else
      k = math.max(k, math.sin(t * math.pi))
      busy = true
    end
  end
  ShowEye(k, light)
  if not busy then self:Hide() end
end)


-- What a click does: Stealth; safe, not while hidden (right click: always)
local function SetSneakAction()
  if InCombatLockdown() then
    sneakPending = true
    return
  end
  local name = StealthName() or "Stealth"
  if Option("safeStealth") then
    sneak:SetAttribute("macrotext", "/cast [btn:2] "..name.."; [nostealth] "..name)
  else
    sneak:SetAttribute("macrotext", "/cast "..name)
  end
end

-- The keys of Stealth (on the game's action bars and stance bar), sent
-- through the button while it's safe
local BARS = {
  { 25, "MULTIACTIONBAR3BUTTON" }, { 37, "MULTIACTIONBAR4BUTTON" },
  { 49, "MULTIACTIONBAR2BUTTON" }, { 61, "MULTIACTIONBAR1BUTTON" },
  { 145, "MULTIACTIONBAR5BUTTON" }, { 157, "MULTIACTIONBAR6BUTTON" }, { 169, "MULTIACTIONBAR7BUTTON" },
}
local ActionInfo = _G.GetActionInfo or (C_ActionBar and C_ActionBar.GetActionInfo)
-- ("stealth", "empty" or nil: something else)
local function SlotHas(slot)
  local kind, id = ActionInfo(slot)
  if not kind then return "empty" end
  if kind == "spell" and IsStealthSpell(id) then return "stealth" end
end
local function StealthKeys()
  local keys = {}
  local function Add(binding)
    for _, key in ipairs({ GetBindingKey(binding) }) do keys[#keys + 1] = key end
  end
  for i = 1, 12 do
    -- (the main bar turns to its stealth page while hidden: Stealth, or
    -- nothing, on both)
    local a, b = SlotHas(i), SlotHas(72 + i)
    if a and b and (a == "stealth" or b == "stealth") then Add("ACTIONBUTTON"..i) end
  end
  for _, bar in ipairs(BARS) do
    for i = 0, 11 do
      if SlotHas(bar[1] + i) == "stealth" then Add(bar[2]..(i + 1)) end
    end
  end
  for i = 1, GetNumShapeshiftForms and GetNumShapeshiftForms() or 0 do
    local _, _, _, spellID = GetShapeshiftFormInfo(i)
    if IsStealthSpell(spellID) then Add("SHAPESHIFTBUTTON"..i) end
  end
  table.sort(keys)
  return keys
end
local keysSet = ""
local function SafeKeys()
  if InCombatLockdown() then
    sneakPending = true
    return
  end
  local keys = {}
  if Option("safeStealth") and sneak.known and ActionInfo then
    local ok, found = pcall(StealthKeys)
    if ok then keys = found end
  end
  local now = table.concat(keys, " ")
  if now == keysSet then return end
  keysSet = now
  ClearOverrideBindings(sneak)
  for _, key in ipairs(keys) do SetOverrideBindingClick(sneak, false, key, "VenomStealth", "LeftButton") end
end

-- The game's stance bar, hidden while the button is shown
local stanceParent
local stanceHide = CreateFrame("Frame")
stanceHide:Hide()
local function StanceBar()
  local bar = _G.StanceBar or _G.StanceBarFrame
  if not bar then return end
  if InCombatLockdown() then
    sneakPending = true
    return
  end
  local hide = Option("stealthButton") and Option("hideStance") and sneak.known
  if hide and not stanceParent then
    stanceParent = bar:GetParent()
    bar:SetParent(stanceHide)
  elseif not hide and stanceParent then
    bar:SetParent(stanceParent)
    stanceParent = nil
  end
end

-- All of it again (an option changed, a spell learned, the end of a fight)
-- On your unit frame: at the top left of its portrait, its size and scale
-- (true); or not (no portrait, or it's wanted with the poisons)
function sneak:Dock()
  local frame = Option("stealthDock") == "frame" and PlayerUnitFrame()
  local portrait = frame and frame.portrait
  if not (portrait and portrait.IsVisible and portrait:IsVisible() and portrait:GetWidth() > 0) then
    if self.docked then
      self.docked = nil
      self:SetParent(holder)
      self:SetFrameStrata(holder:GetFrameStrata())
      self:SetScale(1)
      self:Resize(SIZE)
    end
    return false
  end
  self.docked = true
  self:SetParent(UIParent)
  -- (with the unit frame, just over its art: windows opened over the frame
  -- cover it too)
  -- (the highest of the frame and all its parts: the game raises some of
  -- them over the art, as the resting "Zzz" and the portrait's ring, and the
  -- eye went behind them)
  local function Highest(f, depth)
    local level = f:GetFrameLevel()
    if depth < 4 then
      for _, child in ipairs({ f:GetChildren() }) do
        if child.GetFrameLevel and child:GetFrameStrata() == f:GetFrameStrata() then
          level = math.max(level, Highest(child, depth + 1))
        end
      end
    end
    return level
  end
  local top = Highest(frame, 0)
  self:SetFrameStrata(frame:GetFrameStrata())
  self:SetFrameLevel(math.min(9998, top + 1))
  self:SetScale(portrait:GetEffectiveScale() / UIParent:GetEffectiveScale())
  local radius = portrait:GetWidth() / 2
  self:Resize(math.max(36, radius * 1.35))
  -- (a secure button can't be anchored to a picture: to the frame, where
  -- the portrait is in it, in the eye's own scale)
  local px, py = portrait:GetCenter()
  local ps, fs, es = portrait:GetEffectiveScale(), frame:GetEffectiveScale(), self:GetEffectiveScale()
  local x = (px * ps - frame:GetLeft() * fs) / es - radius * 0.74 * ps / es
  local y = (py * ps - frame:GetBottom() * fs) / es + radius * 0.74 * ps / es
  -- (moved with Shift + drag: where it was put, on the frame)
  local moved = VenomDB and VenomDB.eyePoint
  if moved then x, y = moved[1], moved[2] end
  self.dockFrame = frame
  self:ClearAllPoints()
  self:SetPoint("CENTER", frame, "BOTTOMLEFT", x, y)
  self:Show()
  return true
end

local function SneakApply()
  sneak.known = KnowsStealth()
  SetSneakAction()
  SafeKeys()
  StanceBar()
  UpdateSneak()
end
-- (the keys again a moment after the bars change: they change in bunches)
local keysQueued
local function QueueKeys()
  if keysQueued then return end
  keysQueued = true
  C_Timer.After(0.5, function ()
    keysQueued = nil
    SafeKeys()
  end)
end

sneak:SetScript("OnEnter", function (self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetSpellByID(1784)
  if Option("safeStealth") then
    GameTooltip:AddLine("Pressing it again while stealthed keeps you hidden. Right-click to leave stealth.", 0.7, 0.7, 0.7, true)
  end
  if not Option("locked") then
    GameTooltip:AddLine("Shift + drag to move it.", 0.7, 0.7, 0.7, true)
  end
  GameTooltip:Show()
end)
sneak:SetScript("OnLeave", function () GameTooltip:Hide() end)
-- Shift + drag: on the unit frame, the eye alone (kept where it's put,
-- on the frame); with the poisons, all the buttons
sneak:SetMovable(true)
sneak:SetScript("OnDragStart", function (self)
  if not IsShiftKeyDown() or Option("locked") or InCombatLockdown() then return end
  if self.docked then
    self.moving = true
    self:StartMoving()
  else
    holder:StartMoving()
  end
end)
sneak:SetScript("OnDragStop", function (self)
  if self.moving then
    self.moving = nil
    self:StopMovingOrSizing()
    self:SetUserPlaced(false)
    local frame = self.dockFrame
    local cx, cy = self:GetCenter()
    if frame and cx and frame:GetLeft() then
      local es, fs = self:GetEffectiveScale(), frame:GetEffectiveScale()
      VenomDB.eyePoint = { cx - frame:GetLeft() * fs / es, cy - frame:GetBottom() * fs / es }
    end
    Layout()
    return
  end
  holder:StopMovingOrSizing()
  local point, _, relative, x, y = holder:GetPoint()
  VenomDB.point = { point, relative, x, y }
end)

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function (self, event, arg1, ...)
  if event == "ADDON_LOADED" then
    if arg1 ~= "Venom" then return end
    self:UnregisterEvent("ADDON_LOADED")
    VenomDB = VenomDB or {}
    VenomDB.choice = VenomDB.choice or {}
    NameBindings()
    if VenomDB.point then
      local p = VenomDB.point
      holder:ClearAllPoints()
      holder:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    end
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("BAG_UPDATE_DELAYED")
    self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    -- (not every game has these)
    pcall(self.RegisterEvent, self, "WEAPON_ENCHANT_CHANGED")
    pcall(self.RegisterEvent, self, "REPLACE_ENCHANT")
    self:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
    self:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
    self:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
    self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    self:RegisterEvent("READY_CHECK")
    self:RegisterEvent("UPDATE_STEALTH")
    self:RegisterEvent("TRADE_SKILL_SHOW")
    pcall(self.RegisterEvent, self, "NEW_RECIPE_LEARNED")
    self:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
    self:RegisterEvent("MERCHANT_SHOW")
    self:RegisterEvent("MERCHANT_UPDATE")
    self:RegisterEvent("MERCHANT_CLOSED")
    self:RegisterEvent("SPELL_UPDATE_COOLDOWN")
    self:RegisterEvent("SPELLS_CHANGED")
    self:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
    self:RegisterEvent("UPDATE_BINDINGS")
    pcall(self.RegisterEvent, self, "UPDATE_SHAPESHIFT_FORMS")
    self:RegisterEvent("PLAYER_DEAD")
    for _, id in ipairs(POISONS) do C_Item.RequestLoadItemDataByID(id) end
    -- (an error in the options page mustn't stop the buttons)
    local ok, err = pcall(Venom.BuildOptions)
    if not ok then print("|cff7ee05aVenom|r: The options page could not be loaded: "..tostring(err)) end
  elseif event == "PLAYER_ENTERING_WORLD" then
    ScanBags()
    SetFonts()
    SneakApply()
    Layout()
    -- (again a little later: the unit frame's portrait for the eye may be
    -- made after us)
    C_Timer.After(2, Layout)
    RefreshAll(true)
    ShadowMode(true)
    Smoke(true)
    -- (a little later: the weapons are read once the world is in)
    local inside, kind = IsInInstance()
    if inside and (kind == "party" or kind == "raid") then C_Timer.After(4, Remind) end
  elseif event == "READY_CHECK" then
    Remind()
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
    -- (the list updates often while it's open: once a second at most)
    if not learnQueued then
      learnQueued = true
      C_Timer.After(1, LearnRecipes)
    end
  elseif event == "NEW_RECIPE_LEARNED" then
    -- (a poison learned at the trainer: on the shopping list at once)
    if arg1 then pcall(LearnRecipes, arg1) end
  elseif event == "MERCHANT_SHOW" then
    -- (next frame: the vendor's window opens on this event too)
    C_Timer.After(0, function ()
      UpdateShop()
      if Option("autoBuy") and shop:IsShown() then BuyUsual() end
    end)
  elseif event == "MERCHANT_UPDATE" then
    if shop:IsShown() then UpdateShop() end
  elseif event == "MERCHANT_CLOSED" then
    shop:Hide()
  elseif event == "UPDATE_STEALTH" then
    ShadowMode()
    Smoke()
    UpdateSneak()
  elseif event == "SPELL_UPDATE_COOLDOWN" or event == "PLAYER_DEAD" then
    UpdateSneak()
  elseif event == "SPELLS_CHANGED" then
    -- (Stealth learned: the button appears)
    local known = KnowsStealth()
    if known ~= sneak.known then
      SneakApply()
      Layout()
    end
  elseif event == "ACTIONBAR_SLOT_CHANGED" or event == "UPDATE_BINDINGS" or event == "UPDATE_SHAPESHIFT_FORMS" then
    QueueKeys()
  elseif event == "BAG_UPDATE_DELAYED" then
    ScanBags()
    if shop:IsShown() then UpdateShop() end
    -- (not quiet: the poison used and the weapon's new poison come together)
    RefreshAll()
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    if arg1 == MAIN or arg1 == OFF then
      Layout()
      for _, button in ipairs(buttons) do
        if button.slot == arg1 then button.has, button.on = nil, nil end
      end
      RefreshAll(true)
    end
  elseif event == "WEAPON_ENCHANT_CHANGED" or event == "UNIT_INVENTORY_CHANGED" then
    RefreshAll()
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if IS_POISON[arg1] or inBags[arg1] then
      ScanBags()
      RefreshAll(true)
    end
  elseif event == "UNIT_SPELLCAST_START" then
    -- (the swirl on the button being poisoned, for the cast's time)
    if GetTime() - clicked < 5 then
      local _, _, _, startMs, endMs = UnitCastingInfo("player")
      for _, button in ipairs(buttons) do
        if button.lastClicked and GetTime() - button.lastClicked < 5 and Readable(startMs) and startMs then
          button.cooldown:SetCooldown(startMs / 1000, (endMs - startMs) / 1000)
        end
      end
    end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    if IsVanish(select(2, ...)) then Vanished() end
  elseif event == "UNIT_SPELLCAST_STOP" then
    for _, button in ipairs(buttons) do button.cooldown:Clear() end
  elseif event == "REPLACE_ENCHANT" then
    if Option("autoReplace") and GetTime() - clicked < 5 and _G.ReplaceEnchant then
      _G.ReplaceEnchant()
      C_Timer.After(0, function () StaticPopup_Hide("REPLACE_ENCHANT") end)
    end
  elseif event == "PLAYER_REGEN_DISABLED" then
    menu:Hide()
    callUntil = 0
    UpdateSneak()
  elseif event == "PLAYER_REGEN_ENABLED" then
    lastFight = GetTime() -- (Vanish ends the fight: see Smoke)
    if sneakPending then
      sneakPending = nil
      SetSneakAction()
      SafeKeys()
      StanceBar()
    end
    -- (back to the shadows: it breathes once Stealth is ready, for a while)
    local _, duration = StealthCooldown()
    callUntil = GetTime() + 15 + duration
    UpdateSneak()
    if pending then
      pending = nil
      Layout()
      for _, button in ipairs(buttons) do SetAction(button) end
    end
  end
end)

-- (which button was clicked last, for the swirl)
for _, button in ipairs(buttons) do
  button:HookScript("PreClick", function (self, mouse)
    if mouse == "LeftButton" then
      self.lastClicked = GetTime()
      Clicked()
    end
  end)
end

local function ResetPosition()
  VenomDB.point = nil
  holder:ClearAllPoints()
  holder:SetPoint("CENTER", 0, -180)
end

-- After an option changes: the buttons again (size, layout, texts)
local function Apply()
  SneakApply()
  SetFonts()
  Layout()
  for _, button in ipairs(buttons) do UpdateLook(button) end
  ShadowMode(true)
  Smoke(true)
  UpdateShop()
end

---
-- The font list, scrolling (other addons' fonts can be many more than fit)
local function FontName(path)
  if path == "default" then return "Default" end
  for _, font in ipairs(FontList()) do
    if font[2] == path then return font[1] end
  end
  return "Default"
end
local function FontDropdown(layout, key, label, tooltip)
  local Initializer = CreateFromMixins(
    _G.ScrollBoxFactoryInitializerMixin,
    _G.SettingsElementHierarchyMixin,
    _G.SettingsSearchableElementMixin
  )
  function Initializer:Init()
    _G.ScrollBoxFactoryInitializerMixin.Init(self, "SettingsListElementTemplate")
    self.data = { name = label, tooltip = tooltip }
    self:AddSearchTags(label)
  end
  function Initializer:GetExtent()
    return 26
  end
  function Initializer:InitFrame(frame)
    frame:SetSize(280, 26)
    frame.data = self.data
    frame.Text:SetFontObject("GameFontNormal")
    frame.Text:SetText(label)
    frame.Text:SetPoint("LEFT", 37, 0)
    frame.Text:SetPoint("RIGHT", frame, "CENTER", -85, 0)
    if not frame.venomFontDropdown then
      local dropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
      dropdown:SetPoint("LEFT", frame, "CENTER", -80, 0)
      dropdown:SetPoint("RIGHT", frame, "RIGHT", -20, 0)
      dropdown:SetHeight(26)
      frame.venomFontDropdown = dropdown
    end
    local dropdown = frame.venomFontDropdown
    dropdown:Show()
    dropdown:SetupMenu(function (_, root)
      root:SetScrollMode(300)
      local fonts = { { "Default", "default" } }
      for _, font in ipairs(FontList()) do fonts[#fonts + 1] = font end
      for _, font in ipairs(fonts) do
        root:CreateRadio(font[1],
          function (value) return Option(key) == value end,
          function (value)
            VenomDB[key] = value
            Apply()
            dropdown:OverrideText(FontName(value))
          end,
          font[2])
      end
    end)
    dropdown:OverrideText(FontName(Option(key)))
  end
  function Initializer:Resetter(frame)
    if frame.venomFontDropdown then frame.venomFontDropdown:Hide() end
  end
  local initializer = CreateFromMixins(Initializer)
  initializer:Init()
  layout:AddInitializer(initializer)
end

---
-- A poison set's row: its name to type, Save and Load
local function SetRow(layout, i)
  local Initializer = CreateFromMixins(
    _G.ScrollBoxFactoryInitializerMixin,
    _G.SettingsElementHierarchyMixin,
    _G.SettingsSearchableElementMixin
  )
  function Initializer:Init()
    _G.ScrollBoxFactoryInitializerMixin.Init(self, "SettingsListElementTemplate")
    self.data = { name = "Set "..i,
      tooltip = "Enter a name, then click Save to store the poisons currently selected for both weapons. Load selects them on the buttons again (click the buttons to apply). Also available with /venom set "..i.." or a key binding." }
    self:AddSearchTags("Set "..i, "Poison sets")
  end
  function Initializer:GetExtent()
    return 30
  end
  function Initializer:InitFrame(frame)
    frame:SetSize(280, 30)
    frame.data = self.data
    frame.Text:SetFontObject("GameFontNormal")
    frame.Text:SetText("Set "..i)
    frame.Text:SetPoint("LEFT", 37, 0)
    frame.Text:SetPoint("RIGHT", frame, "CENTER", -85, 0)
    if not frame.venomSet then
      local row = {}
      row.name = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
      row.name:SetAutoFocus(false)
      row.name:SetMaxLetters(24)
      row.name:SetSize(130, 22)
      row.name:SetPoint("LEFT", frame, "CENTER", -74, 0)
      row.name:SetScript("OnEnterPressed", function (box) box:ClearFocus() end)
      row.name:SetScript("OnEscapePressed", function (box)
        box:SetText(Venom.SetName(box.set))
        box:ClearFocus()
      end)
      -- (the name kept as soon as it's typed: Save isn't needed for it)
      row.name:SetScript("OnEditFocusLost", function (box)
        Venom.RenameSet(box.set, box:GetText())
        box:SetText(Venom.SetName(box.set))
      end)
      row.save = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
      row.save:SetSize(58, 22)
      row.save:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
      row.save:SetText(SAVE or "Save")
      row.load = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
      row.load:SetSize(58, 22)
      row.load:SetPoint("LEFT", row.save, "RIGHT", 4, 0)
      row.load:SetText("Load")
      frame.venomSet = row
    end
    local row = frame.venomSet
    row.name.set = i
    row.name:SetText(Venom.SetName(i))
    row.save:SetScript("OnClick", function ()
      row.name:ClearFocus()
      Venom.SaveSet(i, row.name:GetText())
    end)
    row.load:SetScript("OnClick", function ()
      row.name:ClearFocus()
      Venom.LoadSet(i)
    end)
    for _, part in pairs(row) do part:Show() end
  end
  function Initializer:Resetter(frame)
    if frame.venomSet then
      for _, part in pairs(frame.venomSet) do part:Hide() end
    end
  end
  local initializer = CreateFromMixins(Initializer)
  initializer:Init()
  layout:AddInitializer(initializer)
end

---
-- The options page, in the game's own Settings
local category
function Venom.BuildOptions()
  local Settings = _G.Settings
  if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
  local layout
  category, layout = Settings.RegisterVerticalLayoutCategory("Venom")

  local function Setting(key, varType, name)
    return Settings.RegisterProxySetting(category, "VENOM_"..key:upper(), varType, name, DEFAULTS[key],
      function () return Option(key) end,
      function (value)
        VenomDB[key] = value
        Apply()
      end)
  end
  local function Checkbox(key, name, tooltip)
    Settings.CreateCheckbox(category, Setting(key, Settings.VarType.Boolean, name), tooltip)
  end
  local function Slider(key, name, low, high, step, tooltip, label)
    local options = Settings.CreateSliderOptions(low, high, step)
    options:SetLabelFormatter(_G.MinimalSliderWithSteppersMixin.Label.Right, label)
    Settings.CreateSlider(category, Setting(key, Settings.VarType.Number, name), options, tooltip)
  end
  local function Header(text)
    if _G.CreateSettingsListSectionHeaderInitializer then
      layout:AddInitializer(_G.CreateSettingsListSectionHeaderInitializer(text))
    end
  end
  local function Percent(value) return value.."%" end

  Header("Buttons")
  Slider("size", "Scale", 60, 200, 10, "The size of the poison buttons.", Percent)
  Slider("opacity", "Opacity", 20, 100, 5, "The opacity of the poison buttons.", Percent)
  Settings.CreateDropdown(category, Setting("visibility", Settings.VarType.String, "Visibility"), function ()
    local container = Settings.CreateControlTextContainer()
    container:Add("always", "Always", "The buttons are always shown.")
    container:Add("needed", "Only when needed",
      "A button is shown only while its weapon has no poison, when the time remaining is below the low time warning, or on mouseover.")
    return container:GetData()
  end, "When the poison buttons are shown.")
  Settings.CreateDropdown(category, Setting("layout", Settings.VarType.String, "Layout"), function ()
    local container = Settings.CreateControlTextContainer()
    container:Add("side", "Horizontal", "Main hand and off hand side by side.")
    container:Add("above", "Vertical", "Main hand above the off hand.")
    return container:GetData()
  end, "The arrangement of the main hand and off hand buttons.")
  Checkbox("locked", "Lock position", "Prevents the buttons and the Stealth eye from being moved with Shift-drag.")
  if _G.CreateSettingsButtonInitializer then
    layout:AddInitializer(_G.CreateSettingsButtonInitializer("Position", "Reset", function ()
      if not InCombatLockdown() then ResetPosition() end
    end, "Moves the buttons back to the center of the screen.", true))
  end

  Header("Text")
  Checkbox("showTime", "Time remaining", "Shows the time remaining on each weapon's poison.")
  Slider("lowTime", "Low time warning", 0, 15, 1, "The time remaining turns orange below this duration.",
    function (value) return value == 0 and "Off" or value.." min" end)
  Checkbox("showCharges", "Charges", "Shows the charges remaining on each weapon's poison.")
  Checkbox("showHand", "Hand labels", "Shows MH (main hand) and OH (off hand) on the buttons.")
  Checkbox("showCount", "Bag count", "Shows how many of each poison remain in your bags when the count is at or below the low bag count. Always shown when the low bag count is off.")
  Slider("lowCount", "Low bag count", 0, 20, 1, "The bag count is shown in orange at or below this number. When off, the count is always shown and never highlighted.",
    function (value) return value == 0 and "Off" or tostring(value) end)
  FontDropdown(layout, "font", "Font", "The font used for all text on the buttons.")
  Slider("textSize", "Text size", 50, 200, 10, "The size of all text on the buttons.", Percent)
  Settings.CreateDropdown(category, Setting("outline", Settings.VarType.String, "Text outline"), function ()
    local container = Settings.CreateControlTextContainer()
    container:Add("default", "Default")
    container:Add("none", "None")
    container:Add("OUTLINE", "Thin")
    container:Add("THICKOUTLINE", "Thick")
    return container:GetData()
  end, "The outline drawn around the text for readability on any background.")

  -- Each text on its own: font, size and position
  local function TextSection(key, name, what)
    Header(name)
    FontDropdown(layout, key.."Font", name..": font",
      "The font of the "..what..". Default uses the font selected above.")
    Slider(key.."Size", name..": size", 50, 200, 10,
      "The size of the "..what..", relative to the text size above.", Percent)
    Settings.CreateDropdown(category, Setting(key.."Pos", Settings.VarType.String, name..": position"), function ()
      local container = Settings.CreateControlTextContainer()
      container:Add("default", "Default")
      container:Add("top", "Above")
      container:Add("bottom", "Below")
      container:Add("left", "Left")
      container:Add("right", "Right")
      container:Add("center", "Center")
      container:Add("topleft", "Top left")
      container:Add("topright", "Top right")
      container:Add("bottomleft", "Bottom left")
      container:Add("bottomright", "Bottom right")
      return container:GetData()
    end, "The position of the "..what.." relative to its button.")
    Slider(key.."X", name..": horizontal offset", -30, 30, 1,
      "Fine-tunes the horizontal position of the "..what..", in pixels.", tostring)
    Slider(key.."Y", name..": vertical offset", -30, 30, 1,
      "Fine-tunes the vertical position of the "..what..", in pixels.", tostring)
  end
  TextSection("time", "Time remaining", "time remaining")
  TextSection("charges", "Charges", "charges")
  TextSection("hand", "Hand labels", "hand labels")
  TextSection("count", "Bag count", "bag count")

  Header("Alerts")
  Checkbox("warn", "Missing poison alert", "Flashes a red border around a button while its weapon has no poison applied.")
  Checkbox("remind", "Instance reminder",
    "When entering a dungeon or raid and on ready checks, shows an on-screen message listing any weapon without poison or with little time remaining. No sound is played.")
  Slider("remindTime", "Reminder threshold", 1, 30, 1, "Poisons with less time remaining than this are included in the reminder.",
    function (value) return value.." min" end)

  Header("Poison sets")
  Checkbox("useSets", "Set buttons", "Shows the poison sets above the poison list (right-click a button) so a set can be loaded with one click.")
  if _G.CreateSettingsButtonInitializer then
    for i = 1, 3 do SetRow(layout, i) end
    layout:AddInitializer(_G.CreateSettingsButtonInitializer("Key bindings", "Open", function ()
      if Settings.KEYBINDINGS_CATEGORY_ID and not InCombatLockdown() then
        Settings.OpenToCategory(Settings.KEYBINDINGS_CATEGORY_ID)
      end
    end, "Opens the game's key bindings. Under AddOns > Venom, keys can be bound to apply each weapon's poison and to load each set.", true))
  end

  Header("Applying poisons")
  Checkbox("animation", "Animation", "Plays an animation on the button when a poison is applied.")
  Settings.CreateDropdown(category, Setting("effect", Settings.VarType.String, "Animation style"), function ()
    local container = Settings.CreateControlTextContainer()
    container:Add("drip", "Drip", "The poison coats the icon and drips down, in a style unique to each poison.")
    container:Add("shine", "Blade", "A gleam of light sweeps across the blade, leaving sparkles behind.")
    container:Add("cloud", "Toxic cloud", "A cloud of toxic smoke billows around the button.")
    container:Add("burst", "Splash", "A flash and a ring burst outward, scattering droplets.")
    container:Add("boil", "Boiling", "The poison boils over the icon, with bubbles rising and popping.")
    container:Add("random", "Random", "A different animation each time.")
    return container:GetData()
  end, "The animation played when a poison is applied.")
  if _G.CreateSettingsButtonInitializer then
    layout:AddInitializer(_G.CreateSettingsButtonInitializer("Preview", "Play", function ()
      for _, button in ipairs(buttons) do
        if button:IsShown() then Drip(button, button.choice) end
      end
    end, "Plays the selected animation without using a poison.", true))
  end
  Checkbox("autoReplace", "Auto-confirm replace",
    "Automatically confirms the game's replace prompt when a poison applied through Venom replaces an existing one.")

  Header("Shopping")
  Checkbox("shop", "Shopping list",
    "At a vendor that sells poison materials, a window next to the vendor lets you choose how many of each poison to make, lists the missing materials and buys them in one click. Known recipes are read from your Poisons window.")
  Settings.CreateDropdown(category, Setting("shopStyle", Settings.VarType.String, "Window style"), function ()
    local container = Settings.CreateControlTextContainer()
    container:Add("game", "Game", "Matches the game's default windows.")
    container:Add("glass", "Glass", "Dark and minimal.")
    return container:GetData()
  end, "The style of the shopping window.")
  Checkbox("autoBuy", "Buy automatically", "Buys the missing materials as soon as the vendor window opens, without clicking Buy.")

  Header("Style")
  Checkbox("shadows", "Shadow mode", "While stealthed, the buttons fade into a dark haze, with a steel flash when you leave stealth.")
  Settings.CreateDropdown(category, Setting("smoke", Settings.VarType.String, "Smoke bomb"), function ()
    local container = Settings.CreateControlTextContainer()
    container:Add("off", "Off", "No smoke.")
    container:Add("burst", "Burst", "A smoke bomb bursts from your unit frame when you Vanish, and wisps of smoke rise from it when you enter stealth.")
    container:Add("linger", "Burst and glow", "As Burst, followed by a shimmering outline on your unit frame with drifting wisps of smoke while you remain hidden.")
    return container:GetData()
  end, "Smoke effects on your unit frame when you Vanish or enter stealth.")
  Settings.CreateDropdown(category, Setting("stealthColor", Settings.VarType.String, "Stealth glow color"), function ()
    local container = Settings.CreateControlTextContainer()
    container:Add("purple", "Purple", "A purple glow, with purple wisps.")
    container:Add("smoke", "Smoke", "A gray, smoke-like glow.")
    return container:GetData()
  end, "The color of the outline and the wisps while you are in stealth.")
  Slider("ghost", "Unit frame in stealth", 0, 100, 5, "The opacity of your unit frame while in stealth. 100% leaves it unchanged.", Percent)
  Checkbox("notes", "Poison notes", "Adds a short note about the poison to the button's tooltip.")

  Header("Stealth button")
  Checkbox("stealthButton", "Stealth button",
    "Shows a Stealth button: an eye that closes when you enter stealth. While Stealth is on cooldown, a light travels around it; when it is ready, the eye opens and blinks.")
  Settings.CreateDropdown(category, Setting("stealthDock", Settings.VarType.String, "Eye position"), function ()
    local container = Settings.CreateControlTextContainer()
    container:Add("frame", "Unit frame", "On your unit frame, at the top left of the portrait. Shift-drag the eye to move it.")
    container:Add("buttons", "With the poisons", "Beside the poison buttons.")
    return container:GetData()
  end, "Where the Stealth eye is placed.")
  if _G.CreateSettingsButtonInitializer then
    layout:AddInitializer(_G.CreateSettingsButtonInitializer("Eye on the unit frame", "Reset", function ()
      if not InCombatLockdown() then
        VenomDB.eyePoint = nil
        Layout()
      end
    end, "Moves the eye back to the top left of your portrait. Shift-drag the eye to move it.", true))
  end
  Checkbox("hideStance", "Hide the stance bar", "Hides the game's stance bar while the Stealth button is shown.")
  Checkbox("stealthRemind", "Back to the shadows",
    "After combat, the Stealth button pulses once Stealth is ready, until you enter stealth (up to 15 seconds).")
  Checkbox("safeStealth", "Safe stealth key",
    "Pressing Stealth again while stealthed does not cancel it. Applies to the Stealth button, its key binding, and Stealth keys on the game's action bars and stance bar. Right-click the Stealth button to leave stealth.")

  Settings.RegisterAddOnCategory(category)
end

SLASH_VENOM1 = "/venom"
SlashCmdList.VENOM = function (text)
  local original = text or ""
  text = original:lower()
  if text == "reset" then
    ResetPosition()
  elseif text:match("^drip") then
    -- ("/venom drip deadly": that poison's way)
    -- ("/venom drip boil": that animation)
    local kind = text:match("^drip%s+(%a+)")
    local effect
    if kind and (EFFECTS[kind] or kind == "random") then kind, effect = nil, kind end
    for _, button in ipairs(buttons) do
      if button:IsShown() then Drip(button, button.choice, kind, effect) end
    end
  elseif text:match("^set%s+%d") then
    local i = tonumber(text:match("^set%s+(%d)"))
    if i and i >= 1 and i <= 3 then Venom.LoadSet(i) end
  elseif text:match("^save%s+%d") then
    -- ("/venom save 2 PvP": with a name; the name as typed, not lowered)
    local i = tonumber(text:match("^save%s+(%d)"))
    local name = original:match("^%s*%a+%s+%d%s+(.+)$")
    if i and i >= 1 and i <= 3 then Venom.SaveSet(i, name) end
  elseif text == "help" then
    print("|cff7ee05aVenom|r: Left-click a button to apply its poison, right-click to choose another, Shift + drag to move. /venom opens the options, /venom reset moves the buttons back to the center, /venom save 1-3 [name] and /venom set 1-3 save and load poison sets.")
  elseif category and Settings.OpenToCategory and not InCombatLockdown() then
    Settings.OpenToCategory(category:GetID())
  end
end
