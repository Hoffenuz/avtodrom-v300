class_name StartGuide
extends Control
## "How to move off", for beginners: one step at a time (belt, key, indicator,
## gear, handbrake, gas), with a frame pulsing round the control to press.
## A step is done when the car is in that state, however the player got there.
## Shown for the first few drives (Settings "start_guide" counts down).

signal finished

const MOVING := 1.2 # m/s with the handbrake down: off they go
const DONE_S := 2.5

var hud: Hud
var car: Car
var director: ExamDirector
var active := false
var _step := ""
var _done_t := 0.0
var _t := 0.0
var _card: PanelContainer
var _text: Label
var _count: Label
var _skip: Button
var _frame: Panel


func _init(p_hud: Hud) -> void:
	hud = p_hud
	car = hud.car
	director = hud.director
	name = "StartGuide"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## Whether this drive starts with it: from a standing car, with help allowed.
static func wanted(p_car: Car) -> bool:
	return int(Settings.get_value("start_guide")) > 0 and not Session.demo and Session.exam_assist() \
			and not p_car.ignition


func _ready() -> void:
	# The frame is a panel whose opacity changes: nothing is drawn anew.
	_frame = Panel.new()
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(UITheme.CAUTION, 0.12)
	sb.border_color = UITheme.CAUTION
	sb.set_border_width_all(5)
	sb.set_corner_radius_all(24)
	_frame.add_theme_stylebox_override("panel", sb)
	_frame.visible = false
	add_child(_frame)
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", UITheme.box(Color(0.05, 0.06, 0.08, 0.9), 18, 2, UITheme.CAUTION, 18))
	add_child(_card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	_card.add_child(h)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	h.add_child(v)
	_count = UITheme.label("", 16, UITheme.TEXT_DIM)
	v.add_child(_count)
	_text = UITheme.label("", 25, UITheme.TEXT, true)
	v.add_child(_text)
	_skip = UITheme.button(Loc.t("guide.skip"), 16, 46)
	_skip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_skip.pressed.connect(func() -> void: _finish(false))
	h.add_child(_skip)
	_card.visible = false
	active = true


func _steps() -> Array:
	var out := ["belt", "engine"]
	if director:
		out.append("signal")
	out.append_array(["gear", "handbrake", "go"])
	return out


## The first thing still to do; "" = moving.
func _current() -> String:
	if car.handbrake < 0.5 and absf(car.get_forward_speed()) > MOVING:
		return ""
	if not car.seatbelt:
		return "belt"
	if not car.is_engine_running():
		return "engine"
	if director and director.state == ExamDirector.State.PREPARE:
		return "wait" if car.signalling_left() else "signal"
	var in_gear := car.get_selector() == AvtoGear.DRIVE if car.is_automatic() else car.get_gear() > 0
	if not in_gear:
		return "gear"
	return "handbrake" if car.handbrake > 0.5 else "go"


func _label(step: String) -> String:
	var manual_clutch := not car.is_automatic() and not car.auto_clutch
	match step:
		"gear":
			return Loc.t("guide.gear_auto" if car.is_automatic() else ("guide.gear_clutch" if manual_clutch else "guide.gear"))
		"go":
			return Loc.t("guide.go_clutch" if manual_clutch else "guide.go")
	return Loc.t("guide." + step)


## The on-screen control of a step, and its key where there are none.
func _target(step: String) -> Control:
	match step:
		"belt": return hud.b_belt
		"engine": return hud.b_key
		"signal": return hud.b_ind_left
		"gear": return hud.gears
		"handbrake": return hud.b_handbrake
		"go": return hud.gas
	return null


func _key(step: String) -> String:
	match step:
		"belt": return "B"
		"engine": return "I"
		"signal": return "Q"
		"gear": return "G" if car.is_automatic() else "1"
		"handbrake": return Loc.t("key.space")
		"go": return "W"
	return ""


func _process(delta: float) -> void:
	if not active:
		return
	if _done_t > 0.0:
		_done_t -= delta
		_card.modulate.a = clampf(_done_t / 0.5, 0.0, 1.0)
		if _done_t <= 0.0:
			_finish(true)
		return
	if director and director.state in [ExamDirector.State.FINISHED, ExamDirector.State.FAILED]:
		_finish(false)
		return
	_t += delta
	var step := _current()
	if step == "":
		_done_t = DONE_S
		_frame.visible = false
		_skip.visible = false
		_count.visible = false
		_text.text = Loc.t("guide.done")
		_text.add_theme_color_override("font_color", UITheme.GO)
		_place()
		return
	if step != _step:
		_step = step
		var all := _steps()
		var n := all.find("signal" if step == "wait" else step) + 1
		_count.text = "%s  ·  %d / %d" % [Loc.t("guide.title"), n, all.size()]
		var key := _key(step)
		_text.text = _label(step) + ("" if hud.touch_mode or key == "" else "  [%s]" % key)
		_card.visible = true
		_place()
	var c := _target(step)
	_frame.visible = c != null and c.is_visible_in_tree()
	if _frame.visible:
		var r := c.get_global_rect().grow(7.0)
		_frame.position = r.position
		_frame.size = r.size
		_frame.modulate.a = 0.55 + 0.45 * sin(_t * 6.0)


## Where the exam's preparation panel stands (it makes way for the guide).
func _place() -> void:
	_card.reset_size()
	_card.position = Vector2((get_viewport_rect().size.x - _card.size.x) * 0.5, hud.status.position.y + 62.0)


func relayout() -> void:
	if active and _card:
		_place()


func _finish(done: bool) -> void:
	if not active:
		return
	active = false
	visible = false
	DebugShots.mark("guide finished")
	# Skipped: that player knows how. Carried out: shown a couple of times more.
	Settings.set_value("start_guide", maxi(int(Settings.get_value("start_guide")) - 1, 0) if done else 0)
	finished.emit()
	queue_free()
