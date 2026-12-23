local ADDON_NAME, NS = ...
ADDON_NAME = ADDON_NAME or "SalvageCalc"
NS = NS or {}

local DASH_WIDTH = 740
local DASH_HEIGHT = 562
local MAX_CHART_POINTS = 30

local ESSENCE_PAIRS = {
    { label = "Astral",  lesserID = 10998, greaterID = 11082 },
    { label = "Mystic",  lesserID = 11134, greaterID = 11135 },
    { label = "Nether",  lesserID = 11174, greaterID = 11175 },
    { label = "Eternal", lesserID = 16202, greaterID = 16203 },
}

local dashFrame = nil
local dashRefs = {}
local dashRange = "7d"      -- "session", "7d", "14d", "30d", "all"
local dashChartMode = "cumul" -- "cumul", "daily", "ev", "hours"
local dashPriceMode = "live"  -- "live" (current AH prices) or "locked" (DE-time prices)

local function FormatGoldShort(copper)
    copper = math.floor((copper or 0) + 0.5)
    local sign = copper < 0 and "-" or ""
    local absC = math.abs(copper)
    local g = math.floor(absC / 10000)
    local s = math.floor((absC % 10000) / 100)
    if g >= 10 then
        return string.format("%s%dg", sign, g)
    elseif g > 0 then
        return string.format("%s%dg %ds", sign, g, s)
    else
        return string.format("%s%ds", sign, s)
    end
end

local function FormatMoneySigned(copper)
    local c = math.floor((copper or 0) + 0.5)
    local fmt = NS.FormatMoney
    if c > 0 then
        return "|cff40ff40+" .. (fmt and fmt(c) or tostring(c)) .. "|r"
    elseif c < 0 then
        return "|cffff5555-" .. (fmt and fmt(math.abs(c)) or tostring(math.abs(c))) .. "|r"
    end
    return "|cffffffff0c|r"
end

local function SetTabButtonActive(btn, active)
    if not btn then return end
    if active then
        btn:Disable()
        local fs = btn:GetFontString()
        if fs then fs:SetTextColor(0.45, 1.0, 0.45) end
    else
        btn:Enable()
        local fs = btn:GetFontString()
        if fs then fs:SetTextColor(1.0, 0.82, 0.0) end
    end
end

local function ParseDayKeyToTime(dayKey)
    if type(dayKey) ~= "string" then return nil end
    local y, m, d = dayKey:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not y then return nil end
    if type(time) == "function" then
        return time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
    end
    return nil
end

local function FormatDayShort(dayKey)
    local y, m, d = tostring(dayKey):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if m and d then
        return d .. "/" .. m
    end
    return tostring(dayKey)
end

local function SyncDashPrefsFromDB()
    local db = NS.GetDB and NS.GetDB() or SalvageCalcDB
    if type(db) == "table" then
        if type(db.dashRange) == "string" then dashRange = db.dashRange end
        if type(db.dashChartMode) == "string" then dashChartMode = db.dashChartMode end
        if type(db.dashPriceMode) == "string" then dashPriceMode = db.dashPriceMode end
    end
end

local function SaveDashPref(key, val)
    local db = NS.GetDB and NS.GetDB() or SalvageCalcDB
    if type(db) == "table" then
        db[key] = val
    end
end

local function GatherDashboardData()
    local db = NS.GetDB and NS.GetDB() or SalvageCalcDB or {}
    local ahCut = NS.AH_CUT_MULTIPLIER or 0.95
    local summary = {
        deCount = 0,
        buyCount = 0,
        spent = 0,
        lootNet = 0,
        evNet = 0,
        soldCount = 0,
        soldGold = 0,
        mats = {},
        brackets = {},
        series = {},
        hourlySeries = {},
    }

    if dashRange == "session" then
        local s = (NS.Analytics and NS.Analytics.session) or {}
        summary.deCount = s.deCount or 0
        summary.buyCount = s.buyCount or 0
        summary.spent = s.spent or 0
        summary.lootNet = s.lootNet or 0
        summary.evNet = s.evNet or 0
        summary.soldCount = s.soldCount or 0
        summary.soldGold = s.soldGold or 0
        if type(s.mats) == "table" then
            for id, qty in pairs(s.mats) do
                summary.mats[id] = qty
            end
        end
        if type(s.brackets) == "table" then
            for lbl, b in pairs(s.brackets) do
                local bMats = {}
                if type(b.mats) == "table" then
                    for id, qty in pairs(b.mats) do bMats[id] = qty end
                end
                local bLoot = b.lootNet or 0
                if dashPriceMode == "live" and NS.ComputeMatTableValues then
                    local liveB = NS.ComputeMatTableValues(bMats)
                    if liveB and liveB > 0 then bLoot = liveB end
                end
                summary.brackets[lbl] = {
                    qty = b.qty or 0,
                    spent = b.spent or 0,
                    lootNet = bLoot,
                    evNet = b.evNet or 0,
                    mats = bMats,
                }
            end
        end
        if dashPriceMode == "live" and NS.ComputeMatTableValues then
            local liveS = NS.ComputeMatTableValues(summary.mats)
            if liveS and liveS > 0 then summary.lootNet = liveS end
        end
        table.insert(summary.series, {
            label = "Session",
            dayKey = "Session",
            deCount = summary.deCount,
            buyCount = summary.buyCount,
            spent = summary.spent,
            lootNet = summary.lootNet,
            evNet = summary.evNet,
            profit = (summary.spent > 0) and (summary.lootNet - summary.spent) or summary.lootNet,
        })
        return summary
    end

    local daily = db.dailyStats or {}
    local keys = {}
    local nowTs = (type(time) == "function") and time() or 0
    local cutoffDays = nil
    if dashRange == "7d" then cutoffDays = 7
    elseif dashRange == "14d" then cutoffDays = 14
    elseif dashRange == "30d" then cutoffDays = 30
    end

    for k in pairs(daily) do
        if cutoffDays and nowTs > 0 then
            local ts = ParseDayKeyToTime(k)
            if ts and (nowTs - ts) <= (cutoffDays * 86400) then
                table.insert(keys, k)
            end
        else
            table.insert(keys, k)
        end
    end
    table.sort(keys)

    if #keys > MAX_CHART_POINTS then
        local trimmed = {}
        for i = #keys - MAX_CHART_POINTS + 1, #keys do
            table.insert(trimmed, keys[i])
        end
        keys = trimmed
    end

    for _, dayKey in ipairs(keys) do
        local d = daily[dayKey]
        if type(d) == "table" then
            local deCount = d.deCount or 0
            local buyCount = d.buyCount or 0
            local spent = d.spent or 0
            local lootNet = d.lootNet or 0
            local evNet = d.evNet or 0
            -- Use live market prices in "live" mode, or locked DE-time prices in "locked" mode
            if (dashPriceMode == "live" or lootNet == 0) and type(d.mats) == "table" and NS.ComputeMatTableValues then
                local liveNet = NS.ComputeMatTableValues(d.mats)
                if liveNet and liveNet > 0 then
                    lootNet = liveNet
                end
            end

            summary.deCount = summary.deCount + deCount
            summary.buyCount = summary.buyCount + buyCount
            summary.spent = summary.spent + spent
            summary.lootNet = summary.lootNet + lootNet
            summary.evNet = summary.evNet + evNet
            summary.soldCount = summary.soldCount + (d.soldCount or 0)
            summary.soldGold = summary.soldGold + (d.soldGold or 0)

            if type(d.mats) == "table" then
                for id, qty in pairs(d.mats) do
                    summary.mats[id] = (summary.mats[id] or 0) + qty
                end
            end
            if type(d.brackets) == "table" then
                for lbl, b in pairs(d.brackets) do
                    local dst = summary.brackets[lbl]
                    if not dst then
                        dst = { qty = 0, spent = 0, lootNet = 0, evNet = 0, mats = {} }
                        summary.brackets[lbl] = dst
                    end
                    dst.qty = dst.qty + (b.qty or 0)
                    dst.spent = dst.spent + (b.spent or 0)
                    dst.lootNet = dst.lootNet + (b.lootNet or 0)
                    dst.evNet = dst.evNet + (b.evNet or 0)
                    if type(b.mats) == "table" then
                        for id, qty in pairs(b.mats) do
                            dst.mats[id] = (dst.mats[id] or 0) + qty
                        end
                    end
                    if dashPriceMode == "live" and NS.ComputeMatTableValues then
                        local liveB = NS.ComputeMatTableValues(dst.mats)
                        if liveB and liveB > 0 then dst.lootNet = liveB end
                    end
                end
            end

            table.insert(summary.series, {
                label = FormatDayShort(dayKey),
                dayKey = dayKey,
                deCount = deCount,
                buyCount = buyCount,
                spent = spent,
                lootNet = lootNet,
                evNet = evNet,
                profit = (spent > 0) and (lootNet - spent) or lootNet,
            })
        end
    end

    -- Fallback for "all" if dailyStats is empty but legacy deHistory exists
    if dashRange == "all" and #keys == 0 and db.deHistory and (db.deHistory.totalCount or 0) > 0 then
        local h = db.deHistory
        summary.deCount = h.totalCount or 0
        summary.spent = h.totalSpent or 0
        summary.lootNet = NS.ComputeMatTableValues and NS.ComputeMatTableValues(h.mats) or 0
        if type(h.mats) == "table" then
            for id, qty in pairs(h.mats) do
                summary.mats[id] = qty
            end
        end
        table.insert(summary.series, {
            label = "Legacy",
            dayKey = "All-Time (Legacy)",
            deCount = summary.deCount,
            buyCount = 0,
            spent = summary.spent,
            lootNet = summary.lootNet,
            evNet = 0,
            profit = (summary.spent > 0) and (summary.lootNet - summary.spent) or summary.lootNet,
        })
    end

    -- Recompute total lootNet in "live" mode (or fall back if locked lootNet was 0)
    if (dashPriceMode == "live" or summary.lootNet == 0) and NS.ComputeMatTableValues then
        local liveTotal = NS.ComputeMatTableValues(summary.mats)
        if liveTotal and liveTotal > 0 then
            summary.lootNet = liveTotal
        end
    end

    -- Populate Best Hours (00..23)
    local hourly = db.hourlyStats or {}
    for hr = 0, 23 do
        local h = hourly[hr] or {}
        local hSpent = h.spent or 0
        local hLoot = h.lootNet or 0
        local hProfit = (hSpent > 0) and (hLoot - hSpent) or hLoot
        table.insert(summary.hourlySeries, {
            label = string.format("%02d", hr),
            dayKey = string.format("Hour %02d:00 - %02d:59", hr, hr),
            deCount = h.deCount or 0,
            buyCount = h.buyCount or 0,
            spent = hSpent,
            lootNet = hLoot,
            evNet = 0,
            profit = hProfit,
        })
    end

    local _ = ahCut
    return summary
end

local function RenderChart(summary)
    local chart = dashRefs.chartArea
    if not chart then return end

    -- Hide pooled bars, lines, dots, xLabels
    for _, b in pairs(dashRefs.chartBars) do b:Hide() end
    for _, b in pairs(dashRefs.chartBars2) do b:Hide() end
    for _, l in pairs(dashRefs.chartLines) do l:Hide() end
    for _, l in pairs(dashRefs.smaLines or {}) do l:Hide() end
    for _, d in pairs(dashRefs.chartDots) do d:Hide() end
    for _, lbl in pairs(dashRefs.chartXLabels) do lbl:Hide() end
    for _, hit in pairs(dashRefs.chartHits) do hit:Hide() end

    local series = (dashChartMode == "hours") and (summary.hourlySeries or {}) or (summary.series or {})
    local n = #series
    if n == 0 then
        dashRefs.chartEmpty:Show()
        for i = 1, 5 do
            dashRefs.yLabels[i]:SetText("")
        end
        return
    end
    dashRefs.chartEmpty:Hide()

    -- Compute plotted values
    local vals1 = {}
    local vals2 = {}
    local running = 0
    local maxVal = 10000 -- at least 1g scale
    local minVal = 0

    for i = 1, n do
        local pt = series[i]
        local v1, v2 = 0, 0
        if dashChartMode == "cumul" then
            running = running + (pt.profit or 0)
            v1 = running
        elseif dashChartMode == "daily" or dashChartMode == "hours" then
            v1 = pt.profit or 0
        else -- "ev"
            v1 = pt.lootNet or 0
            v2 = pt.evNet or 0
        end
        vals1[i] = v1
        vals2[i] = v2
        if v1 > maxVal then maxVal = v1 end
        if v2 > maxVal then maxVal = v2 end
        if v1 < minVal then minVal = v1 end
    end

    local span = maxVal - minVal
    if span <= 0 then span = 10000 end

    for i = 1, 5 do
        local frac = (i - 1) / 4
        local val = minVal + span * frac
        dashRefs.yLabels[i]:SetText(FormatGoldShort(val))
    end

    local plotW = chart:GetWidth() - 62
    local plotH = chart:GetHeight() - 30
    local originX = 52
    local originY = 20

    local stepW = plotW / math.max(n, 1)
    local barW = math.min(28, math.max(6, stepW * (dashChartMode == "ev" and 0.34 or 0.52)))
    local zeroY = originY + ((0 - minVal) / span) * plotH

    local dbAcc = (NS.GetDB and NS.GetDB() or SalvageCalcDB or {}).appearance or {}
    local accR = dbAcc.accentR or 0.45
    local accG = dbAcc.accentG or 0.95
    local accB = dbAcc.accentB or 0.35

    local prevX, prevY = nil, nil
    local labelEvery = (n > 14) and 3 or ((n > 8) and 2 or 1)

    for i = 1, n do
        local pt = series[i]
        local cx = originX + (i - 0.5) * stepW
        local v1 = vals1[i]
        local y1 = originY + ((v1 - minVal) / span) * plotH

        -- Primary bar
        local bar = dashRefs.chartBars[i]
        if not bar then
            bar = chart:CreateTexture(nil, "ARTWORK")
            dashRefs.chartBars[i] = bar
        end
        local bTop = math.max(y1, zeroY)
        local bBot = math.min(y1, zeroY)
        local bH = math.max(2, bTop - bBot)
        bar:ClearAllPoints()
        if dashChartMode == "ev" then
            bar:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", cx - barW - 1, bBot)
        else
            bar:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", cx - (barW * 0.5), bBot)
        end
        bar:SetSize(barW, bH)
        if v1 >= 0 then
            NS.SafeSetColorTexture(bar, accR * 0.55, accG * 0.55, accB * 0.55, 0.58)
        else
            NS.SafeSetColorTexture(bar, 0.70, 0.22, 0.22, 0.55)
        end
        bar:Show()

        -- Secondary bar for EV vs Real
        if dashChartMode == "ev" then
            local v2 = vals2[i]
            local y2 = originY + ((v2 - minVal) / span) * plotH
            local bar2 = dashRefs.chartBars2[i]
            if not bar2 then
                bar2 = chart:CreateTexture(nil, "ARTWORK")
                dashRefs.chartBars2[i] = bar2
            end
            local b2H = math.max(2, math.abs(y2 - zeroY))
            bar2:ClearAllPoints()
            bar2:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", cx + 1, math.min(y2, zeroY))
            bar2:SetSize(barW, b2H)
            NS.SafeSetColorTexture(bar2, 0.30, 0.65, 0.95, 0.55)
            bar2:Show()
        elseif chart.CreateLine then
            -- Line + Dot for cumul / daily
            local dot = dashRefs.chartDots[i]
            if not dot then
                dot = chart:CreateTexture(nil, "OVERLAY")
                dashRefs.chartDots[i] = dot
            end
            dot:ClearAllPoints()
            dot:SetPoint("CENTER", chart, "BOTTOMLEFT", cx, y1)
            dot:SetSize(6, 6)
            NS.SafeSetColorTexture(dot, accR, accG, accB, 1)
            dot:Show()

            if prevX and prevY then
                local line = dashRefs.chartLines[i]
                if not line then
                    line = chart:CreateLine(nil, "OVERLAY")
                    dashRefs.chartLines[i] = line
                end
                line:SetThickness(2)
                line:SetColorTexture(accR, accG, accB, 0.95)
                line:SetStartPoint("BOTTOMLEFT", chart, prevX, prevY)
                line:SetEndPoint("BOTTOMLEFT", chart, cx, y1)
                line:Show()
            end
            prevX, prevY = cx, y1
        end

        -- 3-point SMA trend line (AuctionCharts-inspired) for cumul / daily
        if chart.CreateLine and (dashChartMode == "cumul" or dashChartMode == "daily") and i >= 3 then
            local smaVal = (vals1[i] + vals1[i - 1] + vals1[i - 2]) / 3
            local prevSmaVal = (i >= 4) and ((vals1[i - 1] + vals1[i - 2] + vals1[i - 3]) / 3) or vals1[i - 1]
            local smaY = originY + ((smaVal - minVal) / span) * plotH
            local prevSmaX = originX + (i - 1.5) * stepW
            local prevSmaY = originY + ((prevSmaVal - minVal) / span) * plotH
            local sLine = dashRefs.smaLines[i]
            if not sLine then
                sLine = chart:CreateLine(nil, "OVERLAY")
                dashRefs.smaLines[i] = sLine
            end
            sLine:SetThickness(1.5)
            sLine:SetColorTexture(1.0, 0.82, 0.25, 0.70)
            sLine:SetStartPoint("BOTTOMLEFT", chart, prevSmaX, prevSmaY)
            sLine:SetEndPoint("BOTTOMLEFT", chart, cx, smaY)
            sLine:Show()
        end

        -- X-axis label
        if (i == 1) or (i == n) or ((i % labelEvery) == 0) then
            local xl = dashRefs.chartXLabels[i]
            if not xl then
                xl = chart:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                dashRefs.chartXLabels[i] = xl
            end
            xl:ClearAllPoints()
            xl:SetPoint("TOP", chart, "BOTTOMLEFT", cx, originY - 4)
            xl:SetText("|cffaaaaaa" .. pt.label .. "|r")
            xl:Show()
        end

        -- Hover hitbox
        local hit = dashRefs.chartHits[i]
        if not hit then
            hit = CreateFrame("Frame", nil, chart)
            dashRefs.chartHits[i] = hit
        end
        hit:ClearAllPoints()
        hit:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", cx - (stepW * 0.5), originY)
        hit:SetSize(stepW, plotH)
        hit.pt = pt
        hit.cumulVal = vals1[i]
        hit:SetScript("OnEnter", function(self)
            if not GameTooltip or not self.pt then return end
            local p = self.pt
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tostring(p.dayKey), 1, 0.82, 0)
            GameTooltip:AddDoubleLine("DE'd / Bought:", string.format("%d / %d", p.deCount or 0, p.buyCount or 0), 0.9, 0.9, 0.9, 1, 1, 1)
            GameTooltip:AddDoubleLine("Spent (Buy Queue):", NS.FormatMoney(p.spent or 0), 0.9, 0.9, 0.9, 1, 0.85, 0.4)
            GameTooltip:AddDoubleLine("Loot Value (net -5%):", NS.FormatMoney(p.lootNet or 0), 0.9, 0.9, 0.9, 0.4, 0.85, 1)
            if (p.evNet or 0) > 0 then
                GameTooltip:AddDoubleLine("Expected Value (EV):", NS.FormatMoney(p.evNet), 0.9, 0.9, 0.9, 0.7, 0.85, 1)
            end
            GameTooltip:AddDoubleLine("Profit:", FormatMoneySigned(p.profit or 0), 0.9, 0.9, 0.9, 1, 1, 1)
            GameTooltip:Show()
        end)
        hit:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        hit:Show()
    end
end

local function RenderTables(summary)
    -- 1) Profit by Bracket
    for _, row in ipairs(dashRefs.bracketRows) do row:Hide() end
    local bracketsList = {}
    for lbl, b in pairs(summary.brackets or {}) do
        local profit = (b.spent or 0) > 0 and ((b.lootNet or 0) - (b.spent or 0)) or (b.lootNet or 0)
        local sortKey = tonumber(lbl:match("^(%d+)")) or 0
        table.insert(bracketsList, {
            label = lbl,
            qty = b.qty or 0,
            spent = b.spent or 0,
            lootNet = b.lootNet or 0,
            evNet = b.evNet or 0,
            mats = b.mats or {},
            profit = profit,
            sortKey = sortKey,
        })
    end
    table.sort(bracketsList, function(a, b)
        if a.sortKey ~= b.sortKey then return a.sortKey > b.sortKey end
        return a.label > b.label
    end)

    if #bracketsList == 0 then
        dashRefs.bracketEmpty:Show()
    else
        dashRefs.bracketEmpty:Hide()
    end

    for i, item in ipairs(bracketsList) do
        local row = dashRefs.bracketRows[i]
        if not row then
            row = CreateFrame("Frame", nil, dashRefs.bracketChild)
            row:SetSize(316, 18)
            row.col1 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.col1:SetPoint("LEFT", row, "LEFT", 4, 0)
            row.col1:SetWidth(86)
            row.col1:SetHeight(16)
            row.col1:SetJustifyH("LEFT")
            if type(row.col1.SetWordWrap) == "function" then row.col1:SetWordWrap(false) end
            row.col2 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.col2:SetPoint("LEFT", row.col1, "RIGHT", 4, 0)
            row.col2:SetWidth(42)
            row.col2:SetJustifyH("RIGHT")
            row.col3 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.col3:SetPoint("LEFT", row.col2, "RIGHT", 6, 0)
            row.col3:SetWidth(82)
            row.col3:SetJustifyH("RIGHT")
            row.col4 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.col4:SetPoint("LEFT", row.col3, "RIGHT", 6, 0)
            row.col4:SetWidth(84)
            row.col4:SetJustifyH("RIGHT")
            dashRefs.bracketRows[i] = row
        end
        row:SetPoint("TOPLEFT", dashRefs.bracketChild, "TOPLEFT", 0, -((i - 1) * 18))
        row.col1:SetText("|cffffffffilvl " .. item.label .. "|r")
        row.col2:SetText(tostring(item.qty))
        row.col3:SetText(item.spent > 0 and NS.FormatMoney(item.spent) or "|cff777777-|r")
        row.col4:SetText(FormatMoneySigned(item.profit))
        row.bracketData = item
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            if not GameTooltip or not self.bracketData then return end
            local bd = self.bracketData
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("ilvl " .. bd.label .. " — Empirical Odds", 1, 0.82, 0)
            GameTooltip:AddDoubleLine("Items DE'd:", tostring(bd.qty), 0.9, 0.9, 0.9, 1, 1, 1)
            if bd.evNet and bd.evNet > 0 then
                GameTooltip:AddDoubleLine("Real vs Expected (EV):", string.format("%s / %s", NS.FormatMoney(bd.lootNet or 0), NS.FormatMoney(bd.evNet)), 0.9, 0.9, 0.9, 0.4, 0.85, 1)
            end
            local matByID = NS.MATERIAL_BY_ID or {}
            local hasMat = false
            for mID, mQty in pairs(bd.mats or {}) do
                if mQty and mQty > 0 then
                    if not hasMat then
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine("Observed Avg Yield per DE:", 1, 0.82, 0)
                        hasMat = true
                    end
                    local mName = (matByID[mID] and matByID[mID].name) or ("Item #" .. tostring(mID))
                    local avg = (bd.qty > 0) and (mQty / bd.qty) or 0
                    GameTooltip:AddDoubleLine("  " .. mName, string.format("%.2fx  (total %d)", avg, mQty), 0.75, 0.88, 1, 1, 1, 1)
                end
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        row:Show()
    end
    dashRefs.bracketChild:SetHeight(math.max(1, #bracketsList * 18))

    -- 2) Top Looted Mats
    for _, row in ipairs(dashRefs.matRows) do row:Hide() end
    local matList = {}
    local ahCut = NS.AH_CUT_MULTIPLIER or 0.95
    local matByID = NS.MATERIAL_BY_ID or {}
    for itemID, qty in pairs(summary.mats or {}) do
        if qty and qty > 0 then
            local price = NS.GetEffectivePrice and NS.GetEffectivePrice(itemID) or 0
            local net = math.floor(price * qty * ahCut + 0.5)
            local info = matByID[itemID]
            local name = (info and info.name) or (NS.SafeGetItemInfo and NS.SafeGetItemInfo(itemID)) or ("Item #" .. tostring(itemID))
            local icon = (NS.SafeGetItemIcon and NS.SafeGetItemIcon(itemID)) or 134400
            table.insert(matList, { itemID = itemID, name = name, icon = icon, qty = qty, net = net })
        end
    end
    table.sort(matList, function(a, b)
        if a.net ~= b.net then return a.net > b.net end
        return a.qty > b.qty
    end)

    if #matList == 0 then
        dashRefs.matEmpty:Show()
    else
        dashRefs.matEmpty:Hide()
    end

    for i, m in ipairs(matList) do
        local row = dashRefs.matRows[i]
        if not row then
            row = CreateFrame("Frame", nil, dashRefs.matChild)
            row:SetSize(316, 18)
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(14, 14)
            row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
            row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
            row.name:SetWidth(155)
            row.name:SetHeight(16)
            row.name:SetJustifyH("LEFT")
            if type(row.name.SetWordWrap) == "function" then row.name:SetWordWrap(false) end
            if type(row.name.SetMaxLines) == "function" then row.name:SetMaxLines(1) end
            row.qty = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.qty:SetPoint("LEFT", row.name, "RIGHT", 4, 0)
            row.qty:SetWidth(48)
            row.qty:SetJustifyH("RIGHT")
            row.val = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.val:SetPoint("LEFT", row.qty, "RIGHT", 6, 0)
            row.val:SetWidth(80)
            row.val:SetJustifyH("RIGHT")
            dashRefs.matRows[i] = row
        end
        row:SetPoint("TOPLEFT", dashRefs.matChild, "TOPLEFT", 0, -((i - 1) * 18))
        row.icon:SetTexture(m.icon)
        row.name:SetText("|cff88ccff" .. m.name .. "|r")
        row.qty:SetText("x" .. tostring(m.qty))
        row.val:SetText(NS.FormatMoney(m.net))
        row:Show()
    end
    dashRefs.matChild:SetHeight(math.max(1, #matList * 18))

    -- 3) Essence Arbitrage strip
    local arbHits = {}
    local getP = NS.GetEffectivePrice
    if getP then
        for _, pair in ipairs(ESSENCE_PAIRS) do
            local pL = getP(pair.lesserID) or 0
            local pG = getP(pair.greaterID) or 0
            if pL > 0 and pG > 0 then
                local splitGain = math.floor((3 * pL * ahCut) - pG + 0.5)
                local combineGain = math.floor((pG * ahCut) - (3 * pL) + 0.5)
                if splitGain > 0 then
                    table.insert(arbHits, string.format("|cff40ff40%s|r Split (1G->3L) +%s", pair.label, NS.FormatMoney(splitGain)))
                elseif combineGain > 0 then
                    table.insert(arbHits, string.format("|cff40ff40%s|r Combine (3L->1G) +%s", pair.label, NS.FormatMoney(combineGain)))
                end
            end
        end
    end
    if #arbHits > 0 then
        dashRefs.arbText:SetText("|cffffd100Essence Arbitrage:|r " .. table.concat(arbHits, "  |cff666666|||r  "))
    else
        dashRefs.arbText:SetText("|cffffd100Essence Arbitrage:|r |cff888888No profitable Lesser <-> Greater conversions at current AH prices.|r")
    end
    dashRefs.topArbEssence = nil
    dashRefs.topArbID = nil
    dashRefs.topArbNeed = 0
    if getP then
        local bestGain = 0
        for _, pair in ipairs(ESSENCE_PAIRS) do
            local pL = getP(pair.lesserID) or 0
            local pG = getP(pair.greaterID) or 0
            if pL > 0 and pG > 0 then
                local splitGain = math.floor((3 * pL * ahCut) - pG + 0.5)
                local combineGain = math.floor((pG * ahCut) - (3 * pL) + 0.5)
                if splitGain > bestGain then
                    bestGain = splitGain
                    dashRefs.topArbEssence = "Greater " .. pair.label .. " Essence"
                    dashRefs.topArbID = pair.greaterID
                    dashRefs.topArbNeed = 1
                end
                if combineGain > bestGain then
                    bestGain = combineGain
                    dashRefs.topArbEssence = "Lesser " .. pair.label .. " Essence"
                    dashRefs.topArbID = pair.lesserID
                    dashRefs.topArbNeed = 3
                end
            end
        end
    end
    if dashRefs.convertBtn then
        local haveCnt = 0
        if dashRefs.topArbID and C_Item and type(C_Item.GetItemCount) == "function" then
            local ok, c = pcall(C_Item.GetItemCount, dashRefs.topArbID, false)
            if ok and type(c) == "number" then haveCnt = c end
        elseif dashRefs.topArbID and type(GetItemCount) == "function" then
            local ok, c = pcall(GetItemCount, dashRefs.topArbID, false)
            if ok and type(c) == "number" then haveCnt = c end
        end
        if dashRefs.topArbID and haveCnt >= (dashRefs.topArbNeed or 1) then
            dashRefs.convertBtn:Show()
            dashRefs.convertBtn:SetText(dashRefs.topArbNeed == 1 and "Split" or "Combine")
        else
            dashRefs.convertBtn:Hide()
        end
    end
end

local function RefreshDashboardUI()
    if not dashFrame or not dashFrame:IsShown() then return end
    SyncDashPrefsFromDB()

    SetTabButtonActive(dashRefs.rangeBtns.session, dashRange == "session")
    SetTabButtonActive(dashRefs.rangeBtns["7d"], dashRange == "7d")
    SetTabButtonActive(dashRefs.rangeBtns["14d"], dashRange == "14d")
    SetTabButtonActive(dashRefs.rangeBtns["30d"], dashRange == "30d")
    SetTabButtonActive(dashRefs.rangeBtns.all, dashRange == "all")

    SetTabButtonActive(dashRefs.modeBtns.cumul, dashChartMode == "cumul")
    SetTabButtonActive(dashRefs.modeBtns.daily, dashChartMode == "daily")
    SetTabButtonActive(dashRefs.modeBtns.ev, dashChartMode == "ev")
    SetTabButtonActive(dashRefs.modeBtns.hours, dashChartMode == "hours")

    if dashRefs.priceModeBtn then
        dashRefs.priceModeBtn:SetText(dashPriceMode == "live" and "Price: Live" or "Price: Locked")
    end

    if dashRefs.salvagerBadge and NS.FormatSalvagerBadgeText then
        dashRefs.salvagerBadge:SetText(NS.FormatSalvagerBadgeText())
    end
    local dbRef = NS.GetDB and NS.GetDB() or SalvageCalcDB or {}
    if dashFrame and type(dashFrame.SetScale) == "function" then
        dashFrame:SetScale(dbRef.uiScale or 1.0)
    end

    local summary = GatherDashboardData()
    local profit = (summary.spent > 0) and (summary.lootNet - summary.spent) or summary.lootNet

    -- KPI 1: Net Profit & ROI
    dashRefs.kpi1Val:SetText(FormatMoneySigned(profit))
    if summary.spent > 0 then
        local roi = (profit / summary.spent) * 100
        local roiColor = roi >= 0 and "|cff40ff40" or "|cffff5555"
        dashRefs.kpi1Sub:SetText(string.format("%sROI %+.1f%%|r", roiColor, roi))
    else
        dashRefs.kpi1Sub:SetText("|cff888888Net Loot (no Buy Queue cost)|r")
    end

    -- KPI 2: Spent -> Loot + Realized Sales & Listed AH
    dashRefs.kpi2Val:SetText(string.format("%s -> %s", FormatGoldShort(summary.spent), FormatGoldShort(summary.lootNet)))
    local listed = (NS.Analytics and NS.Analytics.listedAH) or {}
    if (summary.soldGold or 0) > 0 or (listed.net or 0) > 0 then
        dashRefs.kpi2Sub:SetText(string.format("Sold: |cff40ff40%s|r (%d) | AH: |cff55ccff%s|r",
            FormatGoldShort(summary.soldGold or 0), summary.soldCount or 0, FormatGoldShort(listed.net or 0)))
    else
        dashRefs.kpi2Sub:SetText("Flow: " .. FormatMoneySigned(summary.lootNet - summary.spent))
    end

    -- KPI 3: RNG Luck (EV vs Real)
    if summary.evNet > 0 then
        local luckDiff = summary.lootNet - summary.evNet
        local luckPct = (luckDiff / summary.evNet) * 100
        local col = luckPct >= 0 and "|cff40ff40" or "|cffff5555"
        dashRefs.kpi3Val:SetText(string.format("%s%+.1f%%|r", col, luckPct))
        dashRefs.kpi3Sub:SetText(FormatMoneySigned(luckDiff) .. " vs EV")
    else
        dashRefs.kpi3Val:SetText("|cff888888--|r")
        dashRefs.kpi3Sub:SetText("|cff888888Need DEs to track EV|r")
    end

    -- KPI 4: Volume & Avg
    dashRefs.kpi4Val:SetText(string.format("%d DE / %d Buy", summary.deCount, summary.buyCount))
    local avg = (summary.deCount > 0) and math.floor(profit / summary.deCount + 0.5) or 0
    dashRefs.kpi4Sub:SetText("Avg: " .. FormatMoneySigned(avg) .. " / item")

    if dashRefs.bagsMatsText and NS.GetBagsMatValueNet then
        local bagNet, bagQty = NS.GetBagsMatValueNet()
        dashRefs.bagsMatsText:SetText(string.format("|cff88ccffIn Bags:|r %s (%d)", NS.FormatMoney(bagNet), bagQty))
    end

    RenderChart(summary)
    RenderTables(summary)
    dashRefs.lastSummary = summary
end

local function CreateDashboardFrame()
    if dashFrame then return dashFrame end

    local backdrop = BackdropTemplateMixin and "BackdropTemplate" or nil
    dashFrame = CreateFrame("Frame", "SalvageCalcDashboardFrame", UIParent, backdrop)
    dashFrame:SetSize(DASH_WIDTH, DASH_HEIGHT)
    dashFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    dashFrame:SetFrameStrata("HIGH")
    if type(dashFrame.SetToplevel) == "function" then dashFrame:SetToplevel(true) end
    dashFrame:SetMovable(true)
    dashFrame:EnableMouse(true)
    dashFrame:RegisterForDrag("LeftButton")
    dashFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    dashFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    dashFrame:SetClampedToScreen(true)
    NS.ApplyBackdrop(dashFrame, 0.96, 0.30, 0.36, 0.48)
    tinsert(UISpecialFrames, "SalvageCalcDashboardFrame")

    -- Header
    local icon = dashFrame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", dashFrame, "TOPLEFT", 14, -10)
    icon:SetTexture("Interface\\Icons\\INV_Enchant_Disenchant")

    local title = dashFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    title:SetText("|cff55ccffSalvage|r|cffffd100Calc|r Dashboard")

    local salvagerBadge = dashFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    salvagerBadge:SetPoint("LEFT", title, "RIGHT", 12, 0)
    dashRefs.salvagerBadge = salvagerBadge

    local closeBtn = CreateFrame("Button", nil, dashFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", dashFrame, "TOPRIGHT", -4, -4)

    local resetBtn = CreateFrame("Button", nil, dashFrame, "UIPanelButtonTemplate")
    resetBtn:SetSize(84, 22)
    resetBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    resetBtn:SetText("Reset")
    resetBtn:SetScript("OnClick", function()
        local isShift = type(IsShiftKeyDown) == "function" and IsShiftKeyDown()
        if NS.ResetDEHistory then
            NS.ResetDEHistory(isShift)
        end
        NS.PrintMsg(isShift and "Lifetime analytics & history cleared." or "Session analytics & history cleared.")
    end)
    resetBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Reset Analytics", 1, 0.82, 0)
        GameTooltip:AddLine("Click: Reset Session stats.", 1, 1, 1)
        GameTooltip:AddLine("Shift-Click: Reset ALL Lifetime & Daily stats.", 1, 0.4, 0.4)
        GameTooltip:Show()
    end)
    resetBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    local refreshBtn = CreateFrame("Button", nil, dashFrame, "UIPanelButtonTemplate")
    refreshBtn:SetSize(74, 22)
    refreshBtn:SetPoint("RIGHT", resetBtn, "LEFT", -6, 0)
    refreshBtn:SetText("Refresh")
    refreshBtn:SetScript("OnClick", function()
        if NS.RefreshLivePrices then NS.RefreshLivePrices() end
        if NS.IsAuctionHouseOpen and NS.IsAuctionHouseOpen() and C_AuctionHouse and type(C_AuctionHouse.QueryOwnedAuctions) == "function" then
            pcall(C_AuctionHouse.QueryOwnedAuctions, {})
        end
        RefreshDashboardUI()
    end)
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(refreshBtn, "Refresh Dashboard", {
            "Reloads latest live Auctionator material prices and updates active AH listings (when the Auction House is open)."
        })
    end

    local priceModeBtn = CreateFrame("Button", nil, dashFrame, "UIPanelButtonTemplate")
    priceModeBtn:SetSize(84, 22)
    priceModeBtn:SetPoint("RIGHT", refreshBtn, "LEFT", -6, 0)
    priceModeBtn:SetText("Price: Live")
    priceModeBtn:SetScript("OnClick", function()
        dashPriceMode = (dashPriceMode == "live") and "locked" or "live"
        SaveDashPref("dashPriceMode", dashPriceMode)
        RefreshDashboardUI()
    end)
    priceModeBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Material Valuation Mode", 1, 0.82, 0)
        GameTooltip:AddLine("Live: Values all looted mats at current AH market prices.", 1, 1, 1, true)
        GameTooltip:AddLine("Locked: Uses the AH price locked at the moment each item was disenchanted.", 0.75, 0.85, 1.0, true)
        GameTooltip:Show()
    end)
    priceModeBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    dashRefs.priceModeBtn = priceModeBtn

    local exportBtn = CreateFrame("Button", nil, dashFrame, "UIPanelButtonTemplate")
    exportBtn:SetSize(64, 22)
    exportBtn:SetPoint("RIGHT", priceModeBtn, "LEFT", -6, 0)
    exportBtn:SetText("Export")
    if type(NS.AttachTooltip) == "function" then
        NS.AttachTooltip(exportBtn, "Export Summary & CSV", {
            "Opens a movable, resizable popup with a ready-to-paste 2-line Discord/Guild report and a full CSV breakdown of your current Dashboard view."
        })
    end
    exportBtn:SetScript("OnClick", function()
        local sum = dashRefs.lastSummary or GatherDashboardData()
        local prof = (sum.spent > 0) and (sum.lootNet - sum.spent) or sum.lootNet
        local roi = (sum.spent > 0) and ((prof / sum.spent) * 100) or 0
        -- Find best bracket by profit for the Discord/Guild summary
        local bestLbl, bestProf = nil, nil
        for lbl, b in pairs(sum.brackets or {}) do
            local bp = (b.spent or 0) > 0 and ((b.lootNet or 0) - (b.spent or 0)) or (b.lootNet or 0)
            if bestProf == nil or bp > bestProf then
                bestLbl = lbl
                bestProf = bp
            end
        end
        local bestPart = bestLbl and string.format(" • Best: ilvl %s (%s)", bestLbl, FormatGoldShort(bestProf)) or ""
        local discordLines = {
            string.format("SalvageCalc (%s): %d DE • Spent %s • Net %s (ROI %+.1f%%)%s",
                dashRange, sum.deCount or 0, FormatGoldShort(sum.spent), FormatGoldShort(prof), roi, bestPart),
            string.format("Loot (net): %s • Sold (Mail): %s (%d)",
                FormatGoldShort(sum.lootNet), FormatGoldShort(sum.soldGold or 0), sum.soldCount or 0),
        }
        local lines = {
            string.format("=== SalvageCalc Dashboard (%s / %s) ===", dashRange, dashPriceMode),
            string.format("DE'd: %d | Bought: %d | Spent: %s | Loot (net): %s",
                sum.deCount or 0, sum.buyCount or 0, FormatGoldShort(sum.spent), FormatGoldShort(sum.lootNet)),
            string.format("Net Profit: %s (ROI %+.1f%%) | Sold (Mail): %s (%d)",
                FormatGoldShort(prof), roi, FormatGoldShort(sum.soldGold or 0), sum.soldCount or 0),
            "",
            "Bracket,Qty,Spent(c),LootNet(c),Profit(c)",
        }
        for lbl, b in pairs(sum.brackets or {}) do
            local bp = (b.spent or 0) > 0 and ((b.lootNet or 0) - (b.spent or 0)) or (b.lootNet or 0)
            table.insert(lines, string.format("ilvl %s,%d,%d,%d,%d", lbl, b.qty or 0, b.spent or 0, b.lootNet or 0, bp))
        end
        if not dashRefs.exportFrame then
            local ef = CreateFrame("Frame", "SalvageCalcExportFrame", UIParent, backdrop)
            ef:SetSize(480, 320)
            ef:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
            ef:SetFrameStrata("DIALOG")
            if ef.SetToplevel then ef:SetToplevel(true) end
            ef:SetMovable(true)
            ef:EnableMouse(true)
            ef:SetClampedToScreen(true)
            ef:RegisterForDrag("LeftButton")
            ef:SetScript("OnDragStart", function(self) self:StartMoving() end)
            ef:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
            NS.ApplyBackdrop(ef, 0.96, 0.30, 0.36, 0.48)
            tinsert(UISpecialFrames, "SalvageCalcExportFrame")
            local hdr = ef:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            hdr:SetPoint("TOPLEFT", ef, "TOPLEFT", 14, -12)
            hdr:SetText("|cffffd100Export Summary & CSV (Ctrl+C to copy)|r")
            local cb = CreateFrame("Button", nil, ef, "UIPanelCloseButton")
            cb:SetPoint("TOPRIGHT", ef, "TOPRIGHT", -4, -4)
            local modeNote = ef:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            modeNote:SetPoint("TOPLEFT", ef, "TOPLEFT", 14, -34)
            modeNote:SetText("|cff88ccffDiscord / Guild 2-Line Report:|r")
            local dBox = CreateFrame("EditBox", nil, ef, "InputBoxTemplate")
            dBox:SetPoint("TOPLEFT", ef, "TOPLEFT", 18, -50)
            dBox:SetPoint("TOPRIGHT", ef, "TOPRIGHT", -18, -50)
            dBox:SetHeight(22)
            dBox:SetAutoFocus(false)
            dBox:SetScript("OnEscapePressed", function() ef:Hide() end)
            ef.discordBox = dBox
            local csvNote = ef:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            csvNote:SetPoint("TOPLEFT", ef, "TOPLEFT", 14, -80)
            csvNote:SetText("|cff88ccffFull Summary & CSV:|r")
            local sf = CreateFrame("ScrollFrame", "SalvageCalcExportScroll", ef, "UIPanelScrollFrameTemplate")
            sf:SetPoint("TOPLEFT", ef, "TOPLEFT", 14, -98)
            sf:SetPoint("BOTTOMRIGHT", ef, "BOTTOMRIGHT", -32, 14)
            local eb = CreateFrame("EditBox", nil, sf)
            eb:SetMultiLine(true)
            eb:SetFontObject(ChatFontNormal)
            eb:SetWidth(420)
            eb:SetAutoFocus(false)
            eb:SetScript("OnEscapePressed", function() ef:Hide() end)
            sf:SetScrollChild(eb)
            ef.editBox = eb
            if type(NS.MakeWindowResizable) == "function" then
                NS.MakeWindowResizable(ef, "export", 360, 200, 900, 680, function(w)
                    if eb and w then
                        eb:SetWidth(math.max(280, w - 60))
                    end
                end)
            end
            dashRefs.exportFrame = ef
        end
        dashRefs.exportFrame.discordBox:SetText(discordLines[1] .. " | " .. discordLines[2])
        dashRefs.exportFrame.editBox:SetText(table.concat(lines, "\n"))
        dashRefs.exportFrame:Show()
        dashRefs.exportFrame.discordBox:SetFocus()
        dashRefs.exportFrame.discordBox:HighlightText()
    end)

    local radarBtn = CreateFrame("Button", nil, dashFrame, "UIPanelButtonTemplate")
    radarBtn:SetSize(56, 22)
    radarBtn:SetPoint("RIGHT", exportBtn, "LEFT", -6, 0)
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
        NS.CreateMainButton(dashFrame, radarBtn, -4)
    end

    -- Filter Bar
    dashRefs.rangeBtns = {}
    local ranges = {
        { id = "session", text = "Session", w = 58 },
        { id = "7d", text = "7d", w = 36 },
        { id = "14d", text = "14d", w = 40 },
        { id = "30d", text = "30d", w = 40 },
        { id = "all", text = "All", w = 36 },
    }
    local prevBtn = nil
    for _, r in ipairs(ranges) do
        local b = CreateFrame("Button", nil, dashFrame, "UIPanelButtonTemplate")
        b:SetSize(r.w, 22)
        if not prevBtn then
            b:SetPoint("TOPLEFT", dashFrame, "TOPLEFT", 14, -40)
        else
            b:SetPoint("LEFT", prevBtn, "RIGHT", 4, 0)
        end
        b:SetText(r.text)
        b:SetScript("OnClick", function()
            dashRange = r.id
            SaveDashPref("dashRange", dashRange)
            RefreshDashboardUI()
        end)
        if type(NS.AttachTooltip) == "function" then
            NS.AttachTooltip(b, "Date Range: " .. r.text, {
                "Filters KPI cards, charts, bracket profits, and top looted mats to this time window."
            })
        end
        dashRefs.rangeBtns[r.id] = b
        prevBtn = b
    end

    dashRefs.modeBtns = {}
    local modes = {
        { id = "cumul", text = "Cumul. Gold", w = 80 },
        { id = "daily", text = "Daily", w = 48 },
        { id = "ev", text = "EV vs Real", w = 74 },
        { id = "hours", text = "Best Hours", w = 74 },
    }
    local modeAnchor = nil
    for i = #modes, 1, -1 do
        local m = modes[i]
        local b = CreateFrame("Button", nil, dashFrame, "UIPanelButtonTemplate")
        b:SetSize(m.w, 22)
        if not modeAnchor then
            b:SetPoint("TOPRIGHT", dashFrame, "TOPRIGHT", -14, -40)
        else
            b:SetPoint("RIGHT", modeAnchor, "LEFT", -4, 0)
        end
        b:SetText(m.text)
        b:SetScript("OnClick", function()
            dashChartMode = m.id
            SaveDashPref("dashChartMode", dashChartMode)
            RefreshDashboardUI()
        end)
        if type(NS.AttachTooltip) == "function" then
            local desc = (m.id == "cumul" and "Shows your running total net profit over time with a 3-point moving average trend line.")
                or (m.id == "daily" and "Compares net profit earned per day across the selected range.")
                or (m.id == "ev" and "Compares actual disenchant loot (Real) against expected average value (EV) to track RNG luck.")
                or "Shows which hours of the day (00:00–23:59) perform best so you can target peak hours when buying and selling."
            NS.AttachTooltip(b, "Chart Mode: " .. m.text, { desc })
        end
        dashRefs.modeBtns[m.id] = b
        modeAnchor = b
    end

    -- 4 KPI Cards
    dashRefs.kpiCards = {}
    local cardW = (DASH_WIDTH - 28 - 18) / 4
    local function MakeKPICard(idx, labelText)
        local card = CreateFrame("Frame", nil, dashFrame, backdrop)
        card:SetSize(cardW, 56)
        card:SetPoint("TOPLEFT", dashFrame, "TOPLEFT", 14 + (idx - 1) * (cardW + 6), -68)
        NS.ApplyBackdrop(card, 0.72, 0.30, 0.36, 0.48)
        local lbl = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lbl:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -6)
        lbl:SetText("|cffaaaaaa" .. labelText .. "|r")
        local val = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        val:SetPoint("LEFT", card, "LEFT", 8, -1)
        val:SetWidth(cardW - 16)
        val:SetJustifyH("LEFT")
        local sub = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sub:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8, 6)
        sub:SetWidth(cardW - 16)
        sub:SetJustifyH("LEFT")
        card._val = val
        card._sub = sub
        dashRefs.kpiCards[idx] = card
        return val, sub
    end

    dashRefs.kpi1Val, dashRefs.kpi1Sub = MakeKPICard(1, "NET PROFIT")
    dashRefs.kpi2Val, dashRefs.kpi2Sub = MakeKPICard(2, "SPENT -> LOOT")
    dashRefs.kpi3Val, dashRefs.kpi3Sub = MakeKPICard(3, "RNG LUCK (EV)")
    dashRefs.kpi4Val, dashRefs.kpi4Sub = MakeKPICard(4, "VOLUME & AVG")

    -- Chart Container
    local chartArea = CreateFrame("Frame", nil, dashFrame, backdrop)
    chartArea:SetPoint("TOPLEFT", dashFrame, "TOPLEFT", 14, -130)
    chartArea:SetPoint("TOPRIGHT", dashFrame, "TOPRIGHT", -14, -130)
    chartArea:SetHeight(186)
    NS.ApplyBackdrop(chartArea, 0.65, 0.30, 0.36, 0.48)
    dashRefs.chartArea = chartArea
    dashRefs.chartBars = {}
    dashRefs.chartBars2 = {}
    dashRefs.chartLines = {}
    dashRefs.smaLines = {}
    dashRefs.chartDots = {}
    dashRefs.chartXLabels = {}
    dashRefs.chartHits = {}
    dashRefs.yLabels = {}
    dashRefs.gridLines = {}

    local plotH = 186 - 30
    for i = 1, 5 do
        local frac = (i - 1) / 4
        local y = 20 + frac * plotH
        local grid = chartArea:CreateTexture(nil, "BACKGROUND")
        grid:SetHeight(1)
        grid:SetPoint("BOTTOMLEFT", chartArea, "BOTTOMLEFT", 52, y)
        grid:SetPoint("BOTTOMRIGHT", chartArea, "BOTTOMRIGHT", -10, y)
        NS.SafeSetColorTexture(grid, 0.35, 0.42, 0.52, 0.30)
        dashRefs.gridLines[i] = grid

        local yLbl = chartArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        yLbl:SetPoint("RIGHT", chartArea, "BOTTOMLEFT", 48, y)
        yLbl:SetJustifyH("RIGHT")
        yLbl:SetTextColor(0.65, 0.70, 0.78)
        dashRefs.yLabels[i] = yLbl
    end

    local chartEmpty = chartArea:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    chartEmpty:SetPoint("CENTER", chartArea, "CENTER", 16, 0)
    chartEmpty:SetText("|cff888888No data recorded for this period yet. Disenchant items to populate the chart!|r")
    dashRefs.chartEmpty = chartEmpty

    -- Bottom Tables (Left: Profit by Bracket, Right: Top Looted Mats)
    local tblW = (DASH_WIDTH - 28 - 8) / 2
    local leftBox = CreateFrame("Frame", nil, dashFrame, backdrop)
    leftBox:SetSize(tblW, 186)
    leftBox:SetPoint("TOPLEFT", chartArea, "BOTTOMLEFT", 0, -8)
    NS.ApplyBackdrop(leftBox, 0.65, 0.30, 0.36, 0.48)

    local leftHdr = leftBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    leftHdr:SetPoint("TOPLEFT", leftBox, "TOPLEFT", 10, -8)
    leftHdr:SetText("|cffffd100Profit by Bracket (ilvl)|r")

    local leftCols = leftBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    leftCols:SetPoint("TOPLEFT", leftBox, "TOPLEFT", 10, -24)
    leftCols:SetText("|cff888888Bracket           Qty          Spent            Profit|r")

    local bracketScroll = CreateFrame("ScrollFrame", "SalvageCalcDashBracketScroll", leftBox, "UIPanelScrollFrameTemplate")
    bracketScroll:SetPoint("TOPLEFT", leftBox, "TOPLEFT", 6, -40)
    bracketScroll:SetPoint("BOTTOMRIGHT", leftBox, "BOTTOMRIGHT", -24, 6)
    local bracketChild = CreateFrame("Frame", nil, bracketScroll)
    bracketChild:SetSize(tblW - 30, 1)
    bracketScroll:SetScrollChild(bracketChild)
    dashRefs.bracketChild = bracketChild
    dashRefs.bracketRows = {}

    local bracketEmpty = leftBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bracketEmpty:SetPoint("CENTER", leftBox, "CENTER", -8, -10)
    bracketEmpty:SetText("|cff888888No bracket data yet.|r")
    dashRefs.bracketEmpty = bracketEmpty

    local rightBox = CreateFrame("Frame", nil, dashFrame, backdrop)
    rightBox:SetSize(tblW, 186)
    rightBox:SetPoint("TOPRIGHT", chartArea, "BOTTOMRIGHT", 0, -8)
    NS.ApplyBackdrop(rightBox, 0.65, 0.30, 0.36, 0.48)

    local rightHdr = rightBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rightHdr:SetPoint("TOPLEFT", rightBox, "TOPLEFT", 10, -8)
    rightHdr:SetText("|cffffd100Top Looted Mats (DE)|r")

    local bagsMatsText = rightBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bagsMatsText:SetPoint("TOPRIGHT", rightBox, "TOPRIGHT", -76, -8)
    bagsMatsText:SetJustifyH("RIGHT")
    dashRefs.bagsMatsText = bagsMatsText

    local sellMatsBtn = CreateFrame("Button", nil, rightBox, "UIPanelButtonTemplate")
    sellMatsBtn:SetSize(64, 18)
    sellMatsBtn:SetPoint("TOPRIGHT", rightBox, "TOPRIGHT", -6, -5)
    sellMatsBtn:SetText("Sell Mats")
    sellMatsBtn:SetScript("OnClick", function()
        if not (NS.IsAuctionHouseOpen and NS.IsAuctionHouseOpen()) then
            NS.PrintMsg("Open the Auction House first to post enchanting mats.")
            return
        end
        local matByID = NS.MATERIAL_BY_ID or {}
        local bags = NS.GetCarriedBagIndices and NS.GetCarriedBagIndices() or { 0, 1, 2, 3, 4, 5 }
        for _, bag in ipairs(bags) do
            local slots = NS.SafeGetContainerNumSlots and NS.SafeGetContainerNumSlots(bag) or 0
            for slot = 1, slots do
                local link, count, itemID = NS.SafeGetContainerItem(bag, slot)
                if itemID and matByID[itemID] and count and count > 0 then
                    local unitPrice = NS.GetEffectivePrice and NS.GetEffectivePrice(itemID) or 0
                    if unitPrice > 0 then
                        local loc = ItemLocation and ItemLocation:CreateFromBagAndSlot(bag, slot)
                        local posted = false
                        if loc and C_AuctionHouse and type(C_AuctionHouse.PostCommodity) == "function" then
                            local ok = pcall(C_AuctionHouse.PostCommodity, loc, 2, count, unitPrice)
                            posted = ok
                        end
                        if not posted and loc and C_AuctionHouse and type(C_AuctionHouse.PostItem) == "function" then
                            local ok = pcall(C_AuctionHouse.PostItem, loc, 2, count, unitPrice * count, unitPrice * count)
                            posted = ok
                        end
                        if posted then
                            local mName = (matByID[itemID] and matByID[itemID].name) or link or ("Item #" .. tostring(itemID))
                            NS.PrintMsg(string.format("Posted %dx %s at %s (Match, 0 undercut).", count, mName, NS.FormatMoney(unitPrice)))
                            RefreshDashboardUI()
                            return
                        end
                    end
                end
            end
        end
        NS.PrintMsg("No priced enchanting materials found in bags to post.")
    end)
    sellMatsBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Quick Post Mats (Match Price)", 1, 0.82, 0)
        GameTooltip:AddLine("Posts 1 stack of carried enchanting materials per click at exact Match price (0 undercut).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    sellMatsBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    local rightCols = rightBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rightCols:SetPoint("TOPLEFT", rightBox, "TOPLEFT", 10, -24)
    rightCols:SetText("|cff888888Material                                 Qty        Net (-5%)|r")

    local matScroll = CreateFrame("ScrollFrame", "SalvageCalcDashMatScroll", rightBox, "UIPanelScrollFrameTemplate")
    matScroll:SetPoint("TOPLEFT", rightBox, "TOPLEFT", 6, -40)
    matScroll:SetPoint("BOTTOMRIGHT", rightBox, "BOTTOMRIGHT", -24, 6)
    local matChild = CreateFrame("Frame", nil, matScroll)
    matChild:SetSize(tblW - 30, 1)
    matScroll:SetScrollChild(matChild)
    dashRefs.matChild = matChild
    dashRefs.matRows = {}

    local matEmpty = rightBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    matEmpty:SetPoint("CENTER", rightBox, "CENTER", -8, -10)
    matEmpty:SetText("|cff888888No looted mats yet.|r")
    dashRefs.matEmpty = matEmpty

    -- Essence Arbitrage strip at bottom (clickable to search AH)
    local arbBox = CreateFrame("Button", nil, dashFrame, backdrop)
    arbBox:SetPoint("BOTTOMLEFT", dashFrame, "BOTTOMLEFT", 14, 10)
    arbBox:SetPoint("BOTTOMRIGHT", dashFrame, "BOTTOMRIGHT", -14, 10)
    arbBox:SetHeight(32)
    NS.ApplyBackdrop(arbBox, 0.72, 0.30, 0.36, 0.48)
    local arbText = arbBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    arbText:SetPoint("LEFT", arbBox, "LEFT", 10, 0)
    arbText:SetPoint("RIGHT", arbBox, "RIGHT", -84, 0)
    arbText:SetJustifyH("LEFT")
    dashRefs.arbText = arbText

    local convertBtn = CreateFrame("Button", nil, arbBox, "UIPanelButtonTemplate")
    convertBtn:SetSize(72, 20)
    convertBtn:SetPoint("RIGHT", arbBox, "RIGHT", -6, 0)
    convertBtn:SetText("Split")
    convertBtn:Hide()
    convertBtn:SetScript("OnClick", function()
        local targetID = dashRefs.topArbID
        if not targetID then return end
        local bags = NS.GetCarriedBagIndices and NS.GetCarriedBagIndices() or { 0, 1, 2, 3, 4, 5 }
        for _, bag in ipairs(bags) do
            local slots = NS.SafeGetContainerNumSlots and NS.SafeGetContainerNumSlots(bag) or 0
            for slot = 1, slots do
                local _, count, itemID = NS.SafeGetContainerItem(bag, slot)
                if itemID == targetID and count and count >= (dashRefs.topArbNeed or 1) then
                    if C_Container and type(C_Container.UseContainerItem) == "function" then
                        pcall(C_Container.UseContainerItem, bag, slot)
                    elseif type(UseContainerItem) == "function" then
                        pcall(UseContainerItem, bag, slot)
                    end
                    C_Timer.After(0.25, RefreshDashboardUI)
                    return
                end
            end
        end
    end)
    dashRefs.convertBtn = convertBtn
    arbBox:SetScript("OnClick", function()
        if dashRefs.topArbEssence and NS.IsAuctionHouseOpen and NS.IsAuctionHouseOpen() and Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.MultiSearch then
            pcall(Auctionator.API.v1.MultiSearch, ADDON_NAME, { dashRefs.topArbEssence })
        end
    end)
    arbBox:SetScript("OnEnter", function(self)
        if not GameTooltip or not dashRefs.topArbEssence then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Essence Arbitrage", 1, 0.82, 0)
        GameTooltip:AddLine("Click to search Auctionator for: " .. dashRefs.topArbEssence, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    arbBox:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    dashFrame:SetScript("OnShow", RefreshDashboardUI)
    dashFrame:SetScript("OnUpdate", function(self, elapsed)
        self._badgeTick = (self._badgeTick or 0) + elapsed
        if self._badgeTick >= 1.0 then
            self._badgeTick = 0
            if dashRefs.salvagerBadge and NS.FormatSalvagerBadgeText then
                dashRefs.salvagerBadge:SetText(NS.FormatSalvagerBadgeText())
            end
        end
    end)
    dashFrame:Hide()
    if type(NS.MakeWindowResizable) == "function" then
        NS.MakeWindowResizable(dashFrame, "dashboard", 580, 340, 1200, 900, function(w, h)
            local cW = (w - 28 - 18) / 4
            for idx, card in ipairs(dashRefs.kpiCards or {}) do
                card:SetWidth(cW)
                card:ClearAllPoints()
                card:SetPoint("TOPLEFT", dashFrame, "TOPLEFT", 14 + (idx - 1) * (cW + 6), -68)
                if card._val then card._val:SetWidth(cW - 16) end
                if card._sub then card._sub:SetWidth(cW - 16) end
            end
            local chartH = math.max(76, math.floor((h - 196) * 0.45))
            chartArea:SetHeight(chartH)
            local pH = chartH - 30
            for i = 1, 5 do
                local frac = (i - 1) / 4
                local y = 20 + frac * pH
                if dashRefs.gridLines[i] then
                    dashRefs.gridLines[i]:ClearAllPoints()
                    dashRefs.gridLines[i]:SetPoint("BOTTOMLEFT", chartArea, "BOTTOMLEFT", 52, y)
                    dashRefs.gridLines[i]:SetPoint("BOTTOMRIGHT", chartArea, "BOTTOMRIGHT", -10, y)
                end
                if dashRefs.yLabels[i] then
                    dashRefs.yLabels[i]:ClearAllPoints()
                    dashRefs.yLabels[i]:SetPoint("RIGHT", chartArea, "BOTTOMLEFT", 48, y)
                end
            end
            local tW = (w - 28 - 8) / 2
            local tH = math.max(64, h - 130 - chartH - 8 - 48)
            leftBox:SetSize(tW, tH)
            rightBox:SetSize(tW, tH)
            local childW = math.max(100, tW - 30)
            bracketChild:SetWidth(childW)
            matChild:SetWidth(childW)
            for _, r in ipairs(dashRefs.bracketRows or {}) do
                r:SetWidth(childW)
            end
            local matNameW = math.max(70, childW - 160)
            for _, r in ipairs(dashRefs.matRows or {}) do
                r:SetWidth(childW)
                if r.name then r.name:SetWidth(matNameW) end
            end
            if type(bracketScroll.UpdateScrollChildRect) == "function" then bracketScroll:UpdateScrollChildRect() end
            if type(matScroll.UpdateScrollChildRect) == "function" then matScroll:UpdateScrollChildRect() end
            if dashRefs.lastSummary and dashFrame:IsShown() then
                RenderChart(dashRefs.lastSummary)
            end
        end)
    end
    return dashFrame
end

local function ToggleDashboardFrame(forceState)
    local frame = CreateDashboardFrame()
    if forceState == true then
        frame:Show()
    elseif forceState == false then
        frame:Hide()
    elseif frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
    end
end

NS.ToggleDashboardFrame = ToggleDashboardFrame
NS.RefreshDashboardUI = RefreshDashboardUI
