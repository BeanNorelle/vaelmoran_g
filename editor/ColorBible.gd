extends RefCounted
class_name VaelmoraColorBible

# Every value below is read back out of the running level rather than invented:
# the basin environment and Visibility shader colours, the atmosphere presets,
# and the biolume light tints in basin_sculpt.tscn and dwelling_biolume.tscn.
# Construction Mode tints only its own overlays with these, never a prop's
# material, so editing cannot drift the established look of the world.
const ABYSS := Color("101419")
const BASALT := Color("202830")
const AMBIENT := Color("2C3437")
const SHALE := Color("7D8085")
const CAVERN_LIGHT := Color("899496")
const LANTERN_ENTRY := Color("5689AE")
const LANTERN_WARM := Color("81AAAB")
const BIO_TEAL := Color("2ED9F2")
const BIO_MINT := Color("8AFFC4")
const BIO_PURPLE := Color("AB70FF")
const BIO_DEEPBLUE := Color("4585FA")
const CRYSTAL_EMBER := Color("AB0F62")

const SURFACE := ABYSS
const SURFACE_RAISED := BASALT
const BORDER := Color(AMBIENT, 0.9)
const TEXT_PRIMARY := Color("C9D2D4")
const TEXT_MUTED := Color(SHALE, 0.85)
const ACCENT := BIO_TEAL
const ACCENT_SECONDARY := BIO_MINT
const VALID := BIO_MINT
const INVALID := CRYSTAL_EMBER
const WARNING := BIO_PURPLE
const SELECTION := Color("EAF6F7")
const GHOST := Color(BIO_TEAL, 0.32)
const GRID := Color(AMBIENT, 0.55)
const GRID_MAJOR := Color(SHALE, 0.7)
const KEPT_OUT := Color(BIO_PURPLE, 0.28)
const NAV_BLOCKED := Color(CRYSTAL_EMBER, 0.35)

const BIO_VOLUME_HUE := {
	"mint": BIO_MINT,
	"teal": BIO_TEAL,
	"purple": BIO_PURPLE,
	"deepblue": BIO_DEEPBLUE,
}


static func hue_for(asset_path: String) -> Color:
	var lower := asset_path.to_lower()
	for key in BIO_VOLUME_HUE:
		if lower.contains(key):
			return BIO_VOLUME_HUE[key]
	return ACCENT


static func theme_tokens() -> Dictionary:
	return {
		"surface": SURFACE, "surface_raised": SURFACE_RAISED, "border": BORDER,
		"text": TEXT_PRIMARY, "muted": TEXT_MUTED, "accent": ACCENT,
	}
