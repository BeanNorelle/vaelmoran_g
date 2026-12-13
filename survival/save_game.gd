extends Node
class_name VaelmoraSaveGame

# Saving and loading the walker's progress, one save slot.
#
# The survival loop adds this node and calls load_on_start(). It saves:
#   - survival stats (health, satiety, lantern oil and mode, spores breathed);
#   - the inventory (pack and worn gear);
#   - where she stands, which way she faces, her stamina, lantern on or off;
#   - every station: guano left in each deposit, what grows in each bed and how
#     far along, the carcass's chitin, the wild Cremini patches, and any caches
#     of dropped guano or of what she lost when she fell;
#   - what she has learnt (the Cremini culture) and said (first-time lines).
# Swarms start settled after a load, and spore-powder footprints are not kept.
#
# When it saves: entering the dwelling, every few minutes, and on quitting.
#   F5        save now
#   F9        load the last save (reloads the basin)
#   Shift+F9  start a new game (deletes the save)

const PATH := "user://vaelmora_save.json"
const VERSION := 1
const STATION_KINDS := ["deposit", "bed", "carcass", "wild"]

## Seconds between autosaves while playing.
@export var autosave_seconds := 180.0

var loop: Node
var _ready_to_save := false
var _until_autosave := 0.0
var _was_at_dwelling := true
## Set by F9 / Shift+F9 across the scene reload: what the next start does.
static var _next_start := ""


func _ready() -> void:
	# Keeps listening while the inventory pauses the game.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_until_autosave = autosave_seconds


static func has_save() -> bool:
	return FileAccess.file_exists(PATH)


## Called once by the survival loop after its stations exist. Returns true if
## a save was loaded (the loop then skips its new-game introduction).
func load_on_start() -> bool:
	var start := _next_start
	_next_start = ""
	if start == "new":
		_reset_to_new_game()
		_arm()
		return false
	if not has_save():
		_arm()
		return false
	var data: Variant = _read()
	if data == null:
		_arm()
		return false
	_apply(data)
	return true


func _arm() -> void:
	# Don't overwrite a good save with half-built state while the basin loads.
	await get_tree().create_timer(2.0).timeout
	_ready_to_save = true
	_was_at_dwelling = loop.survival.at_dwelling


func _process(delta: float) -> void:
	if not _ready_to_save or get_tree().paused:
		return
	var home: bool = loop.survival.at_dwelling
	if home and not _was_at_dwelling:
		save("Home.  Progress saved.")
	_was_at_dwelling = home
	_until_autosave -= delta
	if _until_autosave <= 0.0:
		save()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_F5:
		save("Progress saved.")
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_F9:
		get_viewport().set_input_as_handled()
		if key.shift_pressed:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
			_next_start = "new"
		elif not has_save():
			loop.survival.say("No saved game yet.  F5 saves.", Color(0.6, 0.6, 0.6))
			return
		get_tree().paused = false
		get_tree().reload_current_scene()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _ready_to_save:
		save()


# -------------------------------------------------------------------- save

func save(message := "") -> bool:
	if not _ready_to_save:
		return false
	_until_autosave = autosave_seconds
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file == null:
		push_warning("Save failed: %s" % error_string(FileAccess.get_open_error()))
		return false
	file.store_string(JSON.stringify(_collect(), "\t"))
	file.close()
	if message != "":
		loop.survival.say(message, Color(0.55, 0.8, 0.75))
	return true


func _collect() -> Dictionary:
	var survival: Node = loop.survival
	var inv: VaelmoraInventory = survival.inventory()
	var walker: Node3D = loop.walker
	var figure := walker.get_node_or_null(^"Figure") as Node3D
	var stations := []
	var caches := []
	for s: Dictionary in loop._stations:
		if s.kind == "cache":
			caches.append({"at": _vec(s.node.global_position), "items": s.items, "title": s.title})
		elif s.kind in STATION_KINDS:
			var entry := {"kind": s.kind, "node": _key(s.node)}
			match s.kind:
				"deposit":
					entry.kg = s.kg
				"bed":
					for field in ["crop", "elapsed", "duration", "yield", "item"]:
						entry[field] = s[field]
					entry.regrow = s.get("regrow", false)
					entry.base_yield = s.get("base_yield", s.yield)
				"carcass":
					entry.ready = s.ready
					entry.regrow = s.regrow
				"wild":
					entry.caps = s.caps
					entry.regrow = s.regrow
			stations.append(entry)
	return {
		"version": VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"survival": {
			"health": survival.health, "max_health": survival.max_health,
			"satiety": survival.satiety, "tank_ml": survival.tank_ml,
			"lantern": survival.lantern, "spores": survival.spores,
		},
		"inventory": {"pack": inv.pack, "gear": inv.gear},
		"walker": {
			"at": _vec(walker.global_position),
			"facing": figure.rotation.y if figure != null else 0.0,
			"stamina": walker.get("stamina"),
			"lantern_on": walker.get("lantern_on"),
		},
		"progress": {
			"cremini_cultured": loop.cremini_cultured,
			"first_words": loop._first_words_played,
			"swarm_line": loop._swarm_line_played,
			"hearth_reserve_ml": loop._hearth_reserve_ml,
		},
		"stations": stations,
		"caches": caches,
	}


# -------------------------------------------------------------------- load

func _read() -> Variant:
	var text := FileAccess.get_file_as_string(PATH)
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY or int(data.get("version", 0)) != VERSION:
		push_warning("Save at %s is unreadable or from another version; starting fresh." % PATH)
		return null
	return data


func _apply(data: Dictionary) -> void:
	var survival: Node = loop.survival
	var stats: Dictionary = data.get("survival", {})
	for field in ["health", "max_health", "satiety", "tank_ml", "spores"]:
		if stats.has(field):
			survival.set(field, float(stats[field]))
	if stats.has("lantern"):
		survival.lantern = int(stats.lantern)
	var inv: VaelmoraInventory = survival.inventory()
	var saved_inv: Dictionary = data.get("inventory", {})
	var pack: Array = saved_inv.get("pack", [])
	for i in inv.pack.size():
		inv.pack[i] = _stack(pack[i]) if i < pack.size() else null
	var gear: Dictionary = saved_inv.get("gear", {})
	for slot in inv.gear:
		inv.gear[slot] = _stack(gear.get(slot))
	inv.changed.emit()
	var progress: Dictionary = data.get("progress", {})
	loop.cremini_cultured = bool(progress.get("cremini_cultured", false))
	loop._first_words_played = bool(progress.get("first_words", false))
	loop._swarm_line_played = bool(progress.get("swarm_line", false))
	loop._hearth_reserve_ml = float(progress.get("hearth_reserve_ml", 0.0))
	var by_key := {}
	for s: Dictionary in loop._stations:
		if s.kind in STATION_KINDS:
			by_key[s.kind + ":" + _key(s.node)] = s
	for entry: Dictionary in data.get("stations", []):
		var s: Variant = by_key.get(str(entry.kind) + ":" + str(entry.node))
		if s == null:
			continue  # the level changed since this save; that station keeps its default
		match s.kind:
			"deposit":
				s.kg = clampf(float(entry.kg), 0.0, s.max_kg)
				loop._update_deposit_visual(s)
			"bed":
				s.crop = str(entry.crop)
				s.item = str(entry.item)
				s.elapsed = float(entry.elapsed)
				s.duration = float(entry.duration)
				s.yield = int(entry.yield)
				s.regrow = bool(entry.get("regrow", false))
				s.base_yield = int(entry.get("base_yield", entry.yield))
				loop._update_bed_visual(s)
			"carcass":
				s.ready = bool(entry.ready)
				s.regrow = float(entry.regrow)
			"wild":
				s.caps = clampi(int(entry.caps), 0, s.max_caps)
				s.regrow = float(entry.regrow)
				s.node.set("caps_left", s.caps)
	for cache: Dictionary in data.get("caches", []):
		var items := {}
		for id in cache.items:
			items[id] = int(cache.items[id])
		loop._make_cache(_unvec(cache.at), items, str(cache.title))
	_place_walker(data.get("walker", {}))


## The spore field places the walker at its spawn once it has built; wait for
## that, then put her back where she was.
func _place_walker(saved: Dictionary) -> void:
	var walker: Node3D = loop.walker
	for i in 120:
		if walker.get("field") != null:
			break
		await get_tree().process_frame
	await get_tree().process_frame
	if saved.has("at"):
		walker.global_position = _unvec(saved.at)
		(walker as CharacterBody3D).velocity = Vector3.ZERO
	var figure := walker.get_node_or_null(^"Figure") as Node3D
	if figure != null and saved.has("facing"):
		figure.rotation.y = float(saved.facing)
	if saved.has("stamina"):
		walker.set("stamina", float(saved.stamina))
	if saved.has("lantern_on"):
		walker.set("lantern_on", bool(saved.lantern_on))
	_arm()


## A new game: the autoloaded survival stats and inventory outlive a scene
## reload, so put them back to their first-day values.
func _reset_to_new_game() -> void:
	var survival: Node = loop.survival
	var fresh: Node = load(survival.get_script().resource_path).new()
	for field in ["health", "max_health", "satiety", "tank_ml", "lantern", "spores"]:
		survival.set(field, fresh.get(field))
	fresh.free()
	var kit := VaelmoraInventory.new()
	kit.fill_starting_kit()
	var inv: VaelmoraInventory = survival.inventory()
	for i in inv.pack.size():
		inv.pack[i] = kit.pack[i]
	for slot in inv.gear:
		inv.gear[slot] = kit.gear[slot]
	inv.changed.emit()
	loop._first_words_played = false
	loop._swarm_line_played = false


# ----------------------------------------------------------------- helpers

func _key(node: Node) -> String:
	return str(loop.owner.get_path_to(node)) if loop.owner != null else str(node.get_path())


func _stack(saved: Variant) -> Variant:
	if typeof(saved) != TYPE_DICTIONARY:
		return null
	var stack: Dictionary = saved.duplicate(true)
	# JSON keeps every number as a float; counts are whole.
	if stack.has("count"):
		stack.count = int(stack.count)
	return stack


func _vec(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _unvec(a: Variant) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a is Array and a.size() == 3 else Vector3.ZERO
