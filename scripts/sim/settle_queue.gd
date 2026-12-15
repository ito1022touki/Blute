class_name SettleQueue
extends RefCounted
## Settling several unclaimed provinces at once. The player marks provinces;
## start_many() starts every one it can right away and puts the rest in line
## (waiting for gold, or for a neighbouring settlement to finish first). The
## line lives in sim.economy.settle_queue as [nation id, pid] pairs and is
## tried again each time construction ticks (pump), in order.


## Why a province can never be settled by n (empty = it can, now or later).
static func hard_reason(sim: Simulation, n: NationRegistry.Nation, pid: int) -> String:
	if sim.era != "ancient":
		return "고대에만 개척할 수 있습니다"
	if pid <= 0 or pid >= sim.build_item.size():
		return "고를 수 없는 땅입니다"
	if sim.nations.owner_of[pid] != 0:
		return "주인 없는 땅이 아닙니다"
	if sim.build_item[pid] != -1:
		return "이미 누군가 개척 중입니다"
	return ""


## Does pid touch n's land, a settlement n has under way, or one of `pending`?
static func reachable(sim: Simulation, n: NationRegistry.Nation, pid: int, pending: Dictionary) -> bool:
	for q in sim.neighbors_of(pid):
		if sim.nations.owner_of[q] == n.id or pending.has(q):
			return true
		if sim.build_item[q] == -2 and sim.build_by[q] == n.id:
			return true
	if n.techs.has("sailing") and sim.sea_links.has(pid):
		for q in sim.sea_links[pid]:
			if sim.nations.owner_of[q] == n.id or pending.has(q):
				return true
	return false


## Total cost of a list of provinces.
static func total_cost(sim: Simulation, pids: Array) -> Dictionary:
	var g := 0.0
	var p := 0.0
	for pid in pids:
		var c := sim.economy.settle_cost(int(pid))
		g += c["gold"]
		p += c["production"]
	return {"gold": g, "production": p}


static func queued(sim: Simulation, nid: int) -> Array:
	var out := []
	for e in sim.economy.settle_queue:
		if int(e[0]) == nid:
			out.append(int(e[1]))
	return out


## Start what can start, queue the rest. Returns {started, queued, skipped:[[pid, why]]}.
static func start_many(sim: Simulation, n: NationRegistry.Nation, pids: Array) -> Dictionary:
	var started := []
	var waiting := []
	var skipped := []
	var already := {}
	for pid in queued(sim, n.id):
		already[pid] = true
	var pending := {}            # provinces that will be ours: later picks may lean on them
	for raw in pids:
		var pid := int(raw)
		if already.has(pid) or pending.has(pid):
			continue
		var why := hard_reason(sim, n, pid)
		if why != "":
			skipped.append([pid, why])
			continue
		if not reachable(sim, n, pid, pending):
			skipped.append([pid, "내 땅과 붙어 있어야 합니다"])
			continue
		if sim.economy.can_settle(n, pid) == "" and sim.economy.settle(n, pid):
			started.append(pid)
		else:
			waiting.append(pid)
			sim.economy.settle_queue.append([n.id, pid])
		pending[pid] = true
	return {"started": started, "queued": waiting, "skipped": skipped}


## Try the line again, in order. Called after construction ticks.
static func pump(sim: Simulation) -> void:
	if sim.economy.settle_queue.is_empty():
		return
	var keep := []
	var pending_by := {}         # nid -> {pid: true} still waiting ahead in the line
	for e in sim.economy.settle_queue:
		var nid := int(e[0])
		var pid := int(e[1])
		var n := sim.nation(nid)
		if n == null or not n.is_alive() or hard_reason(sim, n, pid) != "":
			continue                # taken by someone else, or the era moved on: dropped
		var pend: Dictionary = pending_by.get(nid, {})
		if not reachable(sim, n, pid, pend):
			continue                # the settlement it leaned on was lost
		if sim.economy.can_settle(n, pid) == "" and sim.economy.settle(n, pid):
			continue
		keep.append([nid, pid])
		pend[pid] = true
		pending_by[nid] = pend
	sim.economy.settle_queue = keep


static func cancel(sim: Simulation, nid: int, pid: int) -> void:
	var keep := []
	for e in sim.economy.settle_queue:
		if not (int(e[0]) == nid and int(e[1]) == pid):
			keep.append(e)
	sim.economy.settle_queue = keep
