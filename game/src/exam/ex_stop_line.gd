class_name ExStopLine
extends Exercise
## №2 pedestrian crossing and №8 railway crossing: stop no more than 1 m
## before the STOP line without touching it, wait at least 3 s, drive on.
##   penalties: 4 (stopped > 1 m before the line), 11 (did not stop / ran
##              over the line), 12 (moved off before 3 s),
##              25 (railway crossed without stopping)
##
## What counts as a stop is StopWatch's business. This exercise keeps the
## record of the approach — every stop it saw, the nearest one to the line,
## and how long the car stood altogether — and judges it once, when the car
## takes its front over the line. A stop further back than 1 m is a stop:
## it costs the 5 points of №4, never the 20 of "did not stop" (№11), which
## is what the driver used to be given for stopping a couple of metres short
## and then driving on.

## Stops this far before the line (m) belong to the crossing. Further back
## the car is in the previous exercise, or waiting in a queue.
const APPROACH := 12.0
## A stop with the front this far past the line is still "stopped at the
## line" (over it, which is №11), not a stop somewhere beyond the crossing.
const OVERSHOOT := 2.5
## The car has driven on once its front is this far past the line (m).
const CLEARED := 0.3

var line: Dictionary
var travel := Vector2.ZERO
var max_gap := 1.0
var min_wait := 3.0
var railway := false
var watch := StopWatch.new()
## Gap (m) of the stop nearest the line; < 0: the car never stopped on the
## approach.
var near_gap := -1.0
## Seconds the car stood on the approach, over all of its stops there.
var held := 0.0
## The car came to rest with its front over the line.
var over_line := false
var judged := false
## The car has driven since the exercise began: where it was standing when
## that happened (the start line, a queue) is not a stop for this crossing.
## Measured as distance, not speed — a learner who crawls up to the crossing
## has still driven there.
var _moved := false
var _travelled0 := -1.0


func _on_begin() -> void:
	line = def["stop_line"]
	travel = CourseData.forward2(float(def["heading"]))
	max_gap = float(def.get("max_gap", 1.0))
	min_wait = float(def.get("min_wait", 3.0))
	railway = def.get("skip_penalty", "") == "railway"
	highlight = [line]
	set_hint("hint.stopline")


func _tick(dt: float, p: CarProbe) -> void:
	watch.update(dt, p)
	if _travelled0 < 0.0:
		_travelled0 = p.travelled
		_moved = absf(p.speed) > 0.5 # already driving when the crossing came up
	if p.travelled - _travelled0 > 2.0:
		_moved = true
	var front_past := Geo.past(line, travel, p.front)
	# Gone: the front is past the line and the car is rolling again.
	if front_past > CLEARED and not watch.standing:
		_judge()
		finish()
		return
	if front_past < -APPROACH or front_past > OVERSHOOT or not _moved:
		return
	if not Geo.within_span(line, p.front, 2.5):
		return # alongside the line, not on the crossing
	if watch.standing:
		held += dt
	if watch.just_stopped:
		# Measured where the car came to rest, not where it has crept to.
		var gap := -Geo.past(line, travel, watch.front)
		if gap < 0.0:
			over_line = true
		elif near_gap < 0.0 or gap < near_gap:
			near_gap = gap
	_approach_hint()


## What the learner should do now (practice mode shows it on the card).
func _approach_hint() -> void:
	if not watch.standing:
		set_hint("hint.stopline")
		return
	if near_gap > max_gap and not over_line:
		set_hint("hint.stop_closer")
		return
	if held < min_wait:
		set_hint("hint.wait3", [int(ceil(min_wait - held))])
		return
	set_hint("hint.go")
	if not over_line and near_gap >= 0.0 and near_gap <= max_gap:
		milestone("done.hold")


func _judge() -> void:
	if judged:
		return
	judged = true
	performed = true
	if near_gap < 0.0:
		# Nothing that counts as a stop anywhere on the approach.
		penalize(25 if railway else 11)
		return
	if over_line and near_gap > max_gap:
		# The only stop near the line was over it.
		penalize(11)
		return
	if near_gap > max_gap:
		penalize(4, "stopped %.2f m before the line" % near_gap)
	if held < min_wait:
		penalize(12, "waited %.1f s" % held)


func passed_without_finish() -> void:
	_judge()
	finish()
