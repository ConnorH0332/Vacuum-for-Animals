# Phase 2 working notes (kept current so work survives context resets)

Prompt: /mnt/user-data/uploads/453d5671-Vacuum_For_Animals_Phase_2_Claude_Master_Prompt.txt (692 lines)
Device copy for Phase 2: C:\Users\renee\Claude Code\VacuumForAnimals_P2_DEV.rbxlx
(Phase 1 original VacuumForAnimals.rbxlx and corrected VacuumForAnimals_DEV.rbxlx are never touched.)
Build: python3 tools/build_rbxlx.py /mnt/project-files/build/p2/VacuumForAnimals_P2_DEV.rbxlx

## Decisions
- Profile schemaVersion 1 -> 2 (GameConfig.Data.SchemaVersion). Envelope format stays 2.
- lastCommit now carries digest/generation/base/release; reused commit id with other content => commit_conflict (definitive, freezes).
- Home "Hide" on objective card clears independent waypoint first (TutorialController.clearIndependentWaypoint).
- Water in marsh = terrain Water (isWalkable rejects it), like the Phase 1 creek.
- Region walls: hedge/rock ridge at Z~221 (meadow|marsh) and Z~410 (marsh|highlands) with one opening each.
  Locked players: client-local collidable barrier in the opening + server return-to-entry enforcement.
- Plot template extends to local Z -40..90 (rear = away from hub). plotFootprintAt uses asymmetric extents.

## Milestone status
- M0: re-audit items 1 (lease, 91c1468), 2 (commit digest), 3 (Home hide) in code; tests V02f-V02i added.
