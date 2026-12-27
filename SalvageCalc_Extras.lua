local ADDON_NAME, NS = ...
ADDON_NAME = ADDON_NAME or "SalvageCalc"
NS = NS or {}

-------------------------------------------------------------------------------
-- Shared Outlier Guard (flags inflated Lesser/Greater essence pairs)
-------------------------------------------------------------------------------
local OUTLIER_RATIO = 1.6

local function GetDB()
    return (NS.GetDB and NS.GetDB()) or SalvageCalcDB or {}
end

local function CheckEssenceOutlier(itemID)
    local l2g = NS.LESSER_TO_GREATER
    if not itemID or type(l2g) ~= "table" or type(NS.GetEffectivePrice) ~= "function" then
        return false, nil
    end
    local lesserID, greaterID
    if l2g[itemID] then
        lesserID = itemID
        greaterID = l2g[itemID]
    else
        for lID, gID in pairs(l2g) do
            if gID == itemID then
                lesserID = lID
                greaterID = gID
                break
            end
        end
    end
    if not lesserID or not greaterID then
        return false, nil
    end

    local pL, srcL = NS.GetEffectivePrice(lesserID)
    local pG, srcG = NS.GetEffectivePrice(greaterID)
    -- Only flag when both come from live AH (manual overrides are intentional)
    if srcL ~= "ah" or srcG ~= "ah" or pL <= 0 or pG <= 0 then
        return false, nil
    end

    local impliedLesser = pG / 3
    if itemID == lesserID and pL > impliedLesser * OUTLIER_RATIO then
        local ratio = pL / impliedLesser
        return true, string.format("Outlier: %.1fx higher than 1/3 Greater (%s). Consider overriding or splitting Greater.",
            ratio, NS.FormatMoney(math.floor(impliedLesser + 0.5)))
    end
    if itemID == greaterID and pG > (pL * 3) * OUTLIER_RATIO then
        local impliedGreater = pL * 3
        local ratio = pG / impliedGreater
        return true, string.format("Outlier: %.1fx higher than 3x Lesser (%s). Consider overriding or combining Lesser.",
            ratio, NS.FormatMoney(math.floor(impliedGreater + 0.5)))
    end
    return false, nil
end

local function CheckBracketOutlier(bracket, isWeapon)
    if not bracket then return false, nil end
    local essID = (isWeapon and bracket.weaponEssID) or bracket.essID
    return CheckEssenceOutlier(essID)
end

NS.GetEssenceOutlierWarning = CheckEssenceOutlier
NS.GetBracketOutlierWarning = CheckBracketOutlier

-------------------------------------------------------------------------------
-- Bracket Radar Window (/sc radar)
-------------------------------------------------------------------------------
local RADAR_WIDTH = 560
local RADAR_HEIGHT = 420
local radarFrame = nil
local radarRows = {}
local radarRefs = {}
local radarFilter = "all"     -- "all" | "armor" | "weapon" | "rare"
local radarSort = "value"     -- "value" | "maxbuy" | "ilvl"

local function CollectRadarEntries()
    local entries = {}
    local brackets = NS.BRACKETS or {}
    for _, b in ipairs(brackets) do
        local midIlvl = math.floor((b.minIlvl + b.maxIlvl) / 2)

        if radarFilter == "all" or radarFilter == "armor" then
            local v = NS.CalculateBracketValues(b, nil, false)
            if v then
                local isOut, outMsg = CheckBracketOutlier(b, false)
                table.insert(entries, {
                    kind = "armor",
                    kindLabel = "|cff40ff40Armor|r",
                    ilvlLabel = string.format("%d-%d", b.minIlvl, b.maxIlvl),
                    reqLabel = string.format("%d-%d", b.minReq, b.maxReq),
                    sortIlvl = b.minIlvl,
                    breakEven = v.breakEven or 0,
                    maxBuyout = v.maxBuyout or 0,
                    hasAnyPrice = v.hasAnyPrice,
                    bracket = b,
                    isWeapon = false,
                    outlier = isOut,
                    outlierMsg = outMsg,
                    risk = b.risk,
                    model = v,
                })
            end
        end

        if radarFilter == "all" or radarFilter == "weapon" then
            local v = NS.CalculateBracketValues(b, nil, true)
            if v then
                local isOut, outMsg = CheckBracketOutlier(b, true)
                table.insert(entries, {
                    kind = "weapon",
                    kindLabel = "|cff55ccffWeapon|r",
                    ilvlLabel = string.format("%d-%d", b.minIlvl, b.maxIlvl),
                    reqLabel = string.format("%d-%d", b.minReq, b.maxReq),
                    sortIlvl = b.minIlvl,
                    breakEven = v.breakEven or 0,
                    maxBuyout = v.maxBuyout or 0,
                    hasAnyPrice = v.hasAnyPrice,
                    bracket = b,
                    isWeapon = true,
                    outlier = isOut,
                    outlierMsg = outMsg,
                    risk = b.risk,
                    model = v,
                })
            end
        end

        if (radarFilter == "all" or radarFilter == "rare") and type(NS.GetDisenchantValuation) == "function" then
            local rv = NS.GetDisenchantValuation(3, midIlvl, false)
            if rv and rv.hasAnyPrice then
                local targetCopper = (NS.GetTargetProfitCopper and NS.GetTargetProfitCopper()) or 0
                local be = rv.breakEven or 0
                table.insert(entries, {
                    kind = "rare",
                    kindLabel = "|cff3399ffRare|r",
                    ilvlLabel = string.format("%d-%d", b.minIlvl, b.maxIlvl),
                    reqLabel = string.format("%d-%d", b.minReq, b.maxReq),
                    sortIlvl = b.minIlvl,
                    breakEven = be,
                    maxBuyout = math.max(0, be - targetCopper),
                    hasAnyPrice = true,
                    bracket = b,
                    isWeapon = false,
                    outlier = false,
                    outlierMsg = nil,
                    risk = "Rare",
                    model = rv,
                })
            end
        end
    end

    table.sort(entries, function(a, b)
        if radarSort == "ilvl" then
            if a.sortIlvl ~= b.sortIlvl then return a.sortIlvl > b.sortIlvl end
            return a.breakEven > b.breakEven
        elseif radarSort == "maxbuy" then
            if a.maxBuyout ~= b.maxBuyout then return a.maxBuyout > b.maxBuyout end
            return a.breakEven > b.breakEven
        else
            if a.breakEven ~= b.breakEven then return a.breakEven > b.breakEven end
            return a.sortIlvl > b.sortIlvl
        end
    end)

    return entries
end

local function RefreshRadarUI()
    if not radarFrame or not radarFrame:IsShown() then return end

    for id, btn in pairs(radarRefs.filterBtns or {}) do
        local fs = btn:GetFontString()
        if id == radarFilter then
            btn:Disable()
            if fs then fs:SetTextColor(0.45, 1.0, 0.45) end
        else
            btn:Enable()
            if fs then fs:SetTextColor(1.0, 0.82, 0.0) end
        end
    end
    if radarRefs.sortBtn then
        if radarSort == "ilvl" then
            radarRefs.sortBtn:SetText("Sort: ilvl")
        elseif radarSort == "maxbuy" then
            radarRefs.sortBtn:SetText("Sort: Max Buy")
        else
            radarRefs.sortBtn:SetText("Sort: Value")
        end
    end
    if radarRefs.modeNote then
        local db = GetDB()
        local parts = {}
        table.insert(parts, db.salvagerActive and "|cff40ff40Salvager ON|r" or "|cff888888Salvager OFF|r")
        if db.conservativeMode then
            table.insert(parts, "|cffffd100Safe Mode ON|r")
        end
        table.insert(parts, string.format("Target Profit: |cffffffff%ds|r", math.floor((db.targetProfitSilver or 0) + 0.5)))
        radarRefs.modeNote:SetText(table.concat(parts, "  •  "))
    end

    local entries = CollectRadarEntries()
    local scrollChild = radarRefs.scrollChild
    local rowH = 22
    local contentW = math.max(360, (radarRefs.scrollFrame and radarRefs.scrollFrame:GetWidth() or (RADAR_WIDTH - 46)) - 4)
    scrollChild:SetWidth(contentW)

    for i, e in ipairs(entries) do
        local row = radarRows[i]
        if not row then
            row = CreateFrame("Frame", nil, scrollChild)
            row:SetHeight(rowH)
            row:EnableMouse(true)

            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(row)
            row.bg = bg

            local rankText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            rankText:SetPoint("LEFT", row, "LEFT", 6, 0)
            rankText:SetWidth(22)
            rankText:SetJustifyH("RIGHT")
            row.rankText = rankText

            local kindText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            kindText:SetPoint("LEFT", rankText, "RIGHT", 8, 0)
            kindText:SetWidth(58)
            kindText:SetJustifyH("LEFT")
            if kindText.SetWordWrap then kindText:SetWordWrap(false) end
            if kindText.SetMaxLines then kindText:SetMaxLines(1) end
            row.kindText = kindText

            local ilvlText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            ilvlText:SetPoint("LEFT", kindText, "RIGHT", 6, 0)
            ilvlText:SetWidth(52)
            ilvlText:SetJustifyH("LEFT")
            row.ilvlText = ilvlText

            local warnText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            warnText:SetPoint("LEFT", ilvlText, "RIGHT", 2, 0)
            warnText:SetWidth(16)
            warnText:SetJustifyH("CENTER")
            row.warnText = warnText

            local searchBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            searchBtn:SetSize(64, 18)
            searchBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            searchBtn:SetText("Search")
            searchBtn:SetScript("OnClick", function(self)
                local entry = self:GetParent().entry
                if not entry then return end
                if entry.kind == "rare" then
                    if type(NS.ToggleBuyQueueFrame) == "function" then
                        NS.ToggleBuyQueueFrame(true)
                    end
                    NS.PrintMsg("Enable |cffffd100Inc. Rare|r in Buy Queue to scan Rare gear.")
                elseif type(NS.TriggerBracketSearch) == "function" then
                    NS.TriggerBracketSearch(entry.bracket, entry.kind)
                end
            end)
            row.searchBtn = searchBtn

            local maxBuyText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            maxBuyText:SetPoint("RIGHT", searchBtn, "LEFT", -10, 0)
            maxBuyText:SetWidth(94)
            maxBuyText:SetJustifyH("RIGHT")
            row.maxBuyText = maxBuyText

            local valText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            valText:SetPoint("RIGHT", maxBuyText, "LEFT", -10, 0)
            valText:SetWidth(94)
            valText:SetJustifyH("RIGHT")
            row.valText = valText

            row:SetScript("OnEnter", function(self)
                local entry = self.entry
                if not GameTooltip or not entry then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(string.format("%s — ilvl %s (Req %s)", entry.kindLabel, entry.ilvlLabel, entry.reqLabel), 1, 0.82, 0)
                GameTooltip:AddDoubleLine("Break-Even (-5% AH):", NS.FormatMoney(entry.breakEven), 0.4, 0.85, 1.0, 1, 1, 1)
                GameTooltip:AddDoubleLine("Max Buyout:", NS.FormatMoney(entry.maxBuyout), 0.25, 1.0, 0.45, 1, 1, 1)
                if entry.outlier and entry.outlierMsg then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine("|cffffaa33" .. entry.outlierMsg .. "|r", 1, 0.75, 0.25, true)
                end
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

            radarRows[i] = row
        end

        row.entry = e
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -(i - 1) * rowH)
        row:SetPoint("TOPRIGHT", scrollChild, "TOPRIGHT", 0, -(i - 1) * rowH)
        if i <= 3 and e.hasAnyPrice and e.maxBuyout > 0 then
            NS.SafeSetColorTexture(row.bg, 0.14, 0.26, 0.18, 0.55)
        elseif i % 2 == 0 then
            NS.SafeSetColorTexture(row.bg, 0.12, 0.14, 0.19, 0.45)
        else
            NS.SafeSetColorTexture(row.bg, 0.08, 0.09, 0.13, 0.28)
        end

        row.rankText:SetText(i <= 3 and ("|cffffd100" .. i .. ".|r") or (tostring(i) .. "."))
        row.kindText:SetText(e.kindLabel)
        row.ilvlText:SetText(e.ilvlLabel)
        row.warnText:SetText(e.outlier and "|cffffaa00!|r" or "")
        if e.hasAnyPrice then
            row.valText:SetText(NS.FormatMoney(e.breakEven))
            row.maxBuyText:SetText("|cff40ff40" .. NS.FormatMoney(e.maxBuyout) .. "|r")
        else
            row.valText:SetText("|cff888888N/A|r")
            row.maxBuyText:SetText("|cff888888N/A|r")
        end
        row.searchBtn:SetText(e.kind == "rare" and "Queue" or "Search")
        row:Show()
    end

    for i = #entries + 1, #radarRows do
        radarRows[i]:Hide()
    end
    scrollChild:SetHeight(math.max(1, #entries * rowH))
end

local function CreateRadarFrame()
    if radarFrame then return radarFrame end
    local db = GetDB()

    radarFrame = CreateFrame("Frame", "SalvageCalcRadarFrame", UIParent, NS.BACKDROP_TEMPLATE)
    radarFrame:SetSize(RADAR_WIDTH, RADAR_HEIGHT)
    radarFrame:SetScale(db.uiScale or 1.0)
    radarFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    radarFrame:SetFrameStrata("HIGH")
    if radarFrame.SetToplevel then radarFrame:SetToplevel(true) end
    radarFrame:SetMovable(true)
    radarFrame:EnableMouse(true)
    radarFrame:RegisterForDrag("LeftButton")
    radarFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    radarFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    radarFrame:SetClampedToScreen(true)
    NS.ApplyBackdrop(radarFrame, 0.96, 0.30, 0.36, 0.48)
    tinsert(UISpecialFrames, "SalvageCalcRadarFrame")

    local icon = radarFrame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", radarFrame, "TOPLEFT", 12, -10)
    icon:SetTexture("Interface\\AddOns\\SalvageCalc\\icon")
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)

    local title = radarFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    title:SetText("|cff55ccffSalvage|r|cffffd100Calc|r |cff88ffaaBracket Radar|r")

    local closeBtn = CreateFrame("Button", nil, radarFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", radarFrame, "TOPRIGHT", -4, -4)

    local sortBtn = CreateFrame("Button", nil, radarFrame, "UIPanelButtonTemplate")
    sortBtn:SetSize(92, 22)
    sortBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    sortBtn:SetScript("OnClick", function()
        if radarSort == "value" then
            radarSort = "maxbuy"
        elseif radarSort == "maxbuy" then
            radarSort = "ilvl"
        else
            radarSort = "value"
        end
        RefreshRadarUI()
    end)
    radarRefs.sortBtn = sortBtn
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(sortBtn, "Sort Radar Rows", {
            "Cycles sorting between:",
            "• Value: Highest Break-Even (-5% AH) first.",
            "• Max Buy: Highest Max Buyout price first.",
            "• ilvl: Highest item-level bracket first."
        })
    end

    if type(NS.CreateMainButton) == "function" then
        NS.CreateMainButton(radarFrame, sortBtn, -4)
    end

    radarRefs.filterBtns = {}
    local filters = {
        { id = "all", label = "All", w = 44 },
        { id = "armor", label = "Armor", w = 56 },
        { id = "weapon", label = "Weapons", w = 68 },
        { id = "rare", label = "Rare", w = 48 },
    }
    local prev = nil
    for _, f in ipairs(filters) do
        local b = CreateFrame("Button", nil, radarFrame, "UIPanelButtonTemplate")
        b:SetSize(f.w, 20)
        if not prev then
            b:SetPoint("TOPLEFT", radarFrame, "TOPLEFT", 12, -40)
        else
            b:SetPoint("LEFT", prev, "RIGHT", 4, 0)
        end
        b:SetText(f.label)
        b:SetScript("OnClick", function()
            radarFilter = f.id
            RefreshRadarUI()
        end)
        radarRefs.filterBtns[f.id] = b
        prev = b
    end

    local modeNote = radarFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    modeNote:SetPoint("RIGHT", radarFrame, "RIGHT", -14, 0)
    modeNote:SetPoint("TOP", prev, "TOP", 0, -4)
    radarRefs.modeNote = modeNote

    local listBox = CreateFrame("Frame", nil, radarFrame, NS.BACKDROP_TEMPLATE)
    listBox:SetPoint("TOPLEFT", radarFrame, "TOPLEFT", 12, -68)
    listBox:SetPoint("BOTTOMRIGHT", radarFrame, "BOTTOMRIGHT", -12, 38)
    NS.ApplyBackdrop(listBox, 0.55, 0.25, 0.30, 0.40)

    local hdr = CreateFrame("Frame", nil, listBox)
    hdr:SetHeight(20)
    hdr:SetPoint("TOPLEFT", listBox, "TOPLEFT", 4, -4)
    hdr:SetPoint("TOPRIGHT", listBox, "TOPRIGHT", -24, -4)
    local hBg = hdr:CreateTexture(nil, "BACKGROUND")
    hBg:SetAllPoints(hdr)
    NS.SafeSetColorTexture(hBg, 0.16, 0.20, 0.28, 0.70)

    local function MakeHdr(txt, anchor, rel, relAnchor, x)
        local fs = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint(anchor, rel, relAnchor, x, 0)
        fs:SetText(txt)
        return fs
    end
    MakeHdr("#", "LEFT", hdr, "LEFT", 16)
    MakeHdr("Type", "LEFT", hdr, "LEFT", 38)
    MakeHdr("ilvl", "LEFT", hdr, "LEFT", 104)
    MakeHdr("Action", "RIGHT", hdr, "RIGHT", -16)
    MakeHdr("Max Buyout", "RIGHT", hdr, "RIGHT", -84)
    MakeHdr("Break-Even", "RIGHT", hdr, "RIGHT", -188)

    local sf = CreateFrame("ScrollFrame", "SalvageCalcRadarScroll", listBox, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", listBox, "TOPLEFT", 4, -26)
    sf:SetPoint("BOTTOMRIGHT", listBox, "BOTTOMRIGHT", -26, 6)
    local sc = CreateFrame("Frame", nil, sf)
    sc:SetSize(RADAR_WIDTH - 56, 1)
    sf:SetScrollChild(sc)
    radarRefs.scrollFrame = sf
    radarRefs.scrollChild = sc

    local footNote = radarFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footNote:SetPoint("BOTTOMLEFT", radarFrame, "BOTTOMLEFT", 14, 14)
    footNote:SetText("|cffffaa00!|r = Essence outlier detected (>1.6x Greater/Lesser ratio)")

    local openBuyBtn = CreateFrame("Button", nil, radarFrame, "UIPanelButtonTemplate")
    openBuyBtn:SetSize(96, 22)
    openBuyBtn:SetPoint("BOTTOMRIGHT", radarFrame, "BOTTOMRIGHT", -18, 10)
    openBuyBtn:SetText("Buy Queue")
    openBuyBtn:SetScript("OnClick", function()
        if type(NS.ToggleBuyQueueFrame) == "function" then
            NS.ToggleBuyQueueFrame(true)
        end
    end)
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(openBuyBtn, "Open Buy Queue (/sc buy)", {
            "Opens the AH Auto-Buy Queue so you can scan and purchase profitable deals with one click or mouse-wheel scroll."
        })
    end

    radarFrame:SetScript("OnShow", RefreshRadarUI)
    radarFrame:Hide()
    if type(NS.MakeWindowResizable) == "function" then
        NS.MakeWindowResizable(radarFrame, "radar", 460, 260, 900, 720, function()
            RefreshRadarUI()
        end)
    end
    return radarFrame
end

local function ToggleRadarFrame(forceState)
    local f = CreateRadarFrame()
    if forceState == true then
        f:Show()
    elseif forceState == false then
        f:Hide()
    elseif f:IsShown() then
        f:Hide()
    else
        f:Show()
    end
end

NS.ToggleRadarFrame = ToggleRadarFrame
NS.RefreshRadarUI = RefreshRadarUI

-------------------------------------------------------------------------------
-- Craft Shuffle Profit Overlay (reads live TradeSkill recipe — zero hardcode!)
-------------------------------------------------------------------------------
local shuffleCard = nil
local shuffleRefs = {}

local function GetReagentPrice(itemID)
    local db = GetDB()
    if type(db.vendorPrices) == "table" and type(db.vendorPrices[itemID]) == "number" and db.vendorPrices[itemID] > 0 then
        local ah = (type(NS.GetEffectivePrice) == "function" and NS.GetEffectivePrice(itemID)) or 0
        if ah > 0 and ah < db.vendorPrices[itemID] then
            return ah, "ah"
        end
        return db.vendorPrices[itemID], "vendor"
    end
    if type(NS.GetEffectivePrice) == "function" then
        local p, src = NS.GetEffectivePrice(itemID)
        if p and p > 0 then
            return p, src
        end
    end
    return 0, "none"
end

local function CacheMerchantPrices()
    if type(GetMerchantNumItems) ~= "function" or type(GetMerchantItemInfo) ~= "function" or type(GetMerchantItemLink) ~= "function" then
        return
    end
    local db = GetDB()
    if type(db.vendorPrices) ~= "table" then db.vendorPrices = {} end
    local okN, num = pcall(GetMerchantNumItems)
    if not okN or type(num) ~= "number" then return end
    for i = 1, num do
        local okLink, link = pcall(GetMerchantItemLink, i)
        if okLink and type(link) == "string" then
            local id = tonumber(link:match("item:(%d+)"))
            if id then
                local okI, _, _, price, qty = pcall(GetMerchantItemInfo, i)
                if okI and type(price) == "number" and price > 0 and type(qty) == "number" and qty > 0 then
                    db.vendorPrices[id] = math.floor(price / qty + 0.5)
                end
            end
        end
    end
end

local function ApplyShuffleCardStyle(card, isInsideSchematic)
    if not card or type(card.SetBackdrop) ~= "function" then return end
    local db = GetDB()
    local useTheme = (db.craftShuffleUseTheme == true)
    if isInsideSchematic and not useTheme then
        -- Blend naturally into Blizzard's warm dark Professions pane (default)
        card:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        if type(card.SetBackdropColor) == "function" then
            card:SetBackdropColor(0.06, 0.05, 0.04, 0.42)
        end
        if type(card.SetBackdropBorderColor) == "function" then
            card:SetBackdropBorderColor(0.46, 0.39, 0.28, 0.38)
        end
    else
        local ap = db.appearance or {}
        local bgR, bgG, bgB = ap.bgR or 0.06, ap.bgG or 0.07, ap.bgB or 0.10
        local brR, brG, brB = ap.borderR or 0.30, ap.borderG or 0.36, ap.borderB or 0.48
        local isFlat = (ap.borderStyle == "flat")
        card:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = isFlat and "Interface\\Buttons\\WHITE8x8" or "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = not isFlat,
            tileSize = 16,
            edgeSize = isFlat and 1 or 14,
            insets = isFlat and { left = 1, right = 1, top = 1, bottom = 1 } or { left = 3, right = 3, top = 3, bottom = 3 },
        })
        if type(card.SetBackdropColor) == "function" then
            card:SetBackdropColor(bgR, bgG, bgB, math.min(0.95, db.windowOpacity or 0.95))
        end
        if type(card.SetBackdropBorderColor) == "function" then
            card:SetBackdropBorderColor(brR, brG, brB, 0.95)
        end
    end
end

local function EnsureShuffleCard(parent, isInsideSchematic)
    if not shuffleCard then
        shuffleCard = CreateFrame("Frame", "SalvageCalcShuffleCard", parent, NS.BACKDROP_TEMPLATE)
        shuffleCard:SetHeight(56)
        shuffleCard:SetFrameStrata("HIGH")
        if shuffleCard.SetToplevel then shuffleCard:SetToplevel(true) end
        shuffleCard:EnableMouse(true)

        local hdr = shuffleCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        hdr:SetPoint("TOPLEFT", shuffleCard, "TOPLEFT", 10, -8)
        hdr:SetText("|cff55ccffSalvage|r|cffffd100Calc|r |cff88ffaaCraft Shuffle|r")
        shuffleRefs.hdr = hdr

        local hideBtn = CreateFrame("Button", nil, shuffleCard)
        hideBtn:SetSize(16, 16)
        hideBtn:SetPoint("TOPRIGHT", shuffleCard, "TOPRIGHT", -6, -5)
        local hideTxt = hideBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        hideTxt:SetAllPoints(hideBtn)
        hideTxt:SetText("|cff888888x|r")
        hideBtn:SetScript("OnEnter", function(self)
            hideTxt:SetText("|cffffffffx|r")
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Hide Craft Shuffle", 1, 0.82, 0)
            GameTooltip:AddLine("Re-enable anytime in Appearance (/sc options) or with /sc shuffle.", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end)
        hideBtn:SetScript("OnLeave", function()
            hideTxt:SetText("|cff888888x|r")
            if GameTooltip then GameTooltip:Hide() end
        end)
        hideBtn:SetScript("OnClick", function()
            local db = GetDB()
            db.enableCraftShuffle = false
            shuffleCard:Hide()
            if type(NS.RefreshOptionsUI) == "function" then
                NS.RefreshOptionsUI()
            end
            NS.PrintMsg("Craft Shuffle hidden — re-enable in Appearance (/sc options) or /sc shuffle.")
        end)

        local line1 = shuffleCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line1:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -4)
        line1:SetJustifyH("LEFT")
        shuffleRefs.line1 = line1

        local line2 = shuffleCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line2:SetPoint("TOPLEFT", line1, "BOTTOMLEFT", 0, -3)
        line2:SetJustifyH("LEFT")
        shuffleRefs.line2 = line2

        shuffleCard:SetScript("OnEnter", function(self)
            if not GameTooltip or not self.details then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Craft Shuffle Breakdown", 1, 0.82, 0)
            for _, r in ipairs(self.details) do
                local tag = r.src == "vendor" and " |cff88ccff[V]|r"
                    or (r.src == "override" and " |cff55ccff[O]|r"
                    or (r.src == "none" and " |cffff6666[?]|r" or ""))
                GameTooltip:AddDoubleLine(
                    string.format("%dx %s", r.count, r.name),
                    (r.unit > 0 and NS.FormatMoney(r.unit * r.count) or "|cff888888N/A|r") .. tag,
                    0.9, 0.9, 0.9, 1, 1, 1
                )
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Visit a vendor once to cache thread/vial/flux prices automatically.", 0.70, 0.82, 1.0, true)
            GameTooltip:Show()
        end)
        shuffleCard:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        shuffleCard:Hide()
    end

    ApplyShuffleCardStyle(shuffleCard, isInsideSchematic)
    shuffleCard:SetParent(parent)
    shuffleCard:SetFrameStrata("HIGH")
    shuffleCard:SetFrameLevel((parent:GetFrameLevel() or 1) + 10)
    shuffleCard:ClearAllPoints()
    if isInsideSchematic then
        -- Sit neatly inside SchematicForm with extra breathing room above "Track Recipe"
        shuffleCard:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 12, 46)
        shuffleCard:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -12, 46)
        shuffleCard:SetHeight(56)
    else
        shuffleCard:SetSize(330, 56)
        shuffleCard:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, -2)
    end
    return shuffleCard
end

local function RenderShuffleCard(parent, itemLink, numMade, details, craftCost, missingCount, isInsideSchematic)
    if type(itemLink) ~= "string" then
        if shuffleCard then shuffleCard:Hide() end
        return
    end
    local itemID = tonumber(itemLink:match("item:(%d+)"))
    local name, _, quality, baseIlvl, _, _, _, _, _, _, sellPrice, classID = NS.SafeGetItemInfo(itemLink)
    if classID == nil then
        local _, _, _, _, _, instClassID = NS.SafeGetItemInfoInstant(itemLink)
        classID = instClassID
    end
    if quality ~= 2 and quality ~= 3 and quality ~= 4 then
        if shuffleCard then shuffleCard:Hide() end
        return
    end
    if classID ~= 2 and classID ~= 4 then
        if shuffleCard then shuffleCard:Hide() end
        return
    end
    if NS.IsItemNonDisenchantable and NS.IsItemNonDisenchantable(itemLink, itemID, name, sellPrice, false) then
        if shuffleCard then shuffleCard:Hide() end
        return
    end

    local ilvl = NS.SafeGetDetailedItemLevel(itemLink, baseIlvl) or baseIlvl or 0
    local isWeapon = (classID == 2)
    local model = NS.GetDisenchantValuation and NS.GetDisenchantValuation(quality, ilvl, isWeapon)
    if not model or not model.breakEven or model.breakEven <= 0 then
        if shuffleCard then shuffleCard:Hide() end
        return
    end

    local deNet = math.floor(model.breakEven * (numMade or 1) + 0.5)
    local card = EnsureShuffleCard(parent, isInsideSchematic)
    card.details = details
    local costStr = (missingCount > 0) and (NS.FormatMoney(craftCost) .. "|cffffaa33*|r") or NS.FormatMoney(craftCost)
    shuffleRefs.line1:SetText(string.format("Craft: %s   |   DE Net (-5%%): %s", costStr, NS.FormatMoney(deNet)))
    if craftCost > 0 and missingCount == 0 then
        local profit = deNet - craftCost
        local roi = (profit / craftCost) * 100
        local col = profit >= 0 and "|cff40ff40" or "|cffff5555"
        local sign = profit >= 0 and "+" or "-"
        shuffleRefs.line2:SetText(string.format("Shuffle Profit: %s%s%s (%+.1f%%)|r  |cff888888(hover for mats)|r",
            col, sign, NS.FormatMoney(math.abs(profit)), roi))
    elseif missingCount > 0 then
        shuffleRefs.line2:SetText(string.format("|cffffaa33Missing %d reagent price(s) — hover for details|r", missingCount))
    else
        shuffleRefs.line2:SetText("|cff888888No reagent pricing available yet|r")
    end
    card:Show()
end

local function UpdateModernProfessionsShuffle(recipeID)
    local pf = _G.ProfessionsFrame
    if not pf or not pf:IsShown() or type(C_TradeSkillUI) ~= "table" then
        if shuffleCard then shuffleCard:Hide() end
        return false
    end
    if not recipeID and pf.CraftingPage and pf.CraftingPage.SchematicForm and type(pf.CraftingPage.SchematicForm.GetRecipeInfo) == "function" then
        local okRI, rInfo = pcall(pf.CraftingPage.SchematicForm.GetRecipeInfo, pf.CraftingPage.SchematicForm)
        if okRI and type(rInfo) == "table" then
            recipeID = rInfo.recipeID
        end
    end
    if not recipeID and pf.CraftingPage and type(pf.CraftingPage.GetCurrentRecipeID) == "function" then
        local okID, id = pcall(pf.CraftingPage.GetCurrentRecipeID, pf.CraftingPage)
        if okID then recipeID = id end
    end
    if not recipeID or type(C_TradeSkillUI.GetRecipeSchematic) ~= "function" then
        if shuffleCard then shuffleCard:Hide() end
        return true
    end

    local okSch, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if not okSch or type(schematic) ~= "table" then
        if shuffleCard then shuffleCard:Hide() end
        return true
    end

    local itemLink = nil
    if type(C_TradeSkillUI.GetRecipeOutputItemData) == "function" then
        local okOut, outData = pcall(C_TradeSkillUI.GetRecipeOutputItemData, recipeID)
        if okOut and type(outData) == "table" then
            itemLink = outData.hyperlink or (outData.itemID and ("item:" .. tostring(outData.itemID)))
        end
    end
    if not itemLink and schematic.outputItemID then
        local _, l = NS.SafeGetItemInfo(schematic.outputItemID)
        itemLink = l or ("item:" .. tostring(schematic.outputItemID))
    end
    if not itemLink then
        if shuffleCard then shuffleCard:Hide() end
        return true
    end

    local numMade = 1
    if type(schematic.quantityMin) == "number" and schematic.quantityMin > 0 then
        local qMax = (type(schematic.quantityMax) == "number" and schematic.quantityMax >= schematic.quantityMin) and schematic.quantityMax or schematic.quantityMin
        numMade = (schematic.quantityMin + qMax) / 2
    end

    local craftCost = 0
    local missingCount = 0
    local details = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        if type(slot) == "table" and slot.required ~= false and type(slot.reagents) == "table" and #slot.reagents > 0 then
            local rID = slot.reagents[1].itemID
            local cnt = (type(slot.quantityRequired) == "number" and slot.quantityRequired > 0) and slot.quantityRequired or 1
            local rName = rID and (select(1, NS.SafeGetItemInfo(rID)) or ("Item #" .. tostring(rID))) or "Reagent"
            local unit, src = 0, "none"
            if rID then
                unit, src = GetReagentPrice(rID)
            end
            if unit > 0 then
                craftCost = craftCost + unit * cnt
            else
                missingCount = missingCount + 1
            end
            table.insert(details, { name = rName, count = cnt, unit = unit, src = src })
        end
    end

    local targetParent = (pf.CraftingPage and pf.CraftingPage.SchematicForm) or pf
    local isInside = (targetParent ~= pf)
    RenderShuffleCard(targetParent, itemLink, numMade, details, craftCost, missingCount, isInside)
    return true
end

local function UpdateCraftShuffleOverlay(modernRecipeID)
    local db = GetDB()
    if db.enableCraftShuffle == false then
        if shuffleCard then shuffleCard:Hide() end
        return
    end
    -- Modern ProfessionsFrame (WoW Forever 16001)
    if _G.ProfessionsFrame and _G.ProfessionsFrame:IsShown() then
        UpdateModernProfessionsShuffle(modernRecipeID)
        return
    end
    -- Legacy TradeSkillFrame fallback
    local tsFrame = _G.TradeSkillFrame
    if not tsFrame or not tsFrame:IsShown() or type(GetTradeSkillSelectionIndex) ~= "function" then
        if shuffleCard then shuffleCard:Hide() end
        return
    end

    local okSel, idx = pcall(GetTradeSkillSelectionIndex)
    if not okSel or not idx or idx <= 0 then
        if shuffleCard then shuffleCard:Hide() end
        return
    end

    local okLink, itemLink = pcall(GetTradeSkillItemLink, idx)
    if not okLink or type(itemLink) ~= "string" then
        if shuffleCard then shuffleCard:Hide() end
        return
    end

    local numMade = 1
    if type(GetTradeSkillNumMade) == "function" then
        local okM, minMade, maxMade = pcall(GetTradeSkillNumMade, idx)
        if okM and type(minMade) == "number" and minMade > 0 then
            numMade = (type(maxMade) == "number" and maxMade >= minMade) and ((minMade + maxMade) / 2) or minMade
        end
    end

    local craftCost = 0
    local missingCount = 0
    local details = {}
    local okNumR, numReagents = pcall(GetTradeSkillNumReagents, idx)
    if okNumR and type(numReagents) == "number" then
        for r = 1, numReagents do
            local okRI, rName, _, rCount = pcall(GetTradeSkillReagentInfo, idx, r)
            local okRL, rLink = pcall(GetTradeSkillReagentItemLink, idx, r)
            local rID = (okRL and type(rLink) == "string") and tonumber(rLink:match("item:(%d+)")) or nil
            local cnt = (okRI and type(rCount) == "number" and rCount > 0) and rCount or 1
            local unit, src = 0, "none"
            if rID then
                unit, src = GetReagentPrice(rID)
            end
            if unit > 0 then
                craftCost = craftCost + unit * cnt
            else
                missingCount = missingCount + 1
            end
            table.insert(details, {
                name = (okRI and rName) or ("Item #" .. tostring(rID or "?")),
                count = cnt,
                unit = unit,
                src = src,
            })
        end
    end

    RenderShuffleCard(tsFrame, itemLink, numMade, details, craftCost, missingCount)
end

local function HookModernProfessionsUI(frame)
    if frame._scProfHooked then return end
    local pf = _G.ProfessionsFrame
    if not pf or not pf.CraftingPage or not pf.CraftingPage.SchematicForm then return end
    frame._scProfHooked = true
    local sf = pf.CraftingPage.SchematicForm
    if type(sf.Init) == "function" then
        pcall(hooksecurefunc, sf, "Init", function(_, recipeInfo)
            local rID = type(recipeInfo) == "table" and recipeInfo.recipeID or nil
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.02, function() UpdateCraftShuffleOverlay(rID) end)
            else
                UpdateCraftShuffleOverlay(rID)
            end
        end)
    end
    pf:HookScript("OnHide", function()
        if shuffleCard then shuffleCard:Hide() end
    end)
    pf:HookScript("OnShow", function()
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.05, function() UpdateCraftShuffleOverlay() end)
        else
            UpdateCraftShuffleOverlay()
        end
    end)
end

local extrasEventFrame = CreateFrame("Frame")
NS.SafeRegisterEvent(extrasEventFrame, "MERCHANT_SHOW")
NS.SafeRegisterEvent(extrasEventFrame, "TRADE_SKILL_SHOW")
NS.SafeRegisterEvent(extrasEventFrame, "TRADE_SKILL_UPDATE")
NS.SafeRegisterEvent(extrasEventFrame, "TRADE_SKILL_CLOSE")
NS.SafeRegisterEvent(extrasEventFrame, "TRADE_SKILL_LIST_UPDATE")
NS.SafeRegisterEvent(extrasEventFrame, "TRADE_SKILL_DATA_SOURCE_CHANGED")
NS.SafeRegisterEvent(extrasEventFrame, "ADDON_LOADED")
extrasEventFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "MERCHANT_SHOW" then
        CacheMerchantPrices()
    elseif event == "ADDON_LOADED" and arg1 == "Blizzard_Professions" then
        HookModernProfessionsUI(self)
    elseif event == "TRADE_SKILL_CLOSE" then
        if shuffleCard then shuffleCard:Hide() end
    else
        HookModernProfessionsUI(self)
        if not self._tsHooked and type(TradeSkillFrame_SetSelection) == "function" then
            self._tsHooked = true
            pcall(hooksecurefunc, "TradeSkillFrame_SetSelection", function()
                UpdateCraftShuffleOverlay()
            end)
        end
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.05, function() UpdateCraftShuffleOverlay() end)
        else
            UpdateCraftShuffleOverlay()
        end
    end
end)
HookModernProfessionsUI(extrasEventFrame)

NS.UpdateCraftShuffleOverlay = UpdateCraftShuffleOverlay

-------------------------------------------------------------------------------
-- Blacklist Manager Window (/sc blacklist)
-------------------------------------------------------------------------------
local BL_WIDTH = 420
local BL_HEIGHT = 340
local blFrame = nil
local blRows = {}
local blRefs = {}

local function CollectBlacklistEntries()
    local db = GetDB()
    local entries = {}
    if type(db.deBlacklist) ~= "table" then return entries end
    for itemID, flag in pairs(db.deBlacklist) do
        if flag and type(itemID) == "number" then
            local name, link, quality, _, _, _, _, _, _, icon = NS.SafeGetItemInfo(itemID)
            if not name and type(NS.SafeRequestLoadItemDataByID) == "function" then
                NS.SafeRequestLoadItemDataByID(itemID)
            end
            table.insert(entries, {
                itemID = itemID,
                name = name or ("Item #" .. tostring(itemID)),
                link = link or ("item:" .. tostring(itemID)),
                quality = quality,
                icon = icon or NS.SafeGetItemIcon(itemID) or NS.FALLBACK_ICON,
            })
        end
    end
    table.sort(entries, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.itemID < b.itemID
    end)
    return entries
end

local function RefreshBlacklistUI()
    if not blFrame or not blFrame:IsShown() then return end
    local entries = CollectBlacklistEntries()
    local sc = blRefs.scrollChild
    local rowH = 24
    local contentW = math.max(260, (blRefs.scrollFrame and blRefs.scrollFrame:GetWidth() or (BL_WIDTH - 46)) - 4)
    sc:SetWidth(contentW)

    for i, e in ipairs(entries) do
        local row = blRows[i]
        if not row then
            row = CreateFrame("Frame", nil, sc)
            row:SetHeight(rowH)
            row:EnableMouse(true)

            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(row)
            row.bg = bg

            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(18, 18)
            icon:SetPoint("LEFT", row, "LEFT", 6, 0)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.icon = icon

            local remBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            remBtn:SetSize(64, 18)
            remBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            remBtn:SetText("Remove")
            remBtn:SetScript("OnClick", function(self)
                local entry = self:GetParent().entry
                if not entry then return end
                local db = GetDB()
                if type(db.deBlacklist) == "table" then
                    db.deBlacklist[entry.itemID] = nil
                end
                NS.PrintMsg(string.format("Removed |cffffd100%s|r (ID %d) from blacklist.", entry.name, entry.itemID))
                if type(NS.NotifyBlacklistChanged) == "function" then
                    NS.NotifyBlacklistChanged()
                else
                    if type(NS.RefreshDEQueueUI) == "function" then
                        NS.RefreshDEQueueUI()
                    end
                    RefreshBlacklistUI()
                end
            end)
            row.remBtn = remBtn

            local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            nameText:SetPoint("RIGHT", remBtn, "LEFT", -8, 0)
            nameText:SetJustifyH("LEFT")
            if nameText.SetWordWrap then nameText:SetWordWrap(false) end
            if nameText.SetMaxLines then nameText:SetMaxLines(1) end
            row.nameText = nameText

            row:SetScript("OnEnter", function(self)
                if GameTooltip and self.entry then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    if self.entry.link and type(GameTooltip.SetHyperlink) == "function" then
                        pcall(GameTooltip.SetHyperlink, GameTooltip, self.entry.link)
                    else
                        GameTooltip:SetText(self.entry.name, 1, 0.82, 0)
                    end
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddDoubleLine("Item ID:", tostring(self.entry.itemID), 0.7, 0.7, 0.7, 1, 1, 1)
                    GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

            blRows[i] = row
        end

        row.entry = e
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, -(i - 1) * rowH)
        row:SetPoint("TOPRIGHT", sc, "TOPRIGHT", 0, -(i - 1) * rowH)
        if i % 2 == 0 then
            NS.SafeSetColorTexture(row.bg, 0.12, 0.14, 0.19, 0.48)
        else
            NS.SafeSetColorTexture(row.bg, 0.08, 0.09, 0.13, 0.28)
        end
        row.icon:SetTexture(e.icon or NS.FALLBACK_ICON)
        row.nameText:SetText(string.format("%s |cff888888(%d)|r", e.name, e.itemID))
        row:Show()
    end

    for i = #entries + 1, #blRows do
        blRows[i]:Hide()
    end
    sc:SetHeight(math.max(1, #entries * rowH))

    if blRefs.emptyText then
        if #entries == 0 then
            blRefs.emptyText:Show()
        else
            blRefs.emptyText:Hide()
        end
    end
    if blRefs.countText then
        blRefs.countText:SetText(string.format("Blacklisted: |cffffffff%d|r item(s)", #entries))
    end
    if blRefs.clearAllBtn then
        if #entries > 0 then
            blRefs.clearAllBtn:Enable()
        else
            blRefs.clearAllBtn:Disable()
        end
    end
end

local function CreateBlacklistFrame()
    if blFrame then return blFrame end
    local db = GetDB()

    blFrame = CreateFrame("Frame", "SalvageCalcBlacklistFrame", UIParent, NS.BACKDROP_TEMPLATE)
    blFrame:SetSize(BL_WIDTH, BL_HEIGHT)
    blFrame:SetScale(db.uiScale or 1.0)
    blFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    blFrame:SetFrameStrata("HIGH")
    if blFrame.SetToplevel then blFrame:SetToplevel(true) end
    blFrame:SetMovable(true)
    blFrame:EnableMouse(true)
    blFrame:RegisterForDrag("LeftButton")
    blFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    blFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    blFrame:SetClampedToScreen(true)
    NS.ApplyBackdrop(blFrame, 0.96, 0.30, 0.36, 0.48)
    tinsert(UISpecialFrames, "SalvageCalcBlacklistFrame")

    local icon = blFrame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", blFrame, "TOPLEFT", 12, -10)
    icon:SetTexture("Interface\\AddOns\\SalvageCalc\\icon")
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)

    local title = blFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    title:SetText("|cff55ccffSalvage|r|cffffd100Calc|r |cffff8866Blacklist|r")

    local closeBtn = CreateFrame("Button", nil, blFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", blFrame, "TOPRIGHT", -4, -4)

    if type(NS.CreateMainButton) == "function" then
        NS.CreateMainButton(blFrame, closeBtn, -4)
    end

    local hint = blFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", blFrame, "TOPLEFT", 14, -36)
    hint:SetText("Items blacklisted from DE Queue or Shift+Click Skip in Buy Queue.")

    local listBox = CreateFrame("Frame", nil, blFrame, NS.BACKDROP_TEMPLATE)
    listBox:SetPoint("TOPLEFT", blFrame, "TOPLEFT", 12, -56)
    listBox:SetPoint("BOTTOMRIGHT", blFrame, "BOTTOMRIGHT", -12, 40)
    NS.ApplyBackdrop(listBox, 0.55, 0.25, 0.30, 0.40)

    local sf = CreateFrame("ScrollFrame", "SalvageCalcBlacklistScroll", listBox, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", listBox, "TOPLEFT", 4, -6)
    sf:SetPoint("BOTTOMRIGHT", listBox, "BOTTOMRIGHT", -26, 6)
    local sc = CreateFrame("Frame", nil, sf)
    sc:SetSize(BL_WIDTH - 56, 1)
    sf:SetScrollChild(sc)
    blRefs.scrollFrame = sf
    blRefs.scrollChild = sc

    local emptyText = listBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER", listBox, "CENTER", 0, 0)
    emptyText:SetText("No blacklisted items.")
    blRefs.emptyText = emptyText

    local countText = blFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    countText:SetPoint("BOTTOMLEFT", blFrame, "BOTTOMLEFT", 14, 15)
    blRefs.countText = countText

    local clearAllBtn = CreateFrame("Button", nil, blFrame, "UIPanelButtonTemplate")
    clearAllBtn:SetSize(92, 22)
    clearAllBtn:SetPoint("BOTTOMRIGHT", blFrame, "BOTTOMRIGHT", -18, 10)
    clearAllBtn:SetText("Clear All")
    clearAllBtn:SetScript("OnClick", function()
        local d = GetDB()
        d.deBlacklist = {}
        NS.PrintMsg("Cleared all blacklisted items.")
        if type(NS.NotifyBlacklistChanged) == "function" then
            NS.NotifyBlacklistChanged()
        else
            if type(NS.RefreshDEQueueUI) == "function" then
                NS.RefreshDEQueueUI()
            end
            RefreshBlacklistUI()
        end
    end)
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(clearAllBtn, "Clear All Blacklisted Items", {
            "Removes every item from the permanent blacklist at once.",
            "Any matching deals currently scanned in Buy Queue will reappear immediately."
        })
    end
    blRefs.clearAllBtn = clearAllBtn

    blFrame:SetScript("OnShow", RefreshBlacklistUI)
    blFrame:Hide()
    if type(NS.MakeWindowResizable) == "function" then
        NS.MakeWindowResizable(blFrame, "blacklist", 320, 200, 720, 620, function()
            RefreshBlacklistUI()
        end)
    end
    return blFrame
end

local function ToggleBlacklistFrame(forceState)
    local f = CreateBlacklistFrame()
    if forceState == true then
        f:Show()
    elseif forceState == false then
        f:Hide()
    elseif f:IsShown() then
        f:Hide()
    else
        f:Show()
    end
end

NS.ToggleBlacklistFrame = ToggleBlacklistFrame
NS.RefreshBlacklistUI = RefreshBlacklistUI

-------------------------------------------------------------------------------
-- What's New / Changelog Popup (auto-shows once per version update, /sc news)
-------------------------------------------------------------------------------
local CL_WIDTH = 500
local CL_HEIGHT = 400
local clFrame = nil

local WHATS_NEW_TEXT = table.concat({
    "|cffffd100v1.8.4 — TSM Price Source & Keybinding Polish|r",
    "• |cff40ff40TradeSkillMaster (TSM) Prices:|r Added a |cffffffffPrice Source|r selector in |cffffffffAppearance|r (/sc options) cycling |cffffffffAuto (Auctionator -> TSM)|r, |cffffffffAuctionator Only|r, |cffffffffTSM: DBMarket|r, and |cffffffffTSM: DBMinBuyout|r — works with or without Auctionator!",
    "• |cff40ff40FIX — 'ilvl Other (Qty 0)' on Fast DEs:|r Added pre-cast target item caching (|cffffffffUNIT_SPELLCAST_SENT|r) and extended unresolved wait before finalizing so rapid/laggy disenchants never fall into |cffffffffilvl Other|r with Qty 0!",
    "• |cff40ff40Key Bindings:|r Shortened |cffffffffDisenchant Next (DE Queue)|r to |cffffffffDisenchant Next|r so all 6 SalvageCalc bindings fit cleanly without truncation under |cffffffffOptions -> Key Bindings -> AddOns -> SalvageCalc|r.",
    "",
    "|cffffd100v1.8.3 — Buy Queue Keybind|r",
    "• |cff40ff40Buy Next Keybind:|r Added a |cffffffffBind Key|r button inside |cffffffffBuy Queue|r (next to Unhide) and a native WoW binding under |cffffffffKey Bindings -> AddOns -> SalvageCalc|r so you can buy deals with any key without toggling mouse-wheel Watch mode!",
    "",
    "|cffffd100v1.8.2 — Accurate Bracket Attribution & Reset Sync|r",
    "• |cff40ff40FIX — Bag-Diff Gear Detection:|r Now matches destroyed items by total |cffffffffitemID|r count delta + target spell name + Weapon/Armor quality (immune to bag sorting/swapping), fixing wrong brackets and missed buy-cost matching in Dashboard!",
    "• |cff40ff40FIX — Profit by Bracket:|r Loot is now buffered until the exact disenchanted item is resolved from bags instead of guessing the top item in DE Queue, keeping loot, spent cost, and Learned EV in the exact right bracket.",
    "• |cff40ff40FIX — Reset Sync:|r Resetting Session/Lifetime in either |cffffffffDashboard|r or |cffffffffDE Queue|r now also resets |cffffffffBuy Queue|r session counters (and clears pending buy costs on Shift+Reset Lifetime).",
    "",
    "|cffffd100v1.8.1 — Grouped DE History View|r",
    "• |cff40ff40View: Log / Grouped:|r Toggle inside |cffffffffDE Queue -> Session / Lifetime|r to merge identical base items by |cffffffffitemID|r (including random suffixes like |cffffffffof the Bear|r / |cffffffffof Agility|r). Click any grouped |cffffd100[+]|r row to expand/collapse every individual disenchant and its exact materials!",
    "",
    "|cffffd100v1.8.0 — Learned / Empirical EV Mode|r",
    "• |cff40ff40Use Learned EV (/sc learned):|r Tracks your disenchant yields separately by |cffffffffQuality + Armor/Weapon + ilvl bracket|r so Armor & Weapons never mix, and feeds them back into EV predictions once a bracket reaches your minimum sample size (default |cffffffff25 DEs|r).",
    "• Active Learned EV brackets show a cyan |cff55ccff*|r and list your observed yields per DE on hover. Enable anytime in |cffffffffAppearance|r (/sc options) or with |cffffffff/sc learned|r.",
    "• Fixed a Dashboard bug where Weapon |cffffffffevNet|r wasn't using the Weapon drop table when logging.",
    "",
    "|cffffd100v1.7.2 — Lock All Prices & g/s/c Overrides|r",
    "• |cff40ff40Lock All Button:|r Added |cffffffffLock All|r next to |cffffffffReset All|r in Material Prices to snapshot all current live Auctionator prices into locked overrides — perfect before visiting the Neutral AH!",
    "• |cff40ff40Flexible Override Format:|r Override boxes now accept both decimal silver (|cffffffff149.23|r) and gold/silver/copper (|cffffffff1g 49s 23c|r).",
    "",
    "|cffffd100v1.7.1 — Buy Queue Throttle-Stall Fix|r",
    "• |cff40ff40Throttle-Stall Safeguard:|r Buy Queue scans now time out cleanly (~7s) if Blizzard's AH throttle stays busy instead of hanging forever at Checking X / Y items.",
    "• Fixed a minor index skip when yielding during a purchase.",
    "",
    "|cffffd100v1.7.0 — Bid-Only Auctions, Themes, What's New & Tooltips|r",
    "• |cff40ff40Inc. Bids & Sort: Time:|r Optional |cffffffffInc. Bids|r toggle in Buy Queue for bid-only auctions (tagged |cff55ccff[BID]|r, skips your own high bids, shows Time Left, doesn't count bids as bought until won) + |cffffffffSort: Time|r (Short first!).",
    "• |cff40ff404 New Theme Presets:|r Frost Sapphire, Void Amethyst, Emerald Grove & Bronze Copper (now a clean 3x3 grid in Appearance).",
    "• |cff40ff40What's New Popup:|r Automatically shows highlights once after each update (re-open anytime via |cffffffff/sc news|r or Appearance -> What's New).",
    "• |cff40ff40Detailed Hover Tooltips:|r Every button, tab, checkbox, and filter across Main, Buy Queue, DE Queue, Dashboard, Radar, Blacklist, and Appearance now explains exactly what it does for new players.",
    "",
    "|cffffd100v1.6.0 — 10K Downloads Edition|r",
    "• |cff55ccffBracket Radar|r (|cffffffff/sc radar|r): Ranks Armor, Weapons & Rare brackets by live margin with type-specific Search.",
    "• |cff55ccffCraft Shuffle|r (|cffffffff/sc shuffle|r): Live Craft Cost -> DE Net -> Profit inside your Professions window (with optional Use Theme toggle).",
    "• |cff55ccffBuy Queue:|r Added |cffffffffMin %|r (ROI) filter, |cffffffffSafe Mode|r, |cffffffffShift+Click Skip|r permanent blacklist, and |cffffffffUnhide|r.",
    "• |cff55ccffBlacklist Manager|r (|cffffffff/sc blacklist|r): View & remove individual banned items with live 3-way sync.",
    "• |cff55ccffOutlier Guard:|r Flags manipulated live AH essences (>1.6x Greater/Lesser ratio) with a gold |cffffaa00!|r.",
    "• |cff55ccffDashboard Export:|r Movable/resizable modal with a 2-line Discord/Guild summary.",
    "• |cff55ccffMain Nav Button:|r Quick-nav |cffffffffMain|r button added to every separate window.",
    "",
    "|cffffd100v1.5.5 – v1.5.7 Highlights|r",
    "• Locale-independent |cffffffffArcane Salvager|r buff check via Spell ID (|cffffffff1283701|r).",
    "• Hard-blocked crafted WoW Forever wands by Item ID across all languages.",
    "• Safer |cffffffffSafe Mode|r floor: uses min(Dust, Essence) for both Armor and Weapons.",
    "",
    "|cff88ccffQuick Tip:|r Hover any button or checkbox for a detailed explanation!",
}, "\n")

local function MarkVersionSeen()
    local db = GetDB()
    if NS.ADDON_VERSION then
        db.lastSeenVersion = NS.ADDON_VERSION
    end
end

local function CreateChangelogFrame()
    if clFrame then return clFrame end
    local db = GetDB()

    clFrame = CreateFrame("Frame", "SalvageCalcChangelogFrame", UIParent, NS.BACKDROP_TEMPLATE)
    clFrame:SetSize(CL_WIDTH, CL_HEIGHT)
    clFrame:SetScale(db.uiScale or 1.0)
    clFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    clFrame:SetFrameStrata("DIALOG")
    if clFrame.SetToplevel then clFrame:SetToplevel(true) end
    clFrame:SetMovable(true)
    clFrame:EnableMouse(true)
    clFrame:RegisterForDrag("LeftButton")
    clFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    clFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    clFrame:SetClampedToScreen(true)
    NS.ApplyBackdrop(clFrame, 0.96, 0.30, 0.36, 0.48)
    tinsert(UISpecialFrames, "SalvageCalcChangelogFrame")

    local icon = clFrame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(22, 22)
    icon:SetPoint("TOPLEFT", clFrame, "TOPLEFT", 14, -10)
    icon:SetTexture("Interface\\AddOns\\SalvageCalc\\icon")
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)

    local title = clFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    title:SetText(string.format("|cff55ccffSalvage|r|cffffd100Calc|r |cffffffffWhat's New in v%s|r", tostring(NS.ADDON_VERSION or "")))

    local closeBtn = CreateFrame("Button", nil, clFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", clFrame, "TOPRIGHT", -4, -4)

    local box = CreateFrame("Frame", nil, clFrame, NS.BACKDROP_TEMPLATE)
    box:SetPoint("TOPLEFT", clFrame, "TOPLEFT", 12, -40)
    box:SetPoint("BOTTOMRIGHT", clFrame, "BOTTOMRIGHT", -12, 42)
    NS.ApplyBackdrop(box, 0.55, 0.25, 0.30, 0.40)

    local sf = CreateFrame("ScrollFrame", "SalvageCalcChangelogScroll", box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", box, "TOPLEFT", 10, -10)
    sf:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -28, 10)
    local sc = CreateFrame("Frame", nil, sf)
    sc:SetSize(CL_WIDTH - 64, 1)
    sf:SetScrollChild(sc)

    local body = sc:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    body:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, 0)
    body:SetWidth(CL_WIDTH - 68)
    body:SetJustifyH("LEFT")
    body:SetText(WHATS_NEW_TEXT)

    local function LayoutBody(w)
        local textW = math.max(240, (w or clFrame:GetWidth() or CL_WIDTH) - 68)
        sc:SetWidth(textW)
        body:SetWidth(textW)
        sc:SetHeight(math.max(200, (body:GetStringHeight() or 320) + 20))
    end
    LayoutBody(CL_WIDTH)

    local autoCheck = CreateFrame("CheckButton", nil, clFrame, "UICheckButtonTemplate")
    autoCheck:SetSize(22, 22)
    autoCheck:SetPoint("BOTTOMLEFT", clFrame, "BOTTOMLEFT", 12, 11)
    autoCheck:SetChecked(db.showChangelogPopup ~= false)
    autoCheck:SetScript("OnClick", function(self)
        local d = GetDB()
        d.showChangelogPopup = self:GetChecked() and true or false
    end)
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(autoCheck, "Show Automatically on Updates", {
            "When checked, this What's New popup opens once after updating SalvageCalc to a new version.",
            "You can always reopen it with /sc news or Appearance -> What's New."
        })
    end

    local autoLbl = clFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    autoLbl:SetPoint("LEFT", autoCheck, "RIGHT", 2, 0)
    autoLbl:SetText("Show automatically after addon updates")

    local okBtn = CreateFrame("Button", nil, clFrame, "UIPanelButtonTemplate")
    okBtn:SetSize(96, 24)
    okBtn:SetPoint("BOTTOMRIGHT", clFrame, "BOTTOMRIGHT", -16, 10)
    okBtn:SetText("Got It!")
    okBtn:SetScript("OnClick", function()
        MarkVersionSeen()
        clFrame:Hide()
    end)

    clFrame:SetScript("OnShow", function()
        local d = GetDB()
        autoCheck:SetChecked(d.showChangelogPopup ~= false)
        LayoutBody(clFrame:GetWidth())
    end)
    clFrame:SetScript("OnHide", MarkVersionSeen)
    clFrame:Hide()
    if type(NS.MakeWindowResizable) == "function" then
        NS.MakeWindowResizable(clFrame, "changelog", 380, 260, 820, 660, function(w)
            LayoutBody(w)
        end)
    end
    return clFrame
end

local function ToggleChangelogFrame(forceState)
    local f = CreateChangelogFrame()
    if forceState == true then
        f:Show()
    elseif forceState == false then
        f:Hide()
    elseif f:IsShown() then
        f:Hide()
    else
        f:Show()
    end
end

NS.ToggleChangelogFrame = ToggleChangelogFrame

local changelogEventFrame = CreateFrame("Frame")
NS.SafeRegisterEvent(changelogEventFrame, "PLAYER_ENTERING_WORLD")
changelogEventFrame:SetScript("OnEvent", function(self)
    if self._scChecked then return end
    self._scChecked = true
    local function CheckAndShow()
        local db = GetDB()
        if type(db.showChangelogPopup) ~= "boolean" then
            db.showChangelogPopup = true
        end
        if db.showChangelogPopup and NS.ADDON_VERSION and db.lastSeenVersion ~= NS.ADDON_VERSION then
            ToggleChangelogFrame(true)
        end
    end
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(1.5, CheckAndShow)
    else
        CheckAndShow()
    end
end)
