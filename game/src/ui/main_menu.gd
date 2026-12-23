class_name MainMenu
extends Node
## Main menu: the chosen car standing on the course (a picture of it, the car
## drawn over it; a drag turns the car), with the menu over the left half of
## the screen.
##   Home      — three modes (exam, exercises, free drive), the car, and
##               results / penalties / settings;
##   Exam      — what the exam is in four lines, then start (or watch it);
##   Exercises — every exercise on its own, each with a demonstration;
##   Results, Penalties, Settings.

var _world: Node3D
var _ui: Control
var _content: Control
var _stats: Label
var _menu_car: Car
var _car_name: Label
var _car_type: Label
## Under the car switch: opens the colour (and the Onix's gearbox) choice.
var _car_options: Button
var _on_home := true
var _settings_panel: SettingsPanel
## Closes the dialog that is open (Android "back" closes it, not the app).
var _dialog_close := Callable()
const BRAND_MARK := preload("res://assets/ui/brand_mark.png")
const BRAND_FONT := preload("res://assets/fonts/Montserrat-ExtraBold.ttf")


func _ready() -> void:
	# The 3D backdrop takes a moment to build: the loading page goes up first.
	set_process(false)
	await Loading.cover("load.world")
	_build_world()
	_build_ui()
	set_process(true)
	if Loading.safe_mode_notice != "":
		_safe_mode_dialog.call_deferred(Loading.safe_mode_notice)
	# Before finish(), which may run its callback at once: the version check
	# starts in there and can answer straight away.
	Prompts.update_found.connect(_update_dialog)
	# Once the menu shows (its own shaders built): the drive scene is read
	# meanwhile, the tap on "exam" finds it ready.
	Loading.finish(func() -> void:
		_car_live = false # from here on the car is drawn when it changes
		_redraw_car()
		Session.preload_drive()
		_preload_neighbours()
		_check_prompts())
	Loc.language_changed.connect(_rebuild_ui)
	Session.history_changed.connect(_update_stats)
	Settings.changed.connect(_on_setting_changed)
	match DebugShots.menu_page:
		"exam": _show_exam()
		"practice": _show_practice()
		"rules": _show_rules()
		"settings": _show_settings()
		"history": _show_history()
		"car_options": _car_options_dialog()
	# Checks of an exported build (no scene path on its command line): leave
	# the menu as a tap would, "--start=exam|free|<exercise id>"; after
	# "--start-delay=S" seconds in the menu (a player's way in, the drive
	# scene read meanwhile).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cycle-cars="): # checks: each car in turn, the switch timed
			for i in Car.IDS.size() * 2:
				await get_tree().create_timer(arg.substr(13).to_float()).timeout
				_switch_car(1)
		if arg.begins_with("--start-delay="):
			await get_tree().create_timer(arg.substr(14).to_float()).timeout
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--start="):
			var what := arg.substr(8)
			if what == "exam":
				_start(Session.Mode.EXAM)
			elif what == "free":
				_start(Session.Mode.FREE)
			else:
				_start(Session.Mode.PRACTICE, what)


## The showroom view of the backdrop picture (tests/menu_backdrop.gd renders
## it from the course with the same numbers): vertical field of view, the
## camera's distance from the car and height over the point it looks at, and
## that point's height over the car's ground.
const BACKDROP_FOV := 42.0
const BACKDROP_DISTANCE := 8.6
const BACKDROP_RISE := 1.6
const BACKDROP_FOCUS := 0.75
## The picture: the course at the first intersection, the school's building
## behind it (shot "s0500L": the camera's bearing around the car, the car's
## heading there). Wider than any screen; each shows the part its shape needs.
const BACKDROP := preload("res://assets/ui/menu_backdrop.jpg")
const BACKDROP_BEARING := 125.0
const BACKDROP_YAW := -180.0
## The car's place right of the screen's centre, in half-widths (clear of the
## menu column).
const CAR_OFFSET := 0.42


## The camera looking at a car standing at [param ground], from [param
## bearing] degrees (0 = +x, 90 = +z) around it.
static func backdrop_view(ground: Vector3, bearing: float) -> Transform3D:
	var focus := ground + Vector3(0.0, BACKDROP_FOCUS, 0.0)
	var b := deg_to_rad(bearing)
	var pos := focus + Vector3(cos(b) * BACKDROP_DISTANCE, BACKDROP_RISE, sin(b) * BACKDROP_DISTANCE)
	return Transform3D(Basis.looking_at(focus - pos, Vector3.UP), pos)


## The car is drawn on its own, over the picture, into a transparent texture
## and only when something changed (the car, its colour, a drag): the menu
## costs a 2D frame otherwise (it was a whole 3D showroom every frame, with
## the sky, a floor and a turntable).
var _car_view: SubViewport
var _car_cam: Camera3D
var _backdrop: TextureRect
var _car_yaw := BACKDROP_YAW
## Frames still to draw the car in; while the loading page is up, every one.
var _car_frames := 0
var _car_live := true


func _build_world() -> void:
	_world = Node3D.new()
	add_child(_world)
	var q := mini(int(Settings.get_value("quality")), 1)
	EnvironmentSetup.create(_world, q)
	# The sky still lights the car and shows in its paint; the picture is
	# behind it.
	for we: WorldEnvironment in _world.find_children("*", "WorldEnvironment", true, false):
		if we.environment:
			we.environment.background_mode = Environment.BG_CLEAR_COLOR
	var car := Car.new()
	car.rest_pose = true
	car.ground_shadow_always = true
	car.preset = Session.car_id()
	_world.add_child(car)
	car.configure(Session.car_id())
	_menu_car = car
	car.freeze = true
	var layer := CanvasLayer.new()
	layer.layer = -1
	add_child(layer)
	_backdrop = TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = BACKDROP
	_backdrop.texture = atlas
	_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_backdrop)
	_car_view = SubViewport.new()
	_car_view.transparent_bg = true
	_car_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# Built behind the loading page, a shader a frame (ShaderWarmup turns it on).
	_car_view.disable_3d = ShaderWarmup.enabled()
	# Drawn now and then: the full resolution, edges smoothed.
	_car_view.msaa_3d = Viewport.MSAA_DISABLED if EnvironmentSetup.msaa_leaks() else Viewport.MSAA_4X
	add_child(_car_view)
	_car_cam = Camera3D.new()
	_car_cam.projection = Camera3D.PROJECTION_FRUSTUM
	_car_cam.near = 0.05
	_car_cam.far = 300.0
	_car_view.add_child(_car_cam)
	_car_cam.global_transform = backdrop_view(Vector3.ZERO, BACKDROP_BEARING)
	_car_cam.current = true
	var car_rect := TextureRect.new()
	car_rect.texture = _car_view.get_texture()
	car_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	car_rect.stretch_mode = TextureRect.STRETCH_SCALE
	car_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	car_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	# The texture holds colour times coverage (the car's soft shadow, its edges).
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	car_rect.material = mat
	layer.add_child(car_rect)
	get_viewport().size_changed.connect(_layout_showroom)
	_layout_showroom()
	_place_car()
	# Nothing moves in the menu but its pages: 30 fps is plenty and keeps the
	# phone cool (the drive scene sets its own limit from the settings).
	if not DebugShots.perf and not OS.has_feature("web"):
		Engine.max_fps = 30


## ShaderWarmup's camera for this scene (the root viewport has none).
func warmup_camera() -> Camera3D:
	return _car_cam


## The camera's view shifted sideways (a lens shift: the same picture, the car
## right of the centre) and the part of the picture behind that view.
func _layout_showroom() -> void:
	var px := Vector2(get_tree().root.size)
	if px.x < 2.0 or px.y < 2.0:
		return
	_car_view.size = Vector2i(px)
	var t := tan(deg_to_rad(BACKDROP_FOV * 0.5))
	var half := t * px.x / px.y # half the screen's width, as a slope
	var tx := t * float(BACKDROP.get_width()) / float(BACKDROP.get_height())
	var k := CAR_OFFSET
	if half * (1.0 + k) > tx: # a screen wider than the picture allows: the car nearer the centre
		k = maxf(tx / half - 1.0, 0.0)
	var c := -k * half
	_car_cam.size = 2.0 * _car_cam.near * t
	_car_cam.frustum_offset = Vector2(c * _car_cam.near, 0.0)
	var w := float(BACKDROP.get_width())
	var u0 := clampf((c - half + tx) / (2.0 * tx), 0.0, 1.0)
	var u1 := clampf((c + half + tx) / (2.0 * tx), 0.0, 1.0)
	(_backdrop.texture as AtlasTexture).region = Rect2(u0 * w, 0.0, (u1 - u0) * w, BACKDROP.get_height())
	_redraw_car()


## The car on the picture's road: a longer one (the van) stands farther back
## along the view, on the same ground, so it fits as the sedans do.
func _place_car() -> void:
	if _menu_car == null:
		return
	var length := _menu_car.body_front + _menu_car.body_rear
	var back := BACKDROP_DISTANCE * (clampf(length / 4.5, 1.0, 1.35) - 1.0)
	var b := deg_to_rad(BACKDROP_BEARING)
	var at := Vector3(-cos(b), 0.0, -sin(b)) * back
	_menu_car.teleport(Transform3D(Basis(Vector3.UP, deg_to_rad(_car_yaw)), at), false)
	_menu_car.freeze = true
	_redraw_car()


func _redraw_car() -> void:
	# A few frames: the car's shadow finds the sun on its own frame.
	_car_frames = 4


func _update_car_view() -> void:
	var draw := _car_live or _car_frames > 0
	_car_frames = maxi(_car_frames - 1, 0)
	var mode := SubViewport.UPDATE_ALWAYS if draw else SubViewport.UPDATE_DISABLED
	if _car_view.render_target_update_mode != mode:
		_car_view.render_target_update_mode = mode


func _input(event: InputEvent) -> void:
	# On the home page a drag over the car (the right part of the screen,
	# clear of the menu column) turns it. The full-screen UI layer stops
	# pointer events, so this listens before it.
	if not _on_home or _settings_panel != null or Loading.is_covering():
		return
	# (The project emulates touch from the mouse, so this covers both.)
	var drag := event as InputEventScreenDrag
	if drag and drag.position.x > _vw() * 0.45:
		_car_yaw += drag.relative.x * 0.35
		_place_car()


func _process(_delta: float) -> void:
	if not _car_models.is_empty():
		_collect_car_models()
	_update_car_view()


func _vw() -> float:
	return get_viewport().get_visible_rect().size.x


# ------------------------------------------------------------------ UI
func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.theme = UITheme.get_theme()
	layer.add_child(_ui)
	_rebuild_ui()


func _rebuild_ui() -> void:
	var in_settings := _settings_panel != null and is_instance_valid(_settings_panel)
	_settings_panel = null
	_dialog_close = Callable()
	for c in _ui.get_children():
		c.queue_free()
	# Dark on the menu side, clear over the car.
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.03, 0.05, 0.82))
	grad.set_color(1, Color(0.02, 0.03, 0.05, 0.0))
	grad.add_point(0.45, Color(0.02, 0.03, 0.05, 0.45))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 256
	gt.height = 4
	var shade := TextureRect.new()
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(shade)
	var safe := UITheme.safe_margins(_ui.get_viewport())
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 44 + int(safe["left"]))
	margin.add_theme_constant_override("margin_right", 44 + int(safe["right"]))
	margin.add_theme_constant_override("margin_top", 28 + int(safe["top"]))
	margin.add_theme_constant_override("margin_bottom", 28 + int(safe["bottom"]))
	_ui.add_child(margin)
	_content = margin
	_show_home()
	if in_settings:
		_show_settings() # the language was changed there: stay on the page


func _clear_content() -> void:
	for c in _content.get_children():
		c.queue_free()
	_animate_in(_content)


## Pages slide in and fade up, as in a mobile game, instead of popping.
func _animate_in(c: Control, from_x := 36.0) -> void:
	# Full-rect pages rest at x = 0 (also when a previous slide was cut short).
	var x0 := 0.0
	c.modulate.a = 0.0
	c.position.x = x0 + from_x
	var tw := c.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, 0.24)
	tw.tween_property(c, "position:x", x0, 0.3)


func _show_home() -> void:
	_clear_content()
	_on_home = true
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 24)
	_content.add_child(h)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(minf(520.0, _vw() * 0.42), 0)
	left.add_theme_constant_override("separation", 14)
	h.add_child(left)
	left.add_child(_logo())
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(gap)
	var stats := ""
	if not Session.history.is_empty():
		stats = Loc.t("menu.stats", [Session.history.size(), Session.pass_count()])
	var exam := MenuCard.new(Loc.t("menu.exam"), "flag", UITheme.GO, true, stats)
	exam.custom_minimum_size.y = 104
	exam.pressed.connect(_show_exam)
	left.add_child(exam)
	var practice := MenuCard.new(Loc.t("menu.practice"), "cone", Color(1.0, 0.6, 0.2))
	practice.pressed.connect(_show_practice)
	left.add_child(practice)
	var free := MenuCard.new(Loc.t("menu.free"), "wheel", UITheme.INFO)
	free.pressed.connect(func() -> void: _start(Session.Mode.FREE))
	left.add_child(free)
	left.add_child(_traffic_switch())
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 4)
	left.add_child(gap2)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	left.add_child(row)
	var items := [["menu.history", "list", _show_history], ["menu.rules", "warn", _show_rules],
			["menu.settings", "gear", _show_settings]]
	if OS.has_feature("web"):
		# A browser tab cannot close itself: back to the site instead, and
		# the app for this device (smoother than the browser).
		items.append(["menu.site", "home", WebLinks.open_site])
		if WebLinks.app_url() != "" or WebLinks.app_soon():
			items.append(["menu.app", "download", _app_dialog])
	elif not OS.has_feature("mobile"):
		items.append(["menu.quit", "exit", func() -> void: get_tree().quit()])
	for it in items:
		var b := MenuCard.RoundAction.new(Loc.t(it[0]), it[1])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(it[2])
		row.add_child(b)

	# Right: the car (3D, behind) and its switch at the bottom.
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(right)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(fill)
	var car_row := HBoxContainer.new()
	car_row.alignment = BoxContainer.ALIGNMENT_CENTER
	right.add_child(car_row)
	car_row.add_child(_car_carousel())
	var opt_row := HBoxContainer.new()
	opt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	right.add_child(opt_row)
	_car_options = _options_button()
	opt_row.add_child(_car_options)
	_show_car_name()
	var foot := UITheme.label("avtotestu.uz  ·  v%s" % str(ProjectSettings.get_setting("application/config/version", "1.0")),
			15, Color(1, 1, 1, 0.55))
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(foot)
	_stats = null


func _logo() -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	var mark := TextureRect.new()
	mark.texture = BRAND_MARK
	mark.custom_minimum_size = Vector2(78, 78)
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.add_child(mark)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -4)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var t := _brand_label("AvtoSmart", 40, Color.WHITE, 0)
	v.add_child(t)
	var sub := _brand_label(Loc.t("app.title").to_upper(), 22, Color(0.29, 0.87, 0.5), 5)
	v.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	v.add_child(gap)
	var tag := UITheme.label(Loc.t("app.tagline"), 17, Color(1, 1, 1, 0.8))
	tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	tag.add_theme_constant_override("outline_size", 4)
	v.add_child(tag)
	box.add_child(v)
	return box


## A line in the brand's typeface (Montserrat ExtraBold), `spacing` px
## between the letters.
func _brand_label(text: String, size: int, color: Color, spacing: int) -> Label:
	var l := Label.new()
	l.text = text
	var fv := FontVariation.new()
	fv.base_font = BRAND_FONT
	fv.spacing_glyph = spacing
	l.add_theme_font_override("font", fv)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	l.add_theme_constant_override("outline_size", 6)
	return l


## Home-page switch for the other participants (also in Settings → Avtodrom).
func _traffic_switch() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(Color(0.08, 0.1, 0.13, 0.82), 20, 1, UITheme.LINE, 14))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	p.add_child(h)
	var ic := Control.new()
	ic.custom_minimum_size = Vector2(40, 40)
	ic.draw.connect(func() -> void: Icons.draw(ic, "cars", ic.size * 0.5, 15.0, Color(1.0, 0.6, 0.2)))
	h.add_child(ic)
	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.alignment = BoxContainer.ALIGNMENT_CENTER
	lv.add_theme_constant_override("separation", -2)
	lv.add_child(UITheme.label(Loc.t("set.traffic"), 19, UITheme.TEXT, true))
	var state := UITheme.label("", 15, UITheme.TEXT_DIM)
	lv.add_child(state)
	h.add_child(lv)
	var c := CheckButton.new()
	c.focus_mode = Control.FOCUS_NONE
	c.button_pressed = bool(Settings.get_value("traffic"))
	var show_state := func() -> void:
		state.text = Loc.t("menu.traffic_on", [int(Settings.get_value("traffic_count"))]) 				if bool(Settings.get_value("traffic")) else Loc.t("menu.traffic_off")
	show_state.call()
	c.toggled.connect(func(on: bool) -> void:
		Settings.set_value("traffic", on)
		show_state.call())
	h.add_child(c)
	return p


## ‹ Nexia 2 · mexanika › — switches the car (and the model on screen).
func _car_carousel() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(Color(0.08, 0.1, 0.13, 0.86), 26, 1, UITheme.LINE, 10))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	p.add_child(h)
	var prev := _chevron("chev_left")
	h.add_child(prev)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(190, 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -2)
	_car_name = UITheme.label("", 26, UITheme.TEXT, true)
	_car_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_car_type = UITheme.label("", 16, UITheme.TEXT_DIM)
	_car_type.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_car_name)
	v.add_child(_car_type)
	h.add_child(v)
	var next := _chevron("chev_right")
	h.add_child(next)
	prev.pressed.connect(func() -> void: _switch_car(-1))
	next.pressed.connect(func() -> void: _switch_car(1))
	_show_car_name()
	return p


func _chevron(icon: String) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(56, 56)
	b.draw.connect(func() -> void:
		var hov := b.is_hovered()
		b.draw_circle(b.size * 0.5, 24.0, Color(1, 1, 1, 0.14 if hov else 0.07))
		Icons.draw(b, icon, b.size * 0.5, 11.0, UITheme.TEXT))
	b.mouse_entered.connect(b.queue_redraw)
	b.mouse_exited.connect(b.queue_redraw)
	return b


# ------------------------------------------------------- update / rating page
## How long after the menu is up a question may appear: long enough for the
## player to see where they are, and for the version check to answer.
const PROMPT_DELAY := 2.5
## One question a session, whichever it was.
var _prompted := false


## Asks the release about a newer version, and if there is none to recommend,
## asks for a star — when the player has driven enough for the question to be
## fair (Prompts decides that).
func _check_prompts() -> void:
	if _prompted or Loading.safe_mode_notice != "" or not Prompts.enabled():
		return
	Prompts.look_for_update() # answered later, through update_found
	await get_tree().create_timer(PROMPT_DELAY).timeout
	if _prompted or not _free_for_prompt() or not Prompts.review_due():
		return
	_prompted = true
	Prompts.review_asked()
	# In the log (Settings -> About copies it): why a player saw the question.
	print("PROMPT review (drives=%d, passed=%d, minutes=%d, asked %d time(s))" % [Prompts.drives,
			Prompts.exams_passed, int(Prompts.minutes), Prompts.review_asks])
	var dlg := ReviewPrompt.open(_ui)
	_hold_dialog(dlg)
	dlg.closed.connect(func(accepted: bool) -> void:
		_dialog_close = Callable()
		if accepted:
			# Off to Google Play: never asked again.
			Prompts.review_done()
			AppStore.open_rating())


## A newer version was announced: recommend it (the app goes on working
## either way).
func _update_dialog(info: Dictionary) -> void:
	if _prompted or not _free_for_prompt():
		return
	_prompted = true
	print("PROMPT update %s -> %s" % [AppStore.version(), info.get("version", "?")])
	var dlg := UpdatePrompt.open(_ui, info)
	_hold_dialog(dlg)
	dlg.closed.connect(func(accepted: bool) -> void:
		_dialog_close = Callable()
		if accepted:
			Prompts.update_taken()
			AppStore.open_update(info)
		else:
			Prompts.update_postponed(str(info.get("version", ""))))


## The menu is on its home page with nothing else open over it.
func _free_for_prompt() -> bool:
	return is_inside_tree() and _on_home and not _dialog_close.is_valid()


## Android's "back" closes the page, as it does the other dialogs.
func _hold_dialog(dlg: ModalDialog) -> void:
	_dialog_close = dlg.dismiss


## The last run froze: say what was changed (on phones, ask to reopen).
func _safe_mode_dialog(text: String) -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(Color(0.05, 0.08, 0.07, 0.96), 18, 2, UITheme.CAUTION, 22))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	v.add_child(UITheme.label(Loc.t("safe.title"), 26, UITheme.CAUTION, true))
	var d := UITheme.label(text, 18, UITheme.TEXT)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(560, 0)
	v.add_child(d)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var copy := UITheme.button(Loc.t("load.copy_log"), 19, 56)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(Loading.diagnostics())
		copy.text = Loc.t("load.copied"))
	row.add_child(copy)
	var ok := UITheme.button(Loc.t("safe.reopen") if OS.has_feature("mobile") and not Loading.opengl_mode() \
			else "OK", 19, 56)
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok.pressed.connect(func() -> void:
		if OS.has_feature("mobile") and not Loading.opengl_mode():
			get_tree().quit()
		p.queue_free())
	row.add_child(ok)
	_ui.add_child(p)
	p.reset_size()
	p.position = (_ui.size - p.size) * 0.5


## Web: why the app is better, with its download for this device.
func _app_dialog() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(shade)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(Color(0.05, 0.08, 0.07, 0.97), 18, 2, UITheme.GO, 24))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	var soon := WebLinks.app_soon()
	v.add_child(UITheme.label(Loc.t("app.soon_title" if soon else ("app.android_title" if OS.has_feature("web_android") else "app.windows_title")), 26, UITheme.GO, true))
	var d := UITheme.label(Loc.t("app.soon" if soon else "app.why"), 18, UITheme.TEXT)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(minf(560.0, _vw() * 0.8), 0)
	v.add_child(d)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var close := func() -> void:
		shade.queue_free()
		p.queue_free()
	var later := UITheme.button(Loc.t("app.ok" if soon else "app.later"), 19, 56)
	later.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	later.pressed.connect(close)
	row.add_child(later)
	if not soon:
		var get_it := UITheme.button(Loc.t("app.download"), 19, 56)
		get_it.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		get_it.pressed.connect(func() -> void:
			OS.shell_open(WebLinks.app_url())
			close.call())
		row.add_child(get_it)
	shade.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			close.call())
	_ui.add_child(p)
	p.reset_size()
	p.position = (_ui.size - p.size) * 0.5


## A small pill under the car switch, with the body colour as a dot.
func _options_button() -> Button:
	var b := UITheme.button("", 17, 46)
	b.custom_minimum_size.x = 250
	b.add_theme_stylebox_override("normal", UITheme.box(Color(0.08, 0.1, 0.13, 0.86), 23, 1, UITheme.LINE, 12))
	b.add_theme_stylebox_override("hover", UITheme.box(Color(0.12, 0.15, 0.19, 0.92), 23, 1, UITheme.LINE, 12))
	b.add_theme_stylebox_override("pressed", UITheme.box(Color(0.05, 0.07, 0.09, 0.92), 23, 1, UITheme.LINE, 12))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.draw.connect(func() -> void:
		var e := CarPaint.entry(CarPaint.key_for(Session.car_id()))
		if e.is_empty():
			return
		var c := Vector2(24.0, b.size.y * 0.5)
		b.draw_circle(c, 11.0, e[2])
		b.draw_arc(c, 11.0, 0.0, TAU, 28, Color(1, 1, 1, 0.55), 1.5, true))
	b.pressed.connect(_car_options_dialog)
	return b


## Colour swatches for the shown car, and for the Onix its gearbox.
func _car_options_dialog() -> void:
	var cid := str(Settings.get_value("car"))
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.5)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(shade)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(Color(0.05, 0.07, 0.09, 0.97), 20, 1, UITheme.LINE, 22))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	v.add_child(UITheme.label(Loc.t("car.paint_title") + " · " + Loc.t("car." + cid), 24, UITheme.TEXT, true))
	var swatches := HBoxContainer.new()
	swatches.add_theme_constant_override("separation", 6)
	v.add_child(swatches)
	for row in CarPaint.COLORS:
		var key: String = row[0]
		var sw := Button.new()
		sw.flat = true
		sw.focus_mode = Control.FOCUS_NONE
		var caption := Loc.t("paint." + key)
		var f := UITheme.regular()
		var fs := 15
		var w := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		sw.custom_minimum_size = Vector2(maxf(92.0, w + 8.0), 96)
		sw.draw.connect(func() -> void:
			var chosen := CarPaint.key_for(cid) == key
			var c := Vector2(sw.size.x * 0.5, 34.0)
			if chosen:
				sw.draw_circle(c, 31.0, UITheme.GO)
			sw.draw_circle(c, 26.0, Color(0, 0, 0, 0.5))
			sw.draw_circle(c, 24.0, row[2])
			# A highlight, as on a paint sample.
			sw.draw_circle(c + Vector2(-8, -9), 7.0, Color(1, 1, 1, 0.16 + 0.2 * float(row[3])))
			sw.draw_string(f, Vector2(sw.size.x * 0.5 - w * 0.5, 86.0), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
					UITheme.TEXT if chosen else UITheme.TEXT_DIM))
		sw.pressed.connect(func() -> void:
			Settings.set_value(CarPaint.setting_key(cid), key)
			for s in swatches.get_children():
				(s as Control).queue_redraw())
		swatches.add_child(sw)
	if cid == "onix":
		var gb := HBoxContainer.new()
		gb.add_theme_constant_override("separation", 10)
		v.add_child(gb)
		var gl := UITheme.label(Loc.t("car.gearbox"), 19, UITheme.TEXT)
		gl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gb.add_child(gl)
		var buttons: Array[Button] = []
		for opt in [["manual", "car.manual"], ["auto", "car.auto"]]:
			var ob := UITheme.button(Loc.t(opt[1]), 18, 48)
			ob.custom_minimum_size.x = 150
			ob.toggle_mode = true
			ob.button_pressed = str(Settings.get_value("onix_gearbox")) == opt[0]
			ob.add_theme_stylebox_override("pressed", UITheme.box(UITheme.GO.darkened(0.15), 14, 0, UITheme.LINE, 12))
			buttons.append(ob)
			gb.add_child(ob)
			ob.pressed.connect(func() -> void:
				for o in buttons:
					o.set_pressed_no_signal(o == ob)
				if str(Settings.get_value("onix_gearbox")) == opt[0]:
					return
				Settings.set_value("onix_gearbox", opt[0]))
	var close := func() -> void:
		_dialog_close = Callable()
		shade.queue_free()
		p.queue_free()
	_dialog_close = close
	var done := UITheme.primary_button(Loc.t("car.done"), 20, 52)
	done.pressed.connect(close)
	v.add_child(done)
	shade.gui_input.connect(func(e: InputEvent) -> void:
		if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed:
			close.call())
	_ui.add_child(p)
	p.reset_size()
	p.position = ((_ui.size - p.size) * 0.5).max(Vector2.ZERO)


## One exam option: its name and what it does, and a switch.
func _exam_option(key: String, title_key: String, desc_key: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UITheme.label(Loc.t(title_key), 20, UITheme.TEXT, true))
	var d := UITheme.label(Loc.t(desc_key), 15, UITheme.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(d)
	h.add_child(v)
	var sw := CheckButton.new()
	sw.button_pressed = bool(Settings.get_value(key))
	sw.focus_mode = Control.FOCUS_NONE
	sw.custom_minimum_size = Vector2(80, 48)
	sw.toggled.connect(func(on: bool) -> void: Settings.set_value(key, on))
	h.add_child(sw)
	return h


func _switch_car(step: int) -> void:
	var i := Car.IDS.find(str(Settings.get_value("car")))
	Settings.set_value("car", Car.IDS[posmod(i + step, Car.IDS.size())]) # -> _on_setting_changed


## The car on the turntable follows the settings, whichever page changed them.
func _on_setting_changed(key: String) -> void:
	_redraw_car() # whatever it was (a colour, the quality): one more look costs nothing
	if key == "car" or key == "onix_gearbox":
		if _menu_car:
			var preset := Session.car_id()
			# A new car model means new GPU pipelines: guarded like a load.
			Loading.guard_begin("menu car " + preset)
			var t0 := Time.get_ticks_msec()
			_menu_car.configure(preset)
			_place_car()
			var built := Time.get_ticks_msec() - t0
			_show_car_name()
			_preload_neighbours()
			# Its first frame is where the new pipelines are made.
			await RenderingServer.frame_post_draw
			Loading.guard_end()
			print("CAR switch %s: built in %d ms, shown after %d ms" % [preset, built, Time.get_ticks_msec() - t0])
			return
		_show_car_name()
	elif key.begins_with("paint_"):
		if _menu_car:
			_menu_car.refresh_paint()
			_redraw_car()
		if _car_options and is_instance_valid(_car_options):
			_car_options.queue_redraw()


## The models of the cars either side of the one shown, read from disk in the
## background, so a switch does not wait for it (path -> PackedScene, null
## while it loads).
var _car_models := {}


func _preload_neighbours() -> void:
	if not Session.background_loading():
		return
	var i := Car.IDS.find(str(Settings.get_value("car")))
	var want: Array[String] = []
	for d in [-1, 1]:
		want.append(str(Car.spec_for(Car.IDS[posmod(i + d, Car.IDS.size())])["path"]))
	for path: String in _car_models.keys():
		if _car_models[path] != null and path not in want:
			_car_models.erase(path)
	for path in want:
		if not _car_models.has(path) and not ResourceLoader.has_cached(path) 				and ResourceLoader.load_threaded_request(path) == OK:
			_car_models[path] = null


func _collect_car_models() -> void:
	for path: String in _car_models.keys():
		if _car_models[path] != null:
			continue
		match ResourceLoader.load_threaded_get_status(path):
			ResourceLoader.THREAD_LOAD_LOADED:
				_car_models[path] = ResourceLoader.load_threaded_get(path)
			ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				_car_models.erase(path)


func _exit_tree() -> void:
	# A request still running would keep its model in memory for good.
	for path: String in _car_models.keys():
		if _car_models[path] == null:
			ResourceLoader.load_threaded_get(path)
	_car_models.clear()


func _show_car_name() -> void:
	var cid := str(Settings.get_value("car"))
	if _car_name:
		_car_name.text = Loc.t("car." + cid)
		_car_type.text = Loc.t("car." + Session.car_id() + "_desc")
	if _car_options and is_instance_valid(_car_options):
		_car_options.visible = CarPaint.paintable(cid)
		_car_options.text = "     " + Loc.t("car.options" if cid == "onix" else "car.paint")
		_car_options.queue_redraw()


func _update_stats() -> void:
	if _stats == null or not is_instance_valid(_stats):
		return
	if Session.history.is_empty():
		_stats.text = Loc.t("menu.no_history")
	else:
		_stats.text = Loc.t("menu.stats", [Session.history.size(), Session.pass_count()])


func _start(mode: Session.Mode, exercise := "", demo := false) -> void:
	Session.start(mode, exercise, demo) # behind the loading page


# ------------------------------------------------------------------ sub-screens
func _screen(title_key: String) -> VBoxContainer:
	_clear_content()
	_on_home = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	_content.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_theme_constant_override("separation", 14)
	var back := _chevron("back")
	back.custom_minimum_size = Vector2(64, 64)
	back.pressed.connect(_show_home)
	head.add_child(back)
	var t := UITheme.label(Loc.t(title_key), 34, UITheme.TEXT, true)
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	t.add_theme_constant_override("outline_size", 6)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	return v


func _scroll_list(parent: Control) -> VBoxContainer:
	var bg := PanelContainer.new()
	bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(bg)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bg.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	return list


func _show_exam() -> void:
	var v := _screen("exam.title")
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(split)
	var body := VBoxContainer.new()
	body.custom_minimum_size = Vector2(minf(600.0, _vw() * 0.45), 0)
	body.add_theme_constant_override("separation", 12)
	split.add_child(body)
	var rest := Control.new()
	rest.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	split.add_child(rest)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.box(Color(0.08, 0.1, 0.13, 0.88), 22, 1, UITheme.LINE, 22))
	body.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var minutes := int(Settings.get_value("exam_time_limit_min"))
	var rows := [["flag", Loc.t("exam.rule_route")], ["warn", Loc.t("exam.rule_pass")],
			["list", Loc.t("exam.rule_time", [minutes])], ["cone", Loc.t("exam.rule_hints")]]
	for r in rows:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		var ic := Control.new()
		ic.custom_minimum_size = Vector2(30, 30)
		var icon_name: String = r[0]
		ic.draw.connect(func() -> void: Icons.draw(ic, icon_name, ic.size * 0.5, 11.0, UITheme.CAUTION))
		h.add_child(ic)
		var l := UITheme.label(r[1], 21, UITheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		box.add_child(h)
	# The exam's options: failing at 100 points, and the helper.
	var opts := PanelContainer.new()
	opts.add_theme_stylebox_override("panel", UITheme.box(Color(0.08, 0.1, 0.13, 0.88), 22, 1, UITheme.LINE, 16))
	body.add_child(opts)
	var ob := VBoxContainer.new()
	ob.add_theme_constant_override("separation", 6)
	opts.add_child(ob)
	for opt in [["exam_fail", "exam.opt_fail", "exam.opt_fail_desc"],
			["show_route", "exam.opt_assist", "exam.opt_assist_desc"]]:
		ob.add_child(_exam_option(opt[0], opt[1], opt[2]))
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(fill)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	body.add_child(row)
	var go := MenuCard.new(Loc.t("menu.start"), "flag", UITheme.GO, true)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.pressed.connect(func() -> void: _start(Session.Mode.EXAM))
	row.add_child(go)
	var demo := MenuCard.RoundAction.new(Loc.t("menu.demo"), "play")
	demo.pressed.connect(func() -> void: _start(Session.Mode.EXAM, "", true))
	row.add_child(demo)


func _show_practice() -> void:
	var v := _screen("menu.practice")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 3 if _vw() >= 1500.0 else 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(grid)
	var data := CourseData.get_default()
	var n := 0
	var seen := {}
	var accents := [UITheme.GO, Color(1.0, 0.6, 0.2), UITheme.INFO, UITheme.CAUTION]
	for e in data.exercises:
		var id := str(e["id"])
		var key := "intersection" if id.begins_with("intersection") else id
		if seen.has(key):
			continue
		seen[key] = true
		n += 1
		var cell := HBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 4)
		var b := MenuCard.new(Loc.pick(e["name"]), str(n), accents[(n - 1) % accents.size()])
		b.custom_minimum_size = Vector2(0, 84)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ex_id := id
		b.pressed.connect(func() -> void: _start(Session.Mode.PRACTICE, ex_id))
		cell.add_child(b)
		# Watch the instructor (autopilot) do it first.
		var demo := MenuCard.RoundAction.new(Loc.t("menu.demo"), "play")
		demo.pressed.connect(func() -> void: _start(Session.Mode.PRACTICE, ex_id, true))
		cell.add_child(demo)
		grid.add_child(cell)


func _show_rules() -> void:
	var v := _screen("menu.rules")
	var list := _scroll_list(v)
	var colors := {"kichik": UITheme.CAUTION, "orta": Color(1.0, 0.55, 0.2), "qopol": UITheme.STOP}
	for g in PenaltyTable.groups():
		var gt := UITheme.label(Loc.pick(g["title"]), 21, colors.get(g["level"], UITheme.TEXT), true)
		list.add_child(gt)
		for it in g["items"]:
			list.add_child(_rule_row(it, colors.get(g["level"], UITheme.TEXT)))
	var note := UITheme.label(Loc.t("res.rule"), 17, UITheme.TEXT_DIM)
	list.add_child(note)


## One penalty: number, short name, points; a tap shows the official wording.
func _rule_row(it: Dictionary, col: Color) -> Control:
	var no := int(it["no"])
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var num := UITheme.label(str(no), 18, UITheme.TEXT_FAINT, true)
	num.custom_minimum_size = Vector2(34, 0)
	var txt := UITheme.label(PenaltyTable.short_text(no), 19, UITheme.TEXT)
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var pts := "%d %s" % [int(it["points"]), Loc.t("hud.points")]
	if it.has("note"):
		pts += " *"
	var pl := UITheme.label(pts, 19, col, true)
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pl.custom_minimum_size = Vector2(96, 0)
	for c in [num, txt, pl]:
		h.add_child(c)
	var full := Loc.pick(it["text"])
	if it.has("note"):
		full += " (" + Loc.pick(it["note"]) + ")"
	var detail := UITheme.label(full, 17, UITheme.TEXT_DIM)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return _expandable(h, detail)


## A list row that shows `detail` under `summary` when tapped. Drags pass
## through to the scrolling list.
func _expandable(summary: Control, detail: Control) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(Color(1, 1, 1, 0.045), 12, 0, UITheme.LINE, 14))
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	summary.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(summary)
	detail.visible = false
	box.add_child(detail)
	p.add_child(box)
	var down := [Vector2.INF]
	p.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventScreenTouch:
			if e.pressed:
				down[0] = e.position
			elif down[0] != Vector2.INF:
				if e.position.distance_to(down[0]) < 14.0:
					detail.visible = not detail.visible
				down[0] = Vector2.INF)
	return p


func _show_history() -> void:
	var v := _screen("menu.history")
	var list := _scroll_list(v)
	if Session.history.is_empty():
		list.add_child(UITheme.label(Loc.t("menu.no_history"), 21, UITheme.TEXT_DIM))
		return
	for r in Session.history:
		list.add_child(_history_row(r))


## One exam attempt; a tap lists its errors.
func _history_row(r: Dictionary) -> Control:
	var passed: bool = r.get("passed", false)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	var badge := UITheme.label("✓" if passed else "✗", 24, UITheme.GO if passed else UITheme.STOP, true)
	var date := str(r.get("date", "")).replace("T", " ").substr(0, 16)
	var info := UITheme.label(date, 19, UITheme.TEXT)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var car_id := str(r.get("car", ""))
	var car_l := UITheme.label(Loc.t("car." + car_id) if car_id != "" else "", 17, UITheme.TEXT_DIM)
	var pts := UITheme.label(Loc.t("res.total", [int(r.get("penalty", 0))]), 19,
			UITheme.GO if passed else UITheme.STOP, true)
	var tm := UITheme.label(UITheme.clock(float(r.get("time", 0))), 17, UITheme.TEXT_DIM)
	for c in [badge, info, car_l, pts, tm]:
		h.add_child(c)
	var errs := []
	for e in r.get("entries", []):
		errs.append("+%d   %s" % [int(e["points"]), PenaltyTable.short_text(int(e["no"]))])
	var detail := UITheme.label("\n".join(errs) if not errs.is_empty() else Loc.t("res.no_errors"), 17,
			UITheme.TEXT_DIM)
	return _expandable(h, detail)


func _show_settings() -> void:
	_clear_content()
	_on_home = false
	var s := SettingsPanel.new()
	s.closed.connect(func() -> void:
		s.queue_free()
		_settings_panel = null
		_show_home())
	_ui.add_child(s)
	_animate_in(s, 0.0)
	_settings_panel = s


## Android "back": a sub-page goes back to the home page; on the home page the
## app closes, as Android users expect (the project turns off Godot's own
## quit-on-back so a drive in progress is never closed by it).
func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST or not Session.is_new_back():
		return
	if _content == null or Loading.is_covering():
		return
	if _dialog_close.is_valid():
		_dialog_close.call()
	elif _settings_panel:
		_settings_panel.closed.emit()
	elif not _on_home:
		_show_home()
	else:
		get_tree().quit()
