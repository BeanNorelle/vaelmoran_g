extends Node

# Registered as the "Survival" autoload. Owns the numbers of the core loop:
#   Light keeps you alive today. Cultivation keeps you alive tomorrow.
#   Guano makes both possible.
# Every tuning value lives in this file under "Provisional tuning" so a balance
# pass touches one place. The level-side pieces (deposits, beds, hearth) live in
# survival_loop.gd; the walker reads lantern mode and movement from here.

signal toast(text: String, color: Color)
signal hurt(amount: float)
## Emitted on collapse with what was dropped where the walker fell, as
## {item_id: count}. The level turns it into a cache that can be recovered.
signal died(dropped: Dictionary)
## Guano was taken from this deposit. `agitation` is how much it stirred the
## swarm, in percent (the guano swarm listens).
signal guano_taken(deposit: Node3D, agitation: float)

const P := preload("res://ui/inventory/inventory_palette.gd")

enum Lantern { OFF, DIM, NORMAL, BRIGHT }
const LANTERN_NAME := ["Off", "Dim", "Normal", "Bright"]

# ------------------------------------------------------- provisional tuning
## Guano is carried in 0.5 kg units (one inventory item).
const GUANO_UNIT_KG := 0.5
## Mushrooms grown per kg of guano, by quality.
const QUALITY_YIELD := {"depleted": 3, "common": 5, "rich": 7, "pristine": 10}
const QUALITY_ORDER := ["depleted", "common", "rich", "pristine"]
## Fuel rendered at the hearth per kg of guano (any quality).
const FUEL_ML_PER_KG := 250.0
const FLASK_ML := 125.0
const TANK_ML := 250.0
## Normal mode drains a full tank in four minutes; other modes scale it.
const NORMAL_BURN_ML_PER_S := TANK_ML / 240.0
const LANTERN_BURN := [0.0, 0.5, 1.0, 2.5]
## Light reach relative to the lantern as it was tuned in the level (Normal).
## The design's 2-3 / 5-6 / 9-12 m bands keep the same ratios at this map scale.
const LANTERN_REACH := [0.0, 0.5, 1.0, 1.9]
## Satiety falls from full to empty in fifteen minutes.
const SATIETY_DRAIN_PER_S := 100.0 / 900.0
## Starving costs health; a fed body slowly mends.
const STARVING_HP_PER_S := 0.4
const FED_REGEN_HP_PER_S := 0.05
const FED_THRESHOLD := 60.0
## Each kg of guano carried costs 1.2% speed and makes more noise.
const SLOW_PER_KG := 0.012
const NOISE_PER_KG := 0.035
## On collapse you wake at the dwelling with 25% health and 20 satiety, the
## lantern loses half its oil, gathered resources (guano and materials) are
## dropped where you fell, and worn gear loses 10% condition.
const RESPAWN_HEALTH_PCT := 25.0
const RESPAWN_SATIETY := 20.0
const COLLAPSE_FUEL_KEPT := 0.5
const COLLAPSE_WEAR := 0.10
const DROPPED_CATEGORIES := ["guano", "material"]
## Gathering pace: seconds per kg, and base swarm agitation (percent) per kg,
## before the pile's quality and the swarm's AGITATION_RATE. On a rich pile
## that works out to roughly: careful ~8 kg before an attack (a whole pile,
## ending agitated), normal ~3 kg, rushed ~1 kg; a common pile allows more.
enum Pace { CAREFUL, NORMAL, RUSHED }
const PACE_NAME := ["Careful", "Normal", "Rushed"]
const PACE_SECONDS_PER_KG := [6.0, 3.0, 1.5]
const PACE_AGITATION_PER_KG := [7.0, 20.0, 55.0]
## Richer roosts guard harder: agitation multiplier by deposit quality.
const QUALITY_SENSITIVITY := {"depleted": 0.7, "common": 1.0, "rich": 1.3, "pristine": 1.6}
## Worn "Swarm ward" is percent damage taken off swarm stings, capped here.
## Each point of "Protection" adds PROTECTION_PER_POINT percent under the same cap.
const MAX_SWARM_WARD := 60.0
const PROTECTION_PER_POINT := 4.0
## Worn gear counts in full when new and at half when worn out.
const WORN_OUT_STAT := 0.5

## Spores. Wading through loose spore powder deeper than SPORE_FROM stirs it
## up and she breathes it in: SPORE_INTAKE_PER_S percent a second walking for
## every SPORE_DEPTH_REF of powder above that, up to SPORE_DEPTH_CAP times
## (deep drifts, 35 cm+, are 3%/s). Running doubles it, standing still is a
## quarter, and footprints pack the powder down. Out of the drifts it clears,
## fast at the dwelling. Past SPORE_HARM_AT percent it costs health, up to
## SPORE_HP_PER_S at 100%. Measured on the basin: half the ground near the
## dwelling has under 2 cm of powder; half the whole basin has over 25 cm.
const SPORE_INTAKE_PER_S := 1.0
const SPORE_FROM := 0.05
const SPORE_DEPTH_REF := 0.10
const SPORE_DEPTH_CAP := 3.0
const SPORE_STILL := 0.25
const SPORE_CLEAR_PER_S := 1.5
const SPORE_CLEAR_DWELLING_PER_S := 10.0
const SPORE_HARM_AT := 50.0
const SPORE_HP_PER_S := 0.6
## Filtration stops f / (f + FILTER_HALF) of the spores: 3 points stop half.
## A worn filter clogs by FILTER_CLOG_PER_PCT condition per percent it stops.
const FILTER_HALF := 3.0
const FILTER_CLOG_PER_PCT := 0.0015

## Cold. Away from the hearth's warmth her body burns food to stay warm:
## satiety drains up to COLD_HUNGER faster, less with more Warmth worn, not at
## all from WARMTH_FULL up.
const COLD_HUNGER := 0.5
const WARMTH_FULL := 8.0

# ------------------------------------------------------------------- state
var max_health := 100.0
var health := 100.0
var satiety := 80.0
var tank_ml := 150.0
var lantern := Lantern.NORMAL
var at_dwelling := false
## Spores breathed in, 0..100.
var spores := 0.0
var _spore_warned := 0
var active := false
var last_hurt_time := -100.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE


func inventory() -> VaelmoraInventory:
	return get_node("/root/Inventory").inventory


func say(text: String, colour := P.MYCELIUM_WHITE) -> void:
	toast.emit(text, colour)


func _process(delta: float) -> void:
	if not active:
		return
	satiety = maxf(0.0, satiety - SATIETY_DRAIN_PER_S * (1.0 + cold_hunger()) * delta)
	if spores > SPORE_HARM_AT:
		damage(SPORE_HP_PER_S * (spores - SPORE_HARM_AT) / (100.0 - SPORE_HARM_AT) * delta, "spores")
	if satiety <= 0.0:
		damage(STARVING_HP_PER_S * delta, "hunger")
	elif satiety >= FED_THRESHOLD and health < max_health:
		health = minf(max_health, health + FED_REGEN_HP_PER_S * delta)


# ------------------------------------------------------------------ health

func damage(amount: float, _cause := "") -> void:
	if amount <= 0.0 or health <= 0.0:
		return
	health = maxf(0.0, health - amount)
	last_hurt_time = Time.get_ticks_msec() / 1000.0
	hurt.emit(amount)
	if health <= 0.0:
		_collapse()


func heal_pct(pct: float) -> void:
	health = minf(max_health, health + max_health * pct / 100.0)


func feed(amount: float) -> void:
	satiety = minf(100.0, satiety + amount)


func _collapse() -> void:
	var inv := inventory()
	var dropped := {}
	for s in inv.pack + inv.gear.values():
		if s != null and VaelmoraItems.def(s.id).get("category", "") in DROPPED_CATEGORIES:
			dropped[s.id] = dropped.get(s.id, 0) + s.count
	for id in dropped:
		inv.remove(id, dropped[id])
	for slot in inv.gear:
		var g: Variant = inv.gear[slot]
		if g != null and VaelmoraItems.def(g.id).get("category", "") in ["gear", "tool"]:
			g.wear = maxf(0.0, g.wear - COLLAPSE_WEAR)
	inv.changed.emit()
	health = max_health * RESPAWN_HEALTH_PCT / 100.0
	spores = 0.0
	satiety = RESPAWN_SATIETY
	tank_ml *= COLLAPSE_FUEL_KEPT
	var what := "  Your gathered load lies where you fell." if not dropped.is_empty() else ""
	say("You collapse, and wake at the dwelling, starving and weak.%s  Half the lantern oil spilled." % what, P.MUTED_CRIMSON)
	died.emit(dropped)


## A worn stat summed over gear, each item counting less as it wears out.
func gear_stat(stat: String) -> float:
	var total := 0.0
	for s in inventory().gear.values():
		if s != null:
			total += float(VaelmoraItems.def(s.id).get("stats", {}).get(stat, 0)) * lerpf(WORN_OUT_STAT, 1.0, s.wear)
	return total


## Fraction of swarm damage that worn gear stops (0..0.6): Swarm ward plus
## Protection. Worn-out gear protects less.
func swarm_ward() -> float:
	var pct := gear_stat("Swarm ward") + gear_stat("Protection") * PROTECTION_PER_POINT
	return minf(pct, MAX_SWARM_WARD) / 100.0


## Fraction of spores that worn gear keeps out (0..1).
func filtration() -> float:
	var f := gear_stat("Filtration")
	return f / (f + FILTER_HALF)


## Extra satiety drain from the cold, as a fraction (0 at the dwelling).
func cold_hunger() -> float:
	if at_dwelling:
		return 0.0
	return COLD_HUNGER * clampf(1.0 - gear_stat("Warmth") / WARMTH_FULL, 0.0, 1.0)


## Breathing for one frame: `powder` m of loose spore powder at her feet,
## `stirring` 0 still / 1 walking / 2 running.
func breathe(powder: float, stirring: float, delta: float) -> void:
	if not active:
		return
	var stir := maxf(stirring, SPORE_STILL)
	var raw := SPORE_INTAKE_PER_S * minf(maxf(0.0, powder - SPORE_FROM) / SPORE_DEPTH_REF, SPORE_DEPTH_CAP) * stir * delta
	if raw > 0.0:
		var kept_out := raw * filtration()
		spores = minf(100.0, spores + raw - kept_out)
		_clog_filter(kept_out)
	else:
		spores = maxf(0.0, spores - (SPORE_CLEAR_DWELLING_PER_S if at_dwelling else SPORE_CLEAR_PER_S) * delta)
	if spores >= 80.0 and _spore_warned < 2:
		_spore_warned = 2
		say("You can barely breathe. Get out of the powder.", P.MUTED_CRIMSON)
	elif spores >= SPORE_HARM_AT and _spore_warned < 1:
		_spore_warned = 1
		say("The spores catch in your throat.", P.AMBER)
	elif spores < SPORE_HARM_AT * 0.6:
		_spore_warned = 0


# The mask-slot filter takes the clogging; it is what does the work.
func _clog_filter(kept_out: float) -> void:
	var mask: Variant = inventory().gear.get("mask")
	if mask == null or kept_out <= 0.0:
		return
	var before: float = mask.wear
	mask.wear = maxf(0.0, mask.wear - kept_out * FILTER_CLOG_PER_PCT)
	if before >= 0.4 and mask.wear < 0.4:
		say("Your filter is clogging. Swap it soon.", P.AMBER)


# ------------------------------------------------------------------ lantern

func cycle_lantern() -> void:
	lantern = ((lantern + 1) % 4) as Lantern
	if lantern != Lantern.OFF and tank_ml <= 0.0:
		say("The lantern is dry.", P.AMBER)


func lantern_lit() -> bool:
	return lantern != Lantern.OFF and tank_ml > 0.0


func burn(delta: float) -> void:
	if lantern_lit():
		tank_ml = maxf(0.0, tank_ml - NORMAL_BURN_ML_PER_S * LANTERN_BURN[lantern] * delta)
		if tank_ml <= 0.0:
			say("The lantern gutters out.", P.AMBER)


func reach() -> float:
	return LANTERN_REACH[lantern] if lantern_lit() else 0.0


func fuel_fraction() -> float:
	return tank_ml / TANK_ML


## Pours up to `ml` into the tank and returns what was used.
func add_fuel(ml: float) -> float:
	var used := minf(ml, TANK_ML - tank_ml)
	tank_ml += used
	return used


# ------------------------------------------------------------------- guano

func guano_kg() -> float:
	return inventory().guano_kg()


func guano_capacity() -> float:
	return inventory().guano_capacity()


func guano_units(quality: String) -> int:
	return inventory().total_of("guano_" + quality)


## Room left for guano, in whole 0.5 kg units.
func guano_room_units() -> int:
	return int(floor((guano_capacity() - guano_kg()) / GUANO_UNIT_KG + 0.001))


## Takes `units` of guano, best quality first or worst first. Returns the
## qualities taken, e.g. {"rich": 1, "common": 1}, or {} if not enough is carried.
func take_guano(units: int, best_first: bool) -> Dictionary:
	var total := 0
	for q in QUALITY_ORDER:
		total += guano_units(q)
	if total < units:
		return {}
	var order := QUALITY_ORDER.duplicate()
	if best_first:
		order.reverse()
	var taken := {}
	for q in order:
		var need := units - _sum(taken)
		if need <= 0:
			break
		var got := inventory().remove("guano_" + q, need)
		if got > 0:
			taken[q] = got
	return taken


## Mushrooms one kg-batch of mixed guano grows: the average of its qualities.
func yield_for(taken: Dictionary) -> int:
	var units := _sum(taken)
	if units == 0:
		return 0
	var total := 0.0
	for q in taken:
		total += QUALITY_YIELD[q] * taken[q] * GUANO_UNIT_KG
	return roundi(total)


func _sum(d: Dictionary) -> int:
	var n := 0
	for k in d:
		n += d[k]
	return n


# ------------------------------------------------------------- encumbrance

func move_factor() -> float:
	return clampf(1.0 - guano_kg() * SLOW_PER_KG, 0.5, 1.0)


## 0 = silent. Feeds how far the swarm hears you.
func noise() -> float:
	return guano_kg() * NOISE_PER_KG
