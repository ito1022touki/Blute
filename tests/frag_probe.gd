extends SceneTree
## How scattered the realms get when the world runs on its own: pieces of a
## realm cut off by land from its main body, counted at a few years, and which
## kind of hand-over (peace, capitulation, collapse, revolt, ...) made them.
##   godot --headless --path . -s res://tests/frag_probe.gd -- --years=100 --seed=3 [--shots=10,50,100]

var sim: Simulation


## Land-connected pieces of a nation, biggest first.
func pieces(nid: int) -> Array:
	var own := {}
	for p in sim.provinces_of(nid):
		own[p] = true
	var seen := {}
	var out := []
	for p in own:
		if seen.has(p):
			continue
		var comp := [p]
		seen[p] = true
		var i := 0
		while i < comp.size():
			for q in sim.neighbors_of(int(comp[i])):
				if own.has(q) and not seen.has(q):
					seen[q] = true
					comp.append(q)
			i += 1
		out.append(comp)
	out.sort_custom(func(a, b): return a.size() > b.size())
	return out


## A piece cut off from the main body by someone else's land (not an island).
func cut_off(nid: int, comp: Array) -> bool:
	for p in comp:
		for q in sim.neighbors_of(int(p)):
			var o := sim.nations.owner_of[q]
			if o != nid and o != 0:
				return true
	return false


func census() -> Dictionary:
	var realms := 0
	var scattered := 0
	var bits := 0
	var bit_prov := 0
	var worst := []
	for n in sim.alive_nations():
		var ps := pieces(n.id)
		realms += 1
		var nb := 0
		var np := 0
		for i in range(1, ps.size()):
			if cut_off(n.id, ps[i]):
				nb += 1
				np += ps[i].size()
		if nb > 0:
			scattered += 1
		bits += nb
		bit_prov += np
		worst.append([nb, np, n.tag, n.province_count])
	worst.sort_custom(func(a, b): return a[0] > b[0])
	return {"realms": realms, "scattered": scattered, "bits": bits, "bit_prov": bit_prov, "worst": worst.slice(0, 6)}


var by_cause := {}
var prev_owner := PackedInt32Array()


func _on_owned(pids: PackedInt32Array) -> void:
	var cause: String = sim.nations.cause if sim.nations.cause != "" else "other"
	var got := {}
	for p in pids:
		got[sim.nations.owner_of[p]] = true
	var st: Dictionary = by_cause.get(cause, {"events": 0, "prov": 0, "cut": 0})
	st["events"] += 1
	st["prov"] += pids.size()
	for nid in got:
		if nid == 0:
			continue
		var ps := pieces(int(nid))
		if ps.is_empty():
			continue
		var main := {}
		for p in ps[0]:
			main[p] = true
		for p in pids:
			if sim.nations.owner_of[p] == nid and not main.has(p):
				# is the piece this province sits in cut off by land?
				for comp in ps:
					if p in comp:
						if cut_off(int(nid), comp):
							st["cut"] += 1
						break
	by_cause[cause] = st


func _init() -> void:
	var years := 100
	var seed := 3
	var shots := [10, 50, 100]
	var dump := ""
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--years="): years = int(x.substr(8))
		if x.begins_with("--seed="): seed = int(x.substr(7))
		if x.begins_with("--dump="): dump = x.substr(7)
		if x.begins_with("--shots="):
			shots = []
			for s in x.substr(8).split(","):
				shots.append(int(s))
	sim = Simulation.new()
	sim.setup()
	sim.realtime = true
	sim.new_game("res://data/scenarios/ancient.json", "", seed)
	sim.history.on = true
	var c0 := census()
	print("FRAG year 0: realms %d, scattered %d, cut-off pieces %d (%d provinces)" % [c0["realms"], c0["scattered"], c0["bits"], c0["bit_prov"]])
	sim.nations.ownership_changed.connect(_on_owned)
	for y in range(1, years + 1):
		for d in Simulation.DAYS_PER_YEAR:
			sim.advance_day()
		if y in shots:
			var c := census()
			print("FRAG year %d: realms %d, scattered %d, cut-off pieces %d (%d provinces)" % [y, c["realms"], c["scattered"], c["bits"], c["bit_prov"]])
			print("  worst: %s" % str(c["worst"]))
			print("  causes so far: %s" % str(by_cause))
			if dump != "":
				var cols := {}
				for n in sim.alive_nations():
					cols[str(n.id)] = [n.color.r8, n.color.g8, n.color.b8, n.tag]
				var f := FileAccess.open("%s_%d.json" % [dump, y], FileAccess.WRITE)
				f.store_string(JSON.stringify({"owner": Array(sim.nations.owner_of), "colors": cols}))
				f.close()
	quit()
