extends RefCounted

# Shared layout of the Mycelial Shelf, read by the sculpt and build tools so the
# ground and the props agree. World metres, Ash Basin scene space (-z is north).
#
#   Zone A  Ash Basin transition  west of the dwelling, natural ground (~10 m)
#   Zone B  Bio-Lume trail        winds west along the north wall, 10.4 -> 14 m
#   Zone C  Cremini clearing      a shallow bowl against the north wall and the
#                                 ravine, floor 13.7 m, rim 14.9 m, open east

# Trail centre line, east to west, with its tread height.
const TRAIL := [
	Vector3(27.0, 10.0, -46.5),
	Vector3(19.0, 10.1, -48.3),
	Vector3(11.0, 10.4, -48.8),
	Vector3(4.0, 11.0, -47.6),
	Vector3(-3.0, 11.8, -46.2),
	Vector3(-8.5, 12.5, -45.0),
	Vector3(-12.5, 13.3, -44.4),
	Vector3(-16.2, 14.0, -43.9),
]
# Where the trail starts reshaping the ground: Zone A before this is untouched.
const TRAIL_SCULPT_FROM := 1

# The ravine's invisible barrier runs about 3 m west of the rim (its face is at
# x = -32.5 here), so the whole bowl stays walkable.
const CLEARING := Vector2(-23.0, -44.0)
const FLOOR_HEIGHT := 13.7
const FLOOR_RADIUS := 4.0
const RIM_HEIGHT := 14.9
const RIM_RADIUS := 6.5
## Direction of the entrance gap in the rim (toward the trail end).
const ENTRANCE := Vector2(1.0, 0.0)
const ENTRANCE_HALF_ANGLE := 38.0


static func trail_point(i: int) -> Vector2:
	var p: Vector3 = TRAIL[i]
	return Vector2(p.x, p.z)


## Nearest point on the trail: [distance, tread height, metres along, direction].
static func nearest_on_trail(p: Vector2, from_index := 0) -> Array:
	var best := [INF, 0.0, 0.0, Vector2.RIGHT]
	var along := 0.0
	for i in range(from_index, TRAIL.size() - 1):
		var a := trail_point(i)
		var b := trail_point(i + 1)
		var ab := b - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var d := p.distance_to(a + ab * t)
		if d < best[0]:
			var ha: float = TRAIL[i].y
			var hb: float = TRAIL[i + 1].y
			best = [d, lerpf(ha, hb, smoothstep(0.0, 1.0, t)), along + ab.length() * t, ab.normalized()]
		along += ab.length()
	return best


static func trail_length() -> float:
	var total := 0.0
	for i in TRAIL.size() - 1:
		total += trail_point(i).distance_to(trail_point(i + 1))
	return total


## A point and direction a given distance along the trail.
static func along_trail(metres: float) -> Array:
	var left := metres
	for i in TRAIL.size() - 1:
		var a := trail_point(i)
		var b := trail_point(i + 1)
		var seg := a.distance_to(b)
		if left <= seg or i == TRAIL.size() - 2:
			var t := clampf(left / seg, 0.0, 1.0)
			return [a.lerp(b, t), (b - a).normalized(), lerpf(TRAIL[i].y, TRAIL[i + 1].y, smoothstep(0.0, 1.0, t))]
		left -= seg
	return [trail_point(TRAIL.size() - 1), Vector2.LEFT, TRAIL[TRAIL.size() - 1].y]


## How far the rim sits from the centre in a direction: a ragged outline, not a
## circle. A multiplier around 1.
static func rim_scale(direction: Vector2) -> float:
	var a := direction.angle()
	return 1.0 + 0.10 * sin(a * 3.0 + 0.7) + 0.06 * sin(a * 5.0 + 2.1) + 0.04 * sin(a * 9.0 + 0.3)


## Rim height in a direction from the clearing centre: lower across the entrance.
static func rim_height(direction: Vector2) -> float:
	var angle := rad_to_deg(absf(direction.normalized().angle_to(ENTRANCE.normalized())))
	var gap := 1.0 - smoothstep(ENTRANCE_HALF_ANGLE * 0.55, ENTRANCE_HALF_ANGLE, angle)
	return lerpf(RIM_HEIGHT, FLOOR_HEIGHT + 0.3, gap)
