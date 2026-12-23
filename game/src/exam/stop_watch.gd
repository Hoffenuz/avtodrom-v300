class_name StopWatch
extends RefCounted
## When the car really stands still, and for how long.
##
## Every exercise that judges a stop (the STOP line, the ramp, the traffic
## light) asked the question its own way, from the raw speed: a car creeping
## through zero counted as a stop, while a car that stood still with its
## wheels twitching, or a hair outside a narrow window, did not. Both ways the
## judgement was wrong, and the penalties for "did not stop" are the heavy ones
## (№11 20 points, №25 50), so this is one place with one answer:
##
##   * a stop counts once the car has been at rest for STABLE seconds —
##     a crawl up to the line is not a stop;
##   * it lasts until the car is clearly moving again (MOVE_SPEED) or has
##     drifted CREEP metres from where it came to rest — a car held on the
##     brake with the engine shaking it is still standing;
##   * [member held] counts from the moment it came to rest, not from the
##     moment this class believed it;
##   * [member total_held] adds up the stops, so pulling up closer to the line
##     after a first stop does not throw the waiting away.

## Below this ground speed (m/s) the car is at rest. A stationary car on the
## physics engine still reports a few cm/s.
const REST_SPEED := 0.14
## Above this it is moving again (hysteresis: noise around REST_SPEED must not
## chop one stop into several).
const MOVE_SPEED := 0.45
## Seconds at rest before a stop counts.
const STABLE := 0.3
## How far the car may drift while "standing" (m). Small enough that a crawl
## cannot earn the three seconds a stop needs: at 0.1 m/s the drift is used up
## in 2.5 s, and a car that is really stopped does not move 25 cm.
const CREEP := 0.25

## The car is standing (a confirmed stop).
var standing := false
## Seconds of the current stop, or of the last one when moving.
var held := 0.0
## Seconds of every stop so far (see [method forget]).
var total_held := 0.0
## Where the car came to rest.
var pos := Vector2.ZERO
## Heading point of the body front when it came to rest (the exercises measure
## their gap to a line from this, not from where the car drifted to).
var front := Vector2.ZERO
var count := 0
## Set for the one tick on which the stop was confirmed / left.
var just_stopped := false
var just_moved := false

var _rest_t := 0.0


func update(dt: float, p: CarProbe) -> void:
	just_stopped = false
	just_moved = false
	var v := absf(p.speed_kmh) / 3.6
	if standing:
		held += dt
		total_held += dt
		if v > MOVE_SPEED or pos.distance_to(p.pos) > CREEP:
			standing = false
			just_moved = true
			_rest_t = 0.0
		return
	if v >= REST_SPEED:
		_rest_t = 0.0
		return
	_rest_t += dt
	if _rest_t < STABLE:
		return
	standing = true
	just_stopped = true
	count += 1
	held = _rest_t
	total_held += _rest_t
	pos = p.pos
	front = p.front


## Drops the waiting counted so far (a new stretch of road, a new stop).
func forget() -> void:
	standing = false
	held = 0.0
	total_held = 0.0
	count = 0
	_rest_t = 0.0
