class_name ExIntersection
extends Exercise
## №3 regulated intersection (one pass; the route has four: straight,
## straight, left, right). On red/yellow stop no more than 1 m before the STOP
## line; enter only on green; clear the junction within 30 s of green.
##   penalties: 24 (entered on a prohibiting signal / front over the STOP line
##              on red), 4 (stopped > 1 m before the line), 9 (> 30 s to pass
##              on green). Indicators are checked by the director's turn list.

## When the light leaves green the driver may go on if a normal stop before
## the line is no longer possible (SDA: no emergency braking on amber):
## reaction time and a firm but ordinary deceleration.
const REACTION_S := 0.8
const STOP_DECEL := 3.0

var line: Dictionary
var travel := Vector2.ZERO
## What counts as standing still (shared with the other exercises).
var watch := StopWatch.new()
var approach := "N"
var box := PackedVector2Array()
var entered := false
var stop_gap := -1.0
var green_since := -1.0
var green_flagged := false
var red_flagged := false
var gap_judged := false
var _was_go := true
## The light changed when the car could no longer stop: crossing is allowed
## until the car comes to rest.
var _late_amber := false


func _on_begin() -> void:
	line = def["stop_line"]
	approach = str(def["approach"])
	box = CourseData.poly(def["box"])
	var dirs := {"N": 180.0, "S": 0.0, "W": -90.0, "E": 90.0}
	travel = CourseData.forward2(dirs[approach])
	highlight = [line]
	_update_hint()


func _update_hint() -> void:
	var go := director.traffic_go(approach)
	var turn := str(def["turn"])
	if go:
		set_hint("hint.light_green_" + turn)
	else:
		set_hint("hint.light_red")


func _tick(dt: float, p: CarProbe) -> void:
	watch.update(dt, p)
	var go := director.traffic_go(approach)
	_update_hint()
	var front_past := Geo.past(line, travel, p.front)
	if not entered:
		if _was_go and not go:
			var v := maxf(p.speed, 0.0)
			_late_amber = -front_past < v * REACTION_S + v * v / (2.0 * STOP_DECEL)
		elif go or watch.standing:
			_late_amber = false
		_was_go = go
		# Time on green counts from the moment the car is waiting at (or
		# arriving at) the line while the light allows passage.
		if go and front_past > -15.0:
			if green_since < 0.0:
				green_since = director.exam_time
		elif not go:
			green_since = -1.0
		# The stop nearest the line counts: pulling up closer after a first
		# stop further back is allowed, and so is a stop further back after it.
		if not go and watch.just_stopped:
			var gap := -Geo.past(line, travel, watch.front)
			if gap >= 0.0 and gap < 6.0 and (stop_gap < 0.0 or gap < stop_gap):
				stop_gap = gap
		if front_past > 0.0 and not gap_judged:
			gap_judged = true
			if stop_gap > float(def.get("max_gap", 1.0)):
				penalize(4, "stopped %.2f m before the line" % stop_gap)
		if front_past > 0.0:
			if not go and not red_flagged and not _late_amber:
				red_flagged = true
				penalize(24)
			entered = true
	if green_since >= 0.0 and not green_flagged:
		if director.exam_time - green_since > float(def.get("green_time_limit", 30.0)):
			green_flagged = true
			penalize(9)
	# Done once the car has left the junction box on the far side.
	if entered and not Geometry2D.is_point_in_polygon(p.rear, box) and front_past > 8.0:
		performed = true
		finish()


func passed_without_finish() -> void:
	performed = true
	finish()
