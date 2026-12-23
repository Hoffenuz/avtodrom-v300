class_name ShaderWarmup
## Compiles a scene's material shaders one per frame behind the loading page.
##
## On OpenGL a shader compiles the first time something draws with it. A new
## scene's first frame used to build every one at once: tens of seconds in
## one frame in a browser (WebGL runs through Direct3D on Windows, about a
## second per shader), long enough for the browser to call the page frozen,
## and seconds on a phone's first start. Here the scene stays hidden and a
## small quad per distinct material is drawn in front of its camera, one more
## each frame, under the same sun and sky, so the frame where the scene shows
## has nothing left to build. Once the shaders are cached (the browser and
## Godot keep them), steps go several to a frame.
##
## Two things the quads cannot cover are handled after them:
## - materials nothing holds yet (a traffic light's lit lenses, a lamp's lit
##   look): scripts hand them in with register(), and they get a quad too;
## - what only the real scene builds (the shadow map, a Label3D's text, the
##   signs seen from behind): the scene is shown part by part from a camera
##   high above the site looking down, so everything on it is in view at
##   once - not when the drive first turns towards it, a second-long freeze
##   on a phone's browser.

const LAYER := 1 << 19
## Height of the overhead camera and the width of the site it takes in (m).
const OVERHEAD_HEIGHT := 70.0
const OVERHEAD_SIZE := 520.0
## The surroundings' far ring of city blocks is one mesh hundreds of metres
## across; it is drawn anyway (always in view from the site).
const BOUNDS_MAX_SIDE := 320.0
## A step this fast built nothing new (the shaders came from the cache): the
## next one takes twice as many quads or parts, up to BATCH_MAX. One slow
## step goes back to one per frame.
const FAST_STEP_MS := 45
const BATCH_MAX := 8
## Scripted groups whose children may still be shown one by one.
const OPEN_GROUPS := ["CourseBuilder", "Surroundings"]

## Materials nothing in the scene holds at load time (see register()).
static var extra: Array[Material] = []


## Whether this renderer compiles shaders on first draw (OpenGL).
static func enabled() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


## A material that will appear later (a lit traffic-light lens, a lamp's "on"
## look): compiled with the rest, in a quad of its own.
static func register(m: Material) -> void:
	if m and not extra.has(m):
		extra.append(m)


## Hidden from the 3D camera until warm() shows it (the loading page covers it).
static func hide_3d(tree: SceneTree) -> void:
	if enabled():
		tree.root.disable_3d = true


## progress(done, total) runs before each step.
static func warm(scene: Node, progress: Callable) -> void:
	var tree := scene.get_tree()
	# A scene may draw its 3D elsewhere (the menu's car, in a viewport of its own).
	var cam: Camera3D = scene.call("warmup_camera") if scene.has_method("warmup_camera") 			else tree.root.get_camera_3d()
	if cam == null:
		tree.root.disable_3d = false
		return
	var t0 := Time.get_ticks_msec()
	# The camera sees only the warm-up quads, and the mirrors nothing, before
	# 3D is on: one frame of the whole scene compiles every shader at once
	# (52 s in one frame through Direct3D, the page "not responding").
	var mask := cam.cull_mask
	cam.cull_mask = LAYER
	var subviews: Array[SubViewport] = []
	_find_subviews(scene, subviews)
	subviews = subviews.filter(func(vp: SubViewport) -> bool: return not vp.disable_3d)
	for vp in subviews:
		vp.disable_3d = true # mirrors: they show the same materials
	tree.root.disable_3d = false
	cam.get_viewport().disable_3d = false
	var found := {}
	# Two frames: the car's lamps alternate between their lit looks (lamp_prewarm).
	_collect(scene, found)
	await tree.process_frame
	if not is_instance_valid(cam):
		return
	_collect(scene, found)
	for m in extra:
		var k := _key(m)
		if k != "" and not found.has(k):
			found[k] = [m, 0, "registered"]
	var holder := Node3D.new()
	holder.name = "ShaderWarmup"
	cam.add_child(holder)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.2, 0.2)
	var keys := found.keys()
	var parts: Array[Node3D] = []
	_parts(scene, parts, 0)
	var total := keys.size() + parts.size() + 1
	var batch := 1
	var in_batch := 0
	for i in keys.size():
		var e: Array = found[keys[i]]
		var gi: GeometryInstance3D
		var mm_flags := int(e[1])
		if mm_flags:
			# A MultiMesh with per-instance colours or custom data is another
			# shader variant: the quad carries the same.
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = mm_flags & 2 != 0
			mm.use_custom_data = mm_flags & 4 != 0
			mm.mesh = quad
			mm.instance_count = 1
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			gi = mmi
		else:
			var mi := MeshInstance3D.new()
			mi.mesh = quad
			gi = mi
		gi.material_override = e[0]
		gi.layers = LAYER
		# Casting a shadow builds the material's shadow-pass shader in the same
		# step; otherwise the frame that shows the scene built them all at once.
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		gi.position = Vector3((i % 5 - 2) * 0.25, (i / 5 % 3 - 1) * 0.25, -2.0)
		# A camera with an offset (the menu's, shifted so the car clears the
		# buttons) looks past its own axis: on the axis the quads were out of
		# view, nothing compiled, and the first menu frame took 4 s on a phone.
		holder.position = Vector3(cam.h_offset, cam.v_offset, 0.0)
		if cam.projection == Camera3D.PROJECTION_FRUSTUM: # a lens shift: where its view's middle is at 2 m
			holder.position += Vector3(cam.frustum_offset.x, cam.frustum_offset.y, 0.0) * (2.0 / cam.near)
		holder.add_child(gi)
		in_batch += 1
		if in_batch < batch and i < keys.size() - 1:
			continue
		progress.call(i, total)
		in_batch = 0
		var ts := Time.get_ticks_msec()
		await RenderingServer.frame_post_draw
		if not is_instance_valid(cam):
			return # the scene went away meanwhile
		var took := Time.get_ticks_msec() - ts
		batch = mini(batch * 2, BATCH_MAX) if took < FAST_STEP_MS else 1
		if took > 250: # the slow ones, for the log (which materials cost the first visit)
			print("WARM step %d %d ms %s @%s" % [i, took, _describe(e[0]), e[2]])
	holder.queue_free()
	# What the quads miss (the shadow map of the whole scene, mesh formats,
	# second passes, Label3D text) is built when the scene itself is drawn:
	# part by part, a frame each, from high above the site so that nothing is
	# left outside the view to be built later, during the drive.
	for p in parts:
		p.visible = false
	cam.cull_mask = mask
	var overhead := _overhead_camera(scene, parts, mask)
	if overhead:
		overhead.current = true
	# The mirror's programs (another sun) are built with the parts, step by
	# step: in one frame of their own they took 2.6 s on a weak phone.
	var mirror := _mirror_begin(subviews, overhead) if overhead else []
	batch = 1 # the parts build what the quads did not: start again from one
	for i in parts.size():
		if is_instance_valid(parts[i]):
			parts[i].visible = true
		in_batch += 1
		if in_batch < batch and i < parts.size() - 1:
			continue
		progress.call(keys.size() + i, total)
		in_batch = 0
		var ts := Time.get_ticks_msec()
		await RenderingServer.frame_post_draw
		if not is_instance_valid(cam):
			return
		var took := Time.get_ticks_msec() - ts
		batch = mini(batch * 2, BATCH_MAX) if took < FAST_STEP_MS else 1
		if took > 250:
			print("WARM part %s %d ms" % [parts[i].name if is_instance_valid(parts[i]) else "?", took])
	_mirror_end(mirror)
	# One frame from the real camera before the page lifts.
	if overhead:
		cam.current = true
		overhead.queue_free()
	progress.call(total - 1, total)
	var ts := Time.get_ticks_msec()
	await RenderingServer.frame_post_draw
	if not is_instance_valid(cam):
		return
	if Time.get_ticks_msec() - ts > 250:
		print("WARM view %d ms" % (Time.get_ticks_msec() - ts))
	progress.call(total, total)
	for vp in subviews:
		if is_instance_valid(vp):
			vp.disable_3d = false
	print("WARM %d shaders in %d ms" % [keys.size(), Time.get_ticks_msec() - t0])


## A mirror (MirrorViews) sees the scene by a shadowless copy of the sun: to
## OpenGL another program of every material, built at the first reverse gear
## (0.75 s on a phone). The first mirror looks through the overhead camera
## while the parts come in; the other is alike. Returns what to put back.
static func _mirror_begin(subviews: Array[SubViewport], overhead: Camera3D) -> Array:
	for vp in subviews:
		if not is_instance_valid(vp):
			continue
		for c in vp.get_children():
			if c is Camera3D:
				var mcam: Camera3D = c
				var saved := [vp, mcam, vp.render_target_update_mode, mcam.projection, mcam.size,
						mcam.near, mcam.far, mcam.transform]
				mcam.projection = overhead.projection
				mcam.size = overhead.size
				mcam.near = overhead.near
				mcam.far = overhead.far
				mcam.global_transform = overhead.global_transform
				vp.disable_3d = false
				vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
				return saved
	return []


static func _mirror_end(saved: Array) -> void:
	if saved.is_empty() or not is_instance_valid(saved[0]) or not is_instance_valid(saved[1]):
		return
	var vp: SubViewport = saved[0]
	var mcam: Camera3D = saved[1]
	vp.render_target_update_mode = saved[2]
	vp.disable_3d = true # back on with the others when the page lifts
	mcam.projection = saved[3]
	mcam.size = saved[4]
	mcam.near = saved[5]
	mcam.far = saved[6]
	mcam.transform = saved[7]


## An orthographic camera over the middle of the scene's visible parts,
## looking straight down, wide enough for the whole site. Null when there is
## nothing to measure (the menu's turntable goes through the plain frame).
static func _overhead_camera(scene: Node, parts: Array[Node3D], mask: int) -> Camera3D:
	var bounds := AABB()
	var first := true
	for p in parts:
		if not is_instance_valid(p):
			continue
		var nodes: Array[Node] = [p]
		nodes.append_array(p.find_children("*", "VisualInstance3D", true, false))
		for n in nodes:
			var vi := n as VisualInstance3D
			if vi == null:
				continue
			var box := vi.global_transform * vi.get_aabb()
			if box.get_longest_axis_size() > BOUNDS_MAX_SIDE or box.size == Vector3.ZERO:
				continue
			bounds = box if first else bounds.merge(box)
			first = false
	if first or bounds.get_longest_axis_size() < 40.0:
		return null
	var c := bounds.get_center()
	var over := Camera3D.new()
	over.name = "WarmupOverhead"
	over.projection = Camera3D.PROJECTION_ORTHOGONAL
	over.size = maxf(OVERHEAD_SIZE, bounds.get_longest_axis_size() + 60.0)
	over.near = 1.0
	over.far = OVERHEAD_HEIGHT + 40.0
	over.cull_mask = mask
	over.position = Vector3(c.x, bounds.position.y + OVERHEAD_HEIGHT, c.z)
	over.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	scene.add_child(over)
	return over


## Distinct shaders: key -> [material, MultiMesh flags (1 instanced, 2 colours,
## 4 custom data; 0 = a plain mesh), a node with it].
static func _collect(n: Node, found: Dictionary) -> void:
	if n is GeometryInstance3D and n.visible:
		var multi := n is MultiMeshInstance3D
		var mm_flags := 0
		var mats: Array[Material] = []
		if n.material_override:
			mats.append(n.material_override)
		else:
			var mesh: Mesh = null
			if n is MeshInstance3D:
				mesh = n.mesh
			elif multi and n.multimesh:
				mesh = n.multimesh.mesh
			if mesh:
				for i in mesh.get_surface_count():
					var m: Material = n.get_surface_override_material(i) if n is MeshInstance3D else null
					if m == null:
						m = mesh.surface_get_material(i)
					if m:
						mats.append(m)
		if multi and n.multimesh:
			mm_flags = 1 | (2 if n.multimesh.use_colors else 0) | (4 if n.multimesh.use_custom_data else 0)
		for m in mats:
			var k := _key(m) + ("|mm%d" % mm_flags if mm_flags else "")
			if k != "" and not found.has(k):
				found[k] = [m, mm_flags, n.name]
	for c in n.get_children():
		_collect(c, found)


## The scene's visible 3D parts, its big groups (the course, the city) split.
static func _parts(n: Node, out: Array[Node3D], depth: int) -> void:
	for c in n.get_children():
		var c3 := c as Node3D
		if c3 == null or not c3.visible:
			continue
		# Only plain groups are opened up: a node with a script (the car, a
		# traffic light) may show and hide its own parts, so it goes whole.
		# The course and its surroundings are built once and never toggle
		# their children; whole, the course was one 3-4 s frame on a phone.
		var cls: String = c3.get_script().get_global_name() if c3.get_script() else ""
		# A plain group of dozens of small things (the signs) goes whole: a
		# frame each would be a frame wasted, they share a material or two.
		var count := c3.get_child_count()
		if depth < 2 and count > 6 and (cls in OPEN_GROUPS or (cls == "" and count <= 24)):
			_parts(c3, out, depth + 1)
		else:
			out.append(c3)


static func _find_subviews(n: Node, out: Array[SubViewport]) -> void:
	if n is SubViewport:
		out.append(n)
	for c in n.get_children():
		_find_subviews(c, out)


## What tells two materials' shaders apart: the shader itself, or for the
## built-in material the settings it generates its shader from.
static func _key(m: Material) -> String:
	if m is ShaderMaterial:
		return "s%d" % m.shader.get_rid().get_id() if m.shader else ""
	if m is BaseMaterial3D:
		var s := "b%d.%d.%d.%d.%d.%d.%d.%d.%d.%d" % [m.transparency, m.shading_mode, m.cull_mode, m.depth_draw_mode,
				m.diffuse_mode, m.specular_mode, m.blend_mode, m.texture_filter, m.billboard_mode,
				m.alpha_antialiasing_mode]
		for i in BaseMaterial3D.FLAG_MAX:
			s += "1" if m.get_flag(i) else "0"
		for i in BaseMaterial3D.FEATURE_MAX:
			s += "1" if m.get_feature(i) else "0"
		return s
	return ""


static func _describe(m: Material) -> String:
	if m is ShaderMaterial and m.shader:
		return "shader " + m.shader.resource_path.get_file()
	var b := m as BaseMaterial3D
	if b == null:
		return m.get_class()
	return "%s '%s' transp=%d shading=%d tex=%s normal=%s emis=%s" % [b.get_class(), b.resource_name, b.transparency,
			b.shading_mode, b.albedo_texture != null, b.normal_enabled, b.emission_enabled]
