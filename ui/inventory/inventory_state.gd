extends RefCounted
class_name VaelmoraInventory

# What the walker carries. A stack is a Dictionary:
#   {"id": String, "count": int, "wear": float 0..1 (gear condition),
#    "taint": float 0..1 (contamination)}
# A place in the inventory is a "ref": {"area": "pack"|"gear", "key": int|String}.
# A worn item that takes up several slots (see VaelmoraItems.occupies) is stored
# once, under its own slot; the slots it covers stay null and resolve() maps
# them to it.

signal changed

const PACK_SIZE := 30

var pack: Array = []
var gear: Dictionary = {}


func _init() -> void:
	pack.resize(PACK_SIZE)
	for slot in VaelmoraItems.GEAR_SLOTS:
		gear[slot] = null


static func make(id: String, count := 1, wear := 1.0, taint := 0.0) -> Dictionary:
	return {"id": id, "count": count, "wear": wear, "taint": taint}


# Starting kit: what a Vaelmoran leaves the dwelling with on day one. A basic
# lantern, a little food, no guano bag (bare hands carry 2 kg).
func fill_starting_kit() -> void:
	gear["head"] = make("fibre_hood", 1, 0.86)
	gear["torso"] = make("chitin_wrap", 1, 0.72)
	gear["feet"] = make("felted_slippers", 1, 0.55)
	gear["lantern"] = make("survey_lantern", 1, 0.95)
	gear["tool"] = make("carapace_knife", 1, 0.67)
	gear["belt_a"] = make("lumen_oil", 1)
	gear["belt_b"] = make("dried_caps", 4)
	var loose := [make("fungal_thread", 6), make("chitin_shard", 1), make("violet_cap", 1), make("commoner_tunic", 1, 0.9)]
	for i in loose.size():
		pack[i] = loose[i]
	changed.emit()


# Adds as many as fit: tops up matching stacks first, then empty pack slots.
# Returns how many could not be placed.
func add(id: String, count: int) -> int:
	var cap: int = VaelmoraItems.def(id).get("stack", 1)
	for s in pack + gear.values():
		if count <= 0:
			break
		if s != null and s.id == id and s.taint == 0.0 and s.count < cap:
			var moved := mini(cap - s.count, count)
			s.count += moved
			count -= moved
	while count > 0:
		var index := first_empty_pack()
		if index < 0:
			break
		var moved := mini(cap, count)
		pack[index] = make(id, moved)
		count -= moved
	changed.emit()
	return count


# Removes up to `count`, pack first so worn and belted items go last.
# Returns how many were removed.
func remove(id: String, count: int) -> int:
	var removed := 0
	for area in ["pack", "gear"]:
		var keys: Array = range(PACK_SIZE) if area == "pack" else gear.keys()
		for key in keys:
			var ref := {"area": area, "key": key}
			var s: Variant = get_at(ref)
			if s == null or s.id != id or removed >= count:
				continue
			var take := mini(s.count, count - removed)
			s.count -= take
			removed += take
			if s.count <= 0:
				_set_at(ref, null)
	if removed > 0:
		changed.emit()
	return removed


# The gear slot whose item takes up `slot`: the slot itself when something sits
# there, the owning slot when a multi-slot item covers it, "" when it is free.
func worn_in(slot: String) -> String:
	if gear.get(slot) != null:
		return slot
	for key in gear:
		if gear[key] != null and slot in VaelmoraItems.occupies(gear[key].id):
			return key
	return ""


# A covered gear slot stands for the item covering it; every other ref is itself.
func resolve(ref: Dictionary) -> Dictionary:
	if ref.area == "gear" and gear[ref.key] == null:
		var owner := worn_in(ref.key)
		if owner != "":
			return {"area": "gear", "key": owner}
	return ref


func get_at(ref: Dictionary) -> Variant:
	return pack[ref.key] if ref.area == "pack" else gear[ref.key]


func _set_at(ref: Dictionary, stack: Variant) -> void:
	if ref.area == "pack":
		pack[ref.key] = stack
	else:
		gear[ref.key] = stack


func accepts(ref: Dictionary, stack: Variant) -> bool:
	if stack == null or ref.area == "pack":
		return true
	return VaelmoraItems.fits(stack.id, ref.key)


# Drag-and-drop: merge like stacks, otherwise swap if both sides accept.
func move(from: Dictionary, to: Dictionary) -> bool:
	if from.area == to.area and from.key == to.key:
		return false
	var a: Variant = get_at(from)
	var b: Variant = get_at(to)
	if a == null:
		return false
	if b != null and b.id == a.id and b.taint == a.taint:
		var room: int = VaelmoraItems.def(a.id).get("stack", 1) - b.count
		if room > 0:
			var moved := mini(room, a.count)
			b.count += moved
			a.count -= moved
			if a.count <= 0:
				_set_at(from, null)
			changed.emit()
			return true
	if from.area == "pack" and to.area == "gear":
		return _wear(from, to.key)
	if from.area == "gear" and to.area == "pack" and b != null:
		return accepts(from, b) and _wear(to, from.key)
	if from.area == "gear" and to.area == "gear" and not (str(from.key).begins_with("belt") and str(to.key).begins_with("belt")):
		return false
	if not accepts(to, a) or not accepts(from, b):
		return false
	_set_at(to, a)
	_set_at(from, b)
	changed.emit()
	return true


# Puts the pack item at `from` on, in gear slot `slot` or, for clothing, in its
# own slot. Everything it overlaps comes off: the first item into the pack slot
# it left, the rest into empty pack slots. Refused if they would not all fit.
func _wear(from: Dictionary, slot: String) -> bool:
	var a: Variant = get_at(from)
	if a == null or not VaelmoraItems.fits(a.id, slot):
		return false
	var home: String = slot if slot.begins_with("belt") else VaelmoraItems.def(a.id).slot
	var off: Array = []
	if gear[home] != null:
		off.append(home)
	for slot_taken in VaelmoraItems.occupies(a.id):
		var owner := worn_in(slot_taken)
		if owner != "" and owner not in off:
			off.append(owner)
	if off.size() - 1 > pack.count(null):
		return false
	var removed: Array = off.map(func(k): return gear[k])
	for k in off:
		gear[k] = null
	pack[from.key] = null
	gear[home] = a
	for i in removed.size():
		pack[from.key if i == 0 else first_empty_pack()] = removed[i]
	changed.emit()
	return true


func first_empty_pack() -> int:
	return pack.find(null)


func equip(from: Dictionary) -> bool:
	var stack: Variant = get_at(from)
	if stack == null:
		return false
	var want: String = VaelmoraItems.def(stack.id).get("slot", "")
	if want == "":
		return false
	var target := want
	if from.area == "gear":
		return false
	if want == "belt":
		target = "belt_a" if gear["belt_a"] == null or gear["belt_b"] != null else "belt_b"
	return move(from, {"area": "gear", "key": target})


func unequip(slot: String) -> bool:
	slot = resolve({"area": "gear", "key": slot}).key
	var index := first_empty_pack()
	if gear[slot] == null or index < 0:
		return false
	return move({"area": "gear", "key": slot}, {"area": "pack", "key": index})


func split(ref: Dictionary) -> bool:
	var stack: Variant = get_at(ref)
	var index := first_empty_pack()
	if stack == null or stack.count < 2 or index < 0:
		return false
	var half: int = stack.count / 2
	stack.count -= half
	pack[index] = make(stack.id, half, stack.wear, stack.taint)
	changed.emit()
	return true


func take_one(ref: Dictionary) -> void:
	var stack: Variant = get_at(ref)
	if stack == null:
		return
	stack.count -= 1
	if stack.count <= 0:
		_set_at(ref, null)
	changed.emit()


func discard(ref: Dictionary) -> void:
	_set_at(ref, null)
	changed.emit()


func sort_pack() -> void:
	var order := VaelmoraItems.CATEGORY_LABEL.keys()
	var items := pack.filter(func(s): return s != null)
	items.sort_custom(func(a, b):
		var ca := order.find(VaelmoraItems.def(a.id).category)
		var cb := order.find(VaelmoraItems.def(b.id).category)
		if ca != cb:
			return ca < cb
		return VaelmoraItems.def(a.id).name < VaelmoraItems.def(b.id).name)
	pack.fill(null)
	for i in items.size():
		pack[i] = items[i]
	changed.emit()


func total_of(id: String) -> int:
	var n := 0
	for s in pack + gear.values():
		if s != null and s.id == id:
			n += s.count
	return n


func is_low(id: String) -> bool:
	var d := VaelmoraItems.def(id)
	return d.has("supply_low") and total_of(id) <= d.supply_low


func weight() -> float:
	var w := 0.0
	for s in pack + gear.values():
		if s != null:
			w += VaelmoraItems.def(s.id).weight * s.count
	return w


const HAND_GUANO_KG := 2.0

# Guano is the only load that is limited: bare hands carry 2 kg, a bag more.
func guano_capacity() -> float:
	if gear["satchel"] != null:
		return VaelmoraItems.def(gear["satchel"].id).get("guano_capacity", HAND_GUANO_KG)
	return HAND_GUANO_KG


func guano_kg() -> float:
	var kg := 0.0
	for s in pack + gear.values():
		if s != null and VaelmoraItems.def(s.id).get("category", "") == "guano":
			kg += VaelmoraItems.def(s.id).weight * s.count
	return kg


func worn_stats() -> Dictionary:
	var out := {"Warmth": 0, "Filtration": 0, "Protection": 0, "Light": 0, "Climbing": 0, "Swarm ward": 0}
	for s in gear.values():
		if s == null:
			continue
		var stats: Dictionary = VaelmoraItems.def(s.id).get("stats", {})
		for k in stats:
			out[k] += stats[k]
	return out
