class_name Minimap
extends Control
## Heading-up map around the car: grass islands, exercise pads, the exam
## route ahead and the next exercise.
##
## Three layers, each drawn rarely and only moved every frame: the ground
## (once), the route (every couple of metres) and the car (once). Every
## draw_colored_polygon() call makes its own GPU buffers: redrawing the whole
## map each frame made and freed about a hundred of them, sixty times a second.

## The route layer is drawn again each time the car has gone this far (m).
const ROUTE_STEP := 2.0
const ROUTE_AHEAD := 120.0

var data: CourseData
var car: Car
var director: ExamDirector
var metres_per_px := 0.28
var _islands: Array[PackedVector2Array] = []
var _pads: Array[PackedVector2Array] = []
var _ground := _layer(_draw_ground)
var _route := _layer(_draw_route)
var _car_mark := _layer(_draw_car)
var _route_key := ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	# The HUD sizes the map to the space it has; a larger minimum would override that.
	custom_minimum_size = Vector2(120, 120)
	for l in [_ground, _route, _car_mark]:
		add_child(l)


func _layer(drawer: Callable) -> Node2D:
	var n := Node2D.new()
	# Placed every frame from the car's interpolated position: 2D physics
	# interpolation on top of that would make it lag behind.
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	n.draw.connect(drawer)
	return n


func setup(p_data: CourseData, p_car: Car, p_director: ExamDirector) -> void:
	data = p_data
	car = p_car
	director = p_director
	for isl in data.islands:
		_islands.append(isl)
	for p in data.pads:
		_pads.append(p)
	_ground.queue_redraw()


func _process(_delta: float) -> void:
	if car == null or data == null or not is_visible_in_tree():
		return
	var xf := car.get_global_transform_interpolated()
	var f3 := -xf.basis.z
	var heading := atan2(f3.x, -f3.z) # 0 = facing -Z
	var k := 1.0 / metres_per_px
	var centre := size * Vector2(0.5, 0.62)
	# World -> map: translate to the car, rotate heading-up, scale.
	var t := Transform2D(-heading, Vector2.ZERO).scaled(Vector2(k, k))
	t = Transform2D(0, centre) * t * Transform2D(0, -Vector2(xf.origin.x, xf.origin.z))
	_ground.transform = t
	_route.transform = t
	_car_mark.position = centre
	var key := ""
	if director and Session.route_visible():
		var ex := director.upcoming_exercise()
		key = "%d|%s" % [floori(director.tracker.s / ROUTE_STEP), ex.id if ex else ""]
	if key != _route_key:
		_route_key = key
		_route.queue_redraw()


func _draw() -> void:
	draw_style_box(UITheme.box(Color(0.12, 0.14, 0.16, 0.85), 22, 1, UITheme.LINE, 0), Rect2(Vector2.ZERO, size))


func _draw_ground() -> void:
	if data == null:
		return
	_ground.draw_colored_polygon(data.fence, Color(0.24, 0.26, 0.29))
	for p in _pads:
		_ground.draw_colored_polygon(p, Color(0.42, 0.44, 0.46))
	for isl in _islands:
		_ground.draw_colored_polygon(isl, Color(0.2, 0.42, 0.22))


func _draw_route() -> void:
	if data == null or director == null or not Session.route_visible():
		return
	var s := director.tracker.s
	var pts := PackedVector2Array()
	for i in range(data.route_index(s), data.route_index(s + ROUTE_AHEAD) + 1):
		pts.append(data.route[i])
	if pts.size() > 1:
		_route.draw_polyline(pts, Color(0.35, 0.65, 1.0, 0.9), 1.6 * metres_per_px * 3.0, true)
	var ex := director.upcoming_exercise()
	if ex:
		_route.draw_circle(data.route_point(ex.s0), 2.2, UITheme.CAUTION)


## The car, always pointing up.
func _draw_car() -> void:
	var tri := PackedVector2Array([Vector2(0, -12), Vector2(8, 9), Vector2(-8, 9)])
	_car_mark.draw_colored_polygon(tri, UITheme.TEXT)
	_car_mark.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(0, 0, 0, 0.6), 2.0, true)
