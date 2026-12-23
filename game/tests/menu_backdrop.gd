extends Node
## The main menu's backdrop: the course seen by the menu's camera as if the
## showroom car stood on it (MainMenu.BACKDROP_*). Rendered wider than any
## screen (the menu shows the part its screen's shape needs, MainMenu
## _place_backdrop) and without the car; a preview with the car beside it.
## Needs a GPU (no --headless); run it on a phone:
##   <main scene> -- <out_dir> <shots.json> [scale]
## shots.json: [[name, x, z, car yaw (deg, 0 = facing -z), camera bearing (deg)], ...]
## scale < 1 renders small previews to choose from.

const W := 3264
const H := 960

var out_dir := "user://menu_backdrop"
var shots: Array = []
var scale := 1.0
var world: Node3D
var course: CourseBuilder
var car: Car
var vp: SubViewport
var cam: Camera3D
var idx := 0
var phase := 0
var wait := 0


func _ready() -> void:
	Loading.finish()
	var args := OS.get_cmdline_user_args()
	out_dir = args[0]
	shots = JSON.parse_string(FileAccess.get_file_as_string(args[1]))
	if args.size() > 2:
		scale = float(args[2])
	DirAccess.make_dir_recursive_absolute(out_dir)
	get_tree().root.disable_3d = true
	world = Node3D.new()
	add_child(world)
	EnvironmentSetup.create(world, 2)
	course = CourseBuilder.load_or_build(CourseData.get_default(), 2)
	world.add_child(course)
	car = Car.new()
	car.rest_pose = true
	world.add_child(car)
	car.configure("nexia2")
	car.freeze = true
	vp = SubViewport.new()
	vp.size = Vector2i(int(W * scale), int(H * scale))
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	cam = Camera3D.new()
	cam.fov = MainMenu.BACKDROP_FOV
	cam.far = 1400.0
	vp.add_child(cam)
	cam.current = true


func _process(_delta: float) -> void:
	wait += 1
	if wait < 25:
		return
	wait = 0
	if idx >= shots.size():
		print("BACKDROP done")
		get_tree().quit(0)
		return
	var s: Array = shots[idx]
	if phase == 0:
		var spot := course.spawn_transform(Vector2(s[1], s[2]), float(s[3]))
		car.teleport(spot, false)
		car.freeze = true
		var view := MainMenu.backdrop_view(spot.origin, float(s[4]))
		cam.global_transform = view
		car.visible = false
		phase = 1
		return
	var img := vp.get_texture().get_image()
	var name_: String = s[0] + ("_bg" if phase == 1 else "_car")
	img.save_png(out_dir.path_join(name_ + ".png"))
	print("BACKDROP %s %dx%d" % [name_, img.get_width(), img.get_height()])
	if phase == 1:
		car.visible = true
		phase = 2
	else:
		phase = 0
		idx += 1
