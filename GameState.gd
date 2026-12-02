extends Node

const SAVE_PATH := "user://save_data.cfg"
const MAX_LEVEL := 4

var current_level: int = 1
var level_positions: Dictionary = {}

func _ready():
	load_progress()

func load_progress():
	var cfg = ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		current_level = clamp(int(cfg.get_value("progress", "current_level", 1)), 1, MAX_LEVEL)

func save_progress(next_level: int):
	current_level = clamp(next_level, 1, MAX_LEVEL)
	var cfg = ConfigFile.new()
	cfg.set_value("progress", "current_level", current_level)
	cfg.save(SAVE_PATH)

func get_current_level_scene() -> String:
	return "res://level_%d.tscn" % current_level

func save_object_x(level_name: String, obj_name: String, pos_x: float):
	if not level_positions.has(level_name):
		level_positions[level_name] = {}
	level_positions[level_name][obj_name] = pos_x

func get_saved_objects(level_name: String) -> Dictionary:
	return level_positions.get(level_name, {})

func clear_level_objects(level_name: String):
	level_positions.erase(level_name)
