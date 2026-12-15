extends RefCounted
## Sea fights in words: a battle record for each fight between fleets, so the
## player gets the same card/toast as for a land battle (main._rt_battle_cards),
## and the transport rule for armies crossing the sea.

## Armies may cross a sea lane only from a harbor where a friendly ship lies.
## OFF: the computer's armies cross the sea where they always have; turning it
## on needs the AI to keep transports at its crossing points.
const NEED_TRANSPORT := false


static func power(sim, ships: Array, key: String) -> float:
	var p := 0.0
	for v in ships:
		p += float(sim.military.unit_def(v)[key]) * float(v["hp"]) / 100.0
	return p


static func _side(sim, ships: Array, loss: float) -> Dictionary:
	var nid := int(ships[0]["n"]) if not ships.is_empty() else 0
	var n = sim.nation(nid)
	var types := {}
	for v in ships:
		var nm: String = sim.military.unit_def(v)["name"]
		types[nm] = int(types.get(nm, 0)) + 1
	return {"nid": nid, "name": n.name if n != null else "", "gen": "", "types": types, "count": ships.size(),
		"loss": snappedf(loss, 0.1), "morale": 0.0, "mods": []}


## Record one fight at sea and tell about it (battle notice + card for the player).
static func record(sim, att: Array, dfn: Array, pid: int, att_won: bool, a_loss: float, d_loss: float, what := "해전") -> void:
	if att.is_empty() or dfn.is_empty():
		return
	var place: String = sim.place_name(pid)
	var ap := power(sim, att, "attack")
	var dp := power(sim, dfn, "defense")
	var big := ap > dp * 1.3 or dp > ap * 1.3
	var why := ""
	if att_won:
		why = "배가 더 많고 튼튼했습니다" if big else "충각으로 먼저 들이받았습니다"
	else:
		why = "적 함대가 더 많고 튼튼했습니다" if big else "올라타 싸움에서 밀렸습니다"
	var rep := {
		"id": sim.next_battle_id, "turn": sim.turn, "year": sim.years_label(), "pid": pid, "place": place + " 앞바다",
		"terrain": "바다", "width": maxi(att.size(), dfn.size()), "winner": "a" if att_won else "d",
		"days": 1, "realtime": sim.realtime, "naval": true,
		"a": _side(sim, att, a_loss), "d": _side(sim, dfn, d_loss),
		"phases": [
			{"name": "충각 돌격", "a": a_loss * 0.5, "d": d_loss * 0.5, "note": "뱃머리 쇠뿔로 적 배 옆구리를 들이받았습니다"},
			{"name": "올라타 싸움", "a": a_loss * 0.5, "d": d_loss * 0.5,
				"note": ("병사들이 적 배에 올라타 갑판을 차지했습니다") if att_won else ("올라탄 병사들이 밀려났습니다")},
		],
		"notes": [], "why": why,
	}
	sim.next_battle_id += 1
	sim.battles.append(rep)
	while sim.battles.size() > Military.MAX_BATTLES:
		sim.battles.pop_front()
	var an = sim.nation(int(att[0]["n"]))
	var dn = sim.nation(int(dfn[0]["n"]))
	var winner = an if att_won else dn
	sim.notify("%s 앞바다 %s: %s 승리 (배 %d척 대 %d척)" % [place, what, winner.name if winner else "", att.size(), dfn.size()],
		"battle", [an.id if an else 0, dn.id if dn else 0], pid, "battle")
	sim.set_meta("naval_battles", int(sim.get_meta("naval_battles", 0)) + 1)


## A friendly ship lies at this harbor (any kind: a transport or a warship).
static func has_lift(sim, nid: int, pid: int) -> bool:
	for v in sim.military.ships_at(pid):
		var o := int(v["n"])
		if (o == nid or sim.diplomacy.allied(nid, o)) and float(v["hp"]) > 5.0:
			return true
	return false
