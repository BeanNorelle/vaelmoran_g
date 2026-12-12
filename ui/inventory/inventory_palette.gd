extends RefCounted
class_name VaelmoraInventoryPalette

# Inventory colour bible. Restraint is the point: teal marks only what is
# selected, amber only what is running out, crimson only what is harmful.
const ABYSSAL_BLACK := Color("101419")   # main background
const DEEP_BASALT := Color("202830")     # inventory panels
const CAVERN_SLATE := Color("414C50")    # borders and separators
const MYCELIUM_WHITE := Color("D2D8CF")  # primary text
const BIO_TEAL := Color("80C6C9")        # selected items
const AMBER := Color("C49A58")           # warnings and critical supplies
const MUTED_CRIMSON := Color("A65D62")   # damage and contamination

const TEXT_MUTED := Color(MYCELIUM_WHITE, 0.52)
const TEXT_FAINT := Color(MYCELIUM_WHITE, 0.28)
const PANEL_FILL := Color(DEEP_BASALT, 0.78)
const SLOT_FILL := Color(ABYSSAL_BLACK, 0.62)
