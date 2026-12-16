class_name CityWorks
extends RefCounted
## Building with production, as in a city builder (1.1): a building costs no
## money up front. Its old price becomes work (공사량: its production price plus
## its gold price, one for one) that the realm's workshops pay off
## month by month while the build timer runs. The earliest started work is fed
## first, like a construction queue; when the stock runs dry, later works stall
## (their timer waits). Gold buys what is left at once (구매). Each province
## also keeps a short queue (대기열) that starts by itself when its slot frees.
##
## State lives on Simulation: build_owed[pid] (work still to pay for the item
## in progress), build_order (pids by start), build_queue {pid: [item, ...]}.
## Saves from before 1.1 load with nothing owed: their works were paid already.

const QUEUE_MAX := 4
const WORK_PER_GOLD := 1.0        ## an old gold price counts this much work
const BUY_GOLD := 0.8             ## gold for each piece of work left (구매)


static func work_of(b: Dictionary) -> float:
	return float(b.get("cost_prod", 0.0)) + float(b.get("cost_gold", 0.0)) * WORK_PER_GOLD


## Starts the work: nothing paid now, the whole work owed.
static func start(sim: Simulation, pid: int, item: int, by: int, months: int) -> void:
	sim.build_item[pid] = item
	sim.build_left[pid] = months
	sim.build_by[pid] = by
	sim.build_owed[pid] = work_of(sim.rules.buildings[item]) if item >= 0 else 0.0
	sim.build_order.erase(pid)
	sim.build_order.append(pid)


## What this month asks of the realm for one work: an even share of what is owed.
static func month_due(sim: Simulation, pid: int) -> float:
	var left := maxi(int(sim.build_left[pid]), 1)
	return float(sim.build_owed[pid]) / float(left)


## Monthly: pays each work its share in the order they were started. Returns
## the provinces whose timer may move on this month (paid or owing nothing).
static func pay_month(sim: Simulation) -> Dictionary:
	var go := {}
	var keep := []
	for pid in sim.build_order:
		if int(sim.build_item[pid]) == -1:
			continue
		keep.append(pid)
	sim.build_order = keep
	for pid in range(1, sim.build_item.size()):
		if sim.build_item[pid] != -1 and not sim.build_order.has(pid):
			sim.build_order.append(pid)      # started by older code paths (settling, a load)
	for pid in sim.build_order:
		var owed := float(sim.build_owed[pid])
		if owed <= 0.0:
			go[pid] = true
			continue
		var n := sim.nation(int(sim.build_by[pid]))
		if n == null:
			continue
		var due := month_due(sim, pid)
		if n.production >= due:
			n.production -= due
			sim.build_owed[pid] = maxf(owed - due, 0.0)
			go[pid] = true
	return go


## Is the work waiting for production (the realm could not pay this month)?
static func stalled(sim: Simulation, pid: int) -> bool:
	if int(sim.build_item[pid]) < 0 or float(sim.build_owed[pid]) <= 0.0:
		return false
	var n := sim.nation(int(sim.build_by[pid]))
	return n != null and n.production < month_due(sim, pid)


static func buy_cost(sim: Simulation, pid: int) -> int:
	if int(sim.build_item[pid]) < 0:
		return 0
	var owed := float(sim.build_owed[pid])
	var months := maxf(float(sim.build_left[pid]), 0.0)
	# the work still owed, and a little for the time saved on a work already paid
	return int(ceil(owed * BUY_GOLD + months * 1.0))


static func can_buy(sim: Simulation, n: NationRegistry.Nation, pid: int) -> String:
	if int(sim.build_item[pid]) < 0 or int(sim.build_by[pid]) != n.id:
		return "짓고 있는 것이 없습니다"
	var c := buy_cost(sim, pid)
	if n.gold < float(c):
		return "금 %d가 필요합니다" % c
	return ""


## Gold for the rest: done at once.
static func buy(sim: Simulation, n: NationRegistry.Nation, pid: int) -> bool:
	if can_buy(sim, n, pid) != "":
		return false
	n.gold -= float(buy_cost(sim, pid))
	sim.build_owed[pid] = 0.0
	sim.build_left[pid] = 0
	sim.economy.finish_work(pid)
	return true


## The production already put into a work (what a lost wonder race refunds half of).
static func paid(sim: Simulation, pid: int) -> float:
	var item := int(sim.build_item[pid])
	if item < 0:
		return 0.0
	return maxf(work_of(sim.rules.buildings[item]) - float(sim.build_owed[pid]), 0.0)


# ------------------------------------------------------------------ queue

static func queue_of(sim: Simulation, pid: int) -> Array:
	return sim.build_queue.get(pid, [])


static func can_queue(sim: Simulation, n: NationRegistry.Nation, pid: int, bid: String) -> String:
	if int(sim.build_item[pid]) == -1:
		return "지금 바로 지을 수 있습니다"
	if sim.nations.owner_of[pid] != n.id:
		return "우리 땅이 아닙니다"
	var q := queue_of(sim, pid)
	if q.size() >= QUEUE_MAX:
		return "대기열이 가득 찼습니다 (%d개)" % QUEUE_MAX
	var idx: int = sim.rules.building_index.get(bid, -1)
	if idx < 0 or idx == int(sim.build_item[pid]) or q.has(idx):
		return "이미 짓거나 기다리고 있습니다"
	var b: Dictionary = sim.rules.buildings[idx]
	if b.get("wonder", false):
		return "불가사의는 대기열에 넣을 수 없습니다"
	if (sim.buildings[pid] >> idx) & 1 == 1:
		return "이미 있습니다"
	if b.has("requires_tech") and not n.techs.has(b["requires_tech"]):
		return "%s 연구가 필요합니다" % sim.rules.tech(b["requires_tech"]).get("name", "")
	return ""


static func enqueue(sim: Simulation, n: NationRegistry.Nation, pid: int, bid: String) -> bool:
	if can_queue(sim, n, pid, bid) != "":
		return false
	var q := queue_of(sim, pid).duplicate()
	q.append(int(sim.rules.building_index[bid]))
	sim.build_queue[pid] = q
	return true


static func dequeue(sim: Simulation, pid: int, i: int) -> void:
	var q := queue_of(sim, pid).duplicate()
	if i >= 0 and i < q.size():
		q.remove_at(i)
	if q.is_empty():
		sim.build_queue.erase(pid)
	else:
		sim.build_queue[pid] = q


## The slot is free: the next queued building that can still be built starts.
static func next_from_queue(sim: Simulation, pid: int) -> void:
	var q := queue_of(sim, pid).duplicate()
	var n := sim.nation(sim.nations.owner_of[pid])
	while not q.is_empty():
		var idx := int(q.pop_front())
		if n != null and sim.economy.can_build(n, pid, String(sim.rules.buildings[idx]["id"])) == "":
			sim.economy.build(n, pid, String(sim.rules.buildings[idx]["id"]))
			break
	if q.is_empty():
		sim.build_queue.erase(pid)
	else:
		sim.build_queue[pid] = q


## Works of this realm now in hand.
static func active(sim: Simulation, nid: int) -> int:
	var k := 0
	for pid in sim.build_order:
		if int(sim.build_item[pid]) >= 0 and int(sim.build_by[pid]) == nid:
			k += 1
	return k


# ------------------------------------------------------------------ save

static func to_dict(sim: Simulation) -> Dictionary:
	var q := {}
	for pid in sim.build_queue:
		q[str(pid)] = sim.build_queue[pid]
	return {"owed": Array(sim.build_owed).map(func(x): return snappedf(float(x), 0.01)), "order": sim.build_order, "queue": q}


static func load_dict(sim: Simulation, d: Dictionary) -> void:
	sim.build_owed = PackedFloat32Array()
	sim.build_owed.resize(sim.build_item.size())
	sim.build_order = []
	sim.build_queue = {}
	if d.is_empty():
		return       # a save from before 1.1: every work in progress is paid for
	var owed: Array = d.get("owed", [])
	for i in mini(owed.size(), sim.build_owed.size()):
		sim.build_owed[i] = float(owed[i])
	for p in d.get("order", []):
		sim.build_order.append(int(p))
	var q: Dictionary = d.get("queue", {})
	for k in q:
		sim.build_queue[int(k)] = (q[k] as Array).map(func(x): return int(x))


## How many works a realm keeps going at once: one, and one more for every
## thirty production a year (the computer; the player may start as many as
## they like and see the later ones wait).
static func ai_cap(sim: Simulation, n: NationRegistry.Nation) -> int:
	var per_year := float(n.last.get("production", 0.0)) * 12.0 * Economy.MONTH * Economy.RT_GOLD
	return 1 + int(per_year / 30.0)


## The computer with gold to spare buys its cheapest works in hand (a few at most).
static func ai_buy(sim: Simulation, n: NationRegistry.Nation, spare: float) -> void:
	for k in 3:
		var best := 0
		var bc := INF
		for pid in sim.build_order:
			if int(sim.build_by[pid]) == n.id and int(sim.build_item[pid]) >= 0:
				var c := float(buy_cost(sim, pid))
				if c < bc:
					bc = c
					best = pid
		if best == 0 or n.gold - bc < spare:
			return
		buy(sim, n, best)
