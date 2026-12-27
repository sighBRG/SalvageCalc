local ADDON_NAME, NS = ...
if type(NS) ~= "table" then return end

-------------------------------------------------------------------------------
-- State & Defaults
-------------------------------------------------------------------------------
local BUY_WIDTH = 544
local BUY_HEIGHT = 516

local buyFrame
local buyRefs = {}
local buyRowPool = {}
local bracketToggleBtns = {}
local wheelOwnerFrame = CreateFrame("Frame", "SalvageCalcWheelOwner")

local buyQueue = {}            -- active filtered/sorted array of deal entries
local scannedDeals = {}        -- master list from last scan for instant live re-filtering
local skippedKeys = {}         -- [uniqueKey] = true (session skipped)
local boughtKeys = {}          -- [uniqueKey] = true (already bought this session)
local wheelWatchActive = false
local scanState = "idle"       -- "idle" | "browsing" | "fetching" | "legacy_scanning"
local scanToken = 0
local statusOverrideText = nil
local lastScanDone = false
local lastScanChecked = 0
local lastScanProfitSilver = 0

-- Session purchase stats
local sessionBoughtCount = 0
local sessionSpentCopper = 0
local sessionEstProfitCopper = 0
local pendingPurchase = nil
local pendingPurchaseSeq = 0

-- Modern C_AuctionHouse scan state
local modernCandidates = {}
local modernCandidateIdx = 0
local modernCandidateGen = 0
local modernBrowseGen = 0
local modernWaitingThrottle = false
local modernThrottleRetries = 0
local modernBrowseMoreCount = 0
local modernFoundSoundPlayed = false

-- Legacy AH scan state
local legacyPage = 0
local legacyTotalPages = 1
local legacyLoadedPage = -1
local legacyPendingPageLoad = nil
local legacyWaitingQuery = false
local legacyScanMinReq = 21
local legacyScanMaxReq = 60

-------------------------------------------------------------------------------
-- Helpers & Safe Wrappers
-------------------------------------------------------------------------------
local function GetDB()
    local db = NS.GetDB()
    if type(db.buyIncludeWeapons) ~= "boolean" then
        db.buyIncludeWeapons = false
    end
    if type(db.buySkipHighRisk) ~= "boolean" then
        db.buySkipHighRisk = false
    end
    if type(db.buyUseSessionCap) ~= "boolean" then
        db.buyUseSessionCap = true
    end
    if type(db.buySessionCap) ~= "number" or db.buySessionCap < 1 then
        db.buySessionCap = NS.SESSION_TARGET or 200
    end
    if type(db.buyGoldReserveGold) ~= "number" or db.buyGoldReserveGold < 0 then
        db.buyGoldReserveGold = 0
    end
    if type(db.buyMinRoiPct) ~= "number" or db.buyMinRoiPct < 0 then
        db.buyMinRoiPct = 0
    end
    if db.buySortMode ~= "profit" and db.buySortMode ~= "profitPct" and db.buySortMode ~= "price" and db.buySortMode ~= "timeLeft" then
        db.buySortMode = "profit"
    end
    if type(db.buyIncludeBids) ~= "boolean" then
        db.buyIncludeBids = false
    end
    if type(db.buyEnabledBrackets) ~= "table" then
        db.buyEnabledBrackets = {}
    end
    for _, b in ipairs(NS.BRACKETS) do
        if type(db.buyEnabledBrackets[b.id]) ~= "boolean" then
            db.buyEnabledBrackets[b.id] = true
        end
    end
    return db
end

local function HasModernAH()
    return type(C_AuctionHouse) == "table"
        and type(C_AuctionHouse.SendBrowseQuery) == "function"
        and type(C_AuctionHouse.GetBrowseResults) == "function"
        and type(C_AuctionHouse.PlaceBid) == "function"
end

local function HasLegacyAH()
    return type(QueryAuctionItems) == "function"
        and type(GetNumAuctionItems) == "function"
        and type(GetAuctionItemInfo) == "function"
        and type(PlaceAuctionBid) == "function"
end

local function SafePlaySound(soundID)
    if not soundID or type(PlaySound) ~= "function" then return end
    pcall(PlaySound, soundID, "Master")
end

local function PlayFoundSound()
    if type(SOUNDKIT) == "table" then
        SafePlaySound(SOUNDKIT.TELL_MESSAGE or SOUNDKIT.IG_QUEST_LIST_OPEN or SOUNDKIT.READY_CHECK)
    end
end

local function PlayBoughtSound()
    if type(SOUNDKIT) == "table" then
        SafePlaySound(SOUNDKIT.LOOT_WINDOW_COIN_SOUND or SOUNDKIT.MONEY_FRAME_OPEN)
    end
end

local function PlayReadySound()
    if type(SOUNDKIT) == "table" then
        SafePlaySound(SOUNDKIT.READY_CHECK)
    end
end

local function GetCurrentMoney()
    if type(GetMoney) == "function" then
        return GetMoney() or 0
    end
    return 0
end

local function GetGoldReserveCopper()
    local db = GetDB()
    return math.floor((db.buyGoldReserveGold or 0) * 10000 + 0.5)
end

local function GetEffectiveSessionCount()
    local bags, mail = NS.GetSessionCounts()
    -- Items bought this session go straight to mail until collected; include them
    -- alongside cached mail count when mailbox hasn't been refreshed yet
    return bags + mail + sessionBoughtCount
end

local function IsSessionCapReached()
    local db = GetDB()
    if not db.buyUseSessionCap then
        return false
    end
    local cap = math.max(1, math.floor((db.buySessionCap or 200) + 0.5))
    return GetEffectiveSessionCount() >= cap
end

local function IsBracketAllowedForBuy(bracket)
    if not bracket then return false end
    local db = GetDB()
    if db.buySkipHighRisk and bracket.risk == "Yes" then
        return false
    end
    if db.buyEnabledBrackets and db.buyEnabledBrackets[bracket.id] == false then
        return false
    end
    return true
end

local function GetEnabledReqLevelRange()
    local minReq, maxReq = 999, 0
    local count = 0
    for _, b in ipairs(NS.BRACKETS) do
        if IsBracketAllowedForBuy(b) then
            count = count + 1
            if b.minReq < minReq then minReq = b.minReq end
            if b.maxReq > maxReq then maxReq = b.maxReq end
        end
    end
    if count == 0 then
        return nil, nil, 0
    end
    return minReq, maxReq, count
end

local function GetProfitPct(entry)
    if not entry or type(entry.buyoutPrice) ~= "number" or entry.buyoutPrice <= 0 then
        return 0
    end
    return ((entry.profit or 0) / entry.buyoutPrice) * 100
end

local function FormatTimeLeft(band)
    if band == 0 then return "|cffff5555Short (<30m)|r" end
    if band == 1 then return "|cffffaa33Medium (30m-2h)|r" end
    if band == 2 then return "|cffffff66Long (2h-12h)|r" end
    if band == 3 then return "|cff88ff88Very Long (12h-48h)|r" end
    return nil
end

local function SortBuyQueue()
    local db = GetDB()
    if db.buySortMode == "price" then
        table.sort(buyQueue, function(a, b)
            if a.buyoutPrice ~= b.buyoutPrice then return a.buyoutPrice < b.buyoutPrice end
            if a.profit ~= b.profit then return a.profit > b.profit end
            return (a.name or "") < (b.name or "")
        end)
    elseif db.buySortMode == "profitPct" then
        table.sort(buyQueue, function(a, b)
            local pctA = GetProfitPct(a)
            local pctB = GetProfitPct(b)
            if pctA ~= pctB then return pctA > pctB end
            if a.profit ~= b.profit then return a.profit > b.profit end
            if a.buyoutPrice ~= b.buyoutPrice then return a.buyoutPrice < b.buyoutPrice end
            return (a.name or "") < (b.name or "")
        end)
    elseif db.buySortMode == "timeLeft" then
        table.sort(buyQueue, function(a, b)
            local tlA = (type(a.timeLeft) == "number") and a.timeLeft or 9
            local tlB = (type(b.timeLeft) == "number") and b.timeLeft or 9
            if tlA ~= tlB then return tlA < tlB end
            if a.profit ~= b.profit then return a.profit > b.profit end
            if a.buyoutPrice ~= b.buyoutPrice then return a.buyoutPrice < b.buyoutPrice end
            return (a.name or "") < (b.name or "")
        end)
    else
        table.sort(buyQueue, function(a, b)
            if a.profit ~= b.profit then return a.profit > b.profit end
            if a.buyoutPrice ~= b.buyoutPrice then return a.buyoutPrice < b.buyoutPrice end
            return (a.name or "") < (b.name or "")
        end)
    end
end

local function EvaluateDeal(itemRef, itemID, ilvlHint, buyoutPrice, isWeaponHint)
    if type(buyoutPrice) ~= "number" or buyoutPrice <= 0 then
        return nil
    end
    local db = GetDB()
    local queryTarget = itemRef or itemID
    local name, link, quality, baseIlvl, _, _, _, _, equipLoc, icon, sellPrice, classID = NS.SafeGetItemInfo(queryTarget)

    if classID == nil and queryTarget then
        local _, _, _, instantEquipLoc, instantIcon, instantClassID = NS.SafeGetItemInfoInstant(queryTarget)
        classID = instantClassID
        equipLoc = equipLoc or instantEquipLoc
        icon = icon or instantIcon
    end

    local allowRare = db.buyIncludeRare and true or false
    if quality ~= nil and quality ~= 2 and not (allowRare and quality == 3) then
        return nil
    end

    local isWeapon = isWeaponHint
    if classID ~= nil then
        if classID == 4 then
            isWeapon = false
        elseif classID == 2 then
            isWeapon = true
        else
            return nil
        end
    end
    if isWeapon and not db.buyIncludeWeapons then
        return nil
    end
    if equipLoc == "INVTYPE_TABARD" or equipLoc == "INVTYPE_BODY" or equipLoc == "INVTYPE_BAG"
        or equipLoc == "INVTYPE_QUIVER" or equipLoc == "INVTYPE_AMMO" or equipLoc == "INVTYPE_THROWN"
        or equipLoc == "INVTYPE_NON_EQUIP" or equipLoc == "INVTYPE_NON_EQUIP_IGNORE"
    then
        return nil
    end
    local checkID = itemID
    if not checkID and type(queryTarget) == "string" then
        checkID = tonumber(queryTarget:match("item:(%d+)"))
    end
    if checkID and db.deBlacklist and db.deBlacklist[checkID] then
        return nil
    end

    -- Prefer true item level from GetDetailedItemLevelInfo / GetItemInfo because
    -- C_AuctionHouse browse itemKey.itemLevel can report Required Level on WoW 16001
    local ilvl = NS.SafeGetDetailedItemLevel(queryTarget, baseIlvl)
    if not ilvl or ilvl <= 0 then
        ilvl = ilvlHint
    end
    if type(ilvl) ~= "number" or ilvl < 26 or ilvl > 65 then
        return nil
    end

    local bracket = NS.GetBracketForItemLevel(ilvl, false)
    local breakEvenVal, maxBuyoutVal = 0, 0
    if quality == 3 and type(NS.GetDisenchantValuation) == "function" then
        local rareModel = NS.GetDisenchantValuation(3, ilvl, isWeapon)
        if not rareModel or not rareModel.breakEven or rareModel.breakEven <= 0 then
            return nil
        end
        breakEvenVal = rareModel.breakEven
        maxBuyoutVal = breakEvenVal - NS.GetTargetProfitCopper()
    else
        if not IsBracketAllowedForBuy(bracket) then
            return nil
        end

        local values = NS.CalculateBracketValues(bracket, nil, isWeapon)
        if not values or not values.hasAnyPrice then
            return nil
        end
        breakEvenVal = values.breakEven
        maxBuyoutVal = values.maxBuyout
    end

    if buyoutPrice > maxBuyoutVal then
        return nil
    end

    local profit = breakEvenVal - buyoutPrice
    if profit < NS.GetTargetProfitCopper() then
        return nil
    end
    local minRoi = db.buyMinRoiPct or 0
    if minRoi > 0 then
        local roiPct = (profit / buyoutPrice) * 100
        if roiPct < minRoi then
            return nil
        end
    end

    -- Expensive tooltip-based non-DE check only runs on items that actually meet target profit
    if type(NS.IsItemNonDisenchantable) == "function" and NS.IsItemNonDisenchantable(link or queryTarget, itemID, name, sellPrice, true) then
        return nil
    end

    return {
        bracket = bracket,
        isWeapon = isWeapon and true or false,
        ilvl = ilvl,
        name = name or ("Item #" .. tostring(itemID or "?")),
        link = link or itemRef or (itemID and ("item:" .. tostring(itemID)) or nil),
        icon = icon or NS.SafeGetItemIcon(itemID),
        breakEven = breakEvenVal,
        maxBuyout = maxBuyoutVal,
        profit = profit,
    }
end

-------------------------------------------------------------------------------
-- Forward Declarations for UI Updates
-------------------------------------------------------------------------------
local RefreshBuyQueueUI
local UpdateBuyStatusText
local UpdateWatchButtonUI
local UpdateBuyActionButton
local StopScan
local RebuildQueueFromScannedDeals

-------------------------------------------------------------------------------
-- Mouse-Wheel Override Binding Control
-------------------------------------------------------------------------------
local function SetWheelScrollLock(active)
    if buyRefs.scrollFrame and type(buyRefs.scrollFrame.EnableMouseWheel) == "function" then
        buyRefs.scrollFrame:EnableMouseWheel(not active)
    end
    if buyFrame and type(buyFrame.EnableMouseWheel) == "function" then
        buyFrame:EnableMouseWheel(active and true or false)
    end
    if buyFrame and type(buyFrame.SetBackdropBorderColor) == "function" then
        if active then
            buyFrame:SetBackdropBorderColor(0.25, 0.90, 0.45, 0.98)
        else
            buyFrame:SetBackdropBorderColor(0.35, 0.55, 0.78, 0.95)
        end
    end
    if buyRefs.listFrame and type(buyRefs.listFrame.SetBackdropBorderColor) == "function" then
        if active then
            buyRefs.listFrame:SetBackdropBorderColor(0.25, 0.90, 0.45, 0.85)
        else
            buyRefs.listFrame:SetBackdropBorderColor(0.30, 0.36, 0.48, 0.95)
        end
    end
end

local function StopWheelWatch(customStatus)
    wheelWatchActive = false
    if type(ClearOverrideBindings) == "function" then
        pcall(ClearOverrideBindings, wheelOwnerFrame)
    end
    SetWheelScrollLock(false)
    if customStatus ~= nil then
        statusOverrideText = customStatus
    else
        statusOverrideText = nil
    end
    if RefreshBuyQueueUI then
        RefreshBuyQueueUI()
    else
        if UpdateWatchButtonUI then UpdateWatchButtonUI() end
        if UpdateBuyStatusText then UpdateBuyStatusText() end
    end
end

local function ConfirmPendingPurchase()
    local p = pendingPurchase
    if not p then return end
    pendingPurchase = nil

    local prefix = wheelWatchActive and "|cff40ff40[WATCH]|r " or ""
    if p.isBid then
        -- Do NOT record a bid as bought/spent in Dashboard until actually won
        statusOverrideText = string.format(
            "%s|cff55ccffBid placed:|r |cffffffff%s|r for %s (|cff40ff40+%s if won|r) — |cffaaaaaa%d left|r",
            prefix,
            p.name or "Item",
            NS.FormatMoney(p.buyoutPrice),
            NS.FormatMoney(p.profit),
            #buyQueue
        )
    else
        sessionBoughtCount = sessionBoughtCount + 1
        sessionSpentCopper = sessionSpentCopper + p.buyoutPrice
        sessionEstProfitCopper = sessionEstProfitCopper + p.profit
        if type(NS.RecordBoughtItem) == "function" then
            NS.RecordBoughtItem(p.itemID, p.buyoutPrice, p.name, p.ilvl)
        end

        statusOverrideText = string.format(
            "%s|cff40ff40Bought:|r |cffffffff%s|r for %s (|cff40ff40+%s|r) — |cffaaaaaa%d left|r",
            prefix,
            p.name or "Item",
            NS.FormatMoney(p.buyoutPrice),
            NS.FormatMoney(p.profit),
            #buyQueue
        )
    end
    PlayBoughtSound()

    local db = GetDB()
    if IsSessionCapReached() then
        StopWheelWatch(string.format("|cffff6666Session cap reached (%d/%d) — buying paused.|r", GetEffectiveSessionCount(), db.buySessionCap))
        PlayReadySound()
    end
    if RefreshBuyQueueUI then RefreshBuyQueueUI() end
    if #buyQueue == 0 and buyRefs.ScheduleLoopRescan then
        buyRefs.ScheduleLoopRescan()
    end
end

local function CancelPendingPurchase(reasonText)
    local p = pendingPurchase
    if not p then return end
    pendingPurchase = nil
    statusOverrideText = reasonText or "|cffff9900Auction no longer exists or already sold — not counted.|r"
    if RefreshBuyQueueUI then RefreshBuyQueueUI() end
    if #buyQueue == 0 and buyRefs.ScheduleLoopRescan then
        buyRefs.ScheduleLoopRescan()
    end
end

local function BeginPendingPurchase(entry, liveEval, moneyBefore)
    pendingPurchaseSeq = pendingPurchaseSeq + 1
    local seq = pendingPurchaseSeq
    pendingPurchase = {
        seq = seq,
        auctionID = entry.auctionID,
        itemID = entry.itemID,
        ilvl = entry.ilvl,
        name = entry.name or "Item",
        buyoutPrice = entry.buyoutPrice,
        profit = liveEval.profit,
        moneyBefore = moneyBefore,
        isBid = entry.isBid and true or false,
    }
    local prefix = wheelWatchActive and "|cff40ff40[WATCH]|r " or ""
    statusOverrideText = string.format("%s|cff55ccff%s:|r |cffffffff%s|r...",
        prefix, entry.isBid and "Bidding" or "Buying", entry.name or "Item")
    if buyRefs.scrollFrame and type(buyRefs.scrollFrame.SetVerticalScroll) == "function" then
        pcall(buyRefs.scrollFrame.SetVerticalScroll, buyRefs.scrollFrame, 0)
    end
    if RefreshBuyQueueUI then RefreshBuyQueueUI() end

    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(3.0, function()
            if pendingPurchase and pendingPurchase.seq == seq then
                CancelPendingPurchase("|cffff9900Purchase timed out (auction may have already sold) — not counted.|r")
            end
        end)
    end
end

local function StartWheelWatch()
    if NS.IsInCombat() then
        NS.PrintMsg("Cannot enable mouse-wheel buying while in combat.")
        return
    end
    if not NS.IsAuctionHouseOpen() then
        NS.PrintMsg("Open the Auction House before starting Watch mode.")
        return
    end
    if IsSessionCapReached() then
        local db = GetDB()
        StopWheelWatch(string.format("|cffff6666Session cap reached (%d/%d) — buying paused.|r", GetEffectiveSessionCount(), db.buySessionCap))
        return
    end

    -- Clear focus from any EditBox so override keybindings work immediately
    if buyRefs.profitBox and buyRefs.profitBox:HasFocus() then buyRefs.profitBox:ClearFocus() end
    if buyRefs.reserveBox and buyRefs.reserveBox:HasFocus() then buyRefs.reserveBox:ClearFocus() end
    if buyRefs.capBox and buyRefs.capBox:HasFocus() then buyRefs.capBox:ClearFocus() end

    -- Scroll queue back to top so row 1 (next item) is always visible
    if buyRefs.scrollFrame and type(buyRefs.scrollFrame.SetVerticalScroll) == "function" then
        pcall(buyRefs.scrollFrame.SetVerticalScroll, buyRefs.scrollFrame, 0)
    end

    if type(SetOverrideBindingClick) == "function" then
        pcall(SetOverrideBindingClick, wheelOwnerFrame, true, "MOUSEWHEELUP", "SalvageCalcBuyNextBtn", "LeftButton")
        pcall(SetOverrideBindingClick, wheelOwnerFrame, true, "MOUSEWHEELDOWN", "SalvageCalcBuyNextBtn", "LeftButton")
    end
    wheelWatchActive = true
    statusOverrideText = nil
    SetWheelScrollLock(true)
    if RefreshBuyQueueUI then RefreshBuyQueueUI() end
    if #buyQueue == 0 and buyRefs.ScheduleLoopRescan then
        buyRefs.ScheduleLoopRescan()
    end
end

-------------------------------------------------------------------------------
-- Scanner Engine: Modern C_AuctionHouse (WoW 16001) + Legacy Classic Fallback
-------------------------------------------------------------------------------
StopScan = function(silent)
    scanToken = scanToken + 1
    scanState = "idle"
    modernCandidates = {}
    modernCandidateIdx = 0
    modernWaitingThrottle = false
    modernThrottleRetries = 0
    modernBrowseMoreCount = 0
    legacyWaitingQuery = false
    legacyPendingPageLoad = nil
    if not silent then
        statusOverrideText = nil
    end
    if RefreshBuyQueueUI then RefreshBuyQueueUI() end
    if #buyQueue == 0 and buyRefs.ScheduleLoopRescan then
        buyRefs.ScheduleLoopRescan()
    end
end

local function FinishScan()
    local db = GetDB()
    scanState = "idle"
    lastScanDone = true
    lastScanProfitSilver = math.floor((db.targetProfitSilver or 0) + 0.5)

    if #buyQueue > 0 then
        PlayReadySound()
    else
        local minRoi = db.buyMinRoiPct or 0
        local roiSuffix = (minRoi > 0) and string.format(" and >= %d%% ROI", minRoi) or ""
        NS.PrintMsg(string.format(
            "Buy Queue scan complete (checked %d AH items) — no profitable items found at >= %ds profit%s.",
            lastScanChecked,
            lastScanProfitSilver,
            roiSuffix
        ))
    end
    if RefreshBuyQueueUI then RefreshBuyQueueUI() end
    if #buyQueue == 0 and buyRefs.ScheduleLoopRescan then
        buyRefs.ScheduleLoopRescan()
    end
end

local ProcessModernItemSearchResults
local ProcessModernBrowseResults

-- Modern API: Step 2 — query individual item auctions for each candidate itemKey
local function QueryNextModernCandidate(token)
    if token ~= scanToken or scanState ~= "fetching" then return end
    if not NS.IsAuctionHouseOpen() then
        StopScan(true)
        return
    end

    modernCandidateIdx = modernCandidateIdx + 1
    local cand = modernCandidates[modernCandidateIdx]
    if not cand then
        FinishScan()
        return
    end

    if type(C_AuctionHouse.IsThrottledMessageSystemReady) == "function"
        and not C_AuctionHouse.IsThrottledMessageSystemReady()
    then
        modernThrottleRetries = modernThrottleRetries + 1
        if modernThrottleRetries > 20 then
            modernThrottleRetries = 0
            modernWaitingThrottle = false
            NS.PrintMsg("Buy Queue scan stopped — AH server throttle stayed busy (another addon scanning or server lag). Click Re-Scan in a few seconds.")
            statusOverrideText = "|cffffaa33AH throttle busy — scan paused. Wait a moment and click Re-Scan.|r"
            FinishScan()
            return
        end
        modernCandidateIdx = modernCandidateIdx - 1
        modernWaitingThrottle = true
        if UpdateBuyStatusText then UpdateBuyStatusText() end
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.35, function()
                if token == scanToken and scanState == "fetching" and modernWaitingThrottle then
                    modernWaitingThrottle = false
                    QueryNextModernCandidate(token)
                end
            end)
        end
        return
    end

    local now = GetTime and GetTime() or 0
    if now < (buyRefs.scanYieldUntil or 0) then
        modernCandidateIdx = modernCandidateIdx - 1
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After((buyRefs.scanYieldUntil - now) + 0.05, function()
                if token == scanToken and scanState == "fetching" then
                    QueryNextModernCandidate(token)
                end
            end)
        end
        return
    end

    modernThrottleRetries = 0

    modernCandidateGen = modernCandidateGen + 1
    local myGen = modernCandidateGen
    cand._processed = false
    cand._retried = cand._retried or false

    local sorts = {}
    if type(Enum) == "table" and type(Enum.AuctionHouseSortOrder) == "table" then
        local order = Enum.AuctionHouseSortOrder.Buyout or Enum.AuctionHouseSortOrder.Price
        if order ~= nil then
            sorts[1] = { sortOrder = order, reverseSort = false }
        end
    end

    local ok = pcall(C_AuctionHouse.SendSearchQuery, cand.itemKey, sorts, true)
    if not ok then
        ok = pcall(C_AuctionHouse.SendSearchQuery, cand.itemKey, {}, true)
    end
    if UpdateBuyStatusText then UpdateBuyStatusText() end

    if not ok then
        cand._processed = true
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.04, function() QueryNextModernCandidate(token) end)
        else
            QueryNextModernCandidate(token)
        end
        return
    end

    -- Watchdog: never hang forever if server drops or skips ITEM_SEARCH_RESULTS_UPDATED
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(2.0, function()
            if token == scanToken and scanState == "fetching" and modernCandidateGen == myGen and not cand._processed then
                -- Check if results already landed in cache, then advance cleanly
                ProcessModernItemSearchResults(cand.itemKey, true)
            end
        end)
    end
end

ProcessModernBrowseResults = function(token, forceFinishBrowse)
    if token ~= scanToken or scanState ~= "browsing" then return end
    if not NS.IsAuctionHouseOpen() then
        StopScan(true)
        return
    end

    local okFull, hasFull = true, true
    if not forceFinishBrowse and type(C_AuctionHouse.HasFullBrowseResults) == "function" then
        okFull, hasFull = pcall(C_AuctionHouse.HasFullBrowseResults)
    end

    if not forceFinishBrowse and okFull and not hasFull and modernBrowseMoreCount < 80 and type(C_AuctionHouse.RequestMoreBrowseResults) == "function" then
        modernBrowseMoreCount = modernBrowseMoreCount + 1
        modernBrowseGen = modernBrowseGen + 1
        local myBrowseGen = modernBrowseGen
        if UpdateBuyStatusText then UpdateBuyStatusText() end
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.18, function()
                if token == scanToken and scanState == "browsing" and modernBrowseGen == myBrowseGen and NS.IsAuctionHouseOpen() then
                    pcall(C_AuctionHouse.RequestMoreBrowseResults)
                end
            end)
            -- Browse watchdog: if RequestMoreBrowseResults stalls, proceed with results collected so far
            C_Timer.After(3.5, function()
                if token == scanToken and scanState == "browsing" and modernBrowseGen == myBrowseGen then
                    ProcessModernBrowseResults(token, true)
                end
            end)
        else
            pcall(C_AuctionHouse.RequestMoreBrowseResults)
        end
        return
    end

    local okRes, results = pcall(C_AuctionHouse.GetBrowseResults)
    if not okRes or type(results) ~= "table" then
        FinishScan()
        return
    end

    lastScanChecked = #results
    modernCandidates = {}
    local seenKeys = {}
    local totalResults = #results
    local cursor = 1
    local CHUNK_SIZE = 200
    scanState = "filtering"

    local function FinishFiltering()
        if token ~= scanToken or scanState ~= "filtering" then return end
        if not NS.IsAuctionHouseOpen() then
            StopScan(true)
            return
        end

        -- Check highest estimated profit candidates first so best deals appear immediately
        table.sort(modernCandidates, function(a, b)
            return (a.estProfit or 0) > (b.estProfit or 0)
        end)

        if #modernCandidates == 0 then
            FinishScan()
            return
        end

        scanState = "fetching"
        modernCandidateIdx = 0
        if UpdateBuyStatusText then UpdateBuyStatusText() end
        -- Small breather after browse burst so AH server throttle bucket is ready
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.25, function()
                QueryNextModernCandidate(token)
            end)
        else
            QueryNextModernCandidate(token)
        end
    end

    local function ProcessChunk()
        if token ~= scanToken or scanState ~= "filtering" then return end
        if not NS.IsAuctionHouseOpen() then
            StopScan(true)
            return
        end

        local endIdx = math.min(cursor + CHUNK_SIZE - 1, totalResults)
        for i = cursor, endIdx do
            local res = results[i]
            if type(res) == "table" and type(res.itemKey) == "table" and res.minPrice and res.minPrice > 0 then
                local itemKey = res.itemKey
                local itemID = itemKey.itemID
                if itemID and itemID > 0 then
                    local dedupe = tostring(itemID) .. ":" .. tostring(itemKey.itemLevel or 0) .. ":" .. tostring(itemKey.itemSuffix or 0)
                    if not seenKeys[dedupe] then
                        seenKeys[dedupe] = true
                        local ilvlHint = itemKey.itemLevel
                        local eval = EvaluateDeal(nil, itemID, ilvlHint, res.minPrice, nil)
                        if eval then
                            tinsert(modernCandidates, {
                                itemKey = itemKey,
                                eval = eval,
                                estProfit = eval.profit,
                            })
                        elseif not ilvlHint or ilvlHint == 0 then
                            NS.SafeRequestLoadItemDataByID(itemID)
                        end
                    end
                end
            end
        end

        cursor = endIdx + 1
        if cursor <= totalResults then
            if UpdateBuyStatusText then UpdateBuyStatusText() end
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0, ProcessChunk)
            else
                ProcessChunk()
            end
        else
            FinishFiltering()
        end
    end

    ProcessChunk()
end

ProcessModernItemSearchResults = function(itemKey, fromWatchdog)
    if scanState ~= "fetching" or not NS.IsAuctionHouseOpen() then return end
    local cand = modernCandidates[modernCandidateIdx]
    if not cand or not cand.itemKey or cand._processed then return end
    if not fromWatchdog then
        if type(itemKey) == "table" and itemKey.itemID and cand.itemKey.itemID and itemKey.itemID ~= cand.itemKey.itemID then
            return
        elseif type(itemKey) == "number" and cand.itemKey.itemID and itemKey ~= cand.itemKey.itemID then
            return
        end
    end

    cand._processed = true
    local queryKey = cand.itemKey
    local okNum, numResults = pcall(C_AuctionHouse.GetNumItemSearchResults, queryKey)
    if okNum and type(numResults) == "number" and numResults > 0 then
        local addedAny = false
        for i = 1, numResults do
            local okInfo, info = pcall(C_AuctionHouse.GetItemSearchResultInfo, queryKey, i)
            if okInfo and type(info) == "table" and info.auctionID and not info.containsOwnerItem then
                local db = GetDB()
                local buyout = info.buyoutAmount
                local isBid = false
                local targetPrice = buyout
                local playerName = (type(UnitName) == "function" and UnitName("player")) or ""
                if (not buyout or buyout <= 0) and db.buyIncludeBids then
                    local minBid = info.minBid
                    if minBid and minBid > 0 and info.bidder ~= playerName then
                        isBid = true
                        targetPrice = minBid
                    end
                end
                local uniqueKey = "m:" .. tostring(info.auctionID)
                if targetPrice and targetPrice > 0 and not skippedKeys[uniqueKey] and not boughtKeys[uniqueKey] then
                    local eval = EvaluateDeal(info.itemLink, queryKey.itemID, queryKey.itemLevel, targetPrice, cand.eval and cand.eval.isWeapon)
                    if eval then
                        local seller = (type(info.owners) == "table" and info.owners[1]) or ""
                        -- Deduplicate by auctionID
                        local exists = false
                        for _, q in ipairs(scannedDeals) do
                            if q.uniqueKey == uniqueKey then
                                exists = true
                                break
                            end
                        end
                        if not exists then
                            local deal = {
                                mode = "modern",
                                uniqueKey = uniqueKey,
                                auctionID = info.auctionID,
                                itemKey = queryKey,
                                itemLink = eval.link,
                                itemID = queryKey.itemID,
                                name = eval.name,
                                icon = eval.icon,
                                ilvl = eval.ilvl,
                                isWeapon = eval.isWeapon,
                                bracket = eval.bracket,
                                buyoutPrice = targetPrice,
                                isBid = isBid,
                                timeLeft = (type(info.timeLeft) == "number") and info.timeLeft or nil,
                                breakEven = eval.breakEven,
                                profit = eval.profit,
                                seller = seller,
                            }
                            tinsert(scannedDeals, deal)
                            tinsert(buyQueue, deal)
                            addedAny = true
                        end
                    end
                end
            end
        end

        if addedAny then
            SortBuyQueue()
            if not modernFoundSoundPlayed then
                modernFoundSoundPlayed = true
                PlayFoundSound()
            end
            if RefreshBuyQueueUI then RefreshBuyQueueUI() end
        end
    end

    local token = scanToken
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0.04, function()
            QueryNextModernCandidate(token)
        end)
    else
        QueryNextModernCandidate(token)
    end
end

-- Legacy Classic AH API scanning
local function SendLegacyPageQuery(token, page)
    if token ~= scanToken then return end
    if not NS.IsAuctionHouseOpen() then
        StopScan(true)
        return
    end

    local canQuery = true
    if type(CanSendAuctionQuery) == "function" then
        local okCan, res = pcall(CanSendAuctionQuery)
        if okCan then canQuery = res and true or false end
    end

    if not canQuery then
        legacyWaitingQuery = true
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.25, function()
                if token == scanToken and legacyWaitingQuery then
                    legacyWaitingQuery = false
                    SendLegacyPageQuery(token, page)
                end
            end)
        end
        return
    end

    local db = GetDB()
    local filterData
    if not db.buyIncludeWeapons then
        filterData = { { classID = 4 } }
    end

    local ok = pcall(QueryAuctionItems, "", legacyScanMinReq, legacyScanMaxReq, page, false, 2, false, false, filterData)
    if not ok then
        -- Fallback for older QueryAuctionItems signatures
        ok = pcall(QueryAuctionItems, "", legacyScanMinReq, legacyScanMaxReq, 0, 0, 2, page, false, 2, false)
    end
    if not ok then
        NS.PrintMsg("Legacy AH query failed on this client.")
        StopScan()
        return
    end
    if UpdateBuyStatusText then UpdateBuyStatusText() end
end

local function ProcessLegacyAuctionListUpdate()
    if scanState ~= "legacy_scanning" and legacyPendingPageLoad == nil then
        return
    end
    if not NS.IsAuctionHouseOpen() then
        StopScan(true)
        return
    end

    if legacyPendingPageLoad ~= nil then
        legacyLoadedPage = legacyPendingPageLoad
        legacyPendingPageLoad = nil
        statusOverrideText = nil
        if RefreshBuyQueueUI then RefreshBuyQueueUI() end
        return
    end

    local batchCount, totalCount = GetNumAuctionItems("list")
    batchCount = batchCount or 0
    totalCount = totalCount or batchCount
    legacyLoadedPage = legacyPage
    legacyTotalPages = math.max(1, math.ceil(totalCount / 50))
    lastScanChecked = totalCount

    local playerName = (type(UnitName) == "function") and UnitName("player") or ""
    local addedAny = false

    for idx = 1, batchCount do
        local name, texture, count, quality, _, _, _, minBid, minIncrement, buyoutPrice, bidAmount, highBidder, _, owner = GetAuctionItemInfo("list", idx)
        local itemLink = (type(GetAuctionItemLink) == "function") and GetAuctionItemLink("list", idx) or nil
        local isBid = false
        local targetPrice = buyoutPrice
        if (not buyoutPrice or buyoutPrice <= 0) and db.buyIncludeBids then
            if highBidder ~= playerName then
                local nextBid = (bidAmount and bidAmount > 0) and (bidAmount + (minIncrement or 0)) or (minBid or 0)
                if nextBid > 0 then
                    isBid = true
                    targetPrice = nextBid
                end
            end
        end
        if targetPrice and targetPrice > 0 and owner ~= playerName and (quality == nil or quality == 2 or (db.buyIncludeRare and quality == 3)) then
            local itemID = itemLink and tonumber(itemLink:match("item:(%d+)")) or nil
            local uniqueKey = string.format("l:%d:%d:%s:%d", legacyPage, idx, tostring(itemID or name or ""), targetPrice)
            if not skippedKeys[uniqueKey] and not boughtKeys[uniqueKey] then
                local eval = EvaluateDeal(itemLink, itemID, nil, targetPrice, nil)
                if eval then
                    local rawTL = (type(GetAuctionItemTimeLeft) == "function") and GetAuctionItemTimeLeft("list", idx) or nil
                    local tlBand = (type(rawTL) == "number" and rawTL >= 1) and (rawTL - 1) or nil
                    local deal = {
                        mode = "legacy",
                        uniqueKey = uniqueKey,
                        page = legacyPage,
                        index = idx,
                        itemLink = eval.link or itemLink,
                        itemID = itemID,
                        name = eval.name or name,
                        icon = texture or eval.icon,
                        ilvl = eval.ilvl,
                        isWeapon = eval.isWeapon,
                        bracket = eval.bracket,
                        buyoutPrice = targetPrice,
                        isBid = isBid,
                        timeLeft = tlBand,
                        breakEven = eval.breakEven,
                        profit = eval.profit,
                        seller = owner or "",
                    }
                    tinsert(scannedDeals, deal)
                    tinsert(buyQueue, deal)
                    addedAny = true
                end
            end
        end
    end

    if addedAny then
        SortBuyQueue()
        if not modernFoundSoundPlayed then
            modernFoundSoundPlayed = true
            PlayFoundSound()
        end
    end

    if (legacyPage + 1) < legacyTotalPages then
        legacyPage = legacyPage + 1
        local token = scanToken
        if RefreshBuyQueueUI then RefreshBuyQueueUI() end
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.25, function() SendLegacyPageQuery(token, legacyPage) end)
        else
            SendLegacyPageQuery(token, legacyPage)
        end
    else
        FinishScan()
    end
end

local function StartScan()
    if not NS.IsAuctionHouseOpen() then
        NS.PrintMsg("Open the Auction House before scanning.")
        return
    end

    local minReq, maxReq, enabledCount = GetEnabledReqLevelRange()
    if enabledCount == 0 then
        NS.PrintMsg("No brackets enabled. Enable at least one bracket to scan.")
        return
    end

    NS.RefreshLivePrices()
    StopScan(true)

    buyQueue = {}
    scannedDeals = {}
    statusOverrideText = nil
    lastScanDone = false
    lastScanChecked = 0
    modernFoundSoundPlayed = false
    scanToken = scanToken + 1
    local token = scanToken

    if HasModernAH() then
        local db = GetDB()
        local classFilters = { { classID = 4 } }
        if db.buyIncludeWeapons then
            tinsert(classFilters, { classID = 2 })
        end
        local filters = {}
        if type(Enum) == "table" and type(Enum.AuctionHouseFilter) == "table" and Enum.AuctionHouseFilter.UncommonQuality then
            filters[1] = Enum.AuctionHouseFilter.UncommonQuality
            if db.buyIncludeRare and Enum.AuctionHouseFilter.RareQuality then
                filters[2] = Enum.AuctionHouseFilter.RareQuality
            end
        end
        local sorts = {}
        if type(Enum) == "table" and type(Enum.AuctionHouseSortOrder) == "table" and Enum.AuctionHouseSortOrder.Price then
            sorts[1] = { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false }
        end

        local query = {
            searchString = "",
            sorts = sorts,
            filters = filters,
            itemClassFilters = classFilters,
            minLevel = minReq,
            maxLevel = maxReq,
        }

        scanState = "browsing"
        modernBrowseMoreCount = 0
        modernBrowseGen = modernBrowseGen + 1
        local initBrowseGen = modernBrowseGen
        if RefreshBuyQueueUI then RefreshBuyQueueUI() end

        local ok = pcall(C_AuctionHouse.SendBrowseQuery, query)
        if not ok then
            NS.PrintMsg("Failed to start Auction House browse query.")
            StopScan()
        elseif C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(5.0, function()
                if token == scanToken and scanState == "browsing" and modernBrowseGen == initBrowseGen then
                    ProcessModernBrowseResults(token, true)
                end
            end)
        end
    elseif HasLegacyAH() then
        scanState = "legacy_scanning"
        legacyPage = 0
        legacyTotalPages = 1
        legacyScanMinReq = minReq
        legacyScanMaxReq = maxReq
        if RefreshBuyQueueUI then RefreshBuyQueueUI() end
        SendLegacyPageQuery(token, 0)
    else
        NS.PrintMsg("No supported Auction House API detected on this client.")
    end
end

-------------------------------------------------------------------------------
-- Hardware-Event-Safe Purchase Logic (Buy Next)
-------------------------------------------------------------------------------
local function ExecuteBuyNext()
    buyRefs.scanYieldUntil = (GetTime and GetTime() or 0) + 1.2
    if NS.IsInCombat() then
        StopWheelWatch("|cffff6666In combat — mouse-wheel buying stopped.|r")
        return
    end
    if not NS.IsAuctionHouseOpen() then
        StopWheelWatch("|cffff9900Auction House closed.|r")
        return
    end

    local db = GetDB()
    if IsSessionCapReached() then
        StopWheelWatch(string.format("|cffff6666Session cap reached (%d/%d) — buying paused.|r", GetEffectiveSessionCount(), db.buySessionCap))
        PlayReadySound()
        if RefreshBuyQueueUI then RefreshBuyQueueUI() end
        return
    end

    local entry = buyQueue[1]
    if not entry then
        if RefreshBuyQueueUI then RefreshBuyQueueUI() end
        return
    end

    -- Re-verify current valuation against current Target Profit & overrides
    local liveEval = EvaluateDeal(entry.itemLink, entry.itemID, entry.ilvl, entry.buyoutPrice, entry.isWeapon)
    if not liveEval then
        table.remove(buyQueue, 1)
        statusOverrideText = "|cffff9900Skipped item (no longer meets target profit).|r"
        if RefreshBuyQueueUI then RefreshBuyQueueUI() end
        return
    end

    -- Check player gold & Gold Reserve
    local myMoney = GetCurrentMoney()
    local reserveCopper = GetGoldReserveCopper()
    if myMoney < entry.buyoutPrice then
        StopWheelWatch("|cffff6666Not enough gold for next item — buying stopped.|r")
        if RefreshBuyQueueUI then RefreshBuyQueueUI() end
        return
    end
    if reserveCopper > 0 and (myMoney - entry.buyoutPrice) < reserveCopper then
        StopWheelWatch(string.format(
            "|cffff9900Stopped: keeping %dg min gold (you have %s). Set Keep (g) to 0 to disable.|r",
            math.floor(db.buyGoldReserveGold + 0.5),
            NS.FormatMoney(myMoney)
        ))
        if RefreshBuyQueueUI then RefreshBuyQueueUI() end
        return
    end

    if entry.mode == "modern" and HasModernAH() then
        if type(C_AuctionHouse.IsThrottledMessageSystemReady) == "function"
            and not C_AuctionHouse.IsThrottledMessageSystemReady()
        then
            statusOverrideText = "|cffffd100Waiting for AH server... spin/click again.|r"
            if UpdateBuyStatusText then UpdateBuyStatusText() end
            return
        end

        -- Verify auction still matches buyoutPrice in cached search results when available
        local okNum, numRes = pcall(C_AuctionHouse.GetNumItemSearchResults, entry.itemKey)
        if okNum and type(numRes) == "number" and numRes > 0 then
            local foundMatch = false
            for i = 1, numRes do
                local okInfo, info = pcall(C_AuctionHouse.GetItemSearchResultInfo, entry.itemKey, i)
                if okInfo and type(info) == "table" and info.auctionID == entry.auctionID then
                    if entry.isBid then
                        local playerName = (type(UnitName) == "function" and UnitName("player")) or ""
                        if (not info.buyoutAmount or info.buyoutAmount <= 0)
                            and info.minBid == entry.buyoutPrice
                            and info.minBid <= liveEval.maxBuyout
                            and info.bidder ~= playerName
                        then
                            foundMatch = true
                        end
                    elseif info.buyoutAmount == entry.buyoutPrice and info.buyoutAmount <= liveEval.maxBuyout then
                        foundMatch = true
                    end
                    break
                end
            end
            if not foundMatch then
                entry._removed = true
                table.remove(buyQueue, 1)
                statusOverrideText = "|cffff9900Auction already sold or price changed — skipped.|r"
                if RefreshBuyQueueUI then RefreshBuyQueueUI() end
                return
            end
        end

        local okBid = pcall(C_AuctionHouse.PlaceBid, entry.auctionID, entry.buyoutPrice)
        if not okBid then
            entry._removed = true
            table.remove(buyQueue, 1)
            statusOverrideText = "|cffff9900Could not buy auction (already sold?) — skipped.|r"
            if RefreshBuyQueueUI then RefreshBuyQueueUI() end
            return
        end

        boughtKeys[entry.uniqueKey] = true
        table.remove(buyQueue, 1)
        BeginPendingPurchase(entry, liveEval, myMoney)
        return
    elseif entry.mode == "legacy" and HasLegacyAH() then
        -- Ensure we are on the exact page for this auction
        if entry.page ~= legacyLoadedPage then
            legacyPendingPageLoad = entry.page
            statusOverrideText = string.format("|cff55ccffLoading AH page %d for %s... spin/click again.|r", (entry.page or 0) + 1, entry.name or "item")
            SendLegacyPageQuery(scanToken, entry.page or 0)
            if UpdateBuyStatusText then UpdateBuyStatusText() end
            return
        end

        -- Verify exact auction index & buyoutPrice before PlaceAuctionBid
        local batchCount = GetNumAuctionItems("list") or 0
        local verifiedIdx = nil

        local function MatchesAt(idx)
            if idx < 1 or idx > batchCount then return false end
            local _, _, _, _, _, _, _, curMinBid, curMinInc, curBuyout, curBidAmt, curHighBidder, _, curOwner = GetAuctionItemInfo("list", idx)
            local curLink = (type(GetAuctionItemLink) == "function") and GetAuctionItemLink("list", idx) or nil
            if entry.isBid then
                local playerName = (type(UnitName) == "function" and UnitName("player")) or ""
                local curNextBid = (curBidAmt and curBidAmt > 0) and (curBidAmt + (curMinInc or 0)) or (curMinBid or 0)
                if (curBuyout and curBuyout > 0) or curNextBid ~= entry.buyoutPrice or curNextBid > liveEval.maxBuyout or curHighBidder == playerName then
                    return false
                end
            elseif curBuyout ~= entry.buyoutPrice or curBuyout > liveEval.maxBuyout then
                return false
            end
            if entry.itemLink and curLink and curLink == entry.itemLink then
                return true
            end
            if entry.itemID and curLink then
                local curID = tonumber(curLink:match("item:(%d+)"))
                if curID == entry.itemID and (entry.seller == "" or curOwner == entry.seller) then
                    return true
                end
            end
            return false
        end

        if MatchesAt(entry.index) then
            verifiedIdx = entry.index
        else
            for i = 1, batchCount do
                if MatchesAt(i) then
                    verifiedIdx = i
                    break
                end
            end
        end

        if not verifiedIdx then
            entry._removed = true
            table.remove(buyQueue, 1)
            statusOverrideText = "|cffff9900Auction already sold or shifted — skipped.|r"
            if RefreshBuyQueueUI then RefreshBuyQueueUI() end
            return
        end

        local okBid = pcall(PlaceAuctionBid, "list", verifiedIdx, entry.buyoutPrice)
        if not okBid then
            entry._removed = true
            table.remove(buyQueue, 1)
            statusOverrideText = "|cffff9900Purchase failed — skipped.|r"
            if RefreshBuyQueueUI then RefreshBuyQueueUI() end
            return
        end

        boughtKeys[entry.uniqueKey] = true
        table.remove(buyQueue, 1)
        BeginPendingPurchase(entry, liveEval, myMoney)
    end
end

-------------------------------------------------------------------------------
-- UI Refresh & Layout
-------------------------------------------------------------------------------
UpdateWatchButtonUI = function()
    if not buyRefs.watchBtn then return end
    if wheelWatchActive then
        buyRefs.watchBtn:SetText("|cffff5555STOP|r")
    else
        buyRefs.watchBtn:SetText("Start / Watch")
    end

    if not NS.IsAuctionHouseOpen() or IsSessionCapReached() then
        if not wheelWatchActive then
            buyRefs.watchBtn:Disable()
        end
    else
        buyRefs.watchBtn:Enable()
    end
end

UpdateBuyActionButton = function()
    if not buyRefs.buyNextBtn then return end
    local count = #buyQueue
    buyRefs.buyNextBtn:SetText(string.format("Buy Next (%d)", count))

    if count > 0 and NS.IsAuctionHouseOpen() and not IsSessionCapReached() and not NS.IsInCombat() then
        buyRefs.buyNextBtn:Enable()
    else
        buyRefs.buyNextBtn:Disable()
    end
end

UpdateBuyStatusText = function()
    if not buyRefs.statusText then return end
    local db = GetDB()
    local ahOpen = NS.IsAuctionHouseOpen()

    if buyRefs.scanBtn then
        if scanState ~= "idle" then
            buyRefs.scanBtn:SetText("Stop Scan")
            buyRefs.scanBtn:Enable()
        else
            buyRefs.scanBtn:SetText(lastScanDone and "Re-Scan AH" or "Scan AH")
            if ahOpen then buyRefs.scanBtn:Enable() else buyRefs.scanBtn:Disable() end
        end
    end

    if not ahOpen then
        buyRefs.statusText:SetText("|cffff9900Auction House closed — open the AH to scan and buy.|r")
        return
    end

    if IsSessionCapReached() then
        buyRefs.statusText:SetText(string.format("|cffff6666Session cap reached (%d/%d) — buying paused.|r", GetEffectiveSessionCount(), db.buySessionCap))
        return
    end

    if scanState == "browsing" then
        local label = db.buyIncludeWeapons and "Armor + Weapons" or "Armor"
        buyRefs.statusText:SetText(string.format("|cff55ccffScanning %s... Browsing AH (batch %d)...|r", label, modernBrowseMoreCount + 1))
        return
    elseif scanState == "filtering" then
        local label = db.buyIncludeWeapons and "Armor + Weapons" or "Armor"
        buyRefs.statusText:SetText(string.format("|cff55ccffScanning %s... Filtering %d AH items (%d candidates)...|r", label, lastScanChecked, #modernCandidates))
        return
    elseif scanState == "fetching" then
        local label = db.buyIncludeWeapons and "Armor + Weapons" or "Armor"
        buyRefs.statusText:SetText(string.format(
            "|cff55ccffScanning %s... Checking %d / %d items (Found %d deals)|r",
            label,
            math.min(modernCandidateIdx, #modernCandidates),
            #modernCandidates,
            #buyQueue
        ))
        return
    elseif scanState == "legacy_scanning" then
        local label = db.buyIncludeWeapons and "Armor + Weapons" or "Armor"
        buyRefs.statusText:SetText(string.format(
            "|cff55ccffScanning %s... Page %d / %d (Found %d deals)|r",
            label,
            legacyPage + 1,
            legacyTotalPages,
            #buyQueue
        ))
        return
    end

    if statusOverrideText then
        buyRefs.statusText:SetText(statusOverrideText)
        return
    end

    if wheelWatchActive then
        if #buyQueue > 0 then
            buyRefs.statusText:SetText(string.format("|cff40ff40Spin the mouse wheel anywhere... (%d ready to buy)|r", #buyQueue))
        else
            buyRefs.statusText:SetText("|cffffd100Watch active — queue empty. Click Re-Scan to find more deals.|r")
        end
        return
    end

    if #buyQueue > 0 then
        buyRefs.statusText:SetText(string.format("|cff40ff40Scan complete — found |cffffffff%d|r profitable deals! Click Buy Next or Start / Watch.|r", #buyQueue))
    elseif lastScanDone then
        local d = GetDB()
        local minRoi = d.buyMinRoiPct or 0
        local roiSuffix = (minRoi > 0) and string.format(" and >= %d%% ROI", minRoi) or ""
        buyRefs.statusText:SetText(string.format(
            "|cffffb84dScan complete (checked %d AH items) — no profitable items found at >= %ds profit%s.|r",
            lastScanChecked,
            lastScanProfitSilver,
            roiSuffix
        ))
    else
        buyRefs.statusText:SetText("|cffaaaaaaReady — click Scan AH to search for profitable deals.|r")
    end
end

local function UpdateBuyControlsUI()
    if not buyFrame then return end
    local db = GetDB()

    if buyRefs.profitBox and not buyRefs.profitBox:HasFocus() then
        buyRefs.profitBox:SetText(tostring(math.floor((db.targetProfitSilver or 20) + 0.5)))
    end
    if buyRefs.reserveBox and not buyRefs.reserveBox:HasFocus() then
        buyRefs.reserveBox:SetText(tostring(math.floor((db.buyGoldReserveGold or 0) + 0.5)))
    end
    if buyRefs.minRoiBox and not buyRefs.minRoiBox:HasFocus() then
        local mr = db.buyMinRoiPct or 0
        buyRefs.minRoiBox:SetText(mr > 0 and tostring(mr) or "")
    end
    if buyRefs.resetSkippedBtn then
        local n = 0
        for _ in pairs(skippedKeys) do n = n + 1 end
        if n > 0 then
            buyRefs.resetSkippedBtn:SetText(string.format("Unhide (%d)", n))
            buyRefs.resetSkippedBtn:Enable()
        else
            buyRefs.resetSkippedBtn:SetText("Unhide")
            buyRefs.resetSkippedBtn:Disable()
        end
    end
    if buyRefs.capCheck then
        buyRefs.capCheck:SetChecked(db.buyUseSessionCap)
    end
    if buyRefs.capBox and not buyRefs.capBox:HasFocus() then
        buyRefs.capBox:SetText(tostring(math.floor((db.buySessionCap or 200) + 0.5)))
    end
    if buyRefs.capCountText then
        local cur = GetEffectiveSessionCount()
        local cap = math.floor((db.buySessionCap or 200) + 0.5)
        local col = (db.buyUseSessionCap and cur >= cap) and "|cffff6666" or "|cffffd100"
        buyRefs.capCountText:SetText(string.format("(%s%d/%d|r)", col, cur, cap))
    end
    if buyRefs.skipHighRiskCheck then
        buyRefs.skipHighRiskCheck:SetChecked(db.buySkipHighRisk)
    end
    if buyRefs.includeWeaponsCheck then
        buyRefs.includeWeaponsCheck:SetChecked(db.buyIncludeWeapons)
    end
    if buyRefs.includeRareCheck then
        buyRefs.includeRareCheck:SetChecked(db.buyIncludeRare)
    end
    if buyRefs.includeBidsCheck then
        buyRefs.includeBidsCheck:SetChecked(db.buyIncludeBids == true)
    end
    if buyRefs.salvagerCheck then
        buyRefs.salvagerCheck:SetChecked(db.salvagerActive)
    end
    if buyRefs.safeModeCheck then
        buyRefs.safeModeCheck:SetChecked(db.conservativeMode == true)
    end
    if buyRefs.salvagerLabel then
        buyRefs.salvagerLabel:SetText(string.format("Arcane Salvager (+%.2g)", db.salvagerBonus or 0.5))
    end
    if buyRefs.sortBtn then
        if db.buySortMode == "price" then
            buyRefs.sortBtn:SetText("Sort: Price")
        elseif db.buySortMode == "profitPct" then
            buyRefs.sortBtn:SetText("Sort: Profit %")
        elseif db.buySortMode == "timeLeft" then
            buyRefs.sortBtn:SetText("Sort: Time")
        else
            buyRefs.sortBtn:SetText("Sort: Profit")
        end
    end
    if buyRefs.hdrProfit then
        buyRefs.hdrProfit:SetText(db.buySortMode == "profitPct" and "Profit %" or "Est. Profit")
    end

    for _, b in ipairs(NS.BRACKETS) do
        local btn = bracketToggleBtns[b.id]
        if btn then
            local allowed = IsBracketAllowedForBuy(b)
            local label = string.format("%d-%d", b.minIlvl, b.maxIlvl)
            if db.buySkipHighRisk and b.risk == "Yes" then
                btn:SetText("|cff666666" .. label .. "|r")
            elseif allowed then
                btn:SetText("|cff40ff40" .. label .. "|r")
            else
                btn:SetText("|cff888888" .. label .. "|r")
            end
        end
    end
end

RefreshBuyQueueUI = function()
    if not buyFrame then return end
    UpdateBuyControlsUI()
    UpdateWatchButtonUI()
    UpdateBuyActionButton()
    UpdateBuyStatusText()

    local db = GetDB()
    local rowH = 24
    local scrollChild = buyRefs.scrollChild

    for i, entry in ipairs(buyQueue) do
        local row = buyRowPool[i]
        if not row then
            row = CreateFrame("Frame", nil, scrollChild)
            row:SetHeight(rowH)
            row:EnableMouse(true)

            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(row)
            row.bg = bg

            local hl = row:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(row)
            NS.SafeSetColorTexture(hl, 0.30, 0.50, 0.80, 0.22)

            local idxText = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            idxText:SetPoint("LEFT", row, "LEFT", 4, 0)
            idxText:SetWidth(24)
            idxText:SetJustifyH("RIGHT")
            row.idxText = idxText

            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(18, 18)
            icon:SetPoint("LEFT", idxText, "RIGHT", 4, 0)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.icon = icon

            local skipBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            skipBtn:SetSize(42, 18)
            skipBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            skipBtn:SetText("Skip")
            skipBtn:SetScript("OnClick", function(self)
                local e = self:GetParent().entry
                if not e then return end
                local isShift = type(IsShiftKeyDown) == "function" and IsShiftKeyDown()
                if isShift and e.itemID then
                    local d = GetDB()
                    if type(d.deBlacklist) ~= "table" then d.deBlacklist = {} end
                    d.deBlacklist[e.itemID] = true
                    local removed = 0
                    for idx = #buyQueue, 1, -1 do
                        if buyQueue[idx].itemID == e.itemID then
                            table.remove(buyQueue, idx)
                            removed = removed + 1
                        end
                    end
                    -- Keep entries in scannedDeals so un-blacklisting restores them instantly without re-scanning
                    NS.PrintMsg(string.format("Blacklisted |cffffd100%s|r (ID %d) — removed %d listing(s). Manage in Blacklist / DE Queue.",
                        e.name or "Item", e.itemID, removed))
                    if type(NS.NotifyBlacklistChanged) == "function" then
                        NS.NotifyBlacklistChanged()
                    end
                else
                    skippedKeys[e.uniqueKey] = true
                    for idx, q in ipairs(buyQueue) do
                        if q.uniqueKey == e.uniqueKey then
                            table.remove(buyQueue, idx)
                            break
                        end
                    end
                end
                RefreshBuyQueueUI()
            end)
            skipBtn:SetScript("OnEnter", function(self)
                if not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                GameTooltip:SetText("Skip / Blacklist Item", 1, 0.82, 0)
                GameTooltip:AddLine("Click: Hide this auction for this session.", 1, 1, 1, true)
                GameTooltip:AddLine("Shift-Click: Permanently blacklist this Item ID (shared with DE Queue).", 1.0, 0.65, 0.35, true)
                GameTooltip:Show()
            end)
            skipBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            row.skipBtn = skipBtn

            local profitText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            profitText:SetPoint("RIGHT", skipBtn, "LEFT", -8, 0)
            profitText:SetWidth(86)
            profitText:SetJustifyH("RIGHT")
            row.profitText = profitText

            local buyoutText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            buyoutText:SetPoint("RIGHT", profitText, "LEFT", -8, 0)
            buyoutText:SetWidth(86)
            buyoutText:SetJustifyH("RIGHT")
            row.buyoutText = buyoutText

            local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            nameText:SetPoint("RIGHT", buyoutText, "LEFT", -6, 0)
            nameText:SetHeight(16)
            nameText:SetJustifyH("LEFT")
            if type(nameText.SetWordWrap) == "function" then nameText:SetWordWrap(false) end
            if type(nameText.SetMaxLines) == "function" then nameText:SetMaxLines(1) end
            row.nameText = nameText

            row:SetScript("OnEnter", function(self)
                if GameTooltip and self.entry then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    if self.entry.itemLink and type(GameTooltip.SetHyperlink) == "function" then
                        pcall(GameTooltip.SetHyperlink, GameTooltip, self.entry.itemLink)
                        GameTooltip:AddLine(" ")
                    else
                        GameTooltip:SetText(self.entry.name or "Auction Item", 0.2, 1.0, 0.2)
                    end
                    GameTooltip:AddDoubleLine(self.entry.isBid and "Bid Price:" or "Buyout Price:", NS.FormatMoney(self.entry.buyoutPrice), 0.9, 0.9, 0.9, 1, 1, 1)
                    if self.entry.isBid then
                        GameTooltip:AddDoubleLine("Type:", "|cff55ccffBid Only (no buyout)|r", 0.7, 0.7, 0.7, 1, 1, 1)
                    end
                    local tlText = FormatTimeLeft(self.entry.timeLeft)
                    if tlText then
                        GameTooltip:AddDoubleLine("Time Left:", tlText, 0.7, 0.7, 0.7, 1, 1, 1)
                    end
                    GameTooltip:AddDoubleLine("Expected Net (-5%):", NS.FormatMoney(self.entry.breakEven), 0.4, 0.85, 1.0, 1, 1, 1)
                    GameTooltip:AddDoubleLine("Est. Profit:", string.format("|cff40ff40+%s (%+.1f%%)|r", NS.FormatMoney(self.entry.profit), GetProfitPct(self.entry)), 0.25, 1.0, 0.45, 1, 1, 1)
                    if self.entry.seller and self.entry.seller ~= "" then
                        GameTooltip:AddDoubleLine("Seller:", self.entry.seller, 0.7, 0.7, 0.7, 0.9, 0.9, 0.9)
                    end
                    if self.entry.isBid then
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine("Bids are NOT counted as bought until you win the auction.", 0.75, 0.88, 1.0, true)
                    end
                    GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
            end)

            buyRowPool[i] = row
        end

        row.entry = entry
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -(i - 1) * rowH)
        row:SetPoint("TOPRIGHT", scrollChild, "TOPRIGHT", 0, -(i - 1) * rowH)
        if i == 1 then
            if wheelWatchActive then
                NS.SafeSetColorTexture(row.bg, 0.16, 0.34, 0.20, 0.65)
            else
                NS.SafeSetColorTexture(row.bg, 0.22, 0.20, 0.12, 0.55)
            end
            row.idxText:SetText("|cffffd100>|r")
            row.nameText:SetTextColor(1.00, 0.85, 0.20)
        else
            if i % 2 == 0 then
                NS.SafeSetColorTexture(row.bg, 0.12, 0.14, 0.19, 0.50)
            else
                NS.SafeSetColorTexture(row.bg, 0.08, 0.09, 0.13, 0.30)
            end
            row.idxText:SetText(tostring(i) .. ".")
            row.nameText:SetTextColor(0.20, 1.00, 0.20)
        end
        row.icon:SetTexture(entry.icon or NS.FALLBACK_ICON)
        local bidPrefix = entry.isBid and "|cff55ccff[BID]|r " or ""
        row.nameText:SetText(string.format("%s%s (%d)", bidPrefix, entry.name or "Item", entry.ilvl or 0))
        row.buyoutText:SetText(NS.FormatMoney(entry.buyoutPrice))
        if db.buySortMode == "profitPct" then
            row.profitText:SetText(string.format("|cff40ff40%+.1f%%|r", GetProfitPct(entry)))
        else
            row.profitText:SetText("|cff40ff40+" .. NS.FormatMoney(entry.profit) .. "|r")
        end
        row:Show()
    end

    for i = #buyQueue + 1, #buyRowPool do
        buyRowPool[i]:Hide()
    end

    scrollChild:SetHeight(math.max(1, #buyQueue * rowH))
    if buyRefs.emptyText then
        if #buyQueue == 0 then
            if scanState ~= "idle" then
                buyRefs.emptyText:SetText("Scanning Auction House for profitable deals...")
            elseif lastScanDone then
                local minRoi = db.buyMinRoiPct or 0
                local roiSuffix = (minRoi > 0) and string.format(" and >= %d%% ROI", minRoi) or ""
                buyRefs.emptyText:SetText(string.format(
                    "No profitable items found at >= %ds profit%s (checked %d AH items).\nLower Target Profit / Min %% or enable more brackets and click Re-Scan.",
                    lastScanProfitSilver,
                    roiSuffix,
                    lastScanChecked
                ))
            else
                buyRefs.emptyText:SetText("No profitable deals queued. Open the AH and click Scan AH.")
            end
            buyRefs.emptyText:Show()
        else
            buyRefs.emptyText:Hide()
        end
    end

    if buyRefs.sessionText then
        buyRefs.sessionText:SetText(string.format(
            "Bought this session: |cffffffff%d|r items  |  Spent: %s  |  Est. Profit: |cff40ff40+%s|r",
            sessionBoughtCount,
            NS.FormatMoney(sessionSpentCopper),
            NS.FormatMoney(sessionEstProfitCopper)
        ))
    end
    if #buyQueue == 0 and scanState == "idle" and buyRefs.ScheduleLoopRescan then
        buyRefs.ScheduleLoopRescan()
    end
end

buyRefs.ScheduleLoopRescan = function()
    if buyRefs.loopPending then return end
    if not (buyRefs.loopCheck and buyRefs.loopCheck:GetChecked()) then return end
    if scanState ~= "idle" or #buyQueue > 0 or not NS.IsAuctionHouseOpen() or not (buyFrame and buyFrame:IsShown()) then
        return
    end
    if C_Timer and type(C_Timer.After) == "function" then
        buyRefs.loopPending = true
        C_Timer.After(5.0, function()
            buyRefs.loopPending = false
            if scanState == "idle" and #buyQueue == 0 and NS.IsAuctionHouseOpen() and buyFrame and buyFrame:IsShown() and buyRefs.loopCheck and buyRefs.loopCheck:GetChecked() then
                StartScan()
            end
        end)
    end
end

-------------------------------------------------------------------------------
-- Buy Queue Window Construction
-------------------------------------------------------------------------------
local function CreateBuyQueueFrame()
    if buyFrame then return buyFrame end
    local db = GetDB()

    buyFrame = CreateFrame("Frame", "SalvageCalcBuyFrame", UIParent, NS.BACKDROP_TEMPLATE)
    buyFrame:SetSize(BUY_WIDTH, BUY_HEIGHT)
    buyFrame:SetScale(db.uiScale or 1.0)
    buyFrame:SetPoint("CENTER", UIParent, "CENTER", 240, 20)
    buyFrame:SetMovable(true)
    buyFrame:EnableMouse(true)
    buyFrame:EnableMouseWheel(false)
    buyFrame:SetScript("OnMouseWheel", function()
        if wheelWatchActive then
            ExecuteBuyNext()
        end
    end)
    buyFrame:RegisterForDrag("LeftButton")
    buyFrame:SetClampedToScreen(true)
    buyFrame:SetFrameStrata("HIGH")
    if type(buyFrame.SetToplevel) == "function" then buyFrame:SetToplevel(true) end
    NS.ApplyBackdrop(buyFrame, 0.96, 0.35, 0.55, 0.78)

    buyFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    buyFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        if db and point and relPoint then
            db.buyPosition = { point = point, relativePoint = relPoint, x = x, y = y }
        end
    end)

    if type(db.buyPosition) == "table" and db.buyPosition.point then
        buyFrame:ClearAllPoints()
        buyFrame:SetPoint(
            db.buyPosition.point,
            UIParent,
            db.buyPosition.relativePoint or "CENTER",
            db.buyPosition.x or 0,
            db.buyPosition.y or 0
        )
    end

    if type(UISpecialFrames) == "table" then
        tinsert(UISpecialFrames, "SalvageCalcBuyFrame")
    end

    -- Header Bar
    local titleIcon = buyFrame:CreateTexture(nil, "ARTWORK")
    titleIcon:SetSize(20, 20)
    titleIcon:SetPoint("TOPLEFT", buyFrame, "TOPLEFT", 12, -10)
    titleIcon:SetTexture("Interface\\AddOns\\SalvageCalc\\icon")
    titleIcon:SetTexCoord(0.06, 0.94, 0.06, 0.94)

    local title = buyFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", titleIcon, "RIGHT", 6, 0)
    title:SetText("|cff55ccffSalvage|r|cffffd100Calc|r |cff88ccffBuy Queue|r")

    local closeBtn = CreateFrame("Button", nil, buyFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", buyFrame, "TOPRIGHT", -4, -4)

    local sortBtn = CreateFrame("Button", nil, buyFrame, "UIPanelButtonTemplate")
    sortBtn:SetSize(96, 22)
    sortBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    sortBtn:SetText("Sort: Profit")
    sortBtn:SetScript("OnClick", function()
        local d = GetDB()
        if d.buySortMode == "profit" then
            d.buySortMode = "profitPct"
        elseif d.buySortMode == "profitPct" then
            d.buySortMode = "price"
        elseif d.buySortMode == "price" then
            d.buySortMode = "timeLeft"
        else
            d.buySortMode = "profit"
        end
        SortBuyQueue()
        RefreshBuyQueueUI()
    end)
    buyRefs.sortBtn = sortBtn
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(sortBtn, "Sort Buy Queue", {
            "Cycles how deals are ordered:",
            "• Profit: Highest raw gold profit per item first.",
            "• Profit %: Highest ROI (profit / buyout * 100) first — best return per gold spent.",
            "• Price: Cheapest buyout / bid price first.",
            "• Time: Shortest remaining auction time first (Short <30m at top — great for bidding!)."
        })
    end

    local radarBtn = CreateFrame("Button", nil, buyFrame, "UIPanelButtonTemplate")
    radarBtn:SetSize(56, 22)
    radarBtn:SetPoint("RIGHT", sortBtn, "LEFT", -4, 0)
    radarBtn:SetText("Radar")
    radarBtn:SetScript("OnClick", function()
        if type(NS.ToggleRadarFrame) == "function" then
            NS.ToggleRadarFrame()
        end
    end)
    radarBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Bracket Radar (/sc radar)", 1, 0.82, 0)
        GameTooltip:AddLine("Compare Armor, Weapons & Rare brackets ranked by live margin right now.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    radarBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    if type(NS.CreateMainButton) == "function" then
        NS.CreateMainButton(buyFrame, radarBtn, -4)
    end

    local headerDiv = buyFrame:CreateTexture(nil, "ARTWORK")
    NS.SafeSetColorTexture(headerDiv, 0.35, 0.55, 0.78, 0.45)
    headerDiv:SetHeight(1)
    headerDiv:SetPoint("TOPLEFT", buyFrame, "TOPLEFT", 12, -38)
    headerDiv:SetPoint("TOPRIGHT", buyFrame, "TOPRIGHT", -12, -38)

    -- Controls & Safety Panel
    local ctrlPanel = CreateFrame("Frame", nil, buyFrame, NS.BACKDROP_TEMPLATE)
    ctrlPanel:SetPoint("TOPLEFT", buyFrame, "TOPLEFT", 12, -44)
    ctrlPanel:SetPoint("TOPRIGHT", buyFrame, "TOPRIGHT", -12, -44)
    ctrlPanel:SetHeight(112)
    NS.ApplyBackdrop(ctrlPanel, 0.55, 0.30, 0.35, 0.45)

    -- Row 1: Target Profit (synced!) + Gold Reserve + Arcane Salvager (synced!)
    local profitLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    profitLabel:SetPoint("TOPLEFT", ctrlPanel, "TOPLEFT", 10, -10)
    profitLabel:SetText("Profit (s):")

    local minusBtn = CreateFrame("Button", nil, ctrlPanel, "UIPanelButtonTemplate")
    minusBtn:SetSize(28, 20)
    minusBtn:SetPoint("LEFT", profitLabel, "RIGHT", 5, 0)
    minusBtn:SetText("-1s")
    minusBtn:SetScript("OnClick", function()
        local d = GetDB()
        NS.SetTargetProfitSilver((d.targetProfitSilver or 20) - 1)
    end)

    local profitBox = CreateFrame("EditBox", nil, ctrlPanel, "InputBoxTemplate")
    profitBox:SetSize(40, 20)
    profitBox:SetPoint("LEFT", minusBtn, "RIGHT", 7, 0)
    profitBox:SetAutoFocus(false)
    profitBox:SetNumeric(true)
    profitBox:SetMaxLetters(5)
    profitBox:SetJustifyH("CENTER")
    profitBox:SetScript("OnEnterPressed", function(self)
        NS.SetTargetProfitSilver(self:GetText())
        self:ClearFocus()
    end)
    profitBox:SetScript("OnEditFocusLost", function(self)
        NS.SetTargetProfitSilver(self:GetText())
    end)
    profitBox:SetScript("OnEscapePressed", function(self)
        local d = GetDB()
        self:SetText(tostring(math.floor((d.targetProfitSilver or 20) + 0.5)))
        self:ClearFocus()
    end)
    buyRefs.profitBox = profitBox

    local plusBtn = CreateFrame("Button", nil, ctrlPanel, "UIPanelButtonTemplate")
    plusBtn:SetSize(30, 20)
    plusBtn:SetPoint("LEFT", profitBox, "RIGHT", 5, 0)
    plusBtn:SetText("+1s")
    plusBtn:SetScript("OnClick", function()
        local d = GetDB()
        NS.SetTargetProfitSilver((d.targetProfitSilver or 20) + 1)
    end)

    local reserveLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    reserveLabel:SetPoint("LEFT", plusBtn, "RIGHT", 14, 0)
    reserveLabel:SetText("Keep (g):")

    local reserveBox = CreateFrame("EditBox", nil, ctrlPanel, "InputBoxTemplate")
    reserveBox:SetSize(44, 20)
    reserveBox:SetPoint("LEFT", reserveLabel, "RIGHT", 7, 0)
    reserveBox:SetAutoFocus(false)
    reserveBox:SetNumeric(true)
    reserveBox:SetMaxLetters(6)
    reserveBox:SetJustifyH("CENTER")
    local function CommitReserve(box)
        local d = GetDB()
        local val = tonumber(box:GetText()) or 0
        d.buyGoldReserveGold = math.max(0, math.floor(val + 0.5))
        statusOverrideText = nil
        RefreshBuyQueueUI()
    end
    reserveBox:SetScript("OnEnterPressed", function(self) CommitReserve(self); self:ClearFocus() end)
    reserveBox:SetScript("OnEditFocusLost", CommitReserve)
    reserveBox:SetScript("OnEscapePressed", function(self)
        local d = GetDB()
        self:SetText(tostring(math.floor((d.buyGoldReserveGold or 0) + 0.5)))
        self:ClearFocus()
    end)
    reserveBox:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Minimum Gold to Keep", 1, 0.82, 0)
        GameTooltip:AddLine("Always keep at least this much gold in your bags — buying stops before dropping below it (0 = no limit).", 1, 1, 1, true)
        GameTooltip:AddLine("Current gold: " .. NS.FormatMoney(GetCurrentMoney()), 0.75, 0.90, 1.0)
        GameTooltip:Show()
    end)
    reserveBox:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buyRefs.reserveBox = reserveBox

    local salvagerCheck = CreateFrame("CheckButton", nil, ctrlPanel, "UICheckButtonTemplate")
    salvagerCheck:SetSize(22, 22)
    salvagerCheck:SetPoint("LEFT", reserveBox, "RIGHT", 12, 0)
    salvagerCheck:SetScript("OnClick", function(self)
        local d = GetDB()
        d.salvagerActive = self:GetChecked() and true or false
        if type(NS.RefreshMainUI) == "function" then
            NS.RefreshMainUI()
        end
        if type(NS.OnSalvagerActiveChanged) == "function" then
            NS.OnSalvagerActiveChanged()
        end
    end)
    salvagerCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        local d = GetDB()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Arcane Salvager Bonus", 1, 0.82, 0)
        GameTooltip:AddLine(
            string.format("Include +%.2g avg Dust/Essence bonus when evaluating AH deals (synced with main window).", d.salvagerBonus or 0.5),
            1, 1, 1, true
        )
        GameTooltip:Show()
    end)
    salvagerCheck:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buyRefs.salvagerCheck = salvagerCheck

    local salvagerLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    salvagerLabel:SetPoint("LEFT", salvagerCheck, "RIGHT", 1, 0)
    salvagerLabel:SetText("Arcane Salvager (+0.5)")
    buyRefs.salvagerLabel = salvagerLabel

    local includeRareCheck = CreateFrame("CheckButton", nil, ctrlPanel, "UICheckButtonTemplate")
    includeRareCheck:SetSize(22, 22)
    includeRareCheck:SetPoint("LEFT", salvagerLabel, "RIGHT", 8, 0)
    includeRareCheck:SetScript("OnClick", function(self)
        local d = GetDB()
        d.buyIncludeRare = self:GetChecked() and true or false
        RebuildQueueFromScannedDeals()
    end)
    includeRareCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Include Rare (Blue) Items", 1, 0.82, 0)
        GameTooltip:AddLine("Also scans and evaluates Rare (blue) gear using Shard/Essence disenchant tables (off by default).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    includeRareCheck:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buyRefs.includeRareCheck = includeRareCheck

    local includeRareLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    includeRareLabel:SetPoint("LEFT", includeRareCheck, "RIGHT", 1, 0)
    includeRareLabel:SetText("Inc. Rare")

    -- Row 2: Stop at Session Cap + Skip High Risk + Include Weapons
    local capCheck = CreateFrame("CheckButton", nil, ctrlPanel, "UICheckButtonTemplate")
    capCheck:SetSize(22, 22)
    capCheck:SetPoint("TOPLEFT", ctrlPanel, "TOPLEFT", 8, -33)
    capCheck:SetScript("OnClick", function(self)
        local d = GetDB()
        d.buyUseSessionCap = self:GetChecked() and true or false
        if IsSessionCapReached() and wheelWatchActive then
            StopWheelWatch(string.format("|cffff6666Session cap reached (%d/%d) — buying paused.|r", GetEffectiveSessionCount(), d.buySessionCap))
        end
        RefreshBuyQueueUI()
    end)
    buyRefs.capCheck = capCheck
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(capCheck, "Stop at Session Cap", {
            "Pauses buying automatically once your Uncommon items (bags + mailbox) reach the target number.",
            "Helps prevent overbuying more gear than you want to disenchant in one session."
        })
    end

    local capLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    capLabel:SetPoint("LEFT", capCheck, "RIGHT", 1, 0)
    capLabel:SetText("Cap:")

    local capBox = CreateFrame("EditBox", nil, ctrlPanel, "InputBoxTemplate")
    capBox:SetSize(42, 18)
    capBox:SetPoint("LEFT", capLabel, "RIGHT", 6, 0)
    capBox:SetAutoFocus(false)
    capBox:SetNumeric(true)
    capBox:SetMaxLetters(4)
    capBox:SetJustifyH("CENTER")
    local function CommitCap(box)
        local d = GetDB()
        local val = tonumber(box:GetText()) or 200
        d.buySessionCap = math.max(1, math.floor(val + 0.5))
        RefreshBuyQueueUI()
    end
    capBox:SetScript("OnEnterPressed", function(self) CommitCap(self); self:ClearFocus() end)
    capBox:SetScript("OnEditFocusLost", CommitCap)
    capBox:SetScript("OnEscapePressed", function(self)
        local d = GetDB()
        self:SetText(tostring(math.floor((d.buySessionCap or 200) + 0.5)))
        self:ClearFocus()
    end)
    buyRefs.capBox = capBox

    local capCountText = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    capCountText:SetPoint("LEFT", capBox, "RIGHT", 5, 0)
    buyRefs.capCountText = capCountText

    local skipHighRiskCheck = CreateFrame("CheckButton", nil, ctrlPanel, "UICheckButtonTemplate")
    skipHighRiskCheck:SetSize(22, 22)
    skipHighRiskCheck:SetPoint("LEFT", capCountText, "RIGHT", 12, 0)
    skipHighRiskCheck:SetScript("OnClick", function(self)
        local d = GetDB()
        d.buySkipHighRisk = self:GetChecked() and true or false
        RebuildQueueFromScannedDeals()
    end)
    buyRefs.skipHighRiskCheck = skipHighRiskCheck
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(skipHighRiskCheck, "Skip High Risk (ilvl 56–65)", {
            "Hides ilvl 56–65 brackets from scans and the queue.",
            "These items rely heavily on volatile Essence/Shard rolls and cost more gold per click — recommended off only for larger batches."
        })
    end

    local skipHighRiskLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    skipHighRiskLabel:SetPoint("LEFT", skipHighRiskCheck, "RIGHT", 1, 0)
    skipHighRiskLabel:SetText("Skip High Risk (56-65)")

    local includeWeaponsCheck = CreateFrame("CheckButton", nil, ctrlPanel, "UICheckButtonTemplate")
    includeWeaponsCheck:SetSize(22, 22)
    includeWeaponsCheck:SetPoint("LEFT", skipHighRiskLabel, "RIGHT", 12, 0)
    includeWeaponsCheck:SetScript("OnClick", function(self)
        local d = GetDB()
        d.buyIncludeWeapons = self:GetChecked() and true or false
        if type(NS.OnBuyQueueIncludeWeaponsChanged) == "function" then
            NS.OnBuyQueueIncludeWeaponsChanged()
        end
        RebuildQueueFromScannedDeals()
    end)
    buyRefs.includeWeaponsCheck = includeWeaponsCheck
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(includeWeaponsCheck, "Include Weapons (Synced)", {
            "Includes Uncommon Weapons in AH scans using their real 20% Dust / 75% Essence / 5% Shard drop table.",
            "Two-way synced with the Include Weapons checkbox in the Main window."
        })
    end

    local includeWeaponsLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    includeWeaponsLabel:SetPoint("LEFT", includeWeaponsCheck, "RIGHT", 1, 0)
    includeWeaponsLabel:SetText("Include Weapons")

    local loopCheck = CreateFrame("CheckButton", nil, ctrlPanel, "UICheckButtonTemplate")
    loopCheck:SetSize(22, 22)
    loopCheck:SetPoint("LEFT", includeWeaponsLabel, "RIGHT", 8, 0)
    loopCheck:SetScript("OnClick", function(self)
        if self:GetChecked() and buyRefs.ScheduleLoopRescan then
            buyRefs.ScheduleLoopRescan()
        end
    end)
    loopCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Smart Loop Scan", 1, 0.82, 0)
        GameTooltip:AddLine("Automatically restarts Scan AH after 5s whenever the queue is empty.", 1, 1, 1, true)
        GameTooltip:AddLine("Pauses automatically while deals remain in the queue so nothing disappears while buying.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    loopCheck:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buyRefs.loopCheck = loopCheck

    local loopLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    loopLabel:SetPoint("LEFT", loopCheck, "RIGHT", 1, 0)
    loopLabel:SetText("Loop")

    -- Row 3: Individual Bracket Toggles (26-30 .. 61-65)
    local brLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    brLabel:SetPoint("TOPLEFT", ctrlPanel, "TOPLEFT", 10, -61)
    brLabel:SetText("Brackets:")

    local prevBtn = brLabel
    for idx = #NS.BRACKETS, 1, -1 do
        local b = NS.BRACKETS[idx]
        local bBtn = CreateFrame("Button", nil, ctrlPanel, "UIPanelButtonTemplate")
        bBtn:SetSize(48, 18)
        if prevBtn == brLabel then
            bBtn:SetPoint("LEFT", brLabel, "RIGHT", 6, 0)
        else
            bBtn:SetPoint("LEFT", prevBtn, "RIGHT", 3, 0)
        end
        bBtn:SetScript("OnClick", function()
            local d = GetDB()
            d.buyEnabledBrackets[b.id] = not d.buyEnabledBrackets[b.id]
            RebuildQueueFromScannedDeals()
        end)
        bBtn:SetScript("OnEnter", function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(string.format("ilvl %d-%d (Req %d-%d)", b.minIlvl, b.maxIlvl, b.minReq, b.maxReq), 1, 0.82, 0)
            GameTooltip:AddLine("Click to show/hide this bracket immediately and include/exclude it in AH scans.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        bBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        bracketToggleBtns[b.id] = bBtn
        prevBtn = bBtn
    end

    -- Row 4: Safe Mode + Min ROI % + Unhide Skipped (fits cleanly at all window widths)
    local safeModeCheck = CreateFrame("CheckButton", nil, ctrlPanel, "UICheckButtonTemplate")
    safeModeCheck:SetSize(22, 22)
    safeModeCheck:SetPoint("TOPLEFT", ctrlPanel, "TOPLEFT", 8, -84)
    safeModeCheck:SetScript("OnClick", function(self)
        local d = GetDB()
        d.conservativeMode = self:GetChecked() and true or false
        if type(NS.RefreshMainUI) == "function" then
            NS.RefreshMainUI()
        end
        RebuildQueueFromScannedDeals()
        if d.conservativeMode then
            NS.PrintMsg("Safe Mode: |cff40ff40ON|r (lowest main drop only for a safe floor).")
        else
            NS.PrintMsg("Safe Mode: |cffffd100OFF|r (standard EV across Dust, Essence, and Shards).")
        end
    end)
    safeModeCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Safe Mode (Lowest Drop Floor)", 1, 0.82, 0)
        GameTooltip:AddLine("Off (default): Standard EV across Dust, Essence, and Shards.", 1, 1, 1, true)
        GameTooltip:AddLine("On: Values both Armor and Weapons using only the lower-value main drop (Dust vs. Essence), ignoring Shards for a true conservative floor.", 0.75, 0.90, 1.0, true)
        GameTooltip:Show()
    end)
    safeModeCheck:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buyRefs.safeModeCheck = safeModeCheck

    local safeModeLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    safeModeLabel:SetPoint("LEFT", safeModeCheck, "RIGHT", 1, 0)
    safeModeLabel:SetText("Safe Mode")

    local minRoiLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    minRoiLabel:SetPoint("LEFT", safeModeLabel, "RIGHT", 10, 0)
    minRoiLabel:SetText("Min %:")

    local minRoiBox = CreateFrame("EditBox", nil, ctrlPanel, "InputBoxTemplate")
    minRoiBox:SetSize(34, 18)
    minRoiBox:SetPoint("LEFT", minRoiLabel, "RIGHT", 6, 0)
    minRoiBox:SetAutoFocus(false)
    minRoiBox:SetNumeric(true)
    minRoiBox:SetMaxLetters(4)
    minRoiBox:SetJustifyH("CENTER")
    local function CommitMinRoi(box)
        local d = GetDB()
        local val = tonumber(box:GetText()) or 0
        d.buyMinRoiPct = math.max(0, math.floor(val + 0.5))
        RebuildQueueFromScannedDeals()
    end
    minRoiBox:SetScript("OnEnterPressed", function(self) CommitMinRoi(self); self:ClearFocus() end)
    minRoiBox:SetScript("OnEditFocusLost", CommitMinRoi)
    minRoiBox:SetScript("OnEscapePressed", function(self)
        local d = GetDB()
        local mr = d.buyMinRoiPct or 0
        self:SetText(mr > 0 and tostring(mr) or "")
        self:ClearFocus()
    end)
    minRoiBox:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Minimum ROI / Profit %", 1, 0.82, 0)
        GameTooltip:AddLine("Only show deals with at least this Profit % (profit / buyout * 100). Leave empty or 0 for no minimum.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    minRoiBox:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buyRefs.minRoiBox = minRoiBox

    local includeBidsCheck = CreateFrame("CheckButton", nil, ctrlPanel, "UICheckButtonTemplate")
    includeBidsCheck:SetSize(22, 22)
    includeBidsCheck:SetPoint("LEFT", minRoiBox, "RIGHT", 10, 0)
    includeBidsCheck:SetScript("OnClick", function(self)
        local d = GetDB()
        d.buyIncludeBids = self:GetChecked() and true or false
        RebuildQueueFromScannedDeals()
    end)
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(includeBidsCheck, "Include Bid-Only Auctions", {
            "Off (default): Shows instant buyout auctions only.",
            "On: Also includes bid-only auctions (no buyout) marked with [BID].",
            "Skips auctions where you are already high bidder, shows Time Left in tooltips, and never counts a bid as bought until you win."
        })
    end
    buyRefs.includeBidsCheck = includeBidsCheck

    local includeBidsLabel = ctrlPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    includeBidsLabel:SetPoint("LEFT", includeBidsCheck, "RIGHT", 1, 0)
    includeBidsLabel:SetText("Inc. Bids")

    local resetSkippedBtn = CreateFrame("Button", nil, ctrlPanel, "UIPanelButtonTemplate")
    resetSkippedBtn:SetSize(78, 20)
    resetSkippedBtn:SetPoint("RIGHT", ctrlPanel, "RIGHT", -8, 0)
    resetSkippedBtn:SetPoint("TOP", safeModeCheck, "TOP", 0, -1)
    resetSkippedBtn:SetText("Unhide")
    resetSkippedBtn:SetScript("OnClick", function()
        skippedKeys = {}
        RebuildQueueFromScannedDeals()
        NS.PrintMsg("Cleared skipped Buy Queue auctions.")
    end)
    resetSkippedBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Unhide Skipped Auctions", 1, 0.82, 0)
        GameTooltip:AddLine("Restores auctions hidden with Skip during this session (permanent Blacklist is managed in DE Queue).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    resetSkippedBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buyRefs.resetSkippedBtn = resetSkippedBtn

    local buyBindBtn = CreateFrame("Button", nil, ctrlPanel, "UIPanelButtonTemplate")
    buyBindBtn:SetSize(92, 20)
    buyBindBtn:SetPoint("RIGHT", resetSkippedBtn, "LEFT", -6, 0)
    buyBindBtn:SetText("Bind Key")
    buyRefs.bindBtn = buyBindBtn
    buyRefs.UpdateBindButtonText = function()
        if not buyRefs.bindBtn then return end
        local key1 = GetBindingKey and GetBindingKey("CLICK SalvageCalcBuyNextBtn:LeftButton")
        buyRefs.bindBtn:SetText(key1 and ("Key: " .. key1) or "Bind Key")
    end
    local function CancelBuyBindListening(btn)
        if not btn then return end
        btn.listening = false
        btn:EnableKeyboard(false)
        if btn.SetPropagateKeyboardInput then
            btn:SetPropagateKeyboardInput(true)
        end
        buyRefs.UpdateBindButtonText()
    end
    buyBindBtn:SetScript("OnClick", function(self)
        if NS.IsInCombat() then
            NS.PrintMsg("Cannot change keybinds while in combat.")
            return
        end
        if self.listening then
            CancelBuyBindListening(self)
        else
            self.listening = true
            self:SetText("Press key...")
            self:EnableKeyboard(true)
            if self.SetPropagateKeyboardInput then
                self:SetPropagateKeyboardInput(false)
            end
        end
    end)
    buyBindBtn:SetScript("OnHide", function(self)
        if self.listening then
            CancelBuyBindListening(self)
        end
    end)
    buyBindBtn:SetScript("OnKeyDown", function(self, key)
        if not self.listening then return end
        if key == "LSHIFT" or key == "RSHIFT" or key == "LCTRL" or key == "RCTRL" or key == "LALT" or key == "RALT" or key == "UNKNOWN" then
            return
        end
        if NS.IsInCombat() then
            CancelBuyBindListening(self)
            NS.PrintMsg("Cannot change keybinds while in combat.")
            return
        end
        self.listening = false
        self:EnableKeyboard(false)
        if self.SetPropagateKeyboardInput then
            self:SetPropagateKeyboardInput(true)
        end
        if key == "ESCAPE" then
            if GetBindingKey and SetBinding and SaveBindings and GetCurrentBindingSet then
                local oldKey = GetBindingKey("CLICK SalvageCalcBuyNextBtn:LeftButton")
                if oldKey then
                    SetBinding(oldKey)
                    SaveBindings(GetCurrentBindingSet())
                end
            end
            buyRefs.UpdateBindButtonText()
            return
        end
        local prefix = ""
        if IsAltKeyDown and IsAltKeyDown() then prefix = prefix .. "ALT-" end
        if IsControlKeyDown and IsControlKeyDown() then prefix = prefix .. "CTRL-" end
        if IsShiftKeyDown and IsShiftKeyDown() then prefix = prefix .. "SHIFT-" end
        local fullKey = prefix .. key
        if GetBindingKey and SetBinding and SetBindingClick and SaveBindings and GetCurrentBindingSet then
            local oldKey = GetBindingKey("CLICK SalvageCalcBuyNextBtn:LeftButton")
            if oldKey then
                SetBinding(oldKey)
            end
            SetBindingClick(fullKey, "SalvageCalcBuyNextBtn", "LeftButton")
            SaveBindings(GetCurrentBindingSet())
        end
        buyRefs.UpdateBindButtonText()
    end)
    buyBindBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Buy Next Keybind", 1, 0.82, 0)
        GameTooltip:AddLine("Click, then press any key (or ALT/CTRL/SHIFT combo) to bind Buy Next.", 1, 1, 1, true)
        GameTooltip:AddLine("Press ESC while listening to clear the keybind.", 0.75, 0.85, 1.0, true)
        GameTooltip:AddLine("Also available under Options -> Key Bindings -> AddOns -> SalvageCalc.", 0.65, 0.65, 0.65, true)
        GameTooltip:Show()
    end)
    buyBindBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buyRefs.UpdateBindButtonText()

    -- Status Banner
    local statusText = buyFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusText:SetPoint("TOPLEFT", buyFrame, "TOPLEFT", 14, -162)
    statusText:SetPoint("TOPRIGHT", buyFrame, "TOPRIGHT", -14, -162)
    statusText:SetJustifyH("LEFT")
    buyRefs.statusText = statusText

    -- Queue List Box
    local listFrame = CreateFrame("Frame", nil, buyFrame, NS.BACKDROP_TEMPLATE)
    listFrame:SetPoint("TOPLEFT", buyFrame, "TOPLEFT", 12, -182)
    listFrame:SetPoint("BOTTOMRIGHT", buyFrame, "BOTTOMRIGHT", -12, 68)
    NS.ApplyBackdrop(listFrame, 0.65, 0.30, 0.36, 0.48)
    buyRefs.listFrame = listFrame

    local colHdrBg = listFrame:CreateTexture(nil, "BACKGROUND")
    NS.SafeSetColorTexture(colHdrBg, 0.16, 0.21, 0.30, 0.80)
    colHdrBg:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 4, -4)
    colHdrBg:SetPoint("TOPRIGHT", listFrame, "TOPRIGHT", -4, -4)
    colHdrBg:SetHeight(20)
    buyRefs.colHdrBg = colHdrBg

    local function MakeHdr(text, point, rel, relPoint, x)
        local fs = listFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint(point, rel, relPoint, x, 0)
        fs:SetText(text)
        return fs
    end
    buyRefs.hdrItem = MakeHdr("Item (ilvl)", "LEFT", colHdrBg, "LEFT", 32)
    buyRefs.hdrBuyout = MakeHdr("Buyout",      "RIGHT", colHdrBg, "RIGHT", -170)
    buyRefs.hdrProfit = MakeHdr("Est. Profit", "RIGHT", colHdrBg, "RIGHT", -80)
    buyRefs.hdrSkip = MakeHdr("Skip",        "RIGHT", colHdrBg, "RIGHT", -32)

    local scrollFrame = CreateFrame("ScrollFrame", "SalvageCalcBuyScrollFrame", listFrame, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 6, -26)
    scrollFrame:SetPoint("BOTTOMRIGHT", listFrame, "BOTTOMRIGHT", -24, 6)
    buyRefs.scrollFrame = scrollFrame

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(BUY_WIDTH - 54, 1)
    scrollFrame:SetScrollChild(scrollChild)
    buyRefs.scrollChild = scrollChild

    local emptyText = listFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyText:SetPoint("CENTER", listFrame, "CENTER", -10, -8)
    emptyText:SetText("No profitable deals queued. Open the AH and click Scan AH.")
    buyRefs.emptyText = emptyText

    -- Session Summary Bar
    local sessionText = buyFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sessionText:SetPoint("BOTTOMLEFT", buyFrame, "BOTTOMLEFT", 14, 46)
    sessionText:SetPoint("BOTTOMRIGHT", buyFrame, "BOTTOMRIGHT", -14, 46)
    sessionText:SetJustifyH("LEFT")
    buyRefs.sessionText = sessionText

    -- Bottom Action Buttons: [Start / Watch]  [Buy Next (X)]  [Scan AH]
    local watchBtn = CreateFrame("Button", nil, buyFrame, "UIPanelButtonTemplate")
    watchBtn:SetSize(136, 28)
    watchBtn:SetPoint("BOTTOMLEFT", buyFrame, "BOTTOMLEFT", 12, 12)
    watchBtn:SetText("Start / Watch")
    watchBtn:SetScript("OnClick", function()
        if wheelWatchActive then
            StopWheelWatch()
        else
            StartWheelWatch()
        end
    end)
    watchBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Mouse-Wheel Buying (Spin Anywhere)", 1, 0.82, 0)
        GameTooltip:AddLine("When active, each mouse-wheel notch anywhere on screen clicks Buy Next.", 1, 1, 1, true)
        GameTooltip:AddLine("Click STOP (or close AH / enter combat) to restore normal scrolling immediately.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    watchBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buyRefs.watchBtn = watchBtn

    local buyNextBtn = CreateFrame("Button", "SalvageCalcBuyNextBtn", buyFrame, "UIPanelButtonTemplate")
    buyNextBtn:SetSize(244, 28)
    buyNextBtn:SetPoint("BOTTOM", buyFrame, "BOTTOM", 4, 12)
    buyNextBtn:SetText("Buy Next (0)")
    buyNextBtn:SetScript("OnClick", function()
        ExecuteBuyNext()
    end)
    buyNextBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Buy Next Deal (1 Hardware Event)", 1, 0.82, 0)
        GameTooltip:AddLine("Re-verifies auction price, target profit, gold reserve, and session cap before buying.", 1, 1, 1, true)
        local key1 = GetBindingKey and GetBindingKey("CLICK SalvageCalcBuyNextBtn:LeftButton")
        if key1 then
            GameTooltip:AddLine("Keybind: " .. key1, 0.35, 1.0, 0.45)
        end
        GameTooltip:Show()
    end)
    buyNextBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buyRefs.buyNextBtn = buyNextBtn

    local scanBtn = CreateFrame("Button", nil, buyFrame, "UIPanelButtonTemplate")
    scanBtn:SetSize(128, 28)
    scanBtn:SetPoint("BOTTOMRIGHT", buyFrame, "BOTTOMRIGHT", -12, 12)
    scanBtn:SetText("Scan AH")
    scanBtn:SetScript("OnClick", function()
        if scanState ~= "idle" then
            StopScan()
        else
            StartScan()
        end
    end)
    buyRefs.scanBtn = scanBtn

    buyFrame:SetScript("OnShow", function()
        NS.RefreshLivePrices()
        RefreshBuyQueueUI()
        if buyRefs.UpdateBindButtonText then
            buyRefs.UpdateBindButtonText()
        end
        if type(NS.ApplyAppearance) == "function" then
            NS.ApplyAppearance()
        end
    end)
    buyFrame:SetScript("OnHide", function()
        StopWheelWatch()
    end)

    buyFrame:Hide()
    if type(NS.MakeWindowResizable) == "function" then
        NS.MakeWindowResizable(buyFrame, "buyqueue", 520, 260, 1000, 860, function(w, h)
            local innerW = math.max(300, w - 54)
            if buyRefs.scrollChild then
                buyRefs.scrollChild:SetWidth(innerW)
                if buyRefs.scrollChild:GetParent() and type(buyRefs.scrollChild:GetParent().UpdateScrollChildRect) == "function" then
                    buyRefs.scrollChild:GetParent():UpdateScrollChildRect()
                end
            end
            local colW = math.max(82, math.floor(innerW * 0.18))
            local hdrBg = buyRefs.colHdrBg
            if buyRefs.hdrProfit and hdrBg then
                buyRefs.hdrProfit:ClearAllPoints()
                buyRefs.hdrProfit:SetPoint("RIGHT", hdrBg, "RIGHT", -74, 0)
            end
            if buyRefs.hdrBuyout and hdrBg then
                buyRefs.hdrBuyout:ClearAllPoints()
                buyRefs.hdrBuyout:SetPoint("RIGHT", hdrBg, "RIGHT", -(74 + colW + 12), 0)
            end
            for _, row in ipairs(rowPool or {}) do
                if row.profitText then row.profitText:SetWidth(colW) end
                if row.buyoutText then row.buyoutText:SetWidth(colW) end
            end
            if buyRefs.buyNextBtn then
                buyRefs.buyNextBtn:SetWidth(math.max(160, w - 300))
            end
        end)
    end
    return buyFrame
end

local function ToggleBuyQueueFrame(forceState)
    local frame = CreateBuyQueueFrame()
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
-- Events & Namespace Hooks
-------------------------------------------------------------------------------
local buyEventFrame = CreateFrame("Frame")
NS.SafeRegisterEvent(buyEventFrame, "AUCTION_HOUSE_SHOW")
NS.SafeRegisterEvent(buyEventFrame, "AUCTION_HOUSE_CLOSED")
NS.SafeRegisterEvent(buyEventFrame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
NS.SafeRegisterEvent(buyEventFrame, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
NS.SafeRegisterEvent(buyEventFrame, "ITEM_SEARCH_RESULTS_UPDATED")
NS.SafeRegisterEvent(buyEventFrame, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
NS.SafeRegisterEvent(buyEventFrame, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
NS.SafeRegisterEvent(buyEventFrame, "AUCTION_ITEM_LIST_UPDATE")
NS.SafeRegisterEvent(buyEventFrame, "PLAYER_REGEN_DISABLED")
NS.SafeRegisterEvent(buyEventFrame, "PLAYER_MONEY")
NS.SafeRegisterEvent(buyEventFrame, "AUCTION_HOUSE_PURCHASE_COMPLETED")
NS.SafeRegisterEvent(buyEventFrame, "AUCTION_HOUSE_AUCTION_REMOVED")
NS.SafeRegisterEvent(buyEventFrame, "UI_ERROR_MESSAGE")
NS.SafeRegisterEvent(buyEventFrame, "CHAT_MSG_SYSTEM")

buyEventFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "AUCTION_HOUSE_SHOW" then
        statusOverrideText = nil
        if buyFrame and buyFrame:IsShown() then
            RefreshBuyQueueUI()
        end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        pendingPurchase = nil
        StopWheelWatch()
        StopScan(true)
        legacyLoadedPage = -1
        if buyFrame and buyFrame:IsShown() then
            RefreshBuyQueueUI()
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if wheelWatchActive then
            StopWheelWatch("|cffff6666Entered combat — mouse-wheel buying cleared.|r")
        end
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        if scanState == "browsing" then
            ProcessModernBrowseResults(scanToken)
        end
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        if scanState == "fetching" then
            ProcessModernItemSearchResults(arg1)
        end
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        if scanState == "fetching" and modernWaitingThrottle then
            modernWaitingThrottle = false
            QueryNextModernCandidate(scanToken)
        end
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        if scanState == "fetching" then
            local cand = modernCandidates[modernCandidateIdx]
            if cand and not cand._processed and not cand._retried then
                cand._retried = true
                modernCandidateIdx = modernCandidateIdx - 1
                modernWaitingThrottle = true
                local token = scanToken
                if C_Timer and type(C_Timer.After) == "function" then
                    C_Timer.After(0.55, function()
                        if token == scanToken and scanState == "fetching" and modernWaitingThrottle then
                            modernWaitingThrottle = false
                            QueryNextModernCandidate(token)
                        end
                    end)
                end
            end
        end
    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
        ProcessLegacyAuctionListUpdate()
    elseif event == "PLAYER_MONEY" then
        if pendingPurchase then
            local nowMoney = GetCurrentMoney()
            if nowMoney < (pendingPurchase.moneyBefore or 0) then
                ConfirmPendingPurchase()
                return
            end
        end
        if buyFrame and buyFrame:IsShown() then
            UpdateBuyActionButton()
            UpdateBuyStatusText()
        end
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        if pendingPurchase and (arg1 == nil or pendingPurchase.auctionID == nil or arg1 == pendingPurchase.auctionID) then
            ConfirmPendingPurchase()
        end
    elseif event == "AUCTION_HOUSE_AUCTION_REMOVED" then
        if pendingPurchase and pendingPurchase.auctionID and arg1 == pendingPurchase.auctionID then
            CancelPendingPurchase("|cffff9900Auction no longer exists or already sold — not counted.|r")
        end
    elseif event == "UI_ERROR_MESSAGE" then
        if pendingPurchase then
            local errMsg = (type(arg2) == "string" and arg2) or (type(arg1) == "string" and arg1) or nil
            if errMsg then
                CancelPendingPurchase("|cffff9900" .. errMsg .. " — not counted.|r")
            else
                CancelPendingPurchase()
            end
        end
    elseif event == "CHAT_MSG_SYSTEM" then
        if pendingPurchase and type(arg1) == "string" then
            if (ERR_AUCTION_BID_PLACED and arg1 == ERR_AUCTION_BID_PLACED)
                or (ERR_AUCTION_WON_S and arg1:find(ERR_AUCTION_WON_S:gsub("%%s", ""), 1, true))
            then
                ConfirmPendingPurchase()
            end
        end
    end
end)

-- Register callbacks on shared NS
NS.ToggleBuyQueueFrame = ToggleBuyQueueFrame

NS.OnScaleChanged = function(targetScale)
    if buyFrame and not NS.IsInCombat() then
        buyFrame:SetScale(targetScale)
    end
end

NS.OnResetPositions = function()
    local db = GetDB()
    db.buyPosition = nil
    if buyFrame then
        buyFrame:ClearAllPoints()
        buyFrame:SetPoint("CENTER", UIParent, "CENTER", 240, 20)
    end
end

RebuildQueueFromScannedDeals = function()
    local db = GetDB()
    local kept = {}
    for _, entry in ipairs(scannedDeals) do
        if not entry._removed and not skippedKeys[entry.uniqueKey] and not boughtKeys[entry.uniqueKey]
            and (not entry.isBid or db.buyIncludeBids)
        then
            local eval = EvaluateDeal(entry.itemLink, entry.itemID, entry.ilvl, entry.buyoutPrice, entry.isWeapon)
            if eval then
                entry.breakEven = eval.breakEven
                entry.profit = eval.profit
                tinsert(kept, entry)
            end
        end
    end
    buyQueue = kept
    SortBuyQueue()
    if buyRefs.scrollFrame and type(buyRefs.scrollFrame.SetVerticalScroll) == "function" then
        pcall(buyRefs.scrollFrame.SetVerticalScroll, buyRefs.scrollFrame, 0)
    end
    if buyFrame and buyFrame:IsShown() then
        RefreshBuyQueueUI()
    end
end

NS.OnTargetProfitChanged = function()
    if buyFrame and buyFrame:IsShown() then
        RebuildQueueFromScannedDeals()
    end
end

NS.OnSalvagerActiveChanged = function()
    if buyFrame and buyFrame:IsShown() then
        RebuildQueueFromScannedDeals()
    end
end

NS.OnIncludeWeaponsChanged = function()
    if buyFrame and buyFrame:IsShown() then
        RebuildQueueFromScannedDeals()
    end
end

NS.OnSessionCountUpdated = function()
    if buyFrame and buyFrame:IsShown() then
        if IsSessionCapReached() and wheelWatchActive then
            local db = GetDB()
            StopWheelWatch(string.format("|cffff6666Session cap reached (%d/%d) — buying paused.|r", GetEffectiveSessionCount(), db.buySessionCap))
        end
        UpdateBuyControlsUI()
        UpdateWatchButtonUI()
        UpdateBuyActionButton()
        UpdateBuyStatusText()
    end
end

NS.OnBlacklistChanged = function()
    if buyFrame and buyFrame:IsShown() then
        RebuildQueueFromScannedDeals()
    end
end

NS.OnDEHistoryReset = function(isLifetime)
    sessionBoughtCount = 0
    sessionSpentCopper = 0
    sessionEstProfitCopper = 0
    if isLifetime then
        boughtKeys = {}
    end
    UpdateBuyControlsUI()
    UpdateWatchButtonUI()
    UpdateBuyActionButton()
    UpdateBuyStatusText()
    if buyFrame and buyFrame:IsShown() and RefreshBuyQueueUI then
        RefreshBuyQueueUI()
    end
end
