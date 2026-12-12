extends Resource
class_name VaelmoraAssetEntry

# One catalogue row for an environment prop. Every field except bounding_box is
# derived from the filename and the lookup tables in AssetLibrary.gd, so scanning
# the library never opens a .glb.

# Index parity with VaelmoraAssetLibrary.Category; kept here so a row can name its
# own category without pointing back at the scanner.
const CATEGORY_LABELS := ["Geology", "Fungal Ecosystem", "Spore Accumulation", "Mycelium Network", "Dwelling", "Carcass", "Guano Deposit", "Fungal Flora", "Misc Prop"]
const CATEGORY_KEYS := ["geology", "fungal_ecosystem", "spore_accumulation", "mycelium_network", "dwelling", "carcass", "guano_deposit", "fungal_flora", "misc_prop"]
const PLACEHOLDER_BOX := AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
# Batch naming leftovers that describe the file rather than the asset, so
# "mushroom lantern 3d model" and "mushroom_lantern_512" group as one family.
const NOISE_TOKENS := ["3d", "model", "mesh", "asset", "prop", "glb"]

@export var path: String = ""
@export var display_name: String = ""
@export var logical_name: String = ""
@export var category: int = 8
@export var tags: PackedStringArray = PackedStringArray()
@export var bioluminescent: bool = false
@export var emits_spores: bool = false
@export var blocks_navigation: bool = false
@export var default_max_slope_degrees: float = 25.0
@export var default_spacing_meters: float = 3.0
@export var preferred: bool = false
@export var bounding_box: AABB = PLACEHOLDER_BOX

func category_name() -> String:
	return CATEGORY_LABELS[clampi(category, 0, CATEGORY_LABELS.size() - 1)]

# "res://terrain/mushrooms/rock_spires_01_512.glb" -> "Rock Spires 01"
static func display_name_for(asset_path: String) -> String:
	var tokens := _tokens(asset_path.get_file().get_basename())
	if tokens.size() > 1 and _is_resolution(tokens[tokens.size() - 1]):
		tokens.remove_at(tokens.size() - 1)
	var out := ""
	for token in tokens:
		out += " " if out.length() > 0 else ""
		out += token.left(1).to_upper() + token.substr(1)
	return out if out.length() > 0 else asset_path.get_file().get_basename()

# Grouping key for LOD variants: resolution and batch noise come off, the asset
# index stays, so rock_spires_01 / _512 / _1024 collapse onto one family.
static func logical_name_for(asset_path: String) -> String:
	var tokens := _tokens(asset_path.get_file().get_basename())
	while tokens.size() > 1:
		var last := tokens[tokens.size() - 1]
		if not _is_resolution(last) and not NOISE_TOKENS.has(last):
			break
		tokens.remove_at(tokens.size() - 1)
	return "_".join(tokens)

static func _tokens(stem: String) -> PackedStringArray:
	var words := PackedStringArray()
	for chunk in stem.to_lower().replace("-", "_").split("_", false):
		for word in chunk.split(" ", false):
			words.append(word)
	return words

# 512 / 1024 / 2048 or a 200k style unit tag. Two-digit tails such as "01" or "1"
# are asset indices and must survive, otherwise every numbered prop merges.
static func _is_resolution(token: String) -> bool:
	var digits := token
	var last := token.right(1).to_lower()
	if token.length() > 1 and (last == "k" or last == "m"):
		digits = token.substr(0, token.length() - 1)
	if not digits.is_valid_int() or int(digits) <= 0:
		return false
	return digits.length() >= 3 or digits.length() != token.length()
