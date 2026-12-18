# Vacuum for Animals! — Phase 1

This is an original creature-collection and sanctuary game for Roblox. You catch five original species with a suction vacuum, house them in pens on your own plot, feed them, collect what they produce, sell it at the Resource Exchange and buy upgrades at the Workshop. The server is authoritative for everything, and up to 4 players share one server, each with their own plot.

Status in short: the full first loop is **implemented and played in Studio Play Solo**. Multiplayer and real DataStore persistence are **implemented but not yet verified** (see "Verdict").

---

## 1. What is in the repository

| Path | Contents |
|---|---|
| `default.project.json` | Rojo project file. `src/shared` maps to `ReplicatedStorage.Shared`, `src/server` maps to `ServerScriptService.Server`, and `src/client` maps to `StarterPlayer.StarterPlayerScripts.Client`. |
| `src/shared/Config/*` | All tunable values: game, species, food, resources, upgrades, zones, tutorial and UI theme. |
| `src/shared/*` | Protocol (remote names and enums), Types, MathUtil, Stats (level → stat), ProfileSchema (defaults, migration, validation, deep copy), CreatureBuilder and VacuumBuilder (procedural original models). |
| `src/server/Domain/*` | Pure transaction logic for Animals, Care, Economy and Tutorial. It works on a profile copy and has no yields or Instances. |
| `src/server/Services/*` | Twenty services: Data, State, Transaction, Zone, Plot, Interaction, Equipment, Vacuum, Wildlife, Habitat, Inventory, Production, Garden, Economy, Upgrade, Tutorial, Analytics, RemoteRouter, PlayerSession and RateLimiter. |
| `src/server/World/WorldBuilder.luau` | Builds the whole test map idempotently: terrain, hub, Exchange, Workshop, 4 plots with 2 pens each, a collector and 5 garden nodes, plus the 5 capture pockets. |
| `src/server/Tests/AcceptanceTests.luau` | The automated acceptance-test runner (29 checks). |
| `src/server/Main.server.luau` | Bootstrap: config checks, collision groups, remotes, services and the Studio-only debug bridge. |
| `src/client/*` | The client entry plus controllers (Net, State, UI, Input, Vacuum, FX, Audio, Camera, Interaction, Tutorial) and UI modules (Kit, HUD, Confirm, Inventory, Pen, Station panels, Journal/Settings). |
| `tools/build_rbxlx.py` | Builds a `.rbxlx` with every script from the Rojo layout, for use without Rojo. |

The source is about 11,300 lines of Luau in 60 modules. All of it passes `luau-compile`.

## 2. Setup

### Option A: Rojo
```
rojo serve            # then connect from the Rojo Studio plugin
# or
rojo build -o VacuumForAnimals.rbxlx
```

### Option B: without Rojo
```
python3 tools/build_rbxlx.py   # writes VacuumForAnimals.rbxlx with all scripts
```
Open the file in Studio. The world is built at server start by `WorldBuilder`, so no hand-placed parts are required. The rebuild is idempotent and is tested by T40. The place file used during development also has the world pre-built in Edit mode.

### Studio and place settings
- **Players.MaxPlayers = 4.** This is set in Game Settings, and the place server size must be 4. `GameConfig.MaxPlayers` must not exceed the number of authored plots, and the server asserts this at startup.
- **Game Settings → Security → Enable Studio Access to API Services** is needed only if you want real DataStores in Studio. By default Studio uses an in-memory MockStore (`GameConfig.Data.UseMockStoreInStudio = true`), so Studio play never touches live data.
- **Store isolation:** `GameConfig.Data.StoreName = "VacuumAnimals_Dev_v1"`. The production name is only used if `UseProductionStore = true`.
- **Collision group:** `Animals` is registered at startup and does not collide with `Default`, so animals never push players. Nothing needs to be set up by hand.
- **Avatar:** R15 is recommended. Both R6 and R15 work because the vacuum welds to the torso.
- **Streaming:** this is a small map, so StreamingEnabled is not needed.

### World contracts, all created by WorldBuilder
- `workspace.World.Hub` holds the `Exchange` and `Workshop` counters (StationKind attribute = `exchange` / `workshop`).
- `workspace.World.Plots.Plot_01..04` each hold `Pen_pen_1`, `Pen_pen_2`, a `Collector` and 5 garden nodes (`carrot_node`, `grain_node`, `forage_node`, `berries_node`, `clover_node`). Plots carry `PlotId`/`OwnerUserId` attributes.
- `workspace.World.Meadow` holds the pockets `Shrubs`, `Grain`, `Hill`, `Grove` and `Clover` (from ZoneConfig).
- Wild animals carry the attributes `AnimalId`, `SpeciesId` and `Wild`.

### Data format (DataStore key `player_<UserId>`)
```
{ payload = Profile, saveVersion = n, lease = { token, expiresAt } }
Profile = {
  schemaVersion = 1, coins,
  upgrades  = { motor, range, capacity, battery, multiTarget },   -- levels, starting at 1
  animals   = { [animalId] = { id, speciesId, variantId="normal", location="pack"|"pen", penId?,
                               care = { state="NeedsFeed"|"Producing"|"Ready", fedAt?, readyAt?, pending? },
                               capturedAt } },
  pens      = { pen_1 = { occupants = {ids} }, pen_2 = {...} },
  food      = { [foodId] = n },  resources = { [resourceId] = n },
  garden    = { [nodeId] = { nextReadyAt } },
  journal   = { [speciesId] = { discoveredAt, lifetimeCaptured } },
  tutorial  = { step, bonusClaimed, guidanceHidden, milestones, welcomed },
  settings  = { sfxVolume, musicVolume, reducedMotion, showHints },
  stats     = { createdAt, ... }, saveVersion }
```
Loading takes a lease atomically with `UpdateAsync`. A failed read is never treated as a new player. A save is fenced by the lease token, and mutations freeze when the lease is within `LeaseSafetyMargin` seconds of expiring. Migrations run one version at a time (0 → 1). An unknown or corrupt version is refused and never overwritten.

## 3. Controls
| | PC | Gamepad | Touch |
|---|---|---|---|
| Equip vacuum | `1` (Roblox backpack) | Default tool cycling (`DPad`) | Tool slot |
| Suction | Hold LMB | Hold `RT` | Hold the Suction button |
| Interact | `E` (ProximityPrompt) | `X` | Tap the prompt |
| Backpack / Journal | `B` / `J` | `Y` / HUD button | HUD buttons |
| Close panel | X button | `B` | X button |

## 4. Configuration values (all of them match the spec)

| Item | Value |
|---|---|
| Species (envelope, slots, min power, capture s, walk/flee) | cottonbun 2.2×2.8×2.5, 1, 1.00, 1.6 s, 5/9 · pebblechick 2.0×2.3×2.0, 1, 1.00, 2.0 s, 4/8 · woolbleat 3.0×2.8×3.6, 2, 1.60, 3.2 s, 4/7 · amberfox 2.6×3.0×4.6, 2, 2.30, 4.0 s, 6/14 · clovercalf 3.8×3.8×4.5, 3, 3.10, 5.0 s, 4/9 |
| Production (units, seconds, unit price) | cotton_tuft 2/20 s/12 · speckled_egg 2/25 s/18 · wool_bundle 2/35 s/35 · amber_resin 2/40 s/75 · milk_bottle 2/45 s/105 |
| Upgrades (price → stat) | Motor 1.00 · 100→1.65 · 450→2.40 · 1200→3.30. Range 22 · 150→28 · 550→34 · 1400→42. Chamber 12 · 200→18 · 700→24 · 1600→36. Battery 100 · 120→130 · 500→170 · 1300→220. Nozzle 1 · 800→2 (needs motor 3) · 2500→3 (needs motor 4) |
| Battery | Regen delay 1.25 s, 12/s in the field, 30/s when safe, minimum 10 to start |
| Garden | 3 portions, 45 s cooldown. Feed Sack costs 5 coins (sold in 1, 5 or 10) |
| Pens | 2 per plot, 3 occupants each |
| Tutorial bonus | 80 coins, once, inside the qualifying sale transaction |

These values are **not in the spec** and were added because the implementation needed them. All of them live in `GameConfig`:
- Capture cone 22°, grace 0.25 s, aim keep-alive 0.6 s.
- Battery drain 5/s plus 2/s for each extra target.
- Food storage 100 and resource storage 200.
- Wildlife global cap 31, with spawn distance at least 12 studs from players.
- Lease 180 s with a 30 s safety margin, and autosave every 60 s (±10 s).
- Rate limits: aim 15/s, suction 4/s, actions 5/s.

**Tutorial skip policy:** guidance can be hidden, but the valid sequence is still tracked and the bonus is granted once (the spec's preferred option).

## 5. Placeholder assets

All art is original and procedural. No external meshes or images are used.

| Asset | Where | Notes |
|---|---|---|
| 5 creatures | `src/shared/CreatureBuilder.luau` (part recipes) | Primitive parts with welded ears, tails and legs. Client FX bob and wiggle them. Replace with meshes by keeping `Root` and the attributes. |
| Vacuum (4 motor looks) | `src/shared/VacuumBuilder.luau` | Teal starter, plus orange "Turbo", blue fins and an amber coil by motor level. |
| Sounds | `src/client/Controllers/AudioController.luau` | Engine-bundled `rbxasset://sounds/swoosh.wav`, `electronicpingshort.wav`, `clickfast.wav` and `button.wav`. Each entry can be swapped for an asset id or `""` (silent). |
| Particles | `FXController.luau`, `TutorialController.luau` | `rbxasset://textures/particles/sparkles_main.dds` |
| Food and resource icons | `FoodConfig` / `ResourceConfig` `icon` fields | Unicode glyphs |
| Map | `WorldBuilder.luau` | Terrain plus primitive trees, fences, signs and a windmill |

The concept boards (references A–E) were used only as a style guide. They are not screenshots of this game.

## 6. Running the tests

1. Start **Play** in Studio. With the default MockStore this is safe.
2. In the command bar on the **Server** side, run:
   ```lua
   print(game.ServerStorage.VacuumDebugBridge:Invoke("tests"))
   ```
   This runs `AcceptanceTests`: domain tests on mock-clock profiles, plus MockStore load, save and lease tests, router junk-input tests and an idempotent world rebuild.
3. `VacuumDebugBridge` exists **only in Studio** (`RunService:IsStudio()`), and its presets refuse to run unless the MockStore is active.

### T01–T40 results

Legend:
- **PASS (auto)**: the automated runner passed.
- **PASS (play)**: verified in Play Solo with real mouse and keyboard input.
- **PASS (script)**: verified by driving the services on a live server.
- **Not Run**: not tested.

Latest automated run: **29/29 PASS** (T38b added for animals saved without `variantId`).

| Case | Result | How it was checked |
|---|---|---|
| T01 New player | PASS (auto + play) | 0 coins, starting food, 0/12 pack, battery 100, two 0/3 pens, own plot, tutorial active. |
| T02 Small capture | PASS (auto + play) | Held LMB on Cottonbuns. Pull, highlight, "Catching…" HUD and particles all showed. Captured 4, with 1 slot each. |
| T03 Starter strength | PASS (script) | Aimed at a Woolbleat with motor 1. Got a warning, no progress and no record. |
| T04 Aim & wall | PASS (script) | A wall between player and animal blocks capture. A nozzle poking through a wall is also blocked (eye → mouth check). |
| T05 Cancel | PASS (script) | Released midway: the animal stays wild and recovers, nothing is granted and the session ends. |
| T06 Battery | PASS (script) | Auto-stop at 0 after 16.7 s. An immediate restart is refused (BatteryLow). Battery was 18.3 after 3 s of recharge. |
| T07 Weighted cap | PASS (auto) | 11/12 with a 2-slot target is refused. A 1-slot target fits exactly. |
| T08 Shared target | **Not Run** | Needs 2 clients (Test → Clients and Servers). Reservation is per-animal on the server by design. |
| T09 Disconnect/death | PASS (script) | Death mid-capture: the session is cleared, the animal stays wild and there is no record. |
| T10 Place | PASS (auto + play) | Pen panel → Place From Backpack → Place. The same id moves to the pen and the pack frees a slot. |
| T11 Wrong plot | Partial | The server checks ownership on every pen, plot and garden action, and T33 covers guessed ids. A real second player was not tested. |
| T12 Pen cap | PASS (auto) | A fourth deposit is refused and the animal stays in the pack. |
| T13 Take back | PASS (auto) | A NeedsFeed animal comes back to the pack. Producing and Ready animals are refused. |
| T14 Release | PASS (auto) / partial (script) | In a pocket: the record is removed once, the wild count goes up by 1, no coins and the journal is kept. Releasing in the hub (invalid spot) was not checked live. |
| T15 Feed | PASS (auto + play) | One portion is used, and repeating the request is idempotent. Ready at +20 s. |
| T16 Wrong feed | PASS (auto) | No change. |
| T17 Early collect | PASS (auto + script) | Refused early. After 21 s, 2 tufts. |
| T18 Double collect | PASS (auto) | One payout. |
| T19 Partial batch | PASS (auto) | One whole cycle collected, the other kept. |
| T20 Garden | PASS (auto) | 3 portions, 45 s cooldown, and no lost harvest when storage is full. Keeping the cooldown across a **reconnect was not tested live**, though it is saved in the profile. |
| T21 Sale | PASS (auto) | Selling 2 tufts gives +24. |
| T22 Bad sale | PASS (auto) | Negative, huge, unknown and NaN inputs are refused with no mutation. |
| T23 Tutorial | PASS (auto + script) | 24 + 80 = 104, once only. |
| T24 Upgrade | PASS (auto + script) | 104 → 4 coins, power 1.65. Replaying gives LevelMismatch. Woolbleat was then captured in 3.2 s. |
| T25 Max/prereq | PASS (auto) | |
| T26 Multi-target | PASS (script) | With nozzle 2, two targets at once. Animals 0 → 4, battery 100 → 76. |
| T27 Respawn | PASS (script) | Back in 5.8 s with one tool, full battery, the same plot and the same data. |
| T28 Rejoin other server | **Not Run** | Needs a published place with real DataStores. |
| T29 Offline cycle | PASS (auto) | Exactly one cycle. |
| T30 Load failure | PASS (auto) | Injected failure: retry, no default overwrite, frozen. |
| T31 Save failure | PASS (auto) | Dirty flag kept, retried, no false "saved". |
| T32 Session conflict | PASS (auto) | A second lease is refused, and a stale token cannot overwrite. |
| T33 Client integrity | PASS (auto) | Junk, NaN, stale sessions and guessed ids: no state change. |
| T34 GUI | Partial | PC: panels open and close, suction stops on open, and station panels auto-close beyond 16 studs. **Phone emulator and gamepad Not Run.** |
| T35 Economy recovery | PASS (auto) | |
| T36 Four players | **Not Run** | Needs 4 clients. |
| T37 Long play | **Not Run** | No 15+ minute soak or frame-time measurement yet. |
| T38 Migration | PASS (auto) | v0 → v1; corrupt or unknown versions refused. |
| T39 Journal | PASS (auto) | |
| T40 Restart/idempotent | PASS (auto) | Rebuild creates no duplicates. |

### Measured times (Play Solo)
- First capture: 23.8 s and 17.8 s in two real-input runs.
- First sale 45.9 s, first upgrade 57.0 s, first Woolbleat 61.3 s. These came from a **bridge-driven** run (scripted actions, not human pace), so they show the minimum possible time. They are not a player measurement.
- FPS was not measured.

## 7. Verdict

| Question | Designed | Implemented | Verified |
|---|---|---|---|
| Complete first loop without admin commands | ✓ | ✓ | **Yes, in Play Solo.** Capture, place and feed were done with real input. Collect, sell and upgrade were done through the same remotes, partly script-driven. A fully hand-played loop at human pace is still to be timed. |
| Multiplayer concurrency (T08, T11, T36) | ✓ | ✓ | **No.** It still needs Studio *Test → Clients and Servers* with 2 and then 4 players. |
| Real persistence (T28) | ✓ | ✓ | **No.** Only the MockStore was tested, including failure injection. To verify, publish to an isolated test place, enable API access, set `UseMockStoreInStudio = false`, then join, play, leave and rejoin. |

### Known issues and next steps
1. Run T08, T11 and T36 with multiple clients, and T34 with the phone emulator and a gamepad.
2. Run T28 on a published test place, and T37 as a 15-minute soak with frame-time measurement.
3. Time a full human-pace first loop for the balance goal of 3–5 minutes to the first motor upgrade.
4. Replace the placeholder sounds and primitive creature models with final assets.
