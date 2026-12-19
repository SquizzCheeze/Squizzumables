-- Reminders/StatusIcons.lua
-- Two small icons, each placed on its own (Text Reminders > Icons; 2.17,
-- suggested by Xeptor, who built both in their own copy):
--
--   * Pet Dead: Revive Pet's icon while your main pet is dead (Hunter) or
--     your demon is (Warlock), until it is back. The class reminder already
--     says PET DEAD in text; this is the at-a-glance version, and it shows
--     in combat. Not clickable: a secure button cannot appear mid-fight,
--     and the Revive Pet reminder button covers out of combat.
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

-- The lust debuffs, the same list the Kelerts lust alert uses.
local LUST_DEBUFFS = { 57723, 57724, 80354, 95809, 160455, 264689, 390435 }
local REVIVE_PET = 982
local SAMPLE_LUST = 57724

local function MakeIcon(globalName, field, posFn)
    local f = CreateFrame("Frame", globalName, UIParent)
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

-- Pet Dead ---------------------------------------------------------------------

local petDead = MakeIcon("SquizzumablesPetDeadIcon", "petDeadIconFrame", "SavePetDeadIconPosition")
petDead.icon:SetTexture(C_Spell.GetSpellTexture(REVIVE_PET))
petDead.icon:SetVertexColor(1, 0.35, 0.35)

local _, myClass = UnitClass("player")
local petClass = myClass == "HUNTER" or myClass == "WARLOCK"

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
    f:SetShown(petClass and s.petDeadIconEnabled == true and PetIsDead()
        and not UnitIsDeadOrGhost("player"))
end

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
exh.text = exh:CreateFontString(nil, "OVERLAY")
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
-- Opacity / brightness (lustIconAlpha, 0.1-3.0). Up to 1.0 it is plain
-- opacity. Blizzard's emblem art is a muted, dark red or blue, so beyond that
-- the extra copies are drawn with ADD blending: each one brightens the emblem
-- rather than stacking more of the same dark colour (stacking was tried first
-- and 300% still looked faint, user report 2026-12-19).
lust.layers = { lust.icon }
for i = 2, 3 do
    local t = lust:CreateTexture(nil, "ARTWORK", nil, i)
    t:SetAllPoints()
    t:SetBlendMode("ADD")
    t:Hide()
    lust.layers[i] = t
end
local function ApplyLustAlpha()
    local v = tonumber(BH.settings and BH.settings.lustIconAlpha) or 1.0
    v = math.max(0.1, math.min(3, v))
    for i, t in ipairs(lust.layers) do
        local a = math.max(0, math.min(1, v - (i - 1)))
        t:SetAlpha(a)
        t:SetShown(i == 1 or a > 0)
    end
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
    crest    = { Alliance = "MountJournalIcons-Alliance", Horde = "MountJournalIcons-Horde" },
    pvp      = { Alliance = "UI-HUD-UnitFrame-Player-PVP-AllianceIcon", Horde = "UI-HUD-UnitFrame-Player-PVP-HordeIcon" },
    portrait = { Alliance = "QuestPortraitIcon-Alliance", Horde = "QuestPortraitIcon-Horde" },
    classic  = { file = true, Alliance = "Interface\\FriendsFrame\\PlusManz-Alliance", Horde = "Interface\\FriendsFrame\\PlusManz-Horde" },
}
local STYLE_ORDER = { "classic", "crest", "pvp", "portrait" }   -- classic: the default (user pick 2026-12-19)
BH.LUST_EMBLEM_STYLES = {
    { text = "Faction Crest",  value = "crest" },
    { text = "PvP Badge",      value = "pvp" },
    { text = "Quest Portrait", value = "portrait" },
    { text = "Classic Emblem", value = "classic" },
}
local function EmblemArt()
    local faction = UnitFactionGroup("player")
    if faction ~= "Alliance" and faction ~= "Horde" then
        return "file", C_Spell.GetSpellTexture(2825)
    end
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
        if kind == "atlas" then t:SetAtlas(art) else t:SetTexture(art) end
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
        self:UpdateExhaustionIcon(true)
    end
end
