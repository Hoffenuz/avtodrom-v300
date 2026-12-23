extends Node
## Persistent user settings (user://settings.cfg).
##
## Every value has a default here; the file only stores what the user changed.
## Graphics settings are applied immediately to the viewport/environment by
## whoever listens to `changed` (see src/game/graphics.gd).

signal changed(key: String)

const PATH := "user://settings.cfg"
const SECTION := "settings"
const TMP := ".new"

const DEFAULTS := {
	"language": "uz_latn", # uz_latn | uz_cyrl | ru
	"car": "nexia2", # nexia2, gentra (mexanika) | cobalt_at (avtomat) | onix | gazelle — Car.IDS
	"onix_gearbox": "manual", # manual | auto: the Onix comes with either
	# Body colour per car (CarPaint.COLORS keys; "" = the car's own).
	"paint_nexia2": "",
	"paint_cobalt_at": "",
	"paint_gentra": "",
	"paint_onix": "",
	"auto_clutch": true, # manual gearbox: the simulation works the clutch
	"abs": true,
	# "Tezlikni yumshatish": a held pedal does not take the car past the
	# avtodrom's 20 km/h (40 in the acceleration section) - Drive._governor.
	"speed_limiter": true,
	"steering_mode": "wheel", # wheel | tilt | buttons (on-screen controls)
	# On-screen wheel, pedals and switches: -1 = automatic (phones and
	# tablets yes, computers no), 0 = off, 1 = on.
	"screen_controls": -1,
	# On-screen wheel: 1.5 = one full turn of the finger gives the car's full
	# lock (1.5 steering-wheel turns on the Nexia).
	"steering_sensitivity": 1.5,
	"steering_autocenter": true,
	"camera": "chase", # cockpit | chase | top (the last one used)
	"quality": -1, # -1 = auto, 0 low, 1 medium, 2 high
	"render_scale": -1.0, # 3D resolution; -1 = by quality (phones render below screen resolution)
	"fps_limit": 60,
	"shadows": true,
	"mirrors": true,
	"show_hints": true,
	# Drives that still start with the moving-off guide (StartGuide); 0 = off.
	"start_guide": 3,
	# Exam "Yordamchi navigator": the route line, the exercise card, the
	# notices and the start checklist (off: the candidate drives on their own).
	"show_route": true,
	# Exam "Yiqitish": the exam ends at 100 points (off: it runs to the end).
	"exam_fail": true,
	"vol_master": 0.9,
	"vol_engine": 0.8,
	"vol_effects": 0.8,
	"voice": true, # the instructor's recorded lines (InstructorVoice)
	"left_handed": false,
	# On-screen wheel with the indicator buttons above it, as one group:
	# size (1 = standard) and how far it sits from the screen corner, as a
	# share of the safe area's width / height.
	"wheel_scale": 1.1,
	"wheel_shift_x": 0.03,
	"wheel_shift_y": 0.05,
	# Touch controls moved / resized by the player (HudLayoutEditor):
	# control id -> {"x", "y": centre as a share of the safe area, "s": scale}.
	"hud_layout": {},
	"exam_time_limit_min": 25,
	# Other participants: learner cars driving the route with the player.
	"weather": "day", # day | evening | night | rain (EnvironmentSetup.LOOKS, Weather)
	"traffic": false,
	"traffic_count": 2,
	# Computers: full screen without a window frame (F11 / Alt+Enter toggle it).
	"fullscreen": true,
	# The player picked the quality in Settings: it is then never lowered
	# automatically.
	"quality_user": false,
	# The "graphics lowered for your device" notice was shown once: later
	# automatic steps down are silent (the notice came at every drive).
	"quality_notice": false,
	"renderer_checked": false,
	"web_warm": false,
	"web_detect": 0, # which browser detection picked the level (WEB_DETECT)
	"lite_scenery": false, # no city blocks, parked cars or small props, a quarter of the trees # browser: the shaders have been compiled once (the browser keeps them)
}

## Raised when the browser detection changes: levels it picked are redone.
const WEB_DETECT := 3 # 3: phones always lite (2026-11-06)

var _values: Dictionary = {}


func _ready() -> void:
	_values = DEFAULTS.duplicate(true)
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK or cfg.load(PATH + TMP) == OK:
		for key in cfg.get_section_keys(SECTION):
			if DEFAULTS.has(key):
				var v: Variant = cfg.get_value(SECTION, key)
				if typeof(v) == typeof(DEFAULTS[key]) or (typeof(DEFAULTS[key]) == TYPE_FLOAT and typeof(v) == TYPE_INT):
					_values[key] = v
	if OS.has_feature("web") and int(_values["web_detect"]) != WEB_DETECT:
		# Phones in a browser: the lighter scenery, whatever the saved level
		# (a profile that had picked its quality kept the full city, 2026-11-06).
		if is_mobile():
			_values["lite_scenery"] = true
		if not bool(_values["quality_user"]):
			# An older detection's level (or what the drive stepped it down to)
			# goes: 1.0.13 and before put 6 GB phones on the lowest picture.
			_values["quality"] = -1
			_values["render_scale"] = -1.0
		_values["web_detect"] = WEB_DETECT
	_tidy()
	if int(_values["quality"]) < 0:
		_values["quality"] = detect_quality()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="): # checks: a quality level for this run only
			_values["quality"] = clampi(int(arg.substr(10)), 0, 2)
		if arg.begins_with("--set="): # checks: "--set=key:value" for this run only
			var kv := arg.substr(6).split(":", true, 1)
			if kv.size() == 2 and DEFAULTS.has(kv[0]):
				_values[kv[0]] = str_to_var(kv[1])
		if arg.begins_with("--physics-hz="): # tests: the phones' tick rate on a PC
			Engine.physics_ticks_per_second = int(arg.substr(13))
			Engine.max_physics_steps_per_frame = 3
	_apply_window_mode()
	changed.connect(func(k: String) -> void:
		if k == "fullscreen":
			_apply_window_mode())
	if OS.has_feature("web_android") or OS.has_feature("web_ios"):
		# Phone browsers can follow a touch with mouse events of their own;
		# turned back into touch #0 they would fight the first real finger.
		Input.emulate_touch_from_mouse = false
	if OS.has_feature("mobile") or OS.has_feature("web"):
		# Phones and browsers: 60 physics ticks (the C++ car model keeps its own 960 Hz
		# substeps) and never more than 3 catch-up ticks in a slow frame.
		Engine.physics_ticks_per_second = 60
		Engine.max_physics_steps_per_frame = 3


## Full screen or a maximised window (computers only; "--windowed" on the
## command line, used by the automated checks, keeps a window).
func _apply_window_mode() -> void:
	if OS.has_feature("mobile") or OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	var args := OS.get_cmdline_args()
	if "--windowed" in args or "-w" in args:
		return
	var full := bool(_values.get("fullscreen", true))
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if full else DisplayServer.WINDOW_MODE_MAXIMIZED
	if DisplayServer.window_get_mode() != mode:
		DisplayServer.window_set_mode(mode)


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo or OS.has_feature("mobile"):
		return
	if k.keycode == KEY_F11 or (k.keycode == KEY_ENTER and k.alt_pressed):
		set_value("fullscreen", not bool(get_value("fullscreen")))
		get_viewport().set_input_as_handled()


func get_value(key: String) -> Variant:
	return _values.get(key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key):
		push_warning("Unknown setting: %s" % key)
		return
	if _values.get(key) == value:
		return
	_values[key] = value
	save()
	changed.emit(key)


func save() -> void:
	var cfg := ConfigFile.new()
	for key in _values:
		if _values[key] != DEFAULTS[key]:
			cfg.set_value(SECTION, key, _values[key])
	var err := replace_file(PATH, cfg.encode_to_text())
	if err != OK:
		push_warning("Settings could not be saved (%s)" % error_string(err))


## Writes the file beside the old one and swaps them: an app killed half-way
## through a write leaves the old file, not an empty one.
static func replace_file(path: String, text: String) -> Error:
	var f := FileAccess.open(path + TMP, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.flush()
	var err := f.get_error()
	f.close()
	if err != OK:
		return err # a full disk: the old file stays
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(path + TMP), ProjectSettings.globalize_path(path))


## Values the game indexes tables with, and the layout's shape, whatever the file says.
func _tidy() -> void:
	_values["quality"] = clampi(int(_values["quality"]), -1, 2)
	_values["traffic_count"] = clampi(int(_values["traffic_count"]), 1, 5)
	_values["start_guide"] = clampi(int(_values["start_guide"]), 0, 3)
	_values["exam_time_limit_min"] = maxi(int(_values["exam_time_limit_min"]), 1)
	for key in DEFAULTS:
		if typeof(DEFAULTS[key]) == TYPE_FLOAT and not is_finite(float(_values[key])):
			_values[key] = DEFAULTS[key]
	var layout: Dictionary = _values["hud_layout"]
	for id in layout.keys():
		if not layout[id] is Dictionary:
			layout.erase(id)


func reset_to_defaults() -> void:
	var old := _values
	_values = DEFAULTS.duplicate(true)
	_values["quality"] = detect_quality()
	save()
	for key in _values:
		if old.get(key) != _values[key]:
			changed.emit(key)


## Picks a starting quality level from the hardware. The OpenGL fallback
## (no usable Vulkan) and software GPUs start on Low. Computers: a discrete
## GPU High, an integrated one (most laptops) Medium. Phones start on Low,
## Medium only with a strong GPU (Adreno 640 and up, Mali-G7xx / G610+,
## Immortalis) and 8 cores: a mid-range Mali on High-like settings drew the
## first frames of the avtodrom so slowly that the loading page seemed stuck.
## The drive also steps it down by itself if the frame rate is too low (see
## Drive._watch_frame_rate), as long as the player has not chosen a level.
func detect_quality() -> int:
	if OS.has_feature("web"):
		return _detect_web_quality()
	var gpu := RenderingServer.get_video_adapter_name().to_lower()
	var kind := RenderingServer.get_video_adapter_type()
	if kind == RenderingDevice.DEVICE_TYPE_CPU or kind == RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU \
			or gpu.contains("llvmpipe") or gpu.contains("swiftshader") or gpu.contains("basic render"):
		return 0
	if not OS.has_feature("mobile"):
		if RenderingServer.get_current_rendering_method() == "gl_compatibility":
			# OpenGL does not say the GPU type: tell a discrete card by its name.
			var discrete := gpu.contains("geforce") or gpu.contains("rtx") or gpu.contains("gtx") \
					or gpu.contains("quadro") or gpu.contains("radeon rx") or gpu.contains("radeon pro") \
					or gpu.contains("arc a") or gpu.contains("arc(tm) a")
			return 1 if discrete else 0
		return 2 if kind == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU else 1
	var strong := false
	var m := RegEx.create_from_string("adreno[^0-9]*([0-9]{3})").search(gpu)
	if m and int(m.get_string(1)) >= 640:
		strong = true
	m = RegEx.create_from_string("mali-g([0-9]{2,3})").search(gpu)
	if m and (int(m.get_string(1)) >= 610 or (int(m.get_string(1)) >= 71 and int(m.get_string(1)) < 100)):
		strong = true
	if gpu.contains("immortalis"):
		strong = true
	return 1 if strong and OS.get_processor_count() >= 8 else 0


## Browsers hide the GPU from the engine ("WebKit WebGL"): the page asks
## WebGL for it, with the memory and core count. A browser costs more than
## the app, so one level less than the app would pick: computers with a
## discrete GPU Medium, others Low; phones Medium with a strong GPU, High with
## the newest ones, Low otherwise, and weak ones (3 GB or less, 4 cores, an
## older GPU) also the lighter scenery.
func _detect_web_quality() -> int:
	var info := str(JavaScriptBridge.eval("""(function () { try {
		var g = document.createElement('canvas').getContext('webgl2');
		var e = g.getExtension('WEBGL_debug_renderer_info');
		var r = e ? g.getParameter(e.UNMASKED_RENDERER_WEBGL) : g.getParameter(g.RENDERER);
		return r + '|' + (navigator.deviceMemory || 0) + '|' + (navigator.hardwareConcurrency || 0);
	} catch (x) { return '||'; } })()""", true))
	var parts := (info + "||").split("|")
	var gpu := parts[0].to_lower()
	var mem := parts[1].to_float()
	var cores := parts[2].to_int()
	print("WEB GPU '%s', %.0f GB, %d cores" % [parts[0], mem, cores])
	_values["lite_scenery"] = false
	if not is_mobile():
		var discrete := gpu.contains("geforce") or gpu.contains("rtx") or gpu.contains("gtx") \
				or gpu.contains("radeon rx") or gpu.contains("radeon pro") or gpu.contains("arc(tm) a") \
				or gpu.contains("arc a")
		return 1 if discrete else 0
	var adreno := _gpu_number(gpu, "adreno[^0-9]*([0-9]{3})")
	var mali := _gpu_number(gpu, "mali-g([0-9]{2,3})")
	var xclipse := _gpu_number(gpu, "xclipse[^0-9]*([0-9]{3})")
	# Browsers round the memory down to a power of two and stop at 8: a 6 GB
	# phone says 4 (it used to count as weak, and good phones got the lowest
	# picture), 3 GB says 2.
	var weak := (mem > 0.0 and mem <= 2.0) or (cores > 0 and cores <= 4) or (adreno >= 0 and adreno < 610) 			or (mali >= 0 and mali < 68) or gpu.contains("mali-t") or gpu.contains("powervr")
	# Every phone in a browser gets the lighter scenery (no city ring, parked
	# cars, props; a quarter of the trees). The avtodrom itself and the exam
	# are the same.
	_values["lite_scenery"] = true
	if weak:
		return 0
	# Adreno 640+ (Snapdragon 855 on), Mali-G76..G78 and G610+, Immortalis,
	# Xclipse (Exynos), Apple: Medium. The newest ones with 8 GB: High.
	var strong := adreno >= 640 or (mali >= 76 and mali < 100) or (mali >= 610 and mali < 1000) 			or gpu.contains("immortalis") or xclipse >= 0 or gpu.contains("apple")
	var top := adreno >= 740 or (mali >= 715 and mali < 1000) or gpu.contains("immortalis") or xclipse >= 940
	if top and mem >= 8.0:
		return 2
	return 1 if strong and (mem == 0.0 or mem >= 4.0) else 0


static func _gpu_number(gpu: String, pattern: String) -> int:
	var m := RegEx.create_from_string(pattern).search(gpu)
	return int(m.get_string(1)) if m else -1


## 3D render resolution as a share of the screen: the setting, or by quality
## (phone screens have far more pixels than their GPUs can shade at 60 fps).
func render_scale() -> float:
	var v := float(get_value("render_scale"))
	if v > 0.0:
		return clampf(v, 0.5, 1.0)
	if not is_mobile():
		return 1.0
	if OS.has_feature("web"):
		# The page holds phone canvases at 2x the CSS pixels (shell.html; 1.5x
		# inside the app), so the menus and the HUD are drawn sharp, and the 3D
		# picture under them gets a pixel budget by quality: on a 904x407 page
		# that is 2x canvas 1808x814 = 1.47 M pixels - all of it on high, 87 %
		# of each side on medium, 64 % on low (what the 1.5x canvas showed at
		# 80 %). Measured on an Adreno 710 in Chrome (2026-11-11): the whole 2x
		# canvas costs a millisecond over 1.5x (11.3 -> 12.3 ms driving).
		var q := clampi(int(get_value("quality")), 0, 2)
		var canvas := Vector2(DisplayServer.window_get_size())
		var web_budget: float = [0.6e6, 1.1e6, 1.5e6][q]
		if canvas.x * canvas.y > 0.0:
			return clampf(sqrt(web_budget / (canvas.x * canvas.y)), 0.5, 1.0)
		return [0.8, 1.0, 1.0][q]
	if bool(get_value("lite_scenery")) and int(get_value("quality")) == 0:
		return 0.5
	var q := clampi(int(get_value("quality")), 0, 2)
	var s: float = [0.6, 0.72, 0.85][q]
	# A pixel budget too: on today's 2.7k screens (~450 ppi) 85% is 2.4 M
	# pixels to shade, past what a mid-range GPU holds at 60 fps, and the
	# FSR-upscaled picture at 2 M looks the same at that density.
	var screen := Vector2(DisplayServer.screen_get_size())
	var budget: float = [1.0e6, 1.5e6, 2.0e6][q]
	if screen.x * screen.y > 0.0:
		s = minf(s, sqrt(budget / (screen.x * screen.y)))
	return maxf(s, 0.5)


## Frame cap that divides the display's refresh rate evenly (never below the
## chosen limit): 60 on a 90 Hz phone would show frames for 1, 2, 1, 2
## refreshes, a steady judder; there it runs at 90, on 120 Hz at 60, on
## 144 Hz at 72. 0 = no cap.
func frame_limit() -> int:
	var lim := int(get_value("fps_limit"))
	if lim <= 0:
		return 0
	if OS.has_feature("web") and lim >= 60:
		# The browser already draws at most once per screen refresh; a cap
		# of its own drops every other frame (frames come a hair under
		# 1/60 s apart), so the game ran at 30.
		return 0
	var hz := DisplayServer.screen_get_refresh_rate()
	if hz < 20.0:
		return lim # unknown refresh rate
	var n := maxi(1, int(floor(hz / float(lim) + 0.05)))
	return int(round(hz / n))


## Whether the on-screen driving controls are shown.
func screen_controls_on() -> bool:
	var v := int(get_value("screen_controls"))
	# Browsers show them by default too, on computers as well (a mouse can
	# drive with them); a keyboard player turns them off in the settings.
	return (is_mobile() or OS.has_feature("web")) if v < 0 else v == 1


func is_mobile() -> bool:
	# "--touch" (after "--") previews the phone layout on a desktop.
	var forced := "--touch" in OS.get_cmdline_user_args()
	return forced or OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
