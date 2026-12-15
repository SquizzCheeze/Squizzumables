-- Reminders/StatusIcons.lua
-- Two small icons, each placed on its own (Text Reminders > Icons; 2.17,
-- suggested by Xeptor, who built both in his own copy):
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

local ticker, shownID, shownExp
local function Tick(force)
    local f = exh
    if BH.unlockMode and force ~= true then return end
    if not (BH.settings and BH.settings.exhaustionIconEnabled) then
        f:Hide()
        if ticker then ticker:Cancel(); ticker = nil end
        return
    end
    f:EnableMouse(false)
    local id, exp, dur = FindLust()
    local left = exp and (exp - GetTime()) or 0
    if not id or left <= 0 then
        f:Hide(); shownID, shownExp = nil, nil
        if ticker then ticker:Cancel(); ticker = nil end
        return
    end
    if id ~= shownID or exp ~= shownExp then
        shownID, shownExp = id, exp
        f.icon:SetTexture(C_Spell.GetSpellTexture(id))
        if dur and dur > 0 then f.cd:SetCooldown(exp - dur, dur) else f.cd:Clear() end
    end
    f.text:SetFormattedText("%d:%02d", math.floor(left / 60), math.floor(left % 60))
    f:Show()
end

function BH:UpdateExhaustionIcon(force)
    Tick(force)
    if exh:IsShown() and not ticker then ticker = C_Timer.NewTicker(0.25, Tick) end
end

do
    local watch = CreateFrame("Frame")
    watch:RegisterUnitEvent("UNIT_AURA", "player")
    watch:RegisterEvent("PLAYER_ENTERING_WORLD")
    watch:SetScript("OnEvent", function()
        if BH.settings and BH.settings.exhaustionIconEnabled and not ticker then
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
    else
        exh.text:SetText("")
        self:UpdatePetDeadIcon(true)
        self:UpdateExhaustionIcon(true)
    end
end
