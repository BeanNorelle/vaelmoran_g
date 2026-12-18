extends RefCounted
class_name VaelmoraItems

# Every item the inventory knows about. Kept as plain data so a designer can add
# a line here without touching the screen. Fields:
#   name, category, icon      - shown in the detail panel; icon is a glyph key
#   slot                      - gear slot it equips to ("" = cannot be worn)
#   covers                    - further gear slots a worn item takes up, e.g. a
#                               long tunic worn on the body also fills the legs.
#                               Whatever sits there goes back to the pack.
#   model                     - garment mesh in vaelmoran_female_168.glb shown
#                               while it is worn (see VaelmoraOutfit)
#   stack, weight             - max per slot, kilograms per unit
#   supply_low                - if set, amber "low supply" when the total carried
#                               falls to this many or fewer
#   stats                     - Warmth / Filtration / Protection / Light, summed
#                               across worn gear in the kit panel
#   use                       - effect key the screen applies to the walker
#   desc                      - one or two lines of field-note flavour

const CATEGORY_LABEL := {
	"guano": "Guano  ·  0.5 kg units",
	"gear": "Worn gear",
	"tool": "Tool",
	"fuel": "Fuel",
	"food": "Provision",
	"medicine": "Remedy",
	"material": "Material",
}

const DEFS := {
	"fibre_hood": {
		"name": "Pale Fibre Hood", "category": "gear", "icon": "hood", "slot": "head",
		"stack": 1, "weight": 0.4, "stats": {"Warmth": 2},
		"desc": "Felted from mycelium mats and left unbleached. Keeps drifting spores out of the hair.",
	},
	"spore_filter": {
		"name": "Woven Spore Filter", "category": "gear", "icon": "mask", "slot": "mask",
		"model": "mask_filter_01", "stack": 1, "weight": 0.3, "stats": {"Filtration": 3},
		"desc": "Layered fungal fibre over a chitin rim. Clogs as it works; swap it before it greys through.",
	},
	"chitin_wrap": {
		"name": "Chitin-Plated Wrap", "category": "gear", "icon": "wrap", "slot": "torso",
		"model": "commoner_shirt_02", "stack": 1, "weight": 2.1, "stats": {"Warmth": 2, "Protection": 3},
		"desc": "Moulted carapace plates stitched onto a fibre wrap. Weathered, but nothing in the basin bites through it.",
	},
	"fibre_gloves": {
		"name": "Fibre-Bound Gloves", "category": "gear", "icon": "glove", "slot": "hands",
		"stack": 1, "weight": 0.3, "stats": {"Warmth": 1, "Protection": 1},
		"desc": "Wrapped thread over the knuckles. Enough to handle biting caps without blistering.",
	},
	"mycelium_leggings": {
		"name": "Mycelium Leggings", "category": "gear", "icon": "legs", "slot": "legs",
		"model": "commoner_pants_02", "stack": 1, "weight": 0.9, "stats": {"Warmth": 2, "Protection": 1},
		"desc": "Dense, springy and quiet. Spore drifts slough off instead of soaking in.",
	},
	"commoner_tunic": {
		"name": "Commoner Tunic", "category": "gear", "icon": "tunic", "slot": "torso",
		"covers": ["legs"], "model": "traveling_tunic_02", "thumbnail": preload("res://thumbnails/travelling_tunic_02_thumbnail.png"), "stack": 1, "weight": 0.8, "stats": {"Warmth": 2},
		"desc": "Plain fibre cloth, belted at the waist and long enough to need nothing under it. Takes the place of both a body piece and leggings.",
	},
	"hooded_cloak": {
		"name": "Hooded Cloak", "category": "gear", "icon": "cloak", "slot": "outer",
		"covers": ["head"], "stack": 1, "weight": 1.1, "stats": {"Warmth": 3, "Filtration": 1},
		"desc": "Heavy mycelium felt worn over everything else. The deep hood stands in for a hat or hood.",
	},
	"felted_slippers": {
		"name": "Felted Slippers", "category": "gear", "icon": "boot", "slot": "feet",
		"model": "traveling_shoes_01", "thumbnail": preload("res://thumbnails/foot_wraps_01_thumbnail.png"), "stack": 1, "weight": 0.5, "stats": {"Warmth": 1},
		"desc": "Soft-soled for the dwelling paths. Quiet on ash, useless in deep drifts.",
	},
	"survey_lantern": {
		"name": "Survey Lantern", "category": "tool", "icon": "lantern", "slot": "lantern",
		"thumbnail": preload("res://thumbnails/Bioluminescent Larva Lantern-3.png"), "stack": 1, "weight": 1.2, "stats": {"Light": 3},
		"desc": "Cold blue lumen in a resin globe. Burns oil faster the fuller it is.",
	},
	# Guano carriers. Bare hands hold 2 kg; each carrier replaces that limit.
	"small_guano_bag": {
		"name": "Small Guano Bag", "category": "gear", "icon": "satchel", "slot": "satchel", "model": "small_guano_bag",
		"thumbnail": preload("res://thumbnails/small guano bag.png"), "stack": 1, "weight": 0.3, "guano_capacity": 5.0,
		"desc": "A fibre pouch sealed with resin. Holds 5 kg of guano.",
	},
	"fibre_sack": {
		"name": "Mycelium Fibre Sack", "category": "gear", "icon": "satchel", "slot": "satchel",
		"stack": 1, "weight": 0.6, "guano_capacity": 10.0,
		"desc": "Woven mycelium, double-stitched at the seams. Holds 10 kg of guano.",
	},
	"reinforced_bag": {
		"name": "Reinforced Guano Bag", "category": "gear", "icon": "satchel", "slot": "satchel",
		"stack": 1, "weight": 1.1, "guano_capacity": 17.0,
		"desc": "Chitin plates sewn along the base so it can be dragged over rock. Holds 17 kg.",
	},
	"expedition_pack": {
		"name": "Expedition Backpack", "category": "gear", "icon": "satchel", "slot": "satchel",
		"stack": 1, "weight": 1.8, "guano_capacity": 27.0,
		"desc": "A framed pack braced with rock flea chitin. Holds 27 kg for the deep chambers.",
	},
	"carapace_knife": {
		"name": "Carapace Knife", "category": "tool", "icon": "knife", "slot": "tool",
		"thumbnail": preload("res://thumbnails/Chitin-Carved Dagger with Leather Grip-2.png"), "stack": 1, "weight": 0.4,
		"desc": "A ground edge of beetle shell bound to a stalk handle. For harvesting caps and cutting thread.",
	},
	"lumen_oil": {
		"name": "Lumen Oil Flask", "category": "fuel", "icon": "flask", "slot": "belt",
		"thumbnail": preload("res://thumbnails/Glowing Golden Flask with Leather Wrap-1.png"), "stack": 8, "weight": 0.15, "supply_low": 1, "use": "refuel", "fuel_ml": 125,
		"desc": "125 ml of lantern fuel rendered from guano at the hearth. Pour it into the lantern from anywhere.",
	},
	"water_skin": {
		"name": "Filtered Water Skin", "category": "food", "icon": "waterskin", "slot": "belt",
		"stack": 3, "weight": 0.6, "supply_low": 1, "use": "drink",
		"desc": "Seep water run through charcoal and fibre. Restores breath after a hard crossing.",
	},
	"dried_caps": {
		"name": "Dried Mint Caps", "category": "food", "icon": "cap", "slot": "belt",
		"stack": 10, "weight": 0.1, "supply_low": 2, "use": "eat", "satiety": 8,
		"desc": "Bioluminescent mint caps, dried until the glow fades. Takes the edge off hunger.",
	},
	"ashen_caps": {
		"name": "Ashen Caps", "category": "food", "icon": "cap", "slot": "belt",
		"stack": 10, "weight": 0.1, "use": "eat_tainted", "satiety": 8,
		"desc": "Gathered too close to the ash vents. Edible, but the grey reaches the lungs.",
	},
	"spore_salve": {
		"name": "Spore Salve", "category": "medicine", "icon": "jar", "slot": "belt",
		"stack": 5, "weight": 0.2, "use": "salve",
		"desc": "Resin and crushed lichen. Smeared under the filter, it eases the sting of biting spores.",
	},
	"cremini": {
		"name": "Cremini Mushroom", "category": "food", "icon": "cap", "slot": "belt",
		"stack": 20, "weight": 0.05, "supply_low": 2, "use": "eat", "satiety": 12, "heal_pct": 5.0,
		"desc": "Brown, firm and earthy. Grown on guano in the dwelling beds. Restores 5% health.",
	},
	"fungal_thread": {
		"name": "Mushroom Fibre", "category": "material", "icon": "thread", "stack": 40, "weight": 0.05,
		"thumbnail": preload("res://thumbnails/Ivory Mushroom Fiber Bundle-4.png"),
		"desc": "Pale hyphae from fibrous fungi, spun dry. The base of every bag, strap and glove.",
	},
	"rock_flea_chitin": {
		"name": "Rock Flea Chitin", "category": "material", "icon": "shard", "stack": 10, "weight": 0.25,
		"desc": "Springy, ridged plates from a rock flea. Grips stone where nothing else will.",
	},
	"climbing_gloves": {
		"name": "Rock Climbing Gloves", "category": "gear", "icon": "glove", "slot": "hands",
		"stack": 1, "weight": 0.4, "stats": {"Protection": 1, "Climbing": 2},
		"desc": "Mushroom fibre over rock flea chitin pads. Opens routes up sheer cavern walls.",
	},
	"swarm_veil": {
		"name": "Swarm Veil", "category": "gear", "icon": "hood", "slot": "head",
		"stack": 1, "weight": 0.5, "stats": {"Protection": 1, "Swarm ward": 40},
		"desc": "Fine fibre mesh hung from a chitin brim and tied at the throat. Stings land on the mesh, not the skin: swarm damage -40%.",
	},
	"violet_cap": {
		"name": "Violet Cap", "category": "food", "icon": "cap", "slot": "belt",
		"thumbnail": preload("res://thumbnails/Violet Mushroom with Mycelium Strands-6.png"), "stack": 6, "weight": 0.08, "use": "bait",
		"desc": "A dusky violet mushroom grown on guano. Swarm insects can't leave its scent alone. Throw it (B) to draw a swarm off for 15 seconds.",
	},
	"guano_depleted": {
		"name": "Depleted Guano", "category": "guano", "icon": "guano", "stack": 54, "weight": 0.5,
		"quality": "depleted",
		"desc": "Dry and crumbling, from an abandoned roost. Grows 3 mushrooms per kg.",
	},
	"guano_common": {
		"name": "Common Guano", "category": "guano", "icon": "guano", "stack": 54, "weight": 0.5,
		"quality": "common",
		"desc": "From an ordinary deposit. Grows 5 mushrooms per kg.",
	},
	"guano_rich": {
		"name": "Rich Guano", "category": "guano", "icon": "guano", "stack": 54, "weight": 0.5,
		"quality": "rich",
		"desc": "Dark and warm from an active roost. Grows 7 mushrooms per kg.",
	},
	"guano_pristine": {
		"name": "Pristine Guano", "category": "guano", "icon": "guano", "stack": 54, "weight": 0.5,
		"quality": "pristine",
		"desc": "From the deep nesting chambers. Grows 10 mushrooms per kg.",
	},
	"glow_resin": {
		"name": "Glow Resin", "category": "material", "icon": "resin", "stack": 10, "weight": 0.15,
		"desc": "Weeps from biolume stalks. Pressed, it becomes lumen oil.",
	},
	"chitin_shard": {
		"name": "Chitin Shard", "category": "material", "icon": "shard", "stack": 10, "weight": 0.2,
		"thumbnail": preload("res://thumbnails/Jagged Chitin Shell Shard-5.png"),
		"desc": "A broken carapace plate. Sharp along one edge.",
	},
}

# Worn stats that do something in the Ash Basin, in the order the kit panel
# lists them (see survival.gd for the numbers). Stats not listed here are
# shown on the item only, with STAT_NOTE saying why they do nothing yet.
const LIVE_STATS := ["Warmth", "Filtration", "Protection", "Swarm ward"]
const STAT_NOTE := {"Climbing": "for routes beyond the basin"}

# Gear slots and what fits each. "belt" items can sit in either belt slot.
const GEAR_SLOTS := ["head", "mask", "torso", "hands", "outer", "legs", "feet", "satchel", "lantern", "tool", "belt_a", "belt_b"]
const SLOT_LABEL := {
	"head": "Head", "mask": "Filter", "torso": "Body", "hands": "Hands", "outer": "Outer",
	"lantern": "Lantern", "legs": "Legs", "feet": "Feet", "satchel": "Bag",
	"tool": "Tool", "belt_a": "Belt", "belt_b": "Belt",
}
# Glyph drawn faintly in an empty gear slot so its purpose reads without text.
const SLOT_GLYPH := {
	"head": "hood", "mask": "mask", "torso": "wrap", "hands": "glove", "outer": "cloak",
	"lantern": "lantern", "legs": "legs", "feet": "boot", "satchel": "satchel",
	"tool": "knife", "belt_a": "flask", "belt_b": "flask",
}


static func def(id: String) -> Dictionary:
	return DEFS.get(id, {})


# Every gear slot a worn item takes up: its own slot first, then what it covers.
# Belt items are left out; they sit in whichever belt slot is free.
static func occupies(id: String) -> Array:
	var want: String = def(id).get("slot", "")
	if want == "" or want == "belt":
		return []
	return [want] + def(id).get("covers", [])


# An item fits any slot it occupies, so a tunic can be dropped on the legs too;
# it is always stored under its own slot.
static func fits(id: String, gear_slot: String) -> bool:
	var want: String = def(id).get("slot", "")
	if want == "":
		return false
	if gear_slot.begins_with("belt"):
		return want == "belt"
	return gear_slot in occupies(id)
