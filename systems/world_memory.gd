class_name WorldMemory
extends RefCounted

## Forgets the last world before another takes its place.
##
## A number of rules and screens keep what they last worked out in static
## variables. Most of them check that the world is still the same object before
## trusting it; some go by the seed, or by the tick, or by an event's id — and
## two worlds on the shelf can share all three, since the same seed can be begun
## twice and lived differently. So everything kept that way is dropped here, in
## one place, whenever a world is made or loaded.
##
## A new static cache of anything about the world belongs in this list.
## tests/specs/test_shelf.gd plays two worlds in turn to catch one that is not.

static func forget() -> void:
	# What the rules remember.
	Trade._roads = [] as Array[Dictionary]
	Trade._roads_of = null
	Offices._parts_signature = []
	Offices._parts = {}
	Offices._cache_tick = -1
	Offices._cache_world = null
	Offices._patron_gold = {}
	HouseNaming._uji_signature = []
	HouseNaming._uji = [] as Array[StringName]
	HouseRank._ctx = {}
	HouseRank._ctx_tick = -1
	HouseRank._ctx_world = null
	HouseRank._terms_signature = []
	HouseRank._terms = {}
	Greatness._taken_memo = {}
	Intrigue._bodies_signature = []
	Intrigue._bodies = {}
	Grudges._table_signature = []
	Grudges._table = {}
	Doctrines._sympathy_signature = []
	Doctrines._sympathy = {}
	Doctrines._living = []
	ChronicleText._names_world = null
	ChronicleText._names_people = -1
	ChronicleText._bearers = {}
	ChronicleText._accession_events = [] as Array[HistoryEvent]
	ChronicleText._accessions_read = 0
	ChronicleText._accessions_of = null
	ChronicleText._lost_lands = {}
	ChronicleText._losses_read = 0
	ChronicleText._losses_of = null
	EventNames._world = null
	EventNames._seen = 0
	EventNames._last = &""
	EventNames._names = {}
	EventNames._by_intrigue = {}
	EventNames._by_battle = {}
	EventNames._used = {}
	# What the screens and the history book remember.
	Sagas._world = null
	Sagas._seen = 0
	Sagas._last = &""
	Sagas._pairs = {}
	Sagas._within = {}
	Sagas._heirs = {}
	Sagas._weights = {}
	Sagas._asked = {}
	Sagas._asked_at = []
	DeedTales._cursor = RecordCursor.new()
	DeedTales._deeds = [] as Array[HistoryEvent]
	StateLand._world = null
	StateLand._log = [] as Array[HistoryEvent]
	StateLand._read = 0
	StateLand._turns = [] as Array[HistoryEvent]
	EraBook._cursor = RecordCursor.new()
	EraBook._noted = [] as Array[Dictionary]
	EraBook._cache = {}
	EraBook._cache_at = []
	EraBook._names_at = []
	EraBook._renamings = 0
	EraBook._titles = {}
	EraBook._reigns = [] as Array[Dictionary]
	LandRecord._world = null
	LandRecord._seen = 0
	LandRecord._last = &""
	LandRecord._held = {}
	LandRecord._vacant = {}
	LandRecord._raised = {}
	LandRecord._heads = {}
	LandRecord._told = {}
	Timeline._cursor = RecordCursor.new()
	Timeline._facts = {}
	NewsFeed._first_works = {}
	ChroniclePage._turning_cursor = RecordCursor.new()
	ChroniclePage._turning = []
	PowerHistory.clear()
	Heraldry._assigned = {}
	Heraldry._world_seed = -1
	Lineaments._genes = {}
	Lineaments._world = null
	Lineaments._world_seed = -1
	Portrait._meshes = {}
	Portrait._first_titles = {}
	Portrait._world = null
	Portrait._world_seed = -1
	LifeIndex._world = null
	LifeIndex._log = [] as Array[HistoryEvent]
	LifeIndex._read = 0
	LifeIndex._counted = 0
	LifeIndex._critical = 0
	LifeIndex._of_person = {}
	LifeIndex._of_house = {}
	LifeIndex._renamed = &""
	LifeIndex._ranks_folded = -(1 << 60)
	Biography._world = null
	Biography._at = []
	Biography._lives = {}
	Biography._epithets = {}
	# Whom the reader was following, there.
	Watchlist.forget()
