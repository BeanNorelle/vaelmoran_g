extends RefCounted
class_name VaelmoraRecipes

# Crafting at the dwelling. Costs are provisional. Each carrier tier is a separate
# recipe rather than an upgrade, so a lost bag can be rebuilt from scratch.
# Rock flea chitin has no source in the Ash Basin yet: those recipes show what
# the next region unlocks.

const LIST := [
	{"id": "small_guano_bag", "needs": {"fungal_thread": 8, "chitin_shard": 1},
		"why": "Carry 5 kg of guano instead of 2."},
	{"id": "fibre_sack", "needs": {"fungal_thread": 20, "chitin_shard": 2},
		"why": "Carry 10 kg of guano."},
	{"id": "reinforced_bag", "needs": {"fungal_thread": 24, "chitin_shard": 6},
		"why": "Carry 17 kg of guano."},
	{"id": "expedition_pack", "needs": {"fungal_thread": 30, "chitin_shard": 8, "rock_flea_chitin": 4},
		"why": "Carry 27 kg for the deep nesting chambers."},
	{"id": "spore_filter", "needs": {"fungal_thread": 6, "chitin_shard": 1},
		"why": "Breathe through spore drifts: keeps out half the spores. Clogs as it works."},
	{"id": "swarm_veil", "needs": {"fungal_thread": 12, "chitin_shard": 3},
		"why": "Swarm stings do 40% less damage. Replaces the hood."},
	{"id": "hooded_cloak", "needs": {"fungal_thread": 16, "chitin_shard": 1},
		"why": "Warmth over any clothing. Its hood takes the head slot."},
	{"id": "climbing_gloves", "needs": {"fungal_thread": 10, "rock_flea_chitin": 3},
		"why": "Climb to routes that are out of reach today."},
]


static func can_craft(inv: VaelmoraInventory, recipe: Dictionary) -> bool:
	for id in recipe.needs:
		if inv.total_of(id) < recipe.needs[id]:
			return false
	return inv.first_empty_pack() >= 0


static func craft(inv: VaelmoraInventory, recipe: Dictionary) -> bool:
	if not can_craft(inv, recipe):
		return false
	for id in recipe.needs:
		inv.remove(id, recipe.needs[id])
	inv.add(recipe.id, 1)
	return true
