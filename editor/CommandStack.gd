extends RefCounted
class_name VaelmoraCommandStack

# Runtime undo/redo. EditorUndoRedoManager is unavailable outside the editor, so
# commands are pairs of callables. Consecutive edits that share a merge key
# collapse into one step, which keeps a transform drag to a single undo.
signal changed

const MERGE_WINDOW := 0.6

var commands: Array[Dictionary] = []
var cursor := 0
var limit := 300


func run(label: String, do_action: Callable, undo_action: Callable, merge_key := "") -> void:
	if do_action.is_valid():
		do_action.call()
	while merge_key.is_empty() and commands.size() >= limit:
		commands.remove_at(0)
		cursor = maxi(0, cursor - 1)
	var entry := {"label": label, "do": do_action, "undo": undo_action, "merge": merge_key, "time": Time.get_ticks_msec() / 1000.0}
	if not merge_key.is_empty() and cursor > 0 and commands[cursor - 1]["merge"] == merge_key \
			and commands[cursor - 1]["time"] + MERGE_WINDOW >= entry["time"]:
		commands[cursor - 1] = entry
	else:
		commands.resize(cursor)
		commands.append(entry)
		cursor = commands.size()
	changed.emit()


func undo() -> String:
	if not can_undo():
		return ""
	cursor -= 1
	var entry := commands[cursor]
	if entry["undo"].is_valid():
		entry["undo"].call()
	changed.emit()
	return "Undo  %s" % entry["label"]


func redo() -> String:
	if not can_redo():
		return ""
	var entry := commands[cursor]
	if entry["do"].is_valid():
		entry["do"].call()
	cursor += 1
	changed.emit()
	return "Redo  %s" % entry["label"]


func can_undo() -> bool:
	return cursor > 0


func can_redo() -> bool:
	return cursor < commands.size()


# Closes the door on merging so the next edit becomes its own undo step; used before
# a save, where an interrupted drag should not fold into what comes after it.
func break_merge() -> void:
	if cursor > 0:
		commands[cursor - 1]["merge"] = ""


func history() -> PackedStringArray:
	var labels := PackedStringArray()
	for index in range(maxi(0, cursor - 12), mini(commands.size(), cursor + 12)):
		labels.append("%s%s" % ["> " if index == cursor - 1 else "  ", commands[index]["label"]])
	return labels


func clear() -> void:
	commands.clear()
	cursor = 0
	changed.emit()
