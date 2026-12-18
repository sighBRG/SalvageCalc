# SalvageCalc

**SalvageCalc** is an all-in-one disenchanting profit calculator, built-in AH **Buy Queue / Sniper** with mouse-wheel buying, Auctionator price scanner & search helper, full **Uncommon, Rare & Epic** disenchant tooltip addon, and one-click **Disenchant Queue** with Session/Lifetime history for **World of Warcraft Forever** (`Interface: 16001`).

Built as a live in-game replacement for the *Arcane Salvager* spreadsheet, **SalvageCalc** pulls real-time enchanting material prices from **Auctionator**, calculates exact net break-even and max-buyout values across all 8 Uncommon Armor brackets (`ilvl 26–65`), scans the Auction House directly for profitable deals you can buy with one click or mouse-wheel spin, shows complete disenchant valuations on **all disenchantable Uncommon, Rare & Epic equipment** (including Soulbound gear, Trinkets, Rings, Necklaces, Off-hands, Armor & Weapons), and gives you a combat-safe **One-Click Disenchant Queue** (`DE Queue`) to process your bags effortlessly.

---

## Features

- **NEW in v1.4 — Analytics Dashboard (`Dashboard` / `/sc dash`):**
  - **KPI Cards & Interactive Charts:** Track **Net Profit & ROI %**, **Spent → Loot**, **Realized AH Mail Sales (`Sold`)**, **RNG Luck (EV vs Real)**, and **Volume** across **`Session` / `7d` / `14d` / `30d` / `All`** (`Cumul. Gold`, `Daily`, `EV vs Real`, and **`Best Hours`** time-of-day modes).
  - **Bracket Empirical Odds, Material Tables & Essence Arbitrage:** See which `ilvl` brackets earn the most, hover brackets for observed drop rates per DE, view top looted materials, and spot live profitable `1 Greater <-> 3 Lesser` essence conversions.
  - **Live `Salvager MM:SS` Buff Timer:** Header countdown badge across `Dashboard`, `DE Queue`, and `Buy Queue`.
  - **Dashboard Quick Actions (`Sell Mats`, `Split`/`Combine`, `Listed AH` & `Export`):** Post carried enchanting mats at exact Match price (`0` undercut), convert profitable essences with 1 click, view active `Listed AH` enchanting mat value, export copyable Discord/CSV summaries, and view a 3-point SMA trend line on charts.
  - **Appearance & Themes (`/sc options`):** Switch between 5 theme presets (**Arcane Blue**, **Dark / ElvUI**, **Fel Emerald**, **Blood Crimson**, **Royal Gold**), toggle **Classic / Flat 1px** borders, pick custom background/border/accent colors (or 1-click **Class Color**), adjust global text size, UI scale, and opacity, or reset all window positions & sizes.
- **NEW in v1.2 — Auto-Buy Queue / Sniper (`Buy Queue` / `/sc buy`):**
  - Built-in AH scanner (supports both modern `C_AuctionHouse` on WoW Forever `16001` and legacy Classic AH `QueryAuctionItems`/`PlaceAuctionBid` with safe throttling) that finds profitable Uncommon Armor (and optional **Include Weapons**) under your live **Max Buyout**.
  - **One-Click `Buy Next (X)` & Mouse-Wheel Buying (`Start / Watch` ↔ `STOP`):** Re-verifies auction price, target profit, gold reserve, and session cap on every purchase. Enable **Start / Watch** to bind `MOUSEWHEELUP` / `MOUSEWHEELDOWN` via `SetOverrideBindingClick` so every scroll notch buys the next deal — automatically clears bindings on **STOP**, `AUCTION_HOUSE_CLOSED`, window hide, cap/reserve reached, or combat (`PLAYER_REGEN_DISABLED`).
  - **Built-in Safety & Live Filters:** **Stop at Session Cap** (default `200`, linked to bags + mail), **Skip High Risk (`ilvl 56–65`)**, individual per-bracket toggles (`26–30` through `61–65`), **Keep (g)** minimum gold reserve, two-way synced **Profit (s) `-1s`/`+1s`** and **Arcane Salvager (`+0.5`)** toggle — all updating the scanned queue in real time without needing to re-scan — plus **Sort: Profit / Price**, per-row **Skip**, live purchase feedback & armed green border during Watch mode, clear post-scan status, audio cues, and live session stats (`Bought | Spent | Est. Profit`).
- **Draggable Minimap Button (`Minimap` checkbox or `/sc minimap`):** Clean circular minimap button with a live DE Queue bag item count badge — **Left-click** to toggle **DE Queue**, **Right-click** to toggle **SalvageCalc**, **Shift-click** to toggle **Buy Queue**, or **Drag** to move around round or square minimaps. Toggleable via the **`Minimap`** checkbox inside SalvageCalc (alongside a **`Tooltip Box`** toggle checkbox).
- **Auction House Quick Button:** Adds a **`SalvageCalc`** toggle button directly in the Auction House header (next to the close button) — **Click** to toggle the window, or **Shift-click** to open and immediately run **`Scan Mats`**.
- **One-Click Material Scan (`Scan Mats` / `/sc scan`):** Scans all **24 enchanting materials** (Dusts, Essences, Shards, and `Nexus Crystal`) via `Auctionator.API.v1` and refreshes every bracket and tooltip automatically when finished.
- **Live Auctionator Pricing + Manual Overrides:** Automatically pulls material prices on login, Auctionator DB updates, and AH open/close — with an automatic `Greater / 3` fallback if a Lesser Essence has no AH listing. Open the collapsible **`Material Prices (19)`** drawer anytime to override outlier or manipulated prices in silver.
- **All 8 Arcane Salvager Brackets (`ilvl 26–65`):** Shows `ilvl`, `Req Lvl`, net **Break-Even** (after 5% AH cut), **Max Buyout**, variance **Risk** indicators, and full per-material breakdowns on row hover.
- **One-Click Bracket `Search` & `Search All` (`/sc searchall`):** Click **Search** on any bracket row, or click **`Search All`** to sweep every profitable bracket (`Max Buyout > 0`) in a single Auctionator search — including **Uncommon Weapons** at their exact `20% Dust / 75% Essence / 5% Shard` `Max Buyout` whenever **`Include Weapons`** is checked.
- **Docked Tooltip Valuation Card (Uncommon, Rare & Epic Equipment):** Hovering any disenchantable **Uncommon (`ilvl 1–65`), Rare, or Epic** equipment item (including Soulbound items, Trinkets, Rings, Necklaces, Off-hands, Armor & Weapons) opens a clean, dedicated **SalvageCalc** card docked directly underneath `GameTooltip` (auto-flipping above the tooltip near the bottom edge of the screen; toggleable back to inline mode anytime via `/sc tooltip`):
  - **Uncommon (`Green`):** Dust, Essence & Shard drop chances (`75%/20%/5%` Armor, `20%/75%/5%` Weapon, `80%/20%` below `ilvl 16`), yield ranges, live unit prices, `Disenchant (net)`, `Arcane Salvager (net)`, and `Max Buyout`.
  - **Rare (`Blue`) & Epic (`Purple`):** Expected Shard / `Nexus Crystal` drops (`1x` Shard on `ilvl 1–55` Rares, `99.5% Large Brilliant` + `0.5% Nexus Crystal` on `ilvl 56+` Rares, `2–4x` Shards on `ilvl 1–55` Epics, `1x Nexus Crystal` on `ilvl 56+` Epics), `Market Value (AH)`, `Disenchant (net -5%)`, and `Max Buyout`.
- **One-Click Disenchant Queue & History (`DE Queue` / `/sc de`):** Dedicated movable 3-tab window (`Queue` | `Session` | `Lifetime`):
  - **`Queue`:** Lists all Uncommon Armor & Weapons in your bags with estimated net values, per-item selection checkboxes (all checked by default; click row or checkbox to toggle, plus **`All`** / **`None`** buttons), **`Skip Soulbound`** protection (on by default), right-click / **`Blacklist Top Item`** permanent blacklisting (**`Clear Blacklist`** to reset), and a single secure **`Disenchant Next (X)`** button (one click per item, auto-advances after each cast, 100% combat-lockdown safe).
  - **`Session` & `Lifetime`:** Automatically tracks every item disenchanted (chronological log with hover tooltips), every Dust/Essence/Shard received with counts and net values, and total session + persistent lifetime value (`Net -5% AH` and `Gross`).
- **200-Item Session Counter:** Live `Uncommon Armor: X bags + Y mail = Z / 200` tracker that updates on bag and mailbox changes and remembers your mailbox count after leaving the mailbox.
- **Fast AH & UI Controls:** `-1s` / `+1s` Target Profit steppers, **Arcane Salvager (`+0.5 Dust/Ess`)** toggle, movable windows with saved positions, and persistent **UI Scale (`75%–200%`)** controls (`-` / `100%` / `+`).
- **Zero Dependencies Required:** Works best with **Auctionator**, but also loads cleanly without it in manual override mode.

---

## Disenchanting Math (Uncommon Armor & Weapons, ilvl 1–65)

- **Uncommon Armor:** **75% Dust**, **20% Essence**, **5% Shard** *(80% Dust / 20% Essence below `ilvl 16`)* — synced with WoW Forever Arcane Salvager community data across 7,000+ disenchants.
- **Uncommon Weapons (Tooltips & DE Queue):** **20% Dust**, **75% Essence**, **5% Shard** *(20% Dust / 80% Essence below `ilvl 16`)*.

| Item Level | Req Level | Dust | Avg Dust (w/ Salvager) | Essence | Avg Ess (w/ Salvager) | Shard (5%) | Main AH Table / Risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 61–65 | 56–60 | Illusion Dust | 3.5 → 4.0 | Greater Eternal | 2.5 → 3.0 | Large Brilliant | Yes — High |
| 56–60 | 51–55 | Illusion Dust | 1.5 → 2.0 | Greater Eternal | 1.5 → 2.0 | Large Brilliant | Yes — High |
| 51–55 | 46–50 | Dream Dust | 3.5 → 4.0 | Lesser Eternal | 1.5 → 2.0 | Small Brilliant | Yes — Medium |
| 46–50 | 41–45 | Dream Dust | 1.5 → 2.0 | Greater Nether | 1.5 → 2.0 | Large Radiant | Yes — Low |
| 41–45 | 36–40 | Vision Dust | 3.5 → 4.0 | Lesser Nether | 1.5 → 2.0 | Small Radiant | Yes — Low |
| 36–40 | 31–35 | Vision Dust | 1.5 → 2.0 | Greater Mystic | 1.5 → 2.0 | Large Glowing | Yes — Low |
| 31–35 | 26–30 | Soul Dust | 3.5 → 4.0 | Lesser Mystic | 1.5 → 2.0 | Small Glowing | Yes — Low |
| 26–30 | 21–25 | Soul Dust | 1.5 → 2.0 | Greater Astral | 1.5 → 2.0 | Large Glimmering | Yes — Low |
| 21–25 | 16–20 | Strange Dust | 5.0 → 5.5 | Lesser Astral | 1.5 → 2.0 | Small Glimmering | Tooltips & DE Queue |
| 16–20 | 11–15 | Strange Dust | 2.5 → 3.0 | Greater Magic | 1.5 → 2.0 | Small Glimmering | Tooltips & DE Queue |
| 1–15 | 1–10 | Strange Dust | 1.5 → 2.0 | Lesser Magic | 1.5 → 2.0 | None (0%) | Tooltips & DE Queue |

**Formula:**
- `Expected Gross = (dustChance * (avgDust + salvagerBonus) * priceDust) + (essChance * (avgEss + salvagerBonus) * priceEss) + (shardChance * priceShard)`
- `Break-Even (net) = Expected Gross * 0.95` *(5% AH cut)*
- `Max Buyout = max(0, Break-Even - targetProfit)`

*(Default Arcane Salvager bonus is `+0.5` average Dust/Essence per roll — a 50% chance for +1 extra Dust or Essence; Shards remain unchanged.)*

---

## Quick Start

1. Open the Auction House and click **`SalvageCalc`** in the top-right header (or **Right-click** the Minimap button / type `/sc`).
2. Click **`Scan Mats`** (or **Shift-click** the AH `SalvageCalc` button) to pull fresh prices for all 24 enchanting materials via Auctionator.
3. Set your **Target Profit (s)** (e.g., `5–15s` depending on your server economy) and keep **Arcane Salvager (+0.5 Dust/Ess)** checked.
4. Click **`Buy Queue`** (`/sc buy`) → **`Scan AH`** to find all profitable deals automatically and buy them with **`Buy Next`** or mouse-wheel **`Start / Watch`** (filtering brackets, weapons, or profit in real time) — or click **`Search`** / **`Search All`** to browse via Auctionator.
5. **Left-click** the Minimap button (or click **`DE Queue`** / `/sc de`) and click **`Disenchant Next`** once per item to process your entire batch effortlessly.

---

## Slash Commands

- `/salvage` or `/sc` *(alias: `/salvager`)* — Toggle the main window
- `/salvage buy` *(alias: `/sc sniper`)* — Toggle the Auto-Buy Queue / Sniper window
- `/salvage de` *(alias: `/sc queue`)* — Toggle the One-Click Disenchant Queue window
- `/salvage show` / `/salvage hide` — Show or hide the main window
- `/salvage scan` — Scan all 24 enchanting materials on the AH via Auctionator
- `/salvage searchall` *(alias: `/salvage scanall`)* — Search all profitable brackets (`Max Buyout > 0`) in one Auctionator sweep
- `/salvage refresh` — Refresh Auctionator prices and bag/mail counts
- `/salvage profit <silver>` — Set target profit in silver (e.g., `/salvage profit 10`)
- `/salvage scale <75-200>` — Set window UI scale (e.g., `/salvage scale 150` or `/salvage scale reset`)
- `/salvage opacity <30-100>` — Set window background opacity (e.g., `/salvage opacity 100` or `/salvage opacity reset`)
- `/salvage toggle` — Toggle Arcane Salvager bonus (`+0.5` / `+0`)
- `/salvage tooltips` — Enable or disable item tooltip integration independently
- `/salvage tooltip` — Toggle between docked separate tooltip box and inline tooltip mode
- `/salvage minimap` — Show or hide the draggable Minimap button
- `/salvage resetpos` — Reset window and minimap button positions
- `/salvage help` — Print command help

---

## Installation

1. Extract the `SalvageCalc` folder into your `Interface\AddOns\` directory.
2. *(Optional, Recommended)* Install **Auctionator** for live prices, `Scan Mats`, and one-click bracket searches.
3. Launch WoW Forever and type `/sc` or `/salvage` (or click **`SalvageCalc`** in the Auction House header).

---

## Notes & Disclaimer

- The main AH calculator table and 200-item session counter focus on **Uncommon Armor (`ilvl 26–65`)**; **`DE Queue`** queues **Uncommon Armor & Weapons (`ilvl 1–65`)** (keeping Rare & Epic gear safe), while item tooltips support **all disenchantable Uncommon, Rare & Epic equipment**.
- Disenchanting is RNG-based and volatile in small sample sizes (especially `ilvl 51–65`); larger batches (100–200+ items) smooth out variance.

## License

MIT License — Copyright (c) 2026 Sumatran. See [LICENSE.txt](LICENSE.txt) for details.
