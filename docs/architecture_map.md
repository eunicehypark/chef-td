# Architecture Map (v34 — Meta Profile & Soul-Dish Layer, v1 Fast-Track)

Last verified against: `res://` filesystem screenshots (12 captures) plus prior script audit of `main.gd` (Godot 4.8 `disconnect()` fix + `set_dish_pouch()` hook + `RunProfile` binding + guarded `_on_start_wave_pressed()` + `SkillBar` re-enable + `INCOMPATIBLE_TERNARY` fixes at lines 465 & 1066 + `UIHud.bind_run_state(run_state)` wiring in `_bootstrap_ui()`), `main.tscn` (scene bindings for `CombatController`, `EventsController`, `SetupController`, `CookingController`, `WaveSpawner`, `ArenaLayout`), `talax.tscn`, `SkillData` (draft), `run_state.gd` (`phase_changed(phase_name, wave_num, is_frozen)` signal + emissions in `start_new_run()`, `set_phase()`, and `latch_defeat()` + Godot doc comments), `combat_controller.gd` (`enter_combat_phase()` wave/phase sync & `SkillBar` re-enable), `wave_spawner.gd`, `setup_controller.gd`, `board.gd` (`INTEGER_DIVISION` fix in `ensure_hero_spawned` + `is_can_hero_occupy_cell()` + Godot doc comments), `board.tscn`, `arena_layout.gd`, `board_drop_zone.gd`, `ui_hud.gd` (`bind_run_state()` + `UNUSED_SIGNAL`/`ONREADY_WITH_CAST`/shadowing fixes + Godot doc comments), `ui_hud.tscn`, `skill_bar.gd`, `events_controller.gd` (`set_dish_pouch()`, `_grant_outcome_recipe_unlocks()`, `_select_event_choices()` param shadowing fix + `IngredientPouch` sacrifice fixes using `entries()` & `consume_item()` + Godot doc comments), `cooking_controller.gd`, `cooking_window.gd`, `drop_controller.gd`, `reward_controller.gd`, `choice_outcome.gd`, `outcome_formatter.gd`, `reward_card.gd`, `run_choice.gd`, `run_choice_catalog.gd`, `run_choice_director.gd`, `run_choice_drop_table.gd`, `tower_drop_table.gd`, `ingredient_drop_table.gd`, `apparatus_drop_table.gd`, `dish_drop_table.gd`, `ingredient_data.gd`, `ingredient_catalog.gd`, `dish_data.gd`, `dish_catalog.gd`, `cooking_apparatus_data.gd`, `apparatus_catalog.gd`, `ingredient_pouch.gd`, `apparatus_pouch.gd`, `dish_pouch.gd`, `crystal.gd`, `projectile.gd`, `unit.gd`, `enemy.gd`, `hero.gd`, `skill_data.gd`, `talax.gd`, `tower_data.gd`, `tower.gd`, `unit_stats.gd`, `stat_modifier.gd`, `dialogue_stage.gd`, `dialogue_choice_row.gd`, `dialogue_formatter.gd`, `dialogue_option.gd`, `dialogue_runner.gd`, `health_bar.gd`, `inventory_bar.gd`, `inventory_slot.gd`, `tower_inventory_window.gd`, `unit_tooltip_controller.gd`, `arena_guide_overlay.gd`.

## Design Direction (v1)
- **Cooking as primary progression:** Dishes replace centralized currency as scarce, permanent unit upgrades fed directly to heroes/towers.
- **Upgrade tiers:** Baseline common dishes grant permanent stat buffs; higher-tier dishes evolve toward multi-projectile/cadence behavior, stacking mechanics, skill upgrades, and unit-teamwork synergies.
- **Autonomous unit skills:** Towers and enemies run tick-based self-triggered skills (resource generation, attacks, triggers) alongside player-driven hero kits.
- **Boss encounters:** High-pressure fights that telegraph requirements so players plan unit teamwork and permanent dish investments around them.
- **Story integration:** Lightweight run framing, event banter/foreshadowing via `DialogueStage`/`DialogueRunner`, dish/ingredient flavor text, and skippable boss callouts.
- **Meta profile progression (post-v1 / late-scope):** Independent runs hydrated from a persistent player profile (`core/run_profile.gd`, `core/hub_upgrade.gd`) owning hero unlocks, permanent recipe unlocks, hero-worn equipment, hero skill unlocks, and soul-dish modifiers (cross-run permanent skill/kit mutations).
- **Co-op readiness (refactor constraint, not v1 netcode):** Shared board and shared pouches/inventories; per-player hero ownership keyed by actor/player ID (with per-player profile hydration); event choices gated on player voting before applying outcomes; command-style mutations and parameterized hero binding rather than implicit single-hero assumptions.
- **Scope boundary:** Ingredient preparation (chopping, marinating, heat control, prep stations), the compendium UI, and meta-profile/equipment persistence are deferred past v1 completion.
- **Deferred refactoring (post-v1):** Structural duplications (pouch/reset ownership, `RunState` vs `Board` inventory, `EventsController` vs `RunChoiceDirector`, shared overlay/skill-bar/freeze wiring) and `Unit` / `Hero` / `Enemy` unification are deferred until after v1 playability is verified.

## Folder Layout (Verified Against `res://`)
- **board/**: `arena_layout.gd`, `board.gd`, `board.tscn`, `board_drop_zone.gd`
- **combat/**:
  - `damage_numbers.gd`, `projectile.gd`
  - `scenes/`: `boss.tscn`, `enemy.tscn`, `hero.tscn`, `unit.tscn`
  - `tables/`: `stat_modifier.gd`, `tower_drop_table.gd`, `unit_stats.gd` *(renamed from `drops/`)*
  - `units/`: `crystal.gd`, `crystal.tscn`, `lane_attack_director.gd`, `skill_vfx_controller.gd`, `unit.gd`
	- `enemies/`: `boss.gd`, `boss_projectile.gd`, `enemy.gd`, `enemy.png`
	- `heroes/`: `hero.gd`, `skill_data.gd`
	  - `talax/`: `talax.gd`, `talax.tscn`, `talax_icon_ph.png`, `talax_stats.tres`, `water_you_doing_projectile.gd`, `skills/` (`lane_blast.tres`, `three_hits.tres`, `active/`: `moisturized.tres`, `water_hammer.tres`, `water_jet.tres`, `water_you_doing.tres`, `passive/`: `bigger_gauntlets.tres`, `i_suck.tres`, `osmosis.tres`, `water_gang.tres`)
	- `towers/`: `base_tower_drop_table.tres`, `tower.gd`, `tower.tscn`, `tower_data.gd`
	  - `pearly/`: `pearly-ph.png`, `pearly.gd`, `pearly.tres`, `pearly.tscn`, `pearly_projectile.gd`, `pearly_projectile.tscn`
- **cooking/**:
  - `cooking_window.gd`, `cooking_window.tscn`
  - `apparatus/`: `apparatus_catalog.gd`, `base_app_catalog.tres`, `base_app_drop_table.tres`, `cooking_apparatus_data.gd`, `pot.tres`
  - `dishes/`: `base_dish_catalog.tres`, `dish_catalog.gd`, `dish_data.gd`, `kelpcha_jelly.png`, `kelpcha_jelly.tres`, `kelp_stew.png`, `kelp_stew.tres`, `tasteless_stew.tres`
  - `ingredients/`: `common/` *(collapsed in screenshot)*, `base_ingredient_catalog.tres`, `base_ingredient_drop_table.tres`, `ingredient_catalog.gd`, `ingredient_data.gd`
  - `pouches/`: `apparatus_pouch.gd`, `dish_pouch.gd`, `ingredient_pouch.gd`
  - `tables/`: `apparatus_drop_table.gd`, `dish_drop_table.gd`, `ingredient_drop_table.gd`
- **core/**: `combat_controller.gd`, `cooking_controller.gd`, `events_controller.gd`, `hub_upgrade.gd`, `main.gd`, `main.tscn`, `run_profile.gd`, `run_state.gd`, `setup_controller.gd`, `wave_spawner.gd` *(verify if `stage_bootstrapper.gd` was removed or relocated)*
- **docs/**: `architecture_map.md`
- **placeholders/**: `ui_layout.png`
- **rewards/**:
  - `outcomes/`: `random_common_ingredient_drop.tres`
  - `run_choices/`: `abandoned_farm.tres`, `base_run_choice_catalog.tres`, `base_run_choice_drop_table.tres`, `hp_rope_climbing.tres`, `recipe_book.tres`, `smoldering_campfire.tres`, `tower_rowdy_crowd.tres`
  - `choice_outcome.gd`, `drop_controller.gd`, `outcome_formatter.gd`, `reward_card.gd`, `reward_card.tscn`, `reward_window.gd`, `reward_window.tscn`, `run_choice.gd`, `run_choice_catalog.gd`, `run_choice_director.gd`, `run_choice_drop_table.gd`
- **shared/dialogue/**: `dialogue_choice_row.gd`, `dialogue_choice_row.tscn`, `dialogue_formatter.gd`, `dialogue_option.gd`, `dialogue_runner.gd`, `dialogue_stage.gd`, `dialogue_stage.tscn`
- **ui/**:
  - `tooltips/`: *(collapsed; previously housed `unit_tooltip_controller.gd`)*
  - `arena_guide_overlay.gd`, `health_bar.gd`, `health_bar.tscn`, `inventory_bar.gd`, `inventory_slot.gd`, `inventory_slot.tscn`, `skill_bar.gd`, `tower_inventory_window.gd`, `tower_inventory_window.tscn`, `ui_hud.gd`, `ui_hud.tscn`

## Hub: MainGame (`core/main.gd` / `core/main.tscn`)
- **Owns:** full-reset orchestration, input/cancel routing, viewport layout triggers, unit-inspect signal binding, lazy `RunProfile` hydration (`_get_run_profile()`).
- **Delegates to:** `StageBootstrapper` *(confirm location)*, `CombatController`, `EventsController`, `SetupController`, `CookingController`, `UnitTooltipController`.
- **Wiring & hooks:** binds `DropController` hooks (`grant_recipe_unlock`, `get_apparatus_def`), passes `dish_pouch` to `EventsController` (`set_dish_pouch()`) during `_bind_events_and_setup()` (re-run on full reset), and calls `UIHud.bind_run_state(run_state)` during `_bootstrap_ui()`.
- **Scene wiring (verified in `main.tscn`):** `CombatController` exports (`wave_spawner`, `defeat_layer`, `retry_button`) are wired in-scene so `enter_combat_phase()` reaches `WaveSpawner.start_wave()` and advances `RunState` to `"Combat"`.
- **Wave-start hardening:** `_on_start_wave_pressed()` guards on `started_wave > 0` before closing overlays/switching HUD to `"In Wave"` and re-enables `SkillBar` on `_on_combat_wave_started()`.
- **Reload cleanup:** replaced `board if board != null else self` ternaries in `_bind_cooking` (line 465) and `_get_world_node` (line 1066) with explicit `if/else` branching to clear `INCOMPATIBLE_TERNARY`.
- **Scene drift / watchouts:**
  - `skill_bar` is not wired directly in `main.tscn` (relies on `StageBootstrapper` / fallback lookup).
  - `RunChoiceDirector` exists in `main.tscn` without a direct reference in `main.gd`.

## Bootstrap & Run State
- **RunProfile (`core/run_profile.gd`) & HubUpgrade (`core/hub_upgrade.gd`):** Cross-run persistence layer referenced via `RunProfile.load_or_create()` in `MainGame`; target scope owns unlocked heroes, permanent recipe unlocks, hero-worn equipment, unlocked hero skills, and soul-dish meta-modifiers, hydrating `RunState` without carrying run-scoped pouches/board state.
- **StageBootstrapper (`RefCounted` — confirm path):** Static HUD/dialogue signal binder (`_connect_once`), skill-button collector, and hero-scene resolver (`RunState` -> `Board.hero_scene` -> `talax.tscn` fallback). *Note: not visible in the latest `core/` screenshot.*
- **RunState (`Resource`, `core/run_state.gd`):** Authoritative per-run metadata (`run_id`, wave/phase, `next_wave_multiplier`, choice flags), defeat latch (`latch_defeat`), crystal guard (`is_crystal_current`), pouches, and `saved_tower_hp`; declares and emits `phase_changed(phase_name, wave_num, is_frozen)` on `start_new_run()`, `set_phase()`, and `latch_defeat()`, with Godot doc comments added.

## Combat, Setup, Event, Cooking & Reward Controllers
- **CombatController (`Node`, `core/`):** Wave start/stop/reset, `DropController` lifecycle, `SkillBar` active/passive forwarding, `set_skills_enabled(true)` on combat entry, crystal defeat latch, and defeat freeze/unfreeze (`_saved_process_modes`).
- **WaveSpawner (`Node`, `core/`):** Wave type/count/HP scaling, enemy spawning, boss/objective telegraphing, and wave objectives (delegates to `ArenaLayout` when present).
- **SetupController (`Node`, `core/`):** `SETUP` phase interaction state (`_armed_tower`, `_moving_row`, feeding reopen flags), drag-ghost updates, and cooking/tower window toggles.
- **EventsController (`Node`, `core/`):** Between-wave event phases, unit freeze toggle (`set_frozen`), choice rolling, multi-step `_draft_queue` (rewards & sacrifices with `confirm_grants_step` gating auto-grant), story/foreshadowing beats, future vote-gated resolution, `ChoiceOutcome` application, `set_dish_pouch()`, and idempotent `_grant_outcome_recipe_unlocks()` fallback via `_resolve_dish_pouch()`; ingredient sacrifices use `IngredientPouch.entries()` and `consume_item()`; `_select_event_choices()` parameter renamed from `_completed_wave` to clear `SHADOWED_VARIABLE`.
- **CookingController (`Node`, `core/`):** Recipe unlocking/matching, ingredient/apparatus consumption, dish baking (`_bake_dish_for_run`), `prepared_dishes` feed-targeting, symmetric charge/ingredient rollback in `cook_ingredients()` and `cook_dish()`, and modifier/tooltip formatting.
- **CookingWindow (`CanvasLayer`, `cooking/`):** Cooking UI bound to `DishPouch.changed` (`_on_dish_pouch_changed`); includes `ingredient_tab_legendary` export, visible-but-locked recipe rows (`hide_locked_recipes = false`), locked-selection pot-population guard, inspector unlock hints, and `CookingApparatusData` key/display-name helpers.
- **DropController (`RefCounted`, `rewards/`):** Enemy drop-signal wiring, guaranteed/table/pool draft rolling, `apply_draft_entry()`, pouch resets (`reset_run_state()`), and `ApparatusPouch.add_charges()` wiring.
- **RewardWindow / RewardController (`CanvasLayer`, `rewards/reward_window.gd`):** Draft-card UI, path-choice menus, and choice dialogues (fallback internal panel or `DialogueStage` delegation). *Note: file on disk is `reward_window.gd`/`.tscn`.*
- **RunChoiceDirector (`Node`, `rewards/run_choice_director.gd`):** Choice-flow helper (`_default_choice_templates` builds `ChoiceOutcome` objects for `default_outcome`, `evaluate_outcome_availability`, `resolve_outcome_with_context`, `_lose_random_towers`).

## Dialogue & Drop Tables
- **DialogueStage (`Control`, `shared/dialogue/`):** Sequence/speaker rendering, choice rows, confirm-with-proceed gating, portrait focus dimming; `set_choices()` default tag fixed from `"test"` to `""` so formatter/tag callbacks run.
- **DialogueChoiceRow (`PanelContainer`, `shared/dialogue/`):** Option row with prompt/tag labels and `SelectButton` toggle state; `Label` tag BBCode stripping fixed to match `not use_bbcode`.
- **DialogueFormatter (`RefCounted`, `shared/dialogue/`):** Token replacement, speaker prefixes, cost/reward/roll tag summarization.
- **DialogueOption (`Resource`, `shared/dialogue/`):** Option label, reply lines, `requires_hero_alive`, `resolve_outcome()`, and `to_outcome()` compatibility wrapper.
- **DialogueRunner (`RefCounted`, `shared/dialogue/`):** Line formatting, `RewardController` dialogue opening, pending tower-draft handoff; speaker prefixing still overlaps with `DialogueStage._speaker_label` unless caller passes `""` speaker or clears the label.
- **RunChoiceDropTable (`Resource`, `rewards/`):** Weighted/uniform choice sampling with `excluded_ids` and deduplication.
- **TowerDropTable (`Resource`, `combat/tables/`):** Tower sampling with `excluded_ids` and deduplication.
- **IngredientDropTable / ApparatusDropTable / DishDropTable (`Resource`, `cooking/tables/`):** Tiered chance + uniform pool sampling; ingredient table filters souls by `hero_id` and rolls legendary independently; dish table supports `excluded_uids` and `skip_already_unlocked` (verified with `base_dish_catalog.tres`).

## Cooking Data & Catalogs
- **ChoiceOutcome (`Resource`, `rewards/choice_outcome.gd`):** Action enum (`NONE`, `TOWER_DRAFT`, `REVIVE_HEAL`, `HERO_STAT`, `ELITE_WAVE`, `PACT`, `UNLOCK_RECIPE`), hero/wave modifiers, guaranteed grants (`recipe_unlocks: Array[DishData]`, `apparatus_charge_grants`, `ingredient_drops`, `tower_grants`), drop tables (`dish_drop_table`, `dish_table_rolls`), and sacrifices.
- **IngredientData / IngredientCatalog (`Resource`, `cooking/ingredients/`):** Rarities (`COMMON`, `RARE`, `LEGENDARY`, `SOUL`), `modifiers`, `special_effect_id`, `soul_perk_id`/`permanent_modifiers`, flavor/lore text, ID & rarity lookups.
- **DishData / DishCatalog (`Resource`, `cooking/dishes/`):** `uid`, `required_apparatus` (`CookingApparatusData`), `apparatus_charges_cost`, `_is_baked` / `get_effective_modifiers()`, `get_tooltip_text()`, folder loader; `apparatus_kind` is legacy/deprecated in favor of `required_apparatus.kind`.
- **CookingApparatusData / ApparatusCatalog (`Resource`, `cooking/apparatus/`):** Authoritative apparatus contract combining charge economy (`max_charges`, `charges_per_drop`, `charges_consumed_on_cook`) with station metadata (`kind` enum `POT`/`SKILLET`/`SKEWER`, `max_slots`, `modifier_scale`, optional `output_dish_name`). `cooking_apparatus.gd` merged and removed.

## Pouches (`RefCounted` Containers, `cooking/pouches/`)
- **IngredientPouch:** `counts` / `catalog` by `StringName`; `add_item()`, `count_for()`, `consume_item()`, `entries()`, `clear()`.
- **ApparatusPouch:** `charges` / `defs_by_id` by `StringName`; `add_charges(CookingApparatusData, amount)`, `get_charges()`, `has_charges()`, `consume_charges()`, `clear()`.
- **DishPouch:** `unlocked` / `catalog` by `StringName`; `add_dish()`, `has_dish()`, `unlocked_keys()`, `entries()`, `clear()` (emits `changed(Array[StringName])`, including typed empty array on `clear()`).

## Units & Combat Entities (`combat/units/`)
- **Unit (`Node2D`, `unit.gd`):** Base HP/regen, `base_stats` + `stats` duplication, `active_modifiers` (`_recalculate_stats`), `set_frozen`, `apply_dish`/`receive_dish`, tick-based autonomous skill hooks, hover glow & range indicator.
- **Hero (`Unit`, `heroes/hero.gd`):** `resource`, `active_skills`/`passive_skills`, `meta_modifiers` + `_active_run_modifiers` (`recompute_stats`), 2-wave downed revive, `execute_active_skill`; `INTEGER_DIVISION` fixes applied in `_clamp_hero_to_board` and `revive`.
- **Talax (`Hero`, `heroes/talax/`):** `water` mirrored into `resource`, drying damage, Osmosis shield, Water Gang HP scaling, Bigger Gauntlets splash, I Suck siphon, custom skill overrides, and `water_you_doing_projectile.gd`.
- **Enemy (`Unit`, `enemies/enemy.gd`):** Lane march, crystal-gate state machine, autonomous tick skills, boss phase/telegraph hooks (`boss.gd`, `boss_projectile.gd`), `drop_table` roll on depletion; `INTEGER_DIVISION` fix applied in `_get_center_row`.
- **Tower (`Unit`, `towers/tower.gd`):** `BREACH_CLEAR` and `LANE_SHOOTER` modes, `cooldown` timer, autonomous tick skills, `apply_tower_data()`. Includes `pearly/` (`pearly.gd`, `pearly.tres`, `pearly.tscn`, `pearly_projectile.gd`/`.tscn`).
- **Crystal (`Unit`, `crystal.gd`/`.tscn`):** Protected objective; disables attack timer.
- **Support scripts:** `lane_attack_director.gd`, `skill_vfx_controller.gd`, `combat/damage_numbers.gd`, `combat/projectile.gd`.
- **UnitStats / StatModifier (`Resource`, `combat/tables/`):** Damage mitigation formulas, secondary-resource config, flat/percent stat modifiers.

## Board & Arena (`board/`)
- **Board (`Node2D`, `board.gd` / `board.tscn`):** Grid geometry/drawing, tower inventory & row placement/swapping, hero spawn/move tracking, drag/feed ghosts, and skill-preview cells; `INTEGER_DIVISION` fix applied in `ensure_hero_spawned`.
- **ArenaLayout (`Node`, `arena_layout.gd`):** Responsive board sizing (`layout_in_rect` / `layout`), lane spawn markers, `Crystal` and `right_objective` spawning/teardown.
- **BoardDropZone (`Control`, `board_drop_zone.gd`):** Godot drag-and-drop adapter for tower placement/repositioning plus a secondary `pending_place_tower` arming state; unused `tower_place_clicked` and `tower_return_clicked` signals removed.

## UI Layer (`ui/`)
- **UIHud (`Control`, `ui_hud.gd` / `ui_hud.tscn`):** Top bar (hero card, wave/phase card, unit inspection card), `ArenaViewportSlot`, `LeftRail` actions, and `BottomSkillsBar`; bound to `RunState.phase_changed` via `bind_run_state()`. Fixed `UNUSED_SIGNAL`, `ONREADY_WITH_CAST`, `SHADOWED_GLOBAL_IDENTIFIER`, and `SHADOWED_VARIABLE_BASE_CLASS`.
- **SkillBar (`HBoxContainer`, `skill_bar.gd`):** QWER active / 1234 passive buttons, cooldown tracking, targeting state, and board skill-preview updates.
- **HealthBar (`ProgressBar`, `health_bar.gd` / `.tscn`):** HP bar wrapper with optional `hide_when_full`.
- **InventoryBar (`Control`, `inventory_bar.gd`) & InventorySlot (`PanelContainer`, `inventory_slot.gd` / `.tscn`):** Slot list sync and drag-and-drop tower payload with drag-end opacity restore.
- **TowerInventoryWindow (`CanvasLayer`, `tower_inventory_window.gd` / `.tscn`):** Modal tower picker synced to `Board.tower_inventory_changed` with clamped tooltip positioning.
- **ArenaGuideOverlay (`Control`, `arena_guide_overlay.gd`):** Filled/bordered rectangle draw helper for board/selection overlays.
- **UnitTooltipController (`Node`, `ui/tooltips/`):** Hover-radius unit targeting across `units` group, highlight toggle/modulate fallback, and viewport-clamped tooltip.
- **RewardCard (`PanelContainer`, `rewards/reward_card.gd` / `.tscn`):** Card view reading `tower_name` / `stats` / `description`.

## Known Duplications & Overlaps (Deferred Post-v1)
- **Event/choice orchestration:** `EventsController` vs `RunChoiceDirector`.
- **Pouch ownership & resets:** `MainGame` caches pouches alongside `RunState`; `CookingController` mirrors unlocked keys alongside `DishPouch`; overlapping reset paths across `MainGame`, `CombatController`, and `DropController`.
- **Tower inventory, pool & mutations:** `RunState.tower_inventory` vs `Board.tower_inventory`; `tower_pool` duplicated in `DropController` and `RewardController`; `BoardDropZone.pending_place_tower` vs `SetupController._armed_tower` / `_moving_row`; `EventsController` mutates `board.tower_inventory` / `towers_by_row` directly.
- **Board grid & tower-cell checks:** `MainGame._world_to_board_cell` and `_is_blocked_hero_cell` duplicate `Board` helpers.
- **Overlay close/toggle helpers:** Repeated across `MainGame` and `SetupController`.
- **Skill-bar binding, disable & cancel:** Repeated across `MainGame`, `StageBootstrapper`, `CombatController`, `SetupController`, `UIHud`, and `EventsController`.
- **Hero/portrait HUD sync:** `MainGame` manually pushes portraits/status on top of `UIHud.bind_hero()`, while `UIHud._sync_hero_from_bound()` omits portrait.
- **Dialogue & signal wiring:** `RewardController` duplicates internal vs `DialogueStage` paths; `EventsController.bind()` connects `RewardController` signals without `_connect_once` guards.
- **Freeze & defeat/retry wiring:** `CombatController` vs `EventsController` freeze paths; `CombatController` and `MainGame` both hook `retry_button.pressed`; `ArenaLayout` and `CombatController` both hook crystal defeat signals.
- **Ingredient counting:** `CookingController.has_ingredients_for_dish()` repeats `_count_ingredients()`.

## v1 Fast-Track Queue & Runtime Status
- **Resolved / verified:** `rewards/` flattened & `base_run_choice_drop_table.tres` path updated, recipe-unlock claim flow verified, `main.gd` signal `disconnect()` fix, `dish_pouch.gd` typed empty-array emission, `events_controller.gd` `begin_event_phase()` format string, `main.tscn` `CombatController` wave-start wiring, `main.gd` `_on_start_wave_pressed()` guard + `SkillBar` re-enable, `arena_layout.gd` anchor/size layout clean, `run_state.gd` `phase_changed` signal + `main.gd` `bind_run_state()` wiring, `recipe_book.tres` `[null]` cleanup verified, `cooking_apparatus.gd` merged into `CookingApparatusData` & removed, post-flattening `rewards/` grep clean, Bucket 1–3 audits complete, and startup paths loading with `0` errors / `0` warnings.
- **Remaining v1 blockers to clear:**
  - `skill_bar.gd`: `_unhandled_input()` early-return on slot `0`; `_confirm_cast()` cooldown deduction before cast confirmation.
  - `inventory_slot.gd`: null guard on `data` in `setup()`.
  - `events_controller.gd`: remove unused `choice_catalog`/`default_choices` and no-op format string.
  - `cooking_controller.gd` (optional 2-min win): reuse `_count_ingredients()` inside `has_ingredients_for_dish()`.
- **Post-v1 polish:** `IngredientCatalog`/`ApparatusCatalog` deduplication, `DialogueRunner` + `DialogueStage` speaker-prefix handoff, `Talax._connect_death_tracking()` off `SceneTree.node_removed`, `UIHud.bind_hero()` portrait sync, `UnitTooltipController.setup()` `hud` typing.
