class_name ModalDialog
extends Control
## A page over the menu: a dark shade, one panel, and at most two answers.
##
## The answers are deliberately unequal. What the page asks for is one bright,
## full-width button; declining is a quiet line of text under it. The dialogs
## built by hand before this (the safe-mode notice, the app page, the paint
## chooser) each drew their own shade, their own panel and their own pair of
## equal buttons, so "yes" looked like "no"; everything new comes from here.

signal closed(accepted: bool)

const MAX_WIDTH := 620.0

var _shade: ColorRect
var _panel: PanelContainer
## Where a caller puts its own content (the stars of the rating page),
## between the text and the buttons.
var body: VBoxContainer
var _answered := false
var _dismissable := true


## [param cfg]: title, text, accent (the title's and border's colour), icon,
## primary (the bright answer), secondary (the quiet one), dismissable.
static func open(parent: Control, cfg: Dictionary) -> ModalDialog:
	var d := ModalDialog.new()
	d._dismissable = bool(cfg.get("dismissable", true))
	d.set_anchors_preset(Control.PRESET_FULL_RECT)
	d.mouse_filter = Control.MOUSE_FILTER_STOP # nothing behind the page reacts
	parent.add_child(d)
	d._build(cfg)
	return d


func _build(cfg: Dictionary) -> void:
	var accent: Color = cfg.get("accent", UITheme.GO)
	_shade = ColorRect.new()
	_shade.color = Color(0, 0, 0, 0.6)
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_shade)
	_shade.gui_input.connect(func(e: InputEvent) -> void:
		if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed:
			dismiss())
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UITheme.box(Color(0.05, 0.08, 0.07, 0.97), 20, 2, accent, 24))
	center.add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	_panel.add_child(v)
	# The viewport, not this node: the page is built before it is laid out.
	var width := minf(MAX_WIDTH, get_viewport().get_visible_rect().size.x * 0.86)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	if cfg.has("icon"):
		var ic := Control.new()
		ic.custom_minimum_size = Vector2(44, 44)
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var icon := str(cfg["icon"])
		ic.draw.connect(func() -> void: Icons.draw(ic, icon, ic.size * 0.5, 17.0, accent))
		head.add_child(ic)
	var title := UITheme.label(str(cfg.get("title", "")), 26, accent, true)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.custom_minimum_size = Vector2(width - 60.0, 0)
	head.add_child(title)

	if str(cfg.get("text", "")) != "":
		var text := UITheme.label(str(cfg["text"]), 18, UITheme.TEXT_DIM)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.custom_minimum_size = Vector2(width, 0)
		v.add_child(text)

	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	v.add_child(body)

	# The bright answer, as wide as the page; then the quiet one.
	var yes := UITheme.primary_button(str(cfg.get("primary", "OK")), 23, 68)
	yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	yes.pressed.connect(accept)
	v.add_child(yes)
	if cfg.has("secondary"):
		var no := UITheme.button(str(cfg["secondary"]), 17, 44)
		no.flat = true
		no.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
		no.add_theme_color_override("font_hover_color", UITheme.TEXT_DIM)
		no.add_theme_color_override("font_pressed_color", UITheme.TEXT_DIM)
		for state in ["normal", "hover", "pressed"]:
			no.add_theme_stylebox_override(state, UITheme.box(Color(1, 1, 1, 0.05 if state == "hover" else 0.0),
					14, 0, UITheme.LINE, 16))
		no.pressed.connect(dismiss)
		v.add_child(no)

	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.16)


## The bright answer was taken.
func accept() -> void:
	_finish(true)


## Declined, with the quiet answer, a tap outside or Android's "back".
func dismiss() -> void:
	if not _dismissable:
		return
	_finish(false)


func _finish(accepted: bool) -> void:
	if _answered:
		return
	_answered = true
	closed.emit(accepted)
	queue_free()
