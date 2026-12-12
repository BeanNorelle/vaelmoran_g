extends Node

# Debug-gated entry point registered in project.godot. It stays silent in an
# exported build, so Construction Mode cannot be reached from a player's keyboard,
# and it owns F2/F5 because the mode node does not exist until the first press.
const ModeScript := preload("res://editor/ConstructionMode.gd")

var mode: VaelmoraConstructionMode


func _ready() -> void:
	set_process_unhandled_key_input(OS.is_debug_build())


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_F2:
			get_viewport().set_input_as_handled()
			open().toggle()
		KEY_F5:
			get_viewport().set_input_as_handled()
			_playtest()


func open() -> VaelmoraConstructionMode:
	if mode == null or not is_instance_valid(mode):
		mode = ModeScript.new()
		mode.name = "Construction Mode"
		add_child(mode)
	return mode


func _playtest() -> void:
	if mode == null or not is_instance_valid(mode):
		return
	match mode.state:
		VaelmoraConstructionMode.State.CONSTRUCTION:
			mode.start_playtest()
		VaelmoraConstructionMode.State.PLAYTEST:
			mode.stop_playtest()
		_:
			pass
