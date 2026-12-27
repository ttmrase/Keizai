# Keizai — working notes for whoever changes this code

Godot 4.7, GDScript, Android (portrait phone). A fantasy civilization the
player *observes*: the god turns four dials (ore, wood, harvest, monsters),
sends seven calamities and blessings — on the world or on one place — and
speaks prophecies, which may be sworn. Everything political — who rules, which
house rises, which doctrine spreads — is decided by the simulated people and
told back as a history. `README.md` (Japanese) explains the game;
`docs/DESIGN.md` (English) records each iteration and why.

## Rules that must not be broken

- **The god never acts on politics.** No new player power may appoint, depose,
  marry, kill, start a war, or pick a winner. New ways to touch the world go
  through the environment (dials, calamities) or are read-only (watching,
  prophecy). `tests/specs/test_god_power_boundary.gd` enforces this by text:
  `res://ui/`, `res://game/`, `autoload/oracle.gd` and `watchlist.gd` must not
  write simulation state. `FORBIDDEN` there is plain substrings (`Demography.`,
  `.ideology =`, `GameState._`): even a read like `x.ideology == null`, or a
  comment, fails — write `not is_instance_valid(x.ideology)`. Fields in
  `KEPT_BY_THE_WORLD` are caught only where written (`=`, `+=`, `set()`). Read
  both first, and add new entry points and fields to them. No `GodPowerAPI`
  parameter may contain a `FORBIDDEN_API_TERMS` word (not even `household`).
- **The hand names land, never people.** A calamity called on one place
  (`DisasterInstance.target_settlement_id`) must not kill a named person or
  move anybody's standing: a deed done under it carries `called`, and whatever
  weighs deeds skips it. Nor may it by itself lift a town's unrest past
  `SimConfig.HARDSHIP_CEILING`, which stays below the uprising line
  (`Incidents.UPRISING_UNREST`). Rules that ask each town in its own season
  read the dial as the year began (`WorldState.monsters_this_year`). Lists of
  the world's calamities skip targeted instances.
- **Watching, naming and foretelling change nothing.** Nothing under
  `systems/`, `data_model/` or the simulation autoloads reads the watch list
  (the boundary spec greps for `Watchlist`, `Watching.`, `Farewells.`) or an
  oath; what a thing is called decides nothing but names, and the id of an
  entry in the record decides nothing at all (a renaming is an entry and moves
  every later id). `Phase.due(id, tick, period)` takes the id of something
  that lasts (an organization, a town, a doctrine), and for a war `war.side_b`,
  never `war.war_id`, which is an entry's id (`test_watchlist`: twin worlds).
- **Event sourcing.** Discrete facts (a birth, an appointment, a doctrine
  adopted, land changing hands) are recorded with `HistoryLog.emit_event(type,
  tick, text, payload, subject_org, subject_person, cause_event_id)` and
  applied in `GameState.apply(e)` and nowhere else. Continuously varying
  numbers (stocks, power, legitimacy, a front line) are cached state owned by
  one system and captured by the snapshot. New `HistoryEvent.EventType` values
  are appended at the END of the enum and named in `TYPE_NAMES` (events are
  saved by name; nothing may move). A payload key naming a person or a body
  is listed in `LifeIndex.PERSON_KEYS` or `BODY_KEYS` (`test_biography`).
- **Determinism.** Randomness only through `RngService.stream(&"name")` named
  streams. Never iterate in an order that depends on memory: sorting an array
  of `StringName` with `.sort()` compares pointers and differs between runs —
  sort by `String(x)`. The same seed must produce the same history. Text
  variants and the names given in the telling (events, beasts, landmarks,
  epithets) are picked by hash, never from a stream (`ChronicleText.variant`;
  `variant_apart` for a second pick in a sentence).
- **Old saves load.** Every new field has a default in `from_dict`; JSON turns
  ints into floats, so settle them (`int(...)`) on load. A save written before
  a feature existed must load and carry on. A loaded world continues bit for
  bit (binary snapshot; `test_save_roundtrip` compares it with a straight run).
- **The periodic save is written on a worker thread while the seasons go on**
  (`SaveManager`: `_capture` on the main thread once the clock stands, or
  after `AUTOSAVE_HOLD_TICKS` more seasons if it does not, then `_write`). So
  every `to_dict()` the snapshot is made of gives out copies all the way down
  (an event's `to_dict()` shares its payload, so `_event_apart` copies it),
  `_write` touches only what it was given, and whoever reads or changes the
  shelf first calls `_finish_writing()` (`test_autosave`).
- **Nothing derived from the record is saved** — event names, lives, epithets,
  faces, sagas, chapters, the book; `WorldState.annals` is the one saved
  reading. Long reads go through the incremental readers (`read_on(until)`,
  `RecordCursor`, a `Callable` paragraph in `WorldBook`): no frame may block.
- **A static cache belongs to one world**: two on the shelf can share a seed,
  a tick and ids. Clear it in `WorldMemory.forget()`; `test_shelf` scans every
  script for `static var`, and its `NOT_OF_A_WORLD` lists those of no world.
- **Lineage invariants.** Every organization of a kind, every person and every
  doctrine traces back to a single root; nobody is conjured from nothing.
- **New rules live in `systems/`** (sentences keep the three rules that head
  `chronicle_text.gd`); only `main/main.gd` creates, opens and deletes worlds.
- **No keys, no signing secrets, no model names in the repository.** No pull
  requests unless asked.
- A season must stay cheap: check `tools/Census.tscn` ms/tick before and after
  (budget: +5%). Nothing a season runs may walk `GameState.people`
  (`test_indexes`): use `living_people`, `house_members`, `people_with_roles`,
  `people_with_office`, `tenures_of`, `organizations_of_kind`,
  `active_organizations`; `HistoryLog.find_event` is a lookup.
- `SimConfig.BASE_FERTILITY_PER_TICK` pays for the births that
  `Demography.SEASONS_BETWEEN_BIRTHS` forbids: change one only with the other.
- A link on a screen leads somewhere (`test_links` fails on a press that does
  nothing): go through `ObservationShell.reveal(id or focus)`; a row shows who
  it opens or sets the meta `leads_to`, as `DetailSheet.link_row` does.
- A new feat goes into `Feats.GROUPS`, a new prophecy kind gets a case in
  `ProphecyBook.still_open`, a new sort of chapter event one in `EraBook.SORTS`.
  `test_sworn` holds what `ProphecyBook.TERMS` pays as numbers: change both.
- UI text sizes and touch sizes come from `Palette` (`FONT_CAPTION` 16 to
  `FONT_HEAD` 26, `TOUCH_MIN` 64, `style_action`, `style_chip`). Letters under
  16 (`FONT_CAPTION - 2` too), words in `Palette.TEXT_DIM` and a number in the
  words of `help_sheet.gd` or `guide.gd` fail `test_first_steps`. The portrait
  genes are pinned by `test_portraits`: change them and every face changes.

## Layout

- `autoload/` — `GameState` (projection + `apply` + indexes), `HistoryLog`,
  `SimClock` (a tick is a season; the order of systems is in
  `_advance_one_tick`; seek), `RngService`, `EventBus`, `GodPowerAPI` (the only
  door the god has), `Oracle` (prophecies, oaths, calls on one place, feats),
  `NamingService`, `RulesEngine`, `SaveManager` (the shelf), `Watchlist`.
- `data_model/` — records with `to_dict`/`from_dict`: `Organization` (house,
  guild, faction, state, faith), `NotableIndividual`, `SettlementState`,
  `WorldState`, `WarState`, `Doctrine`, `HistoryEvent`, `DisasterInstance`.
- `systems/` — one file per rule set (static funcs), and `sim_config` (the
  constants), `phase`, `chronicle_text`, `event_names`, `world_memory`.
- `game/` — read-only readings for the player: the prophecy book and its odds,
  lives and sagas, timeline, land record, farewells, the era and world books.
- `ui/` — `main/` (shell, bars, seek overlay, title, guide), `screens/` (one
  for each tab), `lineage/` (graph + sources), `widgets/` (`sheet` and the
  sheets, cards), `theme/` (`palette`, heraldry, portraits). Icons are drawn
  in `ui/widgets/glyph.gd`, not loaded. All player-facing text is Japanese.
- `tests/specs/test_*.gd` — 53 headless specs (`extends Spec`;
  `check`, `check_eq`, `check_gt`, `check_near`, `finish()`); `SimTestHarness`
  builds worlds. `tools/` — Census and the other probes: flags in each header.

## Working

```bash
godot --headless --path . --import          # twice in a fresh checkout (the first fails on the font)
tools/run_tests.sh --fast                   # 13 specs, ~2 min: boundary, determinism, save round trip, shelf, indexes, regional, oracle, touch, reachable…
tools/run_tests.sh -j 3 offices intrigue    # named specs (whole names: deeds is test_deeds alone), one process each
tools/run_tests.sh                          # all of them, about 14 minutes on 4 cores (3 at a time)
XDG_DATA_HOME=/tmp/keizai-census godot --headless --path . res://tools/Census.tscn -- --seeds=41,42 --years=600 --mode=quiet --hash --deeds --economy
tools/screenshots.sh /tmp/shots [--only=PART]   # every screen as PNG at phone size (needs xvfb); PART: lineage|chronicle|economy|deeds|land|told|watch|views|first|tour|trouble|cost
```

Every run has a user:// of its own (`XDG_DATA_HOME`) or shares save slots with
the others and with a game played here: `run_tests.sh` gives each spec one
under `-o DIR` (a DIR for each run going at once), `screenshots.sh` uses
`$KEIZAI_DATA` (begun from a copy of `$KEIZAI_SHOT_SEED`), a tool run by hand
is given one as above. A tool that makes a world first calls
`ToolWorld.keep_own_annals()`, or its feats go into the player's own record.

- No such spec, a spec that does not load, a script error in one: each a FAIL.
- A changed rule moves every seed's history: a spec that needs a kind of world
  looks for one (`SimTestHarness.alike`, `undivided()`), never trusting a seed.
- `test_autosave` waits on the wall clock (`STANDSTILL_MSEC`): it is not in
  `--fast`, and a stalled machine can fail it — run it again alone.
- UI changes are checked by looking at screenshots, at phone size;
  `screenshots.sh` leaves with 1 when a script error cut a part short.
- Census `--hash` prints fingerprints of state and chronicle: how a change
  proves it moved no history. A season costs 4.25 ms quiet, 4.21 eventful (seeds
  41 and 42, 600 years), 4.42 over 1,000 (seed 42); runs of one tree differ by
  more than the budget even on an idle machine, so run the two trees alternately
  several times or count instructions (`valgrind --tool=cachegrind`).
- Census `--pace` prints targets for a run of several worlds: one alone strays.
- A new `class_name` is only known after `--import`.
- GDScript here treats warnings as errors: give loop variables and values read
  out of a `Dictionary`/`Array` an explicit type (`for x: float in [...]`,
  `var s: String = d.get(...)`); `:=` on a Variant fails to parse.
- A script that fails to parse only shows up when something loads it: after
  editing UI scripts, load them (a throwaway spec that `load()`s each, or the
  Screenshot tool) before trusting a green test run.
- Do not edit files in a tree while a test run is reading them.
- Commit messages are English, as in `git log`: a plain sentence, then why.
