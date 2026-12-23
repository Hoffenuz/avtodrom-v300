extends Node
## What the player chose in the menu, and the saved history of exam attempts.

signal history_changed

enum Mode { EXAM, PRACTICE, FREE }

const HISTORY_PATH := "user://history.json"
const DRIVE_SCENE := "res://scenes/drive.tscn"
const MAX_HISTORY := 50

var mode: Mode = Mode.EXAM
## Exercise id for PRACTICE mode (see data/course.json "exercises").
var practice_exercise: String = ""
## Demonstration: the autopilot performs the exercise (or the whole exam).
var demo := false
## Car preset forced from the command line (automated checks); "" = settings.
var car_override := ""
var last_result: Dictionary = {}
var history: Array = []


func _ready() -> void:
	_load_history()
	# Automated checks can open the drive scene directly:
	#   -- --mode=practice --exercise=<id> --demo --car=cobalt_at
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			mode = {"exam": Mode.EXAM, "practice": Mode.PRACTICE, "free": Mode.FREE}.get(arg.substr(7), Mode.EXAM)
		elif arg.begins_with("--exercise="):
			practice_exercise = arg.substr(11)
		elif arg == "--demo":
			demo = true
		elif arg.begins_with("--car="):
			car_override = arg.substr(6)


func start(p_mode: Mode, exercise: String = "", p_demo := false) -> void:
	if _changing:
		return
	mode = p_mode
	practice_exercise = exercise
	demo = p_demo
	_drive_began = Time.get_ticks_msec()
	_change_to(DRIVE_SCENE, "load.drive")


func back_to_menu() -> void:
	_note_drive_end()
	_change_to("res://scenes/main.tscn", "load.menu")


## Starts the same drive again (after the loading page is up).
func restart_drive() -> void:
	_note_drive_end()
	_drive_began = Time.get_ticks_msec()
	_change_to(DRIVE_SCENE, "load.drive")


## How long the player has been in the drive scene, so that the app knows
## whether it has been used enough to ask them anything (Prompts); -1 = in
## the menu.
var _drive_began := -1


func _note_drive_end() -> void:
	if _drive_began < 0:
		return
	var seconds := (Time.get_ticks_msec() - _drive_began) / 1000.0
	_drive_began = -1
	Prompts.note_drive(seconds)


## The drive scene, read from disk in the background while the menu is up
## (0.7 s of the loading page on a phone) and kept through the drive (a
## restart reads nothing). Dropped on the way back to the menu, so the drive's
## meshes and textures are freed with it; the menu asks for it again.
var _drive_scene: PackedScene
var _drive_requested := false


## Whether resources may be read on another thread: not in a browser
## (no threads: the "background" load would be the menu's frame) nor with the
## headless checks' dummy renderer (its storage is not thread-safe: random
## "wrong RID" errors; OpenGL's and Vulkan's are).
static func background_loading() -> bool:
	return not OS.has_feature("web") and DisplayServer.get_name() != "headless"


## From the menu once it shows.
func preload_drive() -> void:
	if _drive_scene or _drive_requested or not background_loading():
		return
	_drive_requested = ResourceLoader.load_threaded_request(DRIVE_SCENE) == OK


func _drive_packed() -> PackedScene:
	if _drive_scene == null and _drive_requested:
		_drive_scene = ResourceLoader.load_threaded_get(DRIVE_SCENE) as PackedScene # waits for the rest
	_drive_requested = false
	if _drive_scene == null:
		_drive_scene = load(DRIVE_SCENE) as PackedScene
	return _drive_scene


## Android reports one press of "back" twice, in the same frame (seen on
## Android 16, Godot 4.7.2): the pause menu opened and closed at once, and from
## a menu page the second one closed the app. True for the first of them only.
const BACK_ONCE_MS := 250
var _last_back := -10000


func is_new_back() -> bool:
	var now := Time.get_ticks_msec()
	var fresh := now - _last_back >= BACK_ONCE_MS
	if fresh:
		_last_back = now
	return fresh


## A scene change is under way: a second tap meanwhile built another scene on
## top of it ("current_scene is null", two loads at once).
var _changing := false


func _change_to(scene: String, status_key: String) -> void:
	if _changing:
		return
	_changing = true
	get_tree().paused = false
	await Loading.cover(status_key)
	# Again: the app may have gone to the background (which pauses the drive)
	# while the page came up; the next scene would start frozen.
	get_tree().paused = false
	if scene == DRIVE_SCENE:
		get_tree().change_scene_to_packed(_drive_packed())
	else:
		_drive_scene = null
		get_tree().change_scene_to_file(scene)
	await get_tree().process_frame # the new scene is in place
	_changing = false


## Instructions on the exercise card and the yellow lines: practice and the
## demonstrations only — the exam is taken without prompts, like the real one.
func hints_enabled() -> bool:
	if demo:
		return true
	return mode == Mode.PRACTICE and bool(Settings.get_value("show_hints"))


## The blue route line: always in practice and the demonstrations, optional
## in the exam, never in free driving.
func route_visible() -> bool:
	if mode == Mode.PRACTICE or demo:
		return true
	return mode == Mode.EXAM and bool(Settings.get_value("show_route"))


## The exam's helper ("Yordamchi navigator", setting show_route): the route
## line, the exercise card, the notices and the start checklist. Off, the
## candidate finds the way and the steps alone. Practice and the
## demonstrations always help.
func exam_assist() -> bool:
	return mode != Mode.EXAM or demo or bool(Settings.get_value("show_route"))


## Whether the exam ends as failed at 100 points ("Yiqitish"). Off, it runs
## to the end and the result shows the points without a verdict.
func exam_can_fail() -> bool:
	return mode == Mode.EXAM and not demo and bool(Settings.get_value("exam_fail"))


## The car preset to drive: the menu's choice, the Onix with the gearbox
## chosen in the settings ("onix" manual, "onix_at" automatic).
func car_id() -> String:
	var cid := car_override if car_override != "" else str(Settings.get_value("car"))
	if cid == "onix" and str(Settings.get_value("onix_gearbox")) == "auto":
		return "onix_at"
	return cid


func record_result(result: Dictionary) -> void:
	last_result = result
	Prompts.note_result(result)
	if mode != Mode.EXAM or demo:
		return
	# The map's track stays out of the saved history (thousands of points).
	var kept := result.duplicate()
	kept.erase("track")
	kept.erase("track_rev")
	history.push_front(kept)
	if history.size() > MAX_HISTORY:
		history.resize(MAX_HISTORY)
	_save_history()
	history_changed.emit()


func best_exam_score() -> int:
	var best := -1
	for r in history:
		if r.get("passed", false):
			var p := int(r.get("penalty", 999))
			if best < 0 or p < best:
				best = p
	return best


func pass_count() -> int:
	var n := 0
	for r in history:
		if r.get("passed", false):
			n += 1
	return n


func _load_history() -> void:
	if not FileAccess.file_exists(HISTORY_PATH):
		return
	var text := FileAccess.get_file_as_string(HISTORY_PATH)
	var data: Variant = JSON.parse_string(text)
	if data is Array:
		history = (data as Array).filter(func(r: Variant) -> bool: return r is Dictionary)


func _save_history() -> void:
	var err := Settings.replace_file(HISTORY_PATH, JSON.stringify(history))
	if err != OK:
		push_warning("History could not be saved: %s" % error_string(err))
