# Keizai — working notes for whoever changes this code

Godot 4.7, GDScript, Android (portrait phone). A fantasy civilization the
player *observes*: the god turns four dials (ore, wood, harvest, monsters),
sends seven calamities and blessings, and speaks prophecies. Everything
political — who rules, which house rises, which doctrine spreads — is decided
by the simulated people. `README.md` (Japanese) explains the game;
`docs/DESIGN.md` (English) records each iteration and why.

## Rules that must not be broken

- **The god never acts on politics.** No new player power may appoint, depose,
  marry, kill, start a war, or pick a winner. New ways to touch the world go
  through the environment (dials, calamities) or are read-only (watching,
  prophecy). `tests/specs/test_god_power_boundary.gd` enforces this by text:
  code under `res://ui/`, `res://game/` and `autoload/oracle.gd` must not write
  simulation state. It greps for patterns such as `.ideology =`, so even a
  read like `x.ideology == null` in those folders fails it — write
  `not is_instance_valid(x.ideology)` instead. Read the FORBIDDEN list in that
  spec before adding code there, and add any new system entry points to it.
- **Event sourcing.** Discrete facts (a birth, an appointment, a doctrine
  adopted) are recorded with `HistoryLog.emit_event(type, tick, text, payload,
  subject_org, subject_person, cause_event_id)` and applied in
  `GameState.apply(e)` and nowhere else. Continuously varying numbers (stocks,
  power, legitimacy, a front line) are cached state owned by one system and
  captured by the snapshot. New `HistoryEvent.EventType` values are appended at
  the END of the enum (events are saved by name; nothing may move).
- **Determinism.** Randomness only through `RngService.stream(&"name")` named
  streams. Never iterate in an order that depends on memory: sorting an array
  of `StringName` with `.sort()` compares pointers and differs between runs —
  sort by `String(x)`. The same seed must produce the same history.
- **Old saves load.** Every new field has a default in `from_dict`; JSON turns
  ints into floats, so settle them (`int(...)`) on load. A save written before
  a feature existed must load and carry on.
- **Lineage invariants.** Every organization of a kind, every person and every
  doctrine traces back to a single root; nobody is conjured from nothing.
- **New rules live in `systems/`**; only `main/main.gd` creates worlds.
- **No keys, no signing secrets, no model names in the repository.** No pull
  requests unless asked.
- A season must stay cheap: check `tools/Census.tscn` ms/tick before and after
  (budget: +5%). `GameState.organizations_of_kind`, `house_members` and
  `living_people` are indexed — use them rather than scanning `people`.

## Layout

- `autoload/` — `GameState` (projection + `apply`), `HistoryLog`, `SimClock`
  (the tick: order of systems is in `_advance_one_tick`), `RngService`,
  `EventBus`, `GodPowerAPI` (the only door the god has), `Oracle`,
  `RulesEngine`, `SaveManager`.
- `data_model/` — records with `to_dict`/`from_dict`: `Organization` (houses,
  guilds, factions, states, faiths), `NotableIndividual`, `SettlementState`,
  `WorldState`, `WarState`, `Doctrine`, `HistoryEvent`, `PoliticalSystemAxes`.
- `systems/` — one file per rule set (static funcs): demography, succession,
  schism, house rank/relations/naming, retainers, honours, religion,
  incidents, regime shift, civil war, offices, grudges, intrigue, doctrines,
  greatness, aftermath, world generator…
- `game/` — read-only readings for the player: portents, prophecy book, era
  book, feats.
- `ui/` — `main/` (shell, status bar, news feed, title), `screens/` (map,
  chronicle, lineage, relations, incidents, power, god panel), `lineage/`
  (graph widget + sources), `widgets/`, `theme/` (palette, heraldry, crests).
  Icons are drawn in `ui/widgets/glyph.gd`, not loaded. All player-facing text
  is Japanese.
- `tests/specs/test_*.gd` — headless specs (`extends Spec`; `check`,
  `check_eq`, `check_gt`, `check_near`, `finish()`); `SimTestHarness` builds
  worlds. `tools/` — Census, Diagnose, Screenshot.

## Working

```bash
godot --headless --path . --import          # twice in a fresh checkout (the first fails on the font)
tools/run_tests.sh --fast                   # ~1–2 min: boundary, determinism, save round trip, oracle, touch, reachable…
tools/run_tests.sh -j 3 offices intrigue    # named specs, one process each
tools/run_tests.sh                          # all of them, ~40 min on 4 cores
godot --headless --path . res://tools/Census.tscn -- --seeds=41,42 --years=600 --mode=quiet   # counts + ms/tick
tools/screenshots.sh /tmp/shots             # every screen as PNG at phone size (needs xvfb); look at them
```

Tests and screenshots each run with a user:// directory of their own
(`XDG_DATA_HOME`), so parallel runs do not share save slots.

- A new `class_name` is only known after `--import`.
- GDScript here treats warnings as errors: give loop variables and values read
  out of a `Dictionary`/`Array` an explicit type (`for x: float in [...]`,
  `var s: String = d.get(...)`); `:=` on a Variant fails to parse.
- A script that fails to parse only shows up when something loads it: after
  editing UI scripts, load them (a throwaway spec that `load()`s each, or the
  Screenshot tool) before trusting a green test run.
- Do not edit files in a tree while a test run is reading them.
- UI changes are checked by looking at screenshots, at phone size.
- Commit messages are English, in the style of `git log`: a plain sentence as
  the subject, then why.
