class_name Prof
extends RefCounted
## Where frame time goes, for the in-game benchmark: each layer adds the
## microseconds its drawing and per-frame work took. Off unless a benchmark runs.

static var on := false
static var acc := {}
static var calls := {}


static func t() -> int:
	return Time.get_ticks_usec() if on else 0


static func add(key: String, since: int) -> void:
	if not on:
		return
	acc[key] = int(acc.get(key, 0)) + Time.get_ticks_usec() - since
	calls[key] = int(calls.get(key, 0)) + 1


static func reset() -> void:
	acc.clear()
	calls.clear()


static func report(frames: int) -> String:
	var keys := acc.keys()
	keys.sort_custom(func(a, b): return int(acc[a]) > int(acc[b]))
	var s := ""
	for k in keys:
		s += "  %-18s %7.2f ms/frame  (%d calls)\n" % [k, float(acc[k]) / 1000.0 / maxf(frames, 1), int(calls[k])]
	return s
