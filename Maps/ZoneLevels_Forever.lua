-- Maps/ZoneLevels_Forever.lua
-- Zone level ranges and fishing skill for WoW Forever's world map labels.
--
-- Forever's own tables carry no zone levels (build 1.60.1.70790: every
-- zone's UiMap and AreaTable ContentTuningID is 0, so C_Map.GetMapLevels
-- answers nothing and Blizzard's label adds no range), and the game has never
-- had fishing levels in its client data. So these are our own numbers: the
-- classic ranges. Forever may have retuned some zones; correct any entry here.
--
-- Keyed by UiMapID. lo/hi = the level range (none for cities or sanctuaries).
-- fish = the skill to fish there at all; fishMax = the skill at which no fish
-- gets away. Forever's own zones (Mount Hyjal, Zephras Isle, Riverglades,
-- Shen'dralas, Darkspear Islands) have no entry until their numbers are known.

local _, ns = ...
if not ns.BH.IS_FOREVER then return end

ns.ZoneLevels = {
    -- Kalimdor
    [1411] = { lo = 1,  hi = 10, fish = 1,   fishMax = 25 },   -- Durotar
    [1412] = { lo = 1,  hi = 10, fish = 1,   fishMax = 25 },   -- Mulgore
    [1413] = { lo = 10, hi = 25, fish = 1,   fishMax = 75 },   -- The Barrens
    [1438] = { lo = 1,  hi = 10, fish = 1,   fishMax = 25 },   -- Teldrassil
    [1439] = { lo = 10, hi = 20, fish = 1,   fishMax = 75 },   -- Darkshore
    [1440] = { lo = 18, hi = 30, fish = 55,  fishMax = 150 },  -- Ashenvale
    [1441] = { lo = 25, hi = 35, fish = 130, fishMax = 225 },  -- Thousand Needles
    [1442] = { lo = 15, hi = 27, fish = 55,  fishMax = 150 },  -- Stonetalon Mountains
    [1443] = { lo = 30, hi = 40, fish = 130, fishMax = 225 },  -- Desolace
    [1444] = { lo = 40, hi = 50, fish = 205, fishMax = 300 },  -- Feralas
    [1445] = { lo = 35, hi = 45, fish = 130, fishMax = 225 },  -- Dustwallow Marsh
    [1446] = { lo = 40, hi = 50, fish = 205, fishMax = 300 },  -- Tanaris
    [1447] = { lo = 45, hi = 55, fish = 205, fishMax = 300 },  -- Azshara
    [1448] = { lo = 48, hi = 55, fish = 205, fishMax = 300 },  -- Felwood
    [1449] = { lo = 48, hi = 55, fish = 205, fishMax = 300 },  -- Un'Goro Crater
    [1450] = {                   fish = 205, fishMax = 300 },  -- Moonglade
    [1451] = { lo = 55, hi = 60, fish = 330, fishMax = 425 },  -- Silithus
    [1452] = { lo = 55, hi = 60, fish = 330, fishMax = 425 },  -- Winterspring
    [1454] = {                   fish = 1,   fishMax = 25 },   -- Orgrimmar
    [1456] = {                   fish = 1,   fishMax = 25 },   -- Thunder Bluff
    [1457] = {                   fish = 1,   fishMax = 25 },   -- Darnassus

    -- Eastern Kingdoms
    [1416] = { lo = 30, hi = 40, fish = 130, fishMax = 225 },  -- Alterac Mountains
    [1417] = { lo = 30, hi = 40, fish = 130, fishMax = 225 },  -- Arathi Highlands
    [1418] = { lo = 35, hi = 45 },                             -- Badlands
    [1419] = { lo = 45, hi = 55 },                             -- Blasted Lands
    [1420] = { lo = 1,  hi = 10, fish = 1,   fishMax = 25 },   -- Tirisfal Glades
    [1421] = { lo = 10, hi = 20, fish = 1,   fishMax = 75 },   -- Silverpine Forest
    [1422] = { lo = 51, hi = 58, fish = 205, fishMax = 300 },  -- Western Plaguelands
    [1423] = { lo = 53, hi = 60, fish = 330, fishMax = 425 },  -- Eastern Plaguelands
    [1424] = { lo = 20, hi = 30, fish = 55,  fishMax = 150 },  -- Hillsbrad Foothills
    [1425] = { lo = 40, hi = 50, fish = 205, fishMax = 300 },  -- The Hinterlands
    [1426] = { lo = 1,  hi = 10, fish = 1,   fishMax = 25 },   -- Dun Morogh
    [1427] = { lo = 43, hi = 50 },                             -- Searing Gorge
    [1428] = { lo = 50, hi = 58, fish = 330, fishMax = 425 },  -- Burning Steppes
    [1429] = { lo = 1,  hi = 10, fish = 1,   fishMax = 25 },   -- Elwynn Forest
    [1430] = { lo = 55, hi = 60, fish = 330, fishMax = 425 },  -- Deadwind Pass
    [1431] = { lo = 18, hi = 30, fish = 55,  fishMax = 150 },  -- Duskwood
    [1432] = { lo = 10, hi = 20, fish = 1,   fishMax = 75 },   -- Loch Modan
    [1433] = { lo = 15, hi = 25, fish = 55,  fishMax = 150 },  -- Redridge Mountains
    [1434] = { lo = 30, hi = 45, fish = 130, fishMax = 225 },  -- Stranglethorn Vale
    [1435] = { lo = 35, hi = 45, fish = 130, fishMax = 225 },  -- Swamp of Sorrows
    [1436] = { lo = 10, hi = 20, fish = 1,   fishMax = 75 },   -- Westfall
    [1437] = { lo = 20, hi = 30, fish = 55,  fishMax = 150 },  -- Wetlands
    [1453] = {                   fish = 1,   fishMax = 25 },   -- Stormwind City
    [1455] = {                   fish = 1,   fishMax = 25 },   -- Ironforge
    [1458] = {                   fish = 1,   fishMax = 25 },   -- Undercity
}
