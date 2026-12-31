-- Housing/EndeavourTheme.lua
-- Colours, fonts and textures for the Neighbourhood Endeavours window
-- (Housing/NeighbourhoodsWindow.lua), from the user's mockup build pack
-- (2026-12-31). Media lives in Media/Hood: Marcellus (headings) and Endeavour
-- Sans (Alegreya Sans with full-height equal-width digits), both SIL OFL with
-- their licences beside them, and the village scene in two layers (the base,
-- and the roofs and flag in white for tinting).

local _, ns = ...

local MEDIA = "Interface\\AddOns\\Squizzumables\\Media\\Hood\\"

local function hex(s)
    return {
        tonumber(s:sub(1, 2), 16) / 255,
        tonumber(s:sub(3, 4), 16) / 255,
        tonumber(s:sub(5, 6), 16) / 255,
    }
end

local Theme = {
    colors = {
        list      = hex("12302d"), -- left panel, bar background on the right, dark buttons
        inset     = hex("0d2624"), -- filter block and footer
        detail    = hex("1d4a44"), -- right panel, selected row, hovered row
        border    = hex("3a6a62"), -- search box border, bar background in the list
        dashed    = hex("6f9d93"), -- empty decor slot border
        text      = hex("f3f7ef"),
        muted     = hex("a8c7be"), -- secondary text on the left panel
        mutedOn   = hex("b5d1c9"), -- secondary text on the right panel
        accent    = hex("ffbf47"), -- Visit button, active tab, ticks
        onAccent  = hex("12302d"), -- text on the Visit button
    },

    -- Endeavour colours by English title (the only client language these
    -- names are known for; anything else takes a spare colour).
    endeavours = {
        ["Knock-off Amani"]          = hex("6fe0b0"),
        ["Consortium Consternation"] = hex("cdbaff"),
        ["Artistic Aid"]             = hex("ffa58c"),
        ["Friend of the Grummles"]   = hex("ffbf47"),
    },
    endeavourFallback = { hex("8fd0ff"), hex("f3a6d3"), hex("cfe07a"), hex("f0b98a") },
    noEndeavour = hex("b5d1c9"),

    fonts = {
        heading = MEDIA .. "Marcellus-Regular.ttf",
        body    = MEDIA .. "EndeavourSans-Regular.ttf",
        bold    = MEDIA .. "EndeavourSans-Bold.ttf",
    },

    textures = {
        sceneBase = MEDIA .. "SceneBase.tga",
        sceneTint = MEDIA .. "SceneTint.tga",
        close     = MEDIA .. "Close.tga",
        chevron   = MEDIA .. "Chevron.tga",
        check     = MEDIA .. "Check.tga",
        flat      = "Interface\\Buttons\\WHITE8X8",
    },
    -- The picture fills the top 452 of the 512 pixel rows.
    sceneTexCoord = { 0, 1, 0, 452 / 512 },
}

-- An endeavour's colour: by title where listed, else a spare one picked from
-- the initiativeID, so the same endeavour keeps its colour across sessions.
function Theme:GetEndeavourColor(title, initiativeID)
    if not title then return self.noEndeavour end
    if self.endeavours[title] then return self.endeavours[title] end
    local n = #self.endeavourFallback
    local i
    if type(initiativeID) == "number" then
        i = initiativeID % n + 1
    else
        local h = 0
        for c = 1, #title do h = (h + title:byte(c)) % n end
        i = h + 1
    end
    return self.endeavourFallback[i]
end

-- Font objects, one per style and size. The two mockup fonts have no Chinese
-- or Korean (and Marcellus no Cyrillic), and player names can use any of
-- those, so each is a font family with the game's own fonts behind it.
local GAME = {
    korean             = "Fonts\\2002.ttf",
    simplifiedchinese  = "Fonts\\ARKai_T.ttf",
    traditionalchinese = "Fonts\\blei00d.TTF",
    russian            = "Fonts\\FRIZQT___CYR.TTF",
}
local fontCache = {}
function Theme:Font(style, size)
    local key = style .. size
    if fontCache[key] then return fontCache[key] end
    local file = self.fonts[style] or self.fonts.body
    local members = {
        { alphabet = "roman", file = file, height = size, flags = "" },
        { alphabet = "korean", file = GAME.korean, height = size, flags = "" },
        { alphabet = "simplifiedchinese", file = GAME.simplifiedchinese, height = size, flags = "" },
        { alphabet = "traditionalchinese", file = GAME.traditionalchinese, height = size, flags = "" },
        -- Endeavour Sans has Cyrillic; Marcellus does not.
        { alphabet = "russian", file = style == "heading" and GAME.russian or file, height = size, flags = "" },
    }
    local f = CreateFontFamily("SquizzHood_" .. key, members)
    f:SetShadowOffset(0, 0)
    fontCache[key] = f
    return f
end

ns.EndeavourTheme = Theme
