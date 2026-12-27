class_name SimConfig
extends RefCounted

## Central tuning constants. Gameplay balance lives here so it can be adjusted
## without hunting through systems.

# --- Time ---
const TICKS_PER_YEAR := 4          # one tick = one season
const DEFAULT_SECONDS_PER_TICK := 1.0
const MAX_TICKS_PER_FRAME := 30    # anti spiral-of-death clamp

# Cadence of expensive recomputation, in ticks.
const POWER_RECALC_EPOCH_TICKS := 10
const RULES_MIN_CHECK_INTERVAL := 4
const IDEOLOGY_DRIFT_EPOCH_TICKS := 10

# --- Resource economics (per settlement, per tick) ---
const ORE_YIELD_PER_CAPITA := 0.010
const WOOD_YIELD_PER_CAPITA := 0.014
const FOOD_YIELD_PER_CAPITA := 0.075
const FOOD_CONSUMPTION_PER_CAPITA := 0.060
# Stocks are spent as well as gathered, so a dial setting produces an
# equilibrium level rather than everything drifting to its ceiling forever.
const ORE_USE_PER_CAPITA := 0.008
const WOOD_USE_PER_CAPITA := 0.011
const STOCK_SPOILAGE := 0.010
## How much of the realm's spare food is moved to where it is needed each tick,
## and how much of it survives the journey.
const FOOD_SHARING_FRACTION := 0.35
## The same, in all: this much of what can be spared, or this much of what the
## hungry eat in a season, whichever is more; and the first again for each further
## town that lives by others' bread, out of what full granaries have no room for.
const FOOD_RELIEF_SHARE := 0.02
const FOOD_RELIEF_PER_MOUTH := 0.04
## The most any one place is sent, as a share of what it eats in a season: more
## than a mining town needs in an ordinary year, and well short of a harvest lost.
const FOOD_RELIEF_MOST := 0.30
## A town asks its realm for bread when its granary is emptier than the first of
## these, and gives or sells any only while it is fuller than the second. Neither
## is ever more than so many seasons of what it eats: a small town on good land
## has a granary it will not fill for a century. It asks for enough to grow on,
## or a place that lives by others' bread would stay for ever the size it began;
## and what it keeps is what lets it go on having children, or the farms would
## feed the mines until both were gone.
##
## Enough is what a town that buys its bread holds its numbers on (STORE_OF_A_BUYER),
## counted for one that has filled its ground. Any less, and its wagons stop at a
## smaller town than the one that grew while the country's granaries were full: it
## dwindles for a century, in peace, to where the last of them still comes.
const FOOD_ENOUGH_TO_LIVE := STORE_OF_A_BUYER / (BREAK_EVEN_SEASONS * GRANARY_OVER_LAND)
const FOOD_WANTED_SEASONS := 8.0
const FOOD_KEPT_BACK := 0.6
const FOOD_KEPT_SEASONS := 5.0
const FOOD_TRANSPORT_EFFICIENCY := 0.85
const WEALTH_PER_ORE := 0.35
const WEALTH_PER_WOOD := 0.20
## What it costs to keep what one has: a steady share, and a larger one the more
## there is, for the rich spend as the rich do. So there is no ceiling every town
## comes to rest under; where a town's wealth settles is set by what it earns.
const WEALTH_DECAY := 0.004
const WEALTH_LUXURY := 3.2e-6

# Stock ceilings keep unbounded accumulation (and unbounded power scores) in check.
const MAX_LOCAL_STOCK := 4000.0
## Far above anything a town reaches: a rail, not a resting place.
const MAX_WEALTH := 20000.0
## Food in store that the land lets a people live by, for each head it carries:
## 4.72 seasons of what they eat, at which births and deaths come out even. Past
## that more bread does not bring more children, so this is what bounds a town,
## and a town comes to rest at its capacity while it is fed.
const LAND_FEEDS_PER_HEAD := BREAK_EVEN_SEASONS * FOOD_CONSUMPTION_PER_CAPITA
const BREAK_EVEN_SEASONS := 4.72
## A granary holds this many times that: what a place has against bad years.
const GRANARY_OVER_LAND := 1.6
## Every place in a world made before places differed had room for 3000 of food.
const CAPACITY_BEFORE_TERRAIN := 3000.0 / LAND_FEEDS_PER_HEAD

# --- Trade along the roads (see Trade) ---
## How much of the way to being equally stocked two neighbours go in a year.
const TRADE_FOOD_RATE := 0.06
## The share of its ore or timber a town sells along one road in a year.
const TRADE_GOODS_RATE := 0.03
## Between two states at peace, what the customs post leaves.
const TRADE_TOLL := 0.6
const TRADE_UNREST_CLOSES := 0.6
const TRADE_FOOD_UNDER_UNREST := 0.25
## Monsters keep the carts at home above this, on a road as long as this.
const TRADE_MONSTERS_CLOSE := 0.55
const TRADE_LONG_ROAD := 0.4
## Where they shut a road, the share of a load of bread that still comes through
## under arms: too little to feed a town, enough that a mining one does not die out.
const TRADE_FOOD_UNDER_ARMS := 0.25
const TRADE_VALUE_OF_FOOD := 0.05
## What each end earns of the worth of what passed, and the most one road brings.
const TRADE_PROFIT := 1.0
const TRADE_MOST_PROFIT := 100.0
const TRADE_SMOOTHING := 0.2
## What the fields of a town yield while a front lies across every road to it:
## those outside the walls go half tended.
const SIEGE_HARVEST := 0.87

# --- Population ---
const BASE_BIRTH_RATE := 0.0075
const BASE_DEATH_RATE := 0.0055
## So many seasons of food in store and people have all the children they would.
const FOOD_FOR_EVERY_CHILD := 8.0
## Past what keeps births and deaths even, children come this much faster with each
## season more in store: a town short a tenth of its people by a plague has them
## again in a generation, not in two centuries.
const ROOM_TO_GROW := 10.0
## A town that lives by others' bread is never as well stocked as one with fields.
## With this many seasons in store and a road open its people hold their numbers —
## one season less, and that counts for nothing — and room to grow, up to the
## third, counts with them for the second as much as with a farming town. Without
## that a mining town that lost a tenth would sit at its smaller size for good.
const STORE_OF_A_BUYER := 4.0
const ROOM_FOR_A_BUYER := 0.75
const MOST_ROOM_FOR_A_BUYER := 0.5
const STARVATION_DEATH_RATE := 0.018
## Land once cleared draws people back. A town that stands below a line fills again,
## the faster the emptier it is, by up to RESETTLING_RATE of itself a season:
## children raised, and whoever comes for a house with nobody in it. It is mostly how
## a hardship passes. The line is the higher of two.
##
## One is what the town itself once held, or would by now if it had gone on growing
## with the country (SettlementState.peak): REMEMBERED_SHARE of it, low enough that what a war costs a town in ordinary years is left to the
## years; or all of it while the country as a whole has been struck down, holding no
## more than COUNTRY_STRUCK_DOWN of what its towns once held together, which wears
## off as the country comes up to COUNTRY_STANDS.
##
## The other is CLEARED_SHARE of its ground — of as much of it as the country round
## it has peopled, in a young one; of all of it once the ground has long been broken
## (none of it to speak of for two centuries, all from the fourth on). The years count
## for a country that cannot say what it held: one saved, brought low, before anybody
## counted, or one that has never been let grow.
const CLEARED_FROM_YEAR := 200.0
const CLEARED_BY_YEAR := 400.0
const CLEARED_SHARE := 0.6
const REMEMBERED_SHARE := 0.7
const COUNTRY_STANDS := 0.89
const COUNTRY_STRUCK_DOWN := 0.84
const RESETTLING_RATE := 0.025
const MIN_POPULATION := 20
const MAX_POPULATION := 20000

# --- Unrest ---
# Unrest chases a target set by current conditions rather than accumulating, so
# it can pin at 1.0 only while things are genuinely catastrophic, and eases as
# soon as they improve.
const UNREST_FROM_STARVATION := 0.85
const UNREST_FROM_MONSTERS := 0.55
## And what a country believes, where it does not all believe the same thing. A
## valley that has taken up a new faith while the family set over it keeps the
## old one does what it is told slowly.
const UNREST_FROM_FAITH := 0.34
const UNREST_ADJUST_RATE := 0.012
## Where a calamity or a blessing has been called down on one place alone, the
## mood there moves this many times as fast: at the ordinary pace most of them
## would be over before anybody had noticed.
const REGIONAL_MOOD_RATE := 2.5
## The angriest the hardship of such a calamity can by itself make a place. Below
## Incidents.UPRISING_UNREST, and it has to stay there.
const HARDSHIP_CEILING := 0.55

# --- Monsters ---
const MONSTER_BASE_GROWTH := 0.012
const MONSTER_CARRYING_CAPACITY := 1200.0
const MONSTER_CULL_PER_POWER := 0.25   # how effectively hunter power suppresses monsters
const MONSTER_RAID_DAMAGE := 0.0018    # extra per-tick mortality at maximum threat
## Monsters seep back into the world even after being wiped out. Growth alone is
## multiplicative, so without this a single effective purge would end the threat
## permanently — and with it every institution that exists to answer it.
const MONSTER_BASELINE_SPAWN := 0.9

# --- Notable individuals ---
const ADULT_AGE_YEARS := 16
const MAX_AGE_YEARS := 95
const BASE_FERTILITY_PER_TICK := 0.059
const MARRIAGE_CHANCE_PER_TICK := 0.10
## The named begin to die of a harvest below this share of the ordinary.
const FAMINE_REACHES_THE_GREAT := 0.6

# --- Organization membership ---
# Share of the population each kind of institution can draw on, split between
# organizations of that kind by their relative power. Without this every schism
# would shrink its parent forever and the world would end up as a crowd of
# five-member remnants.
const MEMBERSHIP_SHARE := {
	0: 0.12,   # GUILD
	1: 0.012,  # HOUSE
	2: 0.22,   # FACTION
	3: 0.06,   # POLITICAL_SYSTEM
	4: 0.30,   # RELIGION — a faith counts everyone who holds it, not a membership roll
}
const MEMBERSHIP_ADJUST_FRACTION := 0.06
## Below this a non-root organization is considered to have died out.
const ORG_DISSOLVE_MEMBERS := 3
## A society can only sustain so many parallel institutions of one kind. Without
## a ceiling, drift-driven schisms compound into a crowd of indistinguishable
## splinters and the lineage tree stops being readable.
const MAX_ACTIVE_ORGS_PER_KIND := 7
## Families are the exception, and by a long way. A country has a handful of
## guilds and dozens of households; capping houses at the same number as guilds
## makes extinction a one-way ratchet, because no cadet branch can ever form to
## replace a line that has died out, and the world grinds down to exactly the cap.
const MAX_ACTIVE_HOUSES := 40
## ...except that a society always has room for something it has never had
## before. A branch that invents a kind of institution the world does not yet
## contain may exceed the ceiling by this much; a plain splinter may not. Without
## the exception a world that has already filled its quota with lookalike
## factions can never produce a new politics, however badly it needs one.
const NEW_ARCHETYPE_HEADROOM := 2
## And no more than this many bodies of any one archetype. A society sustains a
## few rival lodges of the same trade, not seven — without the cap, whichever
## archetype the world currently rewards splits over and over until every faction
## in the country is a variation on the same one, which is exactly the sameness
## the archetypes exist to avoid.
const MAX_ACTIVE_PER_ARCHETYPE := 3

## Retainer houses attached to each founding noble house. They are the rank
## between the people and the nobility: near enough to the great families to
## matter, far enough to resent it.
const RETAINERS_PER_HOUSE := 3

## Longest name the player may give a place or an institution.
const MAX_NAME_LENGTH := 24

# --- History log / saves ---
const HISTORY_SEGMENT_EVENT_CAP := 1000
const HISTORY_HOT_WINDOW_TICKS := 2000
const COMPACTION_EPOCH_BUCKET_TICKS := 400
