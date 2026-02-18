# AGENTS.md — Godot 4.4.1 Multiplayer ARPG

## Project facts
- Engine: Godot 4.4.1
- Language: GDScript
- Networking: host/client (peer-to-peer style)
- Repo is a Godot project root (contains project.godot)

## Coding style rules (must follow)
- Single-space indentation (no tabs).
- Do not use ternary `? :` operators.
- Prefer explicit types where practical.
- Prefer small, reviewable diffs.
- Keep new scripts cohesive: one main responsibility per file.
- Do not introduce editor-only (@tool) code unless requested.

## Godot rules
- Use Godot 4.x APIs (not Godot 3).
- Avoid blocking operations on the main thread.
- When adding nodes via code, use safe null checks and guard clauses.

## Output expectations
- When proposing changes, include:
  1) what files were changed/created
  2) how to test inside Godot (scene + steps)
  3) any risks or follow-ups

## Naming
- Scripts: PascalCase for class_name, snake_case for file names if consistent with repo.
- Signals: snake_case.

## Ability workflow (suggested)
- Define ability in `Resources/Abilities/defs/` and add to `Resources/Abilities/ability_library.tres`.
- Create an item in `Resources/Items/` if the ability should appear in inventory.
- Add item to `Scenes/PlayerCharacter.tscn` inventory `item_defs` and `starter_item_ids` for testing.
- For projectile abilities:
  - Use `AbilityComponent` to route to a projectile fire function.
  - Send gameplay params via `GameManager.request_fire` and map to `Projectile` fields.
  - Keep visuals (orb/ring) in `Projectile` to avoid duplicating scenes.
- For AOE or on-hit effects:
  - Use `Projectile` to apply damage and debuffs via `StatusComponent`.

## Session notes
- Maintain a short `LAST_SESSION.md` summary after each major change set.
