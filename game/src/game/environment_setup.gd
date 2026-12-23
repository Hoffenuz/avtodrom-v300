class_name EnvironmentSetup
extends RefCounted
## Sky, sun and post-processing, scaled to the quality level.
##   0 = low (phones from ~2018, OpenGL fallback), 1 = medium, 2 = high.

## Late-morning sun from the south-east, as in the scheme's shading.
const SUN_ROTATION := Vector3(deg_to_rad(-52.0), deg_to_rad(150.0), 0.0)


## One sky per look for the whole session: its lighting (radiance) is
## filtered once, not again for the menu and every drive (seconds on a
## phone's GPU). Key: "<quality>:<weather>".
static var _skies := {}

## The drive's look (Settings "weather"): sky colours (top, horizon, ground
## horizon, ground bottom) for the procedural skies, and the sun (or moon).
const LOOKS := {
	"evening": {
		"sky": [Color(0.16, 0.22, 0.4), Color(0.98, 0.6, 0.36), Color(0.5, 0.38, 0.3), Color(0.06, 0.06, 0.07)],
		"sun_rot": Vector3(-9.0, 235.0, 0.0), "sun_energy": 1.0, "sun_color": Color(1.0, 0.64, 0.4),
		"fog": Color(0.86, 0.62, 0.48), "fog_density": 0.0022, "exposure": 1.05, "saturation": 1.08,
	},
	"night": {
		"sky": [Color(0.012, 0.018, 0.045), Color(0.1, 0.08, 0.075), Color(0.05, 0.045, 0.045), Color(0.01, 0.01, 0.012)],
		"sun_rot": Vector3(-38.0, 120.0, 0.0), "sun_energy": 0.12, "sun_color": Color(0.6, 0.7, 1.0),
		"fog": Color(0.06, 0.06, 0.08), "fog_density": 0.004, "exposure": 1.35, "saturation": 0.95,
		"ambient": Color(0.18, 0.19, 0.25),
	},
	"rain": {
		"sky": [Color(0.36, 0.39, 0.44), Color(0.56, 0.58, 0.61), Color(0.4, 0.41, 0.42), Color(0.2, 0.2, 0.21)],
		"sun_rot": Vector3(-52.0, 150.0, 0.0), "sun_energy": 0.45, "sun_color": Color(0.86, 0.89, 0.95),
		"fog": Color(0.6, 0.62, 0.66), "fog_density": 0.0045, "exposure": 1.0, "saturation": 0.85,
	},
}


## The clear day's sky in phone browsers: a plain gradient (top, horizon,
## ground horizon, ground bottom) in place of the photographed clouds. The
## 1k panorama is soft already on a computer; stretched over a phone's canvas
## its clouds were a blur with banding (the owner, 2026-11-11), and the
## gradient is drawn sharp at any resolution. Colours and energy are matched
## to the panorama's light, so the scene is lit as before.
const DAY_PLAIN := [Color(0.19, 0.4, 0.78), Color(0.66, 0.79, 0.93), Color(0.62, 0.72, 0.84), Color(0.3, 0.33, 0.37)]
const DAY_PLAIN_ENERGY := 1.0


static func plain_day_sky() -> bool:
	var args := OS.get_cmdline_user_args()
	if "--photo-sky" in args:
		return false
	return (OS.has_feature("web") and Settings.is_mobile()) or "--plain-sky" in args


## Settings "weather", or "day" for anything unknown.
static func weather() -> String:
	var w := str(Settings.get_value("weather"))
	return w if LOOKS.has(w) else "day"


## Whether the sun casts shadows in this look (an overcast sky or the moon:
## none, which also spares the phone a shadow pass).
static func sun_shadows(look: String) -> bool:
	return look == "day" or look == "evening"


## Whether the sun casts shadows at all at this quality level, with the
## player's "shadows" setting and the look: Medium and up, except in phones'
## browsers below High. There OpenGL draws every lit object twice for a
## shadowed sun (the light goes in an additive pass), renders the shadow map
## and compiles one more program per material; the car keeps its own ground
## shadow (car_shadow.gdshader), and the trees' and posts' shadows are off
## below High anyway, so only the buildings and kerbs lose theirs.
static func sun_shadows_at(quality: int, look: String) -> bool:
	if quality < 1 or not bool(Settings.get_value("shadows")) or not sun_shadows(look):
		return false
	if OS.has_feature("web") and Settings.is_mobile() and quality < 2:
		return false
	return true


static func create(parent: Node, quality: int, look := "day") -> DirectionalLight3D:
	var env := Environment.new()
	var q := clampi(quality, 0, 2)
	var spec: Dictionary = LOOKS.get(look, {})
	var plain := spec.is_empty() and plain_day_sky()
	var key := "%d:%s%s" % [q, look, ":plain" if plain else ""]
	if not _skies.has(key):
		var new_sky := Sky.new()
		if plain:
			var c: Array = DAY_PLAIN
			var pm := ProceduralSkyMaterial.new()
			pm.sky_top_color = c[0]
			pm.sky_horizon_color = c[1]
			pm.ground_horizon_color = c[2]
			pm.ground_bottom_color = c[3]
			pm.sky_curve = 0.1
			pm.ground_curve = 0.04
			pm.sun_angle_max = 24.0
			pm.sky_energy_multiplier = DAY_PLAIN_ENERGY
			pm.ground_energy_multiplier = DAY_PLAIN_ENERGY
			new_sky.sky_material = pm
		elif spec.is_empty():
			var sky_mat := PanoramaSkyMaterial.new()
			sky_mat.panorama = load("res://assets/sky/sky_1k.hdr")
			sky_mat.energy_multiplier = 1.0
			new_sky.sky_material = sky_mat
		else:
			var c: Array = spec["sky"]
			var pm := ProceduralSkyMaterial.new()
			pm.sky_top_color = c[0]
			pm.sky_horizon_color = c[1]
			pm.ground_horizon_color = c[2]
			pm.ground_bottom_color = c[3]
			pm.sky_curve = 0.12
			pm.ground_curve = 0.05
			pm.sun_angle_max = 8.0 if look == "night" else 30.0
			new_sky.sky_material = pm
		new_sky.radiance_size = [Sky.RADIANCE_SIZE_64, Sky.RADIANCE_SIZE_128, Sky.RADIANCE_SIZE_256][q]
		if q == 0 and Settings.is_mobile():
			new_sky.radiance_size = Sky.RADIANCE_SIZE_32 # a quarter of the filtering
		# The sky never changes: its lighting is computed once, fully, before the
		# first frame (incremental mode spreads it over frames, and the ground and
		# the background visibly change brightness while it converges).
		new_sky.process_mode = Sky.PROCESS_MODE_QUALITY
		_skies[key] = new_sky
	env.background_mode = Environment.BG_SKY
	env.sky = _skies[key]
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.8, 0.9)
	env.fog_density = 0.0016
	env.fog_sky_affect = 0.0
	var mobile := Settings.is_mobile() # phone browsers too
	# Glow is a full-screen blur chain: on phones only at the top level.
	env.glow_enabled = quality >= 2 or (quality >= 1 and not mobile)
	env.glow_intensity = 0.35
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.2
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.06
	env.adjustment_contrast = 1.04
	if q == 0 and mobile and not OS.has_feature("web"):
		# Weak phones: the fog and the colour pass cost 3 ms of a 25 ms frame
		# (Adreno 610) and hardly show on a clear day.
		env.adjustment_enabled = false
		env.fog_enabled = not spec.is_empty()
	if not spec.is_empty():
		env.fog_light_color = spec["fog"]
		env.fog_density = spec["fog_density"]
		env.tonemap_exposure = spec["exposure"]
		env.adjustment_saturation = spec["saturation"]
		if spec.has("ambient"):
			# The night sky is too dark to light anything: a moonlit fill.
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = spec["ambient"]
	if mobile and OS.has_feature("web"):
		# Phone browsers: no glow and a 1.5x canvas leave the picture dull on
		# a bright screen (the owner, 2026-11-06) - a little more exposure and
		# ambient fill, the sky and sun unchanged.
		env.tonemap_exposure *= 1.18
		env.ambient_light_energy *= 1.2
	# The wet road (ground.gdshader); every drive and the menu set it.
	RenderingServer.global_shader_parameter_set("wetness", 1.0 if look == "rain" else 0.0)
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	parent.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation = SUN_ROTATION
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.97, 0.92)
	if not spec.is_empty():
		var rot: Vector3 = spec["sun_rot"]
		sun.rotation = Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), 0.0)
		sun.light_energy = spec["sun_energy"]
		sun.light_color = spec["sun_color"]
	# Low: no shadows. Medium: one cascade to 35 m on phones. High: more.
	sun.shadow_enabled = sun_shadows_at(quality, look)
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	if quality >= 2 and mobile and OS.has_feature("web"):
		# The best phones' browsers (the only ones with a shadowed sun): one
		# cascade around the car instead of two to 55 m - half the shadow pass.
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 40.0
	elif quality >= 2:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if mobile 				else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_max_distance = 55.0 if mobile else 80.0
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if mobile 				else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 35.0 if mobile else 45.0
	sun.directional_shadow_blend_splits = quality >= 2 and not mobile
	parent.add_child(sun)
	return sun


## Whether 3D MSAA must stay off: on Android's OpenGL renderer, Godot before 4.8
## makes a new framebuffer EVERY FRAME and never frees it when MSAA meets a 3D
## resolution scale or environment adjustments / glow - always the case here
## (RenderSceneBuffersGLES3::_check_render_buffers, godot#124258). Phones lost
## about 5 MB a second until the driver aborted: 1.0.12-1.0.16's Play Console
## crashes ("Scudo ERROR: internal map failure"). Vulkan, browsers and
## computers go another way and are fine. The app's own Android engine (build
## "avtosmart", scripts/build.py --android-engine) has the fix.
static func msaa_leaks() -> bool:
	var info := Engine.get_version_info()
	return OS.has_feature("android") and RenderingServer.get_current_rendering_method() == "gl_compatibility" 			and int(info["hex"]) < 0x040800 and info["build"] != "avtosmart"


## Resolution, anti-aliasing and level of detail for a viewport.
static func apply_viewport(vp: Viewport, quality: int) -> void:
	var mobile := Settings.is_mobile() # phone browsers too
	var scale := Settings.render_scale()
	vp.scaling_3d_scale = scale
	# FSR is not in OpenGL (phones, web): Godot fell back to bilinear with a
	# warning in every log.
	var fsr := scale < 0.99 and quality >= 1 and RenderingServer.get_current_rendering_method() != "gl_compatibility"
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if fsr else Viewport.SCALING_3D_MODE_BILINEAR
	var q := clampi(quality, 0, 2)
	var msaa := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X] if mobile 			else [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X]
	if mobile and OS.has_feature("web") and q == 0:
		msaa[q] = Viewport.MSAA_2X # smooth edges on the low level too (a tile GPU resolves 2x almost for free)
	vp.msaa_3d = Viewport.MSAA_DISABLED if msaa_leaks() else msaa[q]
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	# Switch meshes to their lighter automatic LODs earlier on phones.
	# Higher thresholds make the car body visibly pop between its LODs.
	var lod := [4.0, 2.0, 1.5] if mobile else [3.0, 1.0, 1.0]
	vp.mesh_lod_threshold = lod[q]
