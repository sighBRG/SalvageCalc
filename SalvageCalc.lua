local ADDON_NAME, NS = ...
ADDON_NAME = ADDON_NAME or "SalvageCalc"
NS = NS or {}

BINDING_HEADER_SALVAGECALC = "SalvageCalc"
_G["BINDING_NAME_CLICK SalvageCalcDEActionBtn:LeftButton"] = "Disenchant Next"
_G["BINDING_NAME_CLICK SalvageCalcBuyNextBtn:LeftButton"] = "Buy Next (Buy Queue)"
BINDING_NAME_SALVAGECALC_TOGGLE_DEQUEUE = "Toggle DE Queue"
BINDING_NAME_SALVAGECALC_TOGGLE_MAIN = "Toggle SalvageCalc"
BINDING_NAME_SALVAGECALC_TOGGLE_BUYQUEUE = "Toggle Buy Queue"
BINDING_NAME_SALVAGECALC_TOGGLE_DASHBOARD = "Toggle Dashboard"

local ADDON_VERSION = "1.8.4"
local SESSION_TARGET = 200
local AH_CUT_MULTIPLIER = 0.95
local DEFAULT_SALVAGER_BONUS = 0.5
local MIN_UI_SCALE = 0.75
local MAX_UI_SCALE = 2.00
local MIN_OPACITY = 0.30
local MAX_OPACITY = 1.00
local FALLBACK_ICON = 134400 -- Interface\Icons\INV_Misc_QuestionMark
local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

-------------------------------------------------------------------------------
-- Defaults & SavedVariables
-------------------------------------------------------------------------------
local DEFAULTS = {
    targetProfitSilver = 20,
    salvagerActive = true,
    salvagerBonus = DEFAULT_SALVAGER_BONUS,
    cachedMailCount = 0,
    overrides = {},
    drawerOpen = false,
    position = nil,
    uiScale = 1.0,
    deBlacklist = {},
    deSkipSoulbound = true,
    deRequireSalvagerBuff = true,
    dePosition = nil,
    enableTooltips = true,
    separateTooltipBox = true,
    windowOpacity = 0.95,
    showMinimapButton = true,
    minimapAngle = 220,
    buyIncludeWeapons = false,
    conservativeMode = false,
    useLearnedEV = false,
    learnedEVMinSamples = 25
}

local db
local livePrices = {} -- [itemID] = copper price from Auctionator
local currentBagCount = 0
local isMailboxOpen = false
local auctionatorRegistered = false
local pendingItemRefresh = false

-------------------------------------------------------------------------------
-- Static Data: Enchanting Materials & Disenchant Brackets
-------------------------------------------------------------------------------
local MATERIALS = { -- Dust
{
    id = 11083,
    name = "Soul Dust",
    category = "Dust"
}, {
    id = 11137,
    name = "Vision Dust",
    category = "Dust"
}, {
    id = 11176,
    name = "Dream Dust",
    category = "Dust"
}, {
    id = 16204,
    name = "Illusion Dust",
    category = "Dust"
}, -- Essences
{
    id = 11082,
    name = "Greater Astral Essence",
    category = "Essence"
}, {
    id = 11134,
    name = "Lesser Mystic Essence",
    category = "Essence"
}, {
    id = 11135,
    name = "Greater Mystic Essence",
    category = "Essence"
}, {
    id = 11174,
    name = "Lesser Nether Essence",
    category = "Essence"
}, {
    id = 11175,
    name = "Greater Nether Essence",
    category = "Essence"
}, {
    id = 16202,
    name = "Lesser Eternal Essence",
    category = "Essence"
}, {
    id = 16203,
    name = "Greater Eternal Essence",
    category = "Essence"
}, -- Shards
{
    id = 11084,
    name = "Large Glimmering Shard",
    category = "Shard"
}, {
    id = 11138,
    name = "Small Glowing Shard",
    category = "Shard"
}, {
    id = 11139,
    name = "Large Glowing Shard",
    category = "Shard"
}, {
    id = 11177,
    name = "Small Radiant Shard",
    category = "Shard"
}, {
    id = 11178,
    name = "Large Radiant Shard",
    category = "Shard"
}, {
    id = 14343,
    name = "Small Brilliant Shard",
    category = "Shard"
}, {
    id = 14344,
    name = "Large Brilliant Shard",
    category = "Shard"
}, -- Crystals
{
    id = 20725,
    name = "Nexus Crystal",
    category = "Crystal"
}}

-- Extra low-level materials (ilvl 1-25) used for item tooltips and DE history
local EXTRA_TOOLTIP_MATERIALS = {{
    id = 10940,
    name = "Strange Dust",
    category = "Dust"
}, {
    id = 10938,
    name = "Lesser Magic Essence",
    category = "Essence"
}, {
    id = 10939,
    name = "Greater Magic Essence",
    category = "Essence"
}, {
    id = 10998,
    name = "Lesser Astral Essence",
    category = "Essence"
}, {
    id = 10978,
    name = "Small Glimmering Shard",
    category = "Shard"
}}

-- Fallback mapping when a Lesser Essence has no AH listing (3 Lesser = 1 Greater)
local LESSER_TO_GREATER = {
    [10938] = 10939, -- Lesser Magic   -> Greater Magic
    [10998] = 11082, -- Lesser Astral  -> Greater Astral
    [11134] = 11135, -- Lesser Mystic  -> Greater Mystic
    [11174] = 11175, -- Lesser Nether  -> Greater Nether
    [16202] = 16203 -- Lesser Eternal -> Greater Eternal
}

local MATERIAL_BY_ID = {}
for _, mat in ipairs(MATERIALS) do
    MATERIAL_BY_ID[mat.id] = mat
end
for _, mat in ipairs(EXTRA_TOOLTIP_MATERIALS) do
    MATERIAL_BY_ID[mat.id] = mat
end

-- Every priced material (main + low-level Magic/Astral extras) so any outlier AH price can be overridden
local DRAWER_MATERIALS = {}
do
    local seenDrawerIDs = {}
    for _, mat in ipairs(MATERIALS) do
        seenDrawerIDs[mat.id] = true
        DRAWER_MATERIALS[#DRAWER_MATERIALS + 1] = mat
    end
    for _, mat in ipairs(EXTRA_TOOLTIP_MATERIALS) do
        if not seenDrawerIDs[mat.id] then
            seenDrawerIDs[mat.id] = true
            DRAWER_MATERIALS[#DRAWER_MATERIALS + 1] = mat
        end
    end
end

-- Low-level Uncommon brackets (ilvl 1-25) for item tooltips (Armor & Weapons)
local LOW_BRACKETS = {{
    id = 0,
    minIlvl = 21,
    maxIlvl = 25,
    minReq = 16,
    maxReq = 20,
    dustID = 10940,
    avgDust = 5.0,
    dustRange = "4-6x",
    essID = 10998,
    avgEss = 1.5,
    essRange = "1-2x",
    shardID = 10978
}, {
    id = -1,
    minIlvl = 16,
    maxIlvl = 20,
    minReq = 11,
    maxReq = 15,
    dustID = 10940,
    avgDust = 2.5,
    dustRange = "2-3x",
    essID = 10939,
    avgEss = 1.5,
    essRange = "1-2x",
    shardID = 10978
}, {
    id = -2,
    minIlvl = 1,
    maxIlvl = 15,
    minReq = 1,
    maxReq = 10,
    dustID = 10940,
    avgDust = 1.5,
    dustRange = "1-2x",
    essID = 10938,
    avgEss = 1.5,
    essRange = "1-2x",
    shardID = nil
}}

-- Sorted highest ilvl to lowest ilvl (Brackets 8 down to 1)
-- Synced with the WoW Forever Arcane Salvager spreadsheet (7000+ DE sample)
local BRACKETS = {{
    id = 8,
    minIlvl = 61,
    maxIlvl = 65,
    minReq = 56,
    maxReq = 60,
    dustID = 16204,
    avgDust = 3.5,
    essID = 16203,
    avgEss = 2.5,
    shardID = 14344,
    risk = "Yes"
}, {
    id = 7,
    minIlvl = 56,
    maxIlvl = 60,
    minReq = 51,
    maxReq = 55,
    dustID = 16204,
    avgDust = 1.5,
    essID = 16203,
    avgEss = 1.5,
    shardID = 14344,
    risk = "Yes"
}, {
    id = 6,
    minIlvl = 51,
    maxIlvl = 55,
    minReq = 46,
    maxReq = 50,
    dustID = 11176,
    avgDust = 3.5,
    essID = 16202,
    avgEss = 1.5,
    shardID = 14343,
    risk = "Medium"
}, {
    id = 5,
    minIlvl = 46,
    maxIlvl = 50,
    minReq = 41,
    maxReq = 45,
    dustID = 11176,
    avgDust = 1.5,
    essID = 11175,
    avgEss = 1.5,
    shardID = 11178,
    risk = "No"
}, {
    id = 4,
    minIlvl = 41,
    maxIlvl = 45,
    minReq = 36,
    maxReq = 40,
    dustID = 11137,
    avgDust = 3.5,
    essID = 11174,
    avgEss = 1.5,
    shardID = 11177,
    risk = "No"
}, {
    id = 3,
    minIlvl = 36,
    maxIlvl = 40,
    minReq = 31,
    maxReq = 35,
    dustID = 11137,
    avgDust = 1.5,
    essID = 11135,
    avgEss = 1.5,
    shardID = 11139,
    risk = "No"
}, {
    id = 2,
    minIlvl = 31,
    maxIlvl = 35,
    minReq = 26,
    maxReq = 30,
    dustID = 11083,
    avgDust = 3.5,
    essID = 11134,
    avgEss = 1.5,
    shardID = 11138,
    risk = "No"
}, {
    id = 1,
    minIlvl = 26,
    maxIlvl = 30,
    minReq = 21,
    maxReq = 25,
    dustID = 11083,
    avgDust = 1.5,
    essID = 11082,
    weaponEssID = 10939,
    avgEss = 1.5,
    shardID = 11084,
    risk = "No"
}}

local NON_DISENCHANTABLE_EQUIP_LOCS = {
    INVTYPE_NON_EQUIP = true,
    INVTYPE_NON_EQUIP_IGNORE = true,
    INVTYPE_TABARD = true,
    INVTYPE_BODY = true,
    INVTYPE_BAG = true,
    INVTYPE_QUIVER = true,
    INVTYPE_AMMO = true,
    INVTYPE_THROWN = true
}

local NON_DISENCHANTABLE_ITEMS = {
    [11287] = true,  -- Lesser Magic Wand
    [11288] = true,  -- Greater Magic Wand
    [11289] = true,  -- Lesser Mystic Wand
    [11290] = true,  -- Greater Mystic Wand
    [249234] = true, -- Dreambough Wand (WoW Forever)
    [249232] = true, -- Lesser Eternal Wand (WoW Forever)
    [249237] = true, -- Greater Eternal Wand (WoW Forever)
    [249385] = true, -- Brilliant Wand (WoW Forever)
    [279246] = true  -- Torch of Light (WoW Forever)
}

local nonDETooltipState = {
    cache = {},
    scanTip = nil,
    names = {
        ["Lesser Magic Wand"] = true,
        ["Greater Magic Wand"] = true,
        ["Lesser Astral Wand"] = true,
        ["Greater Astral Wand"] = true,
        ["Lesser Mystic Wand"] = true,
        ["Greater Mystic Wand"] = true,
        ["Lesser Nether Wand"] = true,
        ["Greater Nether Wand"] = true,
        ["Twisted Nether Wand"] = true,
        ["Dreambough Wand"] = true,
        ["Lesser Eternal Wand"] = true,
        ["Greater Eternal Wand"] = true,
        ["Brilliant Wand"] = true,
        ["Torch of Light"] = true
    }
}

-------------------------------------------------------------------------------
-- WoW 16001 Compatibility Wrappers (C_Item, C_Container, Auctionator, etc.)
-------------------------------------------------------------------------------
local function PrintMsg(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cff55ccff[SalvageCalc]|r " .. tostring(msg))
    end
end

local function SafeGetItemInfo(item)
    if not item then
        return nil
    end
    if C_Item and type(C_Item.GetItemInfo) == "function" then
        return C_Item.GetItemInfo(item)
    elseif type(GetItemInfo) == "function" then
        return GetItemInfo(item)
    end
    return nil
end

local function SafeGetItemInfoInstant(item)
    if not item then
        return nil
    end
    if C_Item and type(C_Item.GetItemInfoInstant) == "function" then
        return C_Item.GetItemInfoInstant(item)
    elseif type(GetItemInfoInstant) == "function" then
        return GetItemInfoInstant(item)
    end
    return nil
end

local function SafeGetDetailedItemLevel(item, fallbackILvl)
    if item then
        if C_Item and type(C_Item.GetDetailedItemLevelInfo) == "function" then
            local ok, effectiveILvl = pcall(C_Item.GetDetailedItemLevelInfo, item)
            if ok and type(effectiveILvl) == "number" and effectiveILvl > 0 then
                return effectiveILvl
            end
        elseif type(GetDetailedItemLevelInfo) == "function" then
            local ok, effectiveILvl = pcall(GetDetailedItemLevelInfo, item)
            if ok and type(effectiveILvl) == "number" and effectiveILvl > 0 then
                return effectiveILvl
            end
        end
    end
    return fallbackILvl
end

local function SafeGetItemIcon(itemID)
    if not itemID then
        return FALLBACK_ICON
    end
    if C_Item and type(C_Item.GetItemIconByID) == "function" then
        local icon = C_Item.GetItemIconByID(itemID)
        if icon then
            return icon
        end
    end
    if type(GetItemIcon) == "function" then
        local icon = GetItemIcon(itemID)
        if icon then
            return icon
        end
    end
    local _, _, _, _, iconInstant = SafeGetItemInfoInstant(itemID)
    if iconInstant then
        return iconInstant
    end
    local _, _, _, _, _, _, _, _, _, iconFull = SafeGetItemInfo(itemID)
    return iconFull or FALLBACK_ICON
end

local function SafeGetItemName(itemID)
    local name = SafeGetItemInfo(itemID)
    if name and name ~= "" then
        return name
    end
    local mat = MATERIAL_BY_ID[itemID]
    return (mat and mat.name) or ("Item #" .. tostring(itemID))
end

local function SafeGetItemClassInfo(classID)
    if C_Item and type(C_Item.GetItemClassInfo) == "function" then
        local ok, name = pcall(C_Item.GetItemClassInfo, classID)
        if ok and name and name ~= "" then
            return name
        end
    elseif type(GetItemClassInfo) == "function" then
        local ok, name = pcall(GetItemClassInfo, classID)
        if ok and name and name ~= "" then
            return name
        end
    end
    return (classID == 2) and "Weapon" or "Armor"
end

local function SafeRequestLoadItemDataByID(itemID)
    if not itemID then
        return
    end
    if C_Item and type(C_Item.RequestLoadItemDataByID) == "function" then
        pcall(C_Item.RequestLoadItemDataByID, itemID)
    end
end

local function GetCarriedBagIndices()
    local seen = {}
    local list = {}
    local function AddBag(idx)
        if type(idx) == "number" and not seen[idx] then
            seen[idx] = true
            tinsert(list, idx)
        end
    end

    local maxEquip = (type(NUM_BAG_SLOTS) == "number" and NUM_BAG_SLOTS) or 4
    if type(NUM_TOTAL_EQUIPPED_BAG_SLOTS) == "number" and NUM_TOTAL_EQUIPPED_BAG_SLOTS > maxEquip then
        maxEquip = NUM_TOTAL_EQUIPPED_BAG_SLOTS
    end
    if type(NUM_REAGENTBAG_SLOTS) == "number" and NUM_REAGENTBAG_SLOTS > 0 then
        local withReagent = ((type(NUM_BAG_SLOTS) == "number" and NUM_BAG_SLOTS) or 4) + NUM_REAGENTBAG_SLOTS
        if withReagent > maxEquip then
            maxEquip = withReagent
        end
    end
    if type(Constants) == "table" and type(Constants.InventoryConstants) == "table" then
        local cBags = Constants.InventoryConstants.NumBagSlots
        local cReag = Constants.InventoryConstants.NumReagentBagSlots
        if type(cBags) == "number" and type(cReag) == "number" and (cBags + cReag) > maxEquip then
            maxEquip = cBags + cReag
        end
    end

    for bag = 0, maxEquip do
        AddBag(bag)
    end

    if type(Enum) == "table" and type(Enum.BagIndex) == "table" then
        AddBag(Enum.BagIndex.ReagentBag)
        AddBag(Enum.BagIndex.Reagentbag)
        for k, v in pairs(Enum.BagIndex) do
            if type(k) == "string" and type(v) == "number" then
                local lk = k:lower()
                if lk:find("reagent", 1, true) and not lk:find("bank", 1, true) and not lk:find("account", 1, true) then
                    AddBag(v)
                end
            end
        end
    end

    return list
end

local function SafeGetCarriedItemCount(itemID)
    if not itemID then
        return 0
    end
    if C_Item and type(C_Item.GetItemCount) == "function" then
        local ok, count = pcall(C_Item.GetItemCount, itemID)
        if ok and type(count) == "number" and count >= 0 then
            return count
        end
    end
    if type(GetItemCount) == "function" then
        local ok, count = pcall(GetItemCount, itemID)
        if ok and type(count) == "number" and count >= 0 then
            return count
        end
    end
    return 0
end

local function SafeGetContainerNumSlots(bag)
    if C_Container and type(C_Container.GetContainerNumSlots) == "function" then
        return C_Container.GetContainerNumSlots(bag) or 0
    elseif type(GetContainerNumSlots) == "function" then
        return GetContainerNumSlots(bag) or 0
    end
    return 0
end

local function SafeGetContainerItem(bag, slot)
    if C_Container and type(C_Container.GetContainerItemInfo) == "function" then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if type(info) == "table" then
            return info.hyperlink, info.stackCount or 1, info.itemID, info.quality
        end
        return nil
    elseif type(GetContainerItemInfo) == "function" then
        local _, itemCount, _, quality, _, _, itemLink, _, _, itemID = GetContainerItemInfo(bag, slot)
        if not itemLink and type(GetContainerItemLink) == "function" then
            itemLink = GetContainerItemLink(bag, slot)
        end
        if itemLink or itemID then
            return itemLink, itemCount or 1, itemID, quality
        end
    elseif C_Container and type(C_Container.GetContainerItemLink) == "function" then
        local link = C_Container.GetContainerItemLink(bag, slot)
        if link then
            return link, 1, nil, nil
        end
    elseif type(GetContainerItemLink) == "function" then
        local link = GetContainerItemLink(bag, slot)
        if link then
            return link, 1, nil, nil
        end
    end
    return nil
end

local function IsAuctionHouseOpen()
    if AuctionHouseFrame and AuctionHouseFrame.IsShown and AuctionHouseFrame:IsShown() then
        return true
    end
    if AuctionFrame and AuctionFrame.IsShown and AuctionFrame:IsShown() then
        return true
    end
    return false
end

local function HasAuctionatorAPI()
    return type(Auctionator) == "table" and type(Auctionator.API) == "table" and type(Auctionator.API.v1) == "table"
end

local function HasTSMAPI()
    return type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function"
end

local function FormatMoney(copper)
    copper = math.floor((tonumber(copper) or 0) + 0.5)
    if copper < 0 then
        copper = 0
    end
    if type(GetCoinTextureString) == "function" then
        local ok, formatted = pcall(GetCoinTextureString, copper)
        if ok and formatted then
            return formatted
        end
    end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local cop = copper % 100
    if gold > 0 then
        return string.format("|cffffd700%dg|r |cffc7c7cf%ds|r |cffeda55f%dc|r", gold, silver, cop)
    elseif silver > 0 then
        return string.format("|cffc7c7cf%ds|r |cffeda55f%dc|r", silver, cop)
    else
        return string.format("|cffeda55f%dc|r", cop)
    end
end

local function FormatSignedMoney(copper)
    copper = math.floor((tonumber(copper) or 0) + 0.5)
    if copper < 0 then
        return "|cffff5555-" .. FormatMoney(-copper) .. "|r"
    elseif copper > 0 then
        return "|cff40ff40+" .. FormatMoney(copper) .. "|r"
    else
        return "|cffcccccc" .. FormatMoney(0) .. "|r"
    end
end

local function FormatSilverEditValue(copper)
    if not copper or copper <= 0 then
        return ""
    end
    local silver = copper / 100
    if math.floor(silver) == silver then
        return tostring(math.floor(silver))
    end
    return string.format("%.2f", silver):gsub("0+$", ""):gsub("%.$", "")
end

-------------------------------------------------------------------------------
-- Pricing Engine & Bracket Valuation
-------------------------------------------------------------------------------
local function InitDB()
    if type(SalvageCalcDB) ~= "table" then
        SalvageCalcDB = {}
    end
    db = SalvageCalcDB

    if type(db.targetProfitSilver) ~= "number" then
        db.targetProfitSilver = DEFAULTS.targetProfitSilver
    end
    if type(db.salvagerActive) ~= "boolean" then
        db.salvagerActive = DEFAULTS.salvagerActive
    end
    if type(db.salvagerBonus) ~= "number" or db.salvagerBonus < 0 then
        db.salvagerBonus = DEFAULTS.salvagerBonus
    end
    if type(db.cachedMailCount) ~= "number" or db.cachedMailCount < 0 then
        db.cachedMailCount = DEFAULTS.cachedMailCount
    end
    if type(db.overrides) ~= "table" then
        db.overrides = {}
    end
    if type(db.drawerOpen) ~= "boolean" then
        db.drawerOpen = DEFAULTS.drawerOpen
    end
    if type(db.uiScale) ~= "number" or db.uiScale < MIN_UI_SCALE or db.uiScale > MAX_UI_SCALE then
        db.uiScale = DEFAULTS.uiScale
    end
    if type(db.deBlacklist) ~= "table" then
        db.deBlacklist = {}
    end
    if type(db.conservativeMode) ~= "boolean" then
        db.conservativeMode = DEFAULTS.conservativeMode
    end
    if type(db.useLearnedEV) ~= "boolean" then
        db.useLearnedEV = DEFAULTS.useLearnedEV
    end
    if type(db.learnedEVMinSamples) ~= "number" or db.learnedEVMinSamples < 5 or db.learnedEVMinSamples > 500 then
        db.learnedEVMinSamples = DEFAULTS.learnedEVMinSamples
    end
    if type(db.learnedStats) ~= "table" then
        db.learnedStats = {}
    end
    if type(db.deGroupHistory) ~= "boolean" then
        db.deGroupHistory = false
    end
    if type(db.deNonDisenchantable) ~= "table" then
        db.deNonDisenchantable = {}
    end
    if type(db.deSkipSoulbound) ~= "boolean" then
        db.deSkipSoulbound = DEFAULTS.deSkipSoulbound
    end
    if type(db.deRequireSalvagerBuff) ~= "boolean" then
        db.deRequireSalvagerBuff = DEFAULTS.deRequireSalvagerBuff
    end
    if type(db.deSkipVendorBetter) ~= "boolean" then
        db.deSkipVendorBetter = true
    end
    if type(db.buyIncludeRare) ~= "boolean" then
        db.buyIncludeRare = false
    end
    if type(db.enableTooltips) ~= "boolean" then
        db.enableTooltips = DEFAULTS.enableTooltips
    end
    if type(db.separateTooltipBox) ~= "boolean" then
        db.separateTooltipBox = DEFAULTS.separateTooltipBox
    end
    if type(db.windowOpacity) ~= "number" or db.windowOpacity < MIN_OPACITY or db.windowOpacity > MAX_OPACITY then
        db.windowOpacity = DEFAULTS.windowOpacity
    end
    if type(db.showMinimapButton) ~= "boolean" then
        db.showMinimapButton = DEFAULTS.showMinimapButton
    end
    if type(db.minimapAngle) ~= "number" then
        db.minimapAngle = DEFAULTS.minimapAngle
    end
    if type(db.buyIncludeWeapons) ~= "boolean" then
        db.buyIncludeWeapons = DEFAULTS.buyIncludeWeapons
    end
    if type(db.minimap) ~= "table" then
        db.minimap = {
            hide = not db.showMinimapButton,
            minimapPos = db.minimapAngle
        }
    else
        db.minimap.hide = not db.showMinimapButton
        if type(db.minimap.minimapPos) ~= "number" then
            db.minimap.minimapPos = db.minimapAngle
        end
    end
    if type(db.deHistory) ~= "table" then
        db.deHistory = {}
    end
    if type(db.deHistory.totalCount) ~= "number" or db.deHistory.totalCount < 0 then
        db.deHistory.totalCount = 0
    end
    if type(db.deHistory.mats) ~= "table" then
        db.deHistory.mats = {}
    end
    if type(db.deHistory.log) ~= "table" then
        db.deHistory.log = {}
    end
    if type(db.deHistory.totalSpent) ~= "number" or db.deHistory.totalSpent < 0 then
        db.deHistory.totalSpent = 0
    end
    if type(db.buyHistory) ~= "table" then
        db.buyHistory = {}
    end
    if type(db.buyHistory.pending) ~= "table" then
        db.buyHistory.pending = {}
    end
    if type(db.dailyStats) ~= "table" then
        db.dailyStats = {}
    end
    if type(db.hourlyStats) ~= "table" then
        db.hourlyStats = {}
    end
    if type(db.salesStats) ~= "table" then
        db.salesStats = { soldCount = 0, soldGold = 0, seenInvoices = {} }
    end
    if type(db.salesStats.seenInvoices) ~= "table" then
        db.salesStats.seenInvoices = {}
    end
    if type(db.appearance) ~= "table" then
        db.appearance = {}
    end
    local ap = db.appearance
    if type(ap.theme) ~= "string" then ap.theme = "arcane" end
    if type(ap.bgR) ~= "number" then ap.bgR = 0.06 end
    if type(ap.bgG) ~= "number" then ap.bgG = 0.07 end
    if type(ap.bgB) ~= "number" then ap.bgB = 0.10 end
    if type(ap.borderR) ~= "number" then ap.borderR = 0.30 end
    if type(ap.borderG) ~= "number" then ap.borderG = 0.36 end
    if type(ap.borderB) ~= "number" then ap.borderB = 0.48 end
    if type(ap.accentR) ~= "number" then ap.accentR = 0.33 end
    if type(ap.accentG) ~= "number" then ap.accentG = 0.80 end
    if type(ap.accentB) ~= "number" then ap.accentB = 1.00 end
    if type(ap.borderStyle) ~= "string" then ap.borderStyle = "classic" end
    if type(ap.fontScale) ~= "number" then ap.fontScale = 1.0 end
    if type(db.deSortMode) ~= "string" then db.deSortMode = "ilvl" end
    if db.priceSource ~= "auto" and db.priceSource ~= "auctionator" and db.priceSource ~= "tsm_market" and db.priceSource ~= "tsm_min" then
        db.priceSource = "auto"
    end
    if type(db.windowSizes) ~= "table" then db.windowSizes = {} end
end

local function QueryAuctionatorPrice(itemID)
    if HasAuctionatorAPI() and type(Auctionator.API.v1.GetAuctionPriceByItemID) == "function" then
        local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, ADDON_NAME, itemID)
        if ok and type(price) == "number" and price > 0 then
            return price
        end
    end
    return nil
end

local function QueryTSMPrice(itemID, tsmSource)
    if not itemID or not HasTSMAPI() then
        return nil
    end
    local itemString = "i:" .. tostring(itemID)
    local ok, price = pcall(TSM_API.GetCustomPriceValue, tsmSource or "DBMarket", itemString)
    if ok and type(price) == "number" and price > 0 then
        return math.floor(price + 0.5)
    end
    return nil
end

local function QueryLivePrice(itemID)
    local mode = (db and db.priceSource) or "auto"
    if mode == "auctionator" then
        return QueryAuctionatorPrice(itemID)
    elseif mode == "tsm_market" then
        return QueryTSMPrice(itemID, "DBMarket")
    elseif mode == "tsm_min" then
        return QueryTSMPrice(itemID, "DBMinBuyout")
    end
    return QueryAuctionatorPrice(itemID) or QueryTSMPrice(itemID, "DBMarket")
end

local function RefreshLivePrices()
    for _, mat in ipairs(MATERIALS) do
        livePrices[mat.id] = QueryLivePrice(mat.id)
    end
    for _, mat in ipairs(EXTRA_TOOLTIP_MATERIALS) do
        livePrices[mat.id] = QueryLivePrice(mat.id)
    end
end

local function GetEffectivePrice(itemID)
    if not itemID then
        return 0, "none"
    end
    local override = db and db.overrides and db.overrides[itemID]
    if type(override) == "number" and override > 0 then
        return override, "override"
    end
    local live = livePrices[itemID]
    if live == nil then
        live = QueryLivePrice(itemID)
        if live then
            livePrices[itemID] = live
        end
    end
    if type(live) == "number" and live > 0 then
        return live, "ah"
    end
    local greaterID = LESSER_TO_GREATER[itemID]
    if greaterID then
        local greaterPrice = GetEffectivePrice(greaterID)
        if greaterPrice and greaterPrice > 0 then
            return math.floor(greaterPrice / 3 + 0.5), "derived"
        end
    end
    return 0, "none"
end

local function GetActiveSalvagerBonus()
    if db and db.salvagerActive then
        return db.salvagerBonus or DEFAULT_SALVAGER_BONUS
    end
    return 0.0
end

local function GetTargetProfitCopper()
    local silver = (db and db.targetProfitSilver) or DEFAULTS.targetProfitSilver
    if silver < 0 then
        silver = 0
    end
    return math.floor(silver * 100 + 0.5)
end

local function GetBracketForItemLevel(ilvl, includeLow)
    if type(ilvl) ~= "number" then
        return nil
    end
    for _, bracket in ipairs(BRACKETS) do
        if ilvl >= bracket.minIlvl and ilvl <= bracket.maxIlvl then
            return bracket
        end
    end
    if includeLow then
        for _, bracket in ipairs(LOW_BRACKETS) do
            if ilvl >= bracket.minIlvl and ilvl <= bracket.maxIlvl then
                return bracket
            end
        end
    end
    return nil
end

local function GetLearnedBracketEV(bracket, isWeapon, quality)
    if not db or not bracket or type(db.learnedStats) ~= "table" then
        return nil, 0, nil
    end
    local q = (type(quality) == "number" and quality >= 2) and quality or 2
    local kind = isWeapon and "weapon" or "armor"
    local label = string.format("%d-%d", bracket.minIlvl, bracket.maxIlvl)
    local key = string.format("%d:%s:%s", q, kind, label)
    local entry = db.learnedStats[key]
    local totalQty = (type(entry) == "table" and type(entry.qty) == "number") and entry.qty or 0
    local minSamples = (type(db.learnedEVMinSamples) == "number" and db.learnedEVMinSamples) or 25
    if totalQty < minSamples or type(entry) ~= "table" or type(entry.mats) ~= "table" then
        return nil, totalQty, nil
    end
    local gross = 0
    local avgs = {}
    local anyPrice = false
    for mID, mQty in pairs(entry.mats) do
        if type(mQty) == "number" and mQty > 0 then
            local avg = mQty / totalQty
            local price = GetEffectivePrice(mID)
            avgs[mID] = { avg = avg, total = mQty, price = price }
            if price and price > 0 then
                gross = gross + avg * price
                anyPrice = true
            end
        end
    end
    if not anyPrice or gross <= 0 then
        return nil, totalQty, avgs
    end
    return gross, totalQty, avgs
end

local function CalculateBracketValues(bracket, overrideBonus, isWeapon)
    local bonus = (type(overrideBonus) == "number") and overrideBonus or GetActiveSalvagerBonus()
    local priceDust, srcDust = GetEffectivePrice(bracket.dustID)
    local essID = (isWeapon and bracket.weaponEssID) or bracket.essID
    local priceEss, srcEss = GetEffectivePrice(essID)
    local priceShard, srcShard = GetEffectivePrice(bracket.shardID)

    local hasShard = bracket.shardID ~= nil
    local dustChance, essChance, shardChance
    if isWeapon then
        dustChance = 0.20
        essChance = hasShard and 0.75 or 0.80
        shardChance = hasShard and 0.05 or 0.0
    else
        dustChance = hasShard and 0.75 or 0.80
        essChance = 0.20
        shardChance = hasShard and 0.05 or 0.0
    end

    local effDust = bracket.avgDust + bonus
    local effEss = bracket.avgEss + bonus

    local conservative = (db and db.conservativeMode) == true
    local useLearned = (not conservative) and (db and db.useLearnedEV == true)
    local isLearnedEV, learnedSamples, learnedMatAvgs = false, 0, nil
    local dustContrib, essContrib, shardContrib
    local hasAnyPrice
    local expectedGross
    if conservative then
        local dustVal = effDust * priceDust
        local essVal = effEss * priceEss
        local useDust
        if priceDust > 0 and priceEss > 0 then
            useDust = (dustVal <= essVal)
        elseif priceDust > 0 then
            useDust = true
        else
            useDust = false
        end
        if useDust then
            dustContrib = 1.0 * dustVal
            essContrib = 0
            shardContrib = 0
            hasAnyPrice = (priceDust > 0)
        else
            dustContrib = 0
            essContrib = 1.0 * essVal
            shardContrib = 0
            hasAnyPrice = (priceEss > 0)
        end
        expectedGross = dustContrib + essContrib + shardContrib
    else
        dustContrib = dustChance * effDust * priceDust
        essContrib = essChance * effEss * priceEss
        shardContrib = shardChance * 1.0 * priceShard
        hasAnyPrice = (priceDust > 0) or (priceEss > 0) or (hasShard and priceShard > 0)
        expectedGross = dustContrib + essContrib + shardContrib
        if useLearned then
            local lGross, lCount, lAvgs = GetLearnedBracketEV(bracket, isWeapon, 2)
            learnedSamples = lCount or 0
            if lGross and lGross > 0 then
                expectedGross = lGross
                hasAnyPrice = true
                isLearnedEV = true
                learnedMatAvgs = lAvgs
            end
        end
    end

    local breakEven = math.floor(expectedGross * AH_CUT_MULTIPLIER + 0.5)
    local targetProfitCopper = GetTargetProfitCopper()
    local maxBuyout = math.max(0, breakEven - targetProfitCopper)

    return {
        expectedGross = expectedGross,
        breakEven = breakEven,
        maxBuyout = maxBuyout,
        priceDust = priceDust,
        priceEss = priceEss,
        priceShard = priceShard,
        srcDust = srcDust,
        srcEss = srcEss,
        srcShard = srcShard,
        effDust = effDust,
        effEss = effEss,
        dustChance = dustChance,
        essChance = essChance,
        shardChance = shardChance,
        dustContrib = dustContrib,
        essContrib = essContrib,
        shardContrib = shardContrib,
        hasAnyPrice = hasAnyPrice,
        salvagerBonus = bonus,
        conservativeMode = conservative,
        isLearnedEV = isLearnedEV,
        learnedSamples = learnedSamples,
        learnedMatAvgs = learnedMatAvgs
    }
end

-------------------------------------------------------------------------------
-- Uncommon Armor Inspection & Bag/Mail Session Counter
-------------------------------------------------------------------------------
local function IsItemNonDisenchantable(itemLinkOrID, resolvedID, itemName, sellPrice, isAHListing)
    if not resolvedID then
        resolvedID = tonumber(itemLinkOrID)
        if not resolvedID and type(itemLinkOrID) == "string" then
            resolvedID = tonumber(itemLinkOrID:match("item:(%d+)"))
        end
    end
    if resolvedID then
        if NON_DISENCHANTABLE_ITEMS[resolvedID] then
            return true
        end
        if db and db.deNonDisenchantable and db.deNonDisenchantable[resolvedID] then
            return true
        end
        local cached = nonDETooltipState.cache[resolvedID]
        if cached == true then
            return true
        end
        if cached == false then
            if itemName and nonDETooltipState.names[itemName] then
                nonDETooltipState.cache[resolvedID] = true
                return true
            end
            return false
        end
    end

    if not itemName or sellPrice == nil then
        local n, _, _, _, _, _, _, _, _, _, sp = SafeGetItemInfo(itemLinkOrID or resolvedID)
        itemName = itemName or n
        if sellPrice == nil then
            sellPrice = sp
        end
    end

    if itemName and nonDETooltipState.names[itemName] then
        if resolvedID then
            nonDETooltipState.cache[resolvedID] = true
        end
        return true
    end
    if type(sellPrice) == "number" and (sellPrice == 1 or (isAHListing and sellPrice == 0)) then
        if resolvedID then
            nonDETooltipState.cache[resolvedID] = true
        end
        return true
    end
    -- Enchanting-crafted wands (WoW Forever custom + Vanilla) vendor for a few copper only;
    -- real dropped green wands sell for silver+, so treat near-zero wand vendor prices as non-disenchantable
    if type(sellPrice) == "number" and sellPrice <= 10 then
        local _, _, _, _, _, instClassID, instSubClassID = SafeGetItemInfoInstant(itemLinkOrID or resolvedID)
        if instClassID == 2 and instSubClassID == 19 then
            if resolvedID then
                nonDETooltipState.cache[resolvedID] = true
            end
            return true
        end
    end

    local localizedDeny =
        (type(ITEM_DISENCHANT_NOT_DISENCHANTABLE) == "string" and ITEM_DISENCHANT_NOT_DISENCHANTABLE ~= "") and
            ITEM_DISENCHANT_NOT_DISENCHANTABLE or nil
    local function HasDenyText(txt)
        if type(txt) ~= "string" or txt == "" then
            return false
        end
        return (localizedDeny ~= nil and txt:find(localizedDeny, 1, true) ~= nil) or
                   txt:find("Cannot be disenchanted", 1, true) ~= nil
    end

    -- 1) Primary WoW 16001 headless tooltip data lookup via C_TooltipInfo
    if type(C_TooltipInfo) == "table" then
        local tipData
        if type(itemLinkOrID) == "string" and itemLinkOrID:find("item:", 1, true) and type(C_TooltipInfo.GetHyperlink) ==
            "function" then
            local ok, res = pcall(C_TooltipInfo.GetHyperlink, itemLinkOrID)
            if ok then
                tipData = res
            end
        elseif resolvedID and type(C_TooltipInfo.GetItemByID) == "function" then
            local ok, res = pcall(C_TooltipInfo.GetItemByID, resolvedID)
            if ok then
                tipData = res
            end
        end
        if type(tipData) == "table" and type(tipData.lines) == "table" and #tipData.lines > 0 then
            for _, line in ipairs(tipData.lines) do
                if type(line) == "table" and
                    (HasDenyText(line.leftText) or HasDenyText(line.text) or HasDenyText(line.rightText)) then
                    if resolvedID then
                        nonDETooltipState.cache[resolvedID] = true
                    end
                    return true
                end
            end
            if itemName and #tipData.lines >= 2 then
                if resolvedID then
                    nonDETooltipState.cache[resolvedID] = false
                end
                return false
            end
        end
    end

    -- 2) Fallback hidden GameTooltip scanner
    local linkForTip = (type(itemLinkOrID) == "string" and itemLinkOrID:find("item:", 1, true) and itemLinkOrID) or
                           (resolvedID and ("item:" .. tostring(resolvedID))) or nil
    if linkForTip and type(CreateFrame) == "function" and WorldFrame then
        if not nonDETooltipState.scanTip then
            local okTip, st = pcall(CreateFrame, "GameTooltip", "SalvageCalcScanTooltip", nil, "GameTooltipTemplate")
            if okTip and st then
                nonDETooltipState.scanTip = st
            end
        end
        local st = nonDETooltipState.scanTip
        if st and type(st.SetOwner) == "function" and type(st.SetHyperlink) == "function" and
            not nonDETooltipState.scanning then
            nonDETooltipState.scanning = true
            pcall(st.SetOwner, st, WorldFrame, "ANCHOR_NONE")
            pcall(st.SetHyperlink, st, linkForTip)
            local nLines = (type(st.NumLines) == "function" and st:NumLines()) or 0
            local foundDeny = false
            for i = 1, nLines do
                local fs = _G["SalvageCalcScanTooltipTextLeft" .. i]
                local txt = fs and fs.GetText and fs:GetText()
                if HasDenyText(txt) then
                    foundDeny = true
                    break
                end
            end
            pcall(st.Hide, st)
            nonDETooltipState.scanning = false
            if foundDeny then
                if resolvedID then
                    nonDETooltipState.cache[resolvedID] = true
                end
                return true
            end
            if itemName and nLines >= 2 then
                if resolvedID then
                    nonDETooltipState.cache[resolvedID] = false
                end
                return false
            end
        end
    end

    return false
end

local function IsQualifyingUncommonArmor(itemLinkOrID, knownQuality)
    if not itemLinkOrID then
        return false, false
    end

    local itemName, _, quality, itemLevel, _, _, _, _, equipLoc, _, sellPrice, classID = SafeGetItemInfo(itemLinkOrID)
    if quality == nil then
        -- Item data not yet cached; request it if we can resolve an itemID
        local itemID = tonumber(itemLinkOrID)
        if not itemID and type(itemLinkOrID) == "string" then
            itemID = tonumber(itemLinkOrID:match("item:(%d+)"))
        end
        if itemID then
            SafeRequestLoadItemDataByID(itemID)
        end
        return false, true -- uncached
    end

    local instantID, _, _, instantEquipLoc, _, instantClassID = SafeGetItemInfoInstant(itemLinkOrID)
    if classID == nil then
        classID = instantClassID
    end
    if not equipLoc or equipLoc == "" then
        equipLoc = instantEquipLoc
    end

    local effectiveQuality = quality or knownQuality
    if effectiveQuality ~= 2 then
        return false, false
    end

    local allowWeapons = db and db.buyIncludeWeapons
    if classID ~= 4 and (not allowWeapons or classID ~= 2) then
        return false, false
    end
    if equipLoc and NON_DISENCHANTABLE_EQUIP_LOCS[equipLoc] then
        return false, false
    end
    local resolvedID = instantID or tonumber(itemLinkOrID)
    if not resolvedID and type(itemLinkOrID) == "string" then
        resolvedID = tonumber(itemLinkOrID:match("item:(%d+)"))
    end
    if IsItemNonDisenchantable(itemLinkOrID, resolvedID, itemName, sellPrice, false) then
        return false, false
    end

    local effectiveILvl = SafeGetDetailedItemLevel(itemLinkOrID, itemLevel)
    if type(effectiveILvl) == "number" and effectiveILvl >= 26 and effectiveILvl <= 65 then
        return true, false, effectiveILvl
    end

    return false, false
end

local function ScanBagsForUncommonArmor()
    local count = 0
    local hadUncached = false

    for _, bag in ipairs(GetCarriedBagIndices()) do
        local numSlots = SafeGetContainerNumSlots(bag)
        for slot = 1, numSlots do
            local itemLink, stackCount, itemID, quality = SafeGetContainerItem(bag, slot)
            local ref = itemLink or itemID
            if ref then
                -- Fast pre-check when quality is known and not Uncommon (2)
                if quality == nil or quality == 2 then
                    local ok, uncached = IsQualifyingUncommonArmor(ref, quality)
                    if ok then
                        count = count + (stackCount or 1)
                    elseif uncached then
                        hadUncached = true
                    end
                end
            end
        end
    end

    currentBagCount = count
    if hadUncached then
        pendingItemRefresh = true
    end
    return count
end

local function ScanMailboxForUncommonArmor()
    local mailboxShown = isMailboxOpen or (MailFrame and MailFrame.IsShown and MailFrame:IsShown())
    if not mailboxShown then
        return db and db.cachedMailCount or 0
    end
    if type(GetInboxNumItems) ~= "function" or type(GetInboxItemLink) ~= "function" then
        return db and db.cachedMailCount or 0
    end

    local numItems = GetInboxNumItems() or 0
    local maxAttach = ATTACHMENTS_MAX_RECEIVE or 16
    local count = 0
    local hadUncached = false

    for mailIndex = 1, numItems do
        local hasItem = true
        if type(GetInboxHeaderInfo) == "function" then
            local _, _, _, _, _, _, _, itemCount = GetInboxHeaderInfo(mailIndex)
            hasItem = (itemCount ~= nil and itemCount ~= false and itemCount ~= 0)
        end
        if hasItem then
            for attachIndex = 1, maxAttach do
                local itemLink = GetInboxItemLink(mailIndex, attachIndex)
                if itemLink then
                    local ok, uncached = IsQualifyingUncommonArmor(itemLink)
                    if ok then
                        -- Uncommon Armor never stacks (stack size is always 1)
                        count = count + 1
                    elseif uncached then
                        hadUncached = true
                    end
                end
            end
        end
    end

    if db then
        db.cachedMailCount = count
    end
    if hadUncached then
        pendingItemRefresh = true
    end
    return count
end

-------------------------------------------------------------------------------
-- One-Click Auctionator Search
-------------------------------------------------------------------------------
local function BuildBracketSearchOptions(bracket, armorCategory, maxBuyoutCopper)
    local maxPriceCopper = (maxBuyoutCopper and maxBuyoutCopper > 0) and math.floor(maxBuyoutCopper) or nil
    -- On WoW Forever (16001), C_AuctionHouse puts Required Level in itemKey.itemLevel,
    -- so passing minItemLevel/maxItemLevel alongside minLevel/maxLevel causes Auctionator's
    -- ItemLevelMixin to reject every item (e.g. 46 <= 44 is always false). Filtering by
    -- minLevel/maxLevel (Req Lvl) cleanly targets the exact Classic Uncommon Armor bracket.
    return {
        searchString = "",
        isExact = false,
        categoryKey = armorCategory,
        minLevel = bracket.minReq,
        maxLevel = bracket.maxReq,
        minItemLevel = nil,
        maxItemLevel = nil,
        minPrice = nil,
        maxPrice = maxPriceCopper,
        quality = 2 -- Uncommon
    }
end

local function BuildBracketSearchString(api, searchOptions, bracket, armorCategory)
    if api and type(api.ConvertToSearchString) == "function" then
        local okConv, converted = pcall(api.ConvertToSearchString, ADDON_NAME, searchOptions)
        if okConv and type(converted) == "string" and converted ~= "" then
            return converted
        end
    end
    local maxPriceGold = searchOptions.maxPrice and tostring(searchOptions.maxPrice / 10000) or ""
    return string.format(";%s;;;%d;%d;;;;%s;2;#;;", armorCategory, bracket.minReq, bracket.maxReq, maxPriceGold)
end

local auctFilter = {
    active = false,
    armedUntil = 0,
    targetBracketID = nil,
    provider = nil,
    rescrubPending = false
}

auctFilter.ShouldKeepEntry = function(entry)
    if type(entry) ~= "table" then
        return true
    end
    local itemKey = entry.itemKey
    local itemID = (type(itemKey) == "table" and itemKey.itemID) or entry.itemID
    local rawLink = entry.itemLink
    if not itemID and type(rawLink) == "string" then
        itemID = tonumber(rawLink:match("item:(%d+)"))
    end
    if entry.buyoutAmount ~= nil and (type(entry.buyoutAmount) ~= "number" or entry.buyoutAmount <= 0) then
        return false
    end
    local price = entry.minPrice or entry.buyoutAmount or entry.price
    if not itemID or type(price) ~= "number" or price <= 0 then
        return true
    end

    local queryRef = rawLink or itemID
    local name, link, quality, baseIlvl, _, _, _, _, equipLoc, _, sellPrice, classID = SafeGetItemInfo(queryRef)
    local _, _, _, instantEquipLoc, _, instantClassID = SafeGetItemInfoInstant(queryRef)
    classID = classID or instantClassID
    if not equipLoc or equipLoc == "" then
        equipLoc = instantEquipLoc
    end

    if equipLoc and NON_DISENCHANTABLE_EQUIP_LOCS[equipLoc] then
        return false
    end
    if IsItemNonDisenchantable(link or queryRef, itemID, name, sellPrice, true) then
        return false
    end
    if itemID and db and db.deBlacklist and db.deBlacklist[itemID] then
        return false
    end

    if quality == nil then
        SafeRequestLoadItemDataByID(itemID)
        auctFilter.ScheduleRescrub()
        return true
    end

    if quality ~= 2 then
        return false
    end
    if classID ~= 4 and classID ~= 2 then
        return false
    end
    local isWeapon = (classID == 2)
    if isWeapon and not (db and db.buyIncludeWeapons) then
        return false
    end

    local trueIlvl = SafeGetDetailedItemLevel(link or queryRef, baseIlvl)
    if type(trueIlvl) ~= "number" or trueIlvl < 26 or trueIlvl > 65 then
        return false
    end
    local bracket = GetBracketForItemLevel(trueIlvl, false)
    if not bracket then
        return false
    end
    if auctFilter.targetBracketID and bracket.id ~= auctFilter.targetBracketID then
        return false
    end

    local values = CalculateBracketValues(bracket, nil, isWeapon)
    if not values or not values.hasAnyPrice or not values.maxBuyout or values.maxBuyout <= 0 then
        return false
    end
    if price > values.maxBuyout then
        return false
    end
    if type(itemKey) == "table" and C_AuctionHouse and type(C_AuctionHouse.GetNumItemSearchResults) == "function" and
        type(C_AuctionHouse.GetItemSearchResultInfo) == "function" then
        local okNum, numRes = pcall(C_AuctionHouse.GetNumItemSearchResults, itemKey)
        if okNum and type(numRes) == "number" and numRes > 0 then
            local hasBuyoutMatch = false
            for i = 1, numRes do
                local okInfo, info = pcall(C_AuctionHouse.GetItemSearchResultInfo, itemKey, i)
                if okInfo and type(info) == "table" and not info.containsOwnerItem then
                    local bo = info.buyoutAmount
                    if type(bo) == "number" and bo > 0 and bo <= values.maxBuyout then
                        hasBuyoutMatch = true
                        break
                    end
                end
            end
            if not hasBuyoutMatch then
                return false
            end
        end
    end
    return true
end

auctFilter.FilterList = function(entries)
    local out = {}
    for i = 1, #entries do
        local e = entries[i]
        if auctFilter.ShouldKeepEntry(e) then
            tinsert(out, e)
        end
    end
    return out
end

auctFilter.ScrubInPlace = function(results)
    local removed = false
    for i = #results, 1, -1 do
        if not auctFilter.ShouldKeepEntry(results[i]) then
            table.remove(results, i)
            removed = true
        end
    end
    return removed
end

auctFilter.ScheduleRescrub = function()
    if auctFilter.rescrubPending or not (C_Timer and type(C_Timer.After) == "function") then
        return
    end
    auctFilter.rescrubPending = true
    C_Timer.After(0.25, function()
        auctFilter.rescrubPending = false
        local prov = auctFilter.provider
        if auctFilter.active and prov and type(prov.results) == "table" then
            local ok, changed = pcall(auctFilter.ScrubInPlace, prov.results)
            if ok and changed and type(prov.onUpdate) == "function" then
                pcall(prov.onUpdate, prov.results)
            end
        end
    end)
end

auctFilter.FindShoppingProvider = function()
    local candidates = {_G.AuctionatorShoppingFrame, _G.AuctionatorShoppingTabFrame, _G.AuctionatorShoppingListTabFrame}
    local function CheckFrame(f)
        if type(f) ~= "table" then
            return nil
        end
        if type(f.DataProvider) == "table" and type(f.ResultsListing) == "table" then
            local fname = (type(f.GetName) == "function" and f:GetName()) or ""
            if f.ListsContainer ~= nil or f.SearchOptions ~= nil or f.AddToListButton ~= nil or f.OneItemSearchBox ~=
                nil or tostring(fname):lower():find("shopping", 1, true) then
                return f.DataProvider
            end
        end
        return nil
    end

    for _, c in ipairs(candidates) do
        local found = CheckFrame(c)
        if found then
            return found
        end
    end

    local roots = {_G.AuctionHouseFrame, _G.AuctionFrame}
    for _, root in ipairs(roots) do
        if root and type(root.GetChildren) == "function" then
            local ok, children = pcall(function()
                return {root:GetChildren()}
            end)
            if ok and type(children) == "table" then
                for _, child in ipairs(children) do
                    local found = CheckFrame(child)
                    if found then
                        return found
                    end
                    if type(child.GetChildren) == "function" then
                        local ok2, sub = pcall(function()
                            return {child:GetChildren()}
                        end)
                        if ok2 and type(sub) == "table" then
                            for _, gchild in ipairs(sub) do
                                local found2 = CheckFrame(gchild)
                                if found2 then
                                    return found2
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

auctFilter.EnsureHooks = function()
    local okProv, provider = pcall(auctFilter.FindShoppingProvider)
    if not okProv or type(provider) ~= "table" then
        return false
    end
    auctFilter.provider = provider
    if provider._scFilterHooked then
        return true
    end
    provider._scFilterHooked = true

    if type(provider.Reset) == "function" and type(hooksecurefunc) == "function" then
        pcall(hooksecurefunc, provider, "Reset", function()
            local now = (type(GetTime) == "function") and GetTime() or 0
            if auctFilter.armedUntil > 0 and now <= auctFilter.armedUntil then
                auctFilter.active = true
                auctFilter.armedUntil = 0
            else
                auctFilter.active = false
                auctFilter.targetBracketID = nil
            end
        end)
    end

    if type(provider.AppendEntries) == "function" then
        local origAppend = provider.AppendEntries
        provider.AppendEntries = function(self, entries, isLastResult, ...)
            if auctFilter.active and type(entries) == "table" then
                local ok, filtered = pcall(auctFilter.FilterList, entries)
                if ok and type(filtered) == "table" then
                    entries = filtered
                end
            end
            return origAppend(self, entries, isLastResult, ...)
        end
    end

    local function WrapOnUpdate(fn)
        if type(fn) ~= "function" or fn == provider._scWrappedOnUpdate then
            return fn
        end
        local wrapped = function(results, ...)
            if auctFilter.active and type(results) == "table" then
                pcall(auctFilter.ScrubInPlace, results)
            end
            return fn(results, ...)
        end
        provider._scWrappedOnUpdate = wrapped
        return wrapped
    end

    if type(provider.onUpdate) == "function" then
        provider.onUpdate = WrapOnUpdate(provider.onUpdate)
    end
    if type(provider.SetOnUpdateCallback) == "function" then
        local origSet = provider.SetOnUpdateCallback
        provider.SetOnUpdateCallback = function(self, cb, ...)
            return origSet(self, WrapOnUpdate(cb), ...)
        end
    end

    local now = (type(GetTime) == "function") and GetTime() or 0
    if auctFilter.armedUntil > 0 and now <= auctFilter.armedUntil then
        auctFilter.active = true
        auctFilter.armedUntil = 0
    end
    return true
end

auctFilter.Disarm = function()
    auctFilter.active = false
    auctFilter.armedUntil = 0
    auctFilter.targetBracketID = nil
end

local function RunAuctionatorMultiSearch(api, optionList, stringList, bracketID)
    local now = (type(GetTime) == "function") and GetTime() or 0
    auctFilter.targetBracketID = bracketID
    auctFilter.armedUntil = now + 1.5
    auctFilter.EnsureHooks()

    local started = false
    -- 1) Prefer MultiSearchAdvanced with structured search options
    if type(api.MultiSearchAdvanced) == "function" then
        local ok = pcall(api.MultiSearchAdvanced, ADDON_NAME, optionList)
        if ok then
            started = true
        elseif #stringList > 0 then
            -- Some Auctionator builds accept advanced strings in MultiSearchAdvanced
            local okAdvStr = pcall(api.MultiSearchAdvanced, ADDON_NAME, stringList)
            if okAdvStr then
                started = true
            end
        end
    end

    -- 2) MultiSearch with advanced search strings fallback
    if not started and type(api.MultiSearch) == "function" and #stringList > 0 then
        local ok = pcall(api.MultiSearch, ADDON_NAME, stringList)
        if ok then
            started = true
        end
    end

    if started then
        auctFilter.EnsureHooks()
        auctFilter.active = true
        return true
    end

    auctFilter.Disarm()
    return false
end

local function TriggerBracketSearch(bracket, onlyKind)
    if not HasAuctionatorAPI() then
        PrintMsg("Auctionator is not loaded. Install and enable Auctionator to use one-click searches.")
        return
    end
    if not IsAuctionHouseOpen() then
        PrintMsg("Open the Auction House before clicking Search.")
        return
    end

    local api = Auctionator.API.v1
    local armorCategory = SafeGetItemClassInfo(4)
    local armorValues = CalculateBracketValues(bracket, nil, false)
    local includeArmor = (onlyKind ~= "weapon")
    local includeWep = (onlyKind == "weapon") or (onlyKind == nil and db and db.buyIncludeWeapons)

    local optionList = {}
    local stringList = {}

    if includeArmor and (not includeWep or (armorValues.hasAnyPrice and armorValues.maxBuyout > 0)) then
        local aOpts = BuildBracketSearchOptions(bracket, armorCategory, armorValues.maxBuyout)
        tinsert(optionList, aOpts)
        tinsert(stringList, BuildBracketSearchString(api, aOpts, bracket, armorCategory))
    end

    if includeWep then
        local weaponCategory = SafeGetItemClassInfo(2)
        local weaponValues = CalculateBracketValues(bracket, nil, true)
        if weaponValues.hasAnyPrice and weaponValues.maxBuyout > 0 then
            local wOpts = BuildBracketSearchOptions(bracket, weaponCategory, weaponValues.maxBuyout)
            tinsert(optionList, wOpts)
            tinsert(stringList, BuildBracketSearchString(api, wOpts, bracket, weaponCategory))
        elseif #optionList == 0 then
            if includeArmor then
                local aOpts = BuildBracketSearchOptions(bracket, armorCategory, armorValues.maxBuyout)
                tinsert(optionList, aOpts)
                tinsert(stringList, BuildBracketSearchString(api, aOpts, bracket, armorCategory))
            end
            local wOpts = BuildBracketSearchOptions(bracket, weaponCategory, weaponValues.maxBuyout)
            tinsert(optionList, wOpts)
            tinsert(stringList, BuildBracketSearchString(api, wOpts, bracket, weaponCategory))
        end
    end

    if RunAuctionatorMultiSearch(api, optionList, stringList, bracket.id) then
        return
    end

    -- 3) MultiSearchExact fallback (if only exact search exists in an older API)
    if type(api.MultiSearchExact) == "function" then
        local exactList = includeWep and {armorCategory, SafeGetItemClassInfo(2)} or {armorCategory}
        local ok = pcall(api.MultiSearchExact, ADDON_NAME, exactList)
        if ok then
            return
        end
    end

    PrintMsg(string.format(
        "Could not start Auctionator search automatically. Filter manually: %s, Uncommon, Req Lvl %d-%d, ilvl %d-%d, Max %s.",
        armorCategory, bracket.minReq, bracket.maxReq, bracket.minIlvl, bracket.maxIlvl,
        FormatMoney(armorValues.maxBuyout)))
end

local function TriggerSearchAllBrackets()
    if not HasAuctionatorAPI() then
        PrintMsg("Auctionator is not loaded. Install and enable Auctionator to use Search All.")
        return
    end
    if not IsAuctionHouseOpen() then
        PrintMsg("Open the Auction House before clicking Search All.")
        return
    end

    local api = Auctionator.API.v1
    local armorCategory = SafeGetItemClassInfo(4)
    local includeWep = db and db.buyIncludeWeapons
    local weaponCategory = includeWep and SafeGetItemClassInfo(2) or nil
    local optionList = {}
    local stringList = {}

    for _, bracket in ipairs(BRACKETS) do
        local armorValues = CalculateBracketValues(bracket, nil, false)
        if armorValues.hasAnyPrice and armorValues.maxBuyout and armorValues.maxBuyout > 0 then
            local opts = BuildBracketSearchOptions(bracket, armorCategory, armorValues.maxBuyout)
            tinsert(optionList, opts)
            tinsert(stringList, BuildBracketSearchString(api, opts, bracket, armorCategory))
        end
        if includeWep and weaponCategory then
            local weaponValues = CalculateBracketValues(bracket, nil, true)
            if weaponValues.hasAnyPrice and weaponValues.maxBuyout and weaponValues.maxBuyout > 0 then
                local wOpts = BuildBracketSearchOptions(bracket, weaponCategory, weaponValues.maxBuyout)
                tinsert(optionList, wOpts)
                tinsert(stringList, BuildBracketSearchString(api, wOpts, bracket, weaponCategory))
            end
        end
    end

    if #optionList == 0 then
        PrintMsg("No brackets have a Max Buyout > 0 right now. Lower Target Profit or click Scan Mats first.")
        return
    end

    if RunAuctionatorMultiSearch(api, optionList, stringList, nil) then
        local scopeLabel = includeWep and "Armor + Weapons" or "Armor"
        PrintMsg(
            string.format("Searching %d profitable bracket filters (%s) in Auctionator...", #optionList, scopeLabel))
        return
    end

    PrintMsg("Could not start Auctionator Search All (MultiSearch API unavailable).")
end

local function TriggerScanMaterials()
    if not HasAuctionatorAPI() then
        PrintMsg("Auctionator is not loaded. Install and enable Auctionator to scan materials.")
        return
    end
    if not IsAuctionHouseOpen() then
        PrintMsg("Open the Auction House before clicking Scan Mats.")
        return
    end

    local api = Auctionator.API.v1
    auctFilter.Disarm()
    local matNames = {}
    for _, mat in ipairs(MATERIALS) do
        local name = SafeGetItemName(mat.id)
        if name and name ~= "" then
            tinsert(matNames, name)
        end
    end
    for _, mat in ipairs(EXTRA_TOOLTIP_MATERIALS) do
        local name = SafeGetItemName(mat.id)
        if name and name ~= "" then
            tinsert(matNames, name)
        end
    end

    if #matNames == 0 then
        PrintMsg("No material names available to scan.")
        return
    end

    -- Prefer MultiSearchExact so Auctionator matches each enchanting material cleanly
    if type(api.MultiSearchExact) == "function" then
        local ok = pcall(api.MultiSearchExact, ADDON_NAME, matNames)
        if ok then
            PrintMsg(string.format("Scanning %d enchanting materials via Auctionator...", #matNames))
            return
        end
    end

    -- Fallback to MultiSearch
    if type(api.MultiSearch) == "function" then
        local ok = pcall(api.MultiSearch, ADDON_NAME, matNames)
        if ok then
            PrintMsg(string.format("Scanning %d enchanting materials via Auctionator...", #matNames))
            return
        end
    end

    PrintMsg("Could not start Auctionator material scan (MultiSearch API unavailable).")
end

-------------------------------------------------------------------------------
-- Shared Frame Styling Helpers
-------------------------------------------------------------------------------
local function SafeSetColorTexture(tex, r, g, b, a)
    if not tex then
        return
    end
    if type(tex.SetColorTexture) == "function" then
        tex:SetColorTexture(r, g, b, a)
    elseif type(tex.SetTexture) == "function" then
        tex:SetTexture(r, g, b, a)
    end
end

local function SafeRegisterEvent(frame, event)
    if frame and type(frame.RegisterEvent) == "function" then
        pcall(frame.RegisterEvent, frame, event)
    end
end

local backdropFrames = {}

local function GetWindowOpacity()
    local op = (db and type(db.windowOpacity) == "number") and db.windowOpacity or DEFAULTS.windowOpacity
    if op < MIN_OPACITY then
        op = MIN_OPACITY
    end
    if op > MAX_OPACITY then
        op = MAX_OPACITY
    end
    return op
end

local function ComputeScaledBackdropAlpha(baseAlpha, opacity)
    baseAlpha = baseAlpha or 0.94
    opacity = opacity or GetWindowOpacity()
    if opacity >= 0.99 then
        if baseAlpha >= 0.90 then
            return 1.0
        end
        return math.min(1.0, baseAlpha + 0.30)
    end
    local scaled = baseAlpha * (opacity / 0.95)
    if scaled < 0.15 then
        scaled = 0.15
    end
    if scaled > 1.0 then
        scaled = 1.0
    end
    return scaled
end

local function ApplyBackdrop(frame, bgAlpha, borderR, borderG, borderB)
    if frame and type(frame.SetBackdrop) == "function" then
        local ap = (db and db.appearance) or {}
        local isFlat = (ap.borderStyle == "flat")
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = isFlat and "Interface\\Buttons\\WHITE8x8" or "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = not isFlat,
            tileSize = 16,
            edgeSize = isFlat and 1 or 14,
            insets = isFlat and { left = 1, right = 1, top = 1, bottom = 1 } or {
                left = 3,
                right = 3,
                top = 3,
                bottom = 3
            }
        })
        frame._scBgAlpha = bgAlpha or 0.94
        if not frame._scBackdropTracked then
            frame._scBackdropTracked = true
            tinsert(backdropFrames, frame)
        end
        local bgR, bgG, bgB = ap.bgR or 0.06, ap.bgG or 0.07, ap.bgB or 0.10
        local brR, brG, brB = ap.borderR or borderR or 0.45, ap.borderG or borderG or 0.48, ap.borderB or borderB or 0.55
        frame:SetBackdropColor(bgR, bgG, bgB, ComputeScaledBackdropAlpha(frame._scBgAlpha))
        frame:SetBackdropBorderColor(brR, brG, brB, 0.95)
    end
end

-------------------------------------------------------------------------------
-- Tooltip Integration (Docked Separate Box + Inline Fallback)
-------------------------------------------------------------------------------
local tooltipBox

local function FormatYieldRange(avg, explicitRange)
    if explicitRange then
        return explicitRange
    end
    if avg >= 4.5 then
        return "4-6x"
    elseif avg >= 3.0 then
        return "2-5x"
    elseif avg >= 2.0 then
        return "2-3x"
    else
        return "1-2x"
    end
end

local function HideTooltipBox(ownerTooltip)
    if not tooltipBox then
        return
    end
    tooltipBox._scClearToken = (tooltipBox._scClearToken or 0) + 1
    if ownerTooltip == nil or tooltipBox.ownerTooltip == ownerTooltip then
        tooltipBox.ownerTooltip = nil
        tooltipBox._scAnchorEdge = nil
        tooltipBox._scAnchorOwner = nil
        tooltipBox:Hide()
    end
end

local function ScheduleHideTooltipBox(ownerTooltip)
    if not tooltipBox or not tooltipBox:IsShown() or tooltipBox.ownerTooltip ~= ownerTooltip then
        return
    end
    tooltipBox._scClearToken = (tooltipBox._scClearToken or 0) + 1
    local tok = tooltipBox._scClearToken
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0, function()
            if tooltipBox and tooltipBox:IsShown() and tooltipBox._scClearToken == tok and tooltipBox.ownerTooltip ==
                ownerTooltip then
                HideTooltipBox(ownerTooltip)
            end
        end)
    else
        HideTooltipBox(ownerTooltip)
    end
end

local function GetOrCreateTooltipBox()
    if tooltipBox then
        return tooltipBox
    end

    local box = CreateFrame("Frame", "SalvageCalcTooltipBox", UIParent, BACKDROP_TEMPLATE)
    box:SetFrameStrata("TOOLTIP")
    box:SetFrameLevel(200)
    box:SetClampedToScreen(true)
    box:EnableMouse(false)
    if type(box.SetBackdrop) == "function" then
        box:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 14,
            insets = {
                left = 3,
                right = 3,
                top = 3,
                bottom = 3
            }
        })
        box:SetBackdropColor(0.05, 0.06, 0.09, ComputeScaledBackdropAlpha(0.94))
        box:SetBackdropBorderColor(0.35, 0.55, 0.78, 0.95)
    end

    local header = box:CreateFontString(nil, "OVERLAY", "GameTooltipHeaderText")
    header:SetPoint("TOPLEFT", box, "TOPLEFT", 10, -8)
    header:SetPoint("TOPRIGHT", box, "TOPRIGHT", -10, -8)
    header:SetJustifyH("LEFT")
    if type(header.SetWordWrap) == "function" then
        header:SetWordWrap(false)
    end
    box.header = header

    local topDiv = box:CreateTexture(nil, "ARTWORK")
    topDiv:SetHeight(1)
    SafeSetColorTexture(topDiv, 0.35, 0.55, 0.78, 0.45)
    box.topDiv = topDiv

    box.matRows = {}
    for i = 1, 3 do
        local leftFS = box:CreateFontString(nil, "OVERLAY", "GameTooltipText")
        leftFS:SetJustifyH("LEFT")
        if type(leftFS.SetWordWrap) == "function" then
            leftFS:SetWordWrap(false)
        end

        local rightFS = box:CreateFontString(nil, "OVERLAY", "GameTooltipText")
        rightFS:SetJustifyH("RIGHT")

        box.matRows[i] = {
            left = leftFS,
            right = rightFS
        }
    end

    local botDiv = box:CreateTexture(nil, "ARTWORK")
    botDiv:SetHeight(1)
    SafeSetColorTexture(botDiv, 0.35, 0.55, 0.78, 0.45)
    box.botDiv = botDiv

    box.valRows = {}
    for i = 1, 3 do
        local leftFS = box:CreateFontString(nil, "OVERLAY", "GameTooltipText")
        leftFS:SetJustifyH("LEFT")
        if type(leftFS.SetWordWrap) == "function" then
            leftFS:SetWordWrap(false)
        end

        local rightFS = box:CreateFontString(nil, "OVERLAY", "GameTooltipText")
        rightFS:SetJustifyH("RIGHT")

        box.valRows[i] = {
            left = leftFS,
            right = rightFS
        }
    end

    box:Hide()
    tooltipBox = box
    return box
end

local function MeasureFontStringWidth(fs)
    if not fs then
        return 0
    end
    if type(fs.GetUnboundedStringWidth) == "function" then
        local w = fs:GetUnboundedStringWidth()
        if w and w > 0 then
            return w
        end
    end
    if type(fs.GetStringWidth) == "function" then
        return fs:GetStringWidth() or 0
    end
    return 0
end

local function RecalcTooltipBoxMinWidth()
    if not tooltipBox then
        return 240
    end
    local minW = MeasureFontStringWidth(tooltipBox.header) + 22
    local matCount = tooltipBox.activeMatCount or 0
    for i = 1, matCount do
        local row = tooltipBox.matRows[i]
        local w = MeasureFontStringWidth(row.left) + MeasureFontStringWidth(row.right) + 28
        if w > minW then
            minW = w
        end
    end
    local valCount = tooltipBox.activeValCount or 0
    for i = 1, valCount do
        local row = tooltipBox.valRows[i]
        local w = MeasureFontStringWidth(row.left) + MeasureFontStringWidth(row.right) + 28
        if w > minW then
            minW = w
        end
    end
    tooltipBox.minContentWidth = minW
    return minW
end

local function PositionTooltipBox(ownerTooltip)
    if not tooltipBox or not ownerTooltip or not ownerTooltip:IsShown() then
        return
    end
    if tooltipBox.isPositioning then
        return
    end
    tooltipBox.isPositioning = true

    if type(ownerTooltip.GetFrameStrata) == "function" and type(tooltipBox.SetFrameStrata) == "function" then
        tooltipBox:SetFrameStrata(ownerTooltip:GetFrameStrata() or "TOOLTIP")
    end
    if type(ownerTooltip.GetFrameLevel) == "function" and type(tooltipBox.SetFrameLevel) == "function" then
        tooltipBox:SetFrameLevel(math.max(200, ownerTooltip:GetFrameLevel() or 200))
    end

    local ownerScale = (type(ownerTooltip.GetScale) == "function" and ownerTooltip:GetScale()) or 1
    if ownerScale > 0 and math.abs((tooltipBox:GetScale() or 1) - ownerScale) > 0.001 then
        tooltipBox:SetScale(ownerScale)
    end

    local ownerWidth = (type(ownerTooltip.GetWidth) == "function" and ownerTooltip:GetWidth()) or 240
    local neededWidth = RecalcTooltipBoxMinWidth()

    local targetWidth = math.floor(ownerWidth + 0.5)
    if targetWidth < 200 then
        targetWidth = math.floor(math.max(ownerWidth, neededWidth) + 0.5)
    end
    if targetWidth < 200 then
        targetWidth = 200
    end
    if math.abs((tooltipBox:GetWidth() or 0) - targetWidth) > 0.5 then
        tooltipBox:SetWidth(targetWidth)
    end

    local boxHeight = tooltipBox:GetHeight() or 140
    local ownerBottom = (type(ownerTooltip.GetBottom) == "function") and ownerTooltip:GetBottom() or nil
    local anchorEdge = (ownerBottom and ownerBottom < (boxHeight + 10)) and "TOP" or "BOTTOM"

    if tooltipBox._scAnchorEdge ~= anchorEdge or tooltipBox._scAnchorOwner ~= ownerTooltip then
        tooltipBox._scAnchorEdge = anchorEdge
        tooltipBox._scAnchorOwner = ownerTooltip
        tooltipBox:ClearAllPoints()
        if anchorEdge == "TOP" then
            tooltipBox:SetPoint("BOTTOMLEFT", ownerTooltip, "TOPLEFT", 0, 3)
        else
            tooltipBox:SetPoint("TOPLEFT", ownerTooltip, "BOTTOMLEFT", 0, -3)
        end
    end

    tooltipBox.isPositioning = false
end

local function GetRareEpicShardInfo(ilvl)
    if ilvl <= 25 then
        return 10978, "1-25" -- Small Glimmering Shard
    elseif ilvl <= 30 then
        return 11084, "26-30" -- Large Glimmering Shard
    elseif ilvl <= 35 then
        return 11138, "31-35" -- Small Glowing Shard
    elseif ilvl <= 40 then
        return 11139, "36-40" -- Large Glowing Shard
    elseif ilvl <= 45 then
        return 11177, "41-45" -- Small Radiant Shard
    elseif ilvl <= 50 then
        return 11178, "46-50" -- Large Radiant Shard
    elseif ilvl <= 55 then
        return 14343, "51-55" -- Small Brilliant Shard
    else
        return 14344, "56+" -- Large Brilliant Shard (+ Nexus Crystal)
    end
end

local function BuildDisenchantTooltipModel(quality, ilvl, isWeapon)
    local profitSilver = math.floor(((db and db.targetProfitSilver) or DEFAULTS.targetProfitSilver) + 0.5)

    if quality == 2 then
        local bracket = GetBracketForItemLevel(ilvl, true)
        if not bracket then
            return nil
        end

        local activeValues = CalculateBracketValues(bracket, nil, isWeapon)
        local baseValues = CalculateBracketValues(bracket, 0, isWeapon)
        local salvagerBonus = (db and db.salvagerBonus) or DEFAULT_SALVAGER_BONUS
        local salvagerValues = CalculateBracketValues(bracket, salvagerBonus, isWeapon)
        local dustPct = tostring(math.floor((activeValues.dustChance or 0.75) * 100 + 0.5)) .. "%"
        local essPct = tostring(math.floor((activeValues.essChance or 0.20) * 100 + 0.5)) .. "%"

        local mats = {{
            id = bracket.dustID,
            pctText = dustPct,
            rangeText = FormatYieldRange(bracket.avgDust, bracket.dustRange),
            price = activeValues.priceDust,
            r = 0.92,
            g = 0.92,
            b = 0.92
        }, {
            id = (isWeapon and bracket.weaponEssID) or bracket.essID,
            pctText = essPct,
            rangeText = FormatYieldRange(bracket.avgEss, bracket.essRange),
            price = activeValues.priceEss,
            r = 0.20,
            g = 0.95,
            b = 0.20
        }}
        if bracket.shardID then
            tinsert(mats, {
                id = bracket.shardID,
                pctText = "5%",
                rangeText = "1x",
                price = activeValues.priceShard,
                r = 0.25,
                g = 0.55,
                b = 1.00
            })
        end

        local vals = nil
        if activeValues.hasAnyPrice then
            vals = {{"Disenchant (net):", FormatMoney(baseValues.breakEven), 1.00, 0.78, 0.35},
                    {"Arcane Salvager (net):", FormatMoney(salvagerValues.breakEven), 0.40, 0.85, 1.00},
                    {string.format("Max Buyout (%ds profit):", profitSilver), FormatMoney(activeValues.maxBuyout), 0.25,
                     1.00, 0.45}}
        end

        local typeLabel = isWeapon and "Weapon" or "Armor"
        return {
            subLabel = string.format("%s, ilvl %d-%d", typeLabel, bracket.minIlvl, bracket.maxIlvl),
            mats = mats,
            vals = vals,
            emptyLabel = "Arcane Salvager (net):",
            hasAnyPrice = activeValues.hasAnyPrice,
            breakEven = activeValues.breakEven,
            maxBuyout = activeValues.maxBuyout,
        }
    end

    if quality ~= 3 and quality ~= 4 then
        return nil
    end

    local shardID, rangeLabel = GetRareEpicShardInfo(ilvl)
    local mats = {}
    local expectedGross = 0
    local hasAnyPrice = false

    if quality == 3 then
        local priceShard = GetEffectivePrice(shardID)
        if ilvl >= 56 then
            local priceNexus = GetEffectivePrice(20725)
            hasAnyPrice = (priceShard > 0) or (priceNexus > 0)
            expectedGross = (0.995 * priceShard) + (0.005 * priceNexus)
            tinsert(mats, {
                id = shardID,
                pctText = "99.5%",
                rangeText = "1x",
                price = priceShard,
                r = 0.25,
                g = 0.55,
                b = 1.00
            })
            tinsert(mats, {
                id = 20725,
                pctText = "0.5%",
                rangeText = "1x",
                price = priceNexus,
                r = 0.72,
                g = 0.35,
                b = 0.98
            })
        else
            hasAnyPrice = (priceShard > 0)
            expectedGross = priceShard
            tinsert(mats, {
                id = shardID,
                pctText = "100%",
                rangeText = "1x",
                price = priceShard,
                r = 0.25,
                g = 0.55,
                b = 1.00
            })
        end
    else
        if ilvl >= 56 then
            local priceNexus = GetEffectivePrice(20725)
            hasAnyPrice = (priceNexus > 0)
            expectedGross = priceNexus
            tinsert(mats, {
                id = 20725,
                pctText = "100%",
                rangeText = "1x",
                price = priceNexus,
                r = 0.72,
                g = 0.35,
                b = 0.98
            })
        else
            local priceShard = GetEffectivePrice(shardID)
            hasAnyPrice = (priceShard > 0)
            expectedGross = 3.0 * priceShard
            tinsert(mats, {
                id = shardID,
                pctText = "100%",
                rangeText = "2-4x",
                price = priceShard,
                r = 0.25,
                g = 0.55,
                b = 1.00
            })
        end
    end

    local vals = nil
    local modelBreakEven, modelMaxBuyout = 0, 0
    if hasAnyPrice then
        local grossRounded = math.floor(expectedGross + 0.5)
        modelBreakEven = math.floor(expectedGross * AH_CUT_MULTIPLIER + 0.5)
        modelMaxBuyout = math.max(0, modelBreakEven - GetTargetProfitCopper())
        vals = {{"Market Value (AH):", FormatMoney(grossRounded), 1.00, 0.85, 0.35},
                {"Disenchant (net -5%):", FormatMoney(modelBreakEven), 0.40, 0.85, 1.00},
                {string.format("Max Buyout (%ds profit):", profitSilver), FormatMoney(modelMaxBuyout), 0.25, 1.00, 0.45}}
    end

    local qualTag = (quality == 4) and "|cffb84dffEpic|r" or "|cff2880ffRare|r"
    return {
        subLabel = string.format("%s, ilvl %s", qualTag, rangeLabel),
        mats = mats,
        vals = vals,
        emptyLabel = "Disenchant (net -5%):",
        hasAnyPrice = hasAnyPrice,
        breakEven = modelBreakEven,
        maxBuyout = modelMaxBuyout,
    }
end

local function ShowTooltipBox(ownerTooltip, model, matPriceFn)
    local box = GetOrCreateTooltipBox()

    -- Match the live tooltip font family & size (supports ElvUI / custom tooltip fonts)
    local fontPath, fontSize, fontFlags
    local ownerName = ownerTooltip and ownerTooltip.GetName and ownerTooltip:GetName()
    local refLine = ownerName and (_G[ownerName .. "TextLeft2"] or _G[ownerName .. "TextLeft1"])
    if refLine and type(refLine.GetFont) == "function" then
        fontPath, fontSize, fontFlags = refLine:GetFont()
    end
    if not fontPath and GameTooltipText and type(GameTooltipText.GetFont) == "function" then
        fontPath, fontSize, fontFlags = GameTooltipText:GetFont()
    end
    local bodySize = math.max(12, math.floor((fontSize or 12) + 0.5))
    local headerSize = math.max(13, bodySize + 1)
    if fontPath and
        (box.appliedFont ~= fontPath or box.appliedSize ~= bodySize or box.appliedFlags ~= (fontFlags or "")) then
        box.appliedFont = fontPath
        box.appliedSize = bodySize
        box.appliedFlags = fontFlags or ""
        box.header:SetFont(fontPath, headerSize, fontFlags or "")
        for i = 1, 3 do
            box.matRows[i].left:SetFont(fontPath, bodySize, fontFlags or "")
            box.matRows[i].right:SetFont(fontPath, bodySize, fontFlags or "")
            box.valRows[i].left:SetFont(fontPath, bodySize, fontFlags or "")
            box.valRows[i].right:SetFont(fontPath, bodySize, fontFlags or "")
        end
    end

    local rowStep = math.max(18, math.ceil(bodySize + 5))
    local iconSize = math.max(13, math.floor(bodySize + 1))
    local headerIconSize = math.max(15, math.floor(headerSize + 1))

    local function BoxMatLeftText(itemID, pctText, rangeText)
        return string.format("|T%s:%d:%d:0:0|t %s |cffaaaaaa(%s %s)|r", tostring(SafeGetItemIcon(itemID)), iconSize,
            iconSize, SafeGetItemName(itemID), pctText, rangeText)
    end

    box.header:SetText(string.format(
        "|TInterface\\AddOns\\SalvageCalc\\icon:%d:%d:0:0|t |cff55ccffSalvage|r|cffffd100Calc|r |cffaaaaaa(%s)|r",
        headerIconSize, headerIconSize, model.subLabel))

    local topDivY = -8 - math.max(18, headerSize + 5) - 3
    box.topDiv:ClearAllPoints()
    box.topDiv:SetPoint("TOPLEFT", box, "TOPLEFT", 8, topDivY)
    box.topDiv:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, topDivY)

    local matStartY = topDivY - 6
    local matCount = math.min(#model.mats, 3)

    for i = 1, 3 do
        local row = box.matRows[i]
        local m = model.mats[i]
        if m then
            local y = matStartY - ((i - 1) * rowStep)
            row.right:ClearAllPoints()
            row.right:SetPoint("TOPRIGHT", box, "TOPRIGHT", -10, y)
            row.right:SetText(matPriceFn(m.price))
            row.right:SetTextColor(1.00, 1.00, 1.00)
            row.right:Show()

            row.left:ClearAllPoints()
            row.left:SetPoint("TOPLEFT", box, "TOPLEFT", 10, y)
            row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
            row.left:SetText(BoxMatLeftText(m.id, m.pctText, m.rangeText))
            row.left:SetTextColor(m.r, m.g, m.b)
            row.left:Show()
        else
            row.left:Hide()
            row.right:Hide()
        end
    end

    local divY = matStartY - (matCount * rowStep) - 4
    box.botDiv:ClearAllPoints()
    box.botDiv:SetPoint("TOPLEFT", box, "TOPLEFT", 8, divY)
    box.botDiv:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, divY)

    local valStartY = divY - 6
    local valCount
    if model.vals and #model.vals > 0 then
        valCount = math.min(#model.vals, 3)
        for i = 1, 3 do
            local row = box.valRows[i]
            local v = model.vals[i]
            if v then
                local y = valStartY - ((i - 1) * rowStep)
                row.right:ClearAllPoints()
                row.right:SetPoint("TOPRIGHT", box, "TOPRIGHT", -10, y)
                row.right:SetText(v[2])
                row.right:SetTextColor(1.00, 1.00, 1.00)
                row.right:Show()

                row.left:ClearAllPoints()
                row.left:SetPoint("TOPLEFT", box, "TOPLEFT", 10, y)
                row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
                row.left:SetText(v[1])
                row.left:SetTextColor(v[3], v[4], v[5])
                row.left:Show()
            else
                row.left:Hide()
                row.right:Hide()
            end
        end
    else
        valCount = 1
        local row = box.valRows[1]
        row.right:ClearAllPoints()
        row.right:SetPoint("TOPRIGHT", box, "TOPRIGHT", -10, valStartY)
        row.right:SetText("|cffaaaaaaNo AH data|r")
        row.right:SetTextColor(0.70, 0.70, 0.70)
        row.right:Show()

        row.left:ClearAllPoints()
        row.left:SetPoint("TOPLEFT", box, "TOPLEFT", 10, valStartY)
        row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
        row.left:SetText(model.emptyLabel or "Disenchant (net):")
        row.left:SetTextColor(0.40, 0.85, 1.00)
        row.left:Show()

        for i = 2, 3 do
            box.valRows[i].left:Hide()
            box.valRows[i].right:Hide()
        end
    end

    local totalHeight = math.abs(valStartY) + (valCount * rowStep) + 8
    box:SetHeight(totalHeight)
    box.activeMatCount = matCount
    box.activeValCount = valCount

    local wasAlreadyShown = box:IsShown() and box.ownerTooltip == ownerTooltip
    box._scClearToken = (box._scClearToken or 0) + 1
    box.ownerTooltip = ownerTooltip
    if not wasAlreadyShown then
        PositionTooltipBox(ownerTooltip)
        box:Show()
    end

    -- Re-sync width and screen-edge flip on next frame after other addons finish modifying GameTooltip
    if not box._scSyncPending and C_Timer and type(C_Timer.After) == "function" then
        box._scSyncPending = true
        C_Timer.After(0, function()
            box._scSyncPending = false
            if tooltipBox and tooltipBox:IsShown() and tooltipBox.ownerTooltip == ownerTooltip and
                ownerTooltip:IsShown() then
                PositionTooltipBox(ownerTooltip)
            end
        end)
    end
end

local function TooltipAlreadyHasSalvagerLines(tooltip)
    local name = tooltip and tooltip.GetName and tooltip:GetName()
    local numLines = tooltip and tooltip.NumLines and tooltip:NumLines() or 0
    if not name or numLines <= 0 then
        return false
    end
    local startLine = math.max(1, numLines - 10)
    for i = numLines, startLine, -1 do
        local leftText = _G[name .. "TextLeft" .. i]
        if leftText and leftText.GetText then
            local text = leftText:GetText()
            if text and (text:find("SalvageCalc", 1, true) or text:find("Arcane Salvager", 1, true)) then
                return true
            end
        end
    end
    return false
end

local function TooltipSaysNotDisenchantable(tooltip)
    local name = tooltip and tooltip.GetName and tooltip:GetName()
    local numLines = tooltip and tooltip.NumLines and tooltip:NumLines() or 0
    if not name or numLines <= 0 then
        return false
    end
    local localizedDeny =
        (type(ITEM_DISENCHANT_NOT_DISENCHANTABLE) == "string" and ITEM_DISENCHANT_NOT_DISENCHANTABLE ~= "") and
            ITEM_DISENCHANT_NOT_DISENCHANTABLE or nil
    for i = 1, numLines do
        local leftText = _G[name .. "TextLeft" .. i]
        if leftText and leftText.GetText then
            local text = leftText:GetText()
            if text then
                if (localizedDeny and text:find(localizedDeny, 1, true)) or text:find("Cannot be disenchanted", 1, true) then
                    return true
                end
            end
        end
    end
    return false
end

local function GetDisenchantableTooltipItem(itemLink, allowRareEpic)
    if not itemLink then
        return nil
    end
    local itemName, _, quality, itemLevel, _, _, _, _, equipLoc, _, sellPrice, classID = SafeGetItemInfo(itemLink)
    if quality == nil then
        return nil
    end
    local instantID, _, _, instantEquipLoc, _, instantClassID = SafeGetItemInfoInstant(itemLink)
    if classID == nil then
        classID = instantClassID
    end
    if not equipLoc or equipLoc == "" then
        equipLoc = instantEquipLoc
    end

    local resolvedID = instantID or tonumber(itemLink)
    if not resolvedID and type(itemLink) == "string" then
        resolvedID = tonumber(itemLink:match("item:(%d+)"))
    end
    if IsItemNonDisenchantable(itemLink, resolvedID, itemName, sellPrice, false) then
        return nil
    end

    if classID ~= 4 and classID ~= 2 then
        return nil
    end
    if type(equipLoc) ~= "string" or equipLoc == "" or NON_DISENCHANTABLE_EQUIP_LOCS[equipLoc] then
        return nil
    end

    if allowRareEpic then
        if quality ~= 2 and quality ~= 3 and quality ~= 4 then
            return nil
        end
    else
        if quality ~= 2 then
            return nil
        end
    end

    local effectiveILvl = SafeGetDetailedItemLevel(itemLink, itemLevel)
    if type(effectiveILvl) ~= "number" or effectiveILvl < 1 then
        return nil
    end
    if quality == 2 and effectiveILvl > 65 then
        return nil
    end
    return effectiveILvl, (classID == 2), quality
end

local function IsInternalScanTooltip(tip)
    if not tip then
        return true
    end
    if nonDETooltipState.scanTip and tip == nonDETooltipState.scanTip then
        return true
    end
    if type(tip.GetName) == "function" and tip:GetName() == "SalvageCalcScanTooltip" then
        return true
    end
    return false
end

local function AddSalvagerTooltipLines(tooltip, itemLink)
    if not tooltip or not db then
        return
    end
    if IsInternalScanTooltip(tooltip) or nonDETooltipState.scanning or nonDETooltipState.inHook then
        return
    end
    local isPrimaryTooltip = (tooltip == GameTooltip or tooltip == ItemRefTooltip)

    if db.enableTooltips == false then
        if isPrimaryTooltip then
            HideTooltipBox(tooltip)
        end
        return
    end

    if not itemLink then
        if isPrimaryTooltip then
            HideTooltipBox(tooltip)
        end
        return
    end

    if TooltipSaysNotDisenchantable(tooltip) then
        if isPrimaryTooltip then
            HideTooltipBox(tooltip)
        end
        return
    end

    nonDETooltipState.inHook = true
    local ilvl, isWeapon, quality = GetDisenchantableTooltipItem(itemLink, true)
    if not ilvl then
        if isPrimaryTooltip then
            HideTooltipBox(tooltip)
        end
        nonDETooltipState.inHook = false
        return
    end

    local model = BuildDisenchantTooltipModel(quality, ilvl, isWeapon)
    if not model then
        if isPrimaryTooltip then
            HideTooltipBox(tooltip)
        end
        nonDETooltipState.inHook = false
        return
    end

    local function MatLeftText(itemID, pctText, rangeText)
        return string.format("|T%s:12:12:0:0|t %s |cffaaaaaa(%s %s)|r", tostring(SafeGetItemIcon(itemID)),
            SafeGetItemName(itemID), pctText, rangeText)
    end

    local function MatPriceText(price)
        if price and price > 0 then
            return FormatMoney(price)
        end
        return "|cff888888N/A|r"
    end

    -- Docked separate tooltip box for primary tooltips (GameTooltip / ItemRefTooltip);
    -- keep comparison tooltips (ShoppingTooltip1/2) clean when Docked Box mode is active
    if db.separateTooltipBox then
        if isPrimaryTooltip then
            ShowTooltipBox(tooltip, model, MatPriceText)
        end
        nonDETooltipState.inHook = false
        return
    end

    if isPrimaryTooltip then
        HideTooltipBox(tooltip)
    end

    if type(tooltip.AddDoubleLine) ~= "function" then
        nonDETooltipState.inHook = false
        return
    end
    if TooltipAlreadyHasSalvagerLines(tooltip) then
        nonDETooltipState.inHook = false
        return
    end

    if type(tooltip.AddLine) == "function" then
        tooltip:AddLine(string.format("|cff55ccffSalvageCalc|r |cff888888(%s)|r", model.subLabel))
    end

    for _, m in ipairs(model.mats) do
        tooltip:AddDoubleLine(MatLeftText(m.id, m.pctText, m.rangeText), MatPriceText(m.price), m.r, m.g, m.b, 1.00,
            1.00, 1.00)
    end

    if model.vals and #model.vals > 0 then
        for _, v in ipairs(model.vals) do
            tooltip:AddDoubleLine(v[1], v[2], v[3], v[4], v[5], 1.00, 1.00, 1.00)
        end
    else
        tooltip:AddDoubleLine(model.emptyLabel or "Disenchant (net):", "|cffaaaaaaNo AH data|r", 0.40, 0.85, 1.00, 0.70,
            0.70, 0.70)
    end
    nonDETooltipState.inHook = false
end

local function AttachTooltipHooks()
    -- Keep docked SalvageCalcTooltipBox synced with primary tooltips on hide, clear, or resize
    local primaryTooltips = {GameTooltip, ItemRefTooltip}
    for _, tip in ipairs(primaryTooltips) do
        if tip and type(tip.HookScript) == "function" then
            pcall(tip.HookScript, tip, "OnHide", function(self)
                HideTooltipBox(self)
            end)
            pcall(tip.HookScript, tip, "OnTooltipCleared", function(self)
                ScheduleHideTooltipBox(self)
            end)
            pcall(tip.HookScript, tip, "OnSizeChanged", function(self)
                if tooltipBox and tooltipBox:IsShown() and tooltipBox.ownerTooltip == self then
                    PositionTooltipBox(self)
                end
            end)
        end
        if tip and type(hooksecurefunc) == "function" and type(tip.ClearLines) == "function" then
            pcall(hooksecurefunc, tip, "ClearLines", function(self)
                ScheduleHideTooltipBox(self)
            end)
        end
    end

    if type(TooltipDataProcessor) == "table" and type(TooltipDataProcessor.AddTooltipPostCall) == "function" and
        type(Enum) == "table" and type(Enum.TooltipDataType) == "table" and Enum.TooltipDataType.Item ~= nil then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if not tooltip or IsInternalScanTooltip(tooltip) or nonDETooltipState.scanning or nonDETooltipState.inHook then
                return
            end
            local itemLink
            if type(data) == "table" and data.hyperlink then
                itemLink = data.hyperlink
            end
            if not itemLink and type(data) == "table" and data.guid and C_Item and type(C_Item.GetItemLinkByGUID) ==
                "function" then
                local ok, guidLink = pcall(C_Item.GetItemLinkByGUID, data.guid)
                if ok and guidLink then
                    itemLink = guidLink
                end
            end
            if not itemLink and type(tooltip.GetItem) == "function" then
                local ok, _, link = pcall(tooltip.GetItem, tooltip)
                if ok and link then
                    itemLink = link
                end
            end
            if not itemLink and type(data) == "table" then
                local fallbackID = data.id or data.itemID
                if fallbackID then
                    itemLink = select(2, SafeGetItemInfo(fallbackID)) or ("item:" .. tostring(fallbackID))
                end
            end
            if itemLink then
                AddSalvagerTooltipLines(tooltip, itemLink)
            elseif tooltip == GameTooltip or tooltip == ItemRefTooltip then
                HideTooltipBox(tooltip)
            end
        end)
    else
        local function OnTooltipSetItem(tooltip)
            if not tooltip or IsInternalScanTooltip(tooltip) or nonDETooltipState.scanning or nonDETooltipState.inHook or
                type(tooltip.GetItem) ~= "function" then
                return
            end
            local ok, _, itemLink = pcall(tooltip.GetItem, tooltip)
            if ok and itemLink then
                AddSalvagerTooltipLines(tooltip, itemLink)
            elseif tooltip == GameTooltip or tooltip == ItemRefTooltip then
                HideTooltipBox(tooltip)
            end
        end

        local tooltipsToHook = {GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2}
        for _, tip in ipairs(tooltipsToHook) do
            if tip and type(tip.HookScript) == "function" then
                pcall(tip.HookScript, tip, "OnTooltipSetItem", OnTooltipSetItem)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- UI Construction & Refresh
-------------------------------------------------------------------------------
local mainFrame
local deFrame
local ToggleDEQueueFrame
local UpdateMinimapButtonVisibility
local UpdateMinimapButtonBadge
local bracketRows = {}
local materialRows = {}
local uiRefs = {}

local BASE_HEIGHT = 368
local DRAWER_HEIGHT = 232
local FRAME_WIDTH = 560

local function FormatRiskLabel(risk)
    if risk == "Yes" then
        return "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:14:14:0:0|t |cffffa500High|r"
    elseif risk == "Medium" then
        return "|cffffd100Med|r"
    else
        return "|cff40ff40Low|r"
    end
end

local function UpdateSessionCounterUI()
    if not uiRefs.sessionText or not db then
        return
    end
    local mailCount = db.cachedMailCount or 0
    local total = currentBagCount + mailCount
    local color = (total >= SESSION_TARGET) and "|cff40ff40" or "|cffffd100"
    local label = db.buyIncludeWeapons and "Uncommon Gear:" or "Uncommon Armor:"
    uiRefs.sessionText:SetText(string.format("%s |cffffffff%d|r bags + |cffffffff%d|r mail = %s%d / %d|r", label,
        currentBagCount, mailCount, color, total, SESSION_TARGET))
end

local function UpdateBracketTableUI()
    if not mainFrame or not db then
        return
    end
    for i, bracket in ipairs(BRACKETS) do
        local row = bracketRows[i]
        if row then
            local values = CalculateBracketValues(bracket, nil, false)
            local wepValues = CalculateBracketValues(bracket, nil, true)
            row.values = values
            row.weaponValues = wepValues
            local isOutlier = type(NS.GetBracketOutlierWarning) == "function" and NS.GetBracketOutlierWarning(bracket, false)
            local learnedTag = values.isLearnedEV and " |cff55ccff*|r" or ""
            row.ilvlText:SetText(string.format("%d-%d%s%s", bracket.minIlvl, bracket.maxIlvl, learnedTag, isOutlier and " |cffffaa00!|r" or ""))
            row.reqText:SetText(string.format("%d-%d", bracket.minReq, bracket.maxReq))

            if values.hasAnyPrice then
                row.breakEvenText:SetText(FormatMoney(values.breakEven))
                row.maxBuyoutText:SetText(FormatMoney(values.maxBuyout))
            else
                row.breakEvenText:SetText("|cff888888N/A|r")
                row.maxBuyoutText:SetText("|cff888888N/A|r")
            end

            row.riskText:SetText(FormatRiskLabel(bracket.risk))
        end
    end
end

local function UpdateMaterialDrawerUI()
    if not mainFrame or not db then
        return
    end
    for i, mat in ipairs(DRAWER_MATERIALS) do
        local row = materialRows[i]
        if row then
            row.icon:SetTexture(SafeGetItemIcon(mat.id))
            local matName = SafeGetItemName(mat.id)
            local isOutlier = type(NS.GetEssenceOutlierWarning) == "function" and NS.GetEssenceOutlierWarning(mat.id)
            row.nameText:SetText((isOutlier and "|cffffaa00!|r " or "") .. matName)

            local live = livePrices[mat.id]
            if live and live > 0 then
                row.livePriceText:SetText(FormatMoney(live))
            else
                row.livePriceText:SetText("|cff888888N/A|r")
            end

            local overrideCopper = db.overrides[mat.id]
            if not row.overrideBox:HasFocus() then
                row.overrideBox:SetText(FormatSilverEditValue(overrideCopper))
            end

            if overrideCopper and overrideCopper > 0 then
                row.nameText:SetTextColor(0.45, 0.90, 1.00)
                row.resetBtn:Enable()
            else
                row.nameText:SetTextColor(0.95, 0.95, 0.95)
                row.resetBtn:Disable()
            end
        end
    end
end

local function UpdateControlsUI()
    if not mainFrame or not db then
        return
    end
    if uiRefs.profitBox and not uiRefs.profitBox:HasFocus() then
        uiRefs.profitBox:SetText(tostring(math.floor((db.targetProfitSilver or 0) + 0.5)))
    end
    if uiRefs.salvagerCheck then
        uiRefs.salvagerCheck:SetChecked(db.salvagerActive)
    end
    if uiRefs.salvagerLabel then
        uiRefs.salvagerLabel:SetText(
            string.format("Arcane Salvager (+%.2g)", db.salvagerBonus or DEFAULT_SALVAGER_BONUS))
    end
    if uiRefs.includeWeaponsCheck then
        uiRefs.includeWeaponsCheck:SetChecked(db.buyIncludeWeapons)
    end
    if uiRefs.minimapCheck then
        uiRefs.minimapCheck:SetChecked(db.showMinimapButton)
    end
    if uiRefs.enableTooltipsCheck then
        uiRefs.enableTooltipsCheck:SetChecked(db.enableTooltips ~= false)
    end
    if uiRefs.tooltipBoxCheck then
        uiRefs.tooltipBoxCheck:SetChecked(db.separateTooltipBox)
        if db.enableTooltips == false then
            uiRefs.tooltipBoxCheck:Disable()
        else
            uiRefs.tooltipBoxCheck:Enable()
        end
    end
    if uiRefs.opacityText then
        local op = GetWindowOpacity()
        uiRefs.opacityText:SetText(string.format("%d%%", math.floor(op * 100 + 0.5)))
        if uiRefs.opacityMinusBtn then
            if op <= MIN_OPACITY + 0.001 then
                uiRefs.opacityMinusBtn:Disable()
            else
                uiRefs.opacityMinusBtn:Enable()
            end
        end
        if uiRefs.opacityPlusBtn then
            if op >= MAX_OPACITY - 0.001 then
                uiRefs.opacityPlusBtn:Disable()
            else
                uiRefs.opacityPlusBtn:Enable()
            end
        end
    end
    if uiRefs.statusText then
        if HasAuctionatorAPI() then
            uiRefs.statusText:SetText("|cff40ff40Auctionator Connected|r")
        else
            uiRefs.statusText:SetText("|cffff9900Auctionator Not Found (Manual Mode)|r")
        end
    end
    if uiRefs.scaleText then
        local scale = db.uiScale or DEFAULTS.uiScale
        uiRefs.scaleText:SetText(string.format("%d%%", math.floor(scale * 100 + 0.5)))
        if uiRefs.scaleMinusBtn then
            if scale <= MIN_UI_SCALE + 0.001 then
                uiRefs.scaleMinusBtn:Disable()
            else
                uiRefs.scaleMinusBtn:Enable()
            end
        end
        if uiRefs.scalePlusBtn then
            if scale >= MAX_UI_SCALE - 0.001 then
                uiRefs.scalePlusBtn:Disable()
            else
                uiRefs.scalePlusBtn:Enable()
            end
        end
    end
end

local function ClampScale(val)
    local num = tonumber(val) or DEFAULTS.uiScale
    if num > 5 then
        num = num / 100
    end
    num = math.floor(num * 20 + 0.5) / 20
    if num < MIN_UI_SCALE then
        num = MIN_UI_SCALE
    end
    if num > MAX_UI_SCALE then
        num = MAX_UI_SCALE
    end
    return num
end

local function SetWindowScale(newScale)
    if not db then
        InitDB()
    end
    local targetScale = ClampScale(newScale)
    db.uiScale = targetScale

    if mainFrame then
        local oldScale = mainFrame:GetScale() or 1.0
        local point, _, relPoint, x, y = mainFrame:GetPoint()
        mainFrame:SetScale(targetScale)
        if point and x and y and oldScale > 0 and targetScale > 0 then
            local ratio = oldScale / targetScale
            local newX = x * ratio
            local newY = y * ratio
            mainFrame:ClearAllPoints()
            mainFrame:SetPoint(point, UIParent, relPoint or "CENTER", newX, newY)
            if type(db.position) == "table" then
                db.position.point = point
                db.position.relativePoint = relPoint or "CENTER"
                db.position.x = newX
                db.position.y = newY
            end
        end
    end

    if deFrame and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
        deFrame:SetScale(targetScale)
    end
    if type(NS.OnScaleChanged) == "function" then
        NS.OnScaleChanged(targetScale)
    end

    UpdateControlsUI()
    if type(NS.ApplyAppearance) == "function" then
        NS.ApplyAppearance()
    end
    return targetScale
end

local function ClampOpacity(val)
    local num = tonumber(val) or DEFAULTS.windowOpacity
    if num > 1.5 then
        num = num / 100
    end
    num = math.floor(num * 20 + 0.5) / 20
    if num < MIN_OPACITY then
        num = MIN_OPACITY
    end
    if num > MAX_OPACITY then
        num = MAX_OPACITY
    end
    return num
end

local function SetWindowOpacity(newOpacity)
    if not db then
        InitDB()
    end
    local targetOp = ClampOpacity(newOpacity)
    db.windowOpacity = targetOp

    local ap = (db and db.appearance) or {}
    local bgR, bgG, bgB = ap.bgR or 0.06, ap.bgG or 0.07, ap.bgB or 0.10
    for _, f in ipairs(backdropFrames) do
        if f and type(f.SetBackdropColor) == "function" then
            f:SetBackdropColor(bgR, bgG, bgB, ComputeScaledBackdropAlpha(f._scBgAlpha, targetOp))
        end
    end
    if tooltipBox and type(tooltipBox.SetBackdropColor) == "function" then
        tooltipBox:SetBackdropColor(bgR, bgG, bgB, ComputeScaledBackdropAlpha(0.94, targetOp))
    end

    UpdateControlsUI()
    return targetOp
end

local function UpdateDrawerLayout()
    if not mainFrame or not db then
        return
    end
    if db.drawerOpen then
        mainFrame:SetHeight(BASE_HEIGHT + DRAWER_HEIGHT)
        uiRefs.drawerContainer:Show()
        uiRefs.drawerToggleBtn:SetText(string.format("Hide Materials (%d)", #DRAWER_MATERIALS))
    else
        mainFrame:SetHeight(BASE_HEIGHT)
        uiRefs.drawerContainer:Hide()
        uiRefs.drawerToggleBtn:SetText(string.format("Material Prices (%d)", #DRAWER_MATERIALS))
    end
    if type(uiRefs.LayoutMainBody) == "function" then
        uiRefs.LayoutMainBody(mainFrame:GetWidth(), mainFrame:GetHeight())
    end
end

local function RefreshAllUI()
    UpdateControlsUI()
    UpdateSessionCounterUI()
    UpdateBracketTableUI()
    UpdateMaterialDrawerUI()
    if type(NS.RefreshRadarUI) == "function" then
        NS.RefreshRadarUI()
    end
    if type(NS.UpdateCraftShuffleOverlay) == "function" then
        NS.UpdateCraftShuffleOverlay()
    end
end

local function SetTargetProfitSilver(newVal)
    if not db then
        return
    end
    local num = tonumber(newVal)
    if not num then
        return
    end
    num = math.max(0, math.floor(num + 0.5))
    db.targetProfitSilver = num
    UpdateControlsUI()
    UpdateBracketTableUI()
    if type(NS.OnTargetProfitChanged) == "function" then
        NS.OnTargetProfitChanged()
    end
end

local function ShowBracketRowTooltip(row)
    if not GameTooltip or not row or not row.bracket then
        return
    end
    local bracket = row.bracket
    local v = row.values or CalculateBracketValues(bracket, nil, false)
    local wv = row.weaponValues or CalculateBracketValues(bracket, nil, true)
    local profitSilver = math.floor(((db and db.targetProfitSilver) or 20) + 0.5)

    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine(string.format("Uncommon Bracket: ilvl %d-%d (Req %d-%d)", bracket.minIlvl, bracket.maxIlvl,
        bracket.minReq, bracket.maxReq), 1.0, 0.82, 0.0)
    GameTooltip:AddLine(string.format("Arcane Salvager Bonus: +%.2g avg Dust/Ess | +0 Shard", v.salvagerBonus or 0),
        0.75, 0.85, 1.0)
    GameTooltip:AddLine(" ")

    local function SourceTag(src)
        if src == "override" then
            return " |cff55ccff[Override]|r"
        end
        if src == "ah" then
            return " |cff40ff40[AH]|r"
        end
        if src == "derived" then
            return " |cffffd100[1/3 Greater]|r"
        end
        return " |cff888888[No Price]|r"
    end

    GameTooltip:AddDoubleLine(string.format("75%% / 20%%W x %.1f %s:", v.effDust or bracket.avgDust,
        SafeGetItemName(bracket.dustID)), FormatMoney(v.priceDust) .. SourceTag(v.srcDust), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine(string.format("20%% / 75%%W x %.1f %s:", v.effEss or bracket.avgEss,
        SafeGetItemName(bracket.essID)), FormatMoney(v.priceEss) .. SourceTag(v.srcEss), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine(string.format("5%% x 1.0 %s:", SafeGetItemName(bracket.shardID)),
        FormatMoney(v.priceShard) .. SourceTag(v.srcShard), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Armor (75% Dust / 20% Ess / 5% Shard):", 1.0, 0.85, 0.40)
    GameTooltip:AddDoubleLine("  Break-Even (-5% AH):", FormatMoney(v.breakEven), 0.40, 0.85, 1.00, 1, 1, 1)
    GameTooltip:AddDoubleLine(string.format("  Max Buyout (%ds profit):", profitSilver), FormatMoney(v.maxBuyout), 0.25,
        1.00, 0.45, 1, 1, 1)

    local wepEnabled = db and db.buyIncludeWeapons
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(wepEnabled and "Weapon (20% Dust / 75% Ess / 5% Shard) [Included]:" or
                            "Weapon (20% Dust / 75% Ess / 5% Shard):", wepEnabled and 0.40 or 0.70,
        wepEnabled and 1.00 or 0.70, wepEnabled and 0.55 or 0.70)
    GameTooltip:AddDoubleLine("  Break-Even (-5% AH):", FormatMoney(wv.breakEven), 0.40, 0.85, 1.00, 1, 1, 1)
    GameTooltip:AddDoubleLine(string.format("  Max Buyout (%ds profit):", profitSilver), FormatMoney(wv.maxBuyout),
        0.25, 1.00, 0.45, 1, 1, 1)

    if bracket.risk == "Yes" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("High Variance: Heavy reliance on Essence/Shard rolls.", 1.0, 0.65, 0.0, true)
    elseif bracket.risk == "Medium" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Medium Variance: Moderate Essence/Shard value share.", 1.0, 0.82, 0.0, true)
    end
    if v.isLearnedEV and v.learnedMatAvgs then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format("|cff55ccffLearned EV Active (%d recorded DEs):|r", v.learnedSamples or 0), 0.35, 0.85, 1.0)
        for mID, info in pairs(v.learnedMatAvgs) do
            if info and info.avg and info.avg > 0 then
                GameTooltip:AddDoubleLine(
                    string.format("  %s (%.2fx/DE):", SafeGetItemName(mID), info.avg),
                    FormatMoney(math.floor((info.avg * (info.price or 0)) + 0.5)),
                    0.75, 0.90, 1.0, 1, 1, 1
                )
            end
        end
    end
    if type(NS.GetBracketOutlierWarning) == "function" then
        local isOut, outMsg = NS.GetBracketOutlierWarning(bracket, false)
        if isOut and outMsg then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cffffaa33" .. outMsg .. "|r", 1.0, 0.75, 0.25, true)
        end
    end
    GameTooltip:Show()
end

local function CreateMainFrame()
    if not db then
        InitDB()
    end
    if mainFrame then
        return mainFrame
    end

    mainFrame = CreateFrame("Frame", "SalvageCalcFrame", UIParent, BACKDROP_TEMPLATE)
    mainFrame:SetSize(FRAME_WIDTH, BASE_HEIGHT)
    mainFrame:SetScale(db.uiScale or DEFAULTS.uiScale)
    mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    mainFrame:SetMovable(true)
    mainFrame:EnableMouse(true)
    mainFrame:RegisterForDrag("LeftButton")
    mainFrame:SetClampedToScreen(true)
    mainFrame:SetFrameStrata("HIGH")
    if type(mainFrame.SetToplevel) == "function" then mainFrame:SetToplevel(true) end
    ApplyBackdrop(mainFrame, 0.96, 0.35, 0.55, 0.78)

    mainFrame:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    mainFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        if db and point and relativePoint then
            db.position = {
                point = point,
                relativePoint = relativePoint,
                x = x,
                y = y
            }
        end
    end)

    if db and type(db.position) == "table" and db.position.point then
        mainFrame:ClearAllPoints()
        mainFrame:SetPoint(db.position.point, UIParent, db.position.relativePoint or "CENTER", db.position.x or 0,
            db.position.y or 0)
    end

    if type(UISpecialFrames) == "table" then
        tinsert(UISpecialFrames, "SalvageCalcFrame")
    end

    -- Header Bar
    local titleIcon = mainFrame:CreateTexture(nil, "ARTWORK")
    titleIcon:SetSize(20, 20)
    titleIcon:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 12, -10)
    titleIcon:SetTexture("Interface\\AddOns\\SalvageCalc\\icon")
    titleIcon:SetTexCoord(0.06, 0.94, 0.06, 0.94)

    local title = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", titleIcon, "RIGHT", 6, 0)
    title:SetText(string.format("|cff55ccffSalvage|r|cffffd100Calc|r |cff888888v%s|r", ADDON_VERSION))

    local statusText = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusText:SetPoint("TOPLEFT", titleIcon, "BOTTOMLEFT", 0, -2)
    uiRefs.statusText = statusText

    local closeBtn = CreateFrame("Button", nil, mainFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -4, -4)

    local refreshBtn = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
    refreshBtn:SetSize(62, 22)
    refreshBtn:SetPoint("RIGHT", closeBtn, "LEFT", -3, 0)
    refreshBtn:SetText("Refresh")
    refreshBtn:SetScript("OnClick", function()
        RefreshLivePrices()
        ScanBagsForUncommonArmor()
        deLastHadSalvagerBuff = HasArcaneSalvagerBuff()
        ScanMailboxForUncommonArmor()
        RefreshAllUI()
        PrintMsg("Prices and inventory counts refreshed.")
    end)
    refreshBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Refresh Prices", 1, 0.82, 0)
        GameTooltip:AddLine("Reloads latest material prices from Auctionator and recounts bags/mail.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    refreshBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    local scanMatsBtn = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
    scanMatsBtn:SetSize(84, 22)
    scanMatsBtn:SetPoint("RIGHT", refreshBtn, "LEFT", -4, 0)
    scanMatsBtn:SetText("Scan Mats")
    scanMatsBtn:SetScript("OnClick", function()
        TriggerScanMaterials()
    end)
    scanMatsBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Scan Enchanting Materials", 1, 0.82, 0)
        GameTooltip:AddLine(string.format(
            "Runs an exact Auctionator search for all %d dusts, essences, and shards while the AH is open.", #MATERIALS),
            1, 1, 1, true)
        GameTooltip:AddLine("Table prices update automatically as soon as the scan finishes.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    scanMatsBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    -- Appearance / Options Button
    local appearanceBtn = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
    appearanceBtn:SetSize(96, 22)
    appearanceBtn:SetPoint("RIGHT", scanMatsBtn, "LEFT", -6, 0)
    appearanceBtn:SetText("Appearance")
    appearanceBtn:SetScript("OnClick", function()
        if type(NS.ToggleOptionsFrame) == "function" then
            NS.ToggleOptionsFrame()
        end
    end)
    appearanceBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Appearance & Theme Options (/sc options)", 1, 0.82, 0)
        GameTooltip:AddLine("Customize themes, background/border colors, text size, UI scale, and opacity.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    appearanceBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    -- Divider under header
    local headerDiv = mainFrame:CreateTexture(nil, "ARTWORK")
    SafeSetColorTexture(headerDiv, 0.35, 0.55, 0.78, 0.45)
    headerDiv:SetHeight(1)
    headerDiv:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 12, -44)
    headerDiv:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -12, -44)

    -- Controls Panel
    local controlsFrame = CreateFrame("Frame", nil, mainFrame, BACKDROP_TEMPLATE)
    controlsFrame:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 12, -50)
    controlsFrame:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -12, -50)
    controlsFrame:SetHeight(56)
    ApplyBackdrop(controlsFrame, 0.55, 0.30, 0.35, 0.45)

    -- Target Profit (silver) + stepper buttons
    local profitLabel = controlsFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    profitLabel:SetPoint("TOPLEFT", controlsFrame, "TOPLEFT", 10, -10)
    profitLabel:SetText("Target Profit (s):")

    local minusBtn = CreateFrame("Button", nil, controlsFrame, "UIPanelButtonTemplate")
    minusBtn:SetSize(30, 20)
    minusBtn:SetPoint("LEFT", profitLabel, "RIGHT", 6, 0)
    minusBtn:SetText("-1s")
    minusBtn:SetScript("OnClick", function()
        SetTargetProfitSilver((db.targetProfitSilver or 20) - 1)
    end)

    local profitBox = CreateFrame("EditBox", nil, controlsFrame, "InputBoxTemplate")
    profitBox:SetSize(44, 20)
    profitBox:SetPoint("LEFT", minusBtn, "RIGHT", 8, 0)
    profitBox:SetAutoFocus(false)
    profitBox:SetNumeric(true)
    profitBox:SetMaxLetters(5)
    profitBox:SetJustifyH("CENTER")
    profitBox:SetScript("OnEnterPressed", function(self)
        SetTargetProfitSilver(self:GetText())
        self:ClearFocus()
    end)
    profitBox:SetScript("OnEditFocusLost", function(self)
        SetTargetProfitSilver(self:GetText())
    end)
    profitBox:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(math.floor((db.targetProfitSilver or 20) + 0.5)))
        self:ClearFocus()
    end)
    uiRefs.profitBox = profitBox

    local plusBtn = CreateFrame("Button", nil, controlsFrame, "UIPanelButtonTemplate")
    plusBtn:SetSize(32, 20)
    plusBtn:SetPoint("LEFT", profitBox, "RIGHT", 6, 0)
    plusBtn:SetText("+1s")
    plusBtn:SetScript("OnClick", function()
        SetTargetProfitSilver((db.targetProfitSilver or 20) + 1)
    end)

    -- Arcane Salvager Active Checkbox
    local salvagerCheck = CreateFrame("CheckButton", nil, controlsFrame, "UICheckButtonTemplate")
    salvagerCheck:SetSize(22, 22)
    salvagerCheck:SetPoint("LEFT", plusBtn, "RIGHT", 10, 0)
    salvagerCheck:SetScript("OnClick", function(self)
        db.salvagerActive = self:GetChecked() and true or false
        UpdateBracketTableUI()
        if type(NS.OnSalvagerActiveChanged) == "function" then
            NS.OnSalvagerActiveChanged()
        end
    end)
    salvagerCheck:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Arcane Salvager Bonus", 1, 0.82, 0)
            GameTooltip:AddLine(string.format(
                "50%% chance for +1 extra Dust or Essence (+%.2g avg per roll; Shards unchanged).",
                db.salvagerBonus or DEFAULT_SALVAGER_BONUS), 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    salvagerCheck:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    uiRefs.salvagerCheck = salvagerCheck

    local salvagerLabel = controlsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    salvagerLabel:SetPoint("LEFT", salvagerCheck, "RIGHT", 1, 0)
    salvagerLabel:SetText("Arcane Salvager (+0.5)")
    uiRefs.salvagerLabel = salvagerLabel

    -- Include Weapons Checkbox (top-right of Controls Panel, synced with Buy Queue)
    local includeWeaponsLabel = controlsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    includeWeaponsLabel:SetPoint("TOPRIGHT", controlsFrame, "TOPRIGHT", -10, -10)
    includeWeaponsLabel:SetText("Include Weapons")

    local includeWeaponsCheck = CreateFrame("CheckButton", nil, controlsFrame, "UICheckButtonTemplate")
    includeWeaponsCheck:SetSize(22, 22)
    includeWeaponsCheck:SetPoint("RIGHT", includeWeaponsLabel, "LEFT", -1, 0)
    includeWeaponsCheck:SetScript("OnClick", function(self)
        db.buyIncludeWeapons = self:GetChecked() and true or false
        ScanBagsForUncommonArmor()
        ScanMailboxForUncommonArmor()
        RefreshAllUI()
        if type(NS.OnIncludeWeaponsChanged) == "function" then
            NS.OnIncludeWeaponsChanged()
        end
    end)
    includeWeaponsCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Include Weapons (Synced with Buy Queue)", 1, 0.82, 0)
        GameTooltip:AddLine(
            "Checked: Search & Search All also query Uncommon Weapons at their 20% Dust / 75% Essence / 5% Shard Max Buyout, and session counts include Uncommon Weapons.",
            1, 1, 1, true)
        GameTooltip:AddLine("Two-way synced with the Include Weapons toggle in Buy Queue.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    includeWeaponsCheck:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    uiRefs.includeWeaponsCheck = includeWeaponsCheck

    -- Session Counter
    local sessionText = controlsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sessionText:SetPoint("BOTTOMLEFT", controlsFrame, "BOTTOMLEFT", 10, 8)
    uiRefs.sessionText = sessionText

    -- Minimap Button Checkbox (bottom-right of Controls Panel)
    local minimapLabel = controlsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    minimapLabel:SetPoint("BOTTOMRIGHT", controlsFrame, "BOTTOMRIGHT", -10, 8)
    minimapLabel:SetText("Minimap")

    local minimapCheck = CreateFrame("CheckButton", nil, controlsFrame, "UICheckButtonTemplate")
    minimapCheck:SetSize(22, 22)
    minimapCheck:SetPoint("RIGHT", minimapLabel, "LEFT", -1, 0)
    minimapCheck:SetScript("OnClick", function(self)
        db.showMinimapButton = self:GetChecked() and true or false
        if UpdateMinimapButtonVisibility then
            UpdateMinimapButtonVisibility(true)
        end
    end)
    minimapCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Minimap Button", 1, 0.82, 0)
        GameTooltip:AddLine("Show a draggable SalvageCalc button on the Minimap.", 1, 1, 1, true)
        GameTooltip:AddLine("Left-click: DE Queue  |  Right-click: SalvageCalc  |  Shift-click: Buy Queue", 0.75, 0.85,
            1.0, true)
        GameTooltip:Show()
    end)
    minimapCheck:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    uiRefs.minimapCheck = minimapCheck

    -- Tooltip Box Checkbox (next to Minimap checkbox)
    local tooltipBoxLabel = controlsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tooltipBoxLabel:SetPoint("RIGHT", minimapCheck, "LEFT", -8, 0)
    tooltipBoxLabel:SetText("Box")

    local tooltipBoxCheck = CreateFrame("CheckButton", nil, controlsFrame, "UICheckButtonTemplate")
    tooltipBoxCheck:SetSize(22, 22)
    tooltipBoxCheck:SetPoint("RIGHT", tooltipBoxLabel, "LEFT", -1, 0)
    tooltipBoxCheck:SetScript("OnClick", function(self)
        db.separateTooltipBox = self:GetChecked() and true or false
        HideTooltipBox()
    end)
    tooltipBoxCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Separate Tooltip Box", 1, 0.82, 0)
        GameTooltip:AddLine("Checked: Show SalvageCalc in its own docked card below GameTooltip.", 1, 1, 1, true)
        GameTooltip:AddLine("Unchecked: Show inline inside GameTooltip (same as /sc tooltip).", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    tooltipBoxCheck:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    uiRefs.tooltipBoxCheck = tooltipBoxCheck

    -- Enable Item Tooltips Checkbox (next to Box checkbox)
    local enableTooltipsLabel = controlsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    enableTooltipsLabel:SetPoint("RIGHT", tooltipBoxCheck, "LEFT", -8, 0)
    enableTooltipsLabel:SetText("Tooltips")

    local enableTooltipsCheck = CreateFrame("CheckButton", nil, controlsFrame, "UICheckButtonTemplate")
    enableTooltipsCheck:SetSize(22, 22)
    enableTooltipsCheck:SetPoint("RIGHT", enableTooltipsLabel, "LEFT", -1, 0)
    enableTooltipsCheck:SetScript("OnClick", function(self)
        db.enableTooltips = self:GetChecked() and true or false
        HideTooltipBox()
        UpdateControlsUI()
    end)
    enableTooltipsCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Enable Item Tooltips (/sc tooltips)", 1, 0.82, 0)
        GameTooltip:AddLine(
            "Uncheck to disable SalvageCalc's item tooltip integration independently while keeping the calculator, Buy Queue, and DE Queue active.",
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    enableTooltipsCheck:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    uiRefs.enableTooltipsCheck = enableTooltipsCheck

    -- Bracket Table Header
    local tableTopY = -114
    local colOffsets = {
        ilvl = 16,
        req = 78,
        breakEven = 148,
        maxBuyout = 266,
        risk = 388,
        search = 464
    }

    local headerBg = mainFrame:CreateTexture(nil, "BACKGROUND")
    SafeSetColorTexture(headerBg, 0.18, 0.24, 0.34, 0.75)
    headerBg:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 12, tableTopY)
    headerBg:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -12, tableTopY)
    headerBg:SetHeight(22)

    local function MakeColHeader(text, xOffset)
        local fs = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", headerBg, "LEFT", xOffset - 12, 0)
        fs:SetText(text)
        return fs
    end

    uiRefs.colHeaders = {
        ilvl = MakeColHeader("ilvl", colOffsets.ilvl),
        req = MakeColHeader("Req Lvl", colOffsets.req),
        breakEven = MakeColHeader("Break-Even", colOffsets.breakEven),
        maxBuyout = MakeColHeader("Max Buyout", colOffsets.maxBuyout),
        risk = MakeColHeader("Risk", colOffsets.risk),
        search = MakeColHeader("Action", colOffsets.search + 12),
    }

    -- Bracket Rows (8 rows inside ScrollFrame)
    local rowHeight = 24
    local bracketScroll = CreateFrame("ScrollFrame", "SalvageCalcBracketScrollFrame", mainFrame, "UIPanelScrollFrameTemplate")
    bracketScroll:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 12, tableTopY - 22)
    bracketScroll:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -32, 42)
    uiRefs.bracketScroll = bracketScroll

    local bracketChild = CreateFrame("Frame", nil, bracketScroll)
    bracketChild:SetSize(FRAME_WIDTH - 48, #BRACKETS * rowHeight)
    bracketScroll:SetScrollChild(bracketChild)
    uiRefs.bracketChild = bracketChild

    for i, bracket in ipairs(BRACKETS) do
        local row = CreateFrame("Frame", nil, bracketChild)
        row:SetPoint("TOPLEFT", bracketChild, "TOPLEFT", 0, -(i - 1) * rowHeight)
        row:SetPoint("TOPRIGHT", bracketChild, "TOPRIGHT", 0, -(i - 1) * rowHeight)
        row:SetHeight(rowHeight)
        row:EnableMouse(true)
        row.bracket = bracket

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        if i % 2 == 0 then
            SafeSetColorTexture(bg, 0.12, 0.14, 0.19, 0.55)
        else
            SafeSetColorTexture(bg, 0.08, 0.09, 0.13, 0.35)
        end
        row.bg = bg

        local highlight = row:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints(row)
        SafeSetColorTexture(highlight, 0.30, 0.50, 0.80, 0.22)

        row:SetScript("OnEnter", function(self)
            ShowBracketRowTooltip(self)
        end)
        row:SetScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)

        local ilvlText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        ilvlText:SetPoint("LEFT", row, "LEFT", colOffsets.ilvl - 12, 0)
        row.ilvlText = ilvlText

        local reqText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        reqText:SetPoint("LEFT", row, "LEFT", colOffsets.req - 12, 0)
        row.reqText = reqText

        local breakEvenText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        breakEvenText:SetPoint("LEFT", row, "LEFT", colOffsets.breakEven - 12, 0)
        row.breakEvenText = breakEvenText

        local maxBuyoutText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        maxBuyoutText:SetPoint("LEFT", row, "LEFT", colOffsets.maxBuyout - 12, 0)
        row.maxBuyoutText = maxBuyoutText

        local riskText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        riskText:SetPoint("LEFT", row, "LEFT", colOffsets.risk - 12, 0)
        row.riskText = riskText

        local searchBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        searchBtn:SetSize(68, 20)
        searchBtn:SetPoint("LEFT", row, "LEFT", colOffsets.search - 12, 0)
        searchBtn:SetText("Search")
        searchBtn:SetScript("OnClick", function()
            TriggerBracketSearch(bracket)
        end)
        row.searchBtn = searchBtn

        bracketRows[i] = row
    end

    -- Collapsible Material Prices Drawer Toggle Button
    local footerRowY = tableTopY - 22 - (#BRACKETS * rowHeight) - 8
    local drawerToggleBtn = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
    drawerToggleBtn:SetSize(142, 22)
    drawerToggleBtn:SetPoint("BOTTOMLEFT", mainFrame, "BOTTOMLEFT", 12, 12)
    drawerToggleBtn:SetScript("OnClick", function()
        db.drawerOpen = not db.drawerOpen
        UpdateDrawerLayout()
        if db.drawerOpen then
            UpdateMaterialDrawerUI()
        end
    end)
    uiRefs.drawerToggleBtn = drawerToggleBtn

    local searchAllBtn = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
    searchAllBtn:SetSize(86, 22)
    searchAllBtn:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -12, 12)
    searchAllBtn:SetText("Search All")
    searchAllBtn:SetScript("OnClick", function()
        TriggerSearchAllBrackets()
    end)
    searchAllBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Search All Profitable Brackets", 1, 0.82, 0)
        GameTooltip:AddLine("Sends every bracket with Max Buyout > 0 to Auctionator in one sweep.", 1, 1, 1, true)
        GameTooltip:AddLine("Tip: Sort Auctionator results by Price.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    searchAllBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    local dashboardBtn = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
    dashboardBtn:SetSize(94, 22)
    dashboardBtn:SetPoint("RIGHT", searchAllBtn, "LEFT", -6, 0)
    dashboardBtn:SetText("Dashboard")
    dashboardBtn:SetScript("OnClick", function()
        if type(NS.ToggleDashboardFrame) == "function" then
            NS.ToggleDashboardFrame()
        end
    end)
    dashboardBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Analytics Dashboard (/sc dash)", 1, 0.82, 0)
        GameTooltip:AddLine("Opens the Profit, ROI, RNG Luck, Bracket & Mat Analytics Dashboard.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    dashboardBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    local deQueueBtn = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
    deQueueBtn:SetSize(86, 22)
    deQueueBtn:SetPoint("RIGHT", dashboardBtn, "LEFT", -6, 0)
    deQueueBtn:SetText("DE Queue")
    deQueueBtn:SetScript("OnClick", function()
        if type(ToggleDEQueueFrame) == "function" then
            ToggleDEQueueFrame()
        end
    end)
    deQueueBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Disenchant Queue (/sc de)", 1, 0.82, 0)
        GameTooltip:AddLine("Opens the one-click Disenchant Queue & Session/Lifetime history window.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    deQueueBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    local buyQueueBtn = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
    buyQueueBtn:SetSize(90, 22)
    buyQueueBtn:SetPoint("RIGHT", deQueueBtn, "LEFT", -6, 0)
    buyQueueBtn:SetText("Buy Queue")
    buyQueueBtn:SetScript("OnClick", function()
        if type(NS.ToggleBuyQueueFrame) == "function" then
            NS.ToggleBuyQueueFrame()
        end
    end)
    buyQueueBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Auto-Buy Queue / Sniper (/sc buy)", 1, 0.82, 0)
        GameTooltip:AddLine(
            "Scans the Auction House for profitable Uncommon items and lets you buy with one click or mouse-wheel spin.",
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    buyQueueBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    -- Collapsible Material Prices Drawer Container
    local drawerContainer = CreateFrame("Frame", nil, mainFrame, BACKDROP_TEMPLATE)
    drawerContainer:SetPoint("TOPLEFT", drawerToggleBtn, "BOTTOMLEFT", 0, -6)
    drawerContainer:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -12, 16)
    if type(drawerContainer.SetClipsChildren) == "function" then
        drawerContainer:SetClipsChildren(true)
    end
    ApplyBackdrop(drawerContainer, 0.72, 0.30, 0.36, 0.48)
    uiRefs.drawerContainer = drawerContainer

    uiRefs.LayoutMainBody = function(w, h)
        if not uiRefs.bracketScroll then return end
        local bScroll = uiRefs.bracketScroll
        if uiRefs.bracketChild then
            uiRefs.bracketChild:SetWidth(math.max(200, (w or mainFrame:GetWidth()) - 48))
        end
        bScroll:ClearAllPoints()
        drawerToggleBtn:ClearAllPoints()
        searchAllBtn:ClearAllPoints()
        if db and db.drawerOpen then
            local bH = math.max(48, math.min(#BRACKETS * rowHeight, (h or mainFrame:GetHeight()) - 136 - DRAWER_HEIGHT - 38))
            bScroll:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 12, tableTopY - 22)
            bScroll:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -32, tableTopY - 22)
            bScroll:SetHeight(bH)
            drawerToggleBtn:SetPoint("TOPLEFT", bScroll, "BOTTOMLEFT", 0, -6)
            searchAllBtn:SetPoint("TOPRIGHT", bScroll, "BOTTOMRIGHT", 20, -6)
        else
            bScroll:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 12, tableTopY - 22)
            bScroll:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -32, 42)
            drawerToggleBtn:SetPoint("BOTTOMLEFT", mainFrame, "BOTTOMLEFT", 12, 12)
            searchAllBtn:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -12, 12)
        end
        if type(bScroll.UpdateScrollChildRect) == "function" then
            bScroll:UpdateScrollChildRect()
        end
        local sc = _G.SalvageCalcMatScrollFrame
        if sc then
            if sc.GetScrollChild and sc:GetScrollChild() then
                sc:GetScrollChild():SetWidth(math.max(200, (w or mainFrame:GetWidth()) - 64))
            end
            if type(sc.UpdateScrollChildRect) == "function" then
                sc:UpdateScrollChildRect()
            end
        end
        if type(uiRefs.LayoutMainColumns) == "function" then
            uiRefs.LayoutMainColumns(w or mainFrame:GetWidth())
        end
    end

    uiRefs.LayoutMainColumns = function(w)
        local innerW = math.max(300, (w or mainFrame:GetWidth()) - 48)
        local xIlvl = 4
        local xReq = math.floor(innerW * 0.15)
        local xBreak = math.floor(innerW * 0.31)
        local xBuy = math.floor(innerW * 0.51)
        local xRisk = math.floor(innerW * 0.71)
        if uiRefs.colHeaders then
            local ch = uiRefs.colHeaders
            if ch.ilvl then ch.ilvl:ClearAllPoints(); ch.ilvl:SetPoint("LEFT", headerBg, "LEFT", xIlvl, 0) end
            if ch.req then ch.req:ClearAllPoints(); ch.req:SetPoint("LEFT", headerBg, "LEFT", xReq, 0) end
            if ch.breakEven then ch.breakEven:ClearAllPoints(); ch.breakEven:SetPoint("LEFT", headerBg, "LEFT", xBreak, 0) end
            if ch.maxBuyout then ch.maxBuyout:ClearAllPoints(); ch.maxBuyout:SetPoint("LEFT", headerBg, "LEFT", xBuy, 0) end
            if ch.risk then ch.risk:ClearAllPoints(); ch.risk:SetPoint("LEFT", headerBg, "LEFT", xRisk, 0) end
            if ch.search then ch.search:ClearAllPoints(); ch.search:SetPoint("RIGHT", headerBg, "RIGHT", -38, 0) end
        end
        for _, row in ipairs(bracketRows or {}) do
            if row.ilvlText then row.ilvlText:ClearAllPoints(); row.ilvlText:SetPoint("LEFT", row, "LEFT", xIlvl, 0) end
            if row.reqText then row.reqText:ClearAllPoints(); row.reqText:SetPoint("LEFT", row, "LEFT", xReq, 0) end
            if row.breakEvenText then row.breakEvenText:ClearAllPoints(); row.breakEvenText:SetPoint("LEFT", row, "LEFT", xBreak, 0) end
            if row.maxBuyoutText then row.maxBuyoutText:ClearAllPoints(); row.maxBuyoutText:SetPoint("LEFT", row, "LEFT", xBuy, 0) end
            if row.riskText then row.riskText:ClearAllPoints(); row.riskText:SetPoint("LEFT", row, "LEFT", xRisk, 0) end
            if row.searchBtn then row.searchBtn:ClearAllPoints(); row.searchBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0) end
        end

        local dW = math.max(300, (w or mainFrame:GetWidth()) - 64)
        local xLive = math.floor(dW * 0.42)
        local xOver = math.floor(dW * 0.64)
        local dHdrBg = uiRefs.dHeaderBg
        if uiRefs.drawerHeaders and dHdrBg then
            local dh = uiRefs.drawerHeaders
            if dh.mat then dh.mat:ClearAllPoints(); dh.mat:SetPoint("LEFT", dHdrBg, "LEFT", 8, 0) end
            if dh.live then dh.live:ClearAllPoints(); dh.live:SetPoint("LEFT", dHdrBg, "LEFT", xLive + 4, 0) end
            if dh.over then dh.over:ClearAllPoints(); dh.over:SetPoint("LEFT", dHdrBg, "LEFT", xOver + 4, 0) end
        end
        for _, r in ipairs(materialRows or {}) do
            if r.nameText then
                r.nameText:SetWidth(math.max(70, xLive - 34))
            end
            if r.livePriceText then
                r.livePriceText:ClearAllPoints()
                r.livePriceText:SetPoint("LEFT", r, "LEFT", xLive, 0)
            end
            if r.overrideBox then
                r.overrideBox:ClearAllPoints()
                r.overrideBox:SetPoint("LEFT", r, "LEFT", xOver, 0)
            end
            if r.resetBtn then
                r.resetBtn:ClearAllPoints()
                r.resetBtn:SetPoint("RIGHT", r, "RIGHT", -4, 0)
            end
        end
    end

    -- Drawer Column Headers
    local dHeaderBg = drawerContainer:CreateTexture(nil, "BACKGROUND")
    SafeSetColorTexture(dHeaderBg, 0.16, 0.21, 0.30, 0.80)
    dHeaderBg:SetPoint("TOPLEFT", drawerContainer, "TOPLEFT", 4, -4)
    dHeaderBg:SetPoint("TOPRIGHT", drawerContainer, "TOPRIGHT", -4, -4)
    dHeaderBg:SetHeight(20)
    uiRefs.dHeaderBg = dHeaderBg

    local function MakeDrawerHeader(text, x)
        local fs = drawerContainer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", dHeaderBg, "LEFT", x, 0)
        fs:SetText(text)
        return fs
    end

    uiRefs.drawerHeaders = {
        mat = MakeDrawerHeader("Material", 8),
        live = MakeDrawerHeader("Auctionator Live", 212),
        over = MakeDrawerHeader("Override (s)", 344),
    }

    local resetAllBtn = CreateFrame("Button", nil, drawerContainer, "UIPanelButtonTemplate")
    resetAllBtn:SetSize(66, 18)
    resetAllBtn:SetPoint("RIGHT", dHeaderBg, "RIGHT", -4, 0)
    resetAllBtn:SetText("Reset All")
    resetAllBtn:SetScript("OnClick", function()
        db.overrides = {}
        RefreshAllUI()
        if type(NS.OnTargetProfitChanged) == "function" then
            NS.OnTargetProfitChanged()
        end
        PrintMsg("All manual material overrides cleared.")
    end)
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(resetAllBtn, "Reset All Overrides", {
            "Clears every manual/locked material price override so SalvageCalc uses live Auctionator prices again."
        })
    end

    local lockAllBtn = CreateFrame("Button", nil, drawerContainer, "UIPanelButtonTemplate")
    lockAllBtn:SetSize(60, 18)
    lockAllBtn:SetPoint("RIGHT", resetAllBtn, "LEFT", -4, 0)
    lockAllBtn:SetText("Lock All")
    lockAllBtn:SetScript("OnClick", function()
        RefreshLivePrices()
        local locked = 0
        for _, mat in ipairs(DRAWER_MATERIALS) do
            local live = livePrices[mat.id]
            if type(live) == "number" and live > 0 then
                db.overrides[mat.id] = live
                locked = locked + 1
            end
        end
        RefreshAllUI()
        if type(NS.OnTargetProfitChanged) == "function" then
            NS.OnTargetProfitChanged()
        end
        PrintMsg(string.format("Locked %d material prices as overrides (ignoring Auctionator updates until Reset All).", locked))
    end)
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(lockAllBtn, "Lock All Live Prices", {
            "Snapshots all current Auctionator Live prices into manual Overrides so they stay locked when visiting the Neutral AH or avoiding price spikes.",
            "Click Reset All to return to live Auctionator pricing."
        })
    end

    -- ScrollFrame for all materials
    local scrollFrame = CreateFrame("ScrollFrame", "SalvageCalcMatScrollFrame", drawerContainer,
        "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", drawerContainer, "TOPLEFT", 6, -26)
    scrollFrame:SetPoint("BOTTOMRIGHT", drawerContainer, "BOTTOMRIGHT", -28, 6)

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    local matRowHeight = 24
    scrollChild:SetSize(FRAME_WIDTH - 64, #DRAWER_MATERIALS * matRowHeight)
    scrollFrame:SetScrollChild(scrollChild)

    for i, mat in ipairs(DRAWER_MATERIALS) do
        local row = CreateFrame("Frame", nil, scrollChild)
        row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -(i - 1) * matRowHeight)
        row:SetPoint("TOPRIGHT", scrollChild, "TOPRIGHT", 0, -(i - 1) * matRowHeight)
        row:SetHeight(matRowHeight)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        if i % 2 == 0 then
            SafeSetColorTexture(bg, 0.12, 0.14, 0.19, 0.45)
        else
            SafeSetColorTexture(bg, 0.08, 0.09, 0.13, 0.25)
        end

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(18, 18)
        icon:SetPoint("LEFT", row, "LEFT", 4, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetTexture(SafeGetItemIcon(mat.id))
        row.icon = icon

        local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
        nameText:SetWidth(174)
        nameText:SetHeight(16)
        nameText:SetJustifyH("LEFT")
        if type(nameText.SetWordWrap) == "function" then nameText:SetWordWrap(false) end
        if type(nameText.SetMaxLines) == "function" then nameText:SetMaxLines(1) end
        nameText:SetText(SafeGetItemName(mat.id))
        row.nameText = nameText

        local livePriceText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        livePriceText:SetPoint("LEFT", row, "LEFT", 206, 0)
        livePriceText:SetWidth(122)
        livePriceText:SetJustifyH("LEFT")
        row.livePriceText = livePriceText

        local overrideBox = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
        overrideBox:SetSize(76, 18)
        overrideBox:SetPoint("LEFT", row, "LEFT", 342, 0)
        overrideBox:SetAutoFocus(false)
        overrideBox:SetMaxLetters(14)
        overrideBox:SetJustifyH("RIGHT")
        if type(overrideBox.SetTextInsets) == "function" then
            overrideBox:SetTextInsets(4, 7, 0, 0)
        end

        local function ParseOverrideToCopper(text)
            local s = (text or ""):lower():gsub(",", "."):gsub("%s+", "")
            if s == "" then return nil end
            if s:find("[gsc]") then
                local g = tonumber(s:match("([%d%.]+)g")) or 0
                local sv = tonumber(s:match("([%d%.]+)s")) or 0
                local c = tonumber(s:match("([%d%.]+)c")) or 0
                local total = math.floor(g * 10000 + sv * 100 + c + 0.5)
                return total > 0 and total or nil
            end
            local silverVal = tonumber(s)
            if silverVal and silverVal > 0 then
                return math.floor(silverVal * 100 + 0.5)
            end
            return nil
        end

        local function CommitOverride(box)
            local copper = ParseOverrideToCopper(box:GetText())
            db.overrides[mat.id] = copper
            UpdateMaterialDrawerUI()
            UpdateBracketTableUI()
            if type(NS.RefreshRadarUI) == "function" then
                NS.RefreshRadarUI()
            end
            if type(NS.OnTargetProfitChanged) == "function" then
                NS.OnTargetProfitChanged()
            end
        end
        if type(NS.AttachTooltip) == "function" then
            NS.AttachTooltip(overrideBox, "Manual Price Override", {
                "Locks this material's price and ignores Auctionator updates until Reset.",
                "Accepts decimal silver (e.g. 149.23) OR gold/silver/copper (e.g. 1g 49s 23c)."
            }, "ANCHOR_RIGHT")
        end

        overrideBox:SetScript("OnEnterPressed", function(self)
            CommitOverride(self)
            self:ClearFocus()
        end)
        overrideBox:SetScript("OnEditFocusLost", function(self)
            CommitOverride(self)
        end)
        overrideBox:SetScript("OnEscapePressed", function(self)
            self:SetText(FormatSilverEditValue(db.overrides[mat.id]))
            self:ClearFocus()
        end)
        row.overrideBox = overrideBox

        local resetBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        resetBtn:SetSize(52, 18)
        resetBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        resetBtn:SetText("Reset")
        row.resetBtn = resetBtn
        resetBtn:SetScript("OnClick", function()
            db.overrides[mat.id] = nil
            overrideBox:ClearFocus()
            UpdateMaterialDrawerUI()
            UpdateBracketTableUI()
        end)
        row.resetBtn = resetBtn

        materialRows[i] = row
    end

    mainFrame:SetScript("OnShow", function()
        RefreshLivePrices()
        ScanBagsForUncommonArmor()
        ScanMailboxForUncommonArmor()
        UpdateDrawerLayout()
        RefreshAllUI()
    end)

    mainFrame:Hide()
    UpdateDrawerLayout()
    if type(NS.MakeWindowResizable) == "function" then
        NS.MakeWindowResizable(mainFrame, "main", 545, 240, 920, 820, function(w, h)
            if type(uiRefs.LayoutMainBody) == "function" then
                uiRefs.LayoutMainBody(w, h)
            end
        end)
    end
    return mainFrame
end

local function ToggleMainFrame(forceState)
    local frame = CreateMainFrame()
    if forceState == true then
        frame:Show()
    elseif forceState == false then
        frame:Hide()
    else
        if frame:IsShown() then
            frame:Hide()
        else
            frame:Show()
        end
    end
end

-------------------------------------------------------------------------------
-- One-Click Disenchant Queue Window (/sc de)
-------------------------------------------------------------------------------
local DISENCHANT_SPELL_ID = 13262
local MAX_DE_LOG_ENTRIES = 100
local deQueueItems = {}
local deUncheckedSlots = {}
local deRowPool = {}
local deMatRowPool = {}
local deLogRowPool = {}
local deExpandedGroups = {}
local deRefs = {}
local deActiveTab = "queue" -- "queue" | "session" | "lifetime"
local deSessionCount = 0
local deSessionLootCounts = {}
local deSessionLog = {}
local dePendingCombatRefresh = false
local RefreshActiveDETab

local deTrack = {
    seq = 0,
    active = nil,
    stagedMats = nil,
    stagedGear = nil,
    stagedTargetName = nil,
    bagTickPending = false,
    patterns = nil,
    minExpectedBagCount = {},
    lastRecordTime = 0
}

deTrack.IsEnchantingMat = function(itemID, allowSubclass)
    if not itemID then
        return false
    end
    if MATERIAL_BY_ID[itemID] then
        return true
    end
    if allowSubclass then
        local _, _, _, _, _, classID, subclassID = SafeGetItemInfoInstant(itemID)
        if classID == 7 and subclassID == 12 then
            MATERIAL_BY_ID[itemID] = {
                id = itemID,
                name = SafeGetItemName(itemID),
                category = "Dust"
            }
            return true
        end
    end
    return false
end

local deSessionSpent = 0

local function RecordBoughtItem(itemID, buyoutPrice, itemName, ilvl)
    if not db then
        InitDB()
    end
    if not itemID or type(buyoutPrice) ~= "number" or buyoutPrice <= 0 then
        return
    end
    local q = db.buyHistory.pending[itemID]
    if type(q) ~= "table" then
        q = {}
        db.buyHistory.pending[itemID] = q
    end
    tinsert(q, {
        price = buyoutPrice,
        ts = (type(time) == "function") and time() or 0,
        name = itemName,
        ilvl = ilvl
    })
    if NS.Analytics and NS.Analytics.RecordBuy then
        NS.Analytics.RecordBuy()
    end
end

local function ConsumeBoughtItemCost(itemID)
    if not db or not db.buyHistory or not db.buyHistory.pending or not itemID then
        return nil
    end
    local q = db.buyHistory.pending[itemID]
    if type(q) ~= "table" or #q == 0 then
        return nil
    end
    local entry = table.remove(q, 1)
    if #q == 0 then
        db.buyHistory.pending[itemID] = nil
    end
    return entry and entry.price or nil
end

local function SnapshotEnchantingMatCounts()
    local counts = {}
    for _, bag in ipairs(GetCarriedBagIndices()) do
        local numSlots = SafeGetContainerNumSlots(bag)
        for slot = 1, numSlots do
            local itemLink, stackCount, itemID = SafeGetContainerItem(bag, slot)
            local resolvedID = itemID
            if not resolvedID and type(itemLink) == "string" then
                resolvedID = tonumber(itemLink:match("item:(%d+)"))
            end
            if resolvedID and MATERIAL_BY_ID[resolvedID] then
                counts[resolvedID] = (counts[resolvedID] or 0) + (stackCount or 1)
            end
        end
    end
    -- Cross-check with C_Item.GetItemCount / GetItemCount so materials placed in
    -- WoW Forever's Reagent Bag or any custom carried reagent container are never missed
    for matID in pairs(MATERIAL_BY_ID) do
        local apiCount = SafeGetCarriedItemCount(matID)
        if apiCount > (counts[matID] or 0) then
            counts[matID] = apiCount
        end
    end
    return counts
end

local function SnapshotBagGearSlots()
    local slots = {}
    for _, bag in ipairs(GetCarriedBagIndices()) do
        local numSlots = SafeGetContainerNumSlots(bag)
        for slot = 1, numSlots do
            local itemLink, stackCount, itemID, quality = SafeGetContainerItem(bag, slot)
            if itemLink or itemID then
                local resolvedID = itemID
                if not resolvedID and type(itemLink) == "string" then
                    resolvedID = tonumber(itemLink:match("item:(%d+)"))
                end
                local key = bag .. ":" .. slot
                local _, _, _, _, _, instantClassID = SafeGetItemInfoInstant(itemLink or resolvedID)
                local name, _, q, baseIlvl, _, _, _, _, _, icon, _, fullClassID = SafeGetItemInfo(itemLink or resolvedID)
                local effIlvl = SafeGetDetailedItemLevel(itemLink or resolvedID, baseIlvl) or 0
                slots[key] = {
                    bag = bag,
                    slot = slot,
                    itemID = resolvedID,
                    count = stackCount or 1,
                    classID = instantClassID or fullClassID,
                    link = itemLink or (resolvedID and ("item:" .. tostring(resolvedID)) or nil),
                    name = name or ("Item #" .. tostring(resolvedID or "?")),
                    icon = icon or SafeGetItemIcon(resolvedID),
                    ilvl = effIlvl,
                    quality = quality or q or 2
                }
            end
        end
    end
    return slots
end

local function ComputeMatTableValues(matCounts)
    local gross = 0
    local totalQty = 0
    if type(matCounts) == "table" then
        for itemID, qty in pairs(matCounts) do
            if type(qty) == "number" and qty > 0 then
                totalQty = totalQty + qty
                local price = GetEffectivePrice(itemID)
                gross = gross + (qty * (price or 0))
            end
        end
    end
    local net = math.floor(gross * AH_CUT_MULTIPLIER + 0.5)
    return net, math.floor(gross + 0.5), totalQty
end

local function GetDESessionLootValueNet()
    local net = ComputeMatTableValues(deSessionLootCounts)
    return net
end

local function IsLogEntryPending(entry)
    if not entry or not deTrack.active then
        return false
    end
    return entry == deTrack.active.sessionEntry or entry == deTrack.active.lifetimeEntry
end

local function GetLogEntryNetValue(entry)
    if not entry then
        return 0
    end
    if type(entry.mats) == "table" and #entry.mats > 0 then
        local liveGross = 0
        for _, m in ipairs(entry.mats) do
            local price = GetEffectivePrice(m.id)
            liveGross = liveGross + ((m.qty or 1) * (price or 0))
        end
        local liveNet = math.floor(liveGross * AH_CUT_MULTIPLIER + 0.5)
        if liveNet > 0 then
            if not entry.netValue or entry.netValue <= 0 then
                entry.netValue = liveNet
            end
            return liveNet
        end
    end
    return entry.netValue or 0
end

local function FormatLogMatsSummary(matsList, isPending)
    if type(matsList) ~= "table" or #matsList == 0 then
        if isPending then
            return "|cff888888Pending...|r"
        end
        return "|cff888888No mats recorded|r"
    end
    local parts = {}
    for _, m in ipairs(matsList) do
        local matName = SafeGetItemName(m.id)
        tinsert(parts, string.format("%dx %s", m.qty or 1, matName))
    end
    return table.concat(parts, ", ")
end

deTrack.EnsureLootPatterns = function()
    if deTrack.patterns then
        return deTrack.patterns
    end
    local list = {}
    local seen = {}
    local function AddPattern(fmt, hasMultiple)
        if type(fmt) ~= "string" or fmt == "" then
            return
        end
        local key = fmt .. (hasMultiple and "|M" or "|S")
        if seen[key] then
            return
        end
        seen[key] = true

        local sPos = fmt:find("%%%d*%$?s")
        if not sPos then
            return
        end
        local dPos = nil
        if hasMultiple then
            dPos = fmt:find("%%%d*%$?d")
            if not dPos then
                return
            end
        end

        local work = fmt:gsub("%%%d*%$?s", "\001S\001")
        if hasMultiple then
            work = work:gsub("%%%d*%$?d", "\001D\001")
        end
        work = work:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
        work = work:gsub("\001S\001", "(.-)")
        if hasMultiple then
            work = work:gsub("\001D\001", "(%%d+)")
        end

        tinsert(list, {
            pattern = "^" .. work .. "$",
            hasMultiple = hasMultiple,
            qtyFirst = (hasMultiple and dPos < sPos) or false
        })
    end

    -- Check MULTIPLE patterns before single-item patterns so trailing "xN" is never swallowed
    AddPattern(LOOT_ITEM_SELF_MULTIPLE, true)
    AddPattern(LOOT_ITEM_PUSHED_SELF_MULTIPLE, true)
    AddPattern(LOOT_ITEM_CREATED_SELF_MULTIPLE, true)
    AddPattern("You receive loot: %sx%d.", true)
    AddPattern("You receive loot: %s x%d.", true)
    AddPattern("You receive item: %sx%d.", true)
    AddPattern("You create: %sx%d.", true)

    AddPattern(LOOT_ITEM_SELF, false)
    AddPattern(LOOT_ITEM_PUSHED_SELF, false)
    AddPattern(LOOT_ITEM_CREATED_SELF, false)
    AddPattern("You receive loot: %s.", false)
    AddPattern("You receive item: %s.", false)
    AddPattern("You create: %s.", false)

    deTrack.patterns = list
    return list
end

deTrack.ParseChatLoot = function(text, playerName, guid)
    if type(text) ~= "string" or text == "" or not text:find("item:", 1, true) then
        return nil
    end
    local myGUID = (type(UnitGUID) == "function") and UnitGUID("player") or nil
    if type(guid) == "string" and guid ~= "" and myGUID and guid ~= myGUID then
        return nil
    end

    for _, pat in ipairs(deTrack.EnsureLootPatterns()) do
        if pat.hasMultiple then
            local c1, c2 = text:match(pat.pattern)
            if c1 and c2 then
                local linkPart = pat.qtyFirst and c2 or c1
                local qtyPart = pat.qtyFirst and c1 or c2
                local itemID = tonumber(linkPart:match("item:(%d+)"))
                local qty = tonumber(qtyPart)
                if itemID and qty and qty > 0 and deTrack.IsEnchantingMat(itemID, true) then
                    return itemID, qty
                end
            end
        else
            local linkPart = text:match(pat.pattern)
            if linkPart then
                local itemID = tonumber(linkPart:match("item:(%d+)"))
                if itemID and deTrack.IsEnchantingMat(itemID, true) then
                    return itemID, 1
                end
            end
        end
    end

    -- Fallback for custom server-formatted self-loot lines (e.g. Arcane Salvager bonus text)
    local myName = (type(UnitName) == "function") and UnitName("player") or nil
    local isSelfSender = (myGUID and guid == myGUID) or
                             ((not guid or guid == "") and
                                 (not playerName or playerName == "" or (myName and playerName == myName)) and
                                 (text:find("^You ") ~= nil or text:find("Salvager", 1, true) ~= nil))
    if isSelfSender and not text:lower():find(" roll", 1, true) then
        local idStr, tail = text:match("|Hitem:(%d+)[^|]*|h%[[^%]]*%]|h|?r?(.*)")
        local itemID = idStr and tonumber(idStr) or nil
        if itemID and deTrack.IsEnchantingMat(itemID, true) then
            local mult = tail and tonumber(tail:match("^%s*[xX\195\151](%d+)")) or 1
            return itemID, math.max(1, mult or 1)
        end
    end

    return nil
end

deTrack.HasRecordedMats = function(active)
    if not active or type(active.recordedMats) ~= "table" then
        return false
    end
    for _, qty in pairs(active.recordedMats) do
        if type(qty) == "number" and qty > 0 then
            return true
        end
    end
    return false
end

deTrack.FlushPendingLoot = function(active, fallbackLabel)
    if not active or type(active.pendingLoot) ~= "table" or #active.pendingLoot == 0 then
        return
    end
    local label = active.bracketLabel or fallbackLabel or "Other"
    if NS.Analytics and NS.Analytics.RecordDELoot then
        for _, m in ipairs(active.pendingLoot) do
            NS.Analytics.RecordDELoot(label, m.id, m.qty)
        end
    end
    active.pendingLoot = {}
end

deTrack.ApplyDestroyedItem = function(active, destroyedItem, nowGear)
    if not active or not destroyedItem or active.gearResolved then
        return
    end
    local function ApplyItemInfo(entry)
        if not entry then
            return
        end
        entry.itemID = destroyedItem.itemID
        entry.link = destroyedItem.link
        entry.name = destroyedItem.name
        entry.icon = destroyedItem.icon
        entry.ilvl = destroyedItem.ilvl
    end
    ApplyItemInfo(active.sessionEntry)
    ApplyItemInfo(active.lifetimeEntry)
    active.gearResolved = true

    if NS.Analytics and NS.Analytics.RecordDEGear then
        local brLabel = NS.Analytics.RecordDEGear(active, destroyedItem)
        active.bracketLabel = brLabel
    end
    deTrack.FlushPendingLoot(active, active.bracketLabel or "Other")

    if not active.costMatched and destroyedItem.itemID then
        active.costMatched = true
        local paid = ConsumeBoughtItemCost(destroyedItem.itemID)
        if paid and paid > 0 then
            if active.sessionEntry then
                active.sessionEntry.cost = paid
            end
            if active.lifetimeEntry then
                active.lifetimeEntry.cost = paid
            end
            deSessionSpent = deSessionSpent + paid
            if db and db.deHistory then
                db.deHistory.totalSpent = (db.deHistory.totalSpent or 0) + paid
            end
            if NS.Analytics and NS.Analytics.RecordDESpent then
                NS.Analytics.RecordDESpent(active.bracketLabel, paid)
            end
        end
    end
    if deTrack.stagedGear and nowGear then
        deTrack.stagedGear = nowGear
    end
end

deTrack.FinalizeActive = function()
    local active = deTrack.active
    if not active then
        return
    end
    if not active.gearResolved then
        local hintItem = active.targetItem
        if not hintItem and active.targetHint and active.targetHint ~= "" and active.preGearSnapshot then
            for _, oldSlot in pairs(active.preGearSnapshot) do
                if oldSlot.itemID and not MATERIAL_BY_ID[oldSlot.itemID] and oldSlot.name == active.targetHint then
                    if oldSlot.classID == 2 or oldSlot.classID == 4 or oldSlot.quality == 2 or oldSlot.quality == 3 or oldSlot.quality == 4 then
                        hintItem = oldSlot
                        break
                    end
                    hintItem = hintItem or oldSlot
                end
            end
        end
        if hintItem then
            deTrack.ApplyDestroyedItem(active, hintItem, nil)
        else
            deTrack.FlushPendingLoot(active, "Other")
        end
    else
        deTrack.FlushPendingLoot(active, active.bracketLabel or "Other")
    end
    deTrack.active = nil
    if RefreshActiveDETab then
        RefreshActiveDETab()
    end
end

deTrack.ScheduleCheck = function(castID, delaySec, tryClose)
    if not (C_Timer and type(C_Timer.After) == "function") then
        return
    end
    C_Timer.After(delaySec, function()
        if not deTrack.active or deTrack.active.id ~= castID then
            return
        end
        deTrack.Reconcile()
        if tryClose and deTrack.active and deTrack.active.id == castID then
            if not deTrack.active.lootWindowOpen and deTrack.HasRecordedMats(deTrack.active) then
                local now = (type(GetTime) == "function") and GetTime() or 0
                local waitSec = deTrack.active.gearResolved and 0.70 or 2.20
                if (now - (deTrack.active.lastLootTime or 0)) >= waitSec then
                    deTrack.FinalizeActive()
                end
            end
        end
    end)
end

deTrack.Reconcile = function()
    local active = deTrack.active
    if not active then
        return false
    end

    local now = (type(GetTime) == "function") and GetTime() or 0
    local maxWindow = active.lootWindowOpen and 30.0 or 12.0
    if (now - active.startTime) > maxWindow then
        deTrack.FinalizeActive()
        return false
    end

    if not active.gearResolved and active.preGearSnapshot then
        local nowGear = SnapshotBagGearSlots()
        -- Compare total carried itemID counts (immune to bag sorting / slot swaps!)
        local oldCounts, newCounts = {}, {}
        for _, s in pairs(active.preGearSnapshot) do
            if s.itemID and not MATERIAL_BY_ID[s.itemID] then
                oldCounts[s.itemID] = (oldCounts[s.itemID] or 0) + (s.count or 1)
            end
        end
        for _, s in pairs(nowGear) do
            if s.itemID and not MATERIAL_BY_ID[s.itemID] then
                newCounts[s.itemID] = (newCounts[s.itemID] or 0) + (s.count or 1)
            end
        end
        local pendingMap = (db and db.buyHistory and db.buyHistory.pending) or {}
        local destroyedItem, bestScore = nil, -1
        for _, oldSlot in pairs(active.preGearSnapshot) do
            local id = oldSlot.itemID
            if id and not MATERIAL_BY_ID[id] and (newCounts[id] or 0) < (oldCounts[id] or 0) then
                local isGear = (oldSlot.classID == 2 or oldSlot.classID == 4)
                local isDEQuality = (oldSlot.quality == 2 or oldSlot.quality == 3 or oldSlot.quality == 4)
                local matchesTarget = (active.targetHint and active.targetHint ~= "" and oldSlot.name == active.targetHint)
                local hasPending = (type(pendingMap[id]) == "table" and #pendingMap[id] > 0)
                if isGear or isDEQuality or matchesTarget then
                    local score = 0
                    if matchesTarget then score = score + 100 end
                    if isGear then score = score + 40 end
                    if isDEQuality then score = score + 20 end
                    if hasPending then score = score + 10 end
                    if score > bestScore then
                        bestScore = score
                        destroyedItem = oldSlot
                    end
                end
            end
        end
        if destroyedItem then
            deTrack.ApplyDestroyedItem(active, destroyedItem, nowGear)
        end
    end

    local nowCounts = SnapshotEnchantingMatCounts()
    local candidates = {}
    for id in pairs(nowCounts) do
        candidates[id] = true
    end
    for id in pairs(active.chatMats) do
        candidates[id] = true
    end
    for id in pairs(active.slotMats) do
        candidates[id] = true
    end

    local anyNew = false
    for itemID in pairs(candidates) do
        local bagDiff = (nowCounts[itemID] or 0) - (active.preMatSnapshot[itemID] or 0)
        if bagDiff < 0 then
            bagDiff = 0
        end
        local chatQty = active.chatMats[itemID] or 0
        local slotQty = active.slotMats[itemID] or 0
        local totalGained = math.max(bagDiff, chatQty, slotQty)
        local prevRecorded = active.recordedMats[itemID] or 0
        local newlyGained = totalGained - prevRecorded
        if newlyGained > 0 then
            active.recordedMats[itemID] = totalGained
            active.lastLootTime = now
            anyNew = true
            deSessionLootCounts[itemID] = (deSessionLootCounts[itemID] or 0) + newlyGained
            if db and db.deHistory and db.deHistory.mats then
                db.deHistory.mats[itemID] = (db.deHistory.mats[itemID] or 0) + newlyGained
            end
            if active.gearResolved and NS.Analytics and NS.Analytics.RecordDELoot then
                NS.Analytics.RecordDELoot(active.bracketLabel or "Other", itemID, newlyGained)
            else
                if type(active.pendingLoot) ~= "table" then
                    active.pendingLoot = {}
                end
                tinsert(active.pendingLoot, { id = itemID, qty = newlyGained })
            end
            deTrack.lastRecordTime = now
            local expectedPost = (active.preMatSnapshot[itemID] or 0) + totalGained
            deTrack.minExpectedBagCount[itemID] = math.max(deTrack.minExpectedBagCount[itemID] or 0, expectedPost)
            if deTrack.stagedMats then
                deTrack.stagedMats[itemID] = math.max(nowCounts[itemID] or 0, expectedPost)
            end
        end
    end

    if anyNew then
        if type(NS.RefreshDashboardUI) == "function" then
            NS.RefreshDashboardUI()
        end
        local matsList = {}
        local netTotal = 0
        for itemID, qty in pairs(active.recordedMats) do
            if qty > 0 then
                tinsert(matsList, {
                    id = itemID,
                    qty = qty
                })
                local price = GetEffectivePrice(itemID)
                netTotal = netTotal + math.floor(qty * (price or 0) * AH_CUT_MULTIPLIER + 0.5)
            end
        end
        table.sort(matsList, function(a, b)
            if a.qty ~= b.qty then
                return a.qty > b.qty
            end
            return a.id < b.id
        end)

        local function WriteEntryMats(entry)
            if not entry then
                return
            end
            local copy = {}
            for i, m in ipairs(matsList) do
                copy[i] = {
                    id = m.id,
                    qty = m.qty
                }
            end
            entry.mats = copy
            entry.netValue = netTotal
        end
        WriteEntryMats(active.sessionEntry)
        WriteEntryMats(active.lifetimeEntry)

        if RefreshActiveDETab then
            RefreshActiveDETab()
        end
        deTrack.ScheduleCheck(active.id, 0.85, true)
    end

    return anyNew
end

deTrack.StagePreCast = function(targetName)
    if deTrack.active then
        deTrack.Reconcile()
        if deTrack.active and deTrack.HasRecordedMats(deTrack.active) and not deTrack.active.lootWindowOpen then
            deTrack.FinalizeActive()
        end
    end
    local snap = SnapshotEnchantingMatCounts()
    local now = (type(GetTime) == "function") and GetTime() or 0
    if (now - (deTrack.lastRecordTime or 0)) > 2.5 then
        deTrack.minExpectedBagCount = {}
    else
        for id, minCnt in pairs(deTrack.minExpectedBagCount) do
            snap[id] = math.max(snap[id] or 0, minCnt)
        end
    end
    deTrack.stagedMats = snap
    deTrack.stagedGear = SnapshotBagGearSlots()
    if type(targetName) == "string" and targetName ~= "" then
        deTrack.stagedTargetName = targetName
        deTrack.stagedTargetItem = nil
        for _, slotInfo in pairs(deTrack.stagedGear) do
            if slotInfo.itemID and not MATERIAL_BY_ID[slotInfo.itemID] and slotInfo.name == targetName then
                if slotInfo.classID == 2 or slotInfo.classID == 4 or slotInfo.quality == 2 or slotInfo.quality == 3 or slotInfo.quality == 4 then
                    deTrack.stagedTargetItem = slotInfo
                    break
                end
                deTrack.stagedTargetItem = deTrack.stagedTargetItem or slotInfo
            end
        end
    end
end

local function IsInCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown()
end

local function GetDisenchantSpellName()
    if C_Spell and type(C_Spell.GetSpellName) == "function" then
        local ok, name = pcall(C_Spell.GetSpellName, DISENCHANT_SPELL_ID)
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
    end
    if type(GetSpellInfo) == "function" then
        local ok, name = pcall(GetSpellInfo, DISENCHANT_SPELL_ID)
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
    end
    return "Disenchant"
end

local function IsBagItemBound(bag, slot)
    if C_Container and type(C_Container.GetContainerItemInfo) == "function" then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if type(info) == "table" and info.isBound ~= nil then
            return info.isBound and true or false
        end
    end
    if ItemLocation and type(ItemLocation.CreateFromBagAndSlot) == "function" and C_Item and type(C_Item.IsBound) ==
        "function" then
        local okLoc, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
        if okLoc and loc then
            local okBound, bound = pcall(C_Item.IsBound, loc)
            if okBound then
                return bound and true or false
            end
        end
    end
    return false
end

local function CountBlacklistEntries()
    if not db or type(db.deBlacklist) ~= "table" then
        return 0
    end
    local n = 0
    for _ in pairs(db.deBlacklist) do
        n = n + 1
    end
    return n
end

local function ScanDEQueue()
    if not db then
        InitDB()
    end
    deQueueItems = {}

    for _, bag in ipairs(GetCarriedBagIndices()) do
        local numSlots = SafeGetContainerNumSlots(bag)
        for slot = 1, numSlots do
            local itemLink, _, itemID, quality = SafeGetContainerItem(bag, slot)
            local ref = itemLink or itemID
            if ref and (quality == nil or quality == 2) then
                local ilvl, isWeapon = GetDisenchantableTooltipItem(ref)
                if ilvl then
                    local resolvedID = itemID
                    if not resolvedID and type(itemLink) == "string" then
                        resolvedID = tonumber(itemLink:match("item:(%d+)"))
                    end
                    local skip = false
                    if resolvedID and db.deBlacklist[resolvedID] then
                        skip = true
                    elseif db.deSkipSoulbound and IsBagItemBound(bag, slot) then
                        skip = true
                    end

                    if not skip then
                        local bracket = GetBracketForItemLevel(ilvl, true)
                        local values = bracket and CalculateBracketValues(bracket, nil, isWeapon) or nil
                        local netVal = (values and values.hasAnyPrice) and values.breakEven or 0
                        local itemName, _, _, _, _, _, _, _, _, _, sellPrice = SafeGetItemInfo(ref)
                        itemName = itemName or ("Item #" .. tostring(resolvedID or "?"))
                        local vendorBetter = (type(sellPrice) == "number" and sellPrice > 0 and netVal > 0 and sellPrice > netVal)
                        if db.deSkipVendorBetter and vendorBetter then
                            skip = true
                        end
                        if not skip then
                            local icon = SafeGetItemIcon(resolvedID)
                            tinsert(deQueueItems, {
                                bag = bag,
                                slot = slot,
                                itemID = resolvedID,
                                link = itemLink or ("item:" .. tostring(resolvedID)),
                                name = itemName,
                                icon = icon,
                                ilvl = ilvl,
                                isWeapon = isWeapon,
                                netValue = netVal,
                                sellPrice = sellPrice or 0,
                                vendorBetter = vendorBetter
                            })
                        end
                    end
                end
            end
        end
    end

    local sortMode = (db and db.deSortMode) or "ilvl"
    table.sort(deQueueItems, function(a, b)
        if sortMode == "value" then
            if (a.netValue or 0) ~= (b.netValue or 0) then
                return (a.netValue or 0) > (b.netValue or 0)
            end
        elseif sortMode == "bags" then
            if a.bag ~= b.bag then return a.bag < b.bag end
            return a.slot < b.slot
        end
        if a.ilvl ~= b.ilvl then
            return a.ilvl > b.ilvl
        end
        if a.name ~= b.name then
            return a.name < b.name
        end
        if a.bag ~= b.bag then
            return a.bag < b.bag
        end
        return a.slot < b.slot
    end)

    return deQueueItems
end

local function GetDEEntryKey(item)
    return string.format("%d:%d:%s", item.bag or -1, item.slot or -1, tostring(item.itemID or 0))
end

local function IsDEItemChecked(item)
    if not item then
        return false
    end
    return not deUncheckedSlots[GetDEEntryKey(item)]
end

local function GetNextCheckedDEItem()
    local firstChecked = nil
    local checkedCount = 0
    for _, item in ipairs(deQueueItems) do
        if IsDEItemChecked(item) then
            checkedCount = checkedCount + 1
            if not firstChecked then
                firstChecked = item
            end
        end
    end
    return firstChecked, checkedCount
end

local deLastHadSalvagerBuff = nil

local SALVAGER_BUFF_SPELL_IDS = {
    [1283701] = true -- Boosted Disenchanting (Arcane Salvager aura)
}

local SALVAGER_BUFF_PATTERNS = {
    -- English (enUS / enGB)
    "arcane salvager",
    "boosted disenchant",
    "salvager",
    -- French (frFR)
    "récupérateur arcanique",
    "recuperateur arcanique",
    "récupérateur",
    "recuperateur",
    -- German (deDE)
    "arkaner wiederverwerter",
    "wiederverwerter",
    -- Spanish / Portuguese / Italian (esES / esMX / ptBR / itIT)
    "salvador arcano",
    "recuperador arcano",
    -- Russian (ruRU)
    "чародейский утилизатор",
    "чародейский спасатель",
    -- Korean (koKR)
    "비전 회수기",
    "비전 추출기",
    -- Chinese (zhCN / zhTW)
    "秘法解体器",
}

local function HasArcaneSalvagerBuff()
    if IsInCombat() then
        return (deLastHadSalvagerBuff ~= nil) and deLastHadSalvagerBuff or true, nil
    end

    local function MatchesSalvagerAura(name, spellId)
        if type(spellId) == "number" and SALVAGER_BUFF_SPELL_IDS[spellId] then
            return true
        end
        if type(issecretvalue) == "function" and issecretvalue(name) then
            return false
        end
        if type(name) ~= "string" or name == "" then
            return false
        end
        local lower = name:lower()
        for _, pat in ipairs(SALVAGER_BUFF_PATTERNS) do
            if lower:find(pat, 1, true) ~= nil then
                return true
            end
        end
        return false
    end

    if C_UnitAuras and type(C_UnitAuras.GetBuffDataByIndex) == "function" then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetBuffDataByIndex, "player", i)
            if not ok then
                return (deLastHadSalvagerBuff ~= nil) and deLastHadSalvagerBuff or true, nil
            end
            if not aura then
                break
            end
            if MatchesSalvagerAura(aura.name, aura.spellId) then
                local rem = nil
                if aura.expirationTime and aura.expirationTime > 0 and type(GetTime) == "function" then
                    rem = math.max(0, aura.expirationTime - GetTime())
                end
                return true, aura.name, rem
            end
        end
        return false, nil, nil
    elseif type(UnitBuff) == "function" then
        for i = 1, 40 do
            local ok, name, _, _, _, _, expirationTime, _, _, _, spellId = pcall(UnitBuff, "player", i)
            if not ok then
                return (deLastHadSalvagerBuff ~= nil) and deLastHadSalvagerBuff or true, nil, nil
            end
            if not name then
                break
            end
            if MatchesSalvagerAura(name, spellId) then
                local rem = nil
                if expirationTime and expirationTime > 0 and type(GetTime) == "function" then
                    rem = math.max(0, expirationTime - GetTime())
                end
                return true, name, rem
            end
        end
        return false, nil, nil
    end
    return true, nil, nil
end

local function IsDEBlockedByMissingSalvager()
    if not db or not db.deRequireSalvagerBuff then
        return false
    end
    return not HasArcaneSalvagerBuff()
end

local function UpdateDEActionButton()
    if not deRefs.actionBtn then
        return
    end
    if IsInCombat() then
        dePendingCombatRefresh = true
        return
    end

    local nextItem, checkedCount = GetNextCheckedDEItem()
    if IsDEBlockedByMissingSalvager() then
        deRefs.actionBtn:SetAttribute("type", "macro")
        deRefs.actionBtn:SetAttribute("macrotext", "")
        deRefs.actionBtn:SetText("|cffff5555Salvager Buff Missing!|r")
        deRefs.actionBtn:Disable()
        if deRefs.ignoreNextBtn then
            if nextItem then
                deRefs.ignoreNextBtn:Enable()
            else
                deRefs.ignoreNextBtn:Disable()
            end
        end
        return
    end

    if nextItem then
        local deSpellName = GetDisenchantSpellName()
        local macroText = string.format("/cast %s\n/use %d %d", deSpellName, nextItem.bag, nextItem.slot)
        deRefs.actionBtn:SetAttribute("type", "macro")
        deRefs.actionBtn:SetAttribute("macrotext", macroText)
        deRefs.actionBtn:SetText(string.format("Disenchant Next (%d)", checkedCount))
        deRefs.actionBtn:Enable()
        if deRefs.ignoreNextBtn then
            deRefs.ignoreNextBtn:Enable()
        end
    else
        deRefs.actionBtn:SetAttribute("type", "macro")
        deRefs.actionBtn:SetAttribute("macrotext", "")
        deRefs.actionBtn:SetText("Disenchant (0)")
        deRefs.actionBtn:Disable()
        if deRefs.ignoreNextBtn then
            deRefs.ignoreNextBtn:Disable()
        end
    end
end

local function RefreshDEQueueUI()
    if not deFrame or not db then
        return
    end
    ScanDEQueue()

    if deRefs.skipBoundCheck then
        deRefs.skipBoundCheck:SetChecked(db.deSkipSoulbound)
    end
    if deRefs.requireSalvagerCheck then
        deRefs.requireSalvagerCheck:SetChecked(db.deRequireSalvagerBuff)
    end
    if deRefs.skipVendorCheck then
        deRefs.skipVendorCheck:SetChecked(db.deSkipVendorBetter)
    end

    local blCount = CountBlacklistEntries()
    if deRefs.clearBlacklistBtn then
        deRefs.clearBlacklistBtn:SetText(string.format("Blacklist (%d)", blCount))
        deRefs.clearBlacklistBtn:Enable()
    end

    local nextItem, checkedCount = GetNextCheckedDEItem()
    if deRefs.upNextText then
        if IsDEBlockedByMissingSalvager() then
            deRefs.upNextText:SetText("|cffff4444WARNING: Arcane Salvager buff missing! Disenchant locked.|r")
        elseif nextItem then
            deRefs.upNextText:SetText(string.format("Up next: |T%s:14:14:0:0|t |cff1eff00%s|r |cffaaaaaa(ilvl %d)|r",
                tostring(nextItem.icon), nextItem.name, nextItem.ilvl))
        elseif #deQueueItems > 0 then
            deRefs.upNextText:SetText("|cffffd100No items checked — check items below or click All.|r")
        else
            deRefs.upNextText:SetText("|cffaaaaaaQueue empty — no matching Uncommon items in bags.|r")
        end
    end

    local totalNet = 0
    local rowHeight = 24
    local scrollChild = deRefs.scrollChild

    for i, item in ipairs(deQueueItems) do
        local isChecked = IsDEItemChecked(item)
        if isChecked then
            totalNet = totalNet + (item.netValue or 0)
        end
        local row = deRowPool[i]
        if not row then
            row = CreateFrame("Frame", nil, scrollChild)
            row:SetHeight(rowHeight)
            row:EnableMouse(true)

            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(row)
            if i % 2 == 0 then
                SafeSetColorTexture(bg, 0.12, 0.14, 0.19, 0.50)
            else
                SafeSetColorTexture(bg, 0.08, 0.09, 0.13, 0.30)
            end

            local hl = row:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(row)
            SafeSetColorTexture(hl, 0.30, 0.50, 0.80, 0.22)

            local checkBtn = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
            checkBtn:SetSize(20, 20)
            checkBtn:SetPoint("LEFT", row, "LEFT", 2, 0)
            checkBtn:SetScript("OnClick", function(self)
                local entry = self:GetParent().item
                if entry then
                    local key = GetDEEntryKey(entry)
                    if self:GetChecked() then
                        deUncheckedSlots[key] = nil
                    else
                        deUncheckedSlots[key] = true
                    end
                    RefreshDEQueueUI()
                end
            end)
            row.checkBtn = checkBtn

            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(18, 18)
            icon:SetPoint("LEFT", checkBtn, "RIGHT", 2, 0)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.icon = icon

            local valText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            valText:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            valText:SetWidth(90)
            valText:SetJustifyH("RIGHT")
            row.valText = valText

            local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            nameText:SetPoint("RIGHT", valText, "LEFT", -8, 0)
            nameText:SetHeight(16)
            nameText:SetJustifyH("LEFT")
            if type(nameText.SetWordWrap) == "function" then
                nameText:SetWordWrap(false)
            end
            if type(nameText.SetMaxLines) == "function" then
                nameText:SetMaxLines(1)
            end
            row.nameText = nameText

            row:SetScript("OnMouseUp", function(self, button)
                local entry = self.item
                if not entry then
                    return
                end
                if button == "RightButton" then
                    if entry.itemID then
                        db.deBlacklist[entry.itemID] = true
                        PrintMsg(string.format("Blacklisted %s in DE Queue.", entry.name))
                        if type(NS.NotifyBlacklistChanged) == "function" then
                            NS.NotifyBlacklistChanged()
                        else
                            RefreshDEQueueUI()
                        end
                    end
                elseif button == "LeftButton" then
                    local key = GetDEEntryKey(entry)
                    if deUncheckedSlots[key] then
                        deUncheckedSlots[key] = nil
                    else
                        deUncheckedSlots[key] = true
                    end
                    RefreshDEQueueUI()
                end
            end)

            row:SetScript("OnEnter", function(self)
                if GameTooltip and self.item and self.item.link then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    if type(GameTooltip.SetBagItem) == "function" then
                        pcall(GameTooltip.SetBagItem, GameTooltip, self.item.bag, self.item.slot)
                    else
                        pcall(GameTooltip.SetHyperlink, GameTooltip, self.item.link)
                    end
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine("Left-click: toggle selection | Right-click: blacklist item", 0.7, 0.8, 1.0)
                    GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function()
                if GameTooltip then
                    GameTooltip:Hide()
                end
            end)

            deRowPool[i] = row
        end

        row.item = item
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -(i - 1) * rowHeight)
        row:SetPoint("TOPRIGHT", scrollChild, "TOPRIGHT", 0, -(i - 1) * rowHeight)
        row.checkBtn:SetChecked(isChecked)
        row.icon:SetTexture(item.icon)
        row.icon:SetAlpha(isChecked and 1.0 or 0.40)

        if not isChecked then
            row.nameText:SetTextColor(0.55, 0.55, 0.55)
        elseif item == nextItem then
            row.nameText:SetTextColor(1.00, 0.85, 0.20)
        else
            row.nameText:SetTextColor(0.20, 1.00, 0.20)
        end
        row.nameText:SetText(string.format("%s (%d)", item.name, item.ilvl))
        if item.netValue > 0 then
            row.valText:SetText(isChecked and FormatMoney(item.netValue) or
                                    ("|cff777777" .. FormatMoney(item.netValue) .. "|r"))
        else
            row.valText:SetText("|cff888888N/A|r")
        end
        row:Show()
    end

    for i = #deQueueItems + 1, #deRowPool do
        deRowPool[i]:Hide()
    end

    scrollChild:SetHeight(math.max(1, #deQueueItems * rowHeight))
    if UpdateMinimapButtonBadge then
        UpdateMinimapButtonBadge()
    end

    if deRefs.summaryText then
        local sessionNet = GetDESessionLootValueNet()
        local lifetimeCount = (db.deHistory and db.deHistory.totalCount) or 0
        local lifetimeNet = ComputeMatTableValues(db.deHistory and db.deHistory.mats)
        deRefs.summaryText:SetText(string.format(
            "Selected: |cffffffff%d/%d|r (%s) | Sess: |cff40ff40%d|r (%s) | Total: |cffffd100%d|r (%s)", checkedCount,
            #deQueueItems, FormatMoney(totalNet), deSessionCount, FormatMoney(sessionNet), lifetimeCount,
            FormatMoney(lifetimeNet)))
    end

    UpdateDEActionButton()
end

local function RefreshDEHistoryUI()
    if not deFrame or not db or not deRefs.historyPanel then
        return
    end
    local isLifetime = (deActiveTab == "lifetime")
    local count = isLifetime and ((db.deHistory and db.deHistory.totalCount) or 0) or deSessionCount
    local matsTable = isLifetime and (db.deHistory and db.deHistory.mats or {}) or deSessionLootCounts
    local logList = isLifetime and (db.deHistory and db.deHistory.log or {}) or deSessionLog

    local netVal, grossVal, totalMatQty = ComputeMatTableValues(matsTable)

    local spentVal = isLifetime and ((db.deHistory and db.deHistory.totalSpent) or 0) or deSessionSpent

    if deRefs.histStatsLeft then
        deRefs.histStatsLeft:SetText(string.format(
            "DE'd: |cffffffff%d|r  |  Mats: |cffffffff%d|r\nCost (Buy Queue): %s", count, totalMatQty,
            FormatMoney(spentVal)))
    end
    if deRefs.histStatsRight then
        local secondLine = (spentVal > 0) and ("Profit: " .. FormatSignedMoney(netVal - spentVal)) or
                               ("|cffaaaaaaGross (AH): " .. FormatMoney(grossVal) .. "|r")
        deRefs.histStatsRight:SetText(string.format("Net (-5%% AH): %s\n%s", FormatMoney(netVal), secondLine))
    end
    if deRefs.histResetBtn then
        if isLifetime then
            deRefs.histResetBtn:SetText("Reset (Shift)")
        else
            deRefs.histResetBtn:SetText("Reset Session")
        end
    end

    -- 1) Materials Received list (sorted by net value desc, then qty desc)
    local sortedMats = {}
    for itemID, qty in pairs(matsTable) do
        if type(qty) == "number" and qty > 0 then
            local price = GetEffectivePrice(itemID)
            local matNet = math.floor(qty * (price or 0) * AH_CUT_MULTIPLIER + 0.5)
            tinsert(sortedMats, {
                id = itemID,
                qty = qty,
                net = matNet,
                name = SafeGetItemName(itemID),
                icon = SafeGetItemIcon(itemID)
            })
        end
    end
    table.sort(sortedMats, function(a, b)
        if a.net ~= b.net then
            return a.net > b.net
        end
        if a.qty ~= b.qty then
            return a.qty > b.qty
        end
        return a.name < b.name
    end)

    local matRowH = 22
    local matChild = deRefs.histMatScrollChild
    if type(deRefs.SyncHistoryWidths) == "function" then
        deRefs.SyncHistoryWidths()
    end
    for i, m in ipairs(sortedMats) do
        local row = deMatRowPool[i]
        if not row then
            row = CreateFrame("Frame", nil, matChild)
            row:SetHeight(matRowH)

            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(row)
            row.bg = bg
            if i % 2 == 0 then
                SafeSetColorTexture(bg, 0.12, 0.14, 0.19, 0.45)
            else
                SafeSetColorTexture(bg, 0.08, 0.09, 0.13, 0.25)
            end

            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(16, 16)
            icon:SetPoint("LEFT", row, "LEFT", 4, 0)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.icon = icon

            local valText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            valText:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            valText:SetWidth(92)
            valText:SetJustifyH("RIGHT")
            row.valText = valText

            local qtyText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            qtyText:SetPoint("RIGHT", valText, "LEFT", -8, 0)
            qtyText:SetWidth(46)
            qtyText:SetJustifyH("RIGHT")
            row.qtyText = qtyText

            local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            nameText:SetPoint("RIGHT", qtyText, "LEFT", -6, 0)
            nameText:SetHeight(16)
            nameText:SetJustifyH("LEFT")
            if type(nameText.SetWordWrap) == "function" then
                nameText:SetWordWrap(false)
            end
            if type(nameText.SetMaxLines) == "function" then
                nameText:SetMaxLines(1)
            end
            row.nameText = nameText

            deMatRowPool[i] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", matChild, "TOPLEFT", 0, -(i - 1) * matRowH)
        row:SetPoint("TOPRIGHT", matChild, "TOPRIGHT", 0, -(i - 1) * matRowH)
        row.icon:SetTexture(m.icon)
        row.nameText:SetText(m.name)
        row.qtyText:SetText("x" .. tostring(m.qty))
        row.valText:SetText(FormatMoney(m.net))
        row:Show()
    end
    for i = #sortedMats + 1, #deMatRowPool do
        deMatRowPool[i]:Hide()
    end
    matChild:SetHeight(math.max(1, #sortedMats * matRowH))
    if deRefs.histMatEmpty then
        if #sortedMats == 0 then
            deRefs.histMatEmpty:Show()
        else
            deRefs.histMatEmpty:Hide()
        end
    end

    -- 2) Disenchanted Items log (chronological OR grouped by base itemID)
    local isGrouped = (db and db.deGroupHistory == true)
    if deRefs.histLogHeader then
        deRefs.histLogHeader:SetText(isGrouped and "Disenchanted Items (Grouped)" or "Disenchanted Items (Newest First)")
    end
    if deRefs.histGroupBtn then
        deRefs.histGroupBtn:SetText(isGrouped and "View: Grouped" or "View: Log")
    end

    local displayList = logList
    if isGrouped then
        local byKey = {}
        local grouped = {}
        for _, entry in ipairs(logList) do
            local resolvedID = entry.itemID
            if not resolvedID and type(entry.link) == "string" then
                resolvedID = tonumber(entry.link:match("item:(%d+)"))
            end
            local key = resolvedID and ("id:" .. tostring(resolvedID)) or ("name:" .. tostring(entry.name or "Item"))
            local g = byKey[key]
            if not g then
                g = {
                    isGrouped = true,
                    key = key,
                    entries = {},
                    name = entry.name or (resolvedID and ("Item #" .. tostring(resolvedID)) or "Item"),
                    link = entry.link,
                    icon = entry.icon,
                    ilvl = entry.ilvl,
                    itemID = resolvedID,
                    count = 0,
                    mats = {},
                    matsById = {},
                    variantSet = {},
                    variantList = {},
                    variantCount = 0,
                    totalNet = 0,
                    pricedNet = 0,
                    totalCost = 0,
                    costCount = 0,
                }
                byKey[key] = g
                tinsert(grouped, g)
            end
            if entry.name and not g.variantSet[entry.name] then
                g.variantSet[entry.name] = true
                tinsert(g.variantList, entry.name)
                g.variantCount = g.variantCount + 1
            end
            local entryNet = GetLogEntryNetValue(entry)
            g.count = g.count + 1
            tinsert(g.entries, entry)
            g.totalNet = g.totalNet + entryNet
            if entry.cost and entry.cost > 0 then
                g.totalCost = g.totalCost + entry.cost
                g.pricedNet = g.pricedNet + entryNet
                g.costCount = g.costCount + 1
            end
            if type(entry.mats) == "table" then
                if #entry.mats > 0 then
                    for _, m in ipairs(entry.mats) do
                        if type(m) == "table" and m.id and type(m.qty) == "number" and m.qty > 0 then
                            g.matsById[m.id] = (g.matsById[m.id] or 0) + m.qty
                        end
                    end
                else
                    for mID, mQty in pairs(entry.mats) do
                        if type(mQty) == "number" and mQty > 0 then
                            g.matsById[mID] = (g.matsById[mID] or 0) + mQty
                        end
                    end
                end
            end
        end
        for _, g in ipairs(grouped) do
            if g.variantCount > 1 then
                local baseName = g.itemID and SafeGetItemInfo(g.itemID) or nil
                if type(baseName) == "string" and baseName ~= "" then
                    g.name = baseName
                else
                    -- Fallback if uncached: longest common word prefix across variants
                    local words = {}
                    for w in (g.variantList[1] or ""):gmatch("%S+") do
                        tinsert(words, w)
                    end
                    local prefixLen = #words
                    for v = 2, #g.variantList do
                        local vw = {}
                        for w in g.variantList[v]:gmatch("%S+") do
                            tinsert(vw, w)
                        end
                        local n = math.min(prefixLen, #vw)
                        local k = 0
                        while k < n and words[k + 1] == vw[k + 1] do
                            k = k + 1
                        end
                        prefixLen = k
                    end
                    while prefixLen > 1 do
                        local lw = words[prefixLen]:lower()
                        if lw == "of" or lw == "the" or lw == "de" or lw == "la" or lw == "du" or lw == "des" or lw == "der" then
                            prefixLen = prefixLen - 1
                        else
                            break
                        end
                    end
                    if prefixLen >= 1 then
                        g.name = table.concat(words, " ", 1, prefixLen)
                    end
                end
            end
            local list = {}
            for mID, mQty in pairs(g.matsById) do
                if type(mQty) == "number" and mQty > 0 then
                    tinsert(list, { id = mID, qty = mQty })
                end
            end
            table.sort(list, function(a, b)
                if a.qty ~= b.qty then return a.qty > b.qty end
                return a.id < b.id
            end)
            g.mats = list
        end
        table.sort(grouped, function(a, b)
            if a.count ~= b.count then return a.count > b.count end
            if a.totalNet ~= b.totalNet then return a.totalNet > b.totalNet end
            return (a.name or "") < (b.name or "")
        end)
        local flattened = {}
        for _, g in ipairs(grouped) do
            g.isExpanded = (g.count > 1 and deExpandedGroups[g.key] == true)
            tinsert(flattened, g)
            if g.isExpanded and g.entries then
                for _, child in ipairs(g.entries) do
                    tinsert(flattened, {
                        isChild = true,
                        parentKey = g.key,
                        name = child.name,
                        link = child.link,
                        icon = child.icon,
                        ilvl = child.ilvl,
                        itemID = child.itemID,
                        mats = child.mats,
                        netValue = child.netValue,
                        cost = child.cost,
                        ts = child.ts,
                        raw = child,
                    })
                end
            end
        end
        displayList = flattened
    end

    local logRowH = 24
    local logChild = deRefs.histLogScrollChild
    for i, entry in ipairs(displayList) do
        local row = deLogRowPool[i]
        if not row then
            row = CreateFrame("Frame", nil, logChild)
            row:SetHeight(logRowH)
            row:EnableMouse(true)

            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(row)
            row.bg = bg
            if i % 2 == 0 then
                SafeSetColorTexture(bg, 0.12, 0.14, 0.19, 0.45)
            else
                SafeSetColorTexture(bg, 0.08, 0.09, 0.13, 0.25)
            end

            local hl = row:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(row)
            SafeSetColorTexture(hl, 0.30, 0.50, 0.80, 0.20)

            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(16, 16)
            icon:SetPoint("LEFT", row, "LEFT", 4, 0)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.icon = icon

            local valText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            valText:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            valText:SetWidth(76)
            valText:SetJustifyH("RIGHT")
            row.valText = valText

            local matsText = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            matsText:SetPoint("RIGHT", valText, "LEFT", -6, 0)
            matsText:SetWidth(deRefs.histLogMatsWidth or 134)
            matsText:SetJustifyH("RIGHT")
            matsText:SetHeight(16)
            if type(matsText.SetWordWrap) == "function" then
                matsText:SetWordWrap(false)
            end
            if type(matsText.SetMaxLines) == "function" then
                matsText:SetMaxLines(1)
            end
            row.matsText = matsText

            local itemText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            itemText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            itemText:SetPoint("RIGHT", matsText, "LEFT", -6, 0)
            itemText:SetHeight(16)
            itemText:SetJustifyH("LEFT")
            if type(itemText.SetWordWrap) == "function" then
                itemText:SetWordWrap(false)
            end
            if type(itemText.SetMaxLines) == "function" then
                itemText:SetMaxLines(1)
            end
            row.itemText = itemText

            row:SetScript("OnEnter", function(self)
                if GameTooltip and self.entry then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    local e = self.entry
                    local ttLink = e.link
                    if e.isGrouped and (e.variantCount or 0) > 1 and e.itemID then
                        ttLink = "item:" .. tostring(e.itemID)
                    end
                    if ttLink and type(GameTooltip.SetHyperlink) == "function" then
                        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, ttLink)
                        if ok then
                            GameTooltip:AddLine(" ")
                        else
                            GameTooltip:SetText(e.name or "Disenchanted Item", 0.2, 1.0, 0.2)
                        end
                    else
                        GameTooltip:SetText(e.name or "Disenchanted Item", 0.2, 1.0, 0.2)
                    end
                    if e.isGrouped then
                        local avgNet = (e.count > 0) and math.floor(e.totalNet / e.count + 0.5) or 0
                        GameTooltip:AddDoubleLine("Times DE'd:", tostring(e.count), 0.9, 0.9, 0.9, 1, 1, 1)
                        if (e.variantCount or 0) > 1 then
                            GameTooltip:AddDoubleLine("Variants merged:", tostring(e.variantCount), 0.75, 0.75, 0.75, 1, 1, 1)
                        end
                        GameTooltip:AddDoubleLine("Total Net (-5%):", FormatMoney(e.totalNet), 0.25, 1.0, 0.45, 1, 1, 1)
                        GameTooltip:AddDoubleLine("Avg Net / DE:", FormatMoney(avgNet), 0.4, 0.85, 1.0, 1, 1, 1)
                        if e.costCount and e.costCount > 0 then
                            local avgCost = math.floor(e.totalCost / e.costCount + 0.5)
                            local totalProf = (e.pricedNet or 0) - e.totalCost
                            local avgProf = math.floor(totalProf / e.costCount + 0.5)
                            local costLabel = (e.costCount < e.count)
                                and string.format(" (%d/%d tracked):", e.costCount, e.count)
                                or ":"
                            GameTooltip:AddDoubleLine("Avg Bought Cost" .. costLabel, FormatMoney(avgCost), 0.9, 0.9, 0.9, 1, 1, 1)
                            GameTooltip:AddDoubleLine("Total Profit" .. costLabel, FormatSignedMoney(totalProf), 1.0, 0.82, 0.0, 1, 1, 1)
                            GameTooltip:AddDoubleLine("Avg Profit / DE:", FormatSignedMoney(avgProf), 1.0, 0.82, 0.0, 1, 1, 1)
                        end
                        local hasMat = false
                        for _, m in ipairs(e.mats or {}) do
                            if m and m.id and m.qty and m.qty > 0 then
                                if not hasMat then
                                    GameTooltip:AddLine(" ")
                                    GameTooltip:AddLine("Observed Avg Yield / DE:", 1, 0.82, 0)
                                    hasMat = true
                                end
                                local avg = (e.count > 0) and (m.qty / e.count) or 0
                                GameTooltip:AddDoubleLine("  " .. SafeGetItemName(m.id),
                                    string.format("%.2fx (total %d)", avg, m.qty), 0.75, 0.88, 1.0, 1, 1, 1)
                            end
                        end
                        if (e.count or 1) > 1 then
                            GameTooltip:AddLine(" ")
                            GameTooltip:AddLine(
                                e.isExpanded and "Click row to collapse individual DEs" or "Click row to expand individual DEs",
                                0.65, 0.65, 0.65)
                        end
                    else
                        local rawEntry = e.raw or e
                        local netValEntry = GetLogEntryNetValue(rawEntry)
                        GameTooltip:AddDoubleLine("Looted:",
                            FormatLogMatsSummary(rawEntry.mats, IsLogEntryPending(rawEntry)), 0.4, 0.85, 1.0, 1, 1, 1)
                        GameTooltip:AddDoubleLine("Net Value (-5%):", FormatMoney(netValEntry), 0.25, 1.0, 0.45, 1, 1, 1)
                        if rawEntry.cost and rawEntry.cost > 0 then
                            GameTooltip:AddDoubleLine("Bought for:", FormatMoney(rawEntry.cost), 0.9, 0.9, 0.9, 1, 1, 1)
                            GameTooltip:AddDoubleLine("Actual Profit:", FormatSignedMoney(netValEntry - rawEntry.cost),
                                1.0, 0.82, 0.0, 1, 1, 1)
                        end
                    end
                    GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function()
                if GameTooltip then
                    GameTooltip:Hide()
                end
            end)
            row:SetScript("OnMouseUp", function(self, button)
                if button == "LeftButton" and self.entry and self.entry.isGrouped and (self.entry.count or 1) > 1 and self.entry.key then
                    deExpandedGroups[self.entry.key] = not (deExpandedGroups[self.entry.key] == true)
                    RefreshDEHistoryUI()
                end
            end)

            deLogRowPool[i] = row
        end

        row.entry = entry
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", logChild, "TOPLEFT", 0, -(i - 1) * logRowH)
        row:SetPoint("TOPRIGHT", logChild, "TOPRIGHT", 0, -(i - 1) * logRowH)
        row.icon:ClearAllPoints()
        if entry.isChild then
            row.icon:SetPoint("LEFT", row, "LEFT", 20, 0)
            if row.bg then
                SafeSetColorTexture(row.bg, 0.05, 0.07, 0.12, 0.55)
            end
        else
            row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
            if row.bg then
                if i % 2 == 0 then
                    SafeSetColorTexture(row.bg, 0.12, 0.14, 0.19, 0.45)
                else
                    SafeSetColorTexture(row.bg, 0.08, 0.09, 0.13, 0.25)
                end
            end
        end
        row.icon:SetTexture(entry.icon or FALLBACK_ICON)
        if entry.isGrouped then
            row.itemText:SetTextColor(0.20, 1.00, 0.20)
            local prefix = ""
            if (entry.count or 1) > 1 then
                prefix = entry.isExpanded and "|cffffd100[-]|r " or "|cffffd100[+]|r "
            end
            row.itemText:SetText(string.format("%s%s |cffffd100(x%d)|r", prefix, entry.name or "Item", entry.count or 1))
            row.matsText:SetText("|cff88ccff" .. FormatLogMatsSummary(entry.mats, false) .. "|r")
            row.valText:SetText(FormatMoney(entry.totalNet or 0))
        else
            local rawEntry = entry.raw or entry
            if entry.isChild then
                row.itemText:SetTextColor(0.75, 0.92, 0.75)
            else
                row.itemText:SetTextColor(0.20, 1.00, 0.20)
            end
            local ilvlTag = (rawEntry.ilvl and rawEntry.ilvl > 0) and string.format(" (%d)", rawEntry.ilvl) or ""
            row.itemText:SetText((rawEntry.name or "Item") .. ilvlTag)
            row.matsText:SetText("|cff88ccff" .. FormatLogMatsSummary(rawEntry.mats, IsLogEntryPending(rawEntry)) .. "|r")
            row.valText:SetText(FormatMoney(GetLogEntryNetValue(rawEntry)))
        end
        row:Show()
    end
    for i = #displayList + 1, #deLogRowPool do
        deLogRowPool[i]:Hide()
    end
    logChild:SetHeight(math.max(1, #displayList * logRowH))
    if deRefs.histLogEmpty then
        if #displayList == 0 then
            deRefs.histLogEmpty:Show()
        else
            deRefs.histLogEmpty:Hide()
        end
    end
end

local function SetDEActiveTab(tabKey)
    if IsInCombat() then
        PrintMsg("Cannot switch DE tabs while in combat.")
        return
    end
    deActiveTab = tabKey or "queue"
    if not deFrame then
        return
    end

    local function StyleTab(btn, isActive)
        if not btn then
            return
        end
        if isActive then
            btn:Disable()
        else
            btn:Enable()
        end
    end

    StyleTab(deRefs.tabQueueBtn, deActiveTab == "queue")
    StyleTab(deRefs.tabSessionBtn, deActiveTab == "session")
    StyleTab(deRefs.tabLifetimeBtn, deActiveTab == "lifetime")

    if deActiveTab == "queue" then
        if deRefs.queuePanel then
            deRefs.queuePanel:Show()
        end
        if deRefs.historyPanel then
            deRefs.historyPanel:Hide()
        end
        RefreshDEQueueUI()
    else
        if deRefs.queuePanel then
            deRefs.queuePanel:Hide()
        end
        if deRefs.historyPanel then
            deRefs.historyPanel:Show()
        end
        RefreshDEHistoryUI()
    end
end

RefreshActiveDETab = function()
    if not deFrame or not deFrame:IsShown() then
        return
    end
    if deActiveTab == "queue" then
        RefreshDEQueueUI()
    else
        RefreshDEHistoryUI()
    end
end

local function CreateDEQueueFrame()
    if not db then
        InitDB()
    end
    if deFrame then
        return deFrame
    end
    if IsInCombat() then
        PrintMsg("Cannot open Disenchant Queue while in combat.")
        return nil
    end

    local DE_WIDTH = 450
    local DE_HEIGHT = 460

    deFrame = CreateFrame("Frame", "SalvageCalcDEFrame", UIParent, BACKDROP_TEMPLATE)
    deFrame:SetSize(DE_WIDTH, DE_HEIGHT)
    deFrame:SetScale(db.uiScale or DEFAULTS.uiScale)
    deFrame:SetPoint("CENTER", UIParent, "CENTER", 220, 40)
    deFrame:SetMovable(true)
    deFrame:EnableMouse(true)
    deFrame:RegisterForDrag("LeftButton")
    deFrame:SetClampedToScreen(true)
    deFrame:SetFrameStrata("HIGH")
    if type(deFrame.SetToplevel) == "function" then deFrame:SetToplevel(true) end
    ApplyBackdrop(deFrame, 0.96, 0.35, 0.55, 0.78)

    deFrame:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    deFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        if db and point and relativePoint then
            db.dePosition = {
                point = point,
                relativePoint = relativePoint,
                x = x,
                y = y
            }
        end
    end)

    if db and type(db.dePosition) == "table" and db.dePosition.point then
        deFrame:ClearAllPoints()
        deFrame:SetPoint(db.dePosition.point, UIParent, db.dePosition.relativePoint or "CENTER", db.dePosition.x or 0,
            db.dePosition.y or 0)
    end

    if type(UISpecialFrames) == "table" then
        tinsert(UISpecialFrames, "SalvageCalcDEFrame")
    end

    -- Header
    local titleIcon = deFrame:CreateTexture(nil, "ARTWORK")
    titleIcon:SetSize(20, 20)
    titleIcon:SetPoint("TOPLEFT", deFrame, "TOPLEFT", 12, -10)
    titleIcon:SetTexture("Interface\\AddOns\\SalvageCalc\\icon")
    titleIcon:SetTexCoord(0.06, 0.94, 0.06, 0.94)

    local title = deFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", titleIcon, "RIGHT", 6, 0)
    title:SetText("|cff55ccffSalvage|r|cffffd100Calc|r |cff88ccffDE Queue|r")

    local closeBtn = CreateFrame("Button", nil, deFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", deFrame, "TOPRIGHT", -4, -4)

    local refreshBtn = CreateFrame("Button", nil, deFrame, "UIPanelButtonTemplate")
    refreshBtn:SetSize(68, 22)
    refreshBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    refreshBtn:SetText("Refresh")
    refreshBtn:SetScript("OnClick", function()
        RefreshLivePrices()
        RefreshActiveDETab()
    end)

    local dashHeaderBtn = CreateFrame("Button", nil, deFrame, "UIPanelButtonTemplate")
    dashHeaderBtn:SetSize(88, 22)
    dashHeaderBtn:SetPoint("RIGHT", refreshBtn, "LEFT", -6, 0)
    dashHeaderBtn:SetText("Dashboard")
    dashHeaderBtn:SetScript("OnClick", function()
        if type(NS.ToggleDashboardFrame) == "function" then
            NS.ToggleDashboardFrame()
        end
    end)

    if type(NS.CreateMainButton) == "function" then
        NS.CreateMainButton(deFrame, dashHeaderBtn, -4)
    end

    local headerDiv = deFrame:CreateTexture(nil, "ARTWORK")
    SafeSetColorTexture(headerDiv, 0.35, 0.55, 0.78, 0.45)
    headerDiv:SetHeight(1)
    headerDiv:SetPoint("TOPLEFT", deFrame, "TOPLEFT", 12, -38)
    headerDiv:SetPoint("TOPRIGHT", deFrame, "TOPRIGHT", -12, -38)

    -- 3-Tab Bar: Queue | Session | Lifetime
    local tabW = 138
    local tabQueueBtn = CreateFrame("Button", nil, deFrame, "UIPanelButtonTemplate")
    tabQueueBtn:SetSize(tabW, 22)
    tabQueueBtn:SetPoint("TOPLEFT", deFrame, "TOPLEFT", 12, -44)
    tabQueueBtn:SetText("Queue")
    tabQueueBtn:SetScript("OnClick", function()
        SetDEActiveTab("queue")
    end)
    deRefs.tabQueueBtn = tabQueueBtn

    local tabSessionBtn = CreateFrame("Button", nil, deFrame, "UIPanelButtonTemplate")
    tabSessionBtn:SetSize(tabW, 22)
    tabSessionBtn:SetPoint("LEFT", tabQueueBtn, "RIGHT", 6, 0)
    tabSessionBtn:SetText("Session")
    tabSessionBtn:SetScript("OnClick", function()
        SetDEActiveTab("session")
    end)
    deRefs.tabSessionBtn = tabSessionBtn

    local tabLifetimeBtn = CreateFrame("Button", nil, deFrame, "UIPanelButtonTemplate")
    tabLifetimeBtn:SetSize(tabW, 22)
    tabLifetimeBtn:SetPoint("LEFT", tabSessionBtn, "RIGHT", 6, 0)
    tabLifetimeBtn:SetText("Lifetime")
    tabLifetimeBtn:SetScript("OnClick", function()
        SetDEActiveTab("lifetime")
    end)
    deRefs.tabLifetimeBtn = tabLifetimeBtn

    -- Panel 1: Queue Panel
    local queuePanel = CreateFrame("Frame", nil, deFrame)
    queuePanel:SetPoint("TOPLEFT", deFrame, "TOPLEFT", 0, -70)
    queuePanel:SetPoint("BOTTOMRIGHT", deFrame, "BOTTOMRIGHT", 0, 0)
    deRefs.queuePanel = queuePanel

    -- Options row: Skip Soulbound + Clear Ignore
    local skipBoundCheck = CreateFrame("CheckButton", nil, queuePanel, "UICheckButtonTemplate")
    skipBoundCheck:SetSize(22, 22)
    skipBoundCheck:SetPoint("TOPLEFT", queuePanel, "TOPLEFT", 12, -2)
    skipBoundCheck:SetScript("OnClick", function(self)
        db.deSkipSoulbound = self:GetChecked() and true or false
        RefreshDEQueueUI()
    end)
    deRefs.skipBoundCheck = skipBoundCheck

    local skipBoundLabel = queuePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    skipBoundLabel:SetPoint("LEFT", skipBoundCheck, "RIGHT", 2, 0)
    skipBoundLabel:SetText("Skip BoP")

    local requireSalvagerCheck = CreateFrame("CheckButton", nil, queuePanel, "UICheckButtonTemplate")
    requireSalvagerCheck:SetSize(22, 22)
    requireSalvagerCheck:SetPoint("LEFT", skipBoundLabel, "RIGHT", 6, 0)
    requireSalvagerCheck:SetScript("OnClick", function(self)
        db.deRequireSalvagerBuff = self:GetChecked() and true or false
        deLastHadSalvagerBuff = HasArcaneSalvagerBuff()
        RefreshDEQueueUI()
    end)
    requireSalvagerCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Require Arcane Salvager Buff", 1, 0.82, 0)
        GameTooltip:AddLine("Locks Disenchant Next and plays a warning sound if your Arcane Salvager buff drops (e.g. from layering or expiring).", 1, 1, 1, true)
        GameTooltip:AddLine("Uncheck to disenchant without the buff.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    requireSalvagerCheck:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    deRefs.requireSalvagerCheck = requireSalvagerCheck

    local requireSalvagerLabel = queuePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    requireSalvagerLabel:SetPoint("LEFT", requireSalvagerCheck, "RIGHT", 2, 0)
    requireSalvagerLabel:SetText("Req. Salv")

    local skipVendorCheck = CreateFrame("CheckButton", nil, queuePanel, "UICheckButtonTemplate")
    skipVendorCheck:SetSize(22, 22)
    skipVendorCheck:SetPoint("LEFT", requireSalvagerLabel, "RIGHT", 6, 0)
    skipVendorCheck:SetScript("OnClick", function(self)
        db.deSkipVendorBetter = self:GetChecked() and true or false
        RefreshDEQueueUI()
    end)
    skipVendorCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Skip Vendor > DE", 1, 0.82, 0)
        GameTooltip:AddLine("Automatically hides Uncommon gear whose Vendor sell price is higher than its expected Disenchant value.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    skipVendorCheck:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    deRefs.skipVendorCheck = skipVendorCheck

    local skipVendorLabel = queuePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    skipVendorLabel:SetPoint("LEFT", skipVendorCheck, "RIGHT", 2, 0)
    skipVendorLabel:SetText("V>DE")

    local wheelOwner = CreateFrame("Frame", nil, UIParent)
    deRefs.wheelOwner = wheelOwner
    deRefs.UpdateScrollWheel = function()
        if not deRefs.wheelOwner or (InCombatLockdown and InCombatLockdown()) then
            return
        end
        local active = deFrame and deFrame:IsShown() and deRefs.scrollDECheck and deRefs.scrollDECheck:GetChecked()
        if active and SetOverrideBindingClick then
            SetOverrideBindingClick(deRefs.wheelOwner, true, "MOUSEWHEELUP", "SalvageCalcDEActionBtn", "LeftButton")
            SetOverrideBindingClick(deRefs.wheelOwner, true, "MOUSEWHEELDOWN", "SalvageCalcDEActionBtn", "LeftButton")
        elseif ClearOverrideBindings then
            ClearOverrideBindings(deRefs.wheelOwner)
        end
        if deRefs.scrollFrame and deRefs.scrollFrame.EnableMouseWheel then
            deRefs.scrollFrame:EnableMouseWheel(not active)
        end
    end

    local scrollDECheck = CreateFrame("CheckButton", nil, queuePanel, "UICheckButtonTemplate")
    scrollDECheck:SetSize(22, 22)
    scrollDECheck:SetPoint("BOTTOMLEFT", queuePanel, "BOTTOMLEFT", 12, 40)
    scrollDECheck:SetScript("OnClick", function(self)
        if deRefs.UpdateScrollWheel then
            deRefs.UpdateScrollWheel()
        end
        if deRefs.UpdateBindButtonText then
            deRefs.UpdateBindButtonText()
        end
    end)
    deFrame:SetScript("OnUpdate", function(self, elapsed)
        self._badgeTick = (self._badgeTick or 0) + elapsed
        if self._badgeTick >= 1.0 then
            self._badgeTick = 0
            if deRefs.salvagerBadge and NS.FormatSalvagerBadgeText then
                deRefs.salvagerBadge:SetText(NS.FormatSalvagerBadgeText())
            end
        end
    end)
    scrollDECheck:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Scroll Wheel Disenchant", 1, 0.82, 0)
        GameTooltip:AddLine("While checked and this window is open, scrolling Mouse Wheel Up or Down triggers Disenchant Next.", 1, 1, 1, true)
        GameTooltip:AddLine("Automatically disabled when closing the window or entering combat.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    scrollDECheck:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    deRefs.scrollDECheck = scrollDECheck

    local scrollDELabel = queuePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    scrollDELabel:SetPoint("LEFT", scrollDECheck, "RIGHT", 2, 0)
    scrollDELabel:SetText("Scroll DE")

    local clearBlacklistBtn = CreateFrame("Button", nil, queuePanel, "UIPanelButtonTemplate")
    clearBlacklistBtn:SetSize(96, 20)
    clearBlacklistBtn:SetPoint("TOPRIGHT", queuePanel, "TOPRIGHT", -12, -3)
    clearBlacklistBtn:SetText("Blacklist (0)")
    clearBlacklistBtn:SetScript("OnClick", function()
        if type(NS.ToggleBlacklistFrame) == "function" then
            NS.ToggleBlacklistFrame()
        end
    end)
    clearBlacklistBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Blacklist Manager (/sc blacklist)", 1, 0.82, 0)
        GameTooltip:AddLine("View and remove individual permanently blacklisted items (shared with Buy Queue Shift+Skip).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    clearBlacklistBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    deRefs.clearBlacklistBtn = clearBlacklistBtn

    local clearSelBtn = CreateFrame("Button", nil, queuePanel, "UIPanelButtonTemplate")
    clearSelBtn:SetSize(38, 20)
    clearSelBtn:SetPoint("RIGHT", clearBlacklistBtn, "LEFT", -3, 0)
    clearSelBtn:SetText("None")
    clearSelBtn:SetScript("OnClick", function()
        for _, item in ipairs(deQueueItems) do
            deUncheckedSlots[GetDEEntryKey(item)] = true
        end
        RefreshDEQueueUI()
    end)
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(clearSelBtn, "Uncheck All", {
            "Unchecks every item in the current DE Queue list so you can manually pick just a few to disenchant."
        })
    end

    local selectAllBtn = CreateFrame("Button", nil, queuePanel, "UIPanelButtonTemplate")
    selectAllBtn:SetSize(30, 20)
    selectAllBtn:SetPoint("RIGHT", clearSelBtn, "LEFT", -3, 0)
    selectAllBtn:SetText("All")
    selectAllBtn:SetScript("OnClick", function()
        deUncheckedSlots = {}
        RefreshDEQueueUI()
    end)
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(selectAllBtn, "Check All", {
            "Checks every eligible item in the DE Queue list so Disenchant Next processes all of them."
        })
    end

    -- Up Next banner
    local upNextText = queuePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    upNextText:SetPoint("TOPLEFT", queuePanel, "TOPLEFT", 14, -28)
    upNextText:SetPoint("TOPRIGHT", queuePanel, "TOPRIGHT", -14, -28)
    upNextText:SetJustifyH("LEFT")
    deRefs.upNextText = upNextText

    -- Queue list container
    local listFrame = CreateFrame("Frame", nil, queuePanel, BACKDROP_TEMPLATE)
    listFrame:SetPoint("TOPLEFT", queuePanel, "TOPLEFT", 12, -46)
    listFrame:SetPoint("BOTTOMRIGHT", queuePanel, "BOTTOMRIGHT", -12, 88)
    ApplyBackdrop(listFrame, 0.65, 0.30, 0.36, 0.48)

    local scrollFrame = CreateFrame("ScrollFrame", "SalvageCalcDEScrollFrame", listFrame, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 6, -6)
    scrollFrame:SetPoint("BOTTOMRIGHT", listFrame, "BOTTOMRIGHT", -24, 6)
    deRefs.scrollFrame = scrollFrame

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(DE_WIDTH - 54, 1)
    scrollFrame:SetScrollChild(scrollChild)
    deRefs.scrollChild = scrollChild

    -- Summary bar (hover for quick breakdown, click to jump to Session tab)
    local summaryBtn = CreateFrame("Button", nil, queuePanel)
    summaryBtn:SetHeight(18)
    summaryBtn:SetPoint("BOTTOMLEFT", queuePanel, "BOTTOMLEFT", 14, 66)
    summaryBtn:SetPoint("BOTTOMRIGHT", queuePanel, "BOTTOMRIGHT", -14, 66)
    summaryBtn:SetScript("OnClick", function()
        SetDEActiveTab("session")
    end)
    summaryBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("DE Session & Lifetime Summary", 1, 0.82, 0)
        local lifetimeCount = (db.deHistory and db.deHistory.totalCount) or 0
        local lifetimeNet = ComputeMatTableValues(db.deHistory and db.deHistory.mats)
        GameTooltip:AddDoubleLine("Session DE'd:", tostring(deSessionCount), 0.9, 0.9, 0.9, 1, 1, 1)
        GameTooltip:AddDoubleLine("Session Value (net -5%):", FormatMoney(GetDESessionLootValueNet()), 0.25, 1.0, 0.45,
            1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Lifetime DE'd:", tostring(lifetimeCount), 0.9, 0.9, 0.9, 1, 1, 1)
        GameTooltip:AddDoubleLine("Lifetime Value (net -5%):", FormatMoney(lifetimeNet), 1.0, 0.82, 0.0, 1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to open Session history tab.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    summaryBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    local summaryText = summaryBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    summaryText:SetAllPoints(summaryBtn)
    summaryText:SetJustifyH("LEFT")
    deRefs.summaryText = summaryText

    -- Secure One-Click Disenchant Button
    local actionBtn = CreateFrame("Button", "SalvageCalcDEActionBtn", queuePanel,
        "SecureActionButtonTemplate, UIPanelButtonTemplate")
    actionBtn:SetSize(236, 26)
    actionBtn:SetPoint("BOTTOMLEFT", queuePanel, "BOTTOMLEFT", 12, 12)
    actionBtn:RegisterForClicks("AnyDown", "AnyUp")
    actionBtn:SetText("Disenchant (0)")
    actionBtn:SetScript("PreClick", function()
        deRefs.suppressErrorsUntil = (GetTime and GetTime() or 0) + 0.25
        if UIErrorsFrame and UIErrorsFrame.UnregisterEvent then
            UIErrorsFrame:UnregisterEvent("UI_ERROR_MESSAGE")
        end
    end)
    actionBtn:SetScript("PostClick", function()
        if UIErrorsFrame and UIErrorsFrame.Clear then
            UIErrorsFrame:Clear()
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.25, function()
                if (GetTime and GetTime() or 0) >= (deRefs.suppressErrorsUntil or 0) then
                    if UIErrorsFrame and UIErrorsFrame.RegisterEvent then
                        UIErrorsFrame:RegisterEvent("UI_ERROR_MESSAGE")
                    end
                end
            end)
        elseif UIErrorsFrame and UIErrorsFrame.RegisterEvent then
            UIErrorsFrame:RegisterEvent("UI_ERROR_MESSAGE")
        end
    end)
    actionBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("One-Click Disenchant", 1, 0.82, 0)
        GameTooltip:AddLine("Click once per item to Disenchant the top item in the queue.", 1, 1, 1, true)
        GameTooltip:AddLine("Queue automatically advances as items are disenchanted.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    actionBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    deRefs.actionBtn = actionBtn

    local bindBtn = CreateFrame("Button", nil, queuePanel, "UIPanelButtonTemplate")
    bindBtn:SetSize(110, 22)
    bindBtn:SetPoint("LEFT", scrollDELabel, "RIGHT", 12, 0)
    bindBtn:EnableKeyboard(false)
    if bindBtn.SetPropagateKeyboardInput then
        bindBtn:SetPropagateKeyboardInput(true)
    end
    deRefs.bindBtn = bindBtn
    deRefs.UpdateBindButtonText = function()
        if not deRefs.bindBtn then
            return
        end
        local key1 = GetBindingKey and GetBindingKey("CLICK SalvageCalcDEActionBtn:LeftButton")
        deRefs.bindBtn:SetText(key1 and ("Key: " .. key1) or "Bind Key")
    end
    bindBtn:SetScript("OnClick", function(self)
        if InCombatLockdown and InCombatLockdown() then
            PrintMsg("Cannot change keybinds while in combat.")
            return
        end
        if self.listening then
            self.listening = false
            self:EnableKeyboard(false)
            if self.SetPropagateKeyboardInput then
                self:SetPropagateKeyboardInput(true)
            end
            deRefs.UpdateBindButtonText()
        else
            self.listening = true
            self:SetText("Press key...")
            self:EnableKeyboard(true)
            if self.SetPropagateKeyboardInput then
                self:SetPropagateKeyboardInput(false)
            end
        end
    end)
    bindBtn:SetScript("OnKeyDown", function(self, key)
        if not self.listening then
            return
        end
        if key == "LSHIFT" or key == "RSHIFT" or key == "LCTRL" or key == "RCTRL" or key == "LALT" or key == "RALT" or key == "UNKNOWN" then
            return
        end
        self.listening = false
        self:EnableKeyboard(false)
        if self.SetPropagateKeyboardInput then
            self:SetPropagateKeyboardInput(true)
        end
        if key == "ESCAPE" then
            if GetBindingKey and SetBinding and SaveBindings and GetCurrentBindingSet then
                local oldKey = GetBindingKey("CLICK SalvageCalcDEActionBtn:LeftButton")
                if oldKey then
                    SetBinding(oldKey)
                    SaveBindings(GetCurrentBindingSet())
                end
            end
            deRefs.UpdateBindButtonText()
            return
        end
        local prefix = ""
        if IsAltKeyDown and IsAltKeyDown() then prefix = prefix .. "ALT-" end
        if IsControlKeyDown and IsControlKeyDown() then prefix = prefix .. "CTRL-" end
        if IsShiftKeyDown and IsShiftKeyDown() then prefix = prefix .. "SHIFT-" end
        local fullKey = prefix .. key
        if GetBindingKey and SetBinding and SetBindingClick and SaveBindings and GetCurrentBindingSet then
            local oldKey = GetBindingKey("CLICK SalvageCalcDEActionBtn:LeftButton")
            if oldKey then
                SetBinding(oldKey)
            end
            SetBindingClick(fullKey, "SalvageCalcDEActionBtn", "LeftButton")
            SaveBindings(GetCurrentBindingSet())
        end
        deRefs.UpdateBindButtonText()
    end)
    bindBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Disenchant Keybind", 1, 0.82, 0)
        GameTooltip:AddLine("Click, then press any key to bind Disenchant Next.", 1, 1, 1, true)
        GameTooltip:AddLine("Press ESC while binding to clear the current keybind.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    bindBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    deRefs.UpdateBindButtonText()

    local deSalvagerBadge = queuePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    deSalvagerBadge:SetPoint("LEFT", bindBtn, "RIGHT", 10, 0)
    deRefs.salvagerBadge = deSalvagerBadge

    local deSortBtn = CreateFrame("Button", nil, queuePanel, "UIPanelButtonTemplate")
    deSortBtn:SetSize(74, 22)
    deSortBtn:SetPoint("BOTTOMRIGHT", queuePanel, "BOTTOMRIGHT", -12, 40)
    local function UpdateDESortBtnText()
        local m = (db and db.deSortMode) or "ilvl"
        deSortBtn:SetText(m == "value" and "Sort: Val" or (m == "bags" and "Sort: Bag" or "Sort: ilvl"))
    end
    UpdateDESortBtnText()
    deSortBtn:SetScript("OnClick", function()
        local cur = (db and db.deSortMode) or "ilvl"
        db.deSortMode = (cur == "ilvl" and "value") or (cur == "value" and "bags") or "ilvl"
        UpdateDESortBtnText()
        RefreshDEQueueUI()
    end)
    deRefs.deSortBtn = deSortBtn
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(deSortBtn, "Sort DE Queue", {
            "Cycles the order items are disenchanted:",
            "• ilvl: Highest item level first.",
            "• Val: Highest expected net DE value first.",
            "• Bag: Standard bag & slot order."
        })
    end

    local lootGearBtn = CreateFrame("Button", nil, queuePanel, "UIPanelButtonTemplate")
    lootGearBtn:SetSize(76, 22)
    lootGearBtn:SetPoint("RIGHT", deSortBtn, "LEFT", -6, 0)
    lootGearBtn:SetText("Loot Gear")
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(lootGearBtn, "Loot Gear from Mailbox", {
            "Open your Mailbox first, then click to pull Uncommon disenchantable gear into your bags.",
            "Always keeps at least 3 bag slots free so you have space for Dust, Essences, and Shards."
        })
    end
    lootGearBtn:SetScript("OnClick", function()
        if not isMailboxOpen then
            PrintMsg("Open your Mailbox first to loot bought gear.")
            return
        end
        local function CountFreeGearSlots()
            local free = 0
            local maxBag = NUM_BAG_SLOTS or 4
            for b = 0, maxBag do
                if C_Container and type(C_Container.GetContainerNumFreeSlots) == "function" then
                    local ok, f = pcall(C_Container.GetContainerNumFreeSlots, b)
                    if ok and type(f) == "number" then free = free + f end
                elseif type(GetContainerNumFreeSlots) == "function" then
                    local ok, f = pcall(GetContainerNumFreeSlots, b)
                    if ok and type(f) == "number" then free = free + f end
                end
            end
            return free
        end
        local looted = 0
        local function StepLoot()
            if not isMailboxOpen then return end
            if CountFreeGearSlots() <= 3 then
                PrintMsg(string.format("Looted %d gear item(s) (kept 3+ bag slots free for DE mats).", looted))
                ScanBagsForUncommonArmor()
                RefreshDEQueueUI()
                return
            end
            local num = (type(GetInboxNumItems) == "function" and GetInboxNumItems()) or 0
            local found = false
            for m = num, 1, -1 do
                for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
                    local link = type(GetInboxItemLink) == "function" and GetInboxItemLink(m, a) or nil
                    if link then
                        local _, _, quality, _, _, _, _, _, equipLoc = SafeGetItemInfo(link)
                        if quality == 2 and type(equipLoc) == "string" and equipLoc ~= "" and not NON_DISENCHANTABLE_EQUIP_LOCS[equipLoc] and not IsItemNonDisenchantable(link) then
                            if type(TakeInboxItem) == "function" then
                                TakeInboxItem(m, a)
                                looted = looted + 1
                                found = true
                                break
                            end
                        end
                    end
                end
                if found then break end
            end
            if found and C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.22, StepLoot)
            else
                PrintMsg(string.format("Looted %d gear item(s) from Mailbox.", looted))
                ScanBagsForUncommonArmor()
                RefreshDEQueueUI()
            end
        end
        StepLoot()
    end)
    lootGearBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Smart Loot Gear (Mailbox)", 1, 0.82, 0)
        GameTooltip:AddLine("Loots Uncommon disenchantable gear from your Mailbox while always leaving 3+ bag slots free for DE mats.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    lootGearBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    local ignoreNextBtn = CreateFrame("Button", nil, queuePanel, "UIPanelButtonTemplate")
    ignoreNextBtn:SetSize(180, 26)
    ignoreNextBtn:SetPoint("BOTTOMRIGHT", queuePanel, "BOTTOMRIGHT", -12, 12)
    ignoreNextBtn:SetText("Blacklist Top Item")
    ignoreNextBtn:SetScript("OnClick", function()
        local top = GetNextCheckedDEItem()
        if top and top.itemID then
            db.deBlacklist[top.itemID] = true
            PrintMsg(string.format("Blacklisted %s in DE Queue.", top.name))
            if type(NS.NotifyBlacklistChanged) == "function" then
                NS.NotifyBlacklistChanged()
            else
                RefreshDEQueueUI()
            end
        end
    end)
    deRefs.ignoreNextBtn = ignoreNextBtn

    -- Panel 2 & 3: Shared History Panel (Session / Lifetime)
    local historyPanel = CreateFrame("Frame", nil, deFrame)
    historyPanel:SetPoint("TOPLEFT", deFrame, "TOPLEFT", 0, -70)
    historyPanel:SetPoint("BOTTOMRIGHT", deFrame, "BOTTOMRIGHT", 0, 0)
    historyPanel:Hide()
    deRefs.historyPanel = historyPanel

    -- Top Stats Summary Box
    local statsBox = CreateFrame("Frame", nil, historyPanel, BACKDROP_TEMPLATE)
    statsBox:SetPoint("TOPLEFT", historyPanel, "TOPLEFT", 12, -2)
    statsBox:SetPoint("TOPRIGHT", historyPanel, "TOPRIGHT", -12, -2)
    statsBox:SetHeight(44)
    ApplyBackdrop(statsBox, 0.65, 0.30, 0.36, 0.48)

    local histResetBtn = CreateFrame("Button", nil, statsBox, "UIPanelButtonTemplate")
    histResetBtn:SetSize(96, 22)
    histResetBtn:SetPoint("RIGHT", statsBox, "RIGHT", -8, 0)
    histResetBtn:SetText("Reset Session")
    histResetBtn:SetScript("OnClick", function()
        if deActiveTab == "lifetime" then
            if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
                NS.ResetDEHistory(true)
                PrintMsg("Lifetime disenchant history & pending buy costs cleared.")
            else
                PrintMsg("Hold Shift and click Reset to clear Lifetime disenchant history.")
            end
        else
            NS.ResetDEHistory(false)
            PrintMsg("Session disenchant history & Buy Queue counters cleared.")
        end
    end)
    deRefs.histResetBtn = histResetBtn

    local histStatsLeft = statsBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    histStatsLeft:SetPoint("LEFT", statsBox, "LEFT", 10, 0)
    histStatsLeft:SetJustifyH("LEFT")
    deRefs.histStatsLeft = histStatsLeft

    local histStatsRight = statsBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    histStatsRight:SetPoint("RIGHT", histResetBtn, "LEFT", -10, 0)
    histStatsRight:SetJustifyH("RIGHT")
    deRefs.histStatsRight = histStatsRight

    -- Materials Received Section
    local matsHeader = historyPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    matsHeader:SetPoint("TOPLEFT", statsBox, "BOTTOMLEFT", 2, -6)
    matsHeader:SetText("Materials Received (Net -5% AH)")

    local matsBox = CreateFrame("Frame", nil, historyPanel, BACKDROP_TEMPLATE)
    matsBox:SetPoint("TOPLEFT", matsHeader, "BOTTOMLEFT", -2, -3)
    matsBox:SetPoint("TOPRIGHT", historyPanel, "TOPRIGHT", -12, -67)
    matsBox:SetHeight(124)
    ApplyBackdrop(matsBox, 0.65, 0.30, 0.36, 0.48)

    local matScroll = CreateFrame("ScrollFrame", "SalvageCalcDEMatHistScroll", matsBox, "UIPanelScrollFrameTemplate")
    matScroll:SetPoint("TOPLEFT", matsBox, "TOPLEFT", 6, -6)
    matScroll:SetPoint("BOTTOMRIGHT", matsBox, "BOTTOMRIGHT", -24, 6)

    local matScrollChild = CreateFrame("Frame", nil, matScroll)
    matScrollChild:SetSize(DE_WIDTH - 54, 1)
    matScroll:SetScrollChild(matScrollChild)
    deRefs.histMatScrollChild = matScrollChild

    local histMatEmpty = matsBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    histMatEmpty:SetPoint("CENTER", matsBox, "CENTER", -10, 0)
    histMatEmpty:SetText("No enchanting materials looted yet.")
    deRefs.histMatEmpty = histMatEmpty

    -- Disenchanted Items Log Section
    local logHeader = historyPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    logHeader:SetPoint("TOPLEFT", matsBox, "BOTTOMLEFT", 2, -8)
    logHeader:SetText("Disenchanted Items (Newest First)")
    deRefs.histLogHeader = logHeader

    local histGroupBtn = CreateFrame("Button", nil, historyPanel, "UIPanelButtonTemplate")
    histGroupBtn:SetSize(96, 18)
    histGroupBtn:SetPoint("TOPRIGHT", matsBox, "BOTTOMRIGHT", 0, -4)
    histGroupBtn:SetText("View: Log")
    histGroupBtn:SetScript("OnClick", function()
        db.deGroupHistory = not (db.deGroupHistory == true)
        RefreshDEHistoryUI()
    end)
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(histGroupBtn, "Toggle Log / Grouped View", {
            "View: Log — Lists every individual disenchant event (newest first).",
            "View: Grouped — Merges items with the same base itemID (combining random suffixes like 'of the Bear' / 'of Agility') to show total DE count, combined materials, total/avg value, and observed yield per DE on hover."
        })
    end
    deRefs.histGroupBtn = histGroupBtn

    local logBox = CreateFrame("Frame", nil, historyPanel, BACKDROP_TEMPLATE)
    logBox:SetPoint("TOPLEFT", logHeader, "BOTTOMLEFT", -2, -5)
    logBox:SetPoint("BOTTOMRIGHT", historyPanel, "BOTTOMRIGHT", -12, 12)
    ApplyBackdrop(logBox, 0.65, 0.30, 0.36, 0.48)

    local logScroll = CreateFrame("ScrollFrame", "SalvageCalcDELogHistScroll", logBox, "UIPanelScrollFrameTemplate")
    logScroll:SetPoint("TOPLEFT", logBox, "TOPLEFT", 6, -6)
    logScroll:SetPoint("BOTTOMRIGHT", logBox, "BOTTOMRIGHT", -24, 6)

    local logScrollChild = CreateFrame("Frame", nil, logScroll)
    logScrollChild:SetSize(DE_WIDTH - 54, 1)
    logScroll:SetScrollChild(logScrollChild)
    deRefs.histLogScroll = logScroll
    deRefs.histLogScrollChild = logScrollChild
    deRefs.histMatScroll = matScroll

    local function SyncDEHistoryWidths(frameWidth)
        local fw = frameWidth or (deFrame and deFrame:GetWidth()) or DE_WIDTH
        local fallbackW = math.max(200, fw - 54)
        local matW = frameWidth and fallbackW or ((deRefs.histMatScroll and deRefs.histMatScroll:GetWidth()) or 0)
        if matW <= 1 then matW = fallbackW end
        if deRefs.histMatScrollChild then
            deRefs.histMatScrollChild:SetWidth(matW)
        end
        if deRefs.histMatScroll and type(deRefs.histMatScroll.UpdateScrollChildRect) == "function" then
            deRefs.histMatScroll:UpdateScrollChildRect()
        end

        local logW = frameWidth and fallbackW or ((deRefs.histLogScroll and deRefs.histLogScroll:GetWidth()) or 0)
        if logW <= 1 then logW = fallbackW end
        if deRefs.histLogScrollChild then
            deRefs.histLogScrollChild:SetWidth(logW)
        end
        if deRefs.histLogScroll and type(deRefs.histLogScroll.UpdateScrollChildRect) == "function" then
            deRefs.histLogScroll:UpdateScrollChildRect()
        end

        local matsW = math.floor(math.max(134, math.min(logW - 260, logW * 0.40)))
        deRefs.histLogMatsWidth = matsW
        for _, row in ipairs(deLogRowPool) do
            if row and row.matsText then
                row.matsText:SetWidth(matsW)
            end
        end
    end
    deRefs.SyncHistoryWidths = SyncDEHistoryWidths

    local histLogEmpty = logBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    histLogEmpty:SetPoint("CENTER", logBox, "CENTER", -10, 0)
    histLogEmpty:SetText("No items disenchanted yet.")
    deRefs.histLogEmpty = histLogEmpty

    deFrame:SetScript("OnShow", function()
        RefreshLivePrices()
        SyncDEHistoryWidths()
        SetDEActiveTab(deActiveTab)
        if deRefs.salvagerBadge and NS.FormatSalvagerBadgeText then
            deRefs.salvagerBadge:SetText(NS.FormatSalvagerBadgeText())
        end
        if deRefs.UpdateScrollWheel then
            deRefs.UpdateScrollWheel()
        end
        if deRefs.UpdateBindButtonText then
            deRefs.UpdateBindButtonText()
        end
    end)
    deFrame:SetScript("OnUpdate", function(self, elapsed)
        self._badgeTick = (self._badgeTick or 0) + elapsed
        if self._badgeTick >= 1.0 then
            self._badgeTick = 0
            if deRefs.salvagerBadge and NS.FormatSalvagerBadgeText then
                deRefs.salvagerBadge:SetText(NS.FormatSalvagerBadgeText())
            end
        end
    end)
    deFrame:SetScript("OnHide", function()
        if deRefs.UpdateScrollWheel then
            deRefs.UpdateScrollWheel()
        end
        if deRefs.UpdateBindButtonText then
            deRefs.UpdateBindButtonText()
        end
    end)
    deFrame:SetScript("OnUpdate", function(self, elapsed)
        self._badgeTick = (self._badgeTick or 0) + elapsed
        if self._badgeTick >= 1.0 then
            self._badgeTick = 0
            if deRefs.salvagerBadge and NS.FormatSalvagerBadgeText then
                deRefs.salvagerBadge:SetText(NS.FormatSalvagerBadgeText())
            end
        end
    end)

    deFrame:Hide()
    SetDEActiveTab("queue")
    if type(NS.MakeWindowResizable) == "function" then
        NS.MakeWindowResizable(deFrame, "dequeue", 450, 240, 860, 820, function(w, h)
            if deRefs.scrollChild then
                deRefs.scrollChild:SetWidth(math.max(200, w - 54))
            end
            if deRefs.scrollFrame and type(deRefs.scrollFrame.UpdateScrollChildRect) == "function" then
                deRefs.scrollFrame:UpdateScrollChildRect()
            end
            if deRefs.SyncHistoryWidths then
                deRefs.SyncHistoryWidths(w)
            end
            local tw = math.floor((w - 36) / 3)
            if deRefs.tabQueueBtn then deRefs.tabQueueBtn:SetWidth(tw) end
            if deRefs.tabSessionBtn then deRefs.tabSessionBtn:SetWidth(tw) end
            if deRefs.tabLifetimeBtn then deRefs.tabLifetimeBtn:SetWidth(tw) end
        end)
    end
    return deFrame
end

ToggleDEQueueFrame = function(forceState)
    if IsInCombat() then
        PrintMsg("Cannot toggle Disenchant Queue while in combat.")
        return
    end
    local frame = CreateDEQueueFrame()
    if not frame then
        return
    end
    if forceState == true then
        frame:Show()
    elseif forceState == false then
        frame:Hide()
    else
        if frame:IsShown() then
            frame:Hide()
        else
            frame:Show()
        end
    end
end

-------------------------------------------------------------------------------
-- Draggable Minimap Button (LibDBIcon-1.0 if available, clean fallback otherwise)
-------------------------------------------------------------------------------
local minimapBtn
local minimapUsesLibDBIcon = false
local ldbIconRef = nil

local function PopulateMinimapTooltip(tooltip)
    if not tooltip then
        return
    end
    local items = ScanDEQueue()
    local deCount = items and #items or 0
    local deTotalNet = 0
    if items then
        for _, it in ipairs(items) do
            deTotalNet = deTotalNet + (it.netValue or 0)
        end
    end
    local mailCount = (db and db.cachedMailCount) or 0
    local sessionTotal = currentBagCount + mailCount

    tooltip:AddLine(string.format(
        "|TInterface\\AddOns\\SalvageCalc\\icon:16:16:0:0|t |cff55ccffSalvage|r|cffffd100Calc|r |cff888888v%s|r",
        ADDON_VERSION))
    if deCount > 0 then
        tooltip:AddDoubleLine("DE Queue (bags):",
            string.format("|cff40ff40%d items|r (%s)", deCount, FormatMoney(deTotalNet)), 0.85, 0.85, 0.85, 1, 1, 1)
    else
        tooltip:AddDoubleLine("DE Queue (bags):", "|cff8888880 items|r", 0.85, 0.85, 0.85, 0.7, 0.7, 0.7)
    end
    tooltip:AddDoubleLine("Session Armor:", string.format("%d bags + %d mail (%d / %d)", currentBagCount, mailCount,
        sessionTotal, SESSION_TARGET), 0.85, 0.85, 0.85, 1, 0.88, 0.4)
    tooltip:AddLine(" ")
    tooltip:AddDoubleLine("Left-click:", "Toggle DE Queue", 0.40, 0.85, 1.00, 1, 1, 1)
    tooltip:AddDoubleLine("Right-click:", "Toggle SalvageCalc", 0.40, 0.85, 1.00, 1, 1, 1)
    tooltip:AddDoubleLine("Shift-click:", "Toggle Buy Queue", 0.40, 0.85, 1.00, 1, 1, 1)
    tooltip:AddDoubleLine("Drag:", "Move around Minimap", 0.65, 0.65, 0.65, 0.8, 0.8, 0.8)
end

local function OnMinimapButtonClick(button)
    if button == "RightButton" then
        ToggleMainFrame()
    elseif type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
        if type(NS.ToggleBuyQueueFrame) == "function" then
            NS.ToggleBuyQueueFrame()
        end
    else
        ToggleDEQueueFrame()
    end
end

local function PositionMinimapButton()
    if minimapUsesLibDBIcon then
        if ldbIconRef and type(ldbIconRef.Refresh) == "function" and db and db.minimap then
            pcall(ldbIconRef.Refresh, ldbIconRef, "SalvageCalc", db.minimap)
        end
        return
    end
    if not minimapBtn or not Minimap then
        return
    end
    -- Respect minimap button collectors (OneForAll, MBB, HidingBar, etc.) if reparented
    if minimapBtn:GetParent() ~= Minimap then
        return
    end

    local angleDeg = (db and type(db.minimapAngle) == "number") and db.minimapAngle or DEFAULTS.minimapAngle
    local angleRad = math.rad(angleDeg)
    local cosA = math.cos(angleRad)
    local sinA = math.sin(angleRad)

    local radius = ((Minimap.GetWidth and Minimap:GetWidth() or 140) / 2) + 6
    local isSquare = false
    if type(GetMinimapShape) == "function" then
        local ok, shape = pcall(GetMinimapShape)
        if ok and type(shape) == "string" and shape:upper():find("SQUARE", 1, true) then
            isSquare = true
        end
    end

    local x, y
    if isSquare then
        local maxComp = math.max(math.abs(cosA), math.abs(sinA))
        if maxComp > 0 then
            x = (cosA / maxComp) * radius
            y = (sinA / maxComp) * radius
        else
            x, y = -radius, -radius
        end
    else
        x = cosA * radius
        y = sinA * radius
    end

    minimapBtn:ClearAllPoints()
    minimapBtn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

UpdateMinimapButtonBadge = function()
    if not minimapBtn or not minimapBtn.badge then
        return
    end
    local items = ScanDEQueue()
    local count = items and #items or 0
    if count > 0 then
        minimapBtn.badge:SetText(tostring(count))
        minimapBtn.badge:Show()
    else
        minimapBtn.badge:Hide()
    end
end

local function EnsureCollectorButtonVisible(btn)
    if not btn or not btn:IsShown() then
        return
    end
    local parent = btn.GetParent and btn:GetParent()
    if parent and parent ~= Minimap and parent.IsShown and parent:IsShown() then
        if (btn:GetAlpha() or 1) < 0.5 then
            btn:SetAlpha(1)
        end
    end
end

local function AttachMinimapBadge(btn)
    if not btn or btn.badge then
        return
    end
    local badge = btn:CreateFontString(nil, "OVERLAY")
    local fontPath =
        (GameFontNormalSmall and GameFontNormalSmall.GetFont and select(1, GameFontNormalSmall:GetFont())) or
            "Fonts\\FRIZQT__.TTF"
    badge:SetFont(fontPath, 10, "OUTLINE")
    badge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 3)
    badge:SetTextColor(0.30, 1.00, 0.45)
    badge:Hide()
    btn.badge = badge

    if type(btn.HookScript) == "function" then
        pcall(btn.HookScript, btn, "OnShow", function(self)
            EnsureCollectorButtonVisible(self)
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0, function()
                    EnsureCollectorButtonVisible(self)
                end)
            end
        end)
    end
end

local function CreateMinimapButton(onlyIfLibDBIcon)
    if minimapBtn then
        return minimapBtn
    end
    if not db then
        InitDB()
    end

    -- Prefer LibDataBroker-1.1 + LibDBIcon-1.0 when loaded so OneForAll / MBB / HidingBar
    -- handle SalvageCalc identically to Auctionator, TSM, LayerSwap, etc.
    if type(LibStub) == "function" or (type(LibStub) == "table" and getmetatable(LibStub)) then
        local okLDB, ldb = pcall(LibStub, "LibDataBroker-1.1", true)
        local okIcon, ldbIcon = pcall(LibStub, "LibDBIcon-1.0", true)
        if okLDB and ldb and okIcon and ldbIcon and type(ldb.NewDataObject) == "function" and type(ldbIcon.Register) ==
            "function" then
            local dataObj = (type(ldb.GetDataObjectByName) == "function") and ldb:GetDataObjectByName("SalvageCalc") or
                                nil
            if not dataObj then
                dataObj = ldb:NewDataObject("SalvageCalc", {
                    type = "launcher",
                    text = "SalvageCalc",
                    icon = "Interface\\AddOns\\SalvageCalc\\icon",
                    OnClick = function(_, button)
                        OnMinimapButtonClick(button)
                    end,
                    OnTooltipShow = function(tooltip)
                        PopulateMinimapTooltip(tooltip)
                    end
                })
            end
            if dataObj then
                db.minimap.hide = not db.showMinimapButton
                local okReg = pcall(ldbIcon.Register, ldbIcon, "SalvageCalc", dataObj, db.minimap)
                if okReg then
                    minimapUsesLibDBIcon = true
                    ldbIconRef = ldbIcon
                    if type(ldbIcon.GetMinimapButton) == "function" then
                        local okBtn, btn = pcall(ldbIcon.GetMinimapButton, ldbIcon, "SalvageCalc")
                        if okBtn and btn then
                            minimapBtn = btn
                            AttachMinimapBadge(btn)
                            UpdateMinimapButtonBadge()
                        end
                    end
                    return minimapBtn
                end
            end
        end
    end

    if onlyIfLibDBIcon then
        return nil
    end

    -- Standalone fallback (zero dependencies, no MaskTexture so minimap collectors never break)
    if not Minimap then
        return nil
    end

    local btn = CreateFrame("Button", "SalvageCalcMinimapButton", Minimap)
    btn:SetSize(32, 32)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER", btn, "CENTER", 0, 0)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\AddOns\\SalvageCalc\\icon")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.icon = icon

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)

    AttachMinimapBadge(btn)

    btn:SetScript("OnClick", function(_, button)
        OnMinimapButtonClick(button)
    end)

    btn:SetScript("OnDragStart", function(self)
        if self:GetParent() ~= Minimap then
            return
        end
        self.isDragging = true
        self:SetScript("OnUpdate", function()
            if not Minimap then
                return
            end
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale() or 1
            if mx and my and cx and cy and scale > 0 then
                cx = cx / scale
                cy = cy / scale
                local deg = math.deg(math.atan2(cy - my, cx - mx))
                if db then
                    db.minimapAngle = deg
                end
                PositionMinimapButton()
            end
        end)
    end)

    btn:SetScript("OnDragStop", function(self)
        self.isDragging = false
        self:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:ClearLines()
        PopulateMinimapTooltip(GameTooltip)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    minimapBtn = btn
    PositionMinimapButton()
    UpdateMinimapButtonBadge()
    return btn
end

UpdateMinimapButtonVisibility = function(fromToggle)
    if not db then
        InitDB()
    end
    if type(db.minimap) == "table" then
        db.minimap.hide = not db.showMinimapButton
    end
    local wasCreated = (minimapBtn ~= nil)
    if db.showMinimapButton then
        CreateMinimapButton()
        if minimapUsesLibDBIcon and ldbIconRef then
            -- Only call Show() when toggling an already-registered button;
            -- ldbIcon:Register() already handles initial visibility cleanly (like LayerSwap)
            if (wasCreated or fromToggle) and type(ldbIconRef.Show) == "function" then
                pcall(ldbIconRef.Show, ldbIconRef, "SalvageCalc")
                if minimapBtn and C_Timer and type(C_Timer.After) == "function" then
                    C_Timer.After(0, function()
                        EnsureCollectorButtonVisible(minimapBtn)
                    end)
                end
            end
            UpdateMinimapButtonBadge()
        elseif minimapBtn then
            PositionMinimapButton()
            UpdateMinimapButtonBadge()
            minimapBtn:Show()
        end
    else
        if minimapUsesLibDBIcon and ldbIconRef and type(ldbIconRef.Hide) == "function" then
            pcall(ldbIconRef.Hide, ldbIconRef, "SalvageCalc")
        elseif minimapBtn then
            minimapBtn:Hide()
        end
    end
end

-------------------------------------------------------------------------------
-- Slash Commands (/salvage, /sc, and /salvager alias)
-------------------------------------------------------------------------------
local function HandleSlashCommand(msg)
    if not db then
        InitDB()
    end
    local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()

    if cmd == "" then
        ToggleMainFrame()
    elseif cmd == "show" then
        ToggleMainFrame(true)
    elseif cmd == "hide" then
        ToggleMainFrame(false)
    elseif cmd == "refresh" then
        RefreshLivePrices()
        ScanBagsForUncommonArmor()
        ScanMailboxForUncommonArmor()
        RefreshAllUI()
        PrintMsg("Prices and session counts refreshed.")
    elseif cmd == "scan" then
        TriggerScanMaterials()
    elseif cmd == "searchall" or cmd == "scanall" then
        TriggerSearchAllBrackets()
    elseif cmd == "de" or cmd == "queue" then
        ToggleDEQueueFrame()
    elseif cmd == "buy" or cmd == "sniper" or cmd == "buyqueue" then
        if type(NS.ToggleBuyQueueFrame) == "function" then
            NS.ToggleBuyQueueFrame()
        end
    elseif cmd == "dash" or cmd == "dashboard" or cmd == "stats" or cmd == "analytics" then
        if type(NS.ToggleDashboardFrame) == "function" then
            NS.ToggleDashboardFrame()
        end
    elseif cmd == "options" or cmd == "theme" or cmd == "appearance" or cmd == "config" then
        if type(NS.ToggleOptionsFrame) == "function" then
            NS.ToggleOptionsFrame()
        end
    elseif cmd == "profit" then
        local val = tonumber(arg)
        if val and val >= 0 then
            SetTargetProfitSilver(val)
            PrintMsg(string.format("Target profit set to %ds.", math.floor(val + 0.5)))
        else
            PrintMsg("Usage: /salvage profit <silver> (e.g., /salvage profit 20)")
        end
    elseif cmd == "toggle" then
        db.salvagerActive = not db.salvagerActive
        RefreshAllUI()
        if type(NS.OnSalvagerActiveChanged) == "function" then
            NS.OnSalvagerActiveChanged()
        end
        PrintMsg("Arcane Salvager bonus is now " ..
                     (db.salvagerActive and "|cff40ff40ON (+0.5 Dust/Ess)|r" or "|cffff6666OFF (+0)|r") .. ".")
    elseif cmd == "tooltips" then
        local mode = (arg or ""):lower()
        if mode == "on" or mode == "enable" then
            db.enableTooltips = true
        elseif mode == "off" or mode == "disable" then
            db.enableTooltips = false
        else
            db.enableTooltips = not (db.enableTooltips ~= false)
        end
        HideTooltipBox()
        UpdateControlsUI()
        PrintMsg("Item tooltip integration is now " ..
                     (db.enableTooltips and "|cff40ff40ENABLED|r." or "|cffff6666DISABLED|r."))
    elseif cmd == "tooltip" or cmd == "tooltipbox" then
        local mode = (arg or ""):lower()
        if mode == "box" or mode == "separate" or mode == "on" then
            db.separateTooltipBox = true
        elseif mode == "inline" or mode == "off" then
            db.separateTooltipBox = false
        else
            db.separateTooltipBox = not db.separateTooltipBox
        end
        HideTooltipBox()
        UpdateControlsUI()
        PrintMsg("Tooltip mode is now " ..
                     (db.separateTooltipBox and "|cff40ff40Separate Box|r (docked below tooltip)." or
                         "|cffffd100Inline|r (inside GameTooltip)."))
    elseif cmd == "weapons" or cmd == "weapon" then
        db.buyIncludeWeapons = not db.buyIncludeWeapons
        ScanBagsForUncommonArmor()
        ScanMailboxForUncommonArmor()
        RefreshAllUI()
        if type(NS.OnIncludeWeaponsChanged) == "function" then
            NS.OnIncludeWeaponsChanged()
        end
        PrintMsg("Include Weapons is now " .. (db.buyIncludeWeapons and "|cff40ff40ON|r." or "|cffff6666OFF|r."))
    elseif cmd == "minimap" then
        db.showMinimapButton = not db.showMinimapButton
        UpdateMinimapButtonVisibility(true)
        UpdateControlsUI()
        PrintMsg("Minimap button is now " .. (db.showMinimapButton and "|cff40ff40SHOWN|r." or "|cffff6666HIDDEN|r."))
    elseif cmd == "scale" then
        local cleaned = (arg or ""):gsub("%%", ""):gsub(",", "."):gsub("%s+", "")
        if cleaned == "reset" then
            local applied = SetWindowScale(1.0)
            PrintMsg(string.format("Window UI scale reset to %d%%.", math.floor(applied * 100 + 0.5)))
        else
            local val = tonumber(cleaned)
            if val and val > 0 then
                local applied = SetWindowScale(val)
                PrintMsg(string.format("Window UI scale set to %d%%.", math.floor(applied * 100 + 0.5)))
            else
                PrintMsg(string.format("Usage: /salvage scale <0.75-2.0 or 75-200> (current: %d%%)",
                    math.floor((db.uiScale or 1.0) * 100 + 0.5)))
            end
        end
    elseif cmd == "opacity" or cmd == "alpha" then
        local cleaned = (arg or ""):gsub("%%", ""):gsub(",", "."):gsub("%s+", "")
        if cleaned == "reset" then
            local applied = SetWindowOpacity(DEFAULTS.windowOpacity)
            PrintMsg(string.format("Window opacity reset to %d%%.", math.floor(applied * 100 + 0.5)))
        else
            local val = tonumber(cleaned)
            if val and val > 0 then
                local applied = SetWindowOpacity(val)
                PrintMsg(string.format("Window opacity set to %d%%.", math.floor(applied * 100 + 0.5)))
            else
                PrintMsg(string.format("Usage: /salvage opacity <30-100> (current: %d%%)",
                    math.floor(GetWindowOpacity() * 100 + 0.5)))
            end
        end
    elseif cmd == "news" or cmd == "changelog" or cmd == "whatsnew" then
        if type(NS.ToggleChangelogFrame) == "function" then
            NS.ToggleChangelogFrame(true)
        end
    elseif cmd == "blacklist" or cmd == "bl" then
        if type(NS.ToggleBlacklistFrame) == "function" then
            NS.ToggleBlacklistFrame()
        end
    elseif cmd == "radar" then
        if type(NS.ToggleRadarFrame) == "function" then
            NS.ToggleRadarFrame()
        end
    elseif cmd == "shuffle" or cmd == "craft" then
        db.enableCraftShuffle = (db.enableCraftShuffle == false) and true or false
        if type(NS.UpdateCraftShuffleOverlay) == "function" then
            NS.UpdateCraftShuffleOverlay()
        end
        PrintMsg("Craft Shuffle TradeSkill overlay: " ..
            (db.enableCraftShuffle and "|cff40ff40ON|r" or "|cffff6666OFF|r"))
    elseif cmd == "learned" or cmd == "empirical" then
        db.useLearnedEV = not (db.useLearnedEV == true)
        RefreshAllUI()
        if type(NS.OnTargetProfitChanged) == "function" then
            NS.OnTargetProfitChanged()
        end
        if type(NS.RefreshOptionsUI) == "function" then
            NS.RefreshOptionsUI()
        end
        if db.useLearnedEV then
            PrintMsg(string.format("Learned EV Mode: |cff55ccffON|r (uses your personal DE yields for brackets with >= %d DEs).", db.learnedEVMinSamples or 25))
        else
            PrintMsg("Learned EV Mode: |cffffd100OFF|r (using standard community EV tables).")
        end
    elseif cmd == "safe" or cmd == "conservative" then
        db.conservativeMode = not (db.conservativeMode == true)
        RefreshAllUI()
        if type(NS.OnTargetProfitChanged) == "function" then
            NS.OnTargetProfitChanged()
        end
        if type(NS.RefreshOptionsUI) == "function" then
            NS.RefreshOptionsUI()
        end
        if db.conservativeMode then
            PrintMsg("Safe Mode: |cff40ff40ON|r (lowest main drop only for a safe floor).")
        else
            PrintMsg("Safe Mode: |cffffd100OFF|r (using standard EV across Dust, Essence, and Shards).")
        end
    elseif cmd == "resetpos" then
        db.position = nil
        db.dePosition = nil
        db.minimapAngle = DEFAULTS.minimapAngle
        if type(db.minimap) == "table" then
            db.minimap.minimapPos = DEFAULTS.minimapAngle
        end
        if mainFrame then
            mainFrame:ClearAllPoints()
            mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
        end
        if deFrame and not IsInCombat() then
            deFrame:ClearAllPoints()
            deFrame:SetPoint("CENTER", UIParent, "CENTER", 220, 40)
        end
        if minimapBtn then
            PositionMinimapButton()
        end
        if type(NS.OnResetPositions) == "function" then
            NS.OnResetPositions()
        end
        PrintMsg("Window and minimap button positions reset.")
    else
        PrintMsg(
            "Commands: /salvage (or /sc) — toggle window | buy | de | dash | radar | shuffle | blacklist | news | options | learned | safe | minimap | tooltips | tooltip | scan | searchall | refresh | profit <silver> | scale <75-200%> | opacity <30-100%> | toggle | resetpos")
    end
end

SLASH_SALVAGECALC1 = "/salvage"
SLASH_SALVAGECALC2 = "/sc"
SLASH_SALVAGECALC3 = "/salvager"
SlashCmdList["SALVAGECALC"] = HandleSlashCommand

-------------------------------------------------------------------------------
-- Event Handling & Initialization
-------------------------------------------------------------------------------
local function RegisterAuctionatorCallback()
    if auctionatorRegistered then
        return
    end
    if HasAuctionatorAPI() and type(Auctionator.API.v1.RegisterForDBUpdate) == "function" then
        local ok = pcall(Auctionator.API.v1.RegisterForDBUpdate, ADDON_NAME, function()
            RefreshLivePrices()
            if not InCombatLockdown or not InCombatLockdown() then
            CreateDEQueueFrame()
        end
        if type(NS.ApplyAppearance) == "function" then
            NS.ApplyAppearance()
        end
        if mainFrame and mainFrame:IsShown() then
                UpdateBracketTableUI()
                UpdateMaterialDrawerUI()
            end
        end)
        if ok then
            auctionatorRegistered = true
        end
    end
end

local ahToggleBtn

local function FindAuctionHouseFrame()
    if AuctionHouseFrame and AuctionHouseFrame.IsShown and AuctionHouseFrame:IsShown() then
        return AuctionHouseFrame
    end
    if AuctionFrame and AuctionFrame.IsShown and AuctionFrame:IsShown() then
        return AuctionFrame
    end
    return AuctionHouseFrame or AuctionFrame
end

local function PositionAuctionHouseButton(btn, ahFrame)
    local ahName = ahFrame.GetName and ahFrame:GetName()
    local ahClose = ahFrame.CloseButton or (ahFrame.TitleContainer and ahFrame.TitleContainer.CloseButton) or
                        (ahName and _G[ahName .. "CloseButton"]) or AuctionHouseFrameCloseButton or
                        AuctionFrameCloseButton

    local baseLevel = (ahFrame.GetFrameLevel and ahFrame:GetFrameLevel()) or 1
    local closeLevel = (ahClose and ahClose.GetFrameLevel and ahClose:GetFrameLevel()) or 0
    -- Match CloseButton strata and sit cleanly above NineSlice (~500) and tab overlays
    local targetStrata = (ahClose and ahClose.GetFrameStrata and ahClose:GetFrameStrata()) or
                             (ahFrame.GetFrameStrata and ahFrame:GetFrameStrata()) or "HIGH"
    local targetLevel = math.max(baseLevel + 520, closeLevel + 5)

    btn:ClearAllPoints()
    if btn.SetFrameStrata then
        btn:SetFrameStrata(targetStrata)
    end
    btn:SetFrameLevel(targetLevel)
    if ahClose and type(ahClose.GetPoint) == "function" then
        btn:SetPoint("RIGHT", ahClose, "LEFT", -8, 0)
    else
        btn:SetPoint("TOPRIGHT", ahFrame, "TOPRIGHT", -36, -6)
    end
    btn:Show()
end

local function EnsureAuctionHouseButton()
    local ahFrame = FindAuctionHouseFrame()
    if not ahFrame then
        return
    end

    if ahToggleBtn then
        if ahToggleBtn:GetParent() ~= ahFrame then
            ahToggleBtn:SetParent(ahFrame)
        end
        PositionAuctionHouseButton(ahToggleBtn, ahFrame)
        return
    end

    local btn = CreateFrame("Button", "SalvageCalcAHButton", ahFrame, "UIPanelButtonTemplate")
    btn:SetSize(96, 22)
    btn:SetText("SalvageCalc")

    btn:SetScript("OnClick", function()
        local wasOpen = mainFrame and mainFrame:IsShown()
        if wasOpen and not (type(IsShiftKeyDown) == "function" and IsShiftKeyDown()) then
            ToggleMainFrame(false)
        else
            ToggleMainFrame(true)
            if IsAuctionHouseOpen() and HasAuctionatorAPI() then
                TriggerScanMaterials()
            end
        end
    end)

    btn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText("SalvageCalc", 1, 0.82, 0)
        GameTooltip:AddLine("Click: Open SalvageCalc & auto-scan materials (click again to close).", 1, 1, 1, true)
        GameTooltip:AddLine("Shift-click: Force Scan Mats while keeping SalvageCalc open.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    ahToggleBtn = btn
    PositionAuctionHouseButton(btn, ahFrame)
end

local eventFrame = CreateFrame("Frame")
SafeRegisterEvent(eventFrame, "ADDON_LOADED")
SafeRegisterEvent(eventFrame, "PLAYER_LOGIN")
SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_SHOW")
SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_CLOSED")
SafeRegisterEvent(eventFrame, "BAG_UPDATE")
SafeRegisterEvent(eventFrame, "BAG_UPDATE_DELAYED")
SafeRegisterEvent(eventFrame, "MAIL_SHOW")
SafeRegisterEvent(eventFrame, "MAIL_CLOSED")
SafeRegisterEvent(eventFrame, "MAIL_INBOX_UPDATE")
SafeRegisterEvent(eventFrame, "OWNED_AUCTIONS_UPDATED")
SafeRegisterEvent(eventFrame, "GET_ITEM_INFO_RECEIVED")
SafeRegisterEvent(eventFrame, "PLAYER_REGEN_ENABLED")
SafeRegisterEvent(eventFrame, "PLAYER_REGEN_DISABLED")
SafeRegisterEvent(eventFrame, "UNIT_SPELLCAST_SENT")
SafeRegisterEvent(eventFrame, "UNIT_SPELLCAST_START")
SafeRegisterEvent(eventFrame, "UNIT_SPELLCAST_SUCCEEDED")
SafeRegisterEvent(eventFrame, "CHAT_MSG_LOOT")
SafeRegisterEvent(eventFrame, "LOOT_READY")
SafeRegisterEvent(eventFrame, "LOOT_OPENED")
SafeRegisterEvent(eventFrame, "LOOT_SLOT_CLEARED")
SafeRegisterEvent(eventFrame, "LOOT_CLOSED")
SafeRegisterEvent(eventFrame, "UI_ERROR_MESSAGE")
SafeRegisterEvent(eventFrame, "UNIT_AURA")
SafeRegisterEvent(eventFrame, "ITEM_SEARCH_RESULTS_UPDATED")

local itemInfoTimerPending = false

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local arg1, arg2, arg3, arg4 = ...
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            InitDB()
            AttachTooltipHooks()
            RegisterAuctionatorCallback()
        elseif arg1 == "Auctionator" then
            RegisterAuctionatorCallback()
            RefreshLivePrices()
            if not InCombatLockdown or not InCombatLockdown() then
            CreateDEQueueFrame()
        end
        if type(NS.ApplyAppearance) == "function" then
            NS.ApplyAppearance()
        end
        if mainFrame and mainFrame:IsShown() then
                RefreshAllUI()
            end
        elseif arg1 == "TradeSkillMaster" then
            RefreshLivePrices()
            if mainFrame and mainFrame:IsShown() then
                RefreshAllUI()
            end
        elseif arg1 == "Blizzard_AuctionHouseUI" or arg1 == "Blizzard_AuctionUI" then
            EnsureAuctionHouseButton()
        end
    elseif event == "PLAYER_LOGIN" then
        InitDB()
        RegisterAuctionatorCallback()
        for _, mat in ipairs(MATERIALS) do
            SafeRequestLoadItemDataByID(mat.id)
        end
        for _, mat in ipairs(EXTRA_TOOLTIP_MATERIALS) do
            SafeRequestLoadItemDataByID(mat.id)
        end
        RefreshLivePrices()
        ScanBagsForUncommonArmor()
        -- Register after initial PLAYER_LOGIN / frame-0 skin passes (e.g. EllesmereUI)
        -- and before 1s minimap button collectors (e.g. OneForAll) scan
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.25, function()
                UpdateMinimapButtonVisibility()
            end)
        else
            UpdateMinimapButtonVisibility()
        end
        if not InCombatLockdown or not InCombatLockdown() then
            CreateDEQueueFrame()
        end
        if type(NS.ApplyAppearance) == "function" then
            NS.ApplyAppearance()
        end
        if mainFrame and mainFrame:IsShown() then
            RefreshAllUI()
        end
    elseif event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then
        if event == "AUCTION_HOUSE_SHOW" then
            EnsureAuctionHouseButton()
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0, EnsureAuctionHouseButton)
            end
            if C_AuctionHouse and type(C_AuctionHouse.QueryOwnedAuctions) == "function" then
                pcall(C_AuctionHouse.QueryOwnedAuctions, {})
            end
        else
            auctFilter.Disarm()
        end
        RegisterAuctionatorCallback()
    elseif event == "OWNED_AUCTIONS_UPDATED" then
        if NS.Analytics and NS.Analytics.ScanOwnedAuctions then
            NS.Analytics.ScanOwnedAuctions()
        end
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        if auctFilter.active then
            auctFilter.ScheduleRescrub()
        end
        RefreshLivePrices()
        if not InCombatLockdown or not InCombatLockdown() then
            CreateDEQueueFrame()
        end
        if type(NS.ApplyAppearance) == "function" then
            NS.ApplyAppearance()
        end
        if mainFrame and mainFrame:IsShown() then
            UpdateControlsUI()
            UpdateBracketTableUI()
            UpdateMaterialDrawerUI()
        end
    elseif event == "BAG_UPDATE" then
        if deTrack.active and not deTrack.bagTickPending then
            if C_Timer and type(C_Timer.After) == "function" then
                deTrack.bagTickPending = true
                local castID = deTrack.active.id
                C_Timer.After(0.08, function()
                    deTrack.bagTickPending = false
                    if deTrack.active and deTrack.active.id == castID then
                        deTrack.Reconcile()
                    end
                end)
            else
                deTrack.Reconcile()
            end
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        if deTrack.active then
            deTrack.Reconcile()
        end
        ScanBagsForUncommonArmor()
        UpdateMinimapButtonBadge()
        if not InCombatLockdown or not InCombatLockdown() then
            CreateDEQueueFrame()
        end
        if type(NS.ApplyAppearance) == "function" then
            NS.ApplyAppearance()
        end
        if mainFrame and mainFrame:IsShown() then
            UpdateSessionCounterUI()
        end
        if type(NS.OnSessionCountUpdated) == "function" then
            NS.OnSessionCountUpdated()
        end
        RefreshActiveDETab()
    elseif event == "CHAT_MSG_LOOT" then
        if deTrack.active and not isMailboxOpen then
            local guid = select(12, ...)
            local itemID, qty = deTrack.ParseChatLoot(arg1, arg2, guid)
            if itemID and qty and qty > 0 then
                deTrack.active.chatMats[itemID] = (deTrack.active.chatMats[itemID] or 0) + qty
                deTrack.Reconcile()
            end
        end
    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
        if deTrack.active then
            deTrack.active.lootWindowOpen = true
            if type(GetNumLootItems) == "function" and type(GetLootSlotLink) == "function" then
                local numLoot = GetNumLootItems() or 0
                for slot = 1, numLoot do
                    if not deTrack.active.lootSlots[slot] then
                        local link = GetLootSlotLink(slot)
                        local itemID = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
                        if itemID and deTrack.IsEnchantingMat(itemID, true) then
                            local qty = 1
                            if type(GetLootSlotInfo) == "function" then
                                local _, _, slotQty = GetLootSlotInfo(slot)
                                if type(slotQty) == "number" and slotQty > 0 then
                                    qty = slotQty
                                end
                            end
                            deTrack.active.lootSlots[slot] = {
                                id = itemID,
                                qty = qty,
                                cleared = false
                            }
                        end
                    end
                end
            end
        end
    elseif event == "LOOT_SLOT_CLEARED" then
        if deTrack.active and arg1 then
            local slotEntry = deTrack.active.lootSlots[arg1]
            if slotEntry and not slotEntry.cleared then
                slotEntry.cleared = true
                deTrack.active.slotMats[slotEntry.id] = (deTrack.active.slotMats[slotEntry.id] or 0) + slotEntry.qty
                deTrack.Reconcile()
            end
        end
    elseif event == "LOOT_CLOSED" then
        if deTrack.active then
            deTrack.active.lootWindowOpen = false
            deTrack.Reconcile()
            deTrack.ScheduleCheck(deTrack.active.id, 0.85, true)
        end
    elseif event == "UNIT_AURA" then
        if arg1 == "player" and db and db.deRequireSalvagerBuff and not IsInCombat() then
            local hasBuff = HasArcaneSalvagerBuff()
            if deLastHadSalvagerBuff == true and not hasBuff and deFrame and deFrame:IsShown() then
                if type(PlaySound) == "function" and type(SOUNDKIT) == "table" then
                    pcall(PlaySound, SOUNDKIT.RAID_WARNING or SOUNDKIT.IG_QUEST_FAILED, "Master")
                end
                PrintMsg("|cffff4444Arcane Salvager buff lost! Disenchant Next is locked.|r")
            end
            if deLastHadSalvagerBuff ~= hasBuff then
                deLastHadSalvagerBuff = hasBuff
                if deFrame and deFrame:IsShown() and deActiveTab == "queue" then
                    RefreshDEQueueUI()
                elseif deRefs.actionBtn then
                    UpdateDEActionButton()
                end
            end
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if deRefs and deRefs.wheelOwner and ClearOverrideBindings then
            ClearOverrideBindings(deRefs.wheelOwner)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if dePendingCombatRefresh then
            dePendingCombatRefresh = false
            if deFrame and deFrame:IsShown() then
                RefreshActiveDETab()
            elseif deRefs.actionBtn then
                UpdateDEActionButton()
            end
        end
    elseif event == "UNIT_SPELLCAST_SENT" then
        if arg1 == "player" and (arg4 == DISENCHANT_SPELL_ID or arg3 == DISENCHANT_SPELL_ID) then
            deTrack.lastSentName = arg2
            deTrack.lastSentTime = (type(GetTime) == "function") and GetTime() or 0
            deTrack.StagePreCast(arg2)
        end
    elseif event == "UI_ERROR_MESSAGE" then
        local errMsg = (type(arg2) == "string" and arg2) or (type(arg1) == "string" and arg1) or nil
        if errMsg and deTrack.lastSentName and deTrack.lastSentTime then
            local now = (type(GetTime) == "function") and GetTime() or 0
            if (now - deTrack.lastSentTime) <= 2.5 then
                local isCantDE = (SPELL_FAILED_CANT_BE_DISENCHANTED and errMsg == SPELL_FAILED_CANT_BE_DISENCHANTED) or
                                     (ERR_CANT_BE_DISENCHANTED and errMsg == ERR_CANT_BE_DISENCHANTED) or
                                     errMsg:lower():find("cannot be disenchanted", 1, true) ~= nil
                if isCantDE then
                    local targetName = deTrack.lastSentName
                    deTrack.lastSentName = nil
                    local learnedID = nil
                    if deTrack.stagedGear then
                        for _, s in pairs(deTrack.stagedGear) do
                            if s.name == targetName and s.itemID then
                                learnedID = s.itemID
                                break
                            end
                        end
                    end
                    if learnedID and db then
                        db.deNonDisenchantable[learnedID] = true
                        nonDETooltipState.cache[learnedID] = true
                        ScanBagsForUncommonArmor()
                        RefreshAllUI()
                        RefreshActiveDETab()
                        if type(NS.OnIncludeWeaponsChanged) == "function" then
                            NS.OnIncludeWeaponsChanged()
                        end
                        PrintMsg(string.format("Learned that %s cannot be disenchanted — hidden from queues.",
                            targetName))
                    end
                end
            end
        end
    elseif event == "UNIT_SPELLCAST_START" then
        if arg1 == "player" and (arg3 == DISENCHANT_SPELL_ID or arg2 == DISENCHANT_SPELL_ID) then
            if not deTrack.stagedMats then
                deTrack.StagePreCast(nil)
            end
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if arg1 == "player" and (arg3 == DISENCHANT_SPELL_ID or arg2 == DISENCHANT_SPELL_ID) then
            if not db then
                InitDB()
            end
            if deTrack.active then
                deTrack.Reconcile()
                deTrack.FinalizeActive()
            end

            local preMats = deTrack.stagedMats
            if not preMats then
                preMats = SnapshotEnchantingMatCounts()
                local nowT = (type(GetTime) == "function") and GetTime() or 0
                if (nowT - (deTrack.lastRecordTime or 0)) <= 2.5 then
                    for id, minCnt in pairs(deTrack.minExpectedBagCount) do
                        preMats[id] = math.max(preMats[id] or 0, minCnt)
                    end
                else
                    deTrack.minExpectedBagCount = {}
                end
            end
            local preGear = deTrack.stagedGear or SnapshotBagGearSlots()
            local targetHint = deTrack.stagedTargetName
            local targetItem = deTrack.stagedTargetItem
            deTrack.stagedMats = nil
            deTrack.stagedGear = nil
            deTrack.stagedTargetName = nil
            deTrack.stagedTargetItem = nil

            deSessionCount = deSessionCount + 1
            db.deHistory.totalCount = (db.deHistory.totalCount or 0) + 1

            local nowTs = (type(time) == "function") and time() or 0
            local fallbackTop = GetNextCheckedDEItem() or deQueueItems[1]
            if not fallbackTop and targetHint and preGear then
                for _, slotInfo in pairs(preGear) do
                    if slotInfo.name == targetHint and not MATERIAL_BY_ID[slotInfo.itemID] then
                        fallbackTop = slotInfo
                        break
                    end
                end
            end

            local function MakeLogEntry()
                return {
                    ts = nowTs,
                    itemID = fallbackTop and fallbackTop.itemID or nil,
                    link = fallbackTop and fallbackTop.link or nil,
                    name = fallbackTop and fallbackTop.name or "Disenchanted Item",
                    icon = fallbackTop and fallbackTop.icon or FALLBACK_ICON,
                    ilvl = fallbackTop and fallbackTop.ilvl or 0,
                    mats = {},
                    netValue = 0
                }
            end

            local sessionEntry = MakeLogEntry()
            tinsert(deSessionLog, 1, sessionEntry)
            if #deSessionLog > MAX_DE_LOG_ENTRIES then
                table.remove(deSessionLog)
            end

            local lifetimeEntry = MakeLogEntry()
            tinsert(db.deHistory.log, 1, lifetimeEntry)
            if #db.deHistory.log > MAX_DE_LOG_ENTRIES then
                table.remove(db.deHistory.log)
            end

            local now = (type(GetTime) == "function") and GetTime() or 0
            deTrack.seq = deTrack.seq + 1
            local castID = deTrack.seq
            deTrack.active = {
                id = castID,
                startTime = now,
                lastLootTime = 0,
                lootWindowOpen = false,
                bracketLabel = nil,
                targetHint = targetHint,
                targetItem = targetItem,
                pendingLoot = {},
                preMatSnapshot = preMats,
                preGearSnapshot = preGear,
                gearResolved = false,
                chatMats = {},
                slotMats = {},
                lootSlots = {},
                recordedMats = {},
                sessionEntry = sessionEntry,
                lifetimeEntry = lifetimeEntry
            }

            deTrack.ScheduleCheck(castID, 0.15, false)
            deTrack.ScheduleCheck(castID, 0.45, false)
            deTrack.ScheduleCheck(castID, 1.10, true)
            deTrack.ScheduleCheck(castID, 2.50, true)

            RefreshActiveDETab()
        end
    elseif event == "MAIL_SHOW" then
        isMailboxOpen = true
        ScanMailboxForUncommonArmor()
        if not InCombatLockdown or not InCombatLockdown() then
            CreateDEQueueFrame()
        end
        if type(NS.ApplyAppearance) == "function" then
            NS.ApplyAppearance()
        end
        if mainFrame and mainFrame:IsShown() then
            UpdateSessionCounterUI()
        end
    elseif event == "MAIL_CLOSED" then
        isMailboxOpen = false
    elseif event == "MAIL_INBOX_UPDATE" then
        ScanMailboxForUncommonArmor()
        if NS.Analytics and NS.Analytics.ScanMailboxSales then
            NS.Analytics.ScanMailboxSales()
        end
        if not InCombatLockdown or not InCombatLockdown() then
            CreateDEQueueFrame()
        end
        if type(NS.ApplyAppearance) == "function" then
            NS.ApplyAppearance()
        end
        if mainFrame and mainFrame:IsShown() then
            UpdateSessionCounterUI()
        end
        if type(NS.OnSessionCountUpdated) == "function" then
            NS.OnSessionCountUpdated()
        end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        local isKnownMat = arg1 and MATERIAL_BY_ID[arg1] ~= nil
        if (isKnownMat or pendingItemRefresh) and not itemInfoTimerPending then
            itemInfoTimerPending = true
            local function DoDeferredRefresh()
                itemInfoTimerPending = false
                if pendingItemRefresh then
                    pendingItemRefresh = false
                    ScanBagsForUncommonArmor()
                    if UpdateMinimapButtonBadge then
                        UpdateMinimapButtonBadge()
                    end
                    if isMailboxOpen then
                        ScanMailboxForUncommonArmor()
                    end
                end
                if not InCombatLockdown or not InCombatLockdown() then
            CreateDEQueueFrame()
        end
        if type(NS.ApplyAppearance) == "function" then
            NS.ApplyAppearance()
        end
        if mainFrame and mainFrame:IsShown() then
                    UpdateSessionCounterUI()
                    UpdateMaterialDrawerUI()
                end
            end
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.25, DoDeferredRefresh)
            else
                DoDeferredRefresh()
            end
        end
    end
end)

-------------------------------------------------------------------------------
-- Export Shared Namespace for SalvageCalc_BuyQueue.lua
-------------------------------------------------------------------------------
NS.ADDON_NAME = ADDON_NAME
NS.ADDON_VERSION = ADDON_VERSION
NS.BACKDROP_TEMPLATE = BACKDROP_TEMPLATE
NS.FALLBACK_ICON = FALLBACK_ICON
NS.SESSION_TARGET = SESSION_TARGET
NS.BRACKETS = BRACKETS
NS.LESSER_TO_GREATER = LESSER_TO_GREATER
NS.TriggerBracketSearch = TriggerBracketSearch
NS.GetDB = function()
    if not db then
        InitDB()
    end
    return db
end
NS.RecordBoughtItem = RecordBoughtItem
NS.PrintMsg = PrintMsg
NS.AttachTooltip = function(widget, title, lines, anchor)
    if not widget or type(widget.SetScript) ~= "function" then return end
    widget:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, anchor or "ANCHOR_TOP")
        GameTooltip:SetText(title, 1, 0.82, 0)
        if type(lines) == "table" then
            for i, line in ipairs(lines) do
                if type(line) == "string" and line ~= "" then
                    local r, g, b = 1, 1, 1
                    if i > 1 then r, g, b = 0.80, 0.88, 1.0 end
                    GameTooltip:AddLine(line, r, g, b, true)
                end
            end
        elseif type(lines) == "string" and lines ~= "" then
            GameTooltip:AddLine(lines, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
end
NS.FormatMoney = FormatMoney
NS.ApplyBackdrop = ApplyBackdrop
NS.SafeSetColorTexture = SafeSetColorTexture
NS.SafeRegisterEvent = SafeRegisterEvent
NS.SafeGetItemInfo = SafeGetItemInfo
NS.SafeGetItemInfoInstant = SafeGetItemInfoInstant
NS.SafeGetDetailedItemLevel = SafeGetDetailedItemLevel
NS.SafeGetItemIcon = SafeGetItemIcon
NS.GetCarriedBagIndices = GetCarriedBagIndices
NS.SafeGetContainerNumSlots = SafeGetContainerNumSlots
NS.SafeGetContainerItem = SafeGetContainerItem
NS.SafeRequestLoadItemDataByID = SafeRequestLoadItemDataByID
NS.IsItemNonDisenchantable = IsItemNonDisenchantable
NS.IsAuctionHouseOpen = IsAuctionHouseOpen
NS.IsInCombat = IsInCombat
NS.GetBracketForItemLevel = GetBracketForItemLevel
NS.CalculateBracketValues = CalculateBracketValues
NS.GetDisenchantValuation = function(quality, ilvl, isWeapon)
    return BuildDisenchantTooltipModel(quality, ilvl, isWeapon)
end
NS.GetTargetProfitCopper = GetTargetProfitCopper
NS.SetTargetProfitSilver = SetTargetProfitSilver
NS.GetSessionCounts = function()
    local mail = (db and db.cachedMailCount) or 0
    return currentBagCount, mail, currentBagCount + mail
end
NS.HasAuctionatorAPI = HasAuctionatorAPI
NS.HasTSMAPI = HasTSMAPI
NS.RefreshLivePrices = RefreshLivePrices
NS.RefreshMainUI = RefreshAllUI
NS.RefreshDEQueueUI = RefreshDEQueueUI
NS.NotifyBlacklistChanged = function()
    if type(RefreshDEQueueUI) == "function" then
        RefreshDEQueueUI()
    end
    if type(NS.RefreshBlacklistUI) == "function" then
        NS.RefreshBlacklistUI()
    end
    if type(NS.OnBlacklistChanged) == "function" then
        NS.OnBlacklistChanged()
    end
end
NS.ToggleMainFrame = ToggleMainFrame
NS.CreateMainButton = function(parent, anchorFrame, xOffset)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(46, 22)
    btn:SetPoint("RIGHT", anchorFrame, "LEFT", xOffset or -4, 0)
    btn:SetText("Main")
    btn:SetScript("OnClick", function()
        if type(NS.ToggleMainFrame) == "function" then
            NS.ToggleMainFrame(true)
        end
    end)
    btn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Open Main Window (/sc)", 1, 0.82, 0)
        GameTooltip:AddLine("Opens or brings the main SalvageCalc calculator to the front.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    return btn
end
NS.SetUIScale = SetWindowScale
NS.SetWindowOpacity = SetWindowOpacity
NS.MakeWindowResizable = function(frame, dbKey, minW, minH, maxW, maxH, onResizeCallback)
    if not frame or type(frame.SetResizable) ~= "function" then
        return
    end
    if not db then InitDB() end
    frame:SetResizable(true)
    if type(frame.SetResizeBounds) == "function" then
        frame:SetResizeBounds(minW, minH, maxW, maxH)
    else
        if type(frame.SetMinResize) == "function" then frame:SetMinResize(minW, minH) end
        if type(frame.SetMaxResize) == "function" then frame:SetMaxResize(maxW, maxH) end
    end

    if dbKey and db and type(db.windowSizes) == "table" and type(db.windowSizes[dbKey]) == "table" then
        local sz = db.windowSizes[dbKey]
        if type(sz.w) == "number" and type(sz.h) == "number" then
            local cw = math.max(minW, math.min(maxW, sz.w))
            local ch = math.max(minH, math.min(maxH, sz.h))
            frame:SetSize(cw, ch)
        end
    end

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -3, 3)
    grip:EnableMouse(true)
    grip:SetFrameLevel((frame:GetFrameLevel() or 1) + 50)
    if frame.GetFrameStrata and frame:GetFrameStrata() then
        grip:SetFrameStrata(frame:GetFrameStrata())
    end
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Pushed")
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            if InCombatLockdown and InCombatLockdown() and frame == deFrame then
                return
            end
            if type(frame.StartSizing) == "function" then
                frame:StartSizing("BOTTOMRIGHT")
            end
        end
    end)
    grip:SetScript("OnMouseUp", function()
        if type(frame.StopMovingOrSizing) == "function" then
            frame:StopMovingOrSizing()
        end
        local w, h = frame:GetWidth(), frame:GetHeight()
        if dbKey and db then
            if type(db.windowSizes) ~= "table" then db.windowSizes = {} end
            db.windowSizes[dbKey] = { w = math.floor(w + 0.5), h = math.floor(h + 0.5) }
        end
        if type(onResizeCallback) == "function" then
            onResizeCallback(w, h)
        end
    end)

    frame:HookScript("OnSizeChanged", function(self, w, h)
        if type(onResizeCallback) == "function" then
            onResizeCallback(w, h)
        end
    end)

    if type(onResizeCallback) == "function" then
        onResizeCallback(frame:GetWidth(), frame:GetHeight())
    end
end
NS.ApplyAppearance = function()
    if not db then InitDB() end
    local ap = db.appearance or {}
    local bgR, bgG, bgB = ap.bgR or 0.06, ap.bgG or 0.07, ap.bgB or 0.10
    local brR, brG, brB = ap.borderR or 0.30, ap.borderG or 0.36, ap.borderB or 0.48
    local targetOp = GetWindowOpacity()
    local isFlat = (ap.borderStyle == "flat")
    local bdInfo = {
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = isFlat and "Interface\\Buttons\\WHITE8x8" or "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = not isFlat,
        tileSize = 16,
        edgeSize = isFlat and 1 or 14,
        insets = isFlat and { left = 1, right = 1, top = 1, bottom = 1 } or { left = 3, right = 3, top = 3, bottom = 3 }
    }
    for _, f in ipairs(backdropFrames) do
        if f and type(f.SetBackdrop) == "function" then
            f:SetBackdrop(bdInfo)
        end
        if f and type(f.SetBackdropColor) == "function" then
            f:SetBackdropColor(bgR, bgG, bgB, ComputeScaledBackdropAlpha(f._scBgAlpha, targetOp))
        end
        if f and type(f.SetBackdropBorderColor) == "function" then
            f:SetBackdropBorderColor(brR, brG, brB, 0.95)
        end
    end
    if tooltipBox then
        if type(tooltipBox.SetBackdrop) == "function" then
            tooltipBox:SetBackdrop(bdInfo)
        end
        if type(tooltipBox.SetBackdropColor) == "function" then
            tooltipBox:SetBackdropColor(bgR, bgG, bgB, ComputeScaledBackdropAlpha(0.94, targetOp))
        end
        if type(tooltipBox.SetBackdropBorderColor) == "function" then
            tooltipBox:SetBackdropBorderColor(brR, brG, brB, 0.95)
        end
    end
    local fontScale = ap.fontScale or 1.0
    local function ScaleFrameFonts(root)
        if not root or type(root.GetRegions) ~= "function" then return end
        local regions = { root:GetRegions() }
        for _, reg in ipairs(regions) do
            if reg and reg.GetObjectType and reg:GetObjectType() == "FontString" and reg.GetFont and reg.SetFont then
                if not reg._scBaseFont then
                    local fontPath, fontSize, fontFlags = reg:GetFont()
                    if fontPath and fontSize and fontSize > 0 then
                        reg._scBaseFont = { fontPath, fontSize, fontFlags }
                    end
                end
                if reg._scBaseFont then
                    local newSize = math.max(7, math.floor(reg._scBaseFont[2] * fontScale + 0.5))
                    pcall(reg.SetFont, reg, reg._scBaseFont[1], newSize, reg._scBaseFont[3])
                end
            end
        end
        if type(root.GetChildren) == "function" then
            local children = { root:GetChildren() }
            for _, ch in ipairs(children) do
                ScaleFrameFonts(ch)
            end
        end
    end
    local targetFrames = {
        mainFrame,
        deFrame,
        tooltipBox,
        _G.SalvageCalcBuyQueueFrame,
        _G.SalvageCalcDashboardFrame,
        _G.SalvageCalcOptionsFrame,
        _G.SalvageCalcRadarFrame,
        _G.SalvageCalcBlacklistFrame,
        _G.SalvageCalcChangelogFrame,
    }
    local uiScale = db.uiScale or DEFAULTS.uiScale
    for _, root in ipairs(targetFrames) do
        if root then
            if root ~= mainFrame and root ~= tooltipBox and type(root.SetScale) == "function" then
                root:SetScale(uiScale)
            end
            ScaleFrameFonts(root)
        end
    end
    if type(NS.RefreshDashboardUI) == "function" then
        NS.RefreshDashboardUI()
    end
    if type(NS.UpdateCraftShuffleOverlay) == "function" then
        NS.UpdateCraftShuffleOverlay()
    end
end

NS.GetBagsMatValueNet = function()
    local counts = SnapshotEnchantingMatCounts()
    local net, _, totalQty = ComputeMatTableValues(counts)
    return net or 0, totalQty or 0
end

NS.ResetAllPositionsAndSizes = function()
    if not db then InitDB() end
    db.position = nil
    db.dePosition = nil
    db.windowSizes = {}
    if mainFrame then
        mainFrame:ClearAllPoints()
        mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
        mainFrame:SetSize(FRAME_WIDTH, db.drawerOpen and (BASE_HEIGHT + DRAWER_HEIGHT) or BASE_HEIGHT)
        if type(uiRefs.LayoutMainBody) == "function" then
            uiRefs.LayoutMainBody(mainFrame:GetWidth(), mainFrame:GetHeight())
        end
    end
    if deFrame then
        deFrame:ClearAllPoints()
        deFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        deFrame:SetSize(450, 460)
    end
    if _G.SalvageCalcBuyQueueFrame then
        _G.SalvageCalcBuyQueueFrame:ClearAllPoints()
        _G.SalvageCalcBuyQueueFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
        _G.SalvageCalcBuyQueueFrame:SetSize(544, 500)
    end
    if _G.SalvageCalcDashboardFrame then
        _G.SalvageCalcDashboardFrame:ClearAllPoints()
        _G.SalvageCalcDashboardFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
        _G.SalvageCalcDashboardFrame:SetSize(740, 562)
    end
    if _G.SalvageCalcOptionsFrame then
        _G.SalvageCalcOptionsFrame:ClearAllPoints()
        _G.SalvageCalcOptionsFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
        _G.SalvageCalcOptionsFrame:SetSize(420, 460)
    end
    PrintMsg("All window positions and sizes reset to default.")
end
NS.GetSalvagerBuffStatus = HasArcaneSalvagerBuff
NS.FormatSalvagerBadgeText = function(showWhenOff)
    local hasBuff, _, rem = HasArcaneSalvagerBuff()
    if hasBuff and rem then
        if rem > 130 then
            deRefs.warned2Min = false
        elseif rem > 0 and rem <= 120 and not deRefs.warned2Min then
            deRefs.warned2Min = true
            if type(PlaySound) == "function" and type(SOUNDKIT) == "table" then
                pcall(PlaySound, SOUNDKIT.ALARM_CLOCK_WARNING_3 or SOUNDKIT.RAID_WARNING, "Master")
            end
            PrintMsg("|cffffaa33Arcane Salvager buff expires in under 2 minutes!|r")
        end
    elseif not hasBuff then
        deRefs.warned2Min = false
    end
    if not hasBuff then
        return showWhenOff and "|cffff5555Salvager: OFF|r" or ""
    elseif rem and rem > 0 then
        local m = math.floor(rem / 60)
        local s = math.floor(rem % 60)
        local col = (rem < 120) and "|cffffaa33" or "|cff40ff40"
        return string.format("%sSalvager %02d:%02d|r", col, m, s)
    end
    return "|cff40ff40Salvager: ON|r"
end
NS.GetEffectivePrice = GetEffectivePrice
NS.ComputeMatTableValues = ComputeMatTableValues
NS.MATERIAL_BY_ID = MATERIAL_BY_ID
NS.MATERIALS = MATERIALS
NS.AH_CUT_MULTIPLIER = AH_CUT_MULTIPLIER
NS.GetDEHistory = function()
    return db and db.deHistory, deSessionCount, deSessionSpent, deSessionLootCounts, deSessionLog
end
NS.ResetDEHistory = function(isLifetime)
    if isLifetime then
        db.deHistory = { totalCount = 0, totalSpent = 0, mats = {}, log = {} }
        db.dailyStats = {}
        db.hourlyStats = {}
        db.learnedStats = {}
        db.salesStats = { soldCount = 0, soldGold = 0, seenInvoices = {} }
        if db.buyHistory then
            db.buyHistory.pending = {}
        end
        if deTrack.active then deTrack.active.lifetimeEntry = nil end
    end
    deSessionCount = 0
    deSessionSpent = 0
    deSessionLootCounts = {}
    deSessionLog = {}
    deExpandedGroups = {}
    if NS.Analytics and NS.Analytics.ResetSession then
        NS.Analytics.ResetSession()
    end
    if deTrack.active then deTrack.active.sessionEntry = nil end
    RefreshDEHistoryUI()
    if type(NS.OnDEHistoryReset) == "function" then
        NS.OnDEHistoryReset(isLifetime)
    end
    if type(NS.RefreshDashboardUI) == "function" then
        NS.RefreshDashboardUI()
    end
    if type(NS.UpdateCraftShuffleOverlay) == "function" then
        NS.UpdateCraftShuffleOverlay()
    end
end

NS.Analytics = {
    session = { deCount = 0, buyCount = 0, spent = 0, lootNet = 0, evNet = 0, soldCount = 0, soldGold = 0, mats = {}, brackets = {} },
    lastDEBracket = nil,
    lastDEBucket = nil,
    ResolveBracketLabel = function(ilvl, itemRef)
        if (not ilvl or ilvl <= 0) and itemRef then
            ilvl = SafeGetDetailedItemLevel(itemRef) or 0
        end
        local bracket = GetBracketForItemLevel(ilvl, true)
        if bracket then
            return bracket.label or (bracket.minIlvl .. "-" .. bracket.maxIlvl)
        end
        return nil
    end,
    ResetSession = function()
        NS.Analytics.session = { deCount = 0, buyCount = 0, spent = 0, lootNet = 0, evNet = 0, soldCount = 0, soldGold = 0, mats = {}, brackets = {} }
    end,
    GetDayKey = function(ts)
        if type(date) == "function" then
            return date("%Y-%m-%d", ts or (type(time) == "function" and time() or 0))
        end
        return "today"
    end,
    GetHourKey = function(ts)
        if type(date) == "function" then
            return tonumber(date("%H", ts or (type(time) == "function" and time() or 0))) or 0
        end
        return 0
    end,
    EnsureHour = function(hourKey)
        if not db then InitDB() end
        if type(db.hourlyStats) ~= "table" then db.hourlyStats = {} end
        local h = db.hourlyStats[hourKey]
        if type(h) ~= "table" then
            h = { deCount = 0, buyCount = 0, spent = 0, lootNet = 0 }
            db.hourlyStats[hourKey] = h
        end
        return h
    end,
    EnsureDay = function(dayKey)
        if not db then InitDB() end
        if type(db.dailyStats) ~= "table" then db.dailyStats = {} end
        local d = db.dailyStats[dayKey]
        if type(d) ~= "table" then
            d = { deCount = 0, buyCount = 0, spent = 0, lootNet = 0, evNet = 0, soldCount = 0, soldGold = 0, mats = {}, brackets = {} }
            db.dailyStats[dayKey] = d
        end
        if type(d.mats) ~= "table" then d.mats = {} end
        if type(d.brackets) ~= "table" then d.brackets = {} end
        return d
    end,
    EnsureBracket = function(bucket, label)
        if not label or label == "" then return nil end
        if type(bucket.brackets) ~= "table" then bucket.brackets = {} end
        local b = bucket.brackets[label]
        if type(b) ~= "table" then
            b = { qty = 0, spent = 0, lootNet = 0, evNet = 0, mats = {} }
            bucket.brackets[label] = b
        end
        if type(b.mats) ~= "table" then b.mats = {} end
        return b
    end,
    RecordBuy = function()
        local s = NS.Analytics.session
        local d = NS.Analytics.EnsureDay(NS.Analytics.GetDayKey())
        local h = NS.Analytics.EnsureHour(NS.Analytics.GetHourKey())
        s.buyCount = (s.buyCount or 0) + 1
        d.buyCount = (d.buyCount or 0) + 1
        h.buyCount = (h.buyCount or 0) + 1
        if type(NS.RefreshDashboardUI) == "function" then NS.RefreshDashboardUI() end
    end,
    RecordDEGear = function(active, destroyedItem)
        if not destroyedItem then return nil end
        local ilvl = destroyedItem.ilvl or 0
        if ilvl <= 0 and (destroyedItem.link or destroyedItem.itemID) then
            ilvl = SafeGetDetailedItemLevel(destroyedItem.link or destroyedItem.itemID) or 0
        end
        local isWeapon = false
        local quality = 2
        if destroyedItem.link or destroyedItem.itemID then
            local _, _, itemQ, _, _, _, _, _, equipLoc, _, _, classID = SafeGetItemInfo(destroyedItem.link or destroyedItem.itemID)
            if type(itemQ) == "number" and itemQ >= 2 then
                quality = itemQ
            end
            isWeapon = (classID == 2) or (equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_2HWEAPON" or equipLoc == "INVTYPE_WEAPONMAINHAND" or equipLoc == "INVTYPE_WEAPONOFFHAND" or equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_RANGEDRIGHT" or equipLoc == "INVTYPE_THROWN")
        end
        local bracket = GetBracketForItemLevel(ilvl, true)
        local label = bracket and (bracket.label or (bracket.minIlvl .. "-" .. bracket.maxIlvl)) or "Other"
        local nowTs = (type(GetTime) == "function") and GetTime() or 0
        if label ~= "Other" then
            NS.Analytics.lastDEBracket = { label = label, ts = nowTs }
            local lKey = string.format("%d:%s:%s", quality, isWeapon and "weapon" or "armor", label)
            NS.Analytics.lastDEBucket = { key = lKey, label = label, ts = nowTs }
            if db then
                if type(db.learnedStats) ~= "table" then db.learnedStats = {} end
                local lb = db.learnedStats[lKey]
                if type(lb) ~= "table" then
                    lb = { qty = 0, mats = {} }
                    db.learnedStats[lKey] = lb
                end
                if type(lb.mats) ~= "table" then lb.mats = {} end
                lb.qty = (lb.qty or 0) + 1
            end
        end
        local evNet = 0
        if bracket then
            local calc = CalculateBracketValues(bracket, nil, isWeapon)
            evNet = (calc and calc.breakEven) or 0
        end
        local s = NS.Analytics.session
        local d = NS.Analytics.EnsureDay(NS.Analytics.GetDayKey())
        local h = NS.Analytics.EnsureHour(NS.Analytics.GetHourKey())
        s.deCount = (s.deCount or 0) + 1
        s.evNet = (s.evNet or 0) + evNet
        d.deCount = (d.deCount or 0) + 1
        d.evNet = (d.evNet or 0) + evNet
        h.deCount = (h.deCount or 0) + 1
        local sb = NS.Analytics.EnsureBracket(s, label)
        local dbB = NS.Analytics.EnsureBracket(d, label)
        if sb then sb.qty = (sb.qty or 0) + 1; sb.evNet = (sb.evNet or 0) + evNet end
        if dbB then dbB.qty = (dbB.qty or 0) + 1; dbB.evNet = (dbB.evNet or 0) + evNet end
        return label
    end,
    RecordDESpent = function(label, paid)
        if not paid or paid <= 0 then return end
        local s = NS.Analytics.session
        local d = NS.Analytics.EnsureDay(NS.Analytics.GetDayKey())
        local h = NS.Analytics.EnsureHour(NS.Analytics.GetHourKey())
        s.spent = (s.spent or 0) + paid
        d.spent = (d.spent or 0) + paid
        h.spent = (h.spent or 0) + paid
        local sb = NS.Analytics.EnsureBracket(s, label)
        local dbB = NS.Analytics.EnsureBracket(d, label)
        if sb then sb.spent = (sb.spent or 0) + paid end
        if dbB then dbB.spent = (dbB.spent or 0) + paid end
        if type(NS.RefreshDashboardUI) == "function" then NS.RefreshDashboardUI() end
    end,
    RecordDELoot = function(label, itemID, qty)
        if not itemID or not qty or qty <= 0 then return end
        if not label and NS.Analytics.lastDEBracket then
            local now = (type(GetTime) == "function") and GetTime() or 0
            if (now - (NS.Analytics.lastDEBracket.ts or 0)) <= 3.0 then
                label = NS.Analytics.lastDEBracket.label
            end
        end
        label = label or "Other"
        local price = GetEffectivePrice(itemID) or 0
        local net = math.floor(price * qty * AH_CUT_MULTIPLIER + 0.5)
        local s = NS.Analytics.session
        local d = NS.Analytics.EnsureDay(NS.Analytics.GetDayKey())
        local h = NS.Analytics.EnsureHour(NS.Analytics.GetHourKey())
        s.mats[itemID] = (s.mats[itemID] or 0) + qty
        s.lootNet = (s.lootNet or 0) + net
        d.mats[itemID] = (d.mats[itemID] or 0) + qty
        d.lootNet = (d.lootNet or 0) + net
        h.lootNet = (h.lootNet or 0) + net
        local sb = NS.Analytics.EnsureBracket(s, label)
        local dbB = NS.Analytics.EnsureBracket(d, label)
        if sb then
            sb.lootNet = (sb.lootNet or 0) + net
            sb.mats[itemID] = (sb.mats[itemID] or 0) + qty
        end
        if dbB then
            dbB.lootNet = (dbB.lootNet or 0) + net
            dbB.mats[itemID] = (dbB.mats[itemID] or 0) + qty
        end
        local lbRef = NS.Analytics.lastDEBucket
        if db and lbRef and lbRef.key and lbRef.label == label then
            local now = (type(GetTime) == "function") and GetTime() or 0
            if (now - (lbRef.ts or 0)) <= 4.0 then
                if type(db.learnedStats) ~= "table" then db.learnedStats = {} end
                local lb = db.learnedStats[lbRef.key]
                if type(lb) ~= "table" then
                    lb = { qty = 0, mats = {} }
                    db.learnedStats[lbRef.key] = lb
                end
                if type(lb.mats) ~= "table" then lb.mats = {} end
                lb.mats[itemID] = (lb.mats[itemID] or 0) + qty
            end
        end
    end,
    ScanMailboxSales = function()
        if not db then InitDB() end
        if type(GetInboxNumItems) ~= "function" or type(GetInboxHeaderInfo) ~= "function" or type(GetInboxInvoiceInfo) ~= "function" then
            return
        end
        if type(db.salesStats) ~= "table" then db.salesStats = { soldCount = 0, soldGold = 0, seenInvoices = {} } end
        if type(db.salesStats.seenInvoices) ~= "table" then db.salesStats.seenInvoices = {} end
        local matNameSet = {}
        for _, m in pairs(MATERIAL_BY_ID) do
            if m.name then matNameSet[m.name:lower()] = true end
        end
        local num = GetInboxNumItems() or 0
        local added = false
        for i = 1, num do
            local _, _, _, _, money, _, daysLeft = GetInboxHeaderInfo(i)
            if money and money > 0 then
                local invoiceType, itemName, playerName = GetInboxInvoiceInfo(i)
                if invoiceType == "seller" and type(itemName) == "string" and matNameSet[itemName:lower()] then
                    local key = string.format("%s|%s|%d|%d", itemName, tostring(playerName or ""), money, math.floor((daysLeft or 0) * 100))
                    if not db.salesStats.seenInvoices[key] then
                        db.salesStats.seenInvoices[key] = true
                        db.salesStats.soldCount = (db.salesStats.soldCount or 0) + 1
                        db.salesStats.soldGold = (db.salesStats.soldGold or 0) + money
                        local s = NS.Analytics.session
                        local d = NS.Analytics.EnsureDay(NS.Analytics.GetDayKey())
                        s.soldCount = (s.soldCount or 0) + 1
                        s.soldGold = (s.soldGold or 0) + money
                        d.soldCount = (d.soldCount or 0) + 1
                        d.soldGold = (d.soldGold or 0) + money
                        added = true
                    end
                end
            end
        end
        if added and type(NS.RefreshDashboardUI) == "function" then
            NS.RefreshDashboardUI()
        end
    end,
    listedAH = { count = 0, net = 0 },
    ScanOwnedAuctions = function()
        if not (C_AuctionHouse and type(C_AuctionHouse.GetOwnedAuctions) == "function") then
            return
        end
        local ok, auctions = pcall(C_AuctionHouse.GetOwnedAuctions)
        if not ok or type(auctions) ~= "table" then
            return
        end
        local cnt, net = 0, 0
        for _, a in ipairs(auctions) do
            if type(a) == "table" and (a.status == 0 or a.status == nil) and a.itemKey and a.itemKey.itemID and MATERIAL_BY_ID[a.itemKey.itemID] then
                local qty = a.quantity or 1
                local unit = a.buyoutAmount or a.bidAmount or 0
                if unit > 0 then
                    cnt = cnt + 1
                    net = net + math.floor(unit * qty * AH_CUT_MULTIPLIER + 0.5)
                end
            end
        end
        NS.Analytics.listedAH = { count = cnt, net = net }
        if type(NS.RefreshDashboardUI) == "function" then
            NS.RefreshDashboardUI()
        end
    end,
}
NS.OnBuyQueueIncludeWeaponsChanged = function()
    ScanBagsForUncommonArmor()
    ScanMailboxForUncommonArmor()
    if mainFrame and mainFrame:IsShown() then
        RefreshAllUI()
    end
end

_G.SalvageCalc = _G.SalvageCalc or {}
_G.SalvageCalc.ToggleMain = function() ToggleMainFrame() end
_G.SalvageCalc.ToggleDEQueue = function() ToggleDEQueueFrame() end
_G.SalvageCalc.ToggleBuyQueue = function()
    if type(NS.ToggleBuyQueueFrame) == "function" then
        NS.ToggleBuyQueueFrame()
    end
end
_G.SalvageCalc.ToggleDashboard = function()
    if type(NS.ToggleDashboardFrame) == "function" then
        NS.ToggleDashboardFrame()
    end
end
