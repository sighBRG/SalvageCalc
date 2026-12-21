local ADDON_NAME, NS = ...
ADDON_NAME = ADDON_NAME or "SalvageCalc"
NS = NS or {}

local OPT_WIDTH = 420
local OPT_HEIGHT = 496

local THEME_PRESETS = {
    { id = "arcane",   name = "Arcane Blue",   bgR = 0.06, bgG = 0.07, bgB = 0.10, borderR = 0.30, borderG = 0.36, borderB = 0.48 },
    { id = "elvui",    name = "Dark / ElvUI",  bgR = 0.04, bgG = 0.04, bgB = 0.05, borderR = 0.16, borderG = 0.16, borderB = 0.18 },
    { id = "emerald",  name = "Fel Emerald",   bgR = 0.04, bgG = 0.09, bgB = 0.06, borderR = 0.18, borderG = 0.58, borderB = 0.34 },
    { id = "crimson",  name = "Blood Crimson", bgR = 0.10, bgG = 0.04, bgB = 0.05, borderR = 0.65, borderG = 0.20, borderB = 0.24 },
    { id = "gold",     name = "Royal Gold",    bgR = 0.07, bgG = 0.06, bgB = 0.10, borderR = 0.72, borderG = 0.56, borderB = 0.18 },
}

local optFrame = nil
local optRefs = {}

local function GetAppearance()
    local db = NS.GetDB and NS.GetDB() or SalvageCalcDB or {}
    if type(db.appearance) ~= "table" then
        db.appearance = { theme = "arcane", bgR = 0.06, bgG = 0.07, bgB = 0.10, borderR = 0.30, borderG = 0.36, borderB = 0.48, fontScale = 1.0 }
    end
    return db, db.appearance
end

local function RefreshOptionsUI()
    if not optFrame then return end
    local db, ap = GetAppearance()
    if type(optFrame.SetScale) == "function" then
        optFrame:SetScale(db.uiScale or 1.0)
    end

    for _, p in ipairs(THEME_PRESETS) do
        local btn = optRefs.presetBtns[p.id]
        if btn then
            local fs = btn:GetFontString()
            if ap.theme == p.id then
                btn:Disable()
                if fs then fs:SetTextColor(0.45, 1.0, 0.45) end
            else
                btn:Enable()
                if fs then fs:SetTextColor(1.0, 0.82, 0.0) end
            end
        end
    end

    if optRefs.bgSwatchTex then
        NS.SafeSetColorTexture(optRefs.bgSwatchTex, ap.bgR or 0.06, ap.bgG or 0.07, ap.bgB or 0.10, 1)
    end
    if optRefs.borderSwatchTex then
        NS.SafeSetColorTexture(optRefs.borderSwatchTex, ap.borderR or 0.30, ap.borderG or 0.36, ap.borderB or 0.48, 1)
    end
    if optRefs.accentSwatchTex then
        NS.SafeSetColorTexture(optRefs.accentSwatchTex, ap.accentR or 0.33, ap.accentG or 0.80, ap.accentB or 1.00, 1)
    end
    if optRefs.borderStyleBtn then
        optRefs.borderStyleBtn:SetText((ap.borderStyle == "flat") and "Border: Flat 1px" or "Border: Classic")
    end

    if optRefs.fontValText then
        optRefs.fontValText:SetText(string.format("%d%%", math.floor(((ap.fontScale or 1.0) * 100) + 0.5)))
    end
    if optRefs.scaleValText then
        optRefs.scaleValText:SetText(string.format("%d%%", math.floor(((db.uiScale or 1.0) * 100) + 0.5)))
    end
    if optRefs.opacityValText then
        optRefs.opacityValText:SetText(string.format("%d%%", math.floor(((db.windowOpacity or 1.0) * 100) + 0.5)))
    end
    if optRefs.conservativeCheck then
        optRefs.conservativeCheck:SetChecked(db.conservativeMode == true)
    end
end

local function OpenColorPicker(r, g, b, onChanged)
    if not ColorPickerFrame then return end
    local function ApplyColor(nr, ng, nb)
        onChanged(nr, ng, nb)
        if NS.ApplyAppearance then NS.ApplyAppearance() end
        RefreshOptionsUI()
    end

    if type(ColorPickerFrame.SetupColorPickerAndShow) == "function" then
        ColorPickerFrame:SetupColorPickerAndShow({
            r = r,
            g = g,
            b = b,
            hasOpacity = false,
            swatchFunc = function()
                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                ApplyColor(nr, ng, nb)
            end,
            cancelFunc = function(prev)
                if prev then
                    ApplyColor(prev.r or r, prev.g or g, prev.b or b)
                end
            end,
        })
    else
        ColorPickerFrame.hasOpacity = false
        ColorPickerFrame.previousValues = { r, g, b }
        ColorPickerFrame.func = function()
            local nr, ng, nb = ColorPickerFrame:GetColorRGB()
            ApplyColor(nr, ng, nb)
        end
        ColorPickerFrame.cancelFunc = function(prev)
            if prev then
                ApplyColor(prev[1] or r, prev[2] or g, prev[3] or b)
            end
        end
        ColorPickerFrame:SetColorRGB(r, g, b)
        ColorPickerFrame:Hide()
        ColorPickerFrame:Show()
    end
end

local function CreateOptionsFrame()
    if optFrame then return optFrame end

    local backdrop = BackdropTemplateMixin and "BackdropTemplate" or nil
    optFrame = CreateFrame("Frame", "SalvageCalcOptionsFrame", UIParent, backdrop)
    optFrame:SetSize(OPT_WIDTH, OPT_HEIGHT)
    optFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    optFrame:SetFrameStrata("HIGH")
    if type(optFrame.SetToplevel) == "function" then optFrame:SetToplevel(true) end
    optFrame:SetMovable(true)
    optFrame:EnableMouse(true)
    optFrame:RegisterForDrag("LeftButton")
    optFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    optFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    optFrame:SetClampedToScreen(true)
    NS.ApplyBackdrop(optFrame, 0.96, 0.30, 0.36, 0.48)
    tinsert(UISpecialFrames, "SalvageCalcOptionsFrame")

    local icon = optFrame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 14, -10)
    icon:SetTexture("Interface\\AddOns\\SalvageCalc\\icon")

    local title = optFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    title:SetText("|cff55ccffSalvage|r|cffffd100Calc|r Appearance")

    local closeBtn = CreateFrame("Button", nil, optFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", optFrame, "TOPRIGHT", -4, -4)

    -- Section 1: Theme Presets
    local themeHdr = optFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    themeHdr:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 16, -42)
    themeHdr:SetText("|cffffd100Theme Presets|r")

    optRefs.presetBtns = {}
    for i, p in ipairs(THEME_PRESETS) do
        local btn = CreateFrame("Button", nil, optFrame, "UIPanelButtonTemplate")
        local col = (i - 1) % 3
        local row = math.floor((i - 1) / 3)
        btn:SetSize(124, 24)
        btn:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 16 + col * 130, -60 - row * 28)
        btn:SetText(p.name)
        btn:SetScript("OnClick", function()
            local _, ap = GetAppearance()
            ap.theme = p.id
            ap.bgR, ap.bgG, ap.bgB = p.bgR, p.bgG, p.bgB
            ap.borderR, ap.borderG, ap.borderB = p.borderR, p.borderG, p.borderB
            if NS.ApplyAppearance then NS.ApplyAppearance() end
            RefreshOptionsUI()
        end)
        optRefs.presetBtns[p.id] = btn
    end

    -- Section 2: Custom Colors
    local colorHdr = optFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    colorHdr:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 16, -124)
    colorHdr:SetText("|cffffd100Custom Colors|r")

    local function MakeColorRow(yOffset, labelText, getRGB, setRGB)
        local lbl = optFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        lbl:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 16, yOffset)
        lbl:SetText(labelText)

        local swatch = CreateFrame("Button", nil, optFrame, backdrop)
        swatch:SetSize(28, 20)
        swatch:SetPoint("TOPRIGHT", optFrame, "TOPRIGHT", -96, yOffset + 2)
        NS.ApplyBackdrop(swatch, 1.0, 0.8, 0.8, 0.8)
        local tex = swatch:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", swatch, "TOPLEFT", 3, -3)
        tex:SetPoint("BOTTOMRIGHT", swatch, "BOTTOMRIGHT", -3, 3)

        local pickBtn = CreateFrame("Button", nil, optFrame, "UIPanelButtonTemplate")
        pickBtn:SetSize(72, 22)
        pickBtn:SetPoint("LEFT", swatch, "RIGHT", 6, 0)
        pickBtn:SetText("Pick...")
        local function Trigger()
            local r, g, b = getRGB()
            OpenColorPicker(r, g, b, setRGB)
        end
        swatch:SetScript("OnClick", Trigger)
        pickBtn:SetScript("OnClick", Trigger)
        return tex
    end

    optRefs.bgSwatchTex = MakeColorRow(-146, "Background Color", function()
        local _, ap = GetAppearance()
        return ap.bgR or 0.06, ap.bgG or 0.07, ap.bgB or 0.10
    end, function(r, g, b)
        local _, ap = GetAppearance()
        ap.theme = "custom"
        ap.bgR, ap.bgG, ap.bgB = r, g, b
    end)

    optRefs.borderSwatchTex = MakeColorRow(-174, "Border Color", function()
        local _, ap = GetAppearance()
        return ap.borderR or 0.30, ap.borderG or 0.36, ap.borderB or 0.48
    end, function(r, g, b)
        local _, ap = GetAppearance()
        ap.theme = "custom"
        ap.borderR, ap.borderG, ap.borderB = r, g, b
    end)

    optRefs.accentSwatchTex = MakeColorRow(-202, "Accent Color (Chart)", function()
        local _, ap = GetAppearance()
        return ap.accentR or 0.33, ap.accentG or 0.80, ap.accentB or 1.00
    end, function(r, g, b)
        local _, ap = GetAppearance()
        ap.accentR, ap.accentG, ap.accentB = r, g, b
    end)

    local classColBtn = CreateFrame("Button", nil, optFrame, "UIPanelButtonTemplate")
    classColBtn:SetSize(110, 22)
    classColBtn:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 16, -230)
    classColBtn:SetText("Class Color")
    classColBtn:SetScript("OnClick", function()
        if UnitClass and RAID_CLASS_COLORS then
            local _, cls = UnitClass("player")
            local c = cls and RAID_CLASS_COLORS[cls]
            if c then
                local _, ap = GetAppearance()
                ap.theme = "custom"
                ap.borderR, ap.borderG, ap.borderB = c.r, c.g, c.b
                ap.accentR, ap.accentG, ap.accentB = c.r, c.g, c.b
                if NS.ApplyAppearance then NS.ApplyAppearance() end
                RefreshOptionsUI()
            end
        end
    end)

    local borderStyleBtn = CreateFrame("Button", nil, optFrame, "UIPanelButtonTemplate")
    borderStyleBtn:SetSize(134, 22)
    borderStyleBtn:SetPoint("LEFT", classColBtn, "RIGHT", 8, 0)
    borderStyleBtn:SetText("Border: Classic")
    borderStyleBtn:SetScript("OnClick", function()
        local _, ap = GetAppearance()
        ap.borderStyle = (ap.borderStyle == "flat") and "classic" or "flat"
        if NS.ApplyAppearance then NS.ApplyAppearance() end
        RefreshOptionsUI()
    end)
    optRefs.borderStyleBtn = borderStyleBtn

    -- Section 3: Text Size, UI Scale & Opacity
    local sizeHdr = optFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sizeHdr:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 16, -264)
    sizeHdr:SetText("|cffffd100Text Size, Scale & Opacity|r")

    local function MakeStepper(yOffset, labelText, onStep)
        local lbl = optFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        lbl:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 16, yOffset)
        lbl:SetText(labelText)

        local plusBtn = CreateFrame("Button", nil, optFrame, "UIPanelButtonTemplate")
        plusBtn:SetSize(26, 22)
        plusBtn:SetPoint("TOPRIGHT", optFrame, "TOPRIGHT", -16, yOffset + 2)
        plusBtn:SetText("+")
        plusBtn:SetScript("OnClick", function() onStep(1); RefreshOptionsUI() end)

        local valText = optFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        valText:SetPoint("RIGHT", plusBtn, "LEFT", -8, 0)
        valText:SetWidth(46)
        valText:SetJustifyH("CENTER")

        local minusBtn = CreateFrame("Button", nil, optFrame, "UIPanelButtonTemplate")
        minusBtn:SetSize(26, 22)
        minusBtn:SetPoint("RIGHT", valText, "LEFT", -8, 0)
        minusBtn:SetText("-")
        minusBtn:SetScript("OnClick", function() onStep(-1); RefreshOptionsUI() end)

        return valText
    end

    optRefs.fontValText = MakeStepper(-286, "Text Size (All Windows)", function(dir)
        local _, ap = GetAppearance()
        local cur = ap.fontScale or 1.0
        local nxt = math.max(0.85, math.min(1.35, math.floor((cur + dir * 0.05) * 100 + 0.5) / 100))
        ap.fontScale = nxt
        if NS.ApplyAppearance then NS.ApplyAppearance() end
    end)

    optRefs.scaleValText = MakeStepper(-316, "Window UI Scale", function(dir)
        local db = GetAppearance()
        local cur = db.uiScale or 1.0
        if NS.SetUIScale then
            NS.SetUIScale(cur + dir * 0.05)
        end
        if NS.ApplyAppearance then NS.ApplyAppearance() end
    end)

    optRefs.opacityValText = MakeStepper(-346, "Background Opacity", function(dir)
        local db = GetAppearance()
        local cur = db.windowOpacity or 1.0
        if NS.SetWindowOpacity then
            NS.SetWindowOpacity(cur + dir * 0.05)
        end
    end)

    -- Section 4: Valuation Mode
    local safeHdr = optFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    safeHdr:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 16, -380)
    safeHdr:SetText("|cffffd100Valuation Mode|r")

    local conservativeCheck = CreateFrame("CheckButton", nil, optFrame, "UICheckButtonTemplate")
    conservativeCheck:SetSize(22, 22)
    conservativeCheck:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 14, -398)
    conservativeCheck:SetScript("OnClick", function(self)
        local db = GetAppearance()
        db.conservativeMode = self:GetChecked() and true or false
        if NS.RefreshMainUI then NS.RefreshMainUI() end
        if type(NS.OnTargetProfitChanged) == "function" then NS.OnTargetProfitChanged() end
        if db.conservativeMode then
            NS.PrintMsg("Safe Mode: |cff40ff40ON|r (common drop only: Dust for Armor, Essence for Weapons).")
        else
            NS.PrintMsg("Safe Mode: |cffffd100OFF|r (standard EV across Dust, Essence, and Shards).")
        end
    end)
    conservativeCheck:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Safe Mode (Common Drop Only)", 1, 0.82, 0)
        GameTooltip:AddLine("Off (default): Standard EV across Dust, Essence, and Shards.", 1, 1, 1, true)
        GameTooltip:AddLine("On: Values Uncommon Armor using 100% Dust only (Weapons: 100% Essence only), ignoring lower-chance Essence/Shard rolls for a safer floor.", 0.75, 0.90, 1.0, true)
        GameTooltip:Show()
    end)
    conservativeCheck:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    optRefs.conservativeCheck = conservativeCheck

    local conservativeLabel = optFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    conservativeLabel:SetPoint("LEFT", conservativeCheck, "RIGHT", 4, 0)
    conservativeLabel:SetText("Safe Mode (Common Drop Only)")

    -- Reset to Default button
    local resetBtn = CreateFrame("Button", nil, optFrame, "UIPanelButtonTemplate")
    resetBtn:SetSize(134, 24)
    resetBtn:SetPoint("BOTTOMLEFT", optFrame, "BOTTOMLEFT", 16, 14)
    resetBtn:SetText("Reset Theme")
    resetBtn:SetScript("OnClick", function()
        local _, ap = GetAppearance()
        ap.theme = "arcane"
        ap.bgR, ap.bgG, ap.bgB = 0.06, 0.07, 0.10
        ap.borderR, ap.borderG, ap.borderB = 0.30, 0.36, 0.48
        ap.accentR, ap.accentG, ap.accentB = 0.33, 0.80, 1.00
        ap.borderStyle = "classic"
        ap.fontScale = 1.0
        if NS.SetUIScale then NS.SetUIScale(1.0) end
        if NS.SetWindowOpacity then NS.SetWindowOpacity(1.0) end
        if NS.ApplyAppearance then NS.ApplyAppearance() end
        RefreshOptionsUI()
        NS.PrintMsg("Appearance reset to Arcane Blue defaults.")
    end)

    local resetPosBtn = CreateFrame("Button", nil, optFrame, "UIPanelButtonTemplate")
    resetPosBtn:SetSize(134, 24)
    resetPosBtn:SetPoint("LEFT", resetBtn, "RIGHT", 8, 0)
    resetPosBtn:SetText("Reset Pos & Size")
    resetPosBtn:SetScript("OnClick", function()
        if NS.ResetAllPositionsAndSizes then
            NS.ResetAllPositionsAndSizes()
        end
    end)

    optFrame:SetScript("OnShow", RefreshOptionsUI)
    optFrame:Hide()
    if type(NS.MakeWindowResizable) == "function" then
        NS.MakeWindowResizable(optFrame, "options", 360, 260, 720, 620, nil)
    end
    return optFrame
end

local function ToggleOptionsFrame(forceState)
    local frame = CreateOptionsFrame()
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

-- Register a clean launcher in Blizzard's Options -> AddOns -> SalvageCalc
local function RegisterBlizzardSettingsPanel()
    local panel = CreateFrame("Frame")
    panel.name = "SalvageCalc"
    local hdr = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    hdr:SetPoint("TOPLEFT", 16, -16)
    hdr:SetText("|cff55ccffSalvage|r|cffffd100Calc|r")
    local desc = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -8)
    desc:SetText("Customize themes, background/border colors, text size, UI scale, and opacity.")
    local openBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    openBtn:SetSize(180, 26)
    openBtn:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
    openBtn:SetText("Open Appearance Options")
    openBtn:SetScript("OnClick", function()
        ToggleOptionsFrame(true)
    end)

    if Settings and type(Settings.RegisterCanvasLayoutCategory) == "function" then
        local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, "SalvageCalc")
        if ok and category then
            pcall(Settings.RegisterAddOnCategory, category)
        end
    elseif type(InterfaceOptions_AddCategory) == "function" then
        pcall(InterfaceOptions_AddCategory, panel)
    end
end

RegisterBlizzardSettingsPanel()

NS.ToggleOptionsFrame = ToggleOptionsFrame
NS.RefreshOptionsUI = RefreshOptionsUI
