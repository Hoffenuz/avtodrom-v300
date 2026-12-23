class_name Pedal
extends Control
## Analog on-screen pedal: touching it presses it by `base`, sliding the
## finger up presses it further and sliding down lets it back, so any opening
## can be held (half throttle, the clutch's biting point).
## Where on the pedal the finger lands does not matter.

signal changed(value: float)

## Finger travel, as a fraction of the pedal's height, from released to floor.
const TRAVEL := 0.5

@export var caption := ""
@export var accent := UITheme.GO
## Opening as soon as the pedal is touched (1 = straight to the floor).
@export var base := 0.15
## value = travel ^ curve (curve > 1 gives finer control at small openings).
@export var curve := 1.0
var value := 0.0
## The pedal as the car has it (keyboard, pad, the autopilot): drawn when
## no finger is on it, so the on-screen pedal always shows the opening.
var mirror := 0.0
var _touch := -1
const STEP := 0.02
var _drawn := 0.0 # the opening in the picture
## Finger y at which the pedal is released; follows the finger past either end
## of the travel, so reversing direction always acts at once.
var _zero_y := 0.0


func _init(p_caption := "", p_accent := UITheme.GO, p_curve := 1.0, p_base := 0.15) -> void:
	caption = p_caption
	accent = p_accent
	curve = p_curve
	base = p_base
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _touch < 0:
			_touch = event.index
			_zero_y = event.position.y + pow(base, 1.0 / curve) * _travel_px()
			_set_from(event.position)
		elif not event.pressed and event.index == _touch:
			_touch = -1
			_set_value(0.0)
		accept_event()
	elif event is InputEventScreenDrag and event.index == _touch:
		_set_from(event.position)
		accept_event()
	elif event is InputEventMouseButton:
		accept_event()


func _travel_px() -> float:
	return maxf(size.y * TRAVEL, 40.0)


func _set_from(p: Vector2) -> void:
	var span := _travel_px()
	var u := (_zero_y - p.y) / span
	if u > 1.0:
		_zero_y -= (u - 1.0) * span
	elif u < 0.0:
		_zero_y -= u * span
	_set_value(pow(clampf(u, 0.0, 1.0), curve))


func _set_value(v: float) -> void:
	if is_equal_approx(v, value):
		return
	value = v
	changed.emit(value)
	_show(value)


## Drawn again every STEP of travel, not at every frame of a slow press: the
## rounded boxes make new GPU buffers each time.
func _show(v: float) -> void:
	if absf(v - _drawn) >= STEP or (v != _drawn and (v <= 0.0 or v >= 1.0)):
		queue_redraw()


## The app lost focus mid-touch: no finger-up will arrive.
func release_touch() -> void:
	_touch = -1
	mirror = 0.0 # paused, the car's own opening does not follow
	_set_value(0.0)
	queue_redraw()


func is_held() -> bool:
	return _touch >= 0


func show_level(v: float) -> void:
	v = clampf(v, 0.0, 1.0)
	mirror = v
	if _touch < 0:
		_show(v)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var shown := value if _touch >= 0 else mirror
	# What the picture shows, not what was asked for: let go, the pedal is drawn
	# before the car's own opening has followed, and the last step was skipped.
	_drawn = shown
	# Perspective: the pressed pedal leans away (shorter, darker).
	var squash := shown * 0.08
	var body := Rect2(r.position + Vector2(size.x * squash, size.y * squash * 0.5),
			r.size - Vector2(size.x * squash * 2.0, size.y * squash))
	var held := _touch >= 0 or shown > 0.01
	draw_style_box(UITheme.box(Color(0.14, 0.15, 0.17, 0.92).darkened(shown * 0.3), 22, 2,
			accent.lerp(Color.WHITE, 0.1) if held else Color(1, 1, 1, 0.18), 0), body)
	# Rubber ridges.
	var ridge_col := Color(1, 1, 1, 0.08 + shown * 0.05)
	var n := 7
	for i in n:
		var y := body.position.y + body.size.y * (0.2 + 0.1 * i)
		# A plain rectangle is batched; an antialiased line is a mesh of its own.
		draw_rect(Rect2(body.position.x + body.size.x * 0.18, y - 2.0, body.size.x * 0.64, 4.0), ridge_col)
	# Pressure level, with the percentage so a steady part-throttle is easy to hold.
	if shown > 0.0:
		var fill_h := (body.size.y - 12) * shown
		var fill := Rect2(body.position.x + 6, body.end.y - 6 - fill_h, body.size.x - 12, fill_h)
		draw_style_box(UITheme.box(Color(accent, 0.35), 16, 0, UITheme.LINE, 0), fill)
	var f := UITheme.bold()
	var fs := 18
	var w := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(f, Vector2(size.x * 0.5 - w * 0.5, body.position.y + 30), caption, HORIZONTAL_ALIGNMENT_LEFT, -1,
			fs, UITheme.TEXT if held else UITheme.TEXT_DIM)
	if held:
		var pct := "%d%%" % roundi(shown * 100.0)
		var pw := f.get_string_size(pct, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		draw_string(f, Vector2(size.x * 0.5 - pw * 0.5, body.end.y - 16), pct, HORIZONTAL_ALIGNMENT_LEFT, -1,
				20, UITheme.TEXT)
