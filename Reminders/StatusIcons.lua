-- Reminders/StatusIcons.lua
-- Small icons, each placed on its own (Text Reminders > Icons; 2.17,
-- suggested by Xeptor, who built them in their own copy):
--
--   * Pet Dead: Revive Pet's icon while your main pet is dead (Hunter) or
--     your demon is (Warlock), until it is back. The class reminder already
--     says PET DEAD in text; this is the at-a-glance version, and it shows
--     in combat. A Hunter can click it to cast Revive Pet (2.20).
--   * Ice Barrier (Mage) and Soulstone (Warlock, on yourself), 2.20: shown
--     while the buff is missing and the spell is ready; click to cast.
--     Xeptor's design, rebuilt here.
--   * Exhaustion: the lust debuff (Sated, Exhaustion, Temporal Displacement
--     and the rest) with a countdown, so you can see when Bloodlust or
--     Heroism will work on you again. Information only. The debuffs are
--     NeverSecret, so the timer reads in combat too.
--   * Lust emblem (2.18): your faction's emblem with the 40-second haste
--     buff's time left, read off the same debuff. See its section below.
--
-- Plain frames, positioned through POSITION_PAIRS and Edit Mode
-- (MOVABLE_FRAMES) like the battle res counter, scaled through SCALED_FRAMES.
-- Off by default.

local addonName, ns = ...
local BH = ns.BH

local SIZE = 40

-- Masque (optional): skin the square icons, one group each, so each can
-- take its own skin. Not the lust emblem, which is a picture, not an icon.
local Masque = LibStub and LibStub("Masque", true)
local function SkinIcon(f, name)
    if not Masque then return end
    local group = Masque:Group("Squizzumables", name)
    group:AddButton(f, { Icon = f.icon, Cooldown = f.cd, Normal = false }, "Item", true)
    f.bg:Hide()
end

-- The lust debuffs, the same list the Kelerts lust alert uses.
local LUST_DEBUFFS = { 57723, 57724, 80354, 95809, 160455, 264689, 390435 }
local REVIVE_PET = 982
local SAMPLE_LUST = 57724

local function MakeIcon(globalName, field, posFn)
    local f = CreateFrame("Button", globalName, UIParent)   -- a Button for Masque; never clickable itself
    f:SetSize(SIZE, SIZE)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(false)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if InCombatLockdown() then return end
        if BH.unlockMode then BH:GridStartMoving(self) end
    end)
    f:SetScript("OnDragStop", function(self)
        BH:GridStopMoving(self)
        BH[posFn](BH)
    end)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 0, 0, 1)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetPoint("TOPLEFT", 1, -1)
    f.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f:Hide()
    BH[field] = f
    return f
end

-- Clicking in combat ---------------------------------------------------------
-- WoW will not let addon code show, hide or move a secure (spell-casting)
-- button in combat. So the click spot is a separate SecureActionButton,
-- placed over the icon before combat and shown for the WHOLE fight by a
-- state driver. The icon on top is a plain frame, which may change in
-- combat: full alpha when needed, and the icon's own "not needed" opacity
-- otherwise (0% by default, user decision 2026-12-21; Xeptor's copy used a
-- fixed 35%). At 0% the spot is invisible but still casts, which is the
-- price of being able to click it mid-fight.
--
-- Not anchored to the icon: anchoring a secure frame to a frame makes that
-- frame protected in combat, and the icon must stay free to change. It is
-- PLACED at the icon's position instead, re-measured out of combat.
--
-- Out of combat the icon (and its click spot) shows only when needed.

local inCombat = InCombatLockdown()
local clickIcons = {}

local function IdleAlpha(icon)
    local v = tonumber(BH.settings and BH.settings[icon.idleAlphaKey]) or 0
    return math.max(0, math.min(1, v))
end

-- Shows the icon or not. While armed in combat it always shows, at full
-- alpha when needed and the idle opacity when not.
local function SetReminderShown(icon, needed)
    icon.reminderNeeded = needed and true or false
    if icon.clickSpot and icon.clickArmed and inCombat then
        icon:SetAlpha(icon.reminderNeeded and 1 or IdleAlpha(icon))
        icon:Show()
    else
        icon:SetAlpha(1)
        icon:SetShown(icon.reminderNeeded)
    end
end

-- Out of combat only: place the click spot over the icon and arm (or
-- disarm) the combat state driver.
local function SyncClickSpot(icon)
    local b = icon.clickSpot
    if not b or InCombatLockdown() then return end
    local s = BH.settings or {}
    local x, y = icon:GetCenter()
    if not (s[icon.enabledKey] == true and icon.canClick() and not BH.unlockMode and x and y) then
        if icon.driverOn then UnregisterStateDriver(b, "visibility"); icon.driverOn = false end
        icon.clickArmed = false
        b:Hide()
        return
    end
    -- GetCenter and GetWidth are in the icon's own (scaled) space.
    local ratio = icon:GetEffectiveScale() / UIParent:GetEffectiveScale()
    -- Only when something changed: this runs four times a second.
    local px, py = x * ratio, y * ratio
    local w, h = icon:GetWidth() * ratio, icon:GetHeight() * ratio
    if px ~= icon.spotX or py ~= icon.spotY or w ~= icon.spotW or h ~= icon.spotH then
        icon.spotX, icon.spotY, icon.spotW, icon.spotH = px, py, w, h
        b:ClearAllPoints()
        b:SetPoint("CENTER", UIParent, "BOTTOMLEFT", px, py)
        b:SetSize(w, h)
    end
    local spell = C_Spell.GetSpellName(icon.spellID) or icon.spellID   -- by name: Forever casts the highest rank
    if b:GetAttribute("spell") ~= spell then b:SetAttribute("spell", spell) end
    -- "[combat] show" with NO out-of-combat clause: a visibility driver
    -- re-applies its value every 0.2s (SecureStateDriver.lua resolveDriver
    -- calls Hide() each pass, changed or not), so "; hide" fought the
    -- SetShown below and the spot flickered under the cursor out of combat:
    -- lost clicks, and the player hover highlight flashing (2.20). A nil
    -- result leaves visibility alone; PLAYER_REGEN_ENABLED re-syncs it.
    if not icon.driverOn then
        RegisterStateDriver(b, "visibility", "[combat] show")
        icon.driverOn = true
    end
    icon.clickArmed = true
    b:SetShown(icon:IsShown() and icon.reminderNeeded == true)
end

-- spellID: what a click casts. canClick: whether this character may (class,
-- spell known). The spot is created once, out of combat, at file load.
local function AddClickSpot(icon, spellID, selfCast, enabledKey, idleAlphaKey, canClick)
    local b = CreateFrame("Button", icon:GetName() .. "Click", UIParent, "SecureActionButtonTemplate")
    b:SetFrameStrata("HIGH")
    b:SetFrameLevel(icon:GetFrameLevel() + 20)
    b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    b:SetAttribute("type", "spell")
    if selfCast then b:SetAttribute("unit", "player") end
    b:Hide()
    icon.clickSpot, icon.spellID = b, spellID
    icon.enabledKey, icon.idleAlphaKey, icon.canClick = enabledKey, idleAlphaKey, canClick
    icon:HookScript("OnShow", SyncClickSpot)
    icon:HookScript("OnHide", SyncClickSpot)
    clickIcons[#clickIcons + 1] = icon
end

-- One watcher for all of them: own combat flag (InCombatLockdown is still
-- false while PLAYER_REGEN_DISABLED runs), and a light out-of-combat re-sync
-- that follows moves, scale changes and Edit Mode.
do
    local watch = CreateFrame("Frame")
    watch:RegisterEvent("PLAYER_REGEN_DISABLED")
    watch:RegisterEvent("PLAYER_REGEN_ENABLED")
    watch:SetScript("OnEvent", function(_, event)
        inCombat = event == "PLAYER_REGEN_DISABLED"
        for _, icon in ipairs(clickIcons) do
            if not inCombat then SyncClickSpot(icon) end
            if not BH.unlockMode then
                SetReminderShown(icon, icon.reminderNeeded)
                if icon.refresh then icon.refresh() end   -- the buff icons' combat sensor
            end
        end
    end)
    C_Timer.NewTicker(0.25, function()
        if inCombat then return end
        for _, icon in ipairs(clickIcons) do SyncClickSpot(icon) end
    end)
end

-- Pet Dead ---------------------------------------------------------------------

local petDead = MakeIcon("SquizzumablesPetDeadIcon", "petDeadIconFrame", "SavePetDeadIconPosition")
petDead.icon:SetTexture(C_Spell.GetSpellTexture(REVIVE_PET))
petDead.icon:SetVertexColor(1, 0.35, 0.35)
SkinIcon(petDead, "Pet Dead")

local _, myClass = UnitClass("player")
local petClass = myClass == "HUNTER" or myClass == "WARLOCK"

-- Only a Hunter's icon casts (Revive Pet). A Warlock's dead demon has five
-- possible summons, so theirs stays information only.
AddClickSpot(petDead, REVIVE_PET, false, "petDeadIconEnabled", "petDeadIconIdleAlpha", function()
    return myClass == "HUNTER" and BH.PlayerKnowsSpell(REVIVE_PET)
end)

local function PetIsDead()
    if not UnitExists("pet") then return false end
    local dead = UnitIsDead("pet")
    if BH.Secrets.IsSecret(dead) then return false end
    return dead and true or false
end

function BH:UpdatePetDeadIcon(force)
    local f = self.petDeadIconFrame
    if not f then return end
    if self.unlockMode and not force then return end   -- Edit Mode shows it as a sample
    f:EnableMouse(false)
    local s = self.settings or {}
    SetReminderShown(f, petClass and s.petDeadIconEnabled == true and PetIsDead()
        and not UnitIsDeadOrGhost("player"))
end

-- Ice Barrier and Soulstone --------------------------------------------------
-- The buff is checked under every rank on Forever (BH.SPELL_RANKS), or the
-- icon would keep asking while a higher-rank barrier is up.
--
-- In combat our own buffs are secret: GetUnitAuraBySpellID answers nil, so a
-- barrier cast mid-fight read as missing and the icon stayed lit (Xeptor,
-- 2.20). The buff is then read by a SENSOR, the technique SquizzFrames'
-- Party Cooldowns uses: a hidden AuraContainer whose one group admits only
-- this buff, with a 50000px element stride. With the buff up the container
-- reaches across the screen, so IsMouseOver over a huge vertical band says
-- "up". That answer is secret and is never read here, only handed to
-- SetAlphaFromBoolean. With the cursor outside the game window the reading
-- is "down", which lights the icon: the old behaviour, never worse.

local SENSOR_STRIDE = 50000
local sensorHost

local function InitSensorButton(button)
    -- initializeFrame is the only window where calls on an aura button are
    -- always legal. Tiny and blind to the mouse: only the stride counts.
    pcall(button.SetSize, button, 1, 1)
    pcall(button.SetMouseClickEnabled, button, false)
    pcall(button.SetMouseMotionEnabled, button, false)
end

local function NewBuffSensor(ranks)
    if not sensorHost then
        sensorHost = CreateFrame("Frame", nil, UIParent)
        sensorHost:SetSize(1, 1)
        sensorHost:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    end
    local ok, c = pcall(CreateFrame, "AuraContainer", nil, sensorHost, "CustomAuraContainerTemplate")
    if not ok or not c then return nil end
    -- Just off the left edge: empty, it is a sliver no cursor reaches.
    c:SetSize(1, 1)
    c:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -20, 0)
    pcall(c.EnableMouse, c, false)
    local set = {}
    for _, id in ipairs(ranks) do set[id] = true end
    local okG = pcall(c.AddAuraGroup, c, "buff", "HELPFUL", {
        maxFrameCount = 1,
        candidateFilters = { includeSpellIDs = set },
        initializeFrame = InitSensorButton,
        layout = { elementWidth = SENSOR_STRIDE, elementHeight = 1, elementSpacing = 0, lineSpacing = 0 },
    })
    if not okG then return nil end
    c:SetUnit("player")   -- last: earlier leaves UNIT_AURA unregistered
    pcall(c.UpdateAllAuras, c)
    return c
end

local function SelfBuffIcon(globalName, field, posFn, spellID, class, key, maskName, xOffset)
    local f = MakeIcon(globalName, field, posFn)
    f:SetPoint("CENTER", UIParent, "CENTER", xOffset, -160)
    f.icon:SetTexture(C_Spell.GetSpellTexture(spellID))
    -- Cooldown swipe and countdown (2.21). In combat the cooldown is secret,
    -- so the icon cannot tell it is not ready and lights up anyway; the
    -- countdown says why a click does nothing. Fed a duration object, which
    -- the engine counts down itself, secret or not. Created before SkinIcon
    -- so Masque skins it too.
    f.cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    f.cd:SetAllPoints(f.icon)
    f.cd:SetDrawEdge(false)
    f.cd:SetHideCountdownNumbers(false)
    SkinIcon(f, maskName)
    local ranks = BH.SPELL_RANKS and BH.SPELL_RANKS[spellID] or { spellID }
    local function Known() return myClass == class and BH.PlayerKnowsSpell(spellID) end
    AddClickSpot(f, spellID, true, key .. "Enabled", key .. "IdleAlpha", Known)
    local sensor = myClass == class and NewBuffSensor(ranks) or nil
    local function ShowCooldown(on)
        local durObj
        if on and C_Spell.GetSpellCooldownDuration then
            local ok, d = pcall(C_Spell.GetSpellCooldownDuration, BH.HighestKnownRank(spellID), true)   -- true: not the GCD
            if ok then durObj = d end
        end
        if durObj and f.cd.SetCooldownFromDurationObject then
            f.cd:SetCooldownFromDurationObject(durObj)
        else
            f.cd:Clear()
        end
    end
    local function Update(force)
        if BH.unlockMode and not force then return end
        f:EnableMouse(false)
        local s = BH.settings or {}
        -- With the countdown on, the icon also shows while the spell is
        -- cooling down (out of combat), counting down to ready.
        local cdText = s[key .. "Cooldown"] ~= false
        local wanted = s[key .. "Enabled"] == true and Known()
            and not UnitIsDeadOrGhost("player") and (cdText or BH.SpellIsReady(spellID))
        ShowCooldown(wanted and cdText)
        local hasBuff = wanted and BH.UnitHasBuff("player", ranks)
        -- In combat a missing buff may only be unreadable: let the sensor
        -- decide the alpha, engine-side.
        if wanted and not hasBuff and inCombat and f.clickArmed and sensor and f.SetAlphaFromBoolean then
            SetReminderShown(f, true)
            local ok, up = pcall(sensor.IsMouseOver, sensor, 1e5, -1e5, 0, 0)
            if ok then f:SetAlphaFromBoolean(up, IdleAlpha(f), 1) end
            return
        end
        SetReminderShown(f, wanted and not hasBuff)
    end
    f.refresh = Update
    if myClass == class then
        local watch = CreateFrame("Frame")
        watch:RegisterUnitEvent("UNIT_AURA", "player")
        for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "SPELL_UPDATE_COOLDOWN", "SPELLS_CHANGED",
                                 "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
            watch:RegisterEvent(event)
        end
        watch:SetScript("OnEvent", function(_, event)
            Update()
            -- The sensor lays itself out after the same UNIT_AURA: look again.
            if event == "UNIT_AURA" and inCombat then C_Timer.After(0.1, function() Update() end) end
        end)
        -- A cooldown running out fires nothing reliable, so look again now and then.
        C_Timer.NewTicker(1, function() Update() end)
    end
    return Update
end

local UpdateIce = SelfBuffIcon("SquizzumablesIceBarrierIcon", "iceBarrierIconFrame", "SaveIceBarrierIconPosition",
    11426, "MAGE", "iceBarrierIcon", "Ice Barrier", 55)
local UpdateSoul = SelfBuffIcon("SquizzumablesSoulstoneIcon", "soulstoneIconFrame", "SaveSoulstoneIconPosition",
    20707, "WARLOCK", "soulstoneIcon", "Soulstone", 110)
function BH:UpdateIceBarrierIcon(force) UpdateIce(force) end
function BH:UpdateSoulstoneIcon(force) UpdateSoul(force) end

do
    local watch = CreateFrame("Frame")
    if petClass then
        watch:RegisterUnitEvent("UNIT_HEALTH", "pet")
        watch:RegisterUnitEvent("UNIT_FLAGS", "pet")
        watch:RegisterEvent("UNIT_PET")
        watch:RegisterEvent("PLAYER_DEAD")
        watch:RegisterEvent("PLAYER_UNGHOST")
        watch:RegisterEvent("PLAYER_ALIVE")
    end
    watch:RegisterEvent("PLAYER_ENTERING_WORLD")
    local last
    watch:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_PET" and unit ~= "player" then return end
        local state = PetIsDead()
        if event ~= "PLAYER_ENTERING_WORLD" and state == last then return end
        last = state
        BH:UpdatePetDeadIcon()
    end)
end

-- Exhaustion -------------------------------------------------------------------

local exh = MakeIcon("SquizzumablesExhaustionIcon", "exhaustionIconFrame", "SaveExhaustionIconPosition")
exh.icon:SetTexture(C_Spell.GetSpellTexture(SAMPLE_LUST))
exh.cd = CreateFrame("Cooldown", nil, exh, "CooldownFrameTemplate")
exh.cd:SetAllPoints(exh.icon)
exh.cd:SetDrawEdge(false)
exh.cd:SetHideCountdownNumbers(true)
SkinIcon(exh, "Exhaustion")
-- The countdown on its own frame above the cooldown swipe, which otherwise
-- draws over it (Xeptor, 2.20).
exh.textLayer = CreateFrame("Frame", nil, exh)
exh.textLayer:SetAllPoints(exh)
exh.textLayer:SetFrameLevel(exh.cd:GetFrameLevel() + 5)
exh.text = exh.textLayer:CreateFontString(nil, "OVERLAY")
exh.text:SetFont("Fonts\\FRIZQT__.TTF", 13, "OUTLINE")
exh.text:SetPoint("CENTER", exh, "CENTER", 0, 0)
exh.text:SetTextColor(1, 1, 1)

-- The lust debuff on you: its spell ID, expiry and duration, or nil.
local function FindLust()
    if BH.IS_FOREVER then return nil end
    for _, id in ipairs(LUST_DEBUFFS) do
        local aura = BH.Secrets.GetAuraBySpellID("player", id)
        if aura and not BH.Secrets.IsSecret(aura) then
            local exp = BH.Secrets.SafeNumber(aura.expirationTime, nil)
            local dur = BH.Secrets.SafeNumber(aura.duration, nil)
            if exp and exp > 0 then return id, exp, dur end
        end
    end
end

-- Lust emblem -----------------------------------------------------------------
-- Your faction's emblem with the haste buff's remaining 40 seconds (2.18,
-- suggested by Xeptor, who built it as XeptHeldentum). The countdown is
-- measured from the lust DEBUFF, not the buff: every lust (Bloodlust,
-- Heroism, Time Warp, Primal Rage, Fury of the Aspects, drums) lands its
-- debuff at the same moment as its 40-second buff, and the debuffs are
-- NeverSecret while the buffs' secrecy is unmeasured, so this reads in combat
-- for certain and needs no buff list. Applied = expiry - duration.

local LUST_BUFF = 40

local lust = MakeIcon("SquizzumablesLustIcon", "lustIconFrame", "SaveLustIconPosition")
lust:SetSize(64, 64)
lust.bg:Hide()
lust.icon:ClearAllPoints()
lust.icon:SetAllPoints()
lust.icon:SetTexCoord(0, 1, 0, 1)
-- Opacity (lustIconAlpha, 0.1-1.0), plain alpha blending. 2.18 brightened
-- above 100% with extra ADD-blended copies; Xeptor found that washed out the
-- faction colours, and their plain version was adopted in 2.20 (user
-- decision 2026-12-21). A saved value above 1 just reads as 100%.
lust.layers = { lust.icon }
lust.icon:SetBlendMode("BLEND")
local function ApplyLustAlpha()
    local v = tonumber(BH.settings and BH.settings.lustIconAlpha) or 1.0
    lust.icon:SetAlpha(math.max(0.1, math.min(1, v)))
end
BH.ApplyLustIconAlpha = ApplyLustAlpha

lust.text = lust:CreateFontString(nil, "OVERLAY")
lust.text:SetFont("Fonts\\FRIZQT__.TTF", 18, "OUTLINE")
lust.text:SetPoint("CENTER", lust, "CENTER", 0, 0)
lust.text:SetTextColor(1, 1, 1)

-- The emblem art (lustIconStyle). The chosen style first, then the others in
-- STYLE_ORDER, then the lust spell's own icon for a character with no faction
-- (unaligned Pandaren). A missing atlas fails silently, hence GetAtlasInfo.
-- Every name is from the live UI source; how each looks can only be judged in
-- game, which is why it is a choice.
local EMBLEM_STYLES = {
    -- Xeptor's set (2.20): "crest" is the PlusManz art (Classic Emblem in
    -- 2.18, folded into it and now the default, user decision 2026-12-21),
    -- and the 2.18 crest lives on as "journal".
    crest    = { file = true, Alliance = "Interface\\FriendsFrame\\PlusManz-Alliance", Horde = "Interface\\FriendsFrame\\PlusManz-Horde" },
    journal  = { Alliance = "MountJournalIcons-Alliance", Horde = "MountJournalIcons-Horde" },
    pvp      = { Alliance = "UI-HUD-UnitFrame-Player-PVP-AllianceIcon", Horde = "UI-HUD-UnitFrame-Player-PVP-HordeIcon" },
    portrait = { Alliance = "QuestPortraitIcon-Alliance", Horde = "QuestPortraitIcon-Horde" },
}
local STYLE_ORDER = { "crest", "journal", "pvp", "portrait" }   -- crest: the default
BH.LUST_EMBLEM_STYLES = {
    { text = "Faction Crest",  value = "crest" },
    { text = "PvP Badge",      value = "pvp" },
    { text = "Quest Portrait", value = "portrait" },
    { text = "Mount Journal Crest", value = "journal" },
}
local function EmblemArt()
    local faction = UnitFactionGroup("player")
    if faction ~= "Alliance" and faction ~= "Horde" then
        return "file", C_Spell.GetSpellTexture(2825)
    end
    -- "classic" was the same art as "crest" now, and is no longer offered:
    -- move a saved one over so the dropdown shows what is drawn. Safe to
    -- repeat, since nothing can choose "classic" any more.
    if BH.settings and BH.settings.lustIconStyle == "classic" then BH.settings.lustIconStyle = "crest" end
    local order = { BH.settings and BH.settings.lustIconStyle }
    for _, k in ipairs(STYLE_ORDER) do order[#order + 1] = k end
    for _, k in ipairs(order) do
        local st = EMBLEM_STYLES[k]
        local art = st and st[faction]
        if art then
            if st.file then return "file", art end
            if C_Texture.GetAtlasInfo(art) then return "atlas", art end
        end
    end
    return "file", C_Spell.GetSpellTexture(2825)
end
local function DressEmblem()
    local kind, art = EmblemArt()
    for _, t in ipairs(lust.layers) do
        -- SetAtlas leaves its crop behind on the texture, so a file picked
        -- after an atlas came out cropped until reset (Xeptor, 2.20).
        if kind == "atlas" then t:SetAtlas(art) else t:SetTexture(art); t:SetTexCoord(0, 1, 0, 1) end
    end
    ApplyLustAlpha()
end
BH.DressLustEmblem = DressEmblem
DressEmblem()

local ticker, shownID, shownExp
local function Tick(force)
    if BH.unlockMode and force ~= true then return end
    local s = BH.settings or {}
    local wantExh, wantLust = s.exhaustionIconEnabled == true, s.lustIconEnabled == true
    local id, exp, dur
    if wantExh or wantLust then id, exp, dur = FindLust() end
    local now = GetTime()

    local left = exp and (exp - now) or 0
    if wantExh and id and left > 0 then
        exh:EnableMouse(false)
        if id ~= shownID or exp ~= shownExp then
            shownID, shownExp = id, exp
            exh.icon:SetTexture(C_Spell.GetSpellTexture(id))
            if dur and dur > 0 then exh.cd:SetCooldown(exp - dur, dur) else exh.cd:Clear() end
        end
        exh.text:SetFormattedText("%d:%02d", math.floor(left / 60), math.floor(left % 60))
        exh:Show()
    else
        exh:Hide(); shownID, shownExp = nil, nil
    end

    local buffLeft = (exp and dur and dur > 0) and (exp - dur + LUST_BUFF - now) or 0
    if wantLust and id and buffLeft > 0 then
        lust:EnableMouse(false)
        lust.text:SetFormattedText("%d:%02d", math.floor(buffLeft / 60), math.floor(buffLeft % 60))
        lust:Show()
    else
        lust:Hide()
    end

    if not (exh:IsShown() or lust:IsShown()) and ticker then ticker:Cancel(); ticker = nil end
end

function BH:UpdateExhaustionIcon(force)
    Tick(force)
    if (exh:IsShown() or lust:IsShown()) and not ticker then ticker = C_Timer.NewTicker(0.25, Tick) end
end
BH.UpdateLustIcon = BH.UpdateExhaustionIcon

do
    local watch = CreateFrame("Frame")
    watch:RegisterUnitEvent("UNIT_AURA", "player")
    watch:RegisterEvent("PLAYER_ENTERING_WORLD")
    watch:RegisterEvent("NEUTRAL_FACTION_SELECT_RESULT")   -- a Pandaren picking a side
    watch:SetScript("OnEvent", function(_, event)
        if event ~= "UNIT_AURA" then DressEmblem() end
        local s = BH.settings
        if s and (s.exhaustionIconEnabled or s.lustIconEnabled) and not ticker then
            BH:UpdateExhaustionIcon()
        end
    end)
end

-- Edit Mode -------------------------------------------------------------------

-- Samples while frames are unlocked; MOVABLE_FRAMES shows and hides the
-- frames themselves. Called from BH:SetUnlockMode's preview pass.
function BH:StatusIconsPreview(on)
    if on then
        exh.icon:SetTexture(C_Spell.GetSpellTexture(SAMPLE_LUST))
        exh.cd:Clear()
        exh.text:SetText("9:42")
        shownID, shownExp = nil, nil
        DressEmblem()
        lust.text:SetText("0:39")
    else
        exh.text:SetText("")
        lust.text:SetText("")
        self:UpdatePetDeadIcon(true)
        self:UpdateIceBarrierIcon(true)
        self:UpdateSoulstoneIcon(true)
        self:UpdateExhaustionIcon(true)
    end
end
