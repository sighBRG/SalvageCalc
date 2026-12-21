# SalvageCalc — Project Guidelines

## Overview
- **Game / Client:** World of Warcraft Forever (`Interface: 16001`).
- **Optional Dependency:** `Auctionator` (addon must also load and work cleanly without it in manual override mode).
- **SavedVariables:** `SalvageCalcDB`.
- **Slash Commands:** `/salvage`, `/sc`, `/salvager`.

## File Layout & Responsibilities
Load order is defined in `SalvageCalc.toc`:
1. `SalvageCalc.lua` — Core engine, math/EV tables (`BRACKETS`, `MATERIALS`, `MATERIAL_BY_ID`), `DEFAULTS` & `SalvageCalcDB` init, Auctionator integration, docked/inline tooltips, main window, `DE Queue`, minimap button, AH quick button, shared `NS.*` API & `NS.Analytics`.
2. `SalvageCalc_BuyQueue.lua` — AH Auto-Buy Queue / Sniper (`Buy Queue`), modern `C_AuctionHouse` + legacy AH scanning, throttling, safety guards (session cap, gold reserve, combat/hide override binding cleanup), mouse-wheel buying, sorting (`profit`, `profitPct`, `price`).
3. `SalvageCalc_Dashboard.lua` — Analytics Dashboard (`Dashboard`): KPI cards, interactive charts (`Cumul. Gold`, `Daily`, `EV vs Real`, `Best Hours`), bracket & mat tables, `Sell Mats`, essence arbitrage (`Split`/`Combine`), `Export` modal.
4. `SalvageCalc_Options.lua` — Appearance & theme settings (`Options → AddOns → SalvageCalc` / `/sc options`): theme presets, border style (`Classic` / `Flat 1px`), colors, scale, opacity, text size, reset positions/sizes.
5. `SalvageCalc_Extras.lua` — `Bracket Radar` (`/sc radar`), `Craft Shuffle` live TradeSkill profit overlay (`/sc shuffle`), and shared `Outlier Guard` essence sanity checks.
6. `Bindings.xml` — Native WoW keybindings (`SalvageCalcDEActionBtn`, toggle Main / DE Queue / Buy Queue / Dashboard).

## Architecture & Conventions
- **Shared namespace:** Every `.lua` file starts with `local ADDON_NAME, NS = ...` and `NS = NS or {}`. Reuse `NS.*` helpers instead of duplicating utilities:
  - DB & formatting: `NS.GetDB()`, `NS.FormatMoney()`, `NS.PrintMsg()`.
  - UI & theming: `NS.BACKDROP_TEMPLATE`, `NS.ApplyBackdrop()`, `NS.SafeSetColorTexture()`, `NS.ApplyAppearance()`, `NS.MakeWindowResizable()`.
  - WoW API wrappers: `NS.SafeRegisterEvent()`, `NS.SafeGetItemInfo()`, `NS.SafeGetItemInfoInstant()`, `NS.SafeGetDetailedItemLevel()`, `NS.SafeGetItemIcon()`, `NS.SafeGetContainerNumSlots()`, `NS.SafeGetContainerItem()`, `NS.SafeRequestLoadItemDataByID()`.
  - State/guards: `NS.IsInCombat()`, `NS.IsAuctionHouseOpen()`, `NS.IsItemNonDisenchantable()`.
  - Pricing/math: `NS.AH_CUT_MULTIPLIER` (`0.95`), `NS.GetEffectivePrice()`, `NS.CalculateBracketValues()`, `NS.GetDisenchantValuation()`, `NS.ComputeMatTableValues()`, `NS.GetTargetProfitCopper()`, `NS.SetTargetProfitSilver()`.
- **Cross-window sync:** When changing shared settings (`targetProfitSilver`, `salvagerActive`, `buyIncludeWeapons`, session counts, scale, positions), notify peer windows via `NS.On*Changed` / `NS.On*Updated` callbacks rather than directly poking another file's frames.
- **Defensive SavedVariables:** Validate every new `SalvageCalcDB` field on read/init (`type(...)` / allowed enum values) with sensible defaults so upgrades never crash on existing user data.
- **Combat & AH safety:**
  - Never mutate secure buttons or override bindings during combat lockdown (`NS.IsInCombat()`).
  - Always clear `SetOverrideBindingClick` on STOP, `AUCTION_HOUSE_CLOSED`, window hide, cap/reserve hit, and `PLAYER_REGEN_DISABLED`.
  - Keep both modern (`C_AuctionHouse`) and legacy AH code paths working when modifying `Buy Queue`.
- **UI polish:**
  - Keep windows on `"HIGH"` strata with `SetToplevel(true)` and resizable via `NS.MakeWindowResizable`.
  - For single-line table labels, set `SetWordWrap(false)` and `SetMaxLines(1)` so resizing truncates cleanly.
  - Keep controls consistent with existing widgets (e.g., cycling `Sort:` buttons, color-coded green profit text `|cff40ff40...|r`, gold headers `|cffffd100...|r`).

## Release & Versioning Checklist
When releasing a change (even a small patch), update all three places together:
1. `SalvageCalc.toc` → `## Version: x.y.z`
2. `SalvageCalc.lua` → `local ADDON_VERSION = "x.y.z"`
3. `CHANGELOG.md` → add a new `## vx.y.z (YYYY)` section at the top matching the existing Markdown style.

## Communication & Workflow
- Chat with the user in the language they use (often Swedish); keep code, UI strings, comments, `CHANGELOG.md`, `README.md`, and suggested CurseForge replies in English.
- Keep edits minimal and scoped to the request—do not refactor unrelated sections of `SalvageCalc.lua` (it is a large file).
- When replying to user/CurseForge feature requests, provide a short, friendly English reply ready to paste once the change and changelog are updated.
- Verification: `lua`/`luac` may not be installed locally; review edits carefully and remind the user to verify in-game with `/reload`.
