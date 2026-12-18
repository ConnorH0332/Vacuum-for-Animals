# Corrective pass handoff: Vacuum for Animals! Phase 1

Branch `claude/project-thread-65yakg` (PR #1). Commits in this pass:
`8c041ca` (persistence and session safety), `c004e55` (guidance, Home, welcome, release help), `7d4ca88` (UI, telemetry, landmarks).

All work ran on `VacuumForAnimals_DEV.rbxlx`, rebuilt from source. The original `VacuumForAnimals.rbxlx` was not opened or written. Nothing was published. API access stayed off, Studio mocks stayed on, and no production datastore key changed. Test helpers (`VacuumDebugBridge`, presets, `_api`, `_mockStore`, `_tick`, `_finalize`) exist only when `RunService:IsStudio()`.

## Release recommendation

**Do not release yet.** All 66 automated checks pass twice in a row (66/66 on both runs), and 9/9 client ordering checks pass. However, the following have not been tested:

- multi-client behaviour (T08, T11, T36)
- a real cross-server persistence round trip (T28)
- the 15-minute soak (T37)
- a full native-input loop with no shortcuts

Run these in a separately authorized test place before publishing. If they pass, the build is a reasonable candidate.

## Migration and rollback

- **Save envelope format 2.** The new envelope is `{format=2, payload, saveVersion, generation, lease={token,generation,expiresAt}, lastCommit={id,version}}`.
  - A legacy envelope (no `format`) is read as generation 0 at its saved version. It is rewritten as format 2 on the first save by its new owner, and the payload schema is unchanged.
  - A malformed envelope is quarantined, never overwritten (V01i).
- **Profile normalization.** Old profiles that omit settings or milestones are filled on load. Invalid values are reset, and a non-boolean `bonusClaimed` is rejected (V13).
- **Rollback.** Revert the three commits and republish the previous place.
  - Format-2 saves stay readable by the old code only if it ignores unknown envelope keys. **The previous build does not.** It expected `{payload, saveVersion}` and will treat `format`/`lease` as extra fields, then read `payload` normally.
  - Verify this in the isolated test place before any rollback that matters.
  - Profiles written by the new code also carry `tutorial.welcomed` as a boolean, which the old validator already accepted.

## Changed files

- Server:
  - `Util/Clock`
  - `Services/DataService`, `StateService`, `TransactionService`, `PlayerSessionService`, `VacuumService`, `EquipmentService`, `TutorialService`, `RemoteRouterService`, `WildlifeService`, `InventoryService`, `AnalyticsService`
  - `World/WorldBuilder`
  - `Main.server` (Studio-only `animals` preset)
- Server tests: `Tests/PersistenceTests`, `GuidanceTests`, `UiTelemetryTests` (new), `AcceptanceTests`.
- Shared: `Objective` (new), `UpgradeText` (new), `ProfileSchema`, `Protocol` (`AckWelcome`), `Config/TutorialConfig` (milestone whitelist), `Config/GameConfig` (`Camera`).
- Client:
  - Controllers: `StateController`, `VacuumController`, `TutorialController`, `UIController`, `AudioController`, `CameraController`
  - UI: `Kit`, `HUD`, `InventoryPanel`, `StationPanels`, `PenPanel`, `JournalSettingsPanels`, `Confirm`
  - `Main.client`
  - Client test: `Tests/StateOrderingTests`
- New instances:
  - `ReplicatedStorage.WildlifeStatus` (Configuration with per-pocket attributes)
  - plot `ArchRoof` wedges, `PlotNumberSign`, hub `SanctuaryRightSign`, `SanctuaryLeftSign`, `MeadowAheadSign`, meadow `ReturnSign`
  - client `SoundService.VacuumMusic`, `PlayerGui.TargetMarker`, `Camera.GuidanceMarker`

## V items

| ID | Status | Cause | Patch | Evidence |
|---|---|---|---|---|
| V01 | Fixed | Saves were not fenced: an old session could write after a new one acquired the profile. | Lease token + generation, expected base version, commit id with idempotent retry, release fenced. | Baseline repro `docs/qa/V01_baseline.txt`; V01a–i pass. |
| V02 | Fixed | Expiry was judged from the last save start; a slow save outlived the lease. | Committed expiry; `canMutate` freezes at `expiresAt - margin` even while a save is in flight; freeze never thaws. | V02a–c pass. Not exercised on a live session. |
| V03 | Fixed | Critical flag was cleared by any save; leave and shutdown each saved; saving flag could stick on error. | `criticalRevision` vs `savedRevision`; shared idempotent `finalize`; save runs in pcall. | V03a–c pass. |
| V04 | Fixed | Fixed pixel sizes and a single desktop layout. | Compact mode below 720×480 safe area: panels fill the safe area, equal tabs, card rows, auto-height confirm, HUD top row, rails collapse while a panel is open, touch controls hidden under compact panels. Recomputed on safe-area size, input and modal change. | Studio emulator captures: VGA 640×480 HUD, backpack, workshop, release confirm; iPhone 17 Pro landscape backpack and HUD. Rotation not exercised. |
| V05 | Fixed | Tutorial text came from a static step list. | `Objective.compute` derives the step from records (feasible species, real pen with space, hungry resident, recovery chain, coin gap). | G01–G08 pass; live marker "Meadow Entrance 151 studs". |
| V06 | Fixed | Home only printed directions. | Local orange waypoint to the plot entrance; clears on arrival (12 studs) or plot change; survives respawn. | Native click on Home: "Walking home: 16 studs…"; walking to it gave "You're home!". |
| V07 | Fixed | Late regen updates were dropped; a depleted notice after release pinned "Empty". | `batterySeq`; guaranteed final update at max; depleted state clears on next battery update; HUD never floors full below max. | V07a–b pass; live: drained to 73, read 100 / 100 within 3 s and stayed for 15 s. |
| V08 | Fixed | Fixed 70 px rows; unit appended after a label that already named it. | Auto-height cards; unit written once; newly catchable species first. | V08a–c pass; VGA workshop capture. |
| V09 | Fixed | Equip state was read from the new (empty) character; modals survived death. | Server equip intent survives death; client death resets confirm, modal, station, focus; stale station opens dropped. | Live: equipped + backpack open → die → 1 tool equipped, 0 in backpack, modal closed. Unequipped → die → stays unequipped. |
| V10 | Fixed | No ordering on snapshots and deltas. | Session epoch + sequence numbers; foreign-epoch deltas trigger resync. | V10a–g pass (client). |
| V11 | Fixed | `welcomed` was set by hide and settings writes. | Welcome shown once state is ready; idempotent `AckWelcome`. | Live profile `welcomed=true` after join. |
| V12 | Fixed | Music slider wrote a value nothing played. | Music control hidden until a licensed loop exists; separate SFX and music groups; loops hard-stop on release, cancel and death; battery pulse for the low-battery beep. | Code review only; no audio capture. |
| V13 | Fixed | Validation accepted malformed settings and milestones. | Normalize legacy omissions, clamp volumes, whitelist milestones, keep `bonusClaimed`. | V13a–f pass. |
| V14 | Fixed (cap unchanged) | Release gave no pocket name or availability. | `WildlifeStatus`; confirm names the pocket, room, and an alternative (free pen or wait); refusal names the pocket. | VGA capture: "Shrub Patch is full right now (10/10)… place it in Pen 1 (Meadow Pen) instead". Migration-window idea below is **not** implemented. |
| V15 | Fixed | Plots looked alike; signs were unnumbered and two-sided arrows read backwards. | Gable roof, number plaques, "Pen N" signs, one-sided arrow signs at the hub and meadow arch, local owner roof tint, narrow-view shoulder offset. | Edit captures of plot 1 entrance, hub signpost, meadow return sign. |
| V16 | Fixed | Unbounded lists and keys; no funnel; QA mixed with live. | 200-key cap + `_other`; bucket histograms + 32-sample ring; tutorial transitions; denial reasons; live/qa/test scopes. | V16a–d pass. |
| V17 | Fixed | Two different offsets. | `GameConfig.Camera.EquippedOffset` (1.4, 0.4, 0) used by `CameraController`; reset on respawn. | V17a pass; live offset 1.399…, 0.399… while equipped, 0 after unequip. |

**V14 migration window (proposal, for approval only):** let a release into a full pocket queue for up to 60 s and spawn on the next vacancy, keeping the record in the backpack until it spawns. This is not built and would need its own tests.

## T items

Build `7d4ca88` working tree, Studio Play on Windows, 1 client, mock store, unless noted. "Automated" means the server suite on fixtures or the live session.

| ID | Setup / action | Observed | Result |
|---|---|---|---|
| T01 | New mock profile | coins 0, cap 12, battery 100, step VisitMeadow | Pass |
| T02 | Domain capture of Cottonbun | 1 record, 1 slot; visual pull not observed this pass | Partial |
| T03 | Woolbleat with Motor 1 | Not run this pass | Not Run |
| T04 | Behind wall / outside cone | Not run this pass | Not Run |
| T05 | Cancel mid-capture | Not run this pass | Not Run |
| T06 | Hold suction on nothing 5 s, release | 73 → 100 / 100 and stayed; drain to 0 not exercised | Partial |
| T07 | 11/12 then 2-slot and 1-slot | NoCapacity / Ok / NoCapacity | Pass |
| T08 | Two clients, same target | Needs multi-client | Not Run |
| T09 | Leave or death during suction | Death during suction not exercised | Not Run |
| T10 | Place | Same ID in pen; projection not observed | Partial |
| T11 | Player B uses A's IDs | Needs multi-client | Not Run |
| T12 | Fourth animal | PenFull; visuals not observed | Partial |
| T13 | Take back | Ok / CareCycleActive; visual removal not observed | Partial |
| T14 | Release | Record removed, journal kept, no coins; wild spawn not observed. Live release in the hub was correctly refused (WrongLocation) | Partial |
| T15 | Feed twice | Ok / NotNeedsFeed, ready +20 s | Pass |
| T16 | Wrong food | FoodNotAccepted / NoFood, nothing consumed | Pass |
| T17 | Early collect | NotReadyYet then 2 units | Pass |
| T18 | Double collect | NothingReady second time | Pass |
| T19 | 3 free storage, 4 ready | One cycle collected | Pass |
| T20 | Harvest | 3, cooldown 45 s, partial when nearly full; reconnect not exercised | Partial |
| T21 | Sell 2 tufts | +24 | Pass |
| T22 | Bad sale | Refused, no change; rate limit not exercised | Partial |
| T23 | Tutorial bonus | 104, then 128 with no second bonus (also G08) | Pass |
| T24 | Motor 2 from 104 | coins 4, power 1.65, replay not charged; appearance not observed | Partial |
| T25 | Prerequisites | All four refusals | Pass |
| T26 | Multi-target | Not run this pass | Not Run |
| T27 | Respawn | One equipped tool, modal closed, camera reset; inventory equality not re-checked | Partial |
| T28 | Cross-server rejoin | Needs an authorized real-store environment | Not Run |
| T29 | Offline cycle | Exactly one cycle Ready | Pass |
| T30 | Read failure | No profile, nothing written | Pass |
| T31 | Write failure | Dirty kept, retry succeeds, lease loss freezes (V02a–b) | Pass |
| T32 | Lease conflict | lease_held; stale token cannot overwrite (V01a) | Pass |
| T33 | Junk remotes | Revision unchanged | Pass |
| T34 | GUI | Compact layouts on VGA and iPhone 17 Pro emulator; death closes modals; rotation and real touch not exercised | Partial |
| T35 | Zero-coin recovery | harvest → feed → collect → sell | Pass |
| T36 | Four players | Needs multi-client | Not Run |
| T37 | 15-minute soak | Not run; no frame-time numbers recorded | Not Run |
| T38 | Migration | v0 migrates; future and corrupt rejected | Pass |
| T39 | Journal | Lifetime count only on capture | Pass |
| T40 | Rebuild | 3278 → 3278 parts, 4 plots | Pass |

**Totals: 21 Pass, 11 Partial, 8 Not Run, 0 Fail.**

## Still manual, and how input was driven

- **Native input this pass** (Studio input injection into the client): key 1 to equip and unequip, B for the backpack, E at the workshop, left-mouse hold for 5 s of suction, clicks on Home, Details, Release… and Try anyway.
- **Scripted shortcuts:**
  - character teleports (to the workshop, away from the plot)
  - `Humanoid.Health = 0` to force deaths
  - `Humanoid:MoveTo` to walk to the home marker
  - debug presets `coins` and `animals`
  - all server-suite checks run on fixtures
- **Still manual:**
  - a full loop with no teleports or presets
  - real touch and gamepad devices
  - rotation on a phone
  - multi-client tests (T08, T11, T36)
  - the real-store rejoin (T28)
  - the soak with frame-time measurement (T37)
  - an audio listen-through (V12)
- The development copy is left stopped in Edit.
