# Changelog

## v1.8.4 (2026)
- **NEW — TradeSkillMaster (TSM) Price Source Support:**
  - Added optional `TradeSkillMaster` support via `TSM_API.GetCustomPriceValue` (`"i:" .. itemID`), listed in `OptionalDeps`, with automatic refresh on `ADDON_LOADED`.
  - Added a **`Price Source`** selector in **`Appearance` (`/sc options`)** cycling **`Auto (Auctionator -> TSM)`** (default), **`Auctionator Only`**, **`TSM: DBMarket`**, and **`TSM: DBMinBuyout`**, with live `Auctionator` / `TradeSkillMaster` detection status on hover.
  - All EV tables, tooltips, `Buy Queue`, `Dashboard`, `Bracket Radar`, and `Craft Shuffle` now automatically inherit the chosen price source (note: Auctionator's `Scan Mats` / `Search All` shopping-list buttons still require Auctionator).
- **FIX — `ilvl Other (Qty 0)` on Fast / Laggy Disenchants:**
  - Cached the exact target item snapshot (`deTrack.stagedTargetItem`) right when `UNIT_SPELLCAST_SENT` fires (before any bag removal occurs) and extracted `deTrack.FinalizeActive()`.
  - Extended unresolved auto-close wait from `0.70s` to `2.20s` so delayed `BAG_UPDATE_DELAYED` events resolve naturally, and falls back to the verified `UNIT_SPELLCAST_SENT` target item before flushing to `"Other"` — preventing `Qty: 0` / missing `Spent` entries when chaining DEs rapidly.
- **POLISH — Clean Keybinding Labels (`Options → Key Bindings`):**
  - Shortened **`Disenchant Next (DE Queue)`** to **`Disenchant Next`** so all 6 SalvageCalc bindings fit without truncation under **Options → Key Bindings → AddOns → SalvageCalc**.

## v1.8.3 (2026)
- **NEW — `Buy Queue` Keybind (`Bind Key` + WoW Key Bindings):**
  - Added a **`Bind Key`** button in **`Buy Queue`** (next to `Unhide`) matching `DE Queue`'s keybind UX: click to bind any key or `ALT`/`CTRL`/`SHIFT` combo directly to **`SalvageCalcBuyNextBtn`**, or press `ESC` while listening to clear it.
  - Added native **`Buy Next (Buy Queue)`** binding in `Bindings.xml` under **Options → Key Bindings → AddOns → SalvageCalc**.
  - Keeps full combat-lockdown safety (cannot rebind in combat, restores keyboard propagation if closed while listening) and shows the active keybind inside the **`Buy Next`** button tooltip.

## v1.8.2 (2026)
- **FIX — Destroyed Item Detection (`Bag Sort` / `Slot Swap` Proof) & Missed Buy Costs:**
  - Replaced naive `bag:slot` diffing in `deTrack.Reconcile()` with **total `itemID` count diffing** across carried bags (`newCount < oldCount`), so moving, swapping, or auto-sorting items in bags can never be misidentified as the disenchanted item.
  - Added priority scoring preferring `UNIT_SPELLCAST_SENT`'s exact **`targetHint`** name, Weapon/Armor (`classID == 2/4`), DE-able quality (`2–4`), and items with queued **`buyHistory.pending`** costs — fixing wrong `ilvl` brackets AND missing `Spent` totals in `Dashboard` (`e.g., 1g 43s` instead of `7g 19s`).
- **FIX — `Profit by Bracket` Loot Attribution Race Condition:**
  - Stopped guessing `active.bracketLabel` / `NS.Analytics.lastDEBracket` from the top item in `DE Queue` when `UNIT_SPELLCAST_SUCCEEDED` fires.
  - Buffered any early loot events (`CHAT_MSG_LOOT` / `LOOT_SLOT_CLEARED`) inside `active.pendingLoot` until bag delta resolves the exact destroyed item, then flushed them into `RecordDELoot` under the verified item's bracket so loot, spent cost, and `Learned EV` always land in the same bracket.
  - Prevented unresolved `"Other"` loot on timeout from falling back into the previous DE's bracket.
- **FIX — Reset Sync Across `Dashboard`, `DE Queue` & `Buy Queue`:**
  - Added `NS.OnDEHistoryReset(isLifetime)` so resetting Session or Lifetime clears **`Buy Queue`** session counters (`sessionBoughtCount`, `sessionSpentCopper`, `sessionEstProfitCopper`) and updates the `Cap:` counter immediately.
  - **Shift+Reset (Lifetime)** now also clears `db.buyHistory.pending` and `Buy Queue`'s `boughtKeys` so stale pre-reset purchase prices (e.g., an old `80s` entry popped FIFO ahead of a new `3g` buy) can't corrupt cost tracking.
  - Unified **`DE Queue`'s `Reset`** button to call `NS.ResetDEHistory(...)` instead of duplicating partial reset logic.

## v1.8.1 (2026)
- **NEW — `View: Log / Grouped` Toggle in `DE Queue` (`Session` / `Lifetime`):**
  - Added a **`View: Log` ↔ `View: Grouped`** button on the `Disenchanted Items` header inside **`Session`** and **`Lifetime`** tabs (saved in `SalvageCalcDB.deGroupHistory`, default `Log`).
  - **`Grouped`** merges items sharing the same base **`itemID`** (combining random-enchant suffixes like `of the Bear` / `of Agility` under the base item name, e.g., `Ebonclaw Reaver (x21)` or `Nightscape Pants (x27)`), sorted by count, showing total materials yielded and total net value, with hover tooltips displaying **Times DE'd**, **Variants merged** (when >1 suffix), **Total / Avg Net Value**, **Avg Cost & Total / Avg Profit** (only against entries with tracked buy cost), and **Observed Avg Yield / DE** per material.
  - **Expandable Rows (`[+]` / `[-]`):** Click any grouped row with `x2+` disenchants to expand/collapse every individual disenchant underneath (indented, showing its exact suffix, `ilvl`, yielded materials, and net value).
- **FIX — Responsive Column Widths in `DE Queue` (`Session` / `Lifetime`):**
  - Fixed a typo in `deFrame`'s resize callback (`histScrollChild` → `histMatScrollChild` & `histLogScrollChild`) so **`Materials Received`** and **`Disenchanted Items`** rows now stretch cleanly to the full window width when resized, and dynamically scaled the materials summary column width with the window width.

## v1.8.0 (2026)
- **NEW — `Learned EV` (Per-Quality & Armor/Weapon Empirical Mode, `/sc learned`):**
  - Added a dedicated **`SalvageCalcDB.learnedStats`** tracker keyed separately by **`quality : armor/weapon : ilvl bracket`** (e.g., `2:armor:46-50`, `2:weapon:46-50`, `3:armor:56-60`) so Armor yields (Dust-heavy) and Weapon yields (Essence-heavy) **never contaminate each other**.
  - Added an optional **`Use Learned EV (Own DE Data)`** toggle with configurable **`Min DEs`** threshold (`5–500`, default **`25`**) inside **`Appearance`** (`/sc options`) and **`/sc learned`** (off by default).
  - When enabled, any bucket with at least `Min DEs` recorded disenchants automatically uses **your own observed average material yields** (valued at live Auctionator / Override prices) across the **Main table**, **tooltips**, **`Bracket Radar`**, **`Craft Shuffle`**, and **`Buy Queue`**, displaying a cyan **`*`** with full per-material breakdown on hover (while **`Safe Mode`** always takes priority if enabled).
- **Bug Fix — Weapon `evNet` Recording in Dashboard:**
  - Fixed a parameter-order typo in `NS.Analytics.RecordDEGear` where `isWeapon` was passed into `overrideBonus` instead of `isWeapon` when logging expected DE value (`evNet`).

## v1.7.2 (2026)
- **NEW — `Lock All` Material Price Snapshot (Neutral AH Protection):**
  - Added a 1-click **`Lock All`** button next to **`Reset All`** inside **`Material Prices`** to copy all current live Auctionator prices into locked overrides (ignoring AH updates until you click **`Reset All`**) — ideal before heading to the Neutral AH.
- **NEW — Flexible `g / s / c` Override Format:**
  - `Override (s)` input boxes now accept both decimal silver (**`149.23`**) and gold/silver/copper notation (**`1g 49s 23c`**), with a clear hover tooltip and instant sync to **`Buy Queue`** and **`Bracket Radar`**.

## v1.7.1 (2026)
- **Bug Fix — `Buy Queue` Throttle-Stall Safeguard:**
  - Added a retry cap (`~7s`) when `C_AuctionHouse.IsThrottledMessageSystemReady()` stays busy (e.g., while another AH addon is scanning or during heavy server lag), preventing `Buy Queue` scans from hanging indefinitely at `Checking X / Y items`.
  - Fixed a minor index skip when yielding during a purchase (`scanYieldUntil`).

## v1.7.0 (2026)
- **NEW — `Inc. Bids` (Bid-Only Auctions) & `Sort: Time` in `Buy Queue`:**
  - Added an optional **`Inc. Bids`** checkbox in `Buy Queue` Row 4 (off by default, saved in `SalvageCalcDB.buyIncludeBids`) covering both modern `C_AuctionHouse` and legacy Classic AH bid-only auctions (no buyout).
  - Bid-only rows are clearly tagged **`[BID]`**, display **Time Left** (`Short <30m` / `Medium` / `Long` / `Very Long`) in tooltips, skip auctions where you are already high bidder, verify live `minBid` before bidding, and **do not count bids as bought/spent** in `Dashboard` until you actually win them.
  - Added **`Sort: Time`** to the `Buy Queue` sort button (`Profit` → `Profit %` → `Price` → **`Time`**) so shortest expiring auctions float right to the top!
- **NEW — 4 Additional Theme Presets (3×3 Grid in `Appearance`):**
  - Added **`Frost Sapphire`**, **`Void Amethyst`**, **`Emerald Grove`**, and **`Bronze Copper`** alongside the existing 5 presets (now **9 themes** in a symmetrical 3×3 grid inside `/sc options`).
- **NEW — `What's New` Changelog Popup (`/sc news`):**
  - Automatically displays a clean, scrollable **What's New** highlights window once after each addon update (with a **"Show automatically after addon updates"** checkbox, reopenable anytime via `/sc news`, `/sc changelog`, or the new **`What's New`** button in **`Appearance`**).
- **NEW — Comprehensive Beginner-Friendly Hover Tooltips:**
  - Added clear, detailed hover explanations via a shared `NS.AttachTooltip()` helper across buttons, tabs, filters, and toggles in **`Buy Queue`** (`Sort`, `Cap`, `Skip High Risk`, `Include Weapons`), **`DE Queue`** (`All`, `None`, `Sort`, `Loot Gear`), **`Dashboard`** (`Refresh`, `Export`, date ranges, chart modes), **`Bracket Radar`**, **`Blacklist Manager`**, and **`Appearance`**.

## v1.6.0 — 10K Downloads Edition (2026)
> Huge thank you to everyone for helping **SalvageCalc** hit **10,000+ downloads**!

- **NEW — `Bracket Radar` (`/sc radar`, plus `Radar` buttons in `Buy Queue` & `Dashboard`):**
  - Ranks every **Uncommon Armor**, **Uncommon Weapon**, and **Rare** bracket (`ilvl 26–65`) side by side by **Break-Even**, **Max Buyout**, or **ilvl** — filterable by **`All` / `Armor` / `Weapons` / `Rare`** with 1-click **`Search`** (or **`Queue`**) buttons so you can immediately see where margins are right now.
- **NEW — `Craft Shuffle` Professions Profit Overlay (`/sc shuffle`):**
  - Displays a live **SalvageCalc** card tucked cleanly inside the modern **`ProfessionsFrame`** (above *Track Recipe*, with legacy `TradeSkillFrame` fallback) showing **`Craft Cost`**, **`DE Net (-5%)`**, **`Shuffle Profit`**, and **`ROI %`** with a full per-reagent breakdown on hover.
  - Blends naturally into Blizzard's dark Professions pane by default, with a quick **`x`** hide button on the card and **`Craft Shuffle (Professions)`** + optional **`Use Theme`** toggles in **`Appearance`** (`/sc options`).
  - Reads the **live recipe directly from your client** (works automatically on custom *WoW Forever* recipes with zero hardcoded recipe lists) and caches vendor prices (thread/vials/flux) when visiting merchants.
- **NEW — `Blacklist Manager` (`/sc blacklist` & `Blacklist (N)` in `DE Queue`):**
  - Replaced the one-click wipe button in `DE Queue` with a dedicated **`Blacklist Manager`** window listing every permanently blacklisted Item ID (from either `DE Queue` or `Buy Queue` `Shift+Click Skip`) with hover tooltips, individual **`Remove`** buttons, and **`Clear All`**.
- **NEW — `Min %` (ROI) Filter, `Shift+Skip` Blacklist & `Unhide` in `Buy Queue`:**
  - Added a **`Min %`** input next to **`Safe Mode`** so you can filter out low-ROI deals (e.g., only show deals with `>= 15%` Profit %).
  - **`Shift+Click Skip`** permanently blacklists an Item ID directly from `Buy Queue` (removing all matching listings and syncing with `DE Queue`).
  - Added an **`Unhide`** button showing your session skip count to restore temporarily skipped auctions in one click.
- **NEW — `Outlier Guard` (`!` Warnings):**
  - Automatically flags manipulated or outlier live AH essence prices (`>1.6x` off the `1 Greater <-> 3 Lesser` ratio) with a gold **`!`** icon and explanatory tooltip in **`Material Prices`**, the **Main Bracket Table**, and **`Bracket Radar`**.
- **NEW — Discord / Guild Report in `Dashboard` `Export`:**
  - The **`Export`** modal is now **movable and resizable**, and includes a ready-to-copy 2-line **Discord / Guild summary** (highlighting DE count, spent, net profit, ROI %, and best bracket) right above the full CSV export.
- **NEW — `Main` Quick-Nav Button on Every Window:**
  - Added a compact **`Main`** header button across **`Buy Queue`**, **`DE Queue`**, **`Dashboard`**, **`Bracket Radar`**, **`Blacklist Manager`**, and **`Appearance`** to open or bring the main calculator to the front in one click.
- **Bug Fix — `Inc. Rare` Valuation Fields:**
  - Exposed `hasAnyPrice`, `breakEven`, and `maxBuyout` directly from `BuildDisenchantTooltipModel()` for Uncommon, Rare, and Epic items (fixing **`Inc. Rare`** in `Buy Queue` as well as powering **`Bracket Radar`** and **`Craft Shuffle`**).

## v1.5.7 (2026)
- **Hard-Blocked Crafted Wands by Item ID (All Languages):**
  - Added verified **Item IDs** to `NON_DISENCHANTABLE_ITEMS` so crafted *WoW Forever* wands are reliably blocked on **all client languages** (not just English name matching) in `Buy Queue`, `DE Queue`, tooltips, and Auctionator searches:
    - **`249234`** — *Dreambough Wand*
    - **`249232`** — *Lesser Eternal Wand*
    - **`249237`** — *Greater Eternal Wand*
    - **`249385`** — *Brilliant Wand*
    - **`279246`** — *Torch of Light*
  - Also added *Twisted Nether Wand* to the non-disenchantable name fallback list.

## v1.5.6 (2026)
- **Safer `Safe Mode` Valuation on Weapons:**
  - Updated **`Safe Mode`** to always value items using the **lower-value main drop** (`min(Dust, Essence)`, ignoring Shards) instead of always picking the 75% drop — preventing expensive `100% Essence` spikes on Uncommon Weapons and giving a true conservative floor for both Armor and Weapons.

## v1.5.5 (2026)
- **Locale-Independent `Arcane Salvager` Buff Detection (Spell ID `1283701`):**
  - Updated `HasArcaneSalvagerBuff()` to match the actual *Boosted Disenchanting* buff aura **Spell ID (`1283701`)**, so `DE Queue` and the `Salvager` buff timer work reliably across **all WoW client languages** (French, German, Spanish, Russian, Korean, Chinese, etc.) without relying on localized buff names.

## v1.5.4 (2026)
- **NEW — Optional `Safe Mode` (Common Drop Only):**
  - Added a **`Safe Mode`** checkbox in **`Buy Queue`** (next to the bracket toggles) and **`/sc safe`** (off by default, saved in `SalvageCalcDB.conservativeMode`).
  - When enabled, Uncommon Armor is valued strictly by its most common drop (**100% Dust**; Weapons: **100% Essence**), ignoring lower-chance Essence/Shard rolls across the Main table, tooltips, and **`Buy Queue`** for a more conservative floor on small batches.

## v1.5.3 (2026)
- **Non-Disenchantable Cache Safety Net:**
  - Hardened `IsItemNonDisenchantable()` so an exact match against known non-disenchantable item names (such as *Dreambough Wand*) overrides a cached `false` entry and corrects the cache immediately, preventing crafted wands from slipping into `Buy Queue` if an earlier lookup ran before item info was cached.

## v1.5.2 (2026)
- **NEW — `Buy Queue` `Profit %` (ROI) Sort:**
  - Added **`Sort: Profit %`** to the `Buy Queue` sort button (now cycling **`Sort: Profit` → `Sort: Profit %` → `Sort: Price`**), sorting deals by ROI (`profit / buyoutPrice * 100`) with tie-breakers on raw profit, buyout price, and name.
  - When sorted by **`Profit %`**, the profit column header and values automatically switch to **`Profit %`** (`+XX.X%`), and item tooltips now always display both raw profit and percentage (`+Xg Ys Zc (+XX.X%)`).

## v1.5.1 (2026)
- **Faster `Buy Queue` AH Scanning:**
  - Reduced per-item `SendSearchQuery` pacing delay (`0.15s` → `0.04s`) for faster AH scanning up to Blizzard's server throttle.

## v1.5.0 (2026)
- **NEW — `DE Queue` Smart `Loot Gear`, Sorting & `Vendor > DE` Protection:**
  - Added **`Loot Gear`** in `DE Queue` to loot Uncommon disenchantable gear from your Mailbox while always keeping **3+ bag slots free** for disenchanting materials.
  - Added **`Sort: ilvl / Val / Bag`** toggle in `DE Queue` (`SalvageCalcDB.deSortMode`) so you can prioritize highest-value items first.
  - Added a **`V>DE`** checkbox in `DE Queue` (enabled by default, saved in `SalvageCalcDB.deSkipVendorBetter`) to automatically skip Uncommon gear whose vendor sell price exceeds its expected disenchant value.
  - **2-Minute `Arcane Salvager` Warning:** Plays a gentle alert sound and prints a chat reminder when your `Arcane Salvager` buff drops under **2:00** remaining.
- **NEW — `Buy Queue` Smart `Loop` Scan & `Inc. Rare` Option:**
  - Added a **`Loop`** checkbox in `Buy Queue` that automatically restarts `Scan AH` 5s after a scan finishes **only when the queue is empty** — pausing automatically while deals remain so nothing disappears while buying.
  - Added an optional **`Inc. Rare`** checkbox (off by default, saved in `SalvageCalcDB.buyIncludeRare`) to scan and evaluate profitable Rare (`quality == 3`) gear using Shard/Essence disenchant tables (while keeping `DE Queue` strictly limited to Uncommon gear).
- **NEW — Dashboard `In Bags`, `Listed AH`, `Sell Mats`, `Split`/`Combine` & `Export`:**
  - `Top Looted Mats (DE)` header displays live net value and count of carried enchanting materials (including Reagent Bag 5) plus a **`Sell Mats`** button to post 1 stack per click at exact **Match price (`0` undercut)**.
  - Tracks active enchanting material auctions via `OWNED_AUCTIONS_UPDATED` (`Listed AH: Xg` in `SPENT -> LOOT`).
  - Added a contextual **`Split` / `Combine`** button on the `Essence Arbitrage` bar to convert profitable essences in your bags with 1 click.
  - Added an **`Export`** button in the Dashboard header opening a copyable summary & CSV modal (`Ctrl+C`), plus a subtle 3-point Moving Average (**SMA**) gold trend line on `Cumul. Gold` and `Daily` charts.
- **NEW — `Appearance` Upgrades (`/sc options`):**
  - Added **`Border: Classic / Flat 1px`** toggle (minimalist 1px ElvUI-style borders), **`Accent Color`** picker (for Dashboard charts), 1-click **`Class Color`** button, and **`Reset Pos & Size`** button to reset all 5 windows.

## v1.4.2 (2026)
- **Dashboard Valuation Mode (`Price: Live` / `Price: Locked`) & QoL:**
  - Added a **`Price: Live` / `Price: Locked`** toggle in the Dashboard header (defaulting to **`Live`**) so `NET PROFIT`, `SPENT -> LOOT`, and `Profit by Bracket` reflect current live Auctionator market prices (matching `Top Looted Mats`), with one-click switching to locked DE-time prices.
  - Persisted Dashboard filter selections (`dashRange`, `dashChartMode`, `dashPriceMode`) in `SalvageCalcDB`, made the **Essence Arbitrage** bar clickable to search Auctionator for the best arbitrage essence, and fixed Dashboard compact-resize overlaps.

## v1.4.1 (2026)
- **Disenchant Loot Double-Count Fix (`deTrack`):**
  - Fixed a back-to-back disenchanting race condition where starting a second Disenchant cast before the previous cast's loot finished landing in bags caused `StagePreCast` to snapshot stale bag counts, resulting in ~10–15% overcounting via `bagDiff` on the next cast.
  - Added `deTrack.minExpectedBagCount` tracking across rapid casts so already-recorded `CHAT_MSG_LOOT` / `LOOT_SLOT_CLEARED` yields are never double-counted by a subsequent cast's bag diff.
- **Auto-Scan Materials on AH Button Click:**
  - Clicking the **`SalvageCalc`** button in the Auction House window now automatically runs **`Scan Mats`** as it opens the calculator (clicking again closes it; Shift-click forces a fresh scan).

## v1.4.0 (2026)
- **NEW — Analytics Dashboard (`SalvageCalc_Dashboard.lua` / `/sc dash`):**
  - Added a dedicated **`Dashboard`** window accessible from the main calculator, `DE Queue`, `/sc dash` (`/sc stats`), or Keybindings (`Toggle Dashboard`).
  - **4 Live KPI Cards:** **Net Profit & ROI %**, **Spent → Loot** (cashflow), **RNG Luck (EV vs Real)**, and **Volume & Avg Profit/Item**.
  - **Interactive Gold & EV Chart:** Switch between **`Session` / `7d` / `14d` / `30d` / `All`** and **`Cumul. Gold` / `Daily` / `EV vs Real` / `Best Hours`** (`00:00–23:59` time-of-day performance) with hover tooltips showing daily/hourly breakdown.
  - **Bracket & Material Breakdown + Empirical Odds:** **Profit by Bracket (`ilvl`)** and **Top Looted Mats (DE)** tables, hoverable bracket tooltips showing **observed average drop rates per DE** vs expected EV, plus a live **Essence Arbitrage** bar (`1 Greater <-> 3 Lesser`).
  - **Mailbox Realized Sales & Live `Salvager` Timer:** Automatically logs enchanting material AH sale payouts from `MAIL_INBOX_UPDATE` (`Sold (Mail)` in Dashboard) and displays a live **`Salvager MM:SS`** / **`Salvager: OFF`** buff countdown badge in the headers of `Dashboard`, `DE Queue`, and `Buy Queue`.
  - **NEW — Appearance & Theme Options (`SalvageCalc_Options.lua` / `/sc options`):**
    - Added 5 built-in theme presets (**Arcane Blue**, **Dark / ElvUI**, **Fel Emerald**, **Blood Crimson**, **Royal Gold**), custom **Background** & **Border** color pickers, and global **Text Size** (`85%–135%`), **UI Scale**, and **Opacity** controls across all SalvageCalc windows (also accessible from **Options → AddOns → SalvageCalc** and the **`Appearance`** button on Dashboard).
  - **NEW — Resizable Windows & Proportional Layout (`SalvageCalcDB.windowSizes`):**
    - All five windows (`Main` + `Material Prices`, `Dashboard`, `Buy Queue`, `DE Queue`, and `Appearance`) now feature a `16x16` bottom-right resize grip with saved dimensions, live `ScrollFrame` updates, clean `...` text truncation (`SetWordWrap(false)`), and proportional column layouts across `Main`, `Material Prices`, and `Buy Queue`.
    - Unified all five windows on `"HIGH"` `FrameStrata` with `SetToplevel(true)` and `0.96` backdrop opacity so clicking any window raises it cleanly without underlying text bleed-through.
  - Added persistent `SalvageCalcDB.dailyStats`, `SalvageCalcDB.hourlyStats`, `SalvageCalcDB.salesStats`, and expected-value (`evNet`) + `lastDEBracket` tracking per disenchant & bracket (locking DE loot value at disenchant time instead of retroactively repricing history).

## v1.3.3 (2026)
- **DE Queue Layout & Spam-Error Fix:**
  - Moved the **`Scroll DE`** checkbox and **`Bind Key`** button onto their own dedicated row above **Disenchant Next** / **Blacklist Top Item** so they no longer overlap with the `All` / `None` or `Blacklist Top Item` buttons.
  - Temporarily unregisters `UI_ERROR_MESSAGE` on `UIErrorsFrame` during `PreClick` → `PostClick` of **Disenchant Next** so spamming the button, keybind, or scroll wheel suppresses both red error text and character error speech.
  - Disables mouse-wheel capture on the `DE Queue` item list while **`Scroll DE`** is active so scrolling anywhere over the window triggers **Disenchant Next** instead of scrolling the list.
  - Fixed `Bind Key` (`OnKeyDown`) implicitly capturing keyboard input (WASD) while the `DE Queue` window was open.
  - **`Buy Queue` Scan-Yield on Purchase:** Clicking **`Buy Next`** (or scroll-buying) while a scan is in progress now pauses background `SendSearchQuery` requests for `1.2s` so `PlaceBid` gets full AH throttle priority instead of being dropped.

## v1.3.2 (2026)
- **NEW — Native WoW Key Bindings (`Bindings.xml`):**
  - Added `Bindings.xml` so players can bind **`Disenchant Next (DE Queue)`** (`CLICK SalvageCalcDEActionBtn:LeftButton`), **`Toggle DE Queue`**, **`Toggle SalvageCalc`**, and **`Toggle Buy Queue`** directly under **Options → Keybindings → AddOns → SalvageCalc** (in addition to `/click SalvageCalcDEActionBtn`).
  - Pre-initializes `SalvageCalcDEActionBtn` on `PLAYER_LOGIN` (when not in combat) so keybinds work immediately without opening the DE Queue window first.
  - Added `PostClick` error-frame clearing (`UIErrorsFrame:Clear()`) on `SalvageCalcDEActionBtn` so spamming **Disenchant Next** (or its keybind) no longer floods the screen with red *"Another action is in progress"* / *"Item is not ready yet"* messages.
  - Added a **`Scroll DE`** checkbox in **`DE Queue`** that binds **Mouse Wheel Up / Down** to **Disenchant Next** while the window is open (and automatically clears the override binding when closing the window or entering combat).
  - Added an in-window **`Bind Key`** button next to **Disenchant Next** in **`DE Queue`** so players can assign or clear (`ESC`) their Disenchant keybind directly from the menu without opening WoW's Keybindings UI.

## v1.3.1 (2026)
- **NEW — Arcane Salvager Buff Guard (`Req. Salvager` in `DE Queue`):**
  - Added a **`Req. Salvager`** checkbox next to `Skip Soulbound` in the **`DE Queue`** window (enabled by default, saved in `SalvageCalcDB.deRequireSalvagerBuff`).
  - **Hard Disenchant Lock:** When enabled and your Arcane Salvager buff is missing, **`Disenchant Next`** is automatically locked (**`Salvager Buff Missing!`** with its macro cleared) and a red warning banner is shown so you cannot accidentally disenchant items without the bonus.
  - **Real-Time Layering / Expiry Alert (`UNIT_AURA`):** Monitors your active buffs in real time — if the buff drops mid-session (e.g. from getting layered away from your campfire or the 15-minute timer expiring), SalvageCalc plays a warning sound, prints a chat alert, and immediately locks **`Disenchant Next`**. Uncheck **`Req. Salvager`** anytime to disenchant without the buff.

## v1.3.0 (2026)
- **NEW — Buy History & Actual Profit Tracking (`Buy Queue` → `DE Queue`):**
  - Purchases confirmed through **`Buy Queue`** are now recorded per `itemID` in a persistent FIFO queue (`SalvageCalcDB.buyHistory.pending`) and automatically matched when the item is disenchanted.
  - **`Session` & `Lifetime` Cost/Profit Summary:** The `DE Queue` **`Session`** and **`Lifetime`** tabs now display total **`Cost (Buy Queue)`** alongside actual **`Profit`** (`Net -5% AH` minus purchase cost), with `Reset Session` and Shift-click `Reset (Shift)` clearing session/lifetime spend cleanly.
  - **Per-Item Profit Tooltips:** Hovering over any disenchanted item in the `Session` / `Lifetime` log now shows **`Bought for`** and **`Actual Profit`** for items purchased via `Buy Queue`.
- **Eliminated `Buy Queue` Scan Freeze & Non-Blocking AH Filtering:**
  - Moved the tooltip-based `IsItemNonDisenchantable` check in `EvaluateDeal()` to run only *after* an item passes the buyout and target profit thresholds, avoiding hundreds of unnecessary tooltip builds on overpriced AH listings.
  - Modern `C_AuctionHouse` browse results (`ProcessModernBrowseResults`) are now filtered in non-blocking chunks of `200` items per frame (`Filtering X AH items...`), preventing multi-second client freezes on large scans.
- **Fixed Uncommon Weapons (`ilvl 26–30`) Disenchant Valuation:**
  - Added a weapon-specific essence override (`weaponEssID = 10939`) for bracket `26–30` so Uncommon Weapons (such as *Dire Wand* and *Polished Zweihander*) calculate and display **Greater Magic Essence** instead of Greater Astral Essence across `Buy Queue`, Auctionator `Search` / `Search All`, `DE Queue`, and item tooltips, while keeping Uncommon Armor on **Greater Astral Essence** (`11082`).

## v1.2.13 (2026)
- **Stronger Non-Disenchantable Protection (Enchanting-Crafted Wands):**
  - Wands (`classID 2` / `subclassID 19`) with a near-zero vendor price (`<= 10c`) are now treated as non-disenchantable alongside the known wand name list, and items on your DE Queue blacklist are also skipped by `Buy Queue` and Auctionator `Search` / `Search All` results.
- **Material Price Overrides for Magic / Astral Essences:**
  - The collapsible **`Material Prices`** drawer now includes `Strange Dust`, `Lesser` / `Greater Magic Essence`, `Lesser Astral Essence`, and `Small Glimmering Shard` (previously hidden), so inflated or manipulated AH prices on low-level essences can be overridden manually instead of inflating Max Buyout / profit.

## v1.2.12 (2026)
- **Filtered Bid-Only Auctions (No Buyout) from Auctionator Search Results:**
  - Updated `auctFilter` for SalvageCalc-triggered **`Search`** / **`Search All`** queries to reject entries with `buyoutAmount <= 0` and automatically scrub bid-only items (such as auctions with only a `Current Bid` and no `Buy Price`) on `ITEM_SEARCH_RESULTS_UPDATED` whenever no buyout exists within `Max Buyout`. *(Note: `Buy Queue` already strictly requires `buyoutAmount > 0`.)*

## v1.2.11 (2026)
- **Docked Tooltip Card Polish & Zero-Flicker Refreshes:**
  - Kept comparison tooltips (`ShoppingTooltip1` / `ShoppingTooltip2`) clean without injecting redundant inline SalvageCalc lines when **Docked Box** mode (`Box`) is enabled.
  - Removed all `SetMinimumWidth` / `:Show()` resizing on `GameTooltip` / `ItemRefTooltip` and deferred cleared hides by one frame (`ScheduleHideTooltipBox`), eliminating all AH/bag `0.2s` tooltip jumping and flicker.
  - Matched `SalvageCalcTooltipBox` width strictly to `ownerWidth` (with single-line `SetWordWrap(false)` constraints) so the docked card aligns flush and never overlaps adjacent `Equipped` comparison tooltips.

## v1.2.10 (2026)
- **Fixed Remaining `TooltipDataHandler.lua:280` Error on `ItemRefTooltip`:**
  - Removed synchronous `:Show()` calls from `ResetOwnerTooltipMinWidth()` (`OnTooltipCleared`) and `OnSizeChanged` hooks so `ItemRefTooltip:RefreshData()` / `RebuildFromTooltipInfo()` is never interrupted mid-`ProcessInfo()`.
- **Fixed Header Layout & True 100% Solid Window Opacity:**
  - Tightened main window header button widths/spacing so `SalvageCalc v1.2.10` always has clean clearance next to the opacity and scale controls.
  - Switched `ApplyBackdrop()` from Blizzard's semi-transparent `UI-DialogBox-Background` to `WHITE8x8` so `100%` opacity renders a completely solid, high-contrast background with zero bleed-through.

## v1.2.9 (2026)
- **Fixed Tooltip Recursion (`C stack overflow` & `TooltipDataHandler.lua:280`):**
  - Excluded `SalvageCalcScanTooltip` from `TooltipDataProcessor.AddTooltipPostCall` / `OnTooltipSetItem` and added re-entrancy guards (`nonDETooltipState.scanning` and `nonDETooltipState.inHook`), preventing infinite recursion when scanning items not cached by `C_TooltipInfo`.
  - Deferred `ownerTooltip:Show()` out of synchronous `TooltipDataProcessor` post-calls (performed on the next frame via `C_Timer.After(0)`) so Blizzard's `TooltipDataHandler` is never re-entered while building profession crafting tooltips or dungeon loot roll tooltips.
- **NEW — Independent `Tooltips` Toggle (`Tooltips` checkbox / `/sc tooltips`):**
  - Added a **`Tooltips`** checkbox in the main Controls bar (alongside `/sc tooltips [on|off]`) to enable or disable SalvageCalc's item tooltip integration independently while keeping the calculator, `Buy Queue`, and `DE Queue` active.
- **NEW — Window Background Opacity (`30%–100%` / `/sc opacity <30-100>`):**
  - Added **`- | 95% | +`** opacity controls in the main window header (and `/sc opacity <30-100|reset>`) adjusting background transparency across the main window, `DE Queue`, `Buy Queue`, and docked tooltip card in real time (set to `100%` for a solid, high-contrast background).

## v1.2.8 (2026)
- **Fixed `Buy Queue` Counting Failed / Already-Sold Auctions:**
  - `Buy Queue` now waits for server purchase confirmation (`PLAYER_MONEY` decrease, `AUCTION_HOUSE_PURCHASE_COMPLETED`, or `CHAT_MSG_SYSTEM`) before incrementing `Bought`, `Spent`, `Est. Profit`, or the session cap — and automatically cancels without counting if `UI_ERROR_MESSAGE`, `AUCTION_HOUSE_AUCTION_REMOVED`, or a 3s timeout indicates the item no longer exists.

## v1.2.7 (2026)
- **NEW — Rare (Blue) & Epic (Purple) Equipment Disenchant Tooltips:**
  - Expanded both the **Docked Tooltip Valuation Card** (`SalvageCalcTooltipBox`) and **Inline Tooltip** mode (`/sc tooltip`) to support all disenchantable **Rare (`quality 3`)** and **Epic (`quality 4`)** equipment (including Soulbound gear, Trinkets, Rings, Necklaces, Off-hands, Cloaks, Shields, Armor, and Weapons across all item levels, while skipping `"Cannot be disenchanted"` items and keeping `DE Queue` safely restricted to Uncommon items).
  - Displays expected Shard / `Nexus Crystal` drops and yields (`100% 1x` Shard on `ilvl 1–55` Rares, `99.5% Large Brilliant Shard` + `0.5% Nexus Crystal` on `ilvl 56+` Rares, `100% 2–4x` Shards on `ilvl 1–55` Epics, and `100% 1x Nexus Crystal` on `ilvl 56+` Epics) alongside **Market Value (AH)**, **Disenchant (net -5%)**, and **Max Buyout**.
  - Added **`Nexus Crystal` (`20725`)** to **`Scan Mats`** (`24` materials total) and to the collapsible **`Material Prices (19)`** override drawer.
- **NEW — `Include Weapons` Toggle in Main `SalvageCalc` Window (`/sc weapons`):**
  - Added a two-way synced **`Include Weapons`** checkbox directly in the main `SalvageCalc` Controls bar (shared with `Buy Queue`).
  - **`Search` & `Search All` Weapon Support + Live Auctionator Result Filtering:** When `Include Weapons` is checked, clicking per-row **`Search`** or **`Search All`** now queries **both Uncommon Armor and Uncommon Weapons** in Auctionator using each category's exact disenchant `Max Buyout` (`75% Dust / 20% Ess / 5% Shard` for Armor and `20% Dust / 75% Ess / 5% Shard` for Weapons), and post-filters SalvageCalc-triggered Auctionator Shopping results by true item level and disenchantability (hiding false-bracket `ReqLvl 0` items like *Unerring Purpose* and non-disenchantable wands like *Dreambough Wand* while leaving normal Auctionator searches untouched).
  - **Bracket Hover & Session Counter Sync:** Bracket row hover tooltips now display both **Armor** and **Weapon** `Break-Even` and `Max Buyout` values side-by-side, and the bag + mailbox session counter automatically includes Uncommon Weapons (`Uncommon Gear: X bags + Y mail`) when `Include Weapons` is enabled.
  - **Automatic `"Cannot be disenchanted"` Protection (`Buy Queue`, `DE Queue`, Tooltips & Session Counter):** Automatically detects and filters out non-disenchantable items (including custom WoW Forever Enchanting-crafted wands like *Dreambough Wand*, *Brilliant Wand*, and *Greater Eternal Wand*) via cached `C_TooltipInfo` / hidden scan-tooltip inspection, `0c`/`1c` anti-shuffle vendor price checks, known wand lists, and automatic `UI_ERROR_MESSAGE` self-learning.
- **Fixed Disenchant History (`Session` & `Lifetime`) Missing Materials & Stuck on `"Pending..."`:**
  - **Added Reagent Bag & `GetItemCount` Support:** `SnapshotEnchantingMatCounts()` previously scanned only `0..NUM_BAG_SLOTS` (`0..4`), missing materials routed into WoW Forever's dedicated **Reagent Bag** (`Bag 5` / `Enum.BagIndex.ReagentBag` / `NUM_TOTAL_EQUIPPED_BAG_SLOTS`), which left `mats` empty and `netValue = 0` (`"Pending..."`). Inventory snapshots now scan all carried bag indices including the Reagent Bag and cross-check with `C_Item.GetItemCount`.
  - **Multi-Source Loot Event Reconciliation (`CHAT_MSG_LOOT` + `LOOT_READY`/`LOOT_SLOT_CLEARED` + `BAG_UPDATE`):** Added locale-aware self-loot chat parsing and loot-slot tracking reconciled incrementally against bag deltas (`math.max` without double-counting), reliably capturing both base disenchant yields and delayed/separate **Arcane Salvager** (`Boosted Disenchanting`) bonus procs as well as rapid back-to-back `DE Queue` casts.
  - **Live Log Valuation:** Added live price recalculation for history log rows when AH prices are scanned later, and clean `"No mats recorded"` display once a cast is no longer pending.
- **Fixed Docked Tooltip Card Width Alignment (`ItemRefTooltip` & `GameTooltip`):**
  - `PositionTooltipBox()` now applies `SetMinimumWidth()` followed by `:Show()` with automatic two-step padding calibration (accounting for `ItemRefTooltip` close-button padding and third-party tooltip skins like ElvUI) plus `ClearLines` cleanup so both boxes always align flush on both left and right edges.

## v1.2.5 (2026)
- **Fixed Auctionator `Search` & `Search All` Returning 0 Results on WoW Forever (`16001`):**
  - Removed the conflicting `minItemLevel`/`maxItemLevel` filter from Auctionator search options (Blizzard's `C_AuctionHouse` reports Required Level in `itemKey.itemLevel` on WoW Forever, which caused Auctionator's `ItemLevelMixin` to reject matching Uncommon Armor items). Filtering by Required Level (`minLevel`/`maxLevel`), Uncommon quality, Armor category, and live `Max Buyout` now returns all profitable deals cleanly.
  - Fixed the fallback advanced search string format to match Auctionator's field order and gold price units.
- **Improved Buy Queue Item Level Accuracy:**
  - `Buy Queue` now always prefers the true item level from `GetDetailedItemLevelInfo` / `GetItemInfo` over `itemKey.itemLevel` when evaluating AH deals so items are never placed into the wrong disenchant bracket.

## v1.2.4 (2026)
- **Fixed Minimap Button Visibility Inside Collectors (OneForAll + EllesmereUI):**
  - Deferred initial `LibDBIcon` registration by `0.25s` after `PLAYER_LOGIN` (matching standard addons like `LayerSwap`) and skipped redundant `Show()` calls during registration so minimap skins running at login cannot trap SalvageCalc's button at `alpha 0` before minimap collectors (`OneForAll`, `MBB`, `HidingBar`) pick it up.
  - Added an automatic visibility guard (`OnShow` / `/sc minimap`) that restores full alpha (`1.0`) whenever the button is shown inside a visible third-party collector bar.

## v1.2.3 (2026)
- **Fixed Minimap Button Compatibility (OneForAll, MBB, HidingBar, etc.):**
  - Switched SalvageCalc's minimap button to register natively via **`LibDataBroker-1.1` + `LibDBIcon-1.0`** whenever already loaded (such as alongside Auctionator, TSM, or OneForAll) so minimap button collectors group and display SalvageCalc cleanly alongside all other addon buttons.
  - Removed `CreateMaskTexture()` from the zero-dependency standalone fallback button (which could interrupt minimap button collector loops) and ensured the button never overrides positioning when reparented by a minimap manager.

## v1.2.2 (2026)
- **NEW — Draggable Minimap Button (`Minimap` checkbox / `/sc minimap`):**
  - Added a clean circular **Minimap Button** featuring the SalvageCalc icon and a live green bag-count badge showing how many items are ready to disenchant (**Left-click:** toggle **DE Queue**, **Right-click:** toggle **SalvageCalc**, **Shift-click:** toggle **Buy Queue**, **Drag:** move freely around both round and square minimaps; resets with `/sc resetpos`).
  - Hovering the minimap button shows your live DE Queue bag item count + net value, session armor progress, and click shortcuts.
  - Added **`Minimap`** and **`Tooltip Box`** toggle checkboxes directly inside SalvageCalc's Controls bar for quick one-click toggling.
- **Visual & AddOn List Polish:**
  - Added the **SalvageCalc** logo (`icon.tga`) and unified cyan/gold **`SalvageCalc`** title styling across all window headers (Main Window, DE Queue, Buy Queue, and Docked Tooltip Card).
  - Styled the in-game AddOn List title in cyan/gold (`|cff55ccffSalvage|r|cffffd100Calc|r`) and placed SalvageCalc under the **`Auctions`** category (`## Category: Auctions` / `## Category-enUS: Auctions`).
  - Fixed list row backdrops in **DE Queue** (Queue, Materials & Log tabs) and **Buy Queue** to stretch cleanly edge-to-edge all the way to the scrollbar.

## v1.2.1 (2026)
- **NEW — Docked Separate Tooltip Card (`SalvageCalcTooltipBox`):**
  - SalvageCalc's disenchant breakdown now renders in its own clean, dark card docked directly underneath `GameTooltip` / `ItemRefTooltip` instead of crowding the middle of other addons' tooltip lines.
  - Automatically matches your active `GameTooltip` font family, text size, scale, and exact left/right width (gently widening narrow AH tooltips via `SetMinimumWidth` so compare tooltips never overlap), flips above the tooltip near the bottom edge of the screen, and can be switched back to inline mode anytime via `/sc tooltip`.
- **Buy Queue — Real-Time Filtering & Watch Mode Polish:**
  - **Instant Real-Time Filters:** Toggling any bracket button (`26–30` through `61–65`), **`Skip High Risk (56–65)`**, **`Include Weapons`**, **`Profit (s)`**, or **`Arcane Salvager (+0.5)`** after a scan now immediately filters and restores deals from the last scan without needing to re-scan.
  - **Fixed Mouse-Wheel Capture & Visual Feedback:** Starting **`Start / Watch`** now locks Buy Queue list scrolling, clears EditBox focus, auto-scrolls to Row 1, highlights the frame border in green + Row 1 (`>`), and shows instant `[WATCH] Bought: <Item> for <Price> (+<Profit>)` feedback on every purchase — restoring normal scrolling immediately on **`STOP`**.
  - **Scan Reliability & Clarity:** Added scan watchdogs + throttle-drop auto-retry so scans never stall on `"Checking 1 / 1"` / `"Stop Scan"`, and renamed **`Reserve (g)`** to **`Keep (g)`** with an explanatory tooltip and clearer stop message showing your current gold.

## v1.2 (2026)
- **NEW — Auto-Buy Queue / Sniper (`Buy Queue` button or `/sc buy` / `/sc sniper`):**
  - **Dual-API AH Scanner (WoW 16001):** Natively supports modern `C_AuctionHouse` (`SendBrowseQuery` / `SendSearchQuery` / `PlaceBid`, up to 80 browse batches) with full fallback to legacy Classic AH (`QueryAuctionItems` / `GetAuctionItemInfo` / `PlaceAuctionBid`), safely throttled, protected against AH close mid-scan, and with clear post-scan feedback (including scanned AH item count when 0 deals meet your target profit).
  - **Hardware-Event-Safe One-Click Buying (`Buy Next`):** Re-verifies exact auction price, current `Max Buyout`, gold reserve, and session cap before buying; automatically skips sold/changed auctions and updates live session stats (`Bought | Spent | Est. Profit`).
  - **Mouse-Wheel Buying (`Start / Watch` ↔ `STOP`):** Uses `SetOverrideBindingClick` on `MOUSEWHEELUP` / `MOUSEWHEELDOWN` so spinning the wheel anywhere buys the next queued deal, with subtle audio cues (`PlaySound`) and guaranteed `ClearOverrideBindings` cleanup on **STOP**, `AUCTION_HOUSE_CLOSED`, `OnHide`, `PLAYER_REGEN_DISABLED` (combat), or when hitting session cap / gold reserve.
  - **Safety Controls & Filters (saved in `SalvageCalcDB`):** **Stop at Session Cap** (default `200`, synced with bags + mail), **Skip High Risk (`ilvl 56–65`)**, per-bracket filter buttons (`26–30` to `61–65`), **Include Weapons**, **Keep (g)** minimum gold reserve, two-way synced **Profit (s) `-1s`/`+1s`** and **Arcane Salvager (`+0.5`)** toggle, **Sort: Profit / Price**, and per-row **Skip**.
- **DE Queue Checkboxes (`All` / `None`) & Cleaner Rows:** Every bag item in `DE Queue` now has a selection checkbox (all checked by default; click row or checkbox to toggle) so you can uncheck items you want to keep/sell without permanently blacklisting them, alongside **`All`** / **`None`** quick buttons, right-click row blacklisting, and **`Blacklist Top Item`** / **`Clear Blacklist`**.
- **Main Window, Icon & Commands:** Added custom in-game AddOn list icon (`icon.tga` via `## IconTexture`), **`Buy Queue`** button next to `DE Queue`, `/sc buy` command, UI scale sync (`75%–200%`), and `/sc resetpos` support for all three windows.
- Split Buy Queue module into `SalvageCalc_BuyQueue.lua` via shared addon namespace to keep Lua 5.1 local variable headroom clean.

## v1.1 (2026)
- **NEW — One-Click Disenchant Queue (`/sc de` / `DE Queue` button):**
  - Dedicated movable queue window listing all Uncommon Armor & Weapons (`ilvl 1–65`) in your bags sorted by item level with estimated net disenchant value per item and total queue value.
  - Single combat-safe secure **`Disenchant Next (X)`** button — click once per item to Disenchant the top queued item; automatically advances to the next item after each cast (`InCombatLockdown`-safe with deferred `PLAYER_REGEN_ENABLED` refresh).
  - **Built-in Safety:** **`Skip Soulbound items`** toggle (enabled by default) plus per-item **`Skip`** / **`Skip / Ignore Top Item`** persistent blacklist (`Clear Ignore` to reset).
  - **Session & Lifetime DE History Tabs (`Queue` | `Session` | `Lifetime`):** Tracks every item disenchanted (both via DE Queue and manually), the exact Dusts/Essences/Shards received (locale-independent bag-delta tracking), a chronological log of disenchanted items with hover tooltips, and live total value (net -5% AH cut & gross) for both the current session and persisted lifetime stats in `SalvageCalcDB` (`Reset Session` + Shift-click `Reset (Shift)` for Lifetime).
- **Improved AH Button & UI Polish:**
  - Auction House header **`SalvageCalc`** button now matches `CloseButton` strata and renders cleanly above `NineSlice` and all AH/Auctionator tabs.
  - `/sc resetpos` now resets both the main SalvageCalc window and the DE Queue window positions.

## v1.0 (2026)
- Initial release for **World of Warcraft Forever** (`Interface: 16001`).
- **Auction House Quick Button:** Adds a **`SalvageCalc`** toggle button in the AH header next to the close button (Click to toggle, Shift-click to open & scan all materials).
- **Live Auctionator Integration (`Auctionator.API.v1`):** One-click **`Scan Mats`** (`/sc scan`) for all 23 enchanting materials (`ilvl 1–65`), automatic DB update refresh, `Greater / 3` fallback for missing Lesser Essences, and collapsible **`Material Prices (18)`** silver override drawer.
- **8-Bracket Valuation Table (`ilvl 26–65`):** Synced with the verified WoW Forever Arcane Salvager formula (`+0.5` avg Dust/Essence, 5% AH cut), hover breakdowns, variance risk indicators, per-bracket **Search**, and one-click **`Search All`** (`/sc searchall`).
- **Full Disenchant Tooltips (`ilvl 1–65` Armor & Weapons):** Displays Dust/Essence/Shard icons, drop percentages (`75%/20%/5%` Armor, `20%/75%/5%` Weapon, `80%/20%` below `ilvl 16`), yield ranges, live prices, **Disenchant (net)** without Salvager, **Arcane Salvager (net)** with Salvager, and **Max Buyout** (using `TooltipDataProcessor` with `OnTooltipSetItem` fallback).
- **UI & Session Tracking:** Live bag + cached mailbox 200-item session counter, Target Profit `-1s`/`+1s` steppers, Arcane Salvager toggle, saved window position, and persistent UI scaling (`75%–200%`).
