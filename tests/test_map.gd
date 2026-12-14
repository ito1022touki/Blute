extends SceneTree
## Quick data and logic checks. Run from the project folder:
##   godot --headless -s res://tests/test_map.gd
## Prints PASS/FAIL lines and exits with code 1 on any failure.

var _failed := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		_failed += 1


func _initialize() -> void:
	var map := MapData.new()
	_check(map.load_from("res://data/map/provinces.json", "res://data/map/province_ids.png") == OK, "map loads")
	var n := map.province_count()
	_check(n >= 2700 and n <= 3300, "about 3,000 land provinces (%d)" % n)

	var bad_center := 0
	var bad_neighbor := 0
	for id in range(1, map.max_id + 1):
		var p := map.get_province(id)
		if p.is_empty():
			continue
		if map.province_at(p["center"] + Vector2(0.5, 0.5)) != id:
			bad_center += 1
		for o in p["neighbors"]:
			if not id in map.get_province(o)["neighbors"]:
				bad_neighbor += 1
	_check(bad_center == 0, "each province's center lies inside it (%d off)" % bad_center)
	_check(bad_neighbor == 0, "neighbour lists are symmetric (%d off)" % bad_neighbor)
	_check(map.province_at(Vector2(-1, 100)) == map.province_at(Vector2(map.width - 1, 100)), "map wraps east-west")

	var reg := NationRegistry.new()
	reg.setup(map.max_id)
	_check(reg.load_scenario("res://data/scenarios/stage1_test.json") == OK, "test scenario loads")
	var owned := 0
	for id in range(1, map.max_id + 1):
		if reg.owner_of[id] != 0:
			owned += 1
	_check(owned == n, "every province has an owner (%d/%d)" % [owned, n])

	# runtime split: take two provinces of one nation into a new nation
	var first := reg.owner_of[1]
	var before: int = reg.get_nation(first).province_count
	var take := reg.provinces_of(first).slice(0, 2)
	var alive_before := reg.alive_count()
	var new_id := reg.split_off(take, "TST", "시험국", Color.RED)
	_check(reg.get_nation(new_id).province_count == take.size(), "split creates nation with its provinces")
	_check(reg.get_nation(first).province_count == before - take.size(), "old nation loses them")
	_check(reg.alive_count() == alive_before + (1 if before > take.size() else 0), "alive count updates")
	# give everything back: new nation should be empty
	var emptied := [false]
	reg.nation_emptied.connect(func(id): emptied[0] = id == new_id)
	reg.transfer(take, first)
	_check(emptied[0] and not reg.get_nation(new_id).is_alive(), "emptied nation is reported")

	print("%d failure(s)" % _failed)
	quit(1 if _failed > 0 else 0)
