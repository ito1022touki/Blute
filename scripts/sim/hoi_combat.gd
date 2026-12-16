class_name HoiCombat
extends RefCounted
## One day of a land battle, worked out the way the grand-strategy war games do
## it (1.1). Every division in the line has three numbers:
##   공격 (attack)     how many blows it deals a day
##   방어 (defense)    how many blows it can parry while it holds its ground
##   돌파 (breakthrough) how many it can parry while it is the one attacking
## Each blow a division parries hits only one time in ten; each blow beyond what
## it can parry hits four times in ten. Hits take away soldiers (병력) and,
## more, order (조직력). A division whose order is gone leaves the battle on its
## own (the defender falls back a province, the attacker stops where it came
## from), and one waiting behind the line takes its place. The battle is over
## when one side has no one left in it.
##
## So: spearmen and phalanxes hold (high defense) but do not break a line
## (low breakthrough); horsemen and elephants break lines; archers and
## crossbows hit hardest in the first days, before the lines meet.

const HIT_PARRIED := 0.1
const HIT_OPEN := 0.4
## A hit costs this much strength (out of 100) and this much order.
const HP_PER_HIT := 1.6
const ORG_PER_HIT := 4.2
## No division loses more than this in one day.
const MAX_HP_DAY := 12.0
const MAX_ORG_DAY := 30.0
## Below this share of its order a division leaves the fight.
const GONE := 0.03


## How the ground and the kind of soldier go together (the same rules the
## old reckoning used: chariots need open ground, horses hate marsh and hills).
static func class_mult(cls: String, terr: String) -> float:
	var open := terr in ["plains", "desert", "tundra"]
	if cls == "chariot":
		return 1.2 if open else 0.55
	if cls in ["heavy_cav", "light_cav", "horse_archer"] and terr in ["marsh", "mountains"]:
		return 0.7
	if cls == "siege":
		return 0.4
	return 1.0


## The three numbers of a division on this day, before the side's modifiers.
## rw: weight of missiles (full in the first two days, less after); early: the
## first two days, when a charge (shock) counts.
static func stats(d: Dictionary, hp: float, terr: String, rw: float, early: bool) -> Dictionary:
	var cls := String(d.get("class", ""))
	var k := class_mult(cls, terr) * hp / 100.0
	var ranged := float(d.get("ranged", 0))
	if cls == "horse_archer":
		ranged *= 1.3 if terr in ["plains", "desert", "tundra"] else 0.7
	var shock := float(d.get("shock", 0))
	var att := float(d["attack"]) + ranged * rw * 2.0 + (shock if early else 0.0)
	var dfn := float(d["defense"])
	var brk := float(d["attack"]) * 0.8 + shock * 1.5 + float(d.get("flank", 0))
	if cls == "spear":
		brk *= 0.7
	return {"att": att * k, "def": dfn * k, "brk": brk * k}


## Blows that land when `shots` meet a division that can parry `parry` of them.
static func hits(shots: float, parry: float) -> float:
	var held := minf(shots, maxf(parry, 0.0))
	return held * HIT_PARRIED + maxf(shots - held, 0.0) * HIT_OPEN


## How much a side's own modifiers help it parry: half as much as they help it strike.
static func parry_mult(mult: float) -> float:
	return maxf(1.0 + (mult - 1.0) * 0.5, 0.2)
