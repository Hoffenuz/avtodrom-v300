class_name ExHill
extends Exercise
## №10 "Estakada" (hill start). Stop on the ramp with the whole car between
## the fixation line and the STOP line, hold, then move off forwards within
## 30 s without rolling back more than 0.3 m.
##   penalties: 11 (front over the STOP line when stopping), 4 (stopped short
##              of the zone), 12 (moved off before 3 s), 13 (not moving within
##              30 s), 14 (rolled back > 0.3 m), 27 (no stop at all)
##
## A stop is a stop wherever on the ramp the car made it (StopWatch): standing
## with the front over the line costs the 20 points of №11, standing short of
## the fixation line the 5 of №4 — not the 100 of "the exercise was not
## performed", which is what a stop a little past the line used to be given.

## A stop with the front up to this far past the STOP line is still this
## exercise's stop (over the line: №11).
const OVERSHOOT := 3.0
## Moving off: the car has gone this far forwards from where it stood (m).
const PULLED_AWAY := 0.6

var stop_line: Dictionary
var fix_line: Dictionary
var travel := Vector2.ZERO
var watch := StopWatch.new()
var stop_pos := Vector2.ZERO
## Seconds the car stood on the ramp, over all of its stops there.
var held := 0.0
var stopped_once := false
var rollback_flagged := false
var wait_flagged := false
var zone_checked := false
var max_rollback := 0.0
var min_wait := 3.0


func _on_begin() -> void:
	stop_line = def["stop_line"]
	fix_line = def["fixation_line"]
	travel = CourseData.forward2(float(def["heading"]))
	min_wait = float(def.get("min_wait", 3.0))
	highlight = [stop_line]
	set_hint("hint.hill_stop")


func _tick(dt: float, p: CarProbe) -> void:
	watch.update(dt, p)
	var front_past := Geo.past(stop_line, travel, p.front)
	var rear_past_fix := Geo.past(fix_line, travel, p.rear)
	var on_ramp := rear_past_fix > -10.0 and front_past < OVERSHOOT
	if not on_ramp and not stopped_once:
		return
	if watch.just_stopped and on_ramp:
		stopped_once = true
		stop_pos = watch.pos
		max_rollback = 0.0
		if not zone_checked:
			# Where the car came to rest decides the place; later stops on the
			# ramp (a driver who edges up to the line) are not judged again.
			zone_checked = true
			var front_at_rest := Geo.past(stop_line, travel, watch.front)
			if front_at_rest > 0.0:
				penalize(11, "front %.2f m over" % front_at_rest)
			elif rear_past_fix < 0.0:
				penalize(4, "rear %.2f m short of the fixation line" % -rear_past_fix)
	if not stopped_once:
		return
	if watch.standing:
		held += dt
	var along := (p.pos - stop_pos).dot(travel)
	max_rollback = maxf(max_rollback, -along)
	if max_rollback > float(def.get("max_rollback", 0.3)) and not rollback_flagged:
		rollback_flagged = true
		penalize(14)
	if held > float(def.get("max_wait", 30.0)) and not wait_flagged:
		wait_flagged = true
		penalize(13)
	if held < min_wait:
		set_hint("hint.hold_3s", [int(ceil(min_wait - held))])
	else:
		set_hint("hint.hill_go")
		if not rollback_flagged:
			milestone("done.hold")
	# Moving off: counted once the car has gone forwards past its stop point.
	if along > PULLED_AWAY:
		performed = true
		if held < min_wait:
			penalize(12, "waited %.1f s" % held)
		finish()


func passed_without_finish() -> void:
	if not stopped_once:
		penalize(27, "hill")
	finish()
