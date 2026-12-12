extends RefCounted
class_name VaelmoraAssetLibrary

# Runtime prop catalogue for Construction Mode: walks the environment folders, labels
# every .glb with the Vaelmora content taxonomy and answers browser queries. Uses
# DirAccess and ResourceLoader only, so it is safe inside a running game.

enum Category { GEOLOGY, FUNGAL_ECOSYSTEM, SPORE_ACCUMULATION, MYCELIUM_NETWORK, DWELLING, CARCASS, GUANO_DEPOSIT, FUNGAL_FLORA, MISC_PROP }

const CATEGORY_NAMES: Dictionary = {
	Category.GEOLOGY: "Geology",
	Category.FUNGAL_ECOSYSTEM: "Fungal Ecosystem",
	Category.SPORE_ACCUMULATION: "Spore Accumulation",
	Category.MYCELIUM_NETWORK: "Mycelium Network",
	Category.DWELLING: "Dwelling",
	Category.CARCASS: "Carcass",
	Category.GUANO_DEPOSIT: "Guano Deposit",
	Category.FUNGAL_FLORA: "Fungal Flora",
	Category.MISC_PROP: "Misc Prop",
}

# Filename substring -> category, matched top to bottom on the lowercased name so a
# specific family always beats a generic stem: cliffface_mushroom is a rock face
# wearing a fungus, puff_mushroom is the emitter rather than a cap, and the spire
# rules claim rockspire_biolume before the flora rule can reach it.
const CATEGORY_RULES := [
	["puff_mushroom", Category.SPORE_ACCUMULATION],
	["puff_spore", Category.SPORE_ACCUMULATION],
	["spore", Category.SPORE_ACCUMULATION],
	["guano", Category.GUANO_DEPOSIT],
	["carapace_dwelling", Category.DWELLING],
	["dwelling", Category.DWELLING],
	# Beds read as cultivated substrate rather than architecture: bed_2/3 stand open-air
	# under GroundBody at 2-4x scale, bed_1 is the dweller's sleeping mass.
	["mushroom_bed", Category.FUNGAL_ECOSYSTEM],
	["fungal_network", Category.MYCELIUM_NETWORK],
	["myceli", Category.MYCELIUM_NETWORK],
	["carcass", Category.CARCASS],
	["athropod", Category.CARCASS],
	["arthropod", Category.CARCASS],
	["dead_", Category.CARCASS],
	["cliff_face", Category.GEOLOGY],
	["cliffface", Category.GEOLOGY],
	["rockspire", Category.GEOLOGY],
	["rock_spire", Category.GEOLOGY],
	["spire", Category.GEOLOGY],
	["crag", Category.GEOLOGY],
	["boulder", Category.GEOLOGY],
	["lantern", Category.MISC_PROP],
	["basket", Category.MISC_PROP],
	["leather", Category.MISC_PROP],
	["biolume", Category.FUNGAL_FLORA],
	["mushroom", Category.FUNGAL_FLORA],
	["fungus", Category.FUNGAL_FLORA],
]

# Documented fallback for names the table misses: the first root found in the filename
# wins, which keeps an unseen asset near its family instead of dumping it into Misc
# Prop. Root order is the precedence, and a name matching nothing is a Misc Prop.
const FALLBACK_ROOTS := [
	["rock", Category.GEOLOGY], ["stone", Category.GEOLOGY], ["cliff", Category.GEOLOGY],
	["shale", Category.GEOLOGY], ["wall", Category.GEOLOGY], ["pillar", Category.GEOLOGY],
	["puff", Category.SPORE_ACCUMULATION],
	["network", Category.MYCELIUM_NETWORK], ["web", Category.MYCELIUM_NETWORK], ["thread", Category.MYCELIUM_NETWORK],
	["house", Category.DWELLING], ["shelter", Category.DWELLING], ["entrance", Category.DWELLING], ["steps", Category.DWELLING],
	["colony", Category.FUNGAL_ECOSYSTEM], ["grove", Category.FUNGAL_ECOSYSTEM], ["garden", Category.FUNGAL_ECOSYSTEM],
	["corpse", Category.CARCASS], ["carapace", Category.CARCASS], ["bone", Category.CARCASS], ["shell", Category.CARCASS],
	["dropping", Category.GUANO_DEPOSIT], ["mound", Category.GUANO_DEPOSIT], ["deposit", Category.GUANO_DEPOSIT],
	["shroom", Category.FUNGAL_FLORA], ["cap", Category.FUNGAL_FLORA], ["moss", Category.FUNGAL_FLORA], ["lum", Category.FUNGAL_FLORA],
	["crate", Category.MISC_PROP], ["stack", Category.MISC_PROP], ["tool", Category.MISC_PROP],
]

# Placement defaults: degrees of surface tilt the prop's foot can sit on, and the
# minimum centre-to-centre distance in metres. Flat-founded clutter needs level ground,
# while spires and networks drape whatever they are dropped on.
const PLACEMENT := {
	Category.GEOLOGY: [55.0, 10.0],
	Category.FUNGAL_ECOSYSTEM: [22.0, 6.0],
	Category.SPORE_ACCUMULATION: [30.0, 5.0],
	Category.MYCELIUM_NETWORK: [45.0, 4.0],
	Category.DWELLING: [12.0, 14.0],
	Category.CARCASS: [25.0, 9.0],
	Category.GUANO_DEPOSIT: [18.0, 4.5],
	Category.FUNGAL_FLORA: [32.0, 3.0],
	Category.MISC_PROP: [8.0, 1.5],
}

const BLOCKING_BY_CATEGORY := {
	Category.GEOLOGY: true,
	Category.FUNGAL_ECOSYSTEM: false,
	Category.SPORE_ACCUMULATION: true,
	Category.MYCELIUM_NETWORK: false,
	Category.DWELLING: true,
	Category.CARCASS: true,
	Category.GUANO_DEPOSIT: true,
	Category.FUNGAL_FLORA: false,
	Category.MISC_PROP: false,
}

# Families that break their category's norm. Props import at roughly a metre and are
# scaled up inside basin_sculpt.tscn, so this table - not the raw bounds - decides.
const BLOCKING_BY_NAME := [
	["mushroom_bed", true],
	["fungal_network", false],
	["lantern", false],
]

# A measured diagonal this long already fills a walkable volume.
const SOLID_DIAGONAL_METERS := 2.5
const LUMINOUS_HINTS := ["biolume", "luminescent", "lantern", "glow"]
const SPORE_EMITTER_HINTS := ["puff_mushroom", "spore_cap"]

# Paths basin_sculpt.tscn actually instances, tagged so `tag:in_level` finds them.
const IN_LEVEL := [
	"res://terrain/biolume_deepblue_01_512.glb",
	"res://terrain/cliffface_mushroom_01_512.glb",
	"res://terrain/fungal_network_01_512.glb",
	"res://terrain/fungal_network_02_512.glb",
	"res://terrain/mushrooms/biolume_mint_01_512.glb",
	"res://terrain/mushrooms/biolume_mint_02_512.glb",
	"res://terrain/mushrooms/biolume_purple_01_512.glb",
	"res://terrain/mushrooms/biolume_purple_02_512.glb",
	"res://terrain/mushrooms/biolume_teal_01_512.glb",
	"res://terrain/mushrooms/carapace_dwelling_02.glb",
	"res://terrain/mushrooms/cliff_face_01_512.glb",
	"res://terrain/mushrooms/dead_athropod_01_512.glb",
	"res://terrain/mushrooms/folded_leather_stack_512.glb",
	"res://terrain/mushrooms/fruit_basket_01_512.glb",
	"res://terrain/mushrooms/guano_mound_01_512.glb",
	"res://terrain/mushrooms/guano_mound_02_512.glb",
	"res://terrain/mushrooms/guano_mound_03_512.glb",
	"res://terrain/mushrooms/mushroom lantern 3d model.glb",
	"res://terrain/mushrooms/mushroom_bed_1.glb",
	"res://terrain/mushrooms/mushroom_bed_2_512.glb",
	"res://terrain/mushrooms/mushroom_bed_3_512.glb",
	"res://terrain/mushrooms/puff_mushroom_01_200k.glb",
	"res://terrain/mushrooms/puff_mushroom_02_512.glb",
	"res://terrain/mushrooms/rock_spires_01_512.glb",
	"res://terrain/rockspire_biolume_01.glb",
]

# The only prop that instances res://terrain/mushrooms/puff_spores.tscn in the level.
const SPORE_HOST_PATHS := ["res://terrain/mushrooms/puff_mushroom_01_200k.glb"]

const SKIP_DIRECTORIES := ["_originals", "demo", "addons", "export_templates", ".godot", ".import", "script_templates"]

var entries: Array[VaelmoraAssetEntry]

var _by_path := {}
var _scenes := {}
var _boxes := {}
var _unresolved := {}

# Idempotent: rows for paths seen before are reused, so lazily measured boxes survive a
# re-scan while removed files drop out and new ones slot into place.
func scan(root_dirs: Array[String] = ["res://terrain"]) -> void:
	var paths := PackedStringArray()
	for dir in root_dirs:
		_walk(dir, paths)
	paths.sort()
	var previous := {}
	for row in entries:
		previous[row.path] = row
	var rebuilt: Array[VaelmoraAssetEntry] = []
	for path in paths:
		var kept := previous.get(path) as VaelmoraAssetEntry
		rebuilt.append(kept if kept != null else _describe(path))
	_mark_preferred(rebuilt)
	rebuilt.sort_custom(_compare)
	entries = rebuilt
	_by_path.clear()
	for row in entries:
		_by_path[row.path] = row
	if not _unresolved.is_empty():
		push_warning("AssetLibrary: %d prop scene(s) yielded no usable bounds" % _unresolved.size())


func categories_present() -> Array[int]:
	var found: Array[int] = []
	for value: int in Category.values():
		if not entries_in(value).is_empty():
			found.append(value)
	return found


func entries_in(category: int) -> Array[VaelmoraAssetEntry]:
	var found: Array[VaelmoraAssetEntry] = []
	for row in entries:
		if row.category == category:
			found.append(row)
	return found

# Empty query means everything. `tag:` and `cat:` prefixes filter, every other word has
# to appear in the display name, logical name, path or tag list, and all of them AND.
func search(query: String) -> Array[VaelmoraAssetEntry]:
	var words := PackedStringArray()
	var wanted_tags := PackedStringArray()
	var wanted_categories: Array[int] = []
	for token in query.replace("\t", " ").split(" ", false):
		var lowered := token.to_lower()
		var colon := lowered.find(":")
		if colon > 0 and (lowered.begins_with("tag:") or lowered.begins_with("cat:") or lowered.begins_with("category:")):
			if lowered.begins_with("tag:"):
				wanted_tags.append(lowered.substr(colon + 1))
			else:
				wanted_categories.append(_category_value(lowered.substr(colon + 1)))
		else:
			words.append(lowered)
	var found: Array[VaelmoraAssetEntry] = []
	for row in entries:
		if not wanted_categories.is_empty() and not wanted_categories.has(row.category):
			continue
		if not _tags_match(row, wanted_tags):
			continue
		if not words.is_empty():
			var haystack := "%s %s %s %s" % [row.display_name, row.logical_name, row.path, " ".join(row.tags)]
			var hit := true
			for word in words:
				if not haystack.to_lower().contains(word):
					hit = false
					break
			if not hit:
				continue
		found.append(row)
	return found


func variants_of(logical_name: String) -> Array[VaelmoraAssetEntry]:
	var needle := _word(logical_name)
	var found: Array[VaelmoraAssetEntry] = []
	for row in entries:
		if _word(row.logical_name) == needle:
			found.append(row)
	return found


func entry(path: String) -> VaelmoraAssetEntry:
	var found := _by_path.get(path) as VaelmoraAssetEntry
	return found


func preferred_entry(path: String) -> VaelmoraAssetEntry:
	var found := entry(path)
	if found == null:
		return null
	for variant in variants_of(found.logical_name):
		if variant.preferred:
			return variant
	return found

# The lazy door into the prop library: scenes load on demand and measuring happens
# here, so listing 36 rows never touches a scene file.
func scene(path: String) -> PackedScene:
	var packed := _load(path)
	if not _boxes.has(path):
		_measure(path, packed)
	return packed


func _walk(dir: String, out: PackedStringArray) -> void:
	var access := DirAccess.open(dir)
	if access == null:
		return
	access.list_dir_begin()
	var name := access.get_next()
	while not name.is_empty():
		var path := dir.path_join(name)
		if access.current_is_dir():
			if not SKIP_DIRECTORIES.has(name) and not path.begins_with("res://demo") and not path.begins_with("res://addons"):
				_walk(path, out)
		elif path.get_extension().to_lower() == "glb" or path == "res://terrain/paths/ground_cover/fungal_network_cover.tscn":
			out.append(path)
		name = access.get_next()
	access.list_dir_end()


func _describe(path: String) -> VaelmoraAssetEntry:
	var row := VaelmoraAssetEntry.new()
	var stem := _word(path.get_file().get_basename())
	row.path = path
	row.display_name = VaelmoraAssetEntry.display_name_for(path)
	row.logical_name = VaelmoraAssetEntry.logical_name_for(path)
	row.category = _category_for(stem)
	row.bioluminescent = _contains_any(stem, LUMINOUS_HINTS)
	row.emits_spores = _contains_any(stem, SPORE_EMITTER_HINTS) or SPORE_HOST_PATHS.has(path)
	row.blocks_navigation = _blocks(stem, row.category)
	var placement: Array = PLACEMENT.get(row.category, [25.0, 3.0])
	row.default_max_slope_degrees = float(placement[0])
	row.default_spacing_meters = float(placement[1])
	row.bounding_box = VaelmoraAssetEntry.PLACEHOLDER_BOX
	row.tags = _tags_for(row, stem)
	return row


func _tags_for(row: VaelmoraAssetEntry, stem: String) -> PackedStringArray:
	var tags := PackedStringArray([String(VaelmoraAssetEntry.CATEGORY_KEYS[clampi(row.category, 0, VaelmoraAssetEntry.CATEGORY_KEYS.size() - 1)])])
	tags.append(_variant_tag(stem))
	if IN_LEVEL.has(row.path):
		tags.append("in_level")
	if row.bioluminescent:
		tags.append("bioluminescent")
	if row.emits_spores:
		tags.append("spore_emitter")
	if row.blocks_navigation:
		tags.append("blocking")
	return tags


func _category_for(stem: String) -> int:
	for rule in CATEGORY_RULES:
		if stem.contains(String(rule[0])):
			return int(rule[1])
	for root in FALLBACK_ROOTS:
		if stem.contains(String(root[0])):
			return int(root[1])
	push_warning("AssetLibrary: nothing in the taxonomy matched %s, filed as Misc Prop" % stem)
	return Category.MISC_PROP


func _blocks(stem: String, category: int) -> bool:
	for rule in BLOCKING_BY_NAME:
		if stem.contains(String(rule[0])):
			return bool(rule[1])
	return bool(BLOCKING_BY_CATEGORY.get(category, false))


func _mark_preferred(list: Array[VaelmoraAssetEntry]) -> void:
	var names := PackedStringArray()
	for row in list:
		row.preferred = false
		if not names.has(row.logical_name):
			names.append(row.logical_name)
	for name in names:
		var pick: VaelmoraAssetEntry = null
		for row in list:
			if row.logical_name != name:
				continue
			if pick == null or _is_better_variant(row, pick):
				pick = row
		pick.preferred = true

# The 512 reduction is what the basin standardises on; a family without one falls back
# to the shortest filename, which is the untouched original.
func _is_better_variant(row: VaelmoraAssetEntry, incumbent: VaelmoraAssetEntry) -> bool:
	var reduced := _variant_tag(_word(row.path.get_file().get_basename())) == "lod_512"
	var incumbent_reduced := _variant_tag(_word(incumbent.path.get_file().get_basename())) == "lod_512"
	if reduced != incumbent_reduced:
		return reduced
	return row.path.get_file().length() < incumbent.path.get_file().length()


func _variant_tag(stem: String) -> String:
	for i in range(stem.length() - 1, maxi(0, stem.length() - 12), -1):
		if stem[i] == "_":
			var tail := stem.substr(i + 1)
			if _is_resolution_tail(tail):
				return "lod_" + tail
	return "fullres"


func _is_resolution_tail(tail: String) -> bool:
	var digits := tail
	var has_unit := tail.length() > 1 and (tail.right(1) == "k" or tail.right(1) == "m")
	if has_unit:
		digits = tail.substr(0, tail.length() - 1)
	if not digits.is_valid_int() or int(digits) <= 0:
		return false
	return digits.length() >= 3 or has_unit


func _compare(a: VaelmoraAssetEntry, b: VaelmoraAssetEntry) -> bool:
	if a.category != b.category:
		return a.category < b.category
	if a.display_name.to_lower() != b.display_name.to_lower():
		return a.display_name.to_lower() < b.display_name.to_lower()
	return a.path < b.path


func _category_value(text: String) -> int:
	var needle := _word(text)
	for value in CATEGORY_NAMES:
		if _word(String(CATEGORY_NAMES[value])) == needle:
			return int(value)
	var names: Array = Category.keys()
	for i in names.size():
		if _word(String(names[i])) == needle:
			return i
	return int(text) if text.is_valid_int() else -1


func _tags_match(row: VaelmoraAssetEntry, wanted: PackedStringArray) -> bool:
	for tag in wanted:
		var found := false
		for owned in row.tags:
			if _word(owned) == _word(tag):
				found = true
				break
		if not found:
			return false
	return true


func _contains_any(stem: String, hints: Array) -> bool:
	for hint in hints:
		if stem.contains(String(hint)):
			return true
	return false

# Single grouping form for names, tags and queries: lowercase, one separator style.
func _word(text: String) -> String:
	return text.to_lower().replace("-", "_").replace(" ", "_")


func _load(path: String) -> PackedScene:
	if not _scenes.has(path):
		var loaded: PackedScene = null
		if ResourceLoader.exists(path):
			loaded = ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_REUSE) as PackedScene
		_scenes[path] = loaded
		if loaded == null:
			_unresolved[path] = true
	return _scenes[path] as PackedScene


func _measure(path: String, packed: PackedScene) -> void:
	var box := VaelmoraAssetEntry.PLACEHOLDER_BOX
	var root: Node = null
	if packed != null:
		root = packed.instantiate()
	if root == null:
		_unresolved[path] = true
	else:
		var measured := _union(root)
		root.free()
		if measured.size.length() > 0.0:
			box = measured
		else:
			_unresolved[path] = true
	_boxes[path] = box
	var row := entry(path)
	if row == null:
		return
	row.bounding_box = box
	# A prop that measures large blocks the walker even when its name said otherwise.
	if box.size.length() >= SOLID_DIAGONAL_METERS:
		row.blocks_navigation = true

# Union of every MeshInstance3D below the instance root, in that root's local space.
func _union(root: Node) -> AABB:
	var out := AABB()
	var found := false
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var node: Node = item[0]
		var at: Transform3D = item[1]
		if node != root and node is Node3D:
			at = at * (node as Node3D).transform
		var instance := node as MeshInstance3D
		if instance != null and instance.mesh != null:
			var local := instance.custom_aabb
			if local.size.length() <= 0.0:
				local = instance.mesh.get_aabb()
			for bit in 8:
				var point := local.position + Vector3(float(bit & 1) * local.size.x, float(bit >> 1 & 1) * local.size.y, float(bit >> 2 & 1) * local.size.z)
				var point_box := AABB(at * point, Vector3.ZERO)
				out = point_box if not found else out.merge(point_box)
			found = true
		for child in node.get_children():
			stack.append([child, at])
	return out
