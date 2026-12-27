# Keizai — Android Fantasy Civilization Observation Game

## Context

The repository is currently empty — this is a greenfield project. The goal is an Android APK "god game" in which the player does almost nothing directly: they only turn environmental dials (ore, wood, harvest/famine, monster population) and optionally trigger disasters/events. Everything else — a fantasy civilization organized into **guilds**, a **political system/regime**, a **ruling house (crown)**, and **factions** — must develop, compete for power, and fracture into branches entirely on its own, in reaction to those environmental inputs. The point of the game is to *watch* this emergent social complexity unfold over time, not to control it.

Two requirements from the original spec are non-negotiable and drive every architectural choice below:

1. **Power must shift dynamically and generically.** E.g. "when monsters are abundant, the monster-subjugation guild gains power" is one instance of a general rule — any guild/house/faction/regime archetype must be able to declare what world conditions drive its influence, without engine code changes per archetype.
2. **Every branch is always traceable to one root.** Guilds, houses, factions, and political systems can all split into branches/schisms over time, but there is exactly one founding "mainline" of each kind at game start, and any branch's lineage — and any notable individual's family tree — must always be traceable back to it, permanently, no matter how long the game has run or how much history has accumulated.

A third, later-added requirement: **political systems (and guild/faction ideology) must be procedurally generated from composable components**, not picked from a fixed hand-authored list like {Monarchy, Republic, Theocracy}.

This plan defines a Godot 4.x architecture that satisfies all three by construction (event-sourced history log for traceability; a data-driven, file-authored power-scoring system for genericity; a composable-axis generator for political systems), broken into 8 build phases of equal, execute-ready detail, for a separate implementation pass to build incrementally. Each phase is independently runnable and verifiable inside the Godot editor.

### Locked-in decisions (confirmed with user before writing this plan)

| Decision | Choice |
|---|---|
| Engine / target | Godot 4.x (GDScript), Android APK export. Target Godot **4.7.x** stable; **4.4 is the hard minimum** (typed `Dictionary[K,V]` syntax is used throughout). |
| Population granularity | **Hybrid.** General populace = aggregate per-settlement stats (headcount, unrest, wealth). Named leaders/heads/monarchs/guild masters = individually simulated with full genealogy (birth/marriage/death/succession). |
| Time progression | Real-time tick simulation, pausable, variable speed (1x/2x/4x). Player can act at any time; the world advances on its own. |
| Political system generation | **Procedural/compositional, not a fixed enum.** Two discrete axes (`legitimacy_basis`, `decision_structure`) + five continuous, world-reactive ideology axes + free-form tags, combined via name/description templates. The same machinery is reused for guild and faction ideology — not a one-off for the crown. |
| Roadmap detail | All 8 phases (Phase 0–7) detailed to **equal depth** — an explicit user request overriding the usual "sketch the later phases" default. |
| Initial MVP archetype roster | 7 archetypes (see Section B), each driven by a different combination of the player's environmental dials, including the user's own worked example (monster threat → hunters' guild). |

---

## A. Godot Project Architecture

### Folder structure

```
res://
├── autoload/          # Node singletons — the only long-lived global state
│   ├── sim_clock.gd  event_bus.gd  rng_service.gd  game_state.gd
│   ├── history_log.gd  rules_engine.gd  god_power_api.gd  save_manager.gd
├── data_model/         # extends Resource — pure data, Inspector-editable, serializable
│   ├── world_state.gd  settlement_state.gd  history_event.gd
│   ├── notable_individual.gd  role_tenure.gd
│   ├── organization.gd  guild.gd  house.gd  faction.gd  political_system.gd
│   ├── political_system_axes.gd  name_template.gd
│   ├── power_profile.gd  power_driver.gd
│   ├── trigger_rule.gd  rule_condition.gd  schism_rule.gd  succession_rule.gd
│   └── disaster_definition.gd  disaster_instance.gd
├── systems/            # extends RefCounted — stateless/pure logic, no scene tree, unit-testable
│   ├── world_generator.gd  demography.gd
│   ├── political_system_generator.gd  name_generator.gd
│   ├── power_calculator.gd  world_state_query.gd
│   ├── rule_registry.gd  rule_condition_evaluator.gd  schism_resolver.gd  succession_resolver.gd
│   ├── genealogy_validator.gd  save_codec.gd  name_index.gd
├── data/                # authored CONTENT resources (.tres), shipped in the APK, version-controlled
│   ├── name_templates/*.tres  power_profiles/*.tres  rules/*.tres  disasters/*.tres
├── ui/
│   ├── main/Main.tscn  main/screen_manager.gd
│   ├── screens/  WorldMapView.tscn  SettlementDetailPanel.tscn  ChronicleTimeline.tscn
│   │             GenealogyTreeView.tscn  OrgLineageView.tscn  PowerDashboard.tscn  GodPowerPanel.tscn
│   └── lineage/  LineageGraphView.tscn  genealogy_data_source.gd
│                 organization_lineage_data_source.gd  focus_traversal.gd
├── debug/DebugSimPanel.tscn
├── tests/               # GUT specs — see Section H
└── addons/gut/          # third-party headless test framework
```

Runtime save data lives under `user://saves/slot_<n>/`, **outside** `res://` (see below).

### Three-tier system split

| Tier | Godot base type | Lifetime | Examples |
|---|---|---|---|
| Autoload singleton | `Node` | App lifetime | `SimClock`, `GameState`, `HistoryLog`, `RulesEngine`, `GodPowerAPI`, `SaveManager` |
| Scene-tree node | `.tscn` | Only while a screen is open | `WorldMapView`, `ChronicleTimeline`, `GenealogyTreeView`, `GodPowerPanel` |
| `Resource` (data) | `extends Resource` | Owned by an autoload/collection; Inspector-editable, deep-copyable, serializable | `WorldState`, `HistoryEvent`, `Organization`+subtypes, `NotableIndividual`, `PowerProfile` |
| `RefCounted` (logic) | `extends RefCounted` | On-demand / static | `PowerCalculator`, `PoliticalSystemGenerator`, `SchismResolver`, `SaveCodec` |

There is exactly one of each autoload; scenes are disposable presentation; Resources are data (reuse `Resource.duplicate(true)` for true deep copies — critical when a schism clones a parent's ideology axes); RefCounted classes are pure logic, trivially unit-testable in isolation.

**Rejected alternative:** an embedded SQLite GDExtension for the history log. Not worth the native-binary Android build/ABI surface at this data scale (tens of thousands of narrative events, not millions of rows) — a segmented flat-file log (below) is simpler and easier to debug.

### Tick loop, decoupled from rendering

`SimClock` (autoload) runs its own wall-clock accumulator in `_process(delta)`, **not** `_physics_process` (which is tied to physics tick rate, not "game time"). This keeps sim speed independent of device frame rate and lets pause leave the UI fully interactive (important — players pause specifically to go read the chronicle/genealogy screens).

```gdscript
# autoload/sim_clock.gd
@export var seconds_per_tick: float = 1.0
var time_scale: float = 1.0        # 0 = paused
var current_tick: int = 0
var _accumulator: float = 0.0
const MAX_TICKS_PER_FRAME := 30    # anti-spiral-of-death clamp

func _process(delta: float) -> void:
    if time_scale <= 0.0: return
    _accumulator += delta * time_scale
    var steps := 0
    while _accumulator >= seconds_per_tick and steps < MAX_TICKS_PER_FRAME:
        _accumulator -= seconds_per_tick
        current_tick += 1
        _advance_one_tick()
        steps += 1
    if steps == MAX_TICKS_PER_FRAME: _accumulator = 0.0

func _advance_one_tick() -> void:
    GameState.step_resources(current_tick)
    RulesEngine.evaluate_tick(current_tick)
    EventBus.tick_advanced.emit(current_tick)
```

A test-only `advance_n_ticks_instant(n)` calls `_advance_one_tick()` in a tight loop, bypassing the accumulator — this is what makes 50,000-tick invariant tests run in seconds during headless verification (Section H), and it must be introduced alongside `SimClock` in Phase 1, not bolted on later.

### Save/load & the event-log growth problem

**Save format is hand-rolled JSON (`to_dict()`/`from_dict()`), not native `ResourceSaver.save()`.** Native Resource serialization embeds script *paths* into the file; renaming a `.gd` file during an 8-phase build would silently break old saves, and loading an untrusted `.tres`/`.res` can execute script code. Every `data_model/*.gd` class implements `to_dict()`/`from_dict()`, and `SaveCodec` (RefCounted) drives JSON (de)serialization. This restriction is **only** for save data — `.tres` files under `res://data/` are authored content shipped in the APK and are fine as native Resources.

Per save slot (`user://saves/slot_N/`):
1. **`snapshot.json`** — the full current projection (`WorldState`, all `Organization`s, all `NotableIndividual`s, `SimClock.current_tick`, `RngService` state). Load time is O(current entity count), independent of total ticks ever played.
2. **`history/history_00001.jsonl.gz`, ...** — the event-sourced log, NDJSON, gzip-compressed via `FileAccess.open_compressed(..., FileAccess.COMPRESSION_GZIP)`, rolled to a new segment every ~5,000 events so normal play only **appends**.
3. **`manifest.json`** — schema version, world seed, per-segment tick ranges, snapshot tick — lets the Chronicle UI page through segments lazily.

**The primary growth control is architectural:** `HistoryEvent` only represents discrete, narratively-significant transitions (founding, birth, marriage, death, succession, schism, power transfer, ideology shift, disaster onset). Continuously-varying numbers (`power_score`, `unrest`, resource levels) are cached fields, recomputed each tick/epoch and captured by the snapshot — **never individually event-sourced**. This keeps raw event volume proportional to population/organization count and event *rate*, not to ticks elapsed.

**Tiered compaction** (`SaveManager.compact()`, run periodically) is the secondary backstop, designed so it **cannot** break traceability:
- **Tier 2 (permanent backbone, never pruned):** any event flagged `is_lineage_critical = true` — `FOUNDING`, `SCHISM`, `SUCCESSION`, `POWER_TRANSFER` (leadership changes), threshold-crossing `IDEOLOGY_SHIFT`, and `BIRTH`/`MARRIAGE`/`DEATH` of anyone who ever held a `RoleTenure`. Bounded by org/notable-person count, not by ticks elapsed. Written to `history/backbone.jsonl`, excluded from compaction.
- **Tier 1 (compactable):** everything else, older than a hot window, folded per-(org, event_type, epoch-bucket) into `EPOCH_SUMMARY` roll-ups.
- **Tier 0 (hot):** the most recent ~2,000 ticks stay at full fidelity for a responsive "recent chronicle" feed.

Because Tier 2 is untouched by compaction, walking any org's `parent_org_id`/`origin_event_id` chain or any individual's `father_id`/`mother_id` chain always resolves through the permanent backbone — traceability is preserved by construction, not by hoping compaction stays conservative.

---

## B. Core Data Model

### `WorldState` / `SettlementState`
Global resource ledger + per-settlement breakdown: `tick`, `seed`, `settlements: Dictionary[StringName, SettlementState]`, `global_ore/wood/food_stock: float`, `global_harvest_modifier: float` (0=famine, 1=normal, >1=bounty), `global_monster_population/threat_level: float`, player-set dials `ore_supply_rate/wood_supply_rate/harvest_rate_modifier/monster_spawn_rate: float`, `active_disasters: Array[DisasterInstance]`.
`SettlementState`: `id`, `display_name`, `population`, `unrest [0..1]`, `wealth`, local resource stocks, `controlling_faction_id`, `position: Vector2`.

### `HistoryEvent` — the traceability backbone
`event_id`, `event_type` (enum: `FOUNDING, BIRTH, MARRIAGE, DEATH, SUCCESSION, SCHISM, POWER_TRANSFER, IDEOLOGY_SHIFT, DISASTER_OCCURRED, RESOURCE_SHOCK, ALLIANCE_FORMED, CONFLICT_DECLARED, CONFLICT_RESOLVED, EPOCH_SUMMARY`), `tick`, `wall_time_unix` (metadata only — **never** branch simulation logic on this), `subject_org_id`, `subject_person_id`, **`origin_event_id`** (the causally-preceding event — the pointer chain traceability is built on), **`parent_org_id`** (for `FOUNDING`/`SCHISM`; sentinel `""` marks the one true root of that `kind`), `related_person_ids`, `payload: Dictionary`, `is_lineage_critical: bool`, `description: String` (pre-rendered at creation, not re-templated per UI draw).

### `NotableIndividual`
`person_id`, `full_name`, `sex`, `birth_tick`, `birth_event_id`, `death_tick = -1` (alive), `death_event_id`, `father_id`, `mother_id`, `spouse_ids: Array`, `children_ids: Array`, `personality_tags: Array[StringName]` (e.g. `&"ambitious"` — open-ended, biases rule-engine weights without hardcoded stat blocks), `role_history: Array[RoleTenure]`, **`is_founder_generation: bool`** (marks world-gen-seeded individuals with no simulated parents; genealogy termination accepts either an empty parent id or this flag).
`RoleTenure`: `org_id`, `title`, `start_tick`, `end_tick = -1`, `start_event_id`, `end_event_id`.

### `Organization` (base) + `Guild` / `House` / `Faction` / `PoliticalSystem`
`org_id`, `kind` (enum `GUILD, HOUSE, FACTION, POLITICAL_SYSTEM`), `archetype_id` (e.g. `&"monster_hunters_guild"` — drives `PowerProfile` lookup by data, not a hardcoded switch), `display_name`/`description` (generated), **`parent_org_id = ""`** (empty only for the single root per `kind`), `origin_event_id`, `founding_tick`, **`branch_depth`** (0 at root, else `parent.branch_depth+1` — gives an O(depth) proof the chain can't cycle, and a free UI grouping key), `child_org_ids: Array`, `leader_person_id`, `leadership_title`, `member_count`, `resources: Dictionary[StringName, float]` (open-ended pool), `power_score` (cached) + `power_drivers: Dictionary` (last-computed per-driver contribution, for "why is this org powerful" UI), `last_fired_tick: Dictionary` (per-rule cooldowns), **`ideology: PoliticalSystemAxes`** (every organization carries one, not just the crown).

`PoliticalSystem` **extends `Organization`** rather than living in a separate hierarchy — political systems can schism too, and reuse means the same lineage-tree UI, `PowerCalculator`, and `SchismRule` engine work uniformly across all four kinds. This is the concrete mechanism behind "generic, not a hardcoded special case."

Subtype fields: `Guild.trade_specialty`; `House.dynasty_seat_settlement_id`, `House.succession_rule_id`; `Faction.cause_tags: Array`; `PoliticalSystem.governs_settlement_ids: Array`, `PoliticalSystem.legitimacy: float`.

### `PoliticalSystemAxes` + `PoliticalSystemGenerator` — confirmed design

- `legitimacy_basis` (enum): `HEREDITARY, ELECTED, MERITOCRATIC, THEOCRATIC, MILITARY_STRENGTH, WEALTH_BASED`
- `decision_structure` (enum): `AUTOCRATIC, OLIGARCHIC_COUNCIL, ASSEMBLY`
- Five continuous axes, floats normalized `-1.0..1.0`: `centralization`, `tradition_reform`, `militarism_pacifism`, `isolationism_commerce`, `secular_theocratic`
- `tags: Array[StringName]` — open-ended, accumulated from history (e.g. `&"war_torn"`)

Enums for the two institutional facts (discrete by nature); floats for ideology (must drift smoothly and support threshold-crossing schism triggers via `move_toward(axis.value, worldstate_pull, drift_rate)` each epoch).

`PoliticalSystemGenerator` (RefCounted):
- `generate_root(rng, config) -> PoliticalSystem` — seeds a moderate hereditary-autocratic starting configuration.
- `generate_branch(parent, rng, drift_bias := {}) -> PoliticalSystem` — **deep-copies** the parent's axes (`Resource.duplicate(true)`, never a shared reference), applies RNG perturbation + any rule-supplied `drift_bias` (e.g. a "reform schism" biases `tradition_reform` toward reform).
- `name_and_describe(axes, org_kind, rng) -> {display_name, description}` — loads a `NameTemplate` matching `(org_kind, legitimacy_basis, decision_structure)`, resolves `{slot}` tokens from a word bank gated by axis thresholds. Example output: *"守旧的な世襲専制、イデオロギー:軍国主義・鎖国"* (a traditionalist hereditary autocracy, ideology: militarist/isolationist).

`NameTemplate`: `applies_to_kind`, `legitimacy_basis_filter`/`decision_structure_filter` (empty = any), `name_pattern`, `description_pattern`, `word_bank: Dictionary[StringName, Array]`. A token-substitution engine (not a full grammar DSL) is the right MVP scope — a fuller grammar is optional Phase 6 polish, not a blocker.

**This exact machinery is reused unmodified for Guild and Faction ideology** — every `Organization.ideology`, regardless of `kind`, runs through the same generator/drift logic; only the `NameTemplate` word banks differ per `(kind, archetype_id)`.

### `PowerCalculator` — extensible influence scoring

```gdscript
static func calculate(org: Organization, world: WorldState) -> float:
    var profile := PowerProfileRegistry.get_profile(org.archetype_id)
    var score := 0.0
    var drivers: Dictionary[StringName, float] = {}
    for driver in profile.drivers:                      # PowerDriver: {world_var_path, weight, curve}
        var raw := WorldStateQuery.get_value(world, org, driver.world_var_path)
        var normalized := driver.curve.sample(raw) if driver.curve else raw
        drivers[driver.world_var_path] = normalized * driver.weight
        score += drivers[driver.world_var_path]
    org.power_drivers = drivers
    return clampf(score, 0.0, profile.max_score)
```

`PowerProfile` (`.tres`): `archetype_id`, `drivers: Array[PowerDriver]`, `max_score`, `decay_rate`. `PowerDriver`: `world_var_path` (e.g. `&"global_monster_threat_level"`), `weight`, `curve: Curve` (**reuse Godot's built-in `Curve` resource** for nonlinear/diminishing-returns remaps rather than hand-rolling one). `WorldStateQuery.get_value()` is a small path resolver (handles `global_*`, `settlement.<id>.*`, `org.self.*` prefixes) — a few lines of routing, not a per-variable branch.

**Adding a new guild archetype means authoring one new `.tres` file, zero GDScript changes** — the concrete mechanism satisfying requirement #1. Recomputed every `power_recalc_epoch_ticks` (e.g. 10 ticks), not every tick, both for performance and so shifts read as gradual.

### Confirmed initial archetype roster (7)

Each tied to a different combination of the player's own environmental dials, so every observed power shift is traceable back to something the player did (or didn't do):

| `archetype_id` | `kind` | Concept | Primary power driver(s) |
|---|---|---|---|
| `monster_hunters_guild` | GUILD | 討伐ギルド | `global_monster_threat_level` (high weight) — the user's own worked example |
| `merchants_guild` | GUILD | 商業ギルド | `global_ore` + `global_wood` surplus, settlement wealth |
| `artisans_guild` | GUILD | 職人ギルド | `global_ore` (production-side; distinct weighting from merchants' trade-flow focus) |
| `farmers_faction` | FACTION | 農民派閥 | **low** `global_harvest_modifier` (famine) + settlement `unrest` — hardship organizes agrarian discontent into political leverage |
| `crown_house` | HOUSE (root) | 王家 | genealogy/succession only — no power driver of its own; the paired root `PoliticalSystem` (see below) is what holds power |
| `crown_political_system` | POLITICAL_SYSTEM (root) | 王権/政権 | `legitimacy` + `governs_settlement_ids.size()` |
| `temple_faction` | FACTION | 神殿/教会派閥 | recent `DISASTER_OCCURRED` frequency (rolling window) — triggering disasters as "god" directly empowers the theocratic faction, a deliberate thematic through-line |
| `mage_guild` | GUILD | 魔術師ギルド | secondary `global_monster_threat_level` weight (smaller than hunters', creating an emergent hunters-vs-mages rivalry for the same narrative territory) + disaster magnitude |

Exact weight/curve tuning is a Phase 3 implementation/playtest concern, not locked here — the point of the data-driven design is that it's cheap to iterate. Additional archetypes (beyond these 7) are pure content additions later (new `.tres` files), never engine changes.

### Projection sync: event log ↔ queryable state

`GameState` (current-state cache: who's king, current power %, current members) is a **derived projection, never mutated directly**. Every state change funnels through one entry point:

```gdscript
HistoryLog.record(event: HistoryEvent) -> void:
    _append_to_log(event)      # in-memory buffer + queued disk append
    GameState.apply(event)     # match on event_type, mutate the relevant Organization/
                                # NotableIndividual/WorldState fields in place
```

No other code path may write `Organization.leader_person_id`, `NotableIndividual.death_tick`, etc. — `GameState`'s dictionaries expose read-only getters (`get_organization(id)`, `get_current_leader(org_id)`); mutation only happens inside `apply()`. This makes `GameState` formally `fold(apply, events, initial_state)` — correct by construction, and a fresh load only needs the **last fold result** (`snapshot.json`), never a full replay.

Exception: `power_score`/`power_drivers` are cache fields recomputed every epoch and captured directly in the snapshot — not event-sourced (a float changing every 10 ticks isn't a chronicle-worthy "thing that happened"). `RulesEngine` writes a real `POWER_TRANSFER`/`IDEOLOGY_SHIFT` event only when a score crosses a narratively-significant threshold.

---

## C. Schism / Succession / Power-Shift Rule Engine

Data-driven `Resource` rules, not hardcoded if-chains:

- `TriggerRule` (base): `rule_id`, `applies_to_kind`, `applies_to_archetypes` (empty = any), `conditions: Array[RuleCondition]` (AND-combined), `cooldown_ticks`, `priority`
- `RuleCondition`: `world_var_path` (reuses `WorldStateQuery`), `op` (`GREATER_THAN, LESS_THAN, EQUALS, BETWEEN, CHANGED_BY_MORE_THAN`), `threshold[_high]`, `window_ticks`
- `SchismRule extends TriggerRule`: `schism_kind` (free-form, e.g. `&"ideological_split"`), `inherited_member_fraction_range: Vector2`, `ideology_drift_bias: Dictionary`, `min_branch_depth_gap_ticks`
- `SuccessionRule extends TriggerRule`: `method` (`PRIMOGENITURE, ELECTIVE, MERITOCRATIC_APPOINTMENT, MILITARY_STRONGEST`), `allow_dispute: bool`

`RulesEngine.evaluate_tick(tick)` iterates live organizations, checks each applicable rule's cooldown then conditions via `RuleConditionEvaluator`, and dispatches to a resolver on match.

**Worked examples** (the concrete content Phase 4 ships as `.tres` files):

1. **Succession dispute.** `DEATH` of a `leader_person_id` → look up `House.succession_rule_id` → find living eligible heirs. Exactly one → clean `SUCCESSION`. Multiple + `allow_dispute` → seeded weighted contest (weights from `personality_tags` + controlled resources). Losers whose ambition weight clears a threshold independently roll a schism chance; on success, that heir founds a new `House`/`Faction` with `parent_org_id` = the original org and `origin_event_id` = the new `SCHISM` event.
2. **Ideological drift.** `RuleCondition{world_var_path: "org.self.ideology.tradition_reform", op: CHANGED_BY_MORE_THAN, threshold: 0.5, window_ticks: 2000}` combined with a check that leadership is "pinned" against the drift. Fires `IDEOLOGY_SHIFT`; if configured as a schism rule, spins off a rump organization whose axes snap back toward pre-drift values — "the traditionalists who refused to change."
3. **Resource scarcity / power vacuum.** Condition on a controlled settlement's food stock plus the ruling org's own low `power_score` (connecting directly to the player's harvest/famine dial). Resolves as `POWER_TRANSFER` to the highest-`power_score` rival in the region. MVP scope is bookkeeping + chronicling, not tactical conflict simulation.
4. **Military defeat.** A minimal `CONFLICT_DECLARED` → `CONFLICT_RESOLVED` pair resolved probabilistically from relative `power_score`. The loser's `power_score`/`legitimacy` takes a hit — **no bespoke schism code path for "defeat"** — that hit alone is enough to trigger the *generic* low-legitimacy rule from example #3 next tick. This is the payoff of the data-driven design: new pressures are new content, not new engine code.

---

## D. Player "God Power" Layer

Every environmental dial is both a persistent supply-rate slider **and** a paired one-shot disaster injection, unified under `GodPowerAPI` (autoload):

| Variable | Continuous dial | One-shot injection |
|---|---|---|
| Ore | `set_ore_supply_rate(rate)` | `trigger_disaster(&"mineral_strike", settlement_id, magnitude)` |
| Wood | `set_wood_supply_rate(rate)` | `trigger_disaster(&"blessed_grove"/&"wildfire", ...)` |
| Harvest/Famine | `set_harvest_modifier(value)` | `trigger_disaster(&"drought"/&"bountiful_harvest", ...)` |
| Monsters | `set_monster_spawn_rate(rate)` | `trigger_disaster(&"monster_incursion", ...)` |

Initial disaster set (7, `.tres` content): `drought, plague, monster_incursion, mineral_strike, bountiful_harvest, wildfire, blessed_grove`. `trigger_disaster()` looks up a `DisasterDefinition` (`duration_ticks`, `affected_vars`, `magnitude_curve`, `chronicle_description_template`), appends a `DisasterInstance` to `WorldState.active_disasters` (applied/expired each tick by `GameState.step_resources()`), and immediately records a `DISASTER_OCCURRED` event — the disaster's *onset* is the chronicled moment. `plague` is the one disaster that reasonably hooks into `Demography`'s death-probability modifier rather than a raw resource, but still never touches `Organization`/political fields directly.

**API boundary — the player can never set political outcomes directly.** `GodPowerAPI` structurally accepts no `Organization`, `NotableIndividual`, `power_score`, leader, or ideology-axis parameter anywhere — there is no `set_org_leader()` or `force_schism()`. Political mutation originates only from `RulesEngine`, invoked only from `SimClock._advance_one_tick()`. Enforced both structurally and by an automated guardrail: a headless test scans every script under `res://ui/` for `HistoryLog.record(`, `.leader_person_id =`, `.power_score =`, `.ideology.` and fails the build if any appear outside allowed files (Section H).

---

## E. Observation UI (Android, touch-first)

Six screens from a bottom nav dock in `Main.tscn`: **Map / Chronicle / Genealogy / Org Tree / Power / God-Powers** (Genealogy+Org Tree may collapse into one "Lineage" tab with an in-screen toggle if six feels crowded on-device — a Phase 6 layout call, not decided here).

1. **World Map** (`WorldMapView.tscn`) — pannable/zoomable `Node2D`/`Camera2D`; drag via `InputEventScreenDrag`, pinch via `InputEventMagnifyGesture` (native Godot touch events). Settlement icons sized/colored by population/unrest; tap → `SettlementDetailPanel`.
2. **Chronicle** (`ChronicleTimeline.tscn`) — `ScrollContainer`+`VBoxContainer` of pre-rendered `event.description`, newest-first, lazily loading older history segments via `manifest.json`'s tick-range index. Filter chips by event type/org/person; tap deep-links to genealogy/lineage/map.
3. **Genealogy Tree Viewer** (`GenealogyTreeView.tscn`) — built on Godot's **native `GraphEdit`/`GraphNode`** (built-in pan/zoom/edge rendering — no custom drawing needed). **Focus mode by default**: centered on one person, showing only ancestors/descendants to a configurable depth + siblings, never the whole graph at once. Collapsible generations (a chevron folds a subtree into a "+12 descendants" summary node — simply not instanced, saving both draw calls and memory). Search-by-name via a prebuilt name index. A persistent **"Jump to Founder"** button — root navigation is first-class, matching the game's core payoff.
4. **Organization Lineage Tree Viewer** (`OrgLineageView.tscn`) — same pattern, factored as a shared base `LineageGraphView.tscn` behind a small adapter interface (`get_root_ids()`, `get_children(id)`, `get_node_label(id)`), with `GenealogyDataSource` and `OrganizationLineageDataSource` as the two thin implementations — the focus/collapse/search UX is written once, reused for both entity kinds. Nodes color-coded by `kind`, border thickness scaled by `power_score`.
5. **Power Dashboard** (`PowerDashboard.tscn`) — ranked bar list of `power_score`, filterable by `kind`; tap expands the cached `power_drivers` breakdown — directly surfacing the causal WorldState → power link.
6. **God-Power Panel** (`GodPowerPanel.tscn`) — persistent bottom sheet in the thumb-reachable zone: 4 `HSlider`s bound to `GodPowerAPI` setters + a scrolling row of disaster buttons (confirm popup with a tap-on-map target picker) + `SimClock` transport controls (play/pause/1x/2x/4x).

Global: portrait-primary layout (flagged overridable — the map screen specifically might want landscape), ~48dp-equivalent minimum touch targets, safe-area insets via `DisplayServer.get_display_safe_area()` so the bottom drawer never collides with Android's gesture nav bar.

---

## F. Phased Delivery Roadmap

Eight phases, each to equal depth: goal, deliverables, data model additions, key algorithms, UI additions, definition-of-done, headless-verification notes. Every phase is independently runnable/testable in the Godot editor.

### Phase 0 — Project setup & Android export pipeline
- **Goal:** empty repo → a Godot project that builds and runs on desktop editor *and* a real Android device, export automation proven, so every later phase can be verified on-device from day one.
- **Deliverables:** `project.godot`; `res://main/Main.tscn` (placeholder label); `.gitignore` (`.godot/`, export artifacts); `export_presets.cfg` with an Android preset (package id e.g. `com.ttmrase.keizai`, arch `arm64-v8a`, min SDK 24, target SDK — see Section G); debug keystore documented; release-keystore generation documented but **not committed**; `README.md` build instructions.
- **Data model additions:** none.
- **Key algorithms:** none.
- **UI additions:** placeholder screen only, proving the pipeline end-to-end.
- **Definition of done:** (1) project opens with zero import errors; (2) F5 run shows the placeholder; (3) `godot --headless --export-debug "Android" build/keizai-debug.apk` exits 0; (4) that APK installs and launches on a physical/emulated API-24+ device without crashing.
- **Headless verification:** the export command itself is the CI smoke test (exit-code check). On-device install stays manual.

### Phase 1 — Core simulation engine (world state, tick loop, event log, save/load)
- **Goal:** a running, saveable/loadable simulation of `WorldState` advancing over ticks, with the full event-sourcing + snapshot/compaction machinery proven, before any organizations/people exist — the highest-infrastructure-risk pieces validated first.
- **Deliverables:** `autoload/sim_clock.gd, event_bus.gd, game_state.gd` (holds `WorldState` only for now), `history_log.gd, save_manager.gd, rng_service.gd`; `data_model/world_state.gd, settlement_state.gd, history_event.gd` (only `FOUNDING/RESOURCE_SHOCK/EPOCH_SUMMARY` active, rest of enum stubbed); `systems/save_codec.gd`; `debug/DebugSimPanel.tscn` (tick counter, pause/speed, raw field readout). **Also pull forward a minimal autosave-on-`NOTIFICATION_APPLICATION_PAUSED`** from Phase 7 — cheap now, and mobile OSes can kill a backgrounded app without warning at any time, making this closer to correctness than polish.
- **Data model additions:** full `WorldState`/`SettlementState`/`HistoryEvent`.
- **Key algorithms:** the `SimClock` accumulator loop; snapshot + segmented-log write/read; tiered compaction (provable now against simple resource-shock events before organizations add complexity).
- **UI additions:** `DebugSimPanel` only.
- **Definition of done:** (1) unpausing advances tick count and e.g. `global_ore` per `ore_supply_rate` over real time; window/render stress doesn't change tick *rate*. (2) pausing freezes the tick counter while the panel stays interactive. (3) save → quit → relaunch → load reproduces tick count and all `WorldState` fields exactly. (4) a debug "fast-forward 10,000 ticks" button rolls segment files per the size cap; `SaveManager.compact()` shrinks on-disk history with `manifest.json` counts reconciling; load time stays flat regardless of ticks elapsed.
- **Headless verification:** stand up **GUT** here (first phase with logic worth regression-testing). `tests/test_sim_clock.gd`, `tests/test_save_roundtrip.gd` assert tick-rate correctness and field-for-field save/load equality.

### Phase 2 — Population & organizations (guilds/houses/factions, notable individuals, genealogy)
- **Goal:** seed exactly one root `Guild`/`House`/`Faction` with founding `NotableIndividual` leaders, and get birth/marriage/death ticking forward correctly through `HistoryLog` — no schism/succession *rules* yet (Phase 4); this phase proves the data mutates correctly.
- **Deliverables:** `data_model/organization.gd, guild.gd, house.gd, faction.gd` (`political_system.gd` deferred to Phase 3, though `Organization`'s base fields already support it), `notable_individual.gd, role_tenure.gd`; `GameState` extended with `organizations`/`people` dictionaries + query methods (`get_children`, `get_living_descendants`, `get_current_leader`); `HistoryEvent.EventType` usage extended to `BIRTH/MARRIAGE/DEATH/FOUNDING(org)/SUCCESSION` (simple no-dispute case only); `systems/world_generator.gd` (seeds the initial roots + leaders, including all 7 confirmed archetypes' orgs even though their power/ideology stay inert until Phase 3); `systems/demography.gd` (probabilistic birth/death for notable individuals only — general population uses pure aggregate math on `SettlementState`, already available from Phase 1).
- **Data model additions:** as above; `Organization.ideology` exists but holds neutral placeholders.
- **Key algorithms:** aggregate population growth (`settlement.population += settlement.population * (birth_rate - death_rate + migration_rate) * dt`, modulated by `food_stock`/`unrest`); notable-individual birth/death probability via age curves (**reuse Godot's `Curve` resource**, not a hand-rolled table); `systems/genealogy_validator.gd` introduced now (`trace_to_founder(person_id) -> bool`), reused by Section H's invariants later.
- **UI additions:** `DebugSimPanel` extended with org/people counts + an indented-text "print family tree" debug dump (not the real `GraphEdit` UI yet).
- **Definition of done:** (1) new game creates exactly one root of each kind, each with exactly one founding leader. (2) fast-forwarding shows new `BIRTH` events correctly linking `father_id`/`mother_id`/`children_ids` both directions. (3) forcing a death with a single heir produces a correct `SUCCESSION`, closing/opening `RoleTenure` correctly. (4) the debug family-tree dump visually matches the expected shape after several generations.
- **Headless verification:** `tests/test_genealogy.gd` — seeded world-gen, `advance_n_ticks_instant(N)`, assert `GenealogyValidator.trace_to_founder(p)` for every living individual, and parent/child link symmetry across the whole population.

### Phase 3 — Political-system procedural generation + power-dynamics calculator
- **Goal:** replace placeholder ideology with the full confirmed axis system, stand up the root `PoliticalSystem`, and make `PowerCalculator`/`PowerProfile` live and visibly reactive to `WorldState` for all 7 archetypes.
- **Deliverables:** `data_model/political_system.gd, political_system_axes.gd, name_template.gd, power_profile.gd, power_driver.gd`; `systems/political_system_generator.gd, power_calculator.gd, world_state_query.gd`; `data/name_templates/*.tres` and `data/power_profiles/*.tres` for all **7 confirmed archetypes** (Section B table); `WorldGenerator` extended to call `PoliticalSystemGenerator.generate_root()` and assign `PowerProfile`s to Phase 2's orgs.
- **Data model additions:** as above; `Organization.power_score`/`power_drivers` now populated.
- **Key algorithms:** axis drift step (`move_toward(axis.value, worldstate_pull, drift_rate)`); the `PowerCalculator.calculate()` formula (Section B); name-template token resolution; recompute cadence = every `power_recalc_epoch_ticks` (e.g. 10 ticks).
- **UI additions:** `DebugSimPanel` extended with a live table of every org's `power_score`, top driver, and generated `display_name`/`description`.
- **Definition of done:** (1) the root `PoliticalSystem` has a plausible generated name/description matching its starting axes (e.g. the confirmed worked example: *"守旧的な世襲専制、イデオロギー:軍国主義・鎖国"*). (2) driving `global_monster_threat_level` up via the debug slider raises `monster_hunters_guild`'s (and, more slowly, `mage_guild`'s) `power_score` within one or two epochs while unrelated orgs' scores stay flat — proof the per-archetype wiring is genuinely selective. (3) triggering a disaster raises `temple_faction`'s score over the following epochs. (4) authoring one brand-new `PowerProfile` `.tres` with zero GDScript changes scores correctly when assigned to a test org.
- **Headless verification:** `tests/test_power_calculator.gd` (hand-computed expected value against a fixture); `tests/test_name_generator.gd` (never empty, deterministic for a fixed seed).

### Phase 4 — Schism/branching + succession rule engine
- **Goal:** make the Section C rule system live so organizations/lines of succession branch and resolve disputes autonomously over a long fast-forwarded run, with every branch satisfying root-traceability.
- **Deliverables:** `data_model/trigger_rule.gd, rule_condition.gd, schism_rule.gd, succession_rule.gd`; `systems/rule_registry.gd, rule_condition_evaluator.gd, schism_resolver.gd, succession_resolver.gd`; `autoload/rules_engine.gd`; `data/rules/*.tres` covering the four Section C worked examples; `HistoryEvent.EventType` usage extended to fully exercise `SCHISM/SUCCESSION/POWER_TRANSFER/IDEOLOGY_SHIFT/CONFLICT_DECLARED/CONFLICT_RESOLVED`.
- **Data model additions:** `Organization.last_fired_tick`, `branch_depth`, `child_org_ids` now actually exercised (were dormant since Phase 2/3).
- **Key algorithms:** full `RulesEngine.evaluate_tick()` loop; succession-dispute weighted contest; schism member/resource split via `inherited_member_fraction_range` sampling; the "defeat → legitimacy hit → generic low-legitimacy rule fires" reuse chain.
- **UI additions:** `DebugSimPanel` extended with a scrolling "recent chronicle events" feed for visibility during long fast-forward runs.
- **Definition of done:** (1) fast-forwarding a fresh seeded game via the instant-advance debug shortcut until at least one `SCHISM` appears; inspect the new org's `parent_org_id`/`origin_event_id` and confirm they point at a real existing parent/event. (2) forcing a leader death with 2+ living heirs produces either a clean `SUCCESSION` or a `SUCCESSION`+`SCHISM` pair, fully chronicled. (3) authoring one new `TriggerRule` `.tres` with zero GDScript changes fires correctly under the right conditions.
- **Headless verification:** the highest-value target for Section H's invariant harness — `tests/test_lineage_invariants.gd`: seeded `advance_n_ticks_instant(50000)`, then for every `Organization` assert the `parent_org_id` walk terminates (cycle-guarded) at exactly one `""`-rooted org per `kind`; same check for every individual's `father_id`/`mother_id` chain.

### Phase 5 — Player god-power layer (resources/disasters/events)
- **Goal:** replace the Phase 1 debug sliders with the real `GodPowerAPI` boundary and full disaster system.
- **Deliverables:** `autoload/god_power_api.gd`; `data_model/disaster_definition.gd, disaster_instance.gd`; `data/disasters/*.tres` (the 7 disasters from Section D); `GameState.step_resources()` extended to apply/expire `active_disasters`; `HistoryEvent.EventType` usage for `DISASTER_OCCURRED`/`RESOURCE_SHOCK` with real payload + pre-rendered `description`.
- **Data model additions:** `WorldState.active_disasters` (stubbed since Phase 1, now populated).
- **Key algorithms:** disaster magnitude-over-duration curve application (**reuse `Curve`** again); `plague`'s hook into `Demography`'s death-probability modifier.
- **UI additions:** the real `GodPowerPanel.tscn` (sliders + disaster buttons + confirm popups), retiring the debug sliders as the only way to act on the world (debug panel keeps raw-dump features for QA).
- **Definition of done:** (1) dragging the real ore slider changes `global_ore` trend within the same session. (2) "Trigger Drought" → target/confirm → harvest/food figures dip for the configured duration then recover, with a sensible chronicled `DISASTER_OCCURRED` entry. (3) manual review confirms no script under `res://ui/` calls `HistoryLog.record()` or touches `Organization`/`NotableIndividual` setters directly.
- **Headless verification:** `tests/test_god_power_boundary.gd` — static source scan, fails the build if `HistoryLog.record(`, `.leader_person_id =`, `.power_score =`, or `.ideology.` appear under `res://ui/`; `tests/test_disasters.gd` asserts a triggered `DisasterInstance` applies and correctly expires.

### Phase 6 — Observation UI (map, chronicle, family tree, org tree, power dashboard)
- **Goal:** build the full Section E screen set on the now-complete backend, implementing the large-tree UX mechanisms (focus mode, collapsing, search).
- **Deliverables:** `ui/screens/WorldMapView.tscn` (+`SettlementDetailPanel.tscn`), `ChronicleTimeline.tscn` (+ lazy segment load), `ui/lineage/LineageGraphView.tscn` + both data sources, thin `GenealogyTreeView.tscn`/`OrgLineageView.tscn` wrappers, `PowerDashboard.tscn`, `ui/main/Main.tscn` + `screen_manager.gd` (nav shell), `systems/name_index.gd`.
- **Data model additions:** none — pure presentation over Phases 1–5's data.
- **Key algorithms:** focus-mode BFS from the focused node up to a configurable ancestor/descendant depth; collapse/expand session state (not persisted); substring/fuzzy name search over the prebuilt index; lazy segment-load trigger near scroll boundary.
- **UI additions:** this phase *is* the UI addition — all six screens + navigation shell.
- **Definition of done:** (1) navigate all six screens without errors. (2) genealogy search re-centers focus mode on a known descendant, showing ancestors up to the founder. (3) "Jump to Founder" works from any focus depth. (4) on a long fast-forwarded save with several schisms (reuse Phase 4's stress test), collapsing/expanding an Org Tree branch changes visible node count correctly, and every visible node traces to the single root for its kind. (5) Power Dashboard's driver breakdown matches Phase 3's debug numbers. (6) on a physical device, touch targets are comfortable one-handed and pinch-zoom/pan work on the map and both graph views.
- **Headless verification:** mostly manual (visual/UX-heavy), but data adapters are unit-testable: `tests/test_lineage_data_source.gd` checks `get_children()` against known fixtures for both adapters.

### Phase 7 — Android build hardening / performance / polish
- **Goal:** take the feature-complete game to a well-behaved release build — non-functional quality, not new gameplay systems.
- **Deliverables:** an on-device profiling pass (Godot's Debugger/Profiler via remote debug); tuning of `power_recalc_epoch_ticks`, `RulesEngine` throttling, `GraphEdit` node instancing based on measured bottlenecks; full lifecycle handling (`NOTIFICATION_APPLICATION_RESUMED` catch-up, building on Phase 1's pulled-forward autosave); final `export_presets.cfg` hardening (icons/splash, target SDK re-verified against Play's *current* requirement — see Section G); release keystore finalized and secured outside the repo; a permissions audit (this game needs no camera/mic/location/network permission — confirm the export preset requests nothing beyond engine defaults, e.g. checking/removing `INTERNET` if genuinely unused).
- **Data model additions:** a reserved `SaveCodec` schema-version-bump/migration slot, if hardening surfaces a breaking field change.
- **Key algorithms:** `Engine.max_fps`/`OS.low_processor_usage_mode` tuning for battery (cap render FPS — this is a low-action-rate sim — never throttle `SimClock`'s real-time basis); compaction cadence re-tuned against real soak-test save sizes.
- **UI additions:** polish only — loading spinners, empty-state messaging, a settings screen (catch-up-on-resume toggle, tick rate). Sound is explicitly unscoped by this design.
- **Definition of done:** (1) a multi-thousand-tick soak-test save loads in an acceptably short time on a real mid-range device (concrete target: under ~3s, validated on-device). (2) backgrounding/returning after a delay, including force-close while backgrounded, never crashes or corrupts the save. (3) on-device profiling shows no core pegged at 100% while idle/paused. (4) `godot --headless --export-release "Android" build/keizai-release.apk` installs cleanly on a clean device.
- **Headless verification:** export exit-code check; a final re-run of the **entire** Section H invariant suite at a larger tick count (e.g. 200,000+) as a release gate — this specifically catches a performance-tuning change accidentally breaking a correctness assumption Phase 4's rule engine relied on running every tick.

---

## G. Android Export Specifics

- **Backgrounding:** Godot Android apps stop rendering/processing when backgrounded by default — rely on this rather than a foreground service/wake-lock; there is no background-simulation feature (matches RimWorld/WorldBox precedent). `NOTIFICATION_APPLICATION_PAUSED` triggers an immediate autosave since a backgrounded app can be killed without a graceful-quit signal.
- **Battery:** cap `Engine.max_fps` (e.g. 30); consider `OS.low_processor_usage_mode = true` on menu-heavy screens.
- **Save growth:** addressed in Section A; segments are additionally gzip-compressed given mobile storage constraints and Android auto-backup size ceilings.
- **Min/target API level:** **min SDK 24** (Android 7.0) as a pragmatic floor. **Target SDK must be re-verified against Google Play's current requirement at each real export, not fixed at project start** — Play's target-API requirement moves roughly annually; Phase 7's DoD explicitly includes re-checking it at actual submission time rather than trusting a number written during planning.
- **Touch/screen adaptation:** `content_scale_mode = canvas_items` with `content_scale_aspect = expand` (favored over `viewport` for a `Control`-heavy app, so containers reflow across Android's aspect-ratio range instead of letterboxing); portrait-primary default (overridable per-screen); 48dp-equivalent minimum touch targets; safe-area insets via `DisplayServer.get_display_safe_area()`.
- **Export pipeline setup (Phase 0):** Android SDK command-line tools + a platform image matching the target API, OpenJDK 17, Godot's Android export templates installed via *Editor → Manage Export Templates* **matching the exact Godot version** (version mismatch is the most common export failure), Editor Settings → Export → Android pointed at SDK/JDK paths, an export preset with package name/orientation/icons, the auto-generated debug keystore for iterative testing, and a **separately generated** release keystore (`keytool -genkeypair -v -keystore release.keystore -alias keizai -keyalg RSA -keysize 2048 -validity 10000`) referenced via Editor Settings globally — never committed to version control. Losing this keystore means losing the ability to update the same Play listing, so back it up securely starting in Phase 0 even though it's only used for real in Phase 7.

---

## H. Testing & Verification Strategy

- **Seeded RNG via named sub-streams.** `RngService` (autoload) exposes named streams, each its own `RandomNumberGenerator` deterministically seeded from `world_seed + stream_name.hash()` (e.g. `RngService.stream(&"demography")`, `&"rules"`, `&"naming"`) — not one shared stream, because RNG consumers are added incrementally phase-by-phase, and a shared stream would make an old save's future draws sensitive to unrelated code added in a later phase. Every stochastic decision draws from a named stream, never ad hoc `randi()`. Each stream's `state` (not just `seed`) is persisted in the snapshot so a loaded game continues its exact sequence.
- **Headless fast-forward + assertions.** Standardize on **GUT** (`res://addons/gut/`), invoked via `godot --headless -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit`. `tests/sim_test_harness.gd` exposes `advance_n_ticks_instant(n)` (Section A), making 50,000+-tick invariant runs take seconds of CPU time.
- **Concrete invariant checks** (the automated release-gate suite, introduced incrementally per phase, run in full at Phase 4 and Phase 7):
  1. **Organization lineage: acyclic *and* single-root.** Walk `parent_org_id` with a visited-set cycle guard for every org; assert termination at the **same** `""`-parent org per `kind` — stronger than mere acyclicity (a disconnected multi-root forest would pass a naive cycle check but fail this game's actual requirement).
  2. **Individual ancestry terminates at founder generation.** Walk `father_id`/`mother_id` for every individual; assert termination at `""` or `is_founder_generation == true`, bounded depth, no cycles.
  3. **HistoryEvent referential integrity.** Every non-null `origin_event_id`/`related_person_ids`/`subject_org_id`/`subject_person_id` resolves to an entity that exists or existed — run specifically against `history/backbone.jsonl` to validate compaction never silently dropped a lineage-critical reference.
  4. **Power score bounds/sanity.** Every `power_score` stays within `[0, profile.max_score]`; `power_drivers` values sum to (approximately) the pre-clamp score.
  5. **Save/load round-trip equality.** Serialize a live `GameState`, deserialize, deep-compare field-by-field.
  6. **Determinism.** Run the same seed for N ticks twice in-process; assert the final `GameState` dump is byte-identical.
  7. **God-power API boundary** (Phase 5's static source-scan guard).
- **Manual vs. automated split.** Invariants 1–7 are fully headless-automatable and should run routinely. What stays manual is the subjective layer — does generated flavor text read well, does `GraphEdit` stay legible at scale, does touch UX feel good on-device, does performance feel smooth — matching each phase's own DoD split above.

---

## Critical Files (first created in, and defining for, the phases noted)

- `res://autoload/history_log.gd` (Phase 1) — the event-sourcing funnel every state mutation passes through; gets the traceability guarantee right or wrong for the whole project.
- `res://data_model/history_event.gd` (Phase 1) — the log-entry schema (`origin_event_id`/`parent_org_id` chain) the "always traceable to root" requirement is built on.
- `res://data_model/organization.gd` (Phase 2) — the shared base for Guild/House/Faction/PoliticalSystem; `parent_org_id`/`branch_depth`/`ideology` here make the schism/power/naming systems generic instead of per-kind special cases.
- `res://autoload/sim_clock.gd` (Phase 1) — the tick-loop accumulator decoupling simulation from frame rate and enabling both real-time play and instant headless fast-forward.
- `res://systems/power_calculator.gd` + `res://data_model/power_profile.gd` (Phase 3) — the data-driven scoring mechanism letting new archetypes plug into world-state without engine changes.
- `res://data_model/political_system_axes.gd` + `res://systems/political_system_generator.gd` (Phase 3) — the confirmed compositional political-system generator.
- `res://autoload/rules_engine.gd` + `res://data_model/trigger_rule.gd` (Phase 4) — the data-driven schism/succession engine.
- `res://autoload/god_power_api.gd` (Phase 5) — the sole player-facing mutation boundary; must never gain a political setter.

Godot built-ins to reuse rather than reinvent (referenced throughout): `Curve` (nonlinear driver/age/disaster-magnitude remapping), `GraphEdit`/`GraphNode` (both tree UIs), `RandomNumberGenerator` with persisted `.state` (deterministic named streams), `FileAccess.open_compressed(..., COMPRESSION_GZIP)` (history segments), `Resource.duplicate(true)` (deep-copying ideology axes on branch), `DisplayServer.get_display_safe_area()` (touch layout), `NOTIFICATION_APPLICATION_PAUSED`/`_RESUMED` (lifecycle/autosave).

---

## How to Verify End-to-End

Each phase's own "Definition of done" (Section F) is the primary verification unit — every phase must pass its manual checklist and its headless tests (once GUT exists from Phase 1 onward) before the next phase begins. Beyond per-phase checks:

1. **Full-run smoke test (after Phase 4):** fresh seeded game → `advance_n_ticks_instant(50000)` in the Godot editor's remote debugger or a debug button → run the full Section H invariant suite → expect zero failures, and expect to see at least one `SCHISM` and one contested `SUCCESSION` in the chronicle.
2. **Full observation loop (after Phase 6):** play manually for several in-game "years" at 2x/4x speed, occasionally pausing to (a) trigger a disaster from `GodPowerPanel`, (b) confirm the thematically-linked archetype's power rises in `PowerDashboard` within a couple epochs, (c) find the resulting chronicle entry in `ChronicleTimeline`, (d) if a schism resulted, confirm the new branch is visible and correctly rooted in `OrgLineageView`.
3. **Release gate (Phase 7):** `godot --headless --export-release "Android" build/keizai-release.apk` exits 0; install on a real device from a clean state; full Section H invariant suite passes at 200,000+ ticks; soak-test save load time meets the ~3s target.
4. **Regression safety net throughout:** run `godot --headless -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit` after every phase's changes before moving on — this is cheap once GUT exists (Phase 1+) and is what keeps an 8-phase incremental build from silently regressing earlier phases' guarantees (especially the lineage invariants, which are easy to break unnoticed while iterating on rule content in Phase 4 and beyond).

---

## Where the implementation diverged from this plan

The plan above is kept as written for the record. These are the places the build
deliberately went another way, and why.

**Specialised institutions are invented, not seeded.** The plan listed seven
archetypes as the starting roster. The implementation starts with *four* root
organizations — one guild, one house, one faction, one political system — and
lets the monster-hunting order, artisan and merchant guilds, mage circle, temple
and farmers' movement appear later, as branches, when world conditions call for
them (`data/rules/specialize_*.tres`). This satisfies "最初の本流は一つ" literally
rather than approximately, and it turns the roster into the thing the game is
actually about: the society inventing what it needs. Their power profiles are
unchanged from the plan.

**One `Organization` class instead of four subclasses.** GDScript cannot let a
base class construct its own subclasses without a cyclic `class_name`
dependency, which would have meant a separate factory file purely to work around
the language. Since every system handles the four kinds uniformly — the same
lineage walk, the same power calculator, the same schism rules — a `kind`
discriminator with six kind-specific fields serves the design's actual goal
better than the subclass hierarchy would have.

**A small custom test runner instead of GUT.** What the plan actually required
was headless fast-forward plus invariant assertions plus an exit code. That is
about a hundred lines (`tests/spec.gd`, `tests/test_runner.gd`), and it avoids
vendoring a large addon whose doubles, stubs and editor panel this project never
uses. The invariant suite itself is as specified, and larger: 22,000 checks.

**Lineage trees are drawn directly rather than with `GraphEdit`.** These are
trees, not general graphs, and they are read on a phone. A layered layout with
its own touch handling gave a far more legible result than `GraphEdit`'s
editor-flavoured nodes, and focus mode, collapsing and search all needed custom
behaviour regardless. In the whole-tree view the four root trees stack
vertically, because side by side they do not fit a portrait screen.

**Save history is buffered in memory and written in segments on save**, rather
than appended continuously. The guarantees are the same — segmented, compressed,
with an uncompactable lineage backbone — but nothing in the game runs the
compaction, so the buffer is not bounded: everybody who ever lived and every
event stay in memory and in the save. Note the segment files use Godot's own
compressed container (deflate), so they are not readable by `gunzip`; the
extension is `.jsonl.z` rather than the plan's `.jsonl.gz` to avoid implying
otherwise.

**Balance work the plan could not anticipate.** Playtesting through the
diagnostic tool surfaced several problems that needed model changes, not tuning:
monsters could be driven to exactly zero and never return (multiplicative growth
from nothing), so a small additive baseline spawn was added; unrest accumulated
rather than tracking conditions, so it pinned at maximum and never recovered;
organizations only ever lost members at a schism, so the world decayed into
five-member remnants, and membership now follows influence and population;
ideological schisms repeated forever because the split never resolved the drift
that caused it, so a parent now re-baselines its ideology after one; and a
single well-connected claimant could end up ruling several rival states at once,
so nobody may now hold two seats of the same kind.

**Not verified: the APK on a real device.** Both APKs build and their signatures
verify (debug 32MB, release 30MB, arm64-v8a, no permissions requested, min SDK
24 / target SDK 36), and every screen was rendered and inspected under a virtual
display. But no Android device or emulator was available, so touch feel, pinch
gestures, resume-from-background and on-device load times remain unchecked.

---

## Second iteration: houses as the substrate

A round of changes after the first build, in response to the parts of the world
that did not yet mean anything.

**People come only from houses.** Previously, when a guild needed a master and
nobody suitable was alive, one was invented — flagged founding-generation so the
ancestry walk still terminated. That kept the invariant but hollowed out the
family tree: half the cast had no relations. Now the world begins with one house
per region and *nothing* creates a person afterwards. Every guild master, every
monarch, is somebody's child. A house that stops producing heirs dies out, and
what it held is taken over by whoever is standing.

This made the demographic model load-bearing in a way it had not been, and three
things had to change before the world could survive its own history: widows could
never remarry, which alone was enough to extinguish the entire notable population
within four centuries; the crowding cap only ever pushed fertility down, so a bad
century had no recovery; and famine reached the great houses as hard as it
reached the fields. Marriage after widowhood, a fertility floor that rises as the
houses thin, and a ceiling on how far catastrophe can raise notable mortality
between them keep the cast stable around fifty to a hundred and fifty people
without anyone being conjured up.

**A surname is a house's name, not a person's.** `given_name` is stored;
`family_name` mirrors whichever house the person currently belongs to. A bride
joins her husband's house and takes its name — unless she heads a house herself,
in which case he marries in, which is how a house with no sons survives. A cadet
branch takes its founder's line with it, and they take the new name, so a 分家 is
legible in the family tree without reading the edges. Renaming a house renames
every living member.

**Regions have industry.** Each has one of mining, forestry, farming, trade or
frontier work, which bends what it produces and decides which guild has a claim
there — a mining valley lifts the artisans and ignores the farmers. Since
production is now lopsided, the realm shares food between the regions it governs;
without that, any region whose industry is not food starves to the floor and
stays there, which is eight unrelated villages rather than a country.

**The form of government is derived, not set.** Factions and political systems
were each legible on their own but did not add up to anything. Now the balance
between houses, guilds and factions is read every epoch against the forms in
`data/polity_forms/` and produces one: a dominant temple faction makes a
theocracy, a merchants' guild with an assembly makes a merchant republic, houses
holding their own land make a feudal kingdom. The form decides what the head of
state is called and what a house head holding a region is called — count,
high priest, mayor. Nobody declares any of it; the country simply becomes
something else, and the chronicle notes that it has.

**Houses regard each other.** Standing between two houses is recomputed from
what is currently true rather than accumulated: marriage ties and shared blood
draw them together, a contested office or a widening gap in ideals pushes them
apart, and the house wearing the crown is resented by the ones that are not.
Because it is read rather than remembered, a feud ends when its cause does. This
also required giving each institution a fixed character of its own — derived from
its identity, so it survives save and reload — since pulled only by world
conditions every house drifted to the same position and none of them ever found
anything to disagree about.

**Naming is the player's, and is not a god power.** `NamingService` is separate
from `GodPowerAPI` on purpose: naming a place changes no number and shifts no
outcome, so it does not belong behind the boundary that keeps the player out of
politics. That boundary is unchanged and still checked mechanically.

---

## Third iteration: the wiring between the elements

The four kinds of institution each worked and none of them touched. A guild
could double its influence without the crown noticing; a faction was an opinion
with no constituency; a political system drifted through adjectives without ever
becoming a different kind of thing. This round is almost entirely about the
links, plus the two consequences that only became possible once the links
existed.

**Everything horizontal is derived, none of it is stored as sentiment.**
`SocialTies.refresh_all()` runs once an epoch and reads four relations off
things that are already true:

- *A family owning an office.* One sweep over everyone who ever held a post
  totals, per body, how long each house has held it. Past a share of its whole
  recorded history the office is that house's — and then the office starts to
  admit it, drifting toward hereditary legitimacy, which makes the next
  succession draw from the same house again. When the family dies out the hold
  releases and the seat goes back to being argued over. This loop is the answer
  to 世襲制／実力制／協議制: they are not settings, they are what a body's history
  has made of it.
- *A support base.* Which houses and guilds stand behind a faction, from
  ideological distance, offices held, a shared patron family, and whether the
  land a house holds is ground the faction speaks for.
- *A chamber.* Seats divided among the factions by influence and by how much of
  the realm leans their way, allocated by largest remainder with ties broken on
  org id so a replay divides the room the same way. The chamber's size comes
  from the form of government, so a country that becomes a republic grows a room
  to argue in.
- *Leaning land.* Each region is with somebody, from its industry, its ruling
  house's allegiances, and its dominant guild's.

**家格.** `HouseRank` gives every house a tier from its land, standing, the crown
and its age — capped by a quota, because a peerage is comparative and a country
with eight dukes has none. What makes it worth having is that its *weight* is
not constant: `PolityForm.rank_weight` says how much a form of government cares,
`PowerProfile.rank_sensitivity` says how much a kind of body cares, and the two
multiply. Under a feudal crown a name decides successions, wins vacant counties
and is the title its holder is addressed by; under a popular assembly the same
name is worth almost nothing, and a hunters' lodge never cared either way.

**Regimes can now be taken.** Ideology drifted but institutions did not, so the
crown survived everything. `RegimeShift` measures who is actually holding the
country up — a bloc with two seats in five, an estate of guilds outweighing the
throne, or a population angry enough that neither matters — and drains the
regime's legitimacy while that lasts. When a challenger's hold exceeds what is
left of the regime's standing, the discrete facts change hands: legitimacy basis
and decision structure are rewritten in the winner's image, the country's ideals
are dragged most of the way to theirs, and unless the new order still runs on
blood the sitting ruler is deposed and the seat refilled next tick under the new
rules. Those two fields are institutional facts rather than continuous values,
so unlike the drifting axes they change through `HistoryLog.record()` and
nowhere else.

**Crises produce politics nobody had tried.** Schism rules gained a `radicalism`
scale and the ability to set the branch's own legitimacy basis and decision
structure. An ordinary split is a disagreement about degree and inherits nearly
everything; a radical one keeps the lineage and little else. Five archetypes are
authored against extreme conditions — levellers out of famine and anger,
millenarians out of unending calamity, a junta out of an existential threat,
free cities out of wealth the crown cannot tax, technocrats where craft and
magic outrun tradition. Two ceilings keep this legible rather than noisy: a
society carries at most three bodies of any one archetype, so whichever
archetype the world currently rewards cannot split into seven variations of
itself, and a branch introducing a kind of institution the world does not yet
have may exceed the per-kind ceiling, because a society always has room for
something it has never had before.

**One family tree instead of eight.** The old view drew a tree per founding
couple. Since houses only meet by marriage, everyone who married out appeared
twice — once beside their partner and once at the head of their own line — and
the marriage joining the two families read as a coincidence of surnames. The
family view is now laid out by generation: households (a person, or a married
pair) are placed on a row, each person appears exactly once, and the marriage
lines are what hold the houses together. Rows come from birth date rather than
depth of descent, because people marry across generations and counting descent
inflates to fifty-odd rows over four centuries; a relaxation pass then pushes
any household below its parents, so the ordering stays true. Ordering within a
row is a few barycentre sweeps, and placement recentres each row on its own
centre of gravity after resolving overlaps — without that, resolving overlaps
rightward walks the chart wider on every sweep. Organization lineages are
genuinely forests and keep the old layout.

---

## Fourth iteration: rank, faith, and reasons

Five additions and one correction, all of them about the same thing: the world
had institutions and people but very little society between them.

**A rank between the people and the nobility.** Each founding house is attached
three retainer families — not commoners, not nobles, holding no county in their
own name and unable to marry into the families they serve except with
difficulty. The gap is the whole design: a retainer house has somewhere to go,
and `Retainers` gives it three roads. It can revolt, when loyalty is gone and
its standing has caught up with its liege's. It can inherit, when so much of the
liege's living blood is its own that nobody left is loyal enough to mind. Or it
can be raised, when a noble house that has just taken the state strips a rival
and rewards its own. All three run through `HistoryLog.record()`, because the
rank of a house is a discrete fact like a leadership rather than a value that
drifts, and the fall is recorded with the rise: a stripped house is lowered into
the service of the family that beat it rather than destroyed.

Loyalty is read, not accumulated: marriage ties to the liege, land granted, how
far apart their ideals have drifted, and whether the liege has climbed while its
retainers stayed where they were.

Crossing the rank line had to be a refusal rather than a preference. Weighting
it down was not enough — when every partner available to a noble is a retainer,
a weighted draw still picks one with certainty, and the line got crossed in a
fifth of all marriages. `Retainers.rank_allows()` refuses the match outright most
of the time, and opens up precisely when a house has fallen out with every equal
it has. A match made anyway is usually a scandal rather than a policy, and
`HousePartition.try_elopement()` casts the couple out as a new house one rank
below — unless the family had nowhere else to look, in which case they made the
match on purpose and keep it.

**Faith, starting from nothing organized.** The world opens on an animism with
no priests and no seat to fill, which is the root of its own lineage and never
entirely goes away. Organized faiths derive from it through the same schism
machinery as guilds and factions; what makes them faiths is what happens next.
Every region holds one, regions drift toward whichever faith answers the life
being lived there, a house keeps the faith of its own seat, and a house carries
that faith to every other region it holds. That loop is what lets a revelation
get out of the valley it was born in. Two details were load-bearing: a newborn
faith is given the ground it arose in, because a body with no members dissolves
the same epoch it is founded; and a faith is not driven out of the last place
that holds it for anything less than a rout.

**A character per house.** Priests, soldiers, courtiers, scholars, merchants,
farmers. Settled at founding from the trade of the ground the family sits on,
then re-read from what its members actually do — put your sons in temples for a
century and you are a clerical house whatever you started as. It pays two ways:
a body led by somebody out of a house of scholars argues itself apart far more
readily, and a form of government standing on the houses that suit it is better
held up than the same form standing on houses that would rather it left.

**Reasons families split.** Cadet branches used to appear because conditions
held and a die came up short, which produced branches and no stories.
`HousePartition` adds three quarrels a reader would recognise: an heir not up to
it whose abler sibling will not serve them, a head dying with only children to
follow him, and a marriage the family will not have. Each writes its own
sentence and its own kind of branch.

**The roll of leaders.** Nothing is stored for it. The tenures already sit on
the people; `GameState.leader_roll()` reads them back, and a body gets a memory
of everyone who has run it.

**The correction: the family chart was unreadable.** One chart holding every
person who ever lived is a thousand boxes wide, and most of those boxes are
people who married in and are already represented by the household they joined.
The default view is now the spine — the line of house heads, generation by
generation, with nobody who married in — and tapping any of them opens their
full lineage. A toggle restores the complete chart, which is still one seamless
graph with everyone drawn exactly once. Because the spine skips the generations
in between, descent lines run to the nearest ancestor who is actually drawn
rather than to a parent who is not, so the chain stays connected instead of
falling into fragments; the same rule improves focus mode, where a parent
outside the focus used to mean no line at all.

Two ceilings had to be corrected for a world of thirty-two families. Houses
needed their own, far higher than the ceiling for guilds: capping them at seven
made extinction a one-way ratchet, since no cadet branch could form to replace a
line that had died out, and the world ground down to exactly the cap. And the
per-archetype cap, which exists so a world does not fill with seven lookalike
guilds, must not apply to houses at all — every family in the world shares one
archetype, so it would have forbidden the second family outright.

---

## Fifth iteration: how a family quarrel ends

A contested succession had one outcome — a die roll, and either a cadet branch
or nothing. That is the wrong shape for the commonest crisis in the game, and it
was the only shape a minority could take, so a head dying with young children
always cost the family a branch.

**Three severities.** `SuccessionResolver` now settles a dispute by heat: how
close the contest was, whether the loser is the sort to make something of it,
what the seat is worth, and whether the succession went sideways over the late
head's own children. Below the first threshold the loser stands down — 隠居 —
and is never put forward for that seat again, though they may still hold office
elsewhere. Above it they leave and found a house. Above the second they are cut
off entirely: barred from every seat anywhere, and their line barred from the
house they were cut out of.

Two details make it read honestly. A departure is only announced if the world
has room for the house it implies, so `SchismResolver.has_room_for_branch()` is
checked *before* the event is written rather than the chronicle recording a
storming-off that the ceiling silently prevented. And the whole outcome is
folded into the one succession event rather than emitted as three, because it is
one thing that happened; standing down and being disinherited are discrete facts
about a person, like a leadership, so they go through the record and change
nowhere else.

**The households below take sides.** At the sharper two severities each retainer
family of the disputing house comes out for a claimant, chosen from blood
already shared, what it believes, and how it has been treated — derived rather
than rolled, so the same world settles the same way twice. Backing the winner
earns favour; backing the loser loses it. The chronicle names them, because
whose side a family took is what its own standing then rests on.

**A ladder below the peerage.** 従士 / 下級騎士 / 騎士 / 準男爵, read off that
favour rather than held by birth, and decaying, so a title won in one
generation's quarrel is gone two later. Both ladders are read through one
`HouseRank.precedence()` — 従士 at 0, 準男爵 at 1.5, 男爵 at 4, 公爵 at 8 — so
everywhere rank counts, a baronet counts for something and never for as much as
the lowest baron, without every caller knowing two tables.

**Two things that were simply wrong.** The minority check ran for every house on
the same tick, so whenever its conditions were generally true five families had
the same crisis in the same season; the periodic house checks are now staggered
by house. And the chronicle drowned: three retainer families under each of eight
houses generate most of the births, marriages and deaths in the world, and the
fall of a regime sat between two births in a knight's household. Those get their
own filter rather than being thrown away.

---

## Sixth iteration: most successions are not quarrels

Three corrections, all of them about the same thing: the world was louder than
it should have been, and quieter than it should have been about why.

**Inheritance is the default again.** A contested succession ran a weighted draw
whenever there was more than one candidate, and since almost every household
with two grown children has more than one candidate, almost every succession was
a quarrel. Now an inherited seat goes to the eldest, sons before daughters, and
nobody says anything unless somebody has a reason: the heir is visibly worse
than a sibling, an ambitious rival sees an opening, or the seat is going sideways
over the late head's own children. A body that fills its seats by choosing
somebody is not disputing anything at all, so a guild electing its next master is
recorded as an election and gets no fallout ladder. Four centuries went from
876 quarrels against 692 quiet successions to 290 against 1,148.

**A branch says why it exists.** Nothing new is stored for this: the schism that
founded a cadet house already records what kind of quarrel it was and the
sentence the chronicle printed at the time, so the family screen reads it back.
A house looking at its own branches can see which one left over an unfit heir
and which one over a marriage.

**A screen for where everyone stands.** The lineage screens answer where a
family came from; nothing answered where it stands now. `RelationsView` places
the great houses on the ground they hold, rings each with the families in its
service, and draws the two relationships the world actually runs on — what the
nobility thinks of each other, and how far the households below them can be
trusted. It computes nothing of its own: HouseRelations, Retainers and HouseRank
already hold all of it, and this is a reading rather than a second copy.

---

## Seventh iteration: three ways to read the same record

Nothing new is simulated here. All three changes are about a reader being able
to ask a narrower question than "show me everything".

**A tie you picked out should be the one you can see.** The relations field
draws every strong opinion between the nobility plus a loyalty line for every
household in service, which at forty families is a lot of string. Tapping a
family now lights its own ties and pushes the rest back — back rather than away,
because a relations chart that drops the rest of the world stops being a map of
it, and the shape of the field is half the reading. The lit ties are drawn in a
second pass so a bright line is never crossed out by a dim one laid over it.

**A family's own chart.** The seamless generational chart is the truthful view
and an unreadable one for a single question: four centuries wide, and finding
one family in it means tracing a surname across a hundred boxes.
`HouseGenealogySource` narrows it to one house using nothing new — a person's
surname *is* their house, so membership is already recorded. A bride who married
in is on it under her new name; a daughter who married out is not, because she
belongs to her husband's family now and is on their chart instead. The one
addition is a spouse who kept their own house — a woman who heads hers, or the
man who married into it — since they never joined but the marriage did, and a
household drawn with one half missing is not a household.

**One person's own chart, from the source.** Held rather than tapped, because a
phone has one finger and no second mouse button, and the tree already spends the
tap on selection. What it draws is the subject's line of descent all the way
back to the source, with every generation of that line shown beside its own
brothers and sisters: siblings next to the subject, aunts and uncles next to the
parents, great-aunts next to the grandparents. What it never draws is the
generation after those — following a cousin's children is how a chart of one
person turns back into the family tree it was opened from.

Its rows mean something different from the whole chart's. There, a row is a band
of time, which is right when the subject is the world; here a row is a remove
from the source of this one line, so a line that married across the generations
doesn't leave an empty row in the middle of itself. Where two routes disagree —
a family that married back into its own cousins puts one ancestor at two
different removes — the deeper route wins, so the line only ever runs downward.
The scope is settled by a pure function (`LineageGraphView.kin_scope`) rather
than inside the view, which is what lets the suite assert the rule directly:
everybody drawn is on the line, born to it, or married to it, and somebody's
cousin is always left out.

---

## Eighth iteration: granted rank, and what happens afterwards

**A cadet line is a family going out of itself.** Three bugs turned out to be one
bug wearing different hats: a woman who had married into a house could stand for
its headship, could be the loser who walked out with a cadet branch, and — since
a branch takes the founder's household with it — could rename the husband whose
family it actually was. The fix is a fact the world was not keeping: which house
somebody was *born* into, as distinct from the one they belong to now.
`house_org_id` moves when they marry, when a cadet line takes them, when another
family takes them in; `birth_house_org_id` never moves. A first attempt used a
"married in" flag and was wrong in a case that comes up often — a daughter who
married away and came home widowed is still of the blood she was born to, and the
flag said otherwise. Being of a family's blood is now `HouseNaming.is_of_the_blood`:
born to it, or born to a house it is a cadet line of. Everything that asks "may
they inherit this, may they take this name away" asks that.

**The crown stands outside the peerage.** A title is a thing the crown grants; a
crown that granted itself one would be standing in its own order of precedence. So
while a family wears a crown in a realm that runs on blood it holds no county
title at all, outranks every title there is, and vacates a duke's place for
somebody else — one of the things a dynasty actually loses on the way up. Losing
the crown puts the family back in the order like anybody else.

**And it grants and strips.** `Honours` gives the monarchy the one power over the
nobility it ought to have: not armies, but the order of precedence and who stands
where in it. A crown with enemies answers them first and a crown at peace confirms
its friends; the house raised is grateful and the house stripped remembers it for
a reign, both read back through `HouseRelations` as facts rather than as a nudge.
What an honour does *not* do is pin a family in place — the peerage is still read
off what a house holds, so an honour moves it up the order and a house that then
loses everything slides back down regardless.

**A knighthood is worth what the world says it is worth.** The lower ladder is a
liege's to hand out and nobody outside can forbid it, which is the point: the
check on it is not permission but worth. `HouseRank.service_bar_shift` raises the
bar for every household in the world in proportion to how many of them are already
titled, so generosity is self-cancelling; peers resent a family cheapening a coin
they also hold; and a house that has titled its whole household finds none of them
distinguished by it and the loyalty it was buying leaking back out.

**Nobody vanishes.** A chronicle that disinherits somebody and never mentions them
again is a record of an argument, not of a life. `Aftermath` works out where each
of them went, from things the world already knows — who is on good terms with
whom, who has blood in common, what a name is worth: recognised with a line of
their own, married away, taken in, or put out of society altogether, in that order
of preference. The same for households: a family in service whose master has died
out takes the vacant county if it has a claim, otherwise transfers to whichever
great house it has marriage or land in common with, and if the realm has no great
houses left at all, stops being in service and goes back among the people.

**The former king re-elected.** Not a bug, and now not a coincidence either. When
a regime falls the deposed head's tenure closes and the seat is refilled next tick
under the new rules — and since that person is old, well-connected and unoccupied,
the ordinary weighting picked them straight back up. They are now recorded as
having been deposed *from that seat*, and a claim on it is worth an eighth of what
it would otherwise be: not barred, because a country that has just pulled down its
king and cannot govern without him has happened and should be able to happen here,
but rare, and remarked on in its own sentence when it does.

**Two drawing fixes.** Every descent line between two rows used to turn at the same
height, so the horizontal runs of unrelated families lay end to end on one long
line and read as a single connection — a child's parents apparently joined to the
person their child married. Neighbours on a row now take different routes down.
And a second marriage was invisible, because the layout draws at most one partner
beside anybody: the rest are drawn as a dashed link, shown when the chart has
already been narrowed to one person or when somebody is picked out, since forty
families' worth of them at once is a cross-hatch rather than information.

---

## Ninth iteration: faith that costs something, ruptures, and a state that can end

**Faith was an ornament.** It had its own lineage, its own conversion rules and
its own screen, and nothing outside it read any of that. It now runs through the
same joints the other four elements run through — house relations, the support
base, regional unrest, and the claim on the state — with one rule holding all of
it together: everything scales by `Religion.division()`. A world that all prays
the same way has no religious politics, because agreeing is worth nothing when
there is nothing to disagree about. A world that has just split has little else.
That makes a revelation change the character of a century rather than only its
liturgy, and it means the mechanism costs nothing at all in worlds where faith
is not the interesting question.

The strongest of those joints is the smallest: a region set under a family of
another confession does what it is told slowly, which is unrest, which is a claim
on the state. One line in the unrest target, and belief reaches politics without
any system knowing about both.

**Incidents.** Everything here moves by degrees, which is right for almost
everything and wrong for the moments a history is remembered by. Four ruptures —
破門, 暗殺, 王都制圧, 民衆蜂起 — each wanting two or three independent pressures
at once, each resolving in a season, each leaving a different world behind. Their
mechanical consequences go through the ordinary record (a death, a transfer, a
regime falling); the INCIDENT event is the headline they were part of, and it is
never compacted away.

The 事件 screen shows the log and, more usefully, the pressures: how close each
rupture stands and the one thing most in its way. That is the loop the whole game
is supposed to have — the player turns four dials and watches what they were
doing — and it had nowhere to be read before. A calm world produces no incidents
at all, which is not a failure of tuning: if you want to see the kingdom fall, the
conditions are yours to make.

Calibration mattered more than the mechanism. The first version fired
excommunication nine times in two thousand quiet years, because a divided world
with one great house of another confession met the conditions permanently and the
only limit was a cooldown. That is weather, not a rupture. The conditions became
conditions: two thirds of the world rather than half, a rival confession holding
ground of its own rather than one man's opinion, and a faith that can actually
outweigh the family it condemns.

**A state can end.** The regime system changed what a country rested on and left
the same organization standing, so a kingdom that became a republic was the same
kingdom with different adjectives, and the polity lineage never branched. Now the
distinction is drawn where it belongs: a chamber reorganizing itself is the same
country under new arrangements, and a country that stops belonging to a bloodline
and starts belonging to its members is a different country. The second kind founds
a successor recording the fallen state as its parent and taking the whole country
with it, so the lineage screen walks a republic back through the junta to the
kingdom it all started as — and a ruler deposed by any of them carries that
through every state founded out of it.

Two calibrations came out of this. A refounded state is a new organization, so it
started with an empty record of when it last fell and the "not twice in a
lifetime" rule never applied to it: a hard century chain-collapsed into a hundred
and sixty states. The successor now inherits the settlement of the upheaval that
made it. And ending a country is held to a harder bar than amending one, so a
claim strong enough to rearrange the chamber does not automatically declare the
state finished — the pressure keeps building until it clears.

## Tenth iteration: a face for the record

Nine iterations built a world worth watching and then asked the reader to watch
it through lists. Everything in this pass is presentation — not one rule, weight
or event changed, and the boundary test still holds every new screen to reading
the world and never writing it. The aim was narrower than "prettier": every piece
answers a question a player actually has and previously had to dig for.

**The map is a map.** Settlements were dots on a dark field. The land is now a
shader: a Voronoi partition of the continent around the settlements, warped by
a seamless noise texture so borders wander, hatched coastlines, vellum grain, and
each region washed in the colour of whatever the reader asked about — ruling
house, faith, realm, unrest or industry. The view transform is passed as
uniforms rather than by moving the rect, so panning costs nothing and never lags.
On top of it, drawn in vector: roads to the nearest neighbours, terrain marks for
each region's industry, keeps sized by population with the house banner, a crown
on the capital, smoke over a starving town and fire over a rebellious one, and a
ripple where each event lands. Calamities wash over the whole land, because in
the core they are world-wide; the map shows that rather than pretending a god
could aim them.

**Heraldry.** Colours used to be per kind — every house the same brown. Houses,
faiths and realms now get a tincture each, assigned greedily (the least-used
colour among living kin, in id order) so neighbours on the map and siblings on
the tree are told apart, and cached per world so a colour means the same family
for the whole game. The same colour follows a family to the map, the relations
web, the power rows and the family tree, where a person's card carries the
colour of the house they were born into: a chart reads as families, and a
marriage is visibly the join between two colours.

**News comes to the reader.** At four times speed a kingdom can fall between two
glances at the family tree. Events are sorted by how much a history will
remember them: most are nothing, some are headlines (a cadet house, a new faith,
a contested succession, a calamity) that slide in over whatever screen is open,
rate-limited so a burst reads as a sequence; and the ruptures — incidents, a
regime falling, a state refounded — take the whole screen and stop the clock
until read, with a same-season aftermath folded into the same banner. The pause
is a setting, on by default. The chronicle uses the same sorting, so its turning
points stand out as cards against a quiet line per birth, marriage and death,
each with a mark for what kind of thing it was.

**Following a name.** Anything that names somebody can be tapped — a chronicle
entry, a headline — and opens the family tree on them: a person in their own
chart, a new branch in the house tree, an institution in its lineage. Before
this, a reader who saw "X家が分かれた" had to remember the name, switch screens
and search.

**Who is coming, not only who is strongest.** The simulation keeps one power
score per organization, deliberately — a float that changes every epoch is not
history. But "who is rising" is the question a player brings to the power
screen. So the UI keeps its own memory: the shell samples scores each epoch into
a small ring buffer, the power rows draw it as a sparkline, and a real move over
the last ten years is marked ▲/▼. Nothing in the simulation reads it, it is not
saved, and it starts again on a new world or a load.

**The god's panel says what a dial does.** Each dial shows its reading in words
against bands around normal, and which living organizations gain if it is raised
or lowered — read from their power profiles, so it is true by construction and
changes as the world's cast changes. Calamities take two taps, show what they
will do, and show how long a running one has left.

**A title, and three cards.** The game opens on the world drifting under its
name, with a way back into the running history (its year, form of rule and
number of houses beneath) and a way to start another. The first time only, three
cards say the one surprising thing about the game — the god can change the
world and nothing else — and where to look. The shell is hidden beneath the
title so a phone is never painting two maps.

Two lessons. `set_anchors_preset` keeps a control's current rect by adjusting its
offsets, so a control that sets its own anchors in `_ready` after layout ends up
the size it already was — zero; `set_anchors_and_offsets_preset` is the call.
And a chart that is coloured by family needs another channel for office, so
office became a small crown in the card's corner rather than the colour.

**Touch, read once.** The first build on a real phone showed what a desktop
cannot. Android delivers every touch twice — the touch, and a mouse event Godot
makes up from it so buttons work — and the views that listened to both acted
twice: one tap on a calamity card armed it and called it down together, the map
and the trees panned at double the finger's speed and kept panning under a
pinch. Separately, a swipe meant for a list was taken by whatever it started on:
buttons keep their touches by default, so the list never heard the swipe and the
button fired; a slider took the first touch on its track as a new value.

The rules now live in `Touch`: taps are read from the click alone and only if the
finger came up near where it went down; drags and pinches from the touches alone;
and every control inside a scrolling list lets swipes through, so Godot's own
behaviour — a list that starts scrolling cancels the press under the finger —
can work. The scroll dead zone is 20 units, above the tap slop, so a tap that
wobbles neither scrolls nor fails. Dials sit under a grip that turns them only
for a plainly sideways drag and follows the finger from where the dial was. The
map and the trees glide to a stop when let go of while moving, as lists do.
`test_touch` delivers gestures the way the phone does, made-up click first and
then the touch, and fails on the old behaviour.

The game also stopped covering the whole screen: immersive mode is off and so is
edge-to-edge, so Android keeps its status and navigation bars and Godot pads the
game between them, with the bars in the game's own background colour.

## Eleventh iteration: a reason to act

The game was good to watch and gave the watcher nothing to want. The dials could
change everything, and nothing asked the player to change anything in
particular; the calamities were free, so none of them was a decision. This pass
adds a layer above the simulation — the oracle — without touching what the god
may do. The god still changes the world and nothing else. What changed is that
the god now has something to aim at, something to spend, and something to
collect.

**Prophecies (神託).** The god picks one of three futures the world could
plausibly bear out and speaks it, with a deadline: a guild above all others, a
family on the throne, a house dying out, a rupture, a new faith, a regime or a
state falling, the population rising or falling, a ruler living to a given age,
a house raised in rank. Offers are built from the world as it is — real
families, real pressures, incidents only where their cooldowns allow one inside
the deadline — and each carries the current standing and the dials that reach
it, read from the same power profiles the simulation scores with. Event-shaped
prophecies are noticed as the event is recorded; state-shaped ones are judged
each epoch. A fulfilled prophecy is announced like a rupture. A failed one costs
nothing; being wrong is part of learning how a world that decides for itself
actually behaves, which is the game.

**Might (神威).** A point a year, a lump for each fulfilled prophecy, a ceiling
of 150; calamities cost 15 to 45, plague dearest. This turns the seven calamity
cards from buttons into decisions, and ties them to the prophecies: the reward
for reading the world well is the power to push it harder. A setting removes the
cost for those who prefer the sandbox.

**Feats (史録).** Twenty-seven things a history can be remembered for, kept in
`user://annals.cfg` across every world: the first dynasty to fall, each of the
four ruptures, a family that lasts five centuries, a hundred quiet years, a god
who calls nothing down for two hundred. Most cannot be made to happen, only
invited, which is the point — they are reasons to start another world and turn
it differently.

**Eras (時代).** The chronicle reads as a book of fifty-year chapters, each
named from what it was most about — ruptures outweigh splits, splits outweigh
weather, and an age with none of it is a quiet one — with a few lines on who
reigned, who fell, what split off and what struck. The names step through their
variants chapter by chapter so two quiet ages in a row read differently. A
closing chapter is announced in the news.

The oracle is an autoload that listens and reads; it never writes simulation
state, and the boundary spec now scans it and the `game/` layer for the same
forbidden writes as the screens. It draws offers from its own generator, never
the world's named streams, and `test_oracle` checks that asking for prophecies
leaves both the world and its randomness byte-identical. Its state goes into the
save's snapshot; a save from before it existed loads into a fresh oracle. It
costs about four percent of a tick.

Three choices left out on purpose. The top speed stays at 4×: a tick costs
around 18 ms by year 600 on a desktop, and a phone would stutter at twice that.
Prophecies are not written into the chronicle, which records what the world did,
not what the god said. And fulfilment never feeds back into the simulation — no
faith grows because a prophecy came true — because that would be the god
reaching into society by another door.

## Twelfth iteration: a pass for the reader

Eleven iterations added things. This one adds almost nothing to what the game
is and goes over how it is met: what the screen is, what can be reached on it,
what a reader should look at, and what the moments worth waiting for feel like
when they arrive. No rule changed.

**The whole screen, and every control on it.** Two attempts at fitting a phone
had both gone wrong. Hiding the system bars put the game under the cut-out and
the corners. Showing them and letting the system pad the window left strips
that were coloured like the game and dead to the finger. The arrangement that
behaves the same everywhere is the plain modern one: draw edge to edge, let the
bars float over the game, and keep the game's own margins (`SafeArea`). The
backdrop runs under the bars; the status strip, screens and dock sit between
them. Because this cannot be tried on a device from here, the settings carry
two escape hatches — hide the bars entirely, and widen either margin by hand.

The other dead region was the game's own doing. Headlines slid in over the top
of the open screen, which is where every screen keeps its filters, and at four
times speed there is always a headline. They now have a bar of their own above
the dock that covers nothing. `test_reachable` asks the question that would
have caught both: on every screen, in every state it can get to, is each
visible button what a finger put on it would actually hit?

**What is brewing.** The chronicle says what happened and the map says what is;
neither said what was about to be, which is the part a watcher leans forward
for. `Portents` reads it off the present — a spoken prophecy and its deadline,
a rupture gathering, a challenger's hold on the state, an old ruler, a family
down to its last two, a land in unrest, a divided faith — and ranks it. The map
carries a line of it under the chips, the incidents screen lists it, and every
item leads to where it can be watched. It predicts nothing: each line is an
age, a headcount or a pressure the simulation already computes. A god who has
foretold nothing finds the first line is an invitation to.

**The race.** A prophecy used to be a sentence and a countdown. Where the world
offers a number for it — a share of the leader's power, a rupture's pressure, a
headcount — the card now shows how near the world stands beside how much time
is gone, and the news says so once when it draws near and once when time runs
short. Offers show their current standing and one to three stars. The god's
tab carries a gold mark while no future is spoken.

**A second of light.** A prophecy fulfilled, a calamity called down and a
capital falling used to arrive as cards like any other. `FxLayer` gives them
rays, a wash of colour, a jolt; a closing chapter's name crosses the screen
like a film's chapter card. All of it is drawn, decays in a second or three,
and can neither be touched nor hold anything up.

**Arms.** Each house has a shield: the field is the colour it already had, and
the device is that of the founding house its line descends from. A cadet
branch keeps the chevron and changes the colour, so kinship is visible on the
map, the power list, the relations field and the house tree without reading a
name. It is the lineage rule the whole game is built on, made into a picture.

**A legend on every screen.** The same question mark, in the same place, opens
what the open screen's marks mean and how to work it, followed by the three
steps the game turns on. The god's panel, which had grown long, has its four
parts one tap from the top.

Left out on purpose again: sound, which cannot be judged from here; any change
to the dock's seven screens, which are the game's original shape; and feedback
from fulfilment into the world, for the reason given last time.

## Thirteenth iteration: 氏, war, and the people history keeps

Three additions, each meant to make a long history easier to hold in the head
without giving the god anything new to press. The god still touches four dials
and seven calamities; nothing here can be started, won or awarded by hand.

**氏 — where a family came from, on its name.** A surname said which house
somebody belonged to and nothing about where that house came from, so after
three centuries a house tree of forty names was forty unrelated words. Now only
the great houses of the first day found a 氏, named for them, and every family
after carries the 氏 of the house it came out of, for good: ネシ家 founds
ネシ氏, its first servants are ネシ氏カベ家, a cadet line three removes down is
ネシ氏コド家, and its people ネシ氏コド・名. Only the founding house writes
ネシ・名. The house lineage tree still has one root (the invariant every kind
keeps), and that is why 氏 had to be a separate field rather than a walk up
`parent_org_id`: walked up, every founding house but one descends from the
first, and the whole nobility would be one 氏.

Design decisions worth keeping:

- *A pointer, not a copy.* `uji_id` names the founding house; the 氏's text is
  read from that house's name each time. Renaming a founding house renames its
  氏 everywhere, which is the rule the brief asked for and the only one that
  stays consistent with surnames already following houses.
- *Set on the one path.* Every house after the first day is founded through
  `SchismResolver.create_branch`, so that is where it is set, with the record
  filling it from the parent if a founding ever arrives without one.
- *Names composed in one place.* `HouseNaming` builds the full and short forms;
  `NotableIndividual.full_name` is now always the full form, so every sentence
  the chronicle writes from now on carries the 氏 without each writer knowing
  about it. Narrow places (cards) use `short_name` with the 氏 drawn small in
  front. Text already written stays as written — the chronicle is a record of
  what was said at the time.
- *Old saves are migrated from the backbone.* The FOUNDING events keep each
  house's standing and liege at the moment of founding, which identifies the
  great houses of the first day exactly; failing a backbone, they are the first
  houses minted, one per region.
- *Arms follow the 氏.* The crest device used to come from walking up to the
  first founding ancestor, which for the first day's retainers meant a device
  of their own. It now comes from the 氏, so one device is one 氏.

**War.** A change of regime used to take the whole country with it, always.
That is right when the old order has no one left and wrong when half the
country stands by it. `CivilWar.plan_split` reads, at the moment of the fall,
which side each region would take — its lord's standing with the falling
ruler's house (same 氏, friendship, feud) and with the challenger's backers,
the faction it leans to, its faith, its anger, and the old regime's remaining
legitimacy — with a push toward the old order when the change came by force
(a seizure, an uprising, or an assassination in the last ten years). If the
old order keeps enough of the people (27%; 20% after force) and both sides
have two regions, the country splits; otherwise it falls whole exactly as
before.

- *One root still.* The breakaway is founded as a branch of the old state
  (SCHISM `civil_war`), so the polity lineage keeps its single root. A loser is
  dissolved and its regions annexed through ordinary transfers; a peace leaves
  two living states. `GameState._apply_dissolution` now never leaves a region
  answering to a dead state (it falls to the named successor, then the nearest
  living ancestor, then the largest state), and the power-vacuum rule hands a
  lost region only to another state — both had been able to break "every
  region belongs to exactly one living state", which the war tests check.
- *Events for facts, a cache for the state of things.* CONFLICT_DECLARED opens
  a war and CONFLICT_RESOLVED closes it (both now lineage-critical); battles,
  defections, annexation and confiscations are POWER_TRANSFERs carrying the
  war id, and GameState folds them into the war's record. The front,
  exhaustion and strengths are cached on the `WarState` and saved with the
  snapshot.
- *Abstract fighting, concrete ending.* A campaign a year: strength is land and
  people, food, the noble houses and the guilds and factions on each side
  (hunters and juntas count as arms, artisans as arms makers, merchants as
  money), legitimacy, unrest, the monster threat against whoever lacks hunters,
  exhaustion, and an incumbency edge for the old order. The ending is where the
  design spends its effort: attainder for the houses at the centre of the
  losing cause (their land to the winners' leading houses, their rank cut, and
  a house left with nothing put in a victor's service), reduction for the rest,
  pardon for early defectors, honours for the winners; `fortune` on guilds,
  factions and faiths carries their side's result into their power score (and
  through it their seats) and fades over a couple of generations; martial
  bodies that swelled for the war shrink after it; the victors' faith follows
  them into annexed regions; the losing ruler is executed and their state
  ends. A peace freezes the border, and after a truce the two states may fight
  again if one has grown far stronger and their ruling houses are estranged.
- *More than one realm.* `HouseRank.dominant_realm()` had become a quiet
  assumption in many places. Kept where only the main country matters (the
  prophecies, the incidents, the regard the world pays to birth, the crown's
  envy in house relations); generalised where it would stop the second state
  working: every hereditary crown is outside the peerage (`royal_house_ids`),
  every crown grants and strips honours over its own nobility, every state
  keeps its seats and fills its throne, and every capital wears a crown on
  the map. A state at war is not overturned from within, splintered by rules,
  or subject to a capital seizure or uprising until the war ends.

**偉人.** Holding a throne a long time does not make anyone memorable; the
histories keep a few per age. `Greatness` judges six fields — rule, arms,
faith, wealth and craft, change, family — and almost always after the fact:
whether a founded state lasted, whether a family stayed great, whether a faith
took hold. Each recognition is a GREATNESS event (appended last to the enum, so
saved events keep their meaning), lineage-critical, folded into
`GameState.greats`. Reigns are judged the year they are seen to end from a
small record kept on each seat while it lasts (`reign_marks`), and a family's
rise is judged fifty years after the head who achieved it (`great_pending`).

Tuning is where most of the time went. The first criteria produced 16–18
people a millennium, mostly revolutionaries whose new state lasted sixty
years (every refounding qualified) and heads who took a retainer family to the
nobility (common once the vacancy rule exists). What made the list read like a
short history book: a new order must last 130 years; a state that was taken
rather than founded is remembered once, for who took it, not again for whoever
sat in it first; a family must reach a duke's coronet or a crown and still
hold it fifty years on; a faith's founder needs half the world, or three
regions for two centuries; a war's victor must have held the seat for at
least half of it, and a plain victory (not from behind) must have taken six
years. One bug is worth recording: with the founder judged at 120 years and
the taker at 130, the loop skipped a state once its first judgement was made
and the second never happened; each judgement is now made on its own, and
`test_greatness` checks that every state taken and lasting names its taker.

Measured with `tools/Census.tscn` (five seeds a mode, 1,500 years each):


| | quiet (left alone) | eventful (the harness's hard world, repeated) |
|---|---|---|
| wars | 4 in 7,500 years (0.5 per millennium; per world 0–1.3) | 10 in 7,500 years (1.3 per millennium; per world 0–3.3, three of them renewals) |
| how they ended (all 14) | restoration 6, peace 4, revolution 2, reunification 2 | |
| 偉人 | 29 (3.9 per millennium; per world 0.7–5.3) | 41 (5.5 per millennium; per world 3.3–7.3) |
| share of office-holders | 0.05–0.4% | 0.3–0.6% |

By field, over both: change 28, faith 15, rule 10, family 8, arms 6, wealth and
craft 3. The average sits a little under the brief's "about eight a
millennium": the bar was kept where the list still reads like a short world
history rather than raised to hit a number. The quietest world (one
refounding in 1,500 years) remembered a single person; turbulent worlds lean
toward 変革, which is what a turbulent history is about. A tick costs the same
as before within noise (two seeds × 300 quiet years: 10.2 ms before, 10.5
after; 800 eventful years: 20.8 before, 20.4 after).

Left out: notoriety (the brief's optional tyrants and usurpers); a prophecy
about wars ("a civil war will break out", "this side will win") — the oracle's
offers are built from readings that settle within decades, and a war's
probability does not reduce to one honestly; and per-realm regard for birth,
which would make the peerage of a divided country two peerages.

## Fourteenth iteration: offices, grudges, and doctrines

Three more additions, in the order the brief recommended: the seats that make a
family great, the quarrels fought over them, and the doctrines that argue what a
state should be. As before, the god touches four dials and seven calamities and
nothing else; none of this can be appointed, started or written by hand.

**要職 and 家格の根拠 — rank as the sum of grounds anyone can list.** A family's
rank used to be read off land, influence, crown and age, which said *how
strong* a house was and not *why it was great*. Now each state keeps seats
beside its head, chosen by the kind of state it is (`Offices.seats_for`): a
regent (摂政) where the crown is inherited and the ruler is a child, old, or
overshadowed by in-laws; a treasurer everywhere, weightiest where wealth rules;
a marshal; two aides (執政補佐, or 側近 under one ruler); a high priest where the
altar rules; and in war a general (総大将) and a strategist (参謀) for each side.
Who fills a seat is scored the way the state decides things — favour and rank
under one ruler, the chamber's seats in a council or assembly, money in a
plutocracy, faith in a theocracy — with a floor of rank per seat. Three of one
family in a row makes a seat theirs by right (家職); a regency held that way is
摂関政治, and the regent is treated as the power. Hereditary crowns name up to
three heir houses (跡目家) — cadet lines of the royal 氏 first, then in-laws —
and when the blood fails, `SuccessionResolver` crowns the head of the first of
them before any contest is considered. Every 氏 has a chief house (氏の長者).
All of it is OFFICE events applied by `GameState`: appointments, vacancies,
rights, the order of heirs, the chief of a 氏, a commander's merit or blame.

`HouseRank.grounds_of` lists the grounds — present seats, seats held before
("財務官 三代", fading slowly but never to nothing), seats by right, place among
the heirs, in-law of the crown, war merit and blame, chief of the 氏, land,
age, honours as a title, blemishes — and the standing *is* their sum
(`standing_from`), which `test_offices` checks for every house. Because a seat
needs rank and a seat gives rank, great families stay great; the ways up
(war merit, wealth, a regime change, a ruler's favour, marriage) and down
(a fall at court, extinction, defeat, losing a seat by right) are all grounds.

**遺恨 and 政争 — the quarrels a war is too big for.** A grudge is a fact with a
cause, written by `GameState.apply` from the event that caused it (`Grudges`):
the loser of a disputed succession against the winner (the commonest and the
strongest), a family pushed down the order of heirs against those that went
past, a family displaced from a seat, an attainted family against the one given
its land, a family stripped of honours against the crown's house, the
excommunicated against the head of the faith, a family whose head was murdered
against the accused, and the loser of a quarrel at court against the winner.
Each keeps who, against whom, why, since when, and the event ids, so it can be
followed back. Only how much it still burns is computed on reading — about half
in sixty years, a little less again each time the holding house changes head —
so the record is never rewritten because a year went by. A quarrel inside one
family is held by the person who lost it until they, or a descendant, found a
house of their own; the grudge then becomes one house's against another, which
is how a succession lost by a grandfather becomes a grandson's quarrel.

`Intrigue` looks once a year for a family with a grudge and an opening at the
same court — a crown that has lost its grip or is new to it, a seat worth
taking, a house above its own, an ambitious head, a guild, faction or faith both
belong to, a doctrine they disagree about — and, rarely, for plain ambition.
The instigator weighs its own chances before moving, so hopeless attempts are
mostly not made. A quarrel then runs for a few seasons to a few years
(仕掛け → 工作 → 決着), and is settled by eleven separately recorded lines:
rank, offices, closeness to the head of state, allies, the chamber, faith,
money, character, reputation from earlier quarrels, the defender's edge and
luck, weighted by the kind of state (favour counts most under one ruler, allies
and seats in an assembly). The loser is put out of its seat (左遷) — the
winner taking it if it is of the rank — loses its seat by right, its place among
the heirs and its honours (降格), carries a blemish that counts against its rank
and keeps it out of favour at that court for a generation, and in a heavy defeat
its head is made to stand down (隠居). Found out, the instigator suffers the same.
Every outcome leaves grudges, deeper on the losing side, and a grudge feeds back
into relations, a lord's choice of side in a civil war and the chance of going
over, a retainer's loyalty, and the conditions for an assassination.

**思想の系譜 — a lineage of thought apart from states.** `Doctrine` is its own kind
of record (no members, treasury or head): a name, a parent, how it came out of
the parent, its founder and later thinkers with their books and teachers, when
and where it was born, the state it believes in on `PoliticalSystemAxes`' axes
plus what makes rule right and who decides, how it meets change, how finished
it is, how admired and how widely shared, and whether it is rising, underground
or faded. There are none when the world begins. The first comes from a country
loose enough to argue in (`Doctrines.freedom_of`: a council or assembly, a basis
other than blood or the sword, a reforming and trading temper) with towns rich
enough to keep writers, or from a reign long, calm and legitimate enough — or
called great by history — to be written up as a model; from then on every new
doctrine comes out of an existing one: 発展 (carried on), 分派 (split over; a
revision that drifts too far also splits), 反動 (written against the parent),
総合 (two made one, with a second parent), 復興 (one dead sixty years brought
back, once), or 治世から (set down from a reign, naming the state and ruler it
took as its model). Unrest breeds radical doctrines, a long calm conservative
ones, a fallen regime its mourners. `test_lineage_invariants` now checks that
doctrines have exactly one root and every chain reaches it.

States take a doctrine as their creed when a new regime reaches for the nearest
one, when a faction marching under one holds the chamber, or when the ruler
wrote or was taught it; a creed pulls the country's ideals toward its picture a
little every year, adds to the regime's legitimacy when the great families share
that picture and takes from it when they do not, and a faction's doctrine shapes
the regime it brings in. A doctrine is admired when the countries holding it do
well and discredited when they fall; one nobody holds or marches under fades.
A closed regime that cannot stomach one drives its thinkers into exile or jail
and the doctrine abroad or underground. The dominant faith blesses or condemns.
In a civil war the breakaway marches under its claimant's doctrine and lords
side by belief; at court, those who think alike count as allies and those who
do not are easier to move against; history can now remember a doctrine's
founder in a seventh field, 思想.

Design decisions worth keeping:

- *Rank is a list before it is a number.* `grounds_of` returns labelled terms
  and `standing_from` only adds them up, so the screen and the simulation can
  never disagree about why a family stands where it does. Old saves have no
  office records; their grounds are read from what there is, and the seats fill
  within a year of running.
- *Grudges change only through the record.* They are derived inside
  `GameState.apply` from events that already exist (a contested SUCCESSION, an
  OFFICE vacancy or reordering, an estate POWER_TRANSFER, an INCIDENT, an
  assassination DEATH, an INTRIGUE ending), so they need no random draws and no
  new write path, and every one points at its cause. Decay is a reading, not a
  rewrite.
- *What a quarrel costs goes through the systems that own it.* A seat lost is an
  OFFICE vacancy, an honour lost a POWER_TRANSFER, a blemish an OFFICE blemish, a
  head made to stand down an end of tenure that the ordinary succession then
  fills; the INTRIGUE event is the account of the quarrel itself, with its
  breakdown.
- *A doctrine is not an organization.* It would have had to pretend to members,
  a treasury and a head; as its own record it keeps exactly what the brief asks
  and joins the lineage invariant on its own terms.
- *One bug worth recording.* Courts were visited in the order `Array.sort()`
  gave a list of StringNames — which compares where each name lives in memory.
  Within one world that was stable, but after enough worlds had been built and
  freed in one process the order changed and so did history; the determinism
  check in `test_intrigue` (run after five other worlds) caught it. Courts are
  now sorted by name.

Measured with `tools/Census.tscn` (five seeds, 1,000 years each, in each mode):

| | quiet (left alone) | eventful (the harness's hard world, repeated) |
|---|---|---|
| appointments to the great offices, per world | 196–305 | 190–244 |
| average tenure | 17–25 years (regents 2–15) | 13–20 years |
| seats becoming a family's by right / heir orders changed | 122 / 11 | 107 / 22 |
| quarrels at court, per world | 32–40 (3–4 a century) | 18–42 |
| against wars, over all five | 177 against 5 | 149 against 4 |
| how they ended | won 76, found out 58, drawn 43, faded 18 | won 63, found out 37, drawn 49, faded 14 |
| what started them | a disputed succession 77%, ambition alone 21% | a disputed succession 79%, ambition 17%, an assassination 4, an excommunication 1 |
| revenge across three heads / a fall from the very top | 12 / 3 | 13 / 3 |
| doctrines born, per world | 5–12 (mean 8.4), first at 123–333 years | 0–8, first at 261–904 years, one world none |
| alive at once / spacing of revisions | 1.8–3.4 on average, 3–6 at most / 46–56 years | 0–1.2 on average |
| how they were born (quiet) | development 15, schism 12, revival 5, synthesis 3, reaction 1, from a reign 1, roots 5; 12 adoptions as a creed | |
| founders remembered under 思想 | 6 | 2 |

What the top of the peerage rests on, summed over the five highest houses of
each world (quiet): presence 13.0, offices held before 11.9, offices held now
11.1, land 8.7, age 7.3, honours 4.1, heading an organization 3.6, chief of a
氏 2.8, seats by right 2.7, the crown 1.2, blemishes −0.9. The great houses are
the ones that sit in the seats and have sat in them before. A hard world
breeds fewer doctrines because it pushes regimes toward a single ruler and the
sword; that is the brief's "rarely, or never, under despotism".

Two faults the censuses found and that are fixed: a doctrine revised three
times in six years (revisions now wait fifteen years), and a state taking up and
dropping the same creed every year, carried past its own threshold by a
ruler's or faction's backing (a creed is now taken up only well within it, and
not again for twenty years after being let go).

*Cost.* As first written the three systems made a season about 50% dearer
(two seeds × 300 quiet years: 10.0 ms before, 16.0 after). Profiling the tick
by phase showed the new code was mostly paying for old habits: every reading of
a family's precedence asked which families wear crowns, which scanned every
organization in the world; every succession, match and seat asked for a
house's members, which scanned everybody who ever lived; and the yearly seat
appointments weighed every family for every seat even when the sitting holder
was inside the fifteen years in which nobody is weighed against them. Now
`GameState` keeps the active organizations of each kind, each house's members
and the living as indexes rebuilt only when somebody is founded, dissolved,
born, dies or changes house (and filters on reading, so a record marked by hand
still reads true); grudges, sympathies and guild wealth are read once a season;
a seat is only contested when it can change hands; and each court is read once
a year rather than once for every pair of families in it. Results are
unchanged — the census over five seeds and a thousand years is identical before
and after — and a season now costs less than it did before this iteration:
quiet 9.6 ms before, 8.7 after; eventful (two seeds × 800 years) 18.3 before,
14.0 after.

Left out: guilds and faiths as arenas of their own for 政争 — a quarrel is
fought at a state's court, and sharing a guild, faction or faith counts only as
an opening; a demoted family is not moved to a remote estate (左遷 here means
losing the seat); doctrines do not travel with emigrating people, only with
their homes; support is kept per great family and faction, not per town.

## Fifteenth iteration: a history worth staying in

The fourteen iterations before this one made the simulation; this one is for
the person holding the phone. It began with an audit — every screen looked at
at phone size, two 600-year worlds read from the first page to the last, the
tick profiled, and ideas collected — and was then built in waves, each wave
several packages made side by side in separate working trees and merged
afterwards. The god's powers were not widened: four dials, seven calamities and
blessings, and speech. What is new is where the hand can fall (one place), what
speech can stake (an oath), and how much of what the people do can be seen,
followed and remembered.

### First wave: the ground under everything else

**An old world costs what a young one does.** The number of living people is
flat (about 250), but seats, houses and standings were being worked out by
walking everybody who ever lived — 4,917 people by year 1,000. `GameState` now
keeps the living, each house's living members, everyone who ever held a seat or
an office, each seat's holders and the active bodies as indexes beside the
record, in the order of `people` (demography draws its dice in that order and a
house's standing is a floating-point sum in it, so another order would be
another history). They are kept up inside `apply()` and dropped on reset and
load. `HistoryLog.find_event` is a lookup. Measured side by side on seed 42
quiet: years 0–300 went from 9–11 ms a season to about 5, years 700–1,000 from
24 to about 6; the final state and every event, hashed, are equal before and
after at 200, 1,000 and 2,000 years. `tests/specs/test_indexes.gd` checks each
index against the scan it replaced and fails any file under `systems/` or
`autoload/` that loops over `GameState.people` again.

**A loaded world lives its own history.** Loading used to send a world down a
different history from the next season on: the snapshot was JSON, and JSON
rounded the 64-bit state of the random streams. The snapshot is now binary
(`snapshot.bin`); a save is written beside the old one, read back, and only
then swapped in, with the previous copy kept, so a failed write is reported and
costs nothing. `test_save_roundtrip` compares a straight run with a
save-load-continue run, field for field. Old saves load and carry on from the
state they were rounded to.

On top of that the player has a shelf: up to six worlds, each continued with a
tap, renamed or given up from a menu. A new world takes a seed (a number, any
word, or a world code `KZ1-<8 hex>-<S|M|L>-<C|N|H>`), a size (6, 8 or 12
regions) and a start (calm, usual, harsh — these scale numbers already drawn
and draw nothing extra, so the usual 8-region world of a seed is byte for byte
what it was). Only `main/main.gd` makes, opens and deletes worlds. Because two
worlds on the shelf can share a seed, a tick and ids, every static cache of
world data is cleared in `systems/world_memory.gd`; `test_shelf` scans every
script for `static var` and fails on one that is neither cleared there nor
listed with a reason.

**The frame.** The back button undoes one thing at a time — a running seek, a
sheet, a followed step, then the map, then a question before leaving — and a
strip names the way back after following something. `ObservationShell.reveal`
takes an id or a focus (`tab, org, person, doctrine, settlement, event, war`);
a screen may implement `focus_on`, `current_focus` and `go_back(keep_record)`.
「次の転機」 runs the clock to the next change of ruler, new doctrine or faith,
split, great person, major event or prophecy news, at most a century, and leaves
the world paused on a whole season; turning points come every 7.1 years on
average in a quiet world and every 6.0 in an eventful one (measured at the end
of the fourth wave). Ticks have a 12 ms budget per frame. `Palette` gained four text
sizes (16, 18, 22, 26 units), a 64-unit touch minimum and `style_action`.

**The chronicle says who and why.** Every sentence now lives in
`systems/chronicle_text.gd`, which only reads state. A fallen regime names the
claimant, their leader, the ground and the deposed ruler; a seizure says on
whose watch and whether the land had been held before; a succession names the
heir's tie to the last head. Somebody whose surname changed is noted once
(「（ナニ家の出）」). Variants are picked by a hash of the world seed, the tick
and the subject — never by a random stream, so a world is always told in the
same words and telling it differently changes nothing. In seed 42 the exact
sentences used three times or more fell from 42 to 0 and distinct sentence
shapes rose from 293 to 938.

**Faces.** Every person has a cameo in profile, drawn from seventeen genes that
come allele by allele from both parents (`ui/theme/lineaments.gd`,
`portrait.gd`); traits can skip a generation, nothing is saved, and old worlds
gain faces at once. In a 400-year world 93% of people are closer to their
parents than to a stranger. The gene names, the hashed strings and the bit
layout are a contract pinned by `test_portraits`: change them and every face in
every existing world changes. The lineage chart draws only what is on screen
(17 cards a redraw where it drew 2,940).

After the merge the count tables of the Census were identical to those before
the wave in all three runs; only the quoted sentences differed.

### Second wave: the story

**Events have names.** A war, a battle, a rupture, a fallen regime, a settled
quarrel at court, a disputed succession that ended in somebody leaving, a
dispossessing revolt, a split house and a suppressed doctrine receive a name as
they are recorded (`payload.event_name`, `systems/event_names.gd`):
「エレ谷の乱」「トティ失脚事件」「ハロ騒動」「第二次バシ野の戦い」. The name is
coined by hash from the place, the house or the person, tries another
ingredient before it takes an ordinal, and is never renamed afterwards. About
74 events in 600 years of an eventful world are named, one every eight years.
What is left unnamed on purpose: a claimant who stood aside, quarrels that
faded, splits inside a house that is not noble. Nothing new is saved — names
come from an index over the record, and a great person's stored citation stays
plain with the name added on reading — so the state of a world is what it was.

`game/sagas.gd` reads everything that lies between two houses as one thread
(因縁) by following links the record already holds: a disputed succession, the
branch it caused, the quarrels at court that came of the grudge, the land taken,
the war they fought on opposite sides. A thread opens as a timeline with faces
at the age people were then, and says how it stands today or how it ended.

**A person is a life.** `game/biography.gd` writes a life from the record —
about 170 characters for anyone who held a seat, a sentence or three for others,
headed paragraphs for a house — and `game/life_index.gd` keeps the index of
events per person and per body that it reads. About one seat-holder in eight
has an epithet, earned by the first striking thing they did and picked by hash
(返り討ちの, 下剋上の, 恋に生きた, 座を譲らなかった …). A death before sixty can
be put down to plague, famine, monsters or unrest where the world knows it,
without a draw. The detail sheet of the lineage tab is rebuilt around this: a
face or arms, the life, chips for the career and the family, kin to walk
through, three heights. The chart of everybody is gone — at 48,000 units wide
its lines could not be followed — and charts are bounded instead.

**The chronicle by its turning points, and 年表.** The chronicle opens on 転機:
what the skip button would stop for, as cards, with what came of each in the
same season folded under it and a sheet that walks back through what led to it
(up to eight earlier events, three links deep, using only links the record
holds). すべて keeps every entry and folds routine births, marriages and deaths
into a line per year. A page that is being read stands still while time runs;
new entries are counted on a pill. 年表 lays the whole history out as bands
over one year axis — states with the houses that ruled them, wars, calamities,
faiths, creeds, the great, noble houses — with a graph underneath. Bands are
derived from the record; the graph's numbers are sampled every five years into
`WorldState.annals` by `systems/annals.gd`, the wave's only saved addition.

**A place is a record, and the hand can fall on one land.** Tapping a town
opens a region sheet: the lord with a face and how the land came to them,
meters with their direction, what is happening there, and 土地の物語, every lord
the record knows (`game/land_record.gd`). From it 「この地に下す」 lays one of
the seven calamities and blessings on that place alone, at about 60% of the
world-wide price, two at once at most. It changes the place's yields, monsters,
common mortality and unrest: the god names land, never people. This is the one
place where the god's reach grew, so it was measured. A scripted god aiming at
the land of one side of a war turned 17% of the wars that side would have lost,
against 3% for world-wide calls at the same might — a lean, not a decision.
The same god, striking the tensest towns, at first forced uprisings (9 in 60
runs, each on a struck town); a regional calamity's hardship is therefore
capped below the line at which a town counts toward an uprising
(`SimConfig.HARDSHIP_CEILING`), so the hand can bring a place to the brink and
its own hunger and quarrels must take it over: 0 in the same 60 runs.
World-wide calls and untouched worlds are unchanged to the hash.

**The god's desk, and oaths.** The god's screen is four pages. A prophecy card
names the dials and calamities that bear on it only where the people's side is
what is missing (`game/levers.gd`), and keeps the story of what the god did
while it ran. A prophecy can be sworn: 40% of the reward is staked and never
returns, a kept oath pays double, a broken one ends the run of kept prophecies
(each adds 15%, up to 60%); a term can be short (×0.6 years, ×1.6 reward), plain
or long. Nothing in the world knows of an oath — the same seed with no
prophecy, a plain one and a sworn one ends in the same state. Futures that
happen by themselves or that the dials alone can force cannot be sworn, and an
offer that has come true on the table, lain there ten years, or been barred by
a cooldown for all its years is withdrawn, so no stake is taken for a wager
that could not be won.

After the merge: 41 specs pass; the count tables of the Census equal those
before the wave in all three runs (the state hash moved once, for the annals
table), and a season costs no more than before.

### Third wave: the world, and somebody to care about

**Places differ, and roads carry.** Every town used to grow toward the same
ceiling: farming towns ended at about 10,400 people and exactly 5,000 wealth,
mining towns starved down to a few hundred. A new world now deals each town
its ground from its name (川沿い, 平野, 丘陵, 山地, 森林, 海辺, 水辺;
`systems/terrain.gd`), which sets fertility, ore vein, timber and how many
people the land carries. Once a year wheat, ore and timber move one road's
length from plenty to want (`systems/trade.gd`); war, unrest of 60% or more
and heavy monsters shut a road, and a ruler's relief travels the same roads,
capped at 30% of what a town eats so that a calamity laid on one place still
bites. Untouched worlds of seeds 41–43 end at year 600 with towns between
about 2,200 and 11,500 people and wealth between 2,100 and 5,300; turning the
harvest down to 0.75 in a grown world starves about a third of town-seasons
instead of two thirds. The map draws roads as broad as last year's traffic
with carts coloured by cargo, breaks a shut road with the reason, and has a
sixth colouring for trade; the region sheet says what a place lives by, where
its wheat comes from and how long its store will last when it is cut off. The
god gets no new power: the two dials for ore and wood show on the roads.

**People answer what the god sends.** The dials and calamities changed
numbers; nobody was seen to do anything about them. `systems/deeds.gd` runs
once a year on a stream of its own: where monsters, hunger, plague or plenty
reach a town, whoever is there answers by their own nature, or nobody does. A
beast is hunted (slain, driven off, or the hunter falls), a village is lost, a
granary is opened or the grain bought up, a lord stays through the plague or
leaves, a bridge, a levee or a tower is built and named. A beast nobody kills
keeps its name and its place, takes hunters and villages, and may be killed
decades later by kin of someone it took. A deed is an event (`DEED`, appended
to the enum), kept on the person (an epithet, a sentence of the life), the
house (a ground of rank capped at ±0.3 and gone after 120 years) and the
place (what stands here, what was lost). The god may make a deed possible and
must not choose who dies of it: the first version let an aimed monster call
kill a martial lord 27% of the time (2% without the call), so under a calamity
called on one place a hunt cannot end in the hunter's death and a vigil cannot
take the one who stayed — 34 hunts in 60 such worlds, no death by the deed.

**Somebody to follow, and a farewell.** The reader can watch up to five
houses or people. Watching changes only what is shown — their news becomes
headlines with an eye, a strip on the map shows their faces, the land they
rule is ringed, the skip button gains a target — and nothing under
`systems/`, `data_model/` or the simulation autoloads reads the list: the
same seed gives the same state and chronicle hashes with five watched as with
none. Endings get a card with the likeness at the age of death, the epithet
and the life: an obituary, a summing-up of a reign for a head of state
(people, wealth, land, wars, quarrels, calamities, how it ended, who came
next), a tombstone for a house. With nobody watched the clock stops for a
card about once in sixteen years; everything else is kept on a sheet of its
own (知らせ／見守る者／追憶).

**Three screens rebuilt, and every screen linked.** 関係 no longer lays names
over each other and lights a chosen family's ties; 勢力 is cards with faces,
a legitimacy bar with the challenger's hold under it, and a ranking that can
be ordered by who is rising; 事件 is split into now and so far, and tells the
four ruptures as readiness by the rule's own formula instead of a
probability. One reader (`game/ways.gd`) offers 系譜で見る／関係で見る／年代記で
読む／年表で見る wherever the target exists, and `test_links` follows every
sort of link it finds on six screens in a 300-year world, fails on a press
that does nothing, and checks that one press of back returns.

**The ages as prose, and a book.** Each fifty-year chapter is now told: who
had the country, the age's largest event with where the challenger came from
and what had worn the country down, whose rule ended and who took the seat,
then quarrels, dying houses, revolts, doctrines and the great, and a closing
line on land and people. Titles come from the leading named event or person
and do not repeat within a world. 「世界の書をひらく」 binds the whole history
— every chapter, lives, the houses as a tree per 氏 with each house's fate,
countries, doctrines, feuds, the god's own record kept apart — and can be
copied as plain text. The book is read off the record each time and written a
few milliseconds a frame; reading a long record no longer stalls (the first
use after loading a 1,000-year world was one call of 340–535 ms and is now
spread over frames, the longest 15.8 ms).

After the merge: a season costs 4.49 ms quiet, 4.57 eventful and 4.90 over
1,000 years (before the wave 4.77, 4.55 and 5.12, three runs side by side each
time). Two things the packages could not see until they met were left for the
fourth wave. The deeds were tuned on towns that all looked alike: on the
merged tree a quiet world sees none or one in 600 years, against 95 and 89
with the dials up. And land left by a house that dies out still passes to the
strongest noble house without an event, which three readers (the land's
story, the chapters, the tombstone) had each guessed at differently —
`test_farewells` fails four checks on it, 48 of 49 specs pass.

### Fourth wave: one world out of fifteen packages

The third wave ended with two things nobody had seen until the packages met: an
untouched world told no deeds at all, and land left by a dead house passed
without a word on the record. Reading the merged game showed more of the same
kind. Each package had been tuned and looked at alone; the fourth wave is the
one that treats them as a single game.

**A hardship passes.** The stock world the screenshots are made from — 260 years
of heavy monsters, 160 of famine, then plenty — stood at 3,015 people in year
650, where an untouched world had about 40,000. It was not hard times but a
trap: raids took 0.42% of the people a season against 0.2% natural growth, so
any threat above about 0.48 shrank the country, which raised the threat, and
after the fall nothing refilled the land faster than 0.8% a year. Raids now cost
a little less than growth gives; emptied land fills again, counted only on store
above what feeds everybody (the first version let a town short of bread raise
children on the last of its store, and a harvest held at 0.75 became a famine
that never ebbed: 20 of 48 towns starving at year 600 against 7); a town that
buys its bread regains people by the room there is. The same world now stands at
45,000. A young country struck down still stayed down; that waited for the
settling. The monsters are read from one place (`systems/wilds.gd`): the status
bar, the dial card, a town's sheet, the five-yearly record under the 年表 and the
roads say the same, where the bar used to read 0% over a sheet that named a
beast abroad. From 多い beasts come down on towns, from 跋扈 the long and frontier
roads shut even in a grown country, and a town behind a front that buys its
bread goes hungry in about six years instead of twenty. An untouched world now
tells 22 to 43 deeds in 600 years — mostly a bridge, a tower or a levee under a
name of its own, now and then a beast strayed out of quiet wilds — and building
never stops: a town keeps six named works, and past that the oldest is raised
anew once it is three centuries old. At a harvest of 0.6 or more a calamity laid
on one place can no longer make it rise by the hunger and fear it brings,
whether the god pays might for it or plays with that limit off (0 uprisings in
the wave's 72 runs each, none of them under 0.6; the review below found a way
round, and at 0.45 and below a call can still decide a rising); what the town
would suffer anyway still can.

**History without a metronome.** Everything political was reckoned in the same
season every two and a half years. Read as a chronicle that is a grid: 38% of a
quiet world's news fell on years divisible by five and one season of the year
held half of it. Each house, town, state, seat, court and war now reckons in a
season of its own, told from its id (`systems/phase.gd`), so nothing is saved
and a replay is the same. The first version's rests were fixed, and those were
clocks too: over half of all titles rose exactly thirty years after the last,
and a hard world broke every thirty-one. The rests after a rupture, a rise, a
change of character and an overturn are therefore spread by a hash. Now 20 to
22% of the news falls on years divisible by five, and over all the worlds
together no season of the year holds more than 28%. Quiet worlds had no ruptures
at all in 600 years; they were given a cause rather than lower thresholds — a
regime whose legitimacy has sunk makes its towns restless, and cannot alone
bring one to rise — and about three in four now have 2 to 6, as three eventful
ones in four have 6 to 15. Land and rank last by rule: no town is taken back
within a generation except by war, and a title is held 40 years in the median.
The sentence of a capital seized or a rising is written after asking
`CivilWar.would_split`, as the split itself does, so it says what followed in
that season: a country divided and at war, a country fallen whole, or a rising
nobody speaks for (it was contradicted three times in four once nearly every
overturn became a war). A season is no dearer for it: the houses due each
season, the members of a house and the holders of offices are indexes written as
people move, and the longest season fell from 37–50 ms to 14–25.

**Prophecies about what people do, and a term that is a wager.** The oracle
could speak only of thrones, houses and creeds, while the dials bear most on
what the third wave added. Three kinds foretell what the people of one place do:
a beast brought down (討伐), a work raised under a name (普請), what a lord does
when the town goes hungry (飢饉). Their odds are computed from the deeds' own
constants (`game/deed_odds.gd`), so card, price and rule cannot drift apart. A
short term used to be a raise — a hands-off god earned 92 might a century
speaking 常 and 144 speaking 急. Now 急 is two fifths of the years for 1.8 times
the pay (it was three fifths for 1.6; the wave set 1.4, and the balance round
below raised it), is offered only where the thing can come in time, and ends the
run of kept prophecies if it fails; the run adds 10% a prophecy up to 40% (it
was 15% up to 60%); an oath stakes 55% of the reward (it was 40%) for twice the
pay, worth it only above those odds. A prophecy is settled in the season its
years run out (a deed a season late used to fulfil it: 12 of 112 in real runs).
A god who only foretells earns 98 might a century speaking 常, 92 speaking 急 and
92 speaking 緩, and one who turns every dial that helps earns 1.7 times that,
over 28 seeds; on seeds 41 to 46 alone it is 2.4 times.

**Who held a place, on the record.** `RegionalStanding` used to write
`ruling_house_id` itself when a house died out. It now records a
`POWER_TRANSFER` with `escheat: true`, caused by the house's end and applied in
`GameState.apply` like every other fact; the outcome did not change (the
package's check: the same lord in every town in every season of sixteen
worlds). One reader, `game/land_record.gd`, is the account of who held a place
and how they came by it, and the region sheet, a house's sheet, the chapters,
the tombstones and a new 地誌 chapter of the book all read it; on a save from
before the event it works the silent changes out from what the record does
hold.

**Deeds, told again after the day.** A deed was news once and then a line in a
life. Obituaries now say after which beast somebody went and what it had done
before; a reign's card counts what was built, which beasts were killed or left
abroad and which villages were lost; a tombstone names what a house left
standing; a chapter has room for one story of people's answers and a quiet age
can be named after a levee. Epithets had spread to one seat-holder in five; only
a deed that earned one gives one now (ending a beast that had taken a life or a
village, a work that stands, the first granary opened or shut in forty years,
dying among the sick, abandoning a capital), and 12–17% hold one. At the fastest
speed the clock no longer stops for the end of a ruler nobody is watching.

**Every screen, once more, at phone size.** The map has one line of furniture
under the colouring chips, and everything drawn on the land is placed by one
layout so that no mark, name or sign covers another at the opening zoom (10, 18
and 27 did in troubled worlds of 6, 8 and 12 towns); the ground under each town
is drawn. The region sheet answers who, how it fares, what is happening, what
happened, in that order. The guide is six cards drawn with the game's own
widgets from the player's own world; the help is one page a screen with every
number read from the constant that decides it — `test_first_steps` fails on a
number written out and on any letter under 16 units, `test_reachable` on any
button under 64.

**What the merge found.** The test runner now fails a spec on any script error
(an error inside an awaited helper used to let the spec pass): the first full
run under it found a region sheet reading a key that old beast records do not
have. Merged, the six packages passed 52 specs; the one 1,000-year run made
cost 7% more a season than before the wave, past the budget of five, and went
to the reviewers as a question. Seen only on the merged tree, and left to the
settling: a mining town that buys its bread dwindled by 0.3% a year untouched,
and the oracle priced hunts and works as they were before the world package.

### Settling: what the merged game showed

**A town remembers what it held.** Three packages took up what the merge left
open. A town keeps the most people it ever had (`SettlementState.peak`, one
saved number), a figure that grows with the towns that have not fallen, so a
town struck in a growing country is drawn toward what it would have been; below
70% of it the town resettles, and below all of it while the country as a whole
holds no more than 84% of what its towns once held — no higher in ordinary
times, because an ordinary war takes a farming town about that far down and that
is left to the years. Emptied to a fiftieth in year 200, a town has 0.44 of its
ground peopled sixty years on (0.30 before); half was the target, given up: left
alone the same towns hold 0.60, and seven of sixteen are under half. Towns that
buy their bread had dwindled because the realm stopped its wagons at three
seasons in store where such a town needs four; the line now follows the need.

**A calendar for each world.** Reckonings and waits were told from ids, the same
in every world: one house was made 伯爵 in year 38 in nine worlds of twelve. A
second world must not meet the first one's dates, so the world's seed is in
every reckoning (`Phase.due`) and every hashed wait (`Phase.wait_of`), and
anything added asks those two. The deeds, the last step to put a year's lines in
one season, are asked of each place in its own: the fullest of an eventful world
holds 31% at most, in the four measured.

**An opening nobody announces.** The first rupture of a world was an
assassination in years 17 to 38 in 33 worlds of 36, counted down on the 事件 page:
an opening calm ran out and the nearest enmity killed. The calm was removed, not
shortened; a killing now needs a wrong the killer's house has not forgiven, and
the first rupture falls anywhere from year 13 to 185, in the median in year 58,
with one world of 36 that had none in 600 years. It is still an assassination in
all but one of the others, in years 17 to 38 in 14 of them. A rupture that lacks
something which is either there or not reads at most 4割 and is no omen (the mark
had stood lit for 199 years on a ban that could not come).

**The oracle, after the world changed under it.** Read again from the merged
rules: more monsters bring out no more hunters, only more who fall, and about
one 討伐 in two comes true with hands off (68% of 22 in the last count and 44% of
63 where the harvest was lean as well, 54% of 35 before them); a call on the
place adds nothing that can be told from chance (64% of 22, beside the 68%). A
town short only of stone and timber never builds of itself; its offer first ran
twelve years, in which free dials brought it nine times in ten, so it runs five,
and seven or eight in ten come. Only a town already starving counts as hunger of
itself; any other 飢饉 is among the futures only the god brings, at most one offer
in three. `tools/oracle_tables.sh` prints every table behind the cards.

### Read by seven lenses

Before release the whole was read once more by seven reviewers with one
question each: do the rules of the record hold in all that was touched; do
saves of four vintages load and carry on; can the god, with the new reach,
choose who rules; what do a season, a frame, a save and an old world cost; what
does a newcomer meet in the first hour; is a 600-year history true as a book
and told alike on every screen; what breaks at the edges, the tests included.
They ran and counted rather than read, and every finding went to a checker told
to refute it: of 73, 71 stood, and nine groups took up seventy. All 52 specs
had passed on the tree that was read, so what follows no spec had asked.

**A split carried off the sitting head.** Walking two worlds by hand, the
reviewer of the rules found six of 140 house splits taking a sitting head with
them, that of the house they left or of another; over 33 worlds it was 121 of
2,156, with 188 obituaries naming a head of a house not led and 227 dead moved
into houses founded after their death. Every lineage invariant held all the
while. The record had two facts where it needed one: a split moved a line, and
only a succession closed a seat. A split now takes the living of its own house
and never a head, and the event that moves somebody closes the seat they leave
(`GameState._move_house`). One birth in eight came within three seasons of a
sibling: no mother now bears within three seasons of her last child, and the
birth rate went from 0.055 to 0.059 so that as many are born as before.
Declined: a house of children only still stands without a head, since the
alternative conjures one or leaves the living in a house that has ended.

**A renaming moved a war, and a dial picked a town.** Renaming is the one thing
a player does to the world outside `GodPowerAPI`, on the promise that it
changes words only. It is also an entry in the record, and the fourth wave told
the season of a war's campaigns from the id of the entry that declared it: one
to three towns renamed in year 5 changed the length of eight first wars of 33
and the outcome of two. The season is now told from the state that broke away,
and `test_watchlist` holds twin worlds, one with twenty-six renamings, to the
same record and dice. The settling cut a like door while the review ran: with
each town asked about monsters in a season of its own, a dial turned up for one
season picked out that season's towns (1.10 hunts in forty years at the chosen
town and 0.80 at the others of its season, against 0.12 elsewhere, and a hunter
can die). Towns now answer to the dial as it stood when the year turned. What
is told from an id or a season must be something the reader can neither mint
nor aim at.

**A calamity reached the seat through a deed.** Since the third wave a deed done
under a calamity called on one place kills nobody. It still weighed in rank and
loyalty, and a lord's nature can be read off his sheet: sent a plague, a
cautious lord fled in 67 worlds of 70, and his house lost its land to its own
servants in 17 against 9 untouched. Such a deed is still told but carries
`called` and weighs nothing; to the oracle it is neither the answer a 飢饉
prophecy foretold nor the end of an oath on one. The cap on hardship had a way
round too: empty a granary with a called drought and let the town's own troubles
finish the work, two to five years early. A town now keeps count of what its
granary would hold had nothing been called on single places, and while that
lasts the ceiling holds: in 180 worlds with the harvest at 0.6, two aiming gods
each, counted on the tree of that fix (b240a5a, 27 December), one rising came
that the untouched world did not have and two that it had did not come (five and
none before). Stated and not closed: a called hardship still lifts a country's
average unrest up to the ceiling, which a killing and a challenger's claim both
read; where a rising comes anyway, which town is worst, and so which lord falls,
can differ; and only hunger was given a second answer: a hunt or a plague met
under a call still uses up that person's one deed of the kind and the town's
rest, so a harmless call can keep a chosen hunter from a later deadly hunt.

**Specs that could not fail.** The reviewer of edges planted breaks in what ten
specs guard, and eighteen of twenty-one went unnoticed: an old save was never
asked to go on and have a deed, “two quiet worlds” were one seed. A kingmaker
planted under `ui/` passed the boundary spec: its list named neither the
ruptures' entry points nor the numbers a calamity moves, and knew a write only
as a plain `=`; the runner matched names by substring, so a misspelt name
passed with no spec run. All ten now fail on their breaks, but for one price
check of the foretold deeds that cannot fail on this tree. The boundary spec
names the entry points of the ruptures and catches a write to what the world
keeps by `=`, `+=` or `set()`; its older needles are still plain text, so a
reading like `x.ideology == null` under `ui/` still fails it. A name that is no
spec's is a failure. Since every round moved history, specs that named one seed
failed with nothing wrong; they now look for the world they need
(`SimTestHarness.alike`).

**A save stopped the world for a frame.** The save every fifty years fell whole
into one frame: 334 and 340 ms at year 1,000, more each century. Now what must
see the world stand still is copied out on the main thread, and turning it into
bytes, writing and reading back is on another for the periodic save, which
waits, twenty-five years at most, until the clock has stood half a second. One
such save is still written whole on the main thread: the first to a place whose
chronicle is already long. The wait has its price: an app killed without a pause
notice can lose about 75 years where it lost 50, and more if it was running
ahead. The copy is no cheaper: about 75 ms at year 1,000 and 220 to 280 at year
3,000. Everybody who ever lived and every event stay in memory and in the save,
so memory, the size of a save and the time it takes to load grow in a straight
line with the age of the world: at year 3,000 a save is 7.9 MB, the world holds
about 300 MB and loads in 2.5 to 3.7 s, against 2.7 MB, about 130 MB and 0.9 s
at year 1,000 (seed 42 untouched, two runs). Nothing in the game calls
`HistoryLog.compact`, and it would not bound them: three events in four are
lineage-critical. A store apart for the dead would; it was put off a release.
What a season costs does not grow with the world's age: the 7% did not recur in
paired runs, and the two lookups that walked the whole record are now a table
and an index.

**True where it was written.** The reader's findings were the most of any lens,
and the commonest kind among them was a sentence true where it was written and
false where it is read. The endings of a war spoke for the whole country, and
with a third state standing they were false. Won beside another state, a war
now ends in words about the land fought over, a renewal is an annexation (併合, a
new outcome of `CONFLICT_RESOLVED`) and not a reunification, and the victor of
a long war is named 平定者, not 統一者. Two rules changed for what the same reader
met: whoever comes to head one side of a war leaves any war office of the
other, by an `OFFICE` entry, and the house of the ruler who won answers for
nothing in the defeat, wherever its land lies. The findings were taken but for
parts like those below, and the count of ruptures in quiet worlds went to the
balance round.

**What was declined.** Laying a chapter out by date (the largest thing first is
a decision); rebuilding what an old save says of a dead person's house (it can
guess wrong); reading the tabs' scripts on a thread so that no first tap waits
(nothing has run on a phone, and that is the risky half).

After the fixes: the suite is 53 specs and all pass, in about a quarter of an
hour at three at a time; `tools/screenshots.sh` draws 266 pictures at phone size
and fails on any script error. A season costs 4.25 ms quiet, 4.21 eventful and
4.42 over 1,000 years, against 4.36, 4.23 and 4.34 for the tree before the
fixes, run alternately the same morning; the third wave closed at 4.49, 4.57 and
4.90 on another day, which is not a comparison. Runs of one tree differ by a
tenth with the machine to themselves and by a quarter when it is shared, so the
budget is held by counting instructions, 119.3 thousand million for the
1,000-year run of quiet seed 42 against 128.5 before the wave's simulation
packages. Nothing was run on an Android device: the back button, the pause
notice that saves the world, a save written from a pool thread, how long the
copy of an old world holds a frame, and whether one seed gives one history on
another processor are unverified.

**The balance, measured as one.** Three packages of the fourth wave retuned
numbers apart — the ground and its deeds, the pace of politics, the oracle — and
the settling and the fixes moved history again. A last round measured it whole
(seeds 41–46, 7, 61 and 77, quiet and eventful, three sizes) against the briefs'
targets: a turning point every 8 to 15 years and no forty without one; 2 to 6
ruptures in 600 quiet years, 6 to 15 in eventful ones; 0.3 to 1 and 1 to 3 wars
a century; a drought costing 5 to 15% of the people made good in thirty years;
about 100 might a century for a god who only speaks, whichever term. It started
from a turning point every 7.1 years quiet and 6.0 eventful (six worlds and
four), under the 8 to 15 asked for, because rulers change 26 to 41 times a quiet
world; one quiet world in six with one rupture; 0.58 and 0.92 wars a century;
and 急 earning 80 to 常's 92 over fifteen seeds.

It changed no constant of the simulation. A head of state reigns about 25 years
and a divided country has two to lose; reaching eight years would take reigns of
about thirty and move every succession, regency and house. So the targets moved,
not the world: `Census --pace` now asks for a turning point every 6 to 10 years
quiet and 5 to 7 eventful, no gap over forty in most worlds, 2 to 6 and 6 to 15
ruptures in about three worlds of four, and 0.5 to 3 wars a century in an
eventful run. Two prices of the oracle moved. 急 pays 1.8 times (it was 1.4), the
most that keeps a god who farms the dials under twice one who does not over 28
seeds, and 絶家 is priced at 1.3 over the members left (it was 1.6), since about
two in five come and it was paid as if three did.

Measured and left: a harvest held at 0.6 or 0.75 quiets history instead of
stirring it, because the bodies that would challenge the state wither with the
towns; a rising takes about 0.45 or less. Letting hunger anger a town sooner
brought the risings back, but it shut four roads in five for as long as the dial
was held and let a call on one place decide whether a world rose, and where. (At
0.45 and below a call can decide that already, and `tools/aiming_god.gd` asks
nothing under 0.6.) A foretold murder comes about two times in five and is
priced with the ban at three in four; offering either only when its date was
near made the ban a certainty and all but took the murder out of the oracle. A
farming god still earns 2.4 times a hands-off one on seeds 41 to 46, and a sworn
急 on the dearest kinds promises more than the vessel of 300 holds, which the
card says.
