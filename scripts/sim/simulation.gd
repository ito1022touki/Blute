class_name Simulation
extends RefCounted
## The whole game state and the turn loop. No nodes, no drawing: the map view
## and HUD read from here, and tests and the spectator mode run it headless.
##
## Subsystems live in their own files and share this object:
##   Economy (income, growth, building, research), Military (ancient units and
##   modern fronts), Diplomacy (wars, peace, alliances), Politics (ideology,
##   governments, crises, civil wars, events, routes), AI.

signal turn_finished(turn: int)
signal notified(text: String, kind: String)
signal event_fired(nation_id: int, event: Dictionary)
signal civil_war_started(old_id: int, new_id: int)
signal peace_offered(offer: Dictionary)
signal map_changed()
signal units_changed()
## Real time: a month has passed (the HUD refreshes on it).
signal month_passed()

const SAVE_VERSION := 2   ## 2: peoples (민족) layer; a version 1 save is migrated on load
const PROVINCES_JSON := "res://data/map/provinces.json"
const PROVINCE_IDS := "res://data/map/province_ids.png"
const SEA_LINKS := "res://data/map/sea_links.json"

var rules := Rules.new()
var map: MapData
var nations := NationRegistry.new()
var economy: Economy
var military: Military
var civ: CivCombat
## true: the old stack battles (with the tactical battle screen) instead of unit-per-province combat
var classic_combat := false
var diplomacy: Diplomacy
var politics: Politics
var ai: AI
var cities: Cities
var officers: Generals
var rulers: Rulers
var legacy: Legacy
var campaign: Campaign
var fronts: Fronts
var history: History
var ethnicity: Ethnicity

## Real time with pause (the game): days pass, armies march and fight day by day,
## the economy runs monthly and the slow world (politics, diplomacy, rulers) in
## the old ten-year steps, each nation on its own month so the load is spread.
## Off for tests and old saves: end_turn() still plays the ten-year turn.
var realtime := false
var player_auto_build := false   ## the player's cities choose their own buildings (settings)
var player_auto_pick := false    ## the player's research and 노선 are chosen for them (settings "연구·노선 자동 선택")
var pick_queue := {"tech": [], "route": []}  ## what the player queued on the skill-tree page, taken in order as slots empty
var player_auto_army := false    ## simple view: a war gives the player an army on its front by itself
var day := 0                       ## days since the game began (realtime), 30 to a month, 360 to a year
var year0 := -200.0
var day_frac := 0.0                ## the part of the current day already shown (drawing only)
const DAYS_PER_MONTH := 30
const DAYS_PER_YEAR := 360
const MONTHS_PER_TURN := 120       ## one old turn = ten years

var scenario_id := ""
var era := "ancient"
var turn := 0
var year := -200.0
var player := 0                    ## nation id the human plays; 0 = spectator
var rng := RandomNumberGenerator.new()

# per-province state (index = province id)
var pop := PackedFloat32Array()        ## thousands of people
var pop_cap := PackedFloat32Array()    ## base carrying capacity (thousands)
var urban := PackedFloat32Array()      ## thousands living in the province's towns (part of pop)
var projects := {}           ## nid -> national project for spare production (NationProjects)
var project_bank := {}       ## nid -> drill experience not yet given out
var project_city := {}       ## nid -> the city its "도시 키우기" grows
var project_share := {}      ## nid -> share of monthly production given to the project first (1.2.1)
var city_grower := {}        ## pid -> nid whose project grew it: lost on conquest (1.2.1)
var city_growth := {}        ## pid -> lasting urban share a realm's project added
var fertility := PackedFloat32Array()  ## food per farming thousand, see Economy.fertility
var controller := PackedInt32Array()   ## who holds it now (differs from owner when occupied)
var buildings := PackedInt32Array()    ## bit mask, bit = Rules.buildings index
var wonder_at := {}                     ## wonder id -> province where it stands (derived from buildings)
var build_item := PackedInt32Array()   ## building index under construction, -1 none, -2 settling
var build_left := PackedInt32Array()
var build_by := PackedInt32Array()     ## who is building / settling
var build_owed := PackedFloat32Array()  ## work still to pay for the building in progress (CityWorks)
var build_order: Array = []             ## provinces with a work, by start: the first is fed first
var build_queue := {}                   ## pid -> [building index, ...] waiting for the slot
var core := PackedInt32Array()         ## nation whose homeland this is
var siege := PackedInt32Array()        ## siege progress (ancient)

var ctrl_ver := 0                     ## bumped whenever a province changes hands (for caches)
var sea_links := {}                    ## province id -> Array of province ids
var sea_routes = preload("res://scripts/sim/sea_routes.gd").new()  ## harbors + water lanes for ships
var sea_zones = preload("res://scripts/sim/sea_zones.gd").new()  ## big named seas: zone_of(pid), control(z)
var units: Array = []                  ## ancient armies, see Military
var next_unit_id := 1
var recruit_queue: Array = []
var wars: Array = []                   ## see Diplomacy
var next_war_id := 1
var truces := {}                       ## "a:b" -> turn the truce ends
var relations := {}                    ## "a:b" -> -100..100
var alliances := {}                    ## "a:b" -> true
var pending_events: Array = []         ## events waiting for the player's choice
var events_seen: Dictionary = {}       ## event id -> turn the player last saw it (no quick repeats)
var pending_peace: Array = []          ## AI peace offers waiting for the player
var log_lines: Array = []              ## recent notifications {turn, text, kind}
var stats_history: Array = []          ## spectator statistics
var generals: Array = []               ## named commanders, see Generals
var next_general_id := 1
var battles: Array = []                ## recent battle reports, see Military.battle
var next_battle_id := 1
var tributes: Array = []               ## {from, to, share, left}: peace terms paid each turn

var _stat_cache := {}
var _prov_index := {}
var _prov_index_valid := false


func _init() -> void:
	nations.ownership_changed.connect(func(_ids): _prov_index_valid = false)
	economy = Economy.new(self)
	military = Military.new(self)
	civ = CivCombat.new(self)
	diplomacy = Diplomacy.new(self)
	politics = Politics.new(self)
	ai = AI.new(self)
	cities = Cities.new(self)
	officers = Generals.new(self)
	rulers = Rulers.new(self)
	legacy = Legacy.new(self)
	campaign = Campaign.new(self)
	fronts = Fronts.new(self)
	history = History.new(self)
	ethnicity = Ethnicity.new(self)


## Load rules and map once. Pass an already loaded MapData to share it with the view.
func setup(map_data: MapData = null) -> Error:
	var err := rules.load_all()
	if err != OK:
		return err
	if map_data == null:
		map_data = MapData.new()
		err = map_data.load_from(PROVINCES_JSON, PROVINCE_IDS)
		if err != OK:
			return err
	map = map_data
	sea_links.clear()
	var sl = Rules.read_json(SEA_LINKS)
	if sl != null:
		for pair in sl["links"]:
			var a := int(pair[0])
			var b := int(pair[1])
			if not sea_links.has(a):
				sea_links[a] = []
			if not sea_links.has(b):
				sea_links[b] = []
			sea_links[a].append(b)
			sea_links[b].append(a)
	_load_sea_routes()
	return OK


## Keep only sea crossings that a ship can sail by water (see tools/build_sea_routes.py).
func _load_sea_routes() -> void:
	sea_routes.load_data()
	sea_zones.sim = self
	sea_zones.load_data()
	sea_routes.add_river_lanes(sea_zones.river_lanes, sea_zones.river_ports)
	if not sea_routes.loaded:
		return
	for a in sea_links.keys():
		var keep: Array = []
		for b in sea_links[a]:
			if sea_routes.has_route(int(a), int(b)):
				keep.append(b)
		if keep.is_empty():
			sea_links.erase(a)
		else:
			sea_links[a] = keep


# ------------------------------------------------------------------ new game

func new_game(scenario_path: String, player_tag := "", seed_value := 0) -> Error:
	var data = Rules.read_json(scenario_path)
	if typeof(data) != TYPE_DICTIONARY:
		return ERR_PARSE_ERROR
	rng.seed = seed_value if seed_value != 0 else int(Time.get_unix_time_from_system())
	scenario_id = data.get("id", "")
	era = data.get("era", "ancient")
	turn = 0
	year = float(data.get("start_year", -200))
	year0 = year
	day = 0
	day_frac = 0.0
	units.clear()
	civ.reset()
	campaign.reset()
	fronts.reset()
	history.reset()
	history.register_events()
	military._reach_day = -1
	recruit_queue.clear()
	wars.clear()
	if diplomacy != null:
		diplomacy.touch_wars()
	truces.clear()
	relations.clear()
	alliances.clear()
	pending_events.clear()
	events_seen.clear()
	pending_peace.clear()
	log_lines.clear()
	stats_history.clear()
	generals.clear()
	officers._recent.clear()
	battles.clear()
	tributes.clear()
	next_general_id = 1
	next_battle_id = 1
	next_unit_id = 1
	next_war_id = 1
	player = 0
	pick_queue = {"tech": [], "route": []}

	var n_prov := map.max_id + 1
	nations.setup(map.max_id)
	pop = PackedFloat32Array()
	pop.resize(n_prov)
	pop_cap = PackedFloat32Array()
	pop_cap.resize(n_prov)
	controller = PackedInt32Array()
	controller.resize(n_prov)
	buildings = PackedInt32Array()
	buildings.resize(n_prov)
	build_item = PackedInt32Array()
	build_item.resize(n_prov)
	build_item.fill(-1)
	build_left = PackedInt32Array()
	build_left.resize(n_prov)
	build_by = PackedInt32Array()
	build_by.resize(n_prov)
	build_owed = PackedFloat32Array()
	build_owed.resize(n_prov)
	build_order = []
	build_queue = {}
	projects = {}
	project_bank = {}
	project_city = {}
	city_growth = {}
	project_share = {}
	city_grower = {}
	core = PackedInt32Array()
	core.resize(n_prov)
	siege = PackedInt32Array()
	siege.resize(n_prov)

	var pops: Array = data.get("province_pop", [])
	for pid in range(1, n_prov):
		pop[pid] = float(pops[pid]) if pid < pops.size() else 1.0
		pop[pid] = maxf(pop[pid], 0.3)
		pop_cap[pid] = economy.base_cap(pid)
	cities.load_era(era)
	cities.init_urban()
	economy.init_fertility()

	var ideos: Array = rules.era_ideologies(era)
	for entry in data["nations"]:
		var nid := nations.create_nation(entry["tag"], entry["name"], Color.html(entry["color"]))
		var n: NationRegistry.Nation = nations.get_nation(nid)
		n.name_en = entry.get("name_en", "")
		n.culture = entry.get("culture", "generic")
		n.gov = entry.get("gov", ideos[0])
		n.support = {}
		for k in ideos:
			n.support[k] = float(entry.get("support", {}).get(k, 5.0))
		politics.normalize_support(n)
		n.capital = int(entry.get("capital", 0))
		var ids := PackedInt32Array()
		for pid in entry["provinces"]:
			ids.append(int(pid))
		nations.transfer(ids, nid)
		for pid in ids:
			controller[pid] = nid
			ctrl_ver += 1
			core[pid] = nid
		n.route_set = politics.default_route_set(n)
		economy.init_nation(n)
		for t in entry.get("techs", []):
			n.techs[String(t)] = true     # e.g. island peoples start able to sail
	for n in nations.nations.values():
		if n.tag == player_tag:
			player = n.id
	diplomacy.init_relations()
	_stat_cache.clear()
	if era == "ancient":
		military.spawn_starting_armies()
		officers.init_all()
	else:
		military.spawn_starting_divisions()
	rulers.init_all()
	rebuild_wonders()
	legacy.reset()
	ethnicity.reset()
	for n in nations.nations.values():
		ethnicity.of_nation(n.id)
	ethnicity.init_distribution()
	map_changed.emit()
	units_changed.emit()
	return OK


# ------------------------------------------------------------------ turn loop

func end_turn() -> void:
	military.resolve_all_pending()
	military.settle_losses()
	_stat_cache.clear()
	var order := alive_nations()
	if civ.on():
		civ.begin_ai_phase()
	# AI decisions first, then everybody's orders resolve together.
	for n in order:
		if n.id != player:
			ai.plan(n)
	var pn := player_nation()
	if pn != null and pn.is_alive():
		ai.auto_orders(pn)
	military.resolve_movement()
	military.resolve_sieges()
	military.settle_losses()
	economy.process_turn()
	diplomacy.process_turn()
	politics.process_turn()
	diplomacy.watch_player()
	if era == "ancient":
		officers.process_turn()
	rulers.process_turn()
	_stat_cache.clear()
	turn += 1
	year += float(rules.eras[era]["years_per_turn"])
	legacy.process_turn()
	history.monthly()
	ethnicity.decade()
	_record_stats()
	turn_finished.emit(turn)


# ------------------------------------------------------------------ real time

func month_index() -> int:
	return day / DAYS_PER_MONTH


## Month of the year, 0 = the first.
func month_of_year() -> int:
	return month_index() % 12


## One day of the world. The game calls this many times a second at high speed.
func advance_day() -> void:
	var _p := Prof.t()
	campaign.tick_day()
	Prof.add("sim: campaign day", _p)
	_p = Prof.t()
	fronts.tick_day()
	Prof.add("sim: fronts day", _p)
	FleetsRule.tick_day(self)     # fleet missions and winter storms (fleets.gd)
	day += 1
	diplomacy.surrender.daily()   # capitulation at 80% happens the same day
	year = year0 + float(day) / DAYS_PER_YEAR
	_p = Prof.t()
	campaign.tick_week_part(day % 7)       # each division's week falls on its own day
	if day % 7 == 0:
		campaign._sieges()
		campaign._training()
	Prof.add("sim: campaign week", _p)
	_p = Prof.t()
	_plan_armies()
	Prof.add("sim: plan armies", _p)
	_p = Prof.t()
	economy.process_month_part(day % DAYS_PER_MONTH)
	Prof.add("sim: economy part", _p)
	military.settle_losses()      # the day's fallen, taken from the whole realm
	if day % DAYS_PER_MONTH == 0:
		_p = Prof.t()
		_month()
		Prof.add("sim: month", _p)


## Armies are re-planned once a week, a seventh of the nations each day, so no
## single day carries every war's pathfinding.
func _plan_armies() -> void:
	var wd := day % 7
	for n in alive_nations():
		if n.id % 7 != wd:
			continue
		if n.id == player:
			ai.auto_orders(n)
		else:
			ai.operate(n)
	_stat_cache.clear()


func _month() -> void:
	_stat_cache.clear()
	var mi := month_index()
	var _p := Prof.t()      # the books themselves are kept a nation a day (advance_day)
	_p = Prof.t()
	diplomacy.monthly()
	Prof.add("sim: m diplomacy", _p)
	_p = Prof.t()
	# each nation has its yearly review in its own month, and its ten-year one in its own year
	for n in alive_nations():
		if n.id % 12 == mi % 12:
			if n.id != player:
				ai.yearly(n)
			elif player_auto_build:
				ai.build_for_player(n)
			economy.yearly(n)
			TidyBorders.drift_nation(self, n)     # small walled-in bits go over (tidy_borders.gd)
		if n.id % MONTHS_PER_TURN == mi % MONTHS_PER_TURN:
			if n.id != player:
				ai.decade(n)
			politics.nation_review(n)
	if realtime:
		for n in nations.nations.values():
			if n.is_alive() or n.exiled:
				politics.route_month(n, mi)
	Prof.add("sim: m nations", _p)
	_p = Prof.t()
	if mi % 12 == 0:
		economy.process_year()
	Prof.add("sim: m year", _p)
	_p = Prof.t()
	history.monthly()
	Prof.add("sim: m history", _p)
	_p = Prof.t()
	ethnicity.monthly(mi)
	Prof.add("sim: m peoples", _p)
	if mi % MONTHS_PER_TURN == 0:
		_decade()
	_stat_cache.clear()
	month_passed.emit()


## "해마다" in real time, "턴마다" in turns: for yields shown per step.
func each_word() -> String:
	return "해마다" if realtime else "턴마다"


## A count of ten-year steps in words: "30년" in real time, "3턴" in turns.
func decades_text(n: int) -> String:
	return ("%d년" % (n * 10)) if realtime else ("%d턴" % n)


## The old turn: what moves in ten-year steps.
func _decade() -> void:
	politics.world_turn()
	diplomacy.process_turn()
	diplomacy.watch_player()
	if era == "ancient":
		officers.process_turn()
	rulers.process_turn()
	economy.process_decade()
	_stat_cache.clear()
	turn += 1
	ethnicity.chronicle_decade()
	legacy.process_turn()
	_record_stats()
	turn_finished.emit(turn)


## One of the five largest nations by land: their wars and falls are world news.
func is_major(nid: int) -> bool:
	var n := nation(nid)
	if n == null or not n.is_alive():
		return false
	var above := 0
	for o in alive_nations():
		if o.province_count > n.province_count:
			above += 1
			if above >= 5:
				return false
	return true


func alive_nations() -> Array:
	var out := []
	for n in nations.nations.values():
		if n.is_alive():
			out.append(n)
	return out


func nation(nid: int) -> NationRegistry.Nation:
	return nations.get_nation(nid)


func player_nation() -> NationRegistry.Nation:
	return nations.get_nation(player) if player != 0 else null


## What a place is called in text: its main town's name for the era when it has one
## (왕검성, not 남포특별시; 로마, not 로마 2), else the province's own name.
func place_name(pid: int) -> String:
	if pid <= 0:
		return ""
	if cities != null:
		var c := cities.main_city(pid)
		if not c.is_empty() and String(c.get("name", "")) != "":
			return String(c["name"])
		var a := cities.area_name(pid)
		if a != "":
			return a
	return plain_province_name(pid)


static var _split_num := RegEx.create_from_string(" \\d+$")

## A province's name without the number a split region carries ("로마 2" reads "로마").
func plain_province_name(pid: int) -> String:
	return _split_num.sub(String(map.get_province(pid).get("name", "")), "")


func years_label(y: float = INF) -> String:
	if y == INF:
		y = year
	if era == "modern":
		# quarterly turns: show the month the quarter starts in
		var yf := floori(y + 0.001)
		var month := int(round((y - yf) * 12.0)) + 1
		return "%d년 %d월" % [yf, clampi(month, 1, 12)]
	if realtime:
		var yf2 := floori(y + 0.00001)
		return "기원전 %d년" % -yf2 if yf2 < 0 else "서기 %d년" % (yf2 + 1)
	var yi := int(round(y))
	if yi < 0:
		return "기원전 %d년" % -yi
	return "서기 %d년" % maxi(yi, 1)


## The day in full for the real-time clock: "기원전 200년 3월 14일".
func date_label() -> String:
	var d := day % DAYS_PER_YEAR
	return "%s %d월 %d일" % [years_label(), d / DAYS_PER_MONTH + 1, d % DAYS_PER_MONTH + 1]


func era_rule(key: String) -> Variant:
	return rules.eras[era].get(key)


## A line for the chronicle. `pid` is where it happened (the map can go
## there), `tag` names the kind of happening for alerts: capture, war_declared,
## coup, revolution, civil_war, collapse, election, battle.
func notify(text: String, kind := "info", about: Array = [], pid := -1, tag := "") -> void:
	ethnicity.on_notify(text, kind, about, tag)      # the people's own chronicle keeps what touches it
	# Only things that touch the player (or everything in spectator mode) are kept.
	if player != 0 and not about.is_empty() and not (player in about) and kind != "world":
		return
	log_lines.append({"turn": turn, "year": years_label(), "text": text, "kind": kind,
		"pid": pid, "tag": tag, "about": about.duplicate()})
	if log_lines.size() > 200:
		log_lines.pop_front()
	notified.emit(text, kind)


# ------------------------------------------------------------------ stats

## Sum of a stat over techs, ruling ideology and modifiers ("tax" -> 0.15 means +15%).
func stat(n: NationRegistry.Nation, key: String) -> float:
	var cache: Dictionary = _stat_cache.get(n.id, {})
	if cache.is_empty():
		cache = _build_stats(n)
		_stat_cache[n.id] = cache
	return float(cache.get(key, 0.0))


func invalidate_stats(n: NationRegistry.Nation) -> void:
	_stat_cache.erase(n.id)


func _build_stats(n: NationRegistry.Nation) -> Dictionary:
	var out := {}
	for t in n.techs:
		_add_stats(out, rules.tech(t).get("stats", {}))
	_add_stats(out, rules.ideologies.get(n.gov, {}).get("stats", {}))
	for m in n.modifiers:
		_add_stats(out, m.get("stats", {}))
	_add_stats(out, PeopleTraits.ability_stats(self, n))      # the people's own ability
	# a wonder serves whoever holds its city
	for bid in wonder_at:
		if nations.owner_of[int(wonder_at[bid])] == n.id:
			_add_stats(out, rules.building(bid).get("national", {}))
	out["_"] = true
	return out


func _add_stats(out: Dictionary, s: Dictionary) -> void:
	for k in s:
		out[k] = float(out.get(k, 0.0)) + float(s[k])


func rebuild_wonders() -> void:
	wonder_at.clear()
	for i in rules.buildings.size():
		if not rules.buildings[i].get("wonder", false):
			continue
		for pid in range(1, buildings.size()):
			if (buildings[pid] >> i) & 1 == 1:
				wonder_at[rules.buildings[i]["id"]] = pid
				break


## Wonders held by a nation: [[id, pid], ...]
func wonders_of(nid: int) -> Array:
	var out := []
	for bid in wonder_at:
		if nations.owner_of[int(wonder_at[bid])] == nid:
			out.append([bid, int(wonder_at[bid])])
	return out


func has_building(pid: int, bid: String) -> bool:
	var idx: int = rules.building_index.get(bid, -1)
	return idx >= 0 and (buildings[pid] >> idx) & 1 == 1


func building_stat(pid: int, key: String) -> float:
	var mask := buildings[pid]
	if mask == 0:
		return 0.0
	var total := 0.0
	for i in rules.buildings.size():
		if (mask >> i) & 1 == 1:
			total += float(rules.buildings[i].get("stats", {}).get(key, 0.0))
	return total + PeopleTraits.building_extra(self, pid, key)


func provinces_of(nid: int) -> PackedInt32Array:
	if not _prov_index_valid:
		_prov_index.clear()
		var owner_of := nations.owner_of
		for pid in range(1, owner_of.size()):
			var o := owner_of[pid]
			if o == 0:
				continue
			if not _prov_index.has(o):
				_prov_index[o] = PackedInt32Array()
			_prov_index[o].append(pid)
		_prov_index_valid = true
	return _prov_index.get(nid, PackedInt32Array())


func total_pop(nid: int) -> float:
	var t := 0.0
	for pid in provinces_of(nid):
		t += pop[pid]
	return t


func neighbors_of(pid: int) -> Array:
	return map.get_province(pid).get("neighbors", [])


## Does a great river run between these neighbouring provinces? (see Rivers)
func river_between(a: int, b: int) -> bool:
	return Rivers.between(a, b)


## Nations that share a land border (or a sea link) with this one.
func neighbor_nations(nid: int, include_sea := true) -> Dictionary:
	var out := {}
	var owner_of := nations.owner_of
	for pid in provinces_of(nid):
		for q in neighbors_of(pid):
			var o := owner_of[q]
			if o != 0 and o != nid:
				out[o] = true
		if include_sea and sea_links.has(pid):
			for q in sea_links[pid]:
				var o2 := owner_of[q]
				if o2 != 0 and o2 != nid:
					out[o2] = true
	return out


func pair_key(a: int, b: int) -> String:
	return "%d:%d" % [mini(a, b), maxi(a, b)]


# ------------------------------------------------------------------ effects

## Apply an effects dictionary (routes, events, crisis responses) to a nation.
func apply_effects(n: NationRegistry.Nation, eff: Dictionary) -> void:
	for key in eff:
		var v = eff[key]
		match key:
			"gold":
				n.gold += float(v)
			"stability":
				n.stability = clampf(n.stability + float(v), 0.0, 100.0)
			"discontent":
				n.discontent = clampf(n.discontent + float(v), 0.0, 100.0)
			"war_exhaustion":
				n.war_exhaustion = clampf(n.war_exhaustion + float(v), 0.0, 100.0)
			"manpower":
				n.manpower = maxf(0.0, n.manpower + float(v))
			"research":
				n.research_progress += float(v)
			"support":
				for ideo in v:
					politics.shift_support(n, politics.resolve_ideology(n, ideo), float(v[ideo]))
			"modifier":
				add_modifier(n, v)
			"units":
				military.spawn_units(n, int(v))
			"divisions":
				if era_rule("war_mode") == "fronts":
					n.divisions += float(v)
			"claims":
				diplomacy.add_claims(n, v)
			"pop_growth":
				for pid in provinces_of(n.id):
					pop[pid] = maxf(0.3, pop[pid] * (1.0 + float(v)))
			"set_gov":
				var target: String = n.previous_gov if v == "previous" else String(v)
				if target != "" and target in rules.era_ideologies(era):
					politics.change_government(n, target, "choice")
			"relations_neighbors":
				for other in neighbor_nations(n.id):
					diplomacy.change_relation(n.id, other, float(v))
			"relations_tag":
				for tag in v:
					var o := nation_by_tag(tag)
					if o != null:
						diplomacy.change_relation(n.id, o.id, float(v[tag]))
			"ally_tag":
				var a := nation_by_tag(v)
				if a != null and a.is_alive() and diplomacy.relation(n.id, a.id) >= 20 and not diplomacy.at_war_with(n.id, a.id):
					diplomacy.make_alliance(n.id, a.id)
			"tech":
				if rules.tech_index.has(v):
					n.techs[v] = true
			"ruler_trait":
				rulers.add_trait(n, String(v))
			"transform":
				history.transform(n, String(v))
			"keep_course":
				history.keep_course(n, String(v))
			"build":
				var idx: int = rules.building_index.get(v, -1)
				if idx >= 0 and n.capital > 0:
					buildings[n.capital] |= 1 << idx
	invalidate_stats(n)


## Game difficulty, chosen once at the start: 0 easy helps the player, 2 hard helps everyone else.
const DIFFICULTY_NAMES := ["쉬움", "보통", "어려움"]

func apply_difficulty(player_id: int, level: int) -> void:
	var me := nation(player_id)
	if me == null:
		return
	if level == 0:
		add_modifier(me, {"id": "difficulty", "name": "게임 난이도: 쉬움", "turns": 0,
			"stats": {"tax": 0.25, "production": 0.2, "manpower": 0.25, "combat": 0.1}})
	elif level == 2:
		for n in alive_nations():
			if n.id != player_id:
				add_modifier(n, {"id": "difficulty", "name": "게임 난이도: 어려움", "turns": 0,
					"stats": {"tax": 0.15, "manpower": 0.15, "combat": 0.1}})


func add_modifier(n: NationRegistry.Nation, m0: Dictionary) -> void:
	var m := m0.duplicate(true)
	m["turns"] = int(m.get("turns", 0))
	for i in n.modifiers.size():
		if n.modifiers[i].get("id") == m.get("id"):
			n.modifiers[i] = m.duplicate(true)
			invalidate_stats(n)
			return
	n.modifiers.append(m.duplicate(true))
	invalidate_stats(n)


func check_conditions(n: NationRegistry.Nation, cond: Dictionary) -> bool:
	for key in cond:
		var v = cond[key]
		match key:
			"ideology":
				if not (n.gov in v):
					return false
			"not_ideology":
				if n.gov in v:
					return false
			"tag":
				if not (n.tag in v):
					return false
			"culture":
				if not (n.culture in v):
					return false
			"at_war":
				if diplomacy.is_at_war(n.id) != bool(v):
					return false
			"min_stability":
				if n.stability < float(v):
					return false
			"max_stability":
				if n.stability > float(v):
					return false
			"min_discontent":
				if n.discontent < float(v):
					return false
			"min_war_exhaustion":
				if n.war_exhaustion < float(v):
					return false
			"min_provinces":
				if n.province_count < int(v):
					return false
			"has_tech":
				if not n.techs.has(v):
					return false
			"min_support":
				for ideo in v:
					if float(n.support.get(ideo, 0.0)) < float(v[ideo]):
						return false
			"neighbor_tag":
				var o := nation_by_tag(v)
				if o == null or not neighbor_nations(n.id).has(o.id):
					return false
			"turn_max":
				if turn > int(v):
					return false
			"turn_min":
				if turn < int(v):
					return false
			"min_year":
				if year < float(v):
					return false
			"exiled":
				if n.exiled != bool(v):
					return false
			"never":
				if bool(v):
					return false
			"min_ruler_age":
				if int(n.ruler.get("age", 0)) < int(v):
					return false
			"min_warscore":
				if diplomacy.best_warscore(n.id) < float(v):
					return false
	return true


## Korean particle after a word: jo("로마", "가") -> "로마가", jo("한", "가") -> "한이".
## Pairs: 가 (이/가), 를 (을/를), 는 (은/는), 와 (과/와), 로 (으로/로).
static func jo(word: String, p: String) -> String:
	var pairs := {"가": ["이", "가"], "이": ["이", "가"], "를": ["을", "를"], "는": ["은", "는"], "와": ["과", "와"], "로": ["으로", "로"]}
	if word.is_empty() or not pairs.has(p):
		return word + p
	var c := word.unicode_at(word.length() - 1)
	if c < 0xAC00 or c > 0xD7A3:
		return word + pairs[p][1]
	var jong := (c - 0xAC00) % 28
	if p == "로" and jong == 8:   # ㄹ받침: 서울로
		return word + "로"
	return word + (pairs[p][0] if jong != 0 else pairs[p][1])


func nation_by_tag(tag: String) -> NationRegistry.Nation:
	for n in nations.nations.values():
		if n.tag == tag and not n.exiled:
			return n
	for n in nations.nations.values():
		if n.tag == tag:
			return n
	return null


# ------------------------------------------------------------------ statistics

func _record_stats() -> void:
	var alive := alive_nations()
	var gov_count := {}
	for n in alive:
		gov_count[n.gov] = int(gov_count.get(n.gov, 0)) + 1
	stats_history.append({
		"turn": turn, "alive": alive.size(), "wars": wars.size(), "units": units.size(),
		"owned": _owned_count(), "govs": gov_count,
	})


func _owned_count() -> int:
	var c := 0
	for pid in range(1, nations.owner_of.size()):
		if nations.owner_of[pid] != 0:
			c += 1
	return c


# ------------------------------------------------------------------ save / load

func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION, "scenario": scenario_id, "era": era, "turn": turn, "year": year,
		"player": player, "rng_seed": str(rng.seed), "rng_state": str(rng.state),
		"nations": nations.to_dict(),
		"pop": Array(pop), "pop_cap": Array(pop_cap), "urban": Array(urban), "fertility": Array(fertility),
		"founded": cities.founded, "city_share": cities.list.map(func(c): return snappedf(float(c.get("share", 1.0)), 0.0001)), "controller": Array(controller),
		"buildings": Array(buildings), "build_item": Array(build_item), "build_left": Array(build_left),
		"build_by": Array(build_by), "works": CityWorks.to_dict(self), "projects": NationProjects.to_dict(self), "core": Array(core), "siege": Array(siege),
		"units": units, "next_unit_id": next_unit_id, "recruit_queue": recruit_queue,
		"wars": wars, "next_war_id": next_war_id, "truces": truces, "relations": relations,
		"alliances": alliances, "log": log_lines, "pending_events": pending_events, "events_seen": events_seen,
		"generals": generals, "generals_recent": officers._recent, "next_general_id": next_general_id, "battles": battles,
		"next_battle_id": next_battle_id, "tributes": tributes, "legacy": legacy.to_dict(), "civ": civ.to_dict(),
		"realtime": realtime, "day": day, "year0": year0, "campaign": campaign.to_dict(), "fronts": fronts.to_dict(), "history": history.to_dict(),
		"ethnicity": ethnicity.to_dict(),
		"settle_queue": economy.settle_queue,
	}


func save_to(path: String) -> Error:
	military.resolve_all_pending()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	# write beside the old save first, so a crash mid-write never eats the last good one
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(to_dict(), "", false, true))
	f.close()
	if FileAccess.get_file_as_string(tmp).length() < 100:
		return ERR_FILE_CANT_WRITE
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(path + ".bak")
		DirAccess.rename_absolute(path, path + ".bak")
	return DirAccess.rename_absolute(tmp, path)


func load_from(path: String) -> Error:
	var d = Rules.read_json(path)
	if typeof(d) != TYPE_DICTIONARY:
		return ERR_PARSE_ERROR
	if int(d.get("version", 0)) > SAVE_VERSION:
		push_error("save is from a newer version")
		return ERR_INVALID_DATA
	# check everything is there before touching the running world
	for k in ["scenario", "era", "turn", "year", "player", "rng_seed", "rng_state", "nations", "pop", "pop_cap", "controller", "buildings"]:
		if not d.has(k):
			push_error("save is missing %s" % k)
			return ERR_INVALID_DATA
	if (d["controller"] as Array).size() != controller.size() and not controller.is_empty():
		push_error("save is for another map")
		return ERR_INVALID_DATA
	scenario_id = d["scenario"]
	era = d["era"]
	turn = int(d["turn"])
	year = float(d["year"])
	player = int(d["player"])
	rng.seed = String(d["rng_seed"]).to_int()
	rng.state = String(d["rng_state"]).to_int()
	nations.load_dict(d["nations"])
	pop = PackedFloat32Array(d["pop"])
	pop_cap = PackedFloat32Array(d["pop_cap"])
	cities.load_era(era)
	CityFounding.restore(self, d.get("founded", []))
	economy.clear_inland_harbors()     # saves from before 1.2.1 could queue a harbor inland
	if d.has("urban"):
		urban = PackedFloat32Array(d["urban"])
		cities.restore(d.get("city_share", []))
	else:
		cities.init_urban()
	if d.has("fertility"):
		fertility = PackedFloat32Array(d["fertility"])
	else:
		economy.init_fertility()
	controller = PackedInt32Array(d["controller"])
	buildings = PackedInt32Array(d["buildings"])
	build_item = PackedInt32Array(d["build_item"])
	build_left = PackedInt32Array(d["build_left"])
	build_by = PackedInt32Array(d["build_by"])
	CityWorks.load_dict(self, d.get("works", {}))
	NationProjects.load_dict(self, d.get("projects", {}))
	core = PackedInt32Array(d["core"])
	siege = PackedInt32Array(d["siege"])
	units = _int_keys_units(d["units"])
	next_unit_id = int(d["next_unit_id"])
	recruit_queue = d["recruit_queue"]
	for r in recruit_queue:
		for k in ["n", "p", "t", "left"]:
			r[k] = int(r[k])
	wars = d["wars"]
	for w in wars:
		w["id"] = int(w["id"])
		w["attackers"] = w["attackers"].map(func(x): return int(x))
		w["defenders"] = w["defenders"].map(func(x): return int(x))
		w["start"] = int(w["start"])
	diplomacy.touch_wars()
	next_war_id = int(d["next_war_id"])
	truces = {}
	for k in d["truces"]:
		truces[k] = int(d["truces"][k])
	relations = d["relations"]
	alliances = d["alliances"]
	log_lines = d.get("log", [])
	for l in log_lines:
		l["turn"] = int(l["turn"])
	pending_events = d.get("pending_events", [])
	events_seen = {}
	var es: Dictionary = d.get("events_seen", {})
	for k in es:
		events_seen[String(k)] = int(es[k])
	for pe in pending_events:
		pe["nation"] = int(pe["nation"])
		pe["turn"] = int(pe["turn"])
	pending_peace.clear()
	generals = d.get("generals", [])
	officers._recent.clear()
	var gr: Dictionary = d.get("generals_recent", {})
	for k in gr:
		officers._recent[int(k)] = Array(gr[k])
	for g in generals:
		for k in ["id", "n", "skill", "age", "at"]:
			g[k] = int(g[k])
		g["loyalty"] = float(g["loyalty"])
		g["fame"] = float(g["fame"])
	next_general_id = int(d.get("next_general_id", 1))
	battles = d.get("battles", [])
	for b in battles:
		for k in ["id", "turn", "pid", "width"]:
			b[k] = int(b[k])
	next_battle_id = int(d.get("next_battle_id", 1))
	rebuild_wonders()
	realtime = bool(d.get("realtime", false))
	day = int(d.get("day", 0))
	year0 = float(d.get("year0", year))
	campaign.load_dict(d.get("campaign", {}))
	fronts.load_dict(d.get("fronts", {}))
	economy.settle_queue = (d.get("settle_queue", []) as Array).map(func(e): return [int(e[0]), int(e[1])])
	if d.has("ethnicity"):
		ethnicity.load_dict(d["ethnicity"])
	else:
		ethnicity.migrate_v1()
	history.register_events()
	history.load_dict(d.get("history", {"on": false}))
	military._reach_day = -1
	civ.load_dict(d.get("civ", {}))
	if d.has("legacy"):
		legacy.load_dict(d["legacy"])
	else:
		legacy.reset()
	tributes = d.get("tributes", [])
	for t in tributes:
		for k in ["from", "to", "left"]:
			t[k] = int(t[k])
	_stat_cache.clear()
	map_changed.emit()
	units_changed.emit()
	return OK


func _int_keys_units(list: Array) -> Array:
	for u in list:
		for k in ["id", "n", "t", "p"]:
			u[k] = int(u[k])
		u["home"] = int(u.get("home", u["p"]))
		u["dug"] = int(u.get("dug", 0))
		u["st"] = String(u.get("st", ""))
		u["xp"] = int(u.get("xp", 0))
		u["lvl"] = int(u.get("lvl", 0))
		for k in ["bt", "rt", "legto"]:
			if u.has(k):
				u[k] = int(u[k])
		if u.has("rv"):
			u["rv"] = [int(u["rv"][0]), float(u["rv"][1]), float(u["rv"][2])]
		if u.has("promo"):
			u["promo"] = int(u["promo"])
		if u.has("perks"):
			var pk: Array = []
			for x in u["perks"]:
				pk.append(String(x))
			u["perks"] = pk
		var path: Array = []
		for x in u.get("path", []):
			path.append(int(x))
		u["path"] = path
	return list


const FleetsRule := preload("res://scripts/sim/fleets.gd")
