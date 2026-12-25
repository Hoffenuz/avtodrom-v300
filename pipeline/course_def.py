"""
Avtodrom course definition -> game/data/course.json (+ surface/edge grids).

The geometry comes from the official Tashkent exam-centre scheme
(reference/scheme_landscape.jpg, 12 px = 1 m). Grass islands and concrete
pads are traced automatically (extract_layout.py); everything with a rule
attached to it — stop lines, start/finish, fixation lines, the route, the
exercise zones, signs and traffic lights — is authored here in scheme pixel
coordinates so it can be checked against the picture (--debug renders an
overlay to reference/debug_course.png).

World frame (metres): X = scheme right, Z = scheme down, Y up; origin at the
centre of the fence rectangle. A heading/yaw of 0 faces -Z (scheme "up").

    python pipeline/course_def.py [--debug]
    python pipeline/course_def.py --truck   # -> course_truck.json: the route of the
                                            # truck categories (first 90° corridor)
"""
import json
import math
import sys
from pathlib import Path

import cv2
import numpy as np
import shapely
from shapely.geometry import LineString, Point, Polygon, box
from shapely.ops import unary_union

sys.path.insert(0, str(Path(__file__).resolve().parent))
from extract_layout import CX, CY, FENCE_PX, PX_PER_M, ROOT  # noqa: E402

LAYOUT = ROOT / "game" / "data" / "layout_auto.json"
# --truck: the same avtodrom, with the exam route of the truck categories (BC),
# which takes the trucks' 90° corridor; only the route, the exercises and the
# turn checks differ, written to course_truck.json (no grids, no overlay).
TRUCK = "--truck" in sys.argv
OUT = ROOT / "game" / "data" / ("course_truck.json" if TRUCK else "course.json")
GRID_DIR = ROOT / "game" / "data"
SCHEME = ROOT / "reference" / "scheme_landscape.jpg"

S = PX_PER_M
CAR_HALF_WIDTH_M = 0.85


# ----------------------------------------------------------------------------- helpers
def w(x, y):
    """Scheme pixel -> world metres [X, Z]."""
    return [round((x - CX) / S, 3), round((y - CY) / S, 3)]


def wl(pts):
    return [w(x, y) for x, y in pts]


def px_of(p):
    return ((p[0] * S) + CX, (p[1] * S) + CY)


def yaw_of(dx, dz):
    """Yaw (deg) of a direction in world X/Z (0 = facing -Z)."""
    return round(math.degrees(math.atan2(-dx, -dz)), 2)


HEAD = {"N": 0.0, "W": 90.0, "S": 180.0, "E": -90.0}


def seg(p0, p1):
    return {"a": w(*p0), "b": w(*p1)}


# ----------------------------------------------------------------------------- layout
layout = json.loads(LAYOUT.read_text(encoding="utf-8"))

# The scheme draws signs, plates and the estakada piers on top of the kerbs, so the
# traced outlines keep a few dents (V notches, waists) and bumps (a kerb bulging
# round an icon) there. Each fix is a point next to the defect: the dent is filled
# by a 2 m closing, the bump shaved by a 2 m opening, and only the part touching
# that point changes. The kerb corners at the pads are left alone.
DENT_FIX_PX = [(1795, 1014), (1849, 1003), (676, 987), (1230, 542), (1521, 520), (1969, 497),
               (1220, 455), (1862, 417), (750, 197), (559, 197), (943, 315)]
BUMP_FIX_PX = [(710, 1001), (685, 715), (1266, 994), (1220, 566), (945, 339), (940, 298),
               (1869, 411), (1855, 411)]
# Where an outline must be convex (a rounded island nose, the two thin gore islands
# necked by their signs, a straight kerb under a pier or a sign plate) the part inside the box is replaced by its convex hull.
HULL_BOX_PX = [(1738, 960, 1790, 1008), (1778, 1004, 1835, 1026), (240, 545, 300, 590), (490, 540, 560, 590), (915, 290, 962, 345), (735, 188, 765, 215), (545, 188, 575, 215), (1848, 405, 1876, 432)]
# The box island's grass runs on under the two direction signs at its NE corner,
# but the tracer splits it there: the islands this patch touches become one, with
# the straight top kerb and the rounded corner of the scheme.
ISLAND_JOIN_PX = [[(1700, 655), (1755, 655), (1766, 658), (1774, 665), (1779, 675), (1781, 686), (1700, 686)]]
# Behind each parallel-parking pocket the kerb steps down to the road and runs
# straight under the P sign and its plates: (x0, y0, x1, y1) is island, below y1 is road.
KERB_STEP_BOX_PX = [(1480, 495, 1550, 531), (1725, 495, 1800, 528), (1975, 495, 2030, 528)]
# Straight kerb faces where the tracer followed sign icons past the kerb.
ISLAND_CUT_PX = [(1781.8, 995, 1853.3, 1012.5), (2025, 488, 2045, 530), (1110, 470, 1129, 520), (1229, 533, 1262, 580),
                 [(1150, 680), (1137, 700), (1132, 720), (1131, 800), (1110, 800), (1110, 680)]]
# The two 90° corridors off the left road. The first (upper pad, middle leg
# 7.3 m as drawn) is the trucks' one (plate 7.4.1); the second (lower pad) is
# the cars' (7.4.3) and the exam route's: the scheme draws its leg 4.9 m, at
# the centre it is 4.7 m, a little narrower (west kerb kept, the east island grows
# over the rest).
T90_CAR_LEG_X = (538.0, 538.0 + 4.7 * 12)  # px: west kerb, new east kerb
# The leg's east strip, from below the exit corner's curve down to the road
# (it stopped 4 m short, and the kerb jogged 0.8 m there).
T90_CAR_STRIP_PX = (T90_CAR_LEG_X[1], 425.0, 612.0, 551.9)
T90_TRUCK_LEG_X = (377.6, 465.2)  # the trucks' leg (upper pad), as drawn
# The car box (pad 5): the scheme's bay is 4.46 m wide and 7.0 m deep, roomy
# enough to reverse in without aiming. It is 3.6 m x 6.0 m now: the grass
# grows in from both sides and from the back (as traced: back kerb x 1590.1,
# side kerbs y 744.1 / 797.5, the stem's kerb x 1674.1 at the mouth).
_BOX_SIDE_IN = (4.455 - 3.6) / 2 * 12
_BOX_BACK_IN = (6.996 - 6.0) * 12
BOX_NARROW_PX = [(1584.0, 739.0, 1674.05, 744.09 + _BOX_SIDE_IN),
                 (1584.0, 797.55 - _BOX_SIDE_IN, 1674.05, 803.0),
                 (1584.0, 739.0, 1590.1 + _BOX_BACK_IN, 803.0)]
ISLAND_FILL_PX = [T90_CAR_STRIP_PX, *BOX_NARROW_PX,
                  [(1782, 1044.4), (1792, 1049), (1805, 1051), (1826, 1051.3), (1826, 1030), (1782, 1030)],
                  [(683, 725), (683, 703), (690, 691), (702, 682), (718, 675), (740, 667), (760, 662), (760, 725)],
                  (990, 452, 1015, 528), (1129, 470, 1150, 520), (1200, 530, 1229, 572),
                  [(1150, 680), (1137, 700), (1132, 720), (1131, 800), (1165, 800), (1165, 680)],
                  # The car box (pad 5): square inner corner of its bay, straight kerb
                  # along the next stem where the P icon dented it.
                  (1640, 734, 1674.4, 744.3), (1777, 734, 1781.2, 772),
                  # West approach of the intersection: the kerb on the right runs
                  # straight up to the corner (the traffic-light icon dented it).
                  [(846, 661.5), (950, 661.5), (960, 663), (968, 666.5), (976, 671.5), (976, 700), (846, 700)]]
# Parallel-parking pockets (outer box). The concrete inside is authored as
# pocket_px(); the island around it is squared into a kerb U with an open mouth.
POCKETS_PX = [(1335, 497, 1480, 530), (1590, 497, 1725, 530), (1840, 497, 1975, 530)]
# The trucks' parking pocket: the long recess in the finish-road island (south
# side of the eastbound finish road), signed 5.15 + 7.6.1 + 7.4.1 on the
# scheme. (x0, road edge y, x1, kerb y): its kerb is on the south.
TRUCK_POCKET_PX = (1216, 411, 1477, 457.7)
POCKET_ROW_PX = (1229.4, 2024.6, 530)  # x from the intersection corner to the hatched end, kerb y


def _zone(r):
    return box(*r) if len(r) == 4 else Polygon(r)


def pocket_px(x0, y0, x1, y1):
    return box(x0 + 4, y0 + 3, x1 - 4, y1)

FIX_R_PX = 2.0 * S


def _parts(g):
    return list(g.geoms) if hasattr(g, "geoms") else ([g] if not g.is_empty else [])


def _near_fix(part, points):
    """A small piece (under 4 m2) lying next to one of the fix points."""
    return part.area < 4.0 * S * S and any(part.distance(Point(q)) < 1.5 * S for q in points)


def _axis_edge(a, b):
    d = np.abs(np.array(b) - np.array(a))
    return np.hypot(*d) >= 1.0 * S and min(d) <= 0.02 * max(d)


def _round_chamfers(pts, keep_out, iters=3, keep_axis=False):
    """Corner-cutting on the shallow bends (4-60 deg) the tracer leaves as facets;
    sharp corners and vertices next to a pad keep their place (and with
    keep_axis, every vertex at the end of a straight axis-parallel kerb, so the
    scheme's 45 deg chamfers between two of them stay chamfers)."""
    for _ in range(iters):
        out = []
        n = len(pts)
        for i in range(n):
            a, b, c = np.array(pts[i - 1]), np.array(pts[i]), np.array(pts[(i + 1) % n])
            u, v = b - a, c - b
            lu, lv = np.linalg.norm(u), np.linalg.norm(v)
            if lu < 1e-6 or lv < 1e-6:
                continue
            ang = math.degrees(math.acos(np.clip(u @ v / lu / lv, -1, 1)))
            if keep_axis and (_axis_edge(a, b) or _axis_edge(b, c)):
                out.append(tuple(b))
            elif 4 < ang < 60 and keep_out.distance(Point(b)) > 0.5 * S:
                out.append(tuple(b - u / lu * min(0.25 * lu, 1.5 * S)))
                out.append(tuple(b + v / lv * min(0.25 * lv, 1.5 * S)))
            else:
                out.append(tuple(b))
        pts = out
    return pts


SNAP_DEG = 6.0
SNAP_MIN_LEN_PX = 2.5 * S


def regularize(poly_px, square_corners, near=None):
    """The scheme is a slightly skewed render, so traced kerbs and pads that are
    straight on the ground run up to ~2 deg off the site axes. Every straight
    edge (>= 2.5 m) within 6 deg of an axis is snapped onto it, and a short
    chamfer (< 1.2 m) between two snapped perpendicular edges becomes a square
    corner: always for pads, and for islands only next to a pad (`near`)."""
    g = poly_px.simplify(0.1 * S)
    v = [np.array(c, float) for c in list(g.exterior.coords)[:-1]]
    n = len(v)
    # Runs of consecutive edges all within SNAP_DEG of the same axis (a straight
    # kerb the tracer split into pieces) snap together onto one line.
    cand = []
    for i in range(n):
        d = v[(i + 1) % n] - v[i]
        ang = math.degrees(math.atan2(d[1], d[0])) % 180
        cand.append("h" if min(ang, 180 - ang) <= SNAP_DEG else ("v" if abs(ang - 90) <= SNAP_DEG else None))
    axis = [None] * n  # per edge: ("h", y) or ("v", x)
    start = next((i for i in range(n) if cand[i] != cand[i - 1]), 0)
    i = 0
    while i < n:
        k0 = (start + i) % n
        run = [k0]
        while i + len(run) < n and cand[(start + i + len(run)) % n] == cand[k0]:
            run.append((start + i + len(run)) % n)
        i += len(run)
        if cand[k0] is None:
            continue
        c = 1 if cand[k0] == "h" else 0
        lens = [float(np.hypot(*(v[(e + 1) % n] - v[e]))) for e in run]
        if sum(lens) < SNAP_MIN_LEN_PX:
            continue
        val = sum(L * (v[e][c] + v[(e + 1) % n][c]) / 2 for L, e in zip(lens, run)) / sum(lens)
        for e in run:
            axis[e] = (cand[k0], val)
    out = []
    for j in range(n):
        xs = [ax[1] for ax in (axis[j - 1], axis[j]) if ax and ax[0] == "v"]
        ys = [ax[1] for ax in (axis[j - 1], axis[j]) if ax and ax[0] == "h"]
        out.append(np.array([np.mean(xs) if xs else v[j][0], np.mean(ys) if ys else v[j][1]]))
    # square the short chamfers between perpendicular snapped edges
    for j in range(n):
        if axis[j] is not None:
            continue
        pa, pb = axis[j - 1], axis[(j + 1) % n]
        if not pa or not pb or pa[0] == pb[0]:
            continue
        if np.hypot(*(out[(j + 1) % n] - out[j])) > 1.2 * S:
            continue
        corner = np.array([pa[1] if pa[0] == "v" else pb[1], pa[1] if pa[0] == "h" else pb[1]])
        if not square_corners and (near is None or near.distance(Point(corner)) > 0.8 * S):
            continue
        out[j] = corner
        out[(j + 1) % n] = corner
    q = Polygon([tuple(c) for c in out]).buffer(0)
    return max(_parts(q), key=lambda g2: g2.area)


def join_islands(polys_px):
    for patch in ISLAND_JOIN_PX:
        bridge = Polygon(patch)
        hit = [p for p in polys_px if p.intersects(bridge)]
        polys_px = [p for p in polys_px if p not in hit] + [unary_union(hit + [bridge])]
    return polys_px


def clean_island(P, pads_px):
    closed = P.buffer(FIX_R_PX, join_style=1).buffer(-FIX_R_PX, join_style=1)
    add = [c for c in _parts(closed.difference(P)) if _near_fix(c, DENT_FIX_PX)]
    P = unary_union([P] + add)
    opened = P.buffer(-FIX_R_PX, join_style=1).buffer(FIX_R_PX, join_style=1)
    cut = [c for c in _parts(P.difference(opened)) if _near_fix(c, BUMP_FIX_PX)]
    Q = P.difference(unary_union(cut)) if cut else P
    for x0, y0, x1, y1 in HULL_BOX_PX:
        piece = Q.intersection(box(x0, y0, x1, y1))
        if not piece.is_empty:
            Q = Q.union(piece.convex_hull)
    for x0, y0, x1, y1 in KERB_STEP_BOX_PX:
        if Q.intersects(box(x0, y0, x1, y0 + 2)):
            Q = Q.union(box(x0, y0, x1, y1)).difference(box(x0, y1, x1, y1 + 20))
    for r in ISLAND_FILL_PX:
        if Q.intersects(_zone(r).buffer(2)):
            Q = Q.union(_zone(r))
    Q = Q.difference(unary_union([_zone(r) for r in ISLAND_CUT_PX]))
    for x0, y0, x1, y1 in POCKETS_PX:
        if Q.intersects(box(x0, y0 - 5, x1, y0)):
            Q = Q.union(box(x0 - 2, y0 - 5, x1 + 2, y1)).difference(box(x0 + 4, y0 + 3, x1 - 4, y1 + 20))
            # One straight kerb face along the whole pocket row.
            xa, xb, y = POCKET_ROW_PX
            row = box(xa, y - 6, xb, y).difference(unary_union([pocket_px(*k) for k in POCKETS_PX]))
            Q = Q.union(row).difference(box(xa, y, xb, y + 15))
    Q = Q.difference(pads_px)
    Q = max(_parts(Q.buffer(0)), key=lambda g: g.area)
    Q = Polygon(_round_chamfers(list(Q.exterior.coords)[:-1], pads_px)).buffer(0)
    # A 0.15 m close + open removes the slivers and teeth left where pieces were joined.
    r = 0.15 * S
    Q = max(_parts(Q.buffer(r, join_style=1).buffer(-2 * r, join_style=1).buffer(r, join_style=1)),
            key=lambda g: g.area)
    Q = regularize(Q, False, pads_px)
    Q = max(_parts(Q.difference(pads_px)), key=lambda g: g.area).simplify(0.05 * S)
    # The kerbs along the pads (zmeyka, corridor, box island noses) were left
    # faceted above to keep the pad corners in place; round their shallow bends
    # too (square corners are > 60 deg and keep their place, as do the pockets).
    Q = Polygon(_round_chamfers(list(Q.exterior.coords)[:-1], _POCKETS_UNION, keep_axis=True)).buffer(0)
    Q = max(_parts(Q), key=lambda g: g.area).simplify(0.02 * S)
    return [w(x, y) for x, y in list(Q.exterior.coords)[:-1]]


_pads_px_reg = [regularize(Polygon([px_of(q) for q in p]).buffer(0), True) for p in layout["pads"]]
_pads_px_reg[8] = max(_parts(_pads_px_reg[8].difference(box(*T90_CAR_STRIP_PX))), key=lambda g: g.area)
_box_pad = next(i for i, p in enumerate(_pads_px_reg) if p.contains(Point(1630, 771)))
_pads_px_reg[_box_pad] = max(_parts(_pads_px_reg[_box_pad].difference(unary_union([box(*r) for r in BOX_NARROW_PX]))),
                             key=lambda g: g.area)


def _is_pocket(poly):
    return 480 < poly.bounds[1] and poly.bounds[3] < 540  # traced parking pockets, authored instead


_POCKETS_UNION = unary_union([box(x0 - 6, y0 - 8, x1 + 6, y1 + 2) for x0, y0, x1, y1 in POCKETS_PX])
_layout_pads_px = unary_union([p for p in _pads_px_reg if not _is_pocket(p)] +
                              [pocket_px(*k) for k in POCKETS_PX])
islands_w = [clean_island(p, _layout_pads_px) for p in
             join_islands([Polygon([px_of(q) for q in isl]).buffer(0) for isl in layout["islands"]])]


def smooth_zmeyka_kerbs(isl_w, zones_px, near=1.0 * S, max_deg=50.0, iters=4):
    """The zmeyka kerbs are one long curve on the ground, but the tracer leaves
    them as 1-5 m facets (13-45 deg bends) that show in the kerb and in its
    yellow control line. Corner-cut every vertex lying on a zmeyka pad's edge
    whose bend is under max_deg; the square corners at the pad mouths stay."""
    pts = [np.array(px_of(q), float) for q in isl_w]
    zone = unary_union(zones_px)
    if zone.distance(Polygon(pts)) > near:
        return isl_w
    for _ in range(iters):
        out = []
        n = len(pts)
        for i in range(n):
            a, b, c = pts[i - 1], pts[i], pts[(i + 1) % n]
            u, v = b - a, c - b
            lu, lv = np.linalg.norm(u), np.linalg.norm(v)
            if lu < 1e-6 or lv < 1e-6:
                continue
            ang = math.degrees(math.acos(np.clip(u @ v / lu / lv, -1, 1)))
            if 2.0 < ang < max_deg and zone.distance(Point(b)) < near:
                out.append(b - u * 0.25)
                out.append(b + v * 0.25)
            else:
                out.append(b)
        pts = out
    q = Polygon([tuple(p) for p in pts]).buffer(0).simplify(0.01 * S)
    q = max(_parts(q), key=lambda g: g.area)
    return [w(x, y) for x, y in list(q.exterior.coords)[:-1]]


islands_w = [smooth_zmeyka_kerbs(isl, [_pads_px_reg[k] for k in (3, 4)]) for isl in islands_w]


def straighten_steps(pts, max_step=0.35, min_run=0.8, max_deg=8.0):
    """World points of a closed outline. A short edge (under max_step) between
    two long ones running the same way a few centimetres apart is a step the
    tracer left (an island takes the pad's outline where they meet): the kerb
    built along it jogs by that much. The second run is moved onto the line of
    the first (with the corner after it, when the next edge runs across, so
    that edge keeps its direction) and the step disappears."""
    cos_max = math.cos(math.radians(max_deg))
    p = [np.array(q, dtype=float) for q in pts]
    changed = True
    passes = 0
    while changed and passes < 50:
        changed = False
        passes += 1
        n = len(p)
        for i in range(n):
            a, b, c, d = p[i - 1], p[i], p[(i + 1) % n], p[(i + 2) % n]
            e1, e2, e3 = b - a, c - b, d - c
            l1, l2, l3 = np.linalg.norm(e1), np.linalg.norm(e2), np.linalg.norm(e3)
            if l2 >= max_step or l1 < min_run or l3 < min_run:
                continue
            u1, u3 = e1 / l1, e3 / l3
            if u1 @ u3 < cos_max:
                continue
            if l1 >= l3:
                # c onto the line through a, b; d follows when the next edge runs across.
                off = (a + u1 * ((c - a) @ u1)) - c
                e4 = p[(i + 3) % n] - d
                l4 = np.linalg.norm(e4)
                if l4 > 1e-6 and np.linalg.norm(off) > 1e-6 and abs((e4 / l4) @ (off / np.linalg.norm(off))) > 0.9:
                    p[(i + 2) % n] = d + off
                p[(i + 1) % n] = c + off
            else:
                # b onto the line through c, d; a follows likewise.
                off = (d - u3 * ((d - b) @ u3)) - b
                e0 = a - p[i - 2]
                l0 = np.linalg.norm(e0)
                if l0 > 1e-6 and np.linalg.norm(off) > 1e-6 and abs((e0 / l0) @ (off / np.linalg.norm(off))) > 0.9:
                    p[i - 1] = a + off
                p[i] = b + off
            changed = True
            break
    q = Polygon([tuple(v) for v in p]).buffer(0).simplify(0.005)
    q = max(_parts(q), key=lambda g: g.area)
    return [[round(x, 3), round(y, 3)] for x, y in list(q.exterior.coords)[:-1]]


# Island corners whose traced curve starts with a jog (the kerb ran on, then
# turned in sharply before the bend): replaced by a true arc. (corner x, z of
# the two straight kerbs' meeting point, radius, direction into the island.)
ROUND_CORNERS_W = [(-39.88, -17.06, 2.7, 1, 1)]  # cars' 90° corridor, inner corner of the exit


def round_corners(pts):
    q = Polygon(pts).buffer(0)
    for cx, cz, r, sx, sz in ROUND_CORNERS_W:
        centre = (cx + sx * r, cz + sz * r)
        if not q.buffer(0.05).contains(Point(centre)):
            continue
        def rect(x0, z0, x1, z1):
            return box(min(x0, x1), min(z0, z1), max(x0, x1), max(z0, z1))

        sq = rect(cx, cz, cx + sx * r, cz + sz * r)
        disc = Point(centre).buffer(r, quad_segs=32)
        # Off the arc's outside, with 0.6 m beyond the straight kerbs for the jog...
        q = q.difference(rect(cx - sx * 0.6, cz - sz * 0.6, cx + sx * r, cz + sz * r).difference(disc))
        # ...and up to it on the inside.
        q = q.union(sq.intersection(disc))
        q = max(_parts(q.buffer(0)), key=lambda g: g.area).simplify(0.02)
    return [[round(x, 3), round(y, 3)] for x, y in list(q.exterior.coords)[:-1]]


islands_w = [round_corners(straighten_steps(isl)) for isl in islands_w]

# Local corrections of the traced kerbs, made after the smoothing so that nothing
# else moves: (add to the island, take from it), px, a box or a polygon.
KERB_PATCHES_PX = [
    # Corners the scheme draws square: the trucks' pocket (west end), P1, the first car box.
    ((1199, 414.7, 1216, 462), (1216, 412, 1240, 457.7)),
    (None, (1397.7, 980, 1420, 1006)),
    ((1250, 840, 1268.4, 866), None),
    # Curves where the tracer followed a sign icon lying on the kerb.
    # The zmeyka exit island's south side, the middle zmeyka island's south nose.
    ([(905, 1000.6), (907.2, 1003.7), (911.5, 1008.7), (915.2, 1012), (919.4, 1014.7), (926, 1018.2), (935.4, 1022.1),
      (944.7, 1024.8), (953.3, 1026.5), (979.4, 1026.9), (986, 1023.3), (980, 1000), (920, 990)], None),
    ([(676, 955), (672.2, 974.5), (671.6, 979.3), (671.8, 982.9), (673, 987.2), (675, 992), (676.8, 995),
      (678.8, 997.5), (681.2, 999.6), (683.8, 1001.2), (687.1, 1002.4), (691.1, 1003.3), (697.2, 1004.1),
      (705.8, 1004.4), (715.3, 1003.9), (719.1, 1003), (723.1, 1001.4), (726.2, 999.4), (729.7, 996.5),
      (745.3, 982.2), (735, 960), (690, 950)], None),
    # The loop island's east nose.
    ([(917.4, 282.6), (924.2, 285.1), (930.3, 288.3), (938.2, 294.1), (943.6, 299.5), (948.7, 305.8), (952.7, 312.4),
      (954.3, 316.7), (954.8, 319.7), (954.8, 322.9), (953.4, 329.5), (950.4, 336.4), (945.6, 343.2), (942.5, 346.3),
      (939.2, 349), (915, 330)], None),
    # The first box island's south side and P1's SW corner.
    ([(1151, 1009.7), (1158.5, 1013.5), (1167.2, 1016.2), (1178.5, 1019), (1233.5, 1019), (1246.4, 1012.9),
      (1250.3, 1010.6), (1255.3, 1006.8), (1260.9, 1001.3), (1265.2, 995.4), (1269, 987.5), (1240, 985),
      (1160, 990)], None),
    ([(1342.6, 1022.2), (1343.6, 1026.2), (1345.4, 1030.4), (1348.5, 1035.1), (1354.1, 1040.5), (1361.2, 1045),
      (1369.5, 1048.5), (1380.3, 1051.3), (1390.2, 1052.7), (1407, 1052.7), (1400, 1030), (1360, 1015)], None),
    # The NE corners of the second box island and of the last one.
    (None, [(1740.3, 655.5), (1761.2, 667.1), (1768.2, 671.7), (1774.1, 676.4), (1778.9, 681.6), (1781.4, 685.2),
            (1795, 685.2), (1795, 640), (1740.3, 640)]),
    ([(1929, 692.8), (1941.4, 692.8), (1962.5, 704.2), (1968.8, 708.4), (1971.3, 710.8), (1974.9, 715.2),
      (1980, 723.5), (1980, 730), (1960, 730), (1940, 710)], None),
]


def patch_kerbs(pts):
    q = Polygon(pts).buffer(0)
    for fill, cut in KERB_PATCHES_PX:
        fill, cut = [None if z is None else Polygon(wl(list(_zone(z).exterior.coords)[:-1])) for z in (fill, cut)]
        if not q.buffer(0.02).intersects(fill or cut):
            continue
        if fill is not None:
            q = q.union(fill)
        if cut is not None:
            q = q.difference(cut)
        q = max(_parts(q.buffer(0)), key=lambda g: g.area).simplify(0.005)
    # Points under 0.1 m apart (where a patch meets the old outline) become one.
    out = []
    for x, y in list(q.exterior.coords)[:-1]:
        if not out or math.dist(out[-1], (x, y)) > 0.1:
            out.append([round(x, 3), round(y, 3)])
    if math.dist(out[0], out[-1]) <= 0.1:
        out.pop()
    return out


islands_w = [patch_kerbs(isl) for isl in islands_w]
islands_px = [Polygon([px_of(p) for p in isl]).buffer(0) for isl in islands_w]
islands_union_px = unary_union(islands_px)

pads_out = []
for poly in _pads_px_reg:
    p = [w(x, y) for x, y in list(poly.exterior.coords)[:-1]]
    minx, miny, maxx, maxy = poly.bounds
    if miny < 160 and 1070 < minx < 1160:  # the top zebra, not a pad
        continue
    if _is_pocket(poly):
        continue
    pads_out.append(p)

for x0, y0, x1, y1 in POCKETS_PX:
    pads_out.append(wl([(x0 + 4, y0 + 3), (x1 - 4, y0 + 3), (x1 - 4, y1), (x0 + 4, y1)]))

# At the zmeyka's north mouths the traced concrete stops short of the kerbs and
# asphalt wedges show beside it; on the scheme the concrete runs kerb to kerb up
# to the road. Fill each mouth out to the kerbs (the islands hide the rest).
PAD_FILL_PX = {3: [(222, 704), (348, 711), (348, 770), (222, 770)],
               4: [(612, 689), (706, 691), (706, 765), (612, 765)]}
for _k, _fill in PAD_FILL_PX.items():
    _P = Polygon([px_of(q) for q in pads_out[_k]]).buffer(0)
    _P = max(_parts(_P.union(Polygon(_fill).difference(islands_union_px)).buffer(0)), key=lambda g: g.area)
    pads_out[_k] = [w(x, y) for x, y in list(_P.exterior.coords)[:-1]]


def tuck_under_islands(pad_w):
    """Pads and islands are traced separately, so thin asphalt slivers can show
    between a pad and its kerb (up to 0.75 m, e.g. along the car box's stem). Each
    pad grows up to 0.9 m, but only over the gap to a kerb and under the island,
    where the kerb and grass hide it, never past its own end onto the road."""
    P = Polygon([px_of(q) for q in pad_w]).buffer(0)
    # Only the gaps: a closing of pad + islands fills the narrow strips between
    # them but adds nothing where the pad simply ends at the road.
    r = 0.55 * S
    closed = P.union(islands_union_px).buffer(r, join_style=2).buffer(-r, join_style=2)
    grown = P.union(closed.difference(islands_union_px).intersection(P.buffer(0.9 * S, join_style=2)))
    grown = grown.union(P.buffer(0.9 * S, join_style=2).intersection(islands_union_px))
    grown = max(_parts(grown.buffer(0)), key=lambda g: g.area).simplify(0.03 * S)
    return [w(x, y) for x, y in list(grown.exterior.coords)[:-1]]


pads_out = [straighten_steps(tuck_under_islands(p)) for p in pads_out]


# ----------------------------------------------------------------------------- route
def fillet_path(corners):
    """corners: [(x, y, r)] px; r = fillet radius at that corner (ignored at the ends)."""
    pts = [np.array(c[:2], float) for c in corners]
    out = [pts[0]]
    for i in range(1, len(pts) - 1):
        p0, p1, p2 = pts[i - 1], pts[i], pts[i + 1]
        r = corners[i][2]
        d0 = (p0 - p1) / np.linalg.norm(p0 - p1)
        d1 = (p2 - p1) / np.linalg.norm(p2 - p1)
        cosang = np.clip(np.dot(d0, d1), -1, 1)
        ang = math.acos(cosang)
        if r <= 0 or ang > math.pi - 1e-3:
            out.append(p1)
            continue
        t = r / math.tan(ang / 2)
        t = min(t, 0.49 * np.linalg.norm(p0 - p1), 0.49 * np.linalg.norm(p2 - p1))
        r_eff = t * math.tan(ang / 2)
        a = p1 + d0 * t
        b = p1 + d1 * t
        bis = (d0 + d1) / np.linalg.norm(d0 + d1)
        c = p1 + bis * (r_eff / math.sin(ang / 2))
        a0 = math.atan2(a[1] - c[1], a[0] - c[0])
        a1 = math.atan2(b[1] - c[1], b[0] - c[0])
        da = (a1 - a0 + math.pi) % (2 * math.pi) - math.pi
        n = max(4, int(abs(da) * r_eff / 3))
        for k in range(n + 1):
            ang_k = a0 + da * k / n
            out.append(c + r_eff * np.array([math.cos(ang_k), math.sin(ang_k)]))
    out.append(pts[-1])
    return out


def resample(poly_px, step_px):
    ls = LineString(poly_px)
    n = max(2, int(ls.length / step_px) + 1)
    return [np.array(ls.interpolate(i * ls.length / (n - 1)).coords[0]) for i in range(n)]


def smooth_open(pts, iters=3):
    p = np.array(pts, float)
    for _ in range(iters):
        q = p.copy()
        q[1:-1] = 0.25 * p[:-2] + 0.5 * p[1:-1] + 0.25 * p[2:]
        p = q
    return p


def pad_centerline(pad_index, start_hint, end_hint):
    """Medial axis of a pad (skeleton), ordered from start_hint to end_hint (px)."""
    poly = Polygon([px_of(q) for q in layout["pads"][pad_index]])
    minx, miny, maxx, maxy = [int(v) for v in poly.bounds]
    pad = 6
    mask = np.zeros((maxy - miny + 2 * pad, maxx - minx + 2 * pad), np.uint8)
    pts = np.array([(x - minx + pad, y - miny + pad) for x, y in poly.exterior.coords], np.int32)
    cv2.fillPoly(mask, [pts], 1)
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))
    from skimage.morphology import skeletonize

    sk = skeletonize(mask.astype(bool))
    ys, xs = np.nonzero(sk)
    nodes = {(x, y) for x, y in zip(xs, ys)}
    # Longest path between the pixels nearest the two hints (BFS on the skeleton).
    def nearest(h):
        hx, hy = h[0] - minx + pad, h[1] - miny + pad
        return min(nodes, key=lambda q: (q[0] - hx) ** 2 + (q[1] - hy) ** 2)

    a, b = nearest(start_hint), nearest(end_hint)
    from collections import deque

    prev = {a: None}
    dq = deque([a])
    while dq:
        cur = dq.popleft()
        if cur == b:
            break
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                n = (cur[0] + dx, cur[1] + dy)
                if n in nodes and n not in prev:
                    prev[n] = cur
                    dq.append(n)
    path = []
    cur = b
    while cur is not None:
        path.append((cur[0] + minx - pad, cur[1] + miny - pad))
        cur = prev.get(cur)
    path.reverse()
    path = smooth_open(resample(path, 3.0), iters=12)
    return [tuple(p) for p in path]


# Pad indices (layout_auto order): 3 = zmeyka A (west), 4 = zmeyka B (east),
# 8 = 90° corridor (lower, cars: the exam route), 9 = 90° corridor (upper, trucks).
ZMEYKA_PADS = (3, 4)
ZMEYKA_B = pad_centerline(4, (885, 900), (650, 695))
ZMEYKA_A = pad_centerline(3, (600, 950), (240, 715))
# The skeleton starts with a stub into the pad's south-west corner: the zmeyka
# proper begins where it turns north, in the middle of the south mouth.
ZMEYKA_A = [p for i, p in enumerate(ZMEYKA_A) if i >= 15]
ZA_ENTRY_X = 636  # middle of zmeyka A's south mouth (between x 595 and 677)
# The zmeyka the route takes: cars the first (B, east), trucks the second, wider
# one (A, west: ~4.4 m against 3.7 m), as the signs at B's mouth direct.
ZMEYKA = ZMEYKA_A if TRUCK else ZMEYKA_B

# The car box (pad 5): its stem, entered from the south. The route runs up it
# as far as the autopilot's stop past the bay (see the box exercise).
BOX_ROUTE_X = 1702
BOX_ROUTE_TOP = 736
# The trucks' box P1 (pad 1): its 8 m stem opens north onto the box road; the
# route goes down it past the bay (east side) as far as the manoeuvre's stop.
TRUCK_BOX_X = 1440
TRUCK_BOX_BOTTOM = 960

route_parts = []
T90_ROUTE_X = (572, 549)  # cars' leg: east half after the left turn, west half before the right one
T90_ENTRY_Y = 533  # the cars' corridor entry lane (lower pad), south of its middle
T90_EXIT_Y = 387  # and its exit lane (a car swings wide leaving the leg)
T90_TRUCK_ROUTE_X = (436, 408)  # the trucks' 7.3 m leg (upper pad)


def add(points):
    route_parts.append([tuple(p) for p in points])


# 1. Start, pedestrian crossing, estakada, top-left corner, down the left road.
# 2. Left road -> past the trucks' corridor -> left turn into the cars' 90°
#    corridor (lower pad): east, left (north), right (east) along its exit lane.
if TRUCK:
    # The trucks' corridor (upper pad): its 7.3 m leg, entered at y 433 and
    # left along the lane at y 242.
    add(fillet_path([
        (1454, 156, 0), (128, 156, 150), (128, 433, 60), (T90_TRUCK_ROUTE_X[0], 433, 52),
        (T90_TRUCK_ROUTE_X[1], 250, 46), (1049, 250, 75), (1049, 520, 0),
    ]))
else:
    add(fillet_path([
        (1454, 156, 0), (128, 156, 150), (128, T90_ENTRY_Y, 60), (T90_ROUTE_X[0], T90_ENTRY_Y, 44),
        (T90_ROUTE_X[1], T90_EXIT_Y, 40), (1049, T90_EXIT_Y, 75), (1049, 520, 0),
    ]))
# The four passes through the intersection follow the scheme's lane arrows, one
# approach each: north STRAIGHT, west STRAIGHT, south LEFT, east RIGHT. Nowhere
# does the route cross a hatched gore or leave a lane against its arrow.
# 3. Intersection pass 1: from the north, STRAIGHT (south) down the south leg; at
#    the bottom road right (west), as its arrow and gore channel it, then right
#    into zmeyka B.
if TRUCK:
    # Trucks go on west past zmeyka B (cars only) and turn right into A.
    za = ZMEYKA_A
    add(fillet_path([
        (1049, 520, 0), (1049, 1068, 45), (ZA_ENTRY_X, 1068, 45), (ZA_ENTRY_X, 940, 0),
    ]))
    # 4. Zmeyka A from its south mouth to the north exit, then right (east).
    add(fillet_path([(ZA_ENTRY_X, 940, 0), (za[0][0], za[0][1], 0)]))
    add([p for p in za])
    add(fillet_path([
        (za[-1][0], za[-1][1], 0), (274, 640, 45), (938, 640, 0),
    ]))
else:
    add(fillet_path([
        (1049, 520, 0), (1049, 1068, 45), (860, 1068, 45), (860, 955, 0),
    ]))
    # 4. Zmeyka B from its south entrance (through the middle of the funnel) to the
    #    north exit, then right (east).
    zb = ZMEYKA_B
    add(fillet_path([(860, 955, 0), (zb[0][0], zb[0][1] + 12, 0)]))
    add([p for p in zb])
    add(fillet_path([
        (zb[-1][0], zb[-1][1], 0), (650, 640, 45), (938, 640, 0),
    ]))
# 5. Intersection pass 2: from the west, STRAIGHT (east), on past the truck box
#    P1, right down the right road (emergency stop), right along the bottom road
#    and right into the car box (pad 5, open to the south; the scheme's signs send
#    cars there and trucks into the wide P1).
if TRUCK:
    # Trucks: right into their own wide box P1 (pad 1) straight from the box
    # road, down its stem past the bay; after the box back up and on east.
    add(fillet_path([(938, 640, 0), (TRUCK_BOX_X, 640, 45), (TRUCK_BOX_X, TRUCK_BOX_BOTTOM, 0)]))
    add(fillet_path([
        (TRUCK_BOX_X, TRUCK_BOX_BOTTOM, 0), (TRUCK_BOX_X, 640, 45), (2015, 640, 55), (2015, 1068, 55),
        (1101, 1068, 45), (1101, 598, 60), (80, 606, 120), (80, 760, 0),
    ]))
else:
    add(fillet_path([
        (938, 640, 0), (2015, 640, 55), (2015, 1068, 55), (BOX_ROUTE_X, 1068, 45), (BOX_ROUTE_X, BOX_ROUTE_TOP, 0),
    ]))
# 6. The box manoeuvre happens inside pad 5; out of it south and right (west),
#    right up the south leg; intersection pass 3: from the south, LEFT (west) ->
#    left between the gore and the lane line -> railway.
if not TRUCK:
    add(fillet_path([
        (BOX_ROUTE_X, BOX_ROUTE_TOP, 0), (BOX_ROUTE_X, 1068, 45), (1101, 1068, 45), (1101, 598, 60),
        (80, 606, 120), (80, 760, 0),
    ]))
# 7. Railway, then left along the outer bottom lane (acceleration section), left up
#    the right road and left onto the parking road.
add(fillet_path([
    (80, 760, 0), (80, 1113, 45), (2066, 1113, 45), (2066, 553, 60), (1700, 553, 0),
]))
# Parallel parking uses the pocket on the north side; afterwards move over to the
# south lane — west of the stop line the north lane ends at the island corner.
add(fillet_path([
    (1700, 553, 0), (1560, 596, 0), (1226, 596, 0),
]))
# 8. Intersection pass 4: from the east, turn RIGHT (north) -> round the island onto the
#    finish road -> finish line -> park.
add(fillet_path([
    (1226, 596, 0), (1101, 596, 45), (1101, 385, 105), (1960, 385, 0),
]))


def join_parts(parts):
    pts = []
    for part in parts:
        for p in part:
            if pts and np.hypot(p[0] - pts[-1][0], p[1] - pts[-1][1]) < 0.5:
                continue
            pts.append(p)
    return pts


ROUTE_PX = [tuple(p) for p in resample(join_parts(route_parts), 0.5 * S)]
ROUTE_LS = LineString(ROUTE_PX)


def s_at(x, y):
    """Arc length (m) of the route point nearest to (x, y) px — first occurrence
    along the route within 25 px."""
    best = None
    acc = 0.0
    for i in range(1, len(ROUTE_PX)):
        a, b = np.array(ROUTE_PX[i - 1]), np.array(ROUTE_PX[i])
        d = b - a
        L = np.linalg.norm(d)
        t = np.clip(np.dot(np.array([x, y]) - a, d) / (L * L), 0, 1)
        q = a + d * t
        dist = np.linalg.norm(np.array([x, y]) - q)
        if dist < 25:
            return round((acc + t * L) / S, 2)
        if best is None or dist < best[0]:
            best = (dist, acc + t * L)
        acc += L
    return round(best[1] / S, 2)


def s_after(x, y, s_min):
    """Like s_at but only considers route points past s_min (m)."""
    acc = 0.0
    for i in range(1, len(ROUTE_PX)):
        a, b = np.array(ROUTE_PX[i - 1]), np.array(ROUTE_PX[i])
        d = b - a
        L = np.linalg.norm(d)
        if (acc + L) / S >= s_min:
            t = np.clip(np.dot(np.array([x, y]) - a, d) / (L * L), 0, 1)
            q = a + d * t
            if np.linalg.norm(np.array([x, y]) - q) < 25 and (acc + t * L) / S >= s_min:
                return round((acc + t * L) / S, 2)
        acc += L
    raise ValueError(f"point {(x, y)} not on the route after s={s_min}")


# ----------------------------------------------------------------------------- exercises
EX = []


def exercise(**kw):
    EX.append(kw)
    return kw


def line(p0, p1):
    return {"a": w(*p0), "b": w(*p1)}


def zone(*rects):
    polys = [box(*r) for r in rects]
    u = unary_union(polys)
    geoms = [u] if u.geom_type == "Polygon" else list(u.geoms)
    return [wl(list(g.exterior.coords)[:-1]) for g in geoms]


NAMES = {
    "start": {"uz_latn": "Start", "uz_cyrl": "Старт", "ru": "Старт"},
    "crosswalk": {"uz_latn": "Piyodalar o'tish joyi", "uz_cyrl": "Пиёдалар ўтиш жойи", "ru": "Пешеходный переход"},
    "hill": {"uz_latn": "Estakada", "uz_cyrl": "Эстакада", "ru": "Эстакада"},
    "turn90": {"uz_latn": "90° burilish", "uz_cyrl": "90° бурилиш", "ru": "Поворот на 90°"},
    "intersection": {"uz_latn": "Chorraha", "uz_cyrl": "Чорраҳа", "ru": "Перекрёсток"},
    "box": {"uz_latn": "Boksga kirish", "uz_cyrl": "Боксга кириш", "ru": "Въезд в бокс"},
    "zigzag": {"uz_latn": "Ilon izi", "uz_cyrl": "Илон изи", "ru": "Змейка"},
    "emergency": {"uz_latn": "Avariya to'xtash", "uz_cyrl": "Авария тўхташ", "ru": "Аварийная остановка"},
    "parallel": {"uz_latn": "Parallel to'xtash", "uz_cyrl": "Параллел тўхташ", "ru": "Параллельная парковка"},
    "railway": {"uz_latn": "Temir yo'l", "uz_cyrl": "Темир йўл", "ru": "Ж/д переезд"},
    "accel": {"uz_latn": "Tezlashish", "uz_cyrl": "Тезлашиш", "ru": "Разгон"},
    "finish": {"uz_latn": "Finish", "uz_cyrl": "Финиш", "ru": "Финиш"},
}

# 1. START — south lane of the top road, heading west.
START_LINE_X = 1419
exercise(
    id="start", type="start", name=NAMES["start"],
    start_line=line((START_LINE_X, 92), (START_LINE_X, 180)),
    signal_off_distance=10.0,
    s0=0.0, s1=s_at(START_LINE_X - 11 * 12, 156),
    spawn={"pos": w(1454, 156), "yaw": HEAD["W"]},
)
# 2. Pedestrian crossing: stop within 1 m of the stop line, wait 3 s.
exercise(
    id="crosswalk", type="stop_line", name=NAMES["crosswalk"],
    stop_line=line((1167, 92), (1167, 180)), heading=HEAD["W"],
    max_gap=1.0, min_wait=3.0,
    s0=s_at(1167 + 11 * 25, 156), s1=s_at(1167 - 11 * 8, 156),
)
# 3. Estakada: ramp rising westwards from x=946 to the crest at x=695.
HILL_STOP_X = 772
# The whole vehicle stands between the STOP line and the fixation line: a
# car's length plus 1.6 m; the trucks' zone is a van's length plus 1.6 m.
HILL_FIX_X = HILL_STOP_X + round(((6.1 if TRUCK else 4.48) + 1.6) * S)
exercise(
    id="hill", type="hill", name=NAMES["hill"],
    stop_line=line((HILL_STOP_X, 92), (HILL_STOP_X, 180)),
    fixation_line=line((HILL_FIX_X, 92), (HILL_FIX_X, 180)),
    heading=HEAD["W"], max_rollback=0.3, min_wait=3.0, max_wait=30.0,
    s0=s_at(960, 156), s1=s_at(640, 156),
)
# 4. 90-degree turns through the cars' corridor, the lower pad (left then right).
if TRUCK:
    exercise(
        id="turn90", type="corridor", name=NAMES["turn90"],
        start_line=line((326, 404), (326, 463)), end_line=line((530, 214), (530, 285)),
        time_limit=120.0,
        zone=zone((300, 200, 545, 470)),
        s0=s_at(326, 433), s1=s_at(530, 250),
    )
else:
    exercise(
        id="turn90", type="corridor", name=NAMES["turn90"],
        start_line=line((495, 503), (495, 552)), end_line=line((647, 362), (647, 408)),
        time_limit=120.0,
        zone=zone((470, 350, 665, 565)),
        s0=s_at(495, T90_ENTRY_Y), s1=s_at(647, T90_EXIT_Y),
    )
# 5. Intersection, four passes (N straight, W straight, S left, E right).
INTERSECTION = {
    "stop_lines": {
        "N": line((1020, 514), (1078, 514)),
        "W": line((938, 616), (938, 660)),
        "E": line((1226, 572), (1226, 617)),
        "S": line((1072, 722), (1131.5, 722)),
    },
    "box": wl([(1016, 514), (1226, 514), (1226, 722), (1016, 722)]),
}
s_int1 = s_at(1049, 505)
s_int2 = s_after(930, 640, s_int1 + 50)
s_int3 = s_after(1101, 735, s_int2 + 50)
s_int4 = s_after(1235, 596, s_int3 + 50)
for k, (s_app, approach, turn) in enumerate(
        [(s_int1, "N", "straight"), (s_int2, "W", "straight"), (s_int3, "S", "left"), (s_int4, "E", "right")]):
    exercise(
        id=f"intersection{k + 1}", type="intersection", name=NAMES["intersection"],
        approach=approach, turn=turn, stop_line=INTERSECTION["stop_lines"][approach],
        box=INTERSECTION["box"], max_gap=1.0, green_time_limit=30.0,
        s0=round(s_app - 22.0, 2), s1=round(s_app + 22.0, 2),
    )
def kerb_dist_px(p, d):
    """Distance from p (inside a pad) to the first kerb face along unit direction d."""
    ray = LineString([p, (p[0] + d[0] * 60 * S, p[1] + d[1] * 60 * S)])
    hit = ray.intersection(islands_union_px.boundary)
    pts = [hit] if hit.geom_type == "Point" else list(getattr(hit, "geoms", []))
    return min(Point(p).distance(q) for q in pts)


EDGE_OFFSET = 0.35  # kerb edge line: centre this far from the kerb face
EDGE_WIDTH = 0.12
# Fixation lines of the box and parallel parking: broad white bands with the
# exam's wheel sensors under them.
FIX_WIDTH = 0.40
# 6. Box (razvorot) in the car box, pad 5: drive up its stem from the south past
# the side bay (west), reverse into the bay, drive out forwards and leave south.
# Painted as at the centre: the rear wheels stop on the white fixation band;
# beyond it, just short of the back kerb, a yellow limit line must not be run over.
_BAY_C = (1630, 771)
BOX_KERB_X = _BAY_C[0] - kerb_dist_px(_BAY_C, (-1, 0))
BOX_Y0 = _BAY_C[1] - kerb_dist_px(_BAY_C, (0, -1))
BOX_Y1 = _BAY_C[1] + kerb_dist_px(_BAY_C, (0, 1))
BOX_FIX_X = BOX_KERB_X + 1.30 * S
BOX_LIMIT_X = BOX_KERB_X + EDGE_OFFSET * S
BOX_LIMIT_WIDTH = 0.15
# Both lines run between the bay's side edge lines.
_BY0 = BOX_Y0 + (EDGE_OFFSET + EDGE_WIDTH / 2) * S
_BY1 = BOX_Y1 - (EDGE_OFFSET + EDGE_WIDTH / 2) * S
# The stem: kerb faces either side, level with the bay's north edge.
_STEM_Y = BOX_Y0 - 1.0 * S
_STEM_X0 = BOX_ROUTE_X - kerb_dist_px((BOX_ROUTE_X, _STEM_Y), (-1, 0))
_STEM_X1 = BOX_ROUTE_X + kerb_dist_px((BOX_ROUTE_X, _STEM_Y), (1, 0))
# The trucks' box P1 (pad 1): the bay opens east off the stem; its fixation
# band sits 1.9 m off the back kerb (a van's rear overhang is 1.5 m).
_TBAY_C = (1560, 868)
TBOX_KERB_X = _TBAY_C[0] + kerb_dist_px(_TBAY_C, (1, 0))
TBOX_Y0 = _TBAY_C[1] - kerb_dist_px(_TBAY_C, (0, -1))
TBOX_Y1 = _TBAY_C[1] + kerb_dist_px(_TBAY_C, (0, 1))
TBOX_FIX_X = TBOX_KERB_X - 1.9 * S
TBOX_LIMIT_X = TBOX_KERB_X - EDGE_OFFSET * S
_TBY0 = TBOX_Y0 + (EDGE_OFFSET + EDGE_WIDTH / 2) * S
_TBY1 = TBOX_Y1 - (EDGE_OFFSET + EDGE_WIDTH / 2) * S
_TSTEM_Y = TBOX_Y0 - 1.0 * S
_TSTEM_X0 = TRUCK_BOX_X - kerb_dist_px((TRUCK_BOX_X, _TSTEM_Y), (-1, 0))
_TSTEM_X1 = TRUCK_BOX_X + kerb_dist_px((TRUCK_BOX_X, _TSTEM_Y), (1, 0))
print(f"truck box: stem x {_TSTEM_X0:.1f}..{_TSTEM_X1:.1f} ({(_TSTEM_X1 - _TSTEM_X0) / S:.2f} m), bay y "
      f"{TBOX_Y0:.1f}..{TBOX_Y1:.1f} ({(TBOX_Y1 - TBOX_Y0) / S:.2f} m), back kerb x {TBOX_KERB_X:.1f} "
      f"({(TBOX_KERB_X - _TSTEM_X1) / S:.2f} m deep)")


def box_manoeuvre(stem_x0=None, stem_x1=None, bay_y=None, fix_x=None, along=(0.0, -1.0), across=(-1.0, 0.0),
                  r_rev=5.4, phi_deg=65, r_app=5.0, r_out=4.5, b_extra=2.1):
    """Rear-axle paths (world m) of the box manoeuvre, sized for the car box
    (stem ~5.9 m, bay ~4.4 m x 6.9 m, ~5 m of stem beyond the bay). Local frame:
    a runs up the stem (the way the car enters), b across it towards the bay.
    Up the stem slightly on the bay side, then a gentle right-hand bend (away
    from the bay, 25 deg) to stop past it; reverse on a 5.4 m arc into the bay and
    straight back onto the fixation band; out forwards on a 4.5 m arc, turning
    back down the stem. Checked against the kerbs with both cars' bodies:
    >= 0.34 m clearance while moving."""
    stem_x0 = _STEM_X0 if stem_x0 is None else stem_x0
    stem_x1 = _STEM_X1 if stem_x1 is None else stem_x1
    bay_y = (BOX_Y0 + BOX_Y1) / 2 if bay_y is None else bay_y
    fix_x = BOX_FIX_X if fix_x is None else fix_x
    xc = (stem_x0 + stem_x1) / 2 / S - CX / S
    zb = bay_y / S - CY / S
    x_fix = fix_x / S - CX / S
    half = (stem_x1 - stem_x0) / 2 / S
    A, B = np.array(along), np.array(across)
    P0 = np.array([xc, zb])

    def pt(a, b):
        return [round(float(v), 3) for v in P0 + A * a + B * b]
    phi = math.radians(phi_deg)
    b_arc = half + b_extra
    beta = math.pi / 2 - phi
    a_stop, b_stop = r_rev * (1 - math.cos(phi)), b_arc - r_rev * math.sin(phi)
    b_app = b_stop + r_app * (1 - math.cos(beta))
    a_app = a_stop - r_app * math.sin(beta)
    b_fix = (x_fix - xc) * B[0]
    approach = [pt(-9.0, b_app)] + [pt(a_app + r_app * math.sin(t), b_app - r_app + r_app * math.cos(t))
                                    for t in np.linspace(0, beta, 8)]
    reverse = [pt(r_rev - r_rev * math.cos(t), b_arc - r_rev * math.sin(t)) for t in np.linspace(phi, 0, 14)]
    reverse.append(pt(0.0, b_fix))
    leave = [pt(0.0, b_fix)] + [pt(-r_out + r_out * math.cos(t), r_out - r_out * math.sin(t))
                                for t in np.linspace(0, math.pi / 2, 12)] + [pt(-19.0, 0.0)]
    return {"approach": approach, "reverse": reverse, "leave": leave}


if TRUCK:
    exercise(
        id="box", type="box", name=NAMES["box"],
        entry_line=line((_TSTEM_X0, 790), (_TSTEM_X1, 790)), leave_dir=[0.0, -1.0],
        fixation_line=line((TBOX_FIX_X, _TBY0), (TBOX_FIX_X, _TBY1)), fixation_width=FIX_WIDTH,
        limit_line=line((TBOX_LIMIT_X, _TBY0), (TBOX_LIMIT_X, _TBY1)), limit_width=BOX_LIMIT_WIDTH,
        fixation_side="rear", bay_heading=HEAD["W"],
        bay=wl([(TBOX_KERB_X + 1.5 * S, TBOX_Y0 + 2), (_TSTEM_X1 - 6, TBOX_Y0 + 2), (_TSTEM_X1 - 6, TBOX_Y1 - 2),
                (TBOX_KERB_X + 1.5 * S, TBOX_Y1 - 2)]),
        manoeuvre=box_manoeuvre(_TSTEM_X0, _TSTEM_X1, (TBOX_Y0 + TBOX_Y1) / 2, TBOX_FIX_X, along=(0.0, 1.0),
                                across=(1.0, 0.0), r_rev=6.6, phi_deg=65, r_app=6.2, r_out=5.8, b_extra=2.4),
        zone=zone((_TSTEM_X0 - 12, 700, TBOX_KERB_X + 2.0 * S, 1010)),
        s0=s_at(TRUCK_BOX_X, 700), s1=s_after(TRUCK_BOX_X, 700, s_at(TRUCK_BOX_X, TRUCK_BOX_BOTTOM)),
    )
else:
    exercise(
        id="box", type="box", name=NAMES["box"],
        entry_line=line((_STEM_X0, 955), (_STEM_X1, 955)), leave_dir=[0.0, 1.0],
        fixation_line=line((BOX_FIX_X, _BY0), (BOX_FIX_X, _BY1)), fixation_width=FIX_WIDTH,
        limit_line=line((BOX_LIMIT_X, _BY0), (BOX_LIMIT_X, _BY1)), limit_width=BOX_LIMIT_WIDTH,
        fixation_side="rear", bay_heading=HEAD["E"],
        # Past the kerb: backed in too far, the rear overhang hangs over the grass,
        # and that is a badly placed car (№17), not a skipped exercise.
        bay=wl([(BOX_KERB_X - 1.5 * S, BOX_Y0 + 2), (_STEM_X0 + 6, BOX_Y0 + 2), (_STEM_X0 + 6, BOX_Y1 - 2),
                (BOX_KERB_X - 1.5 * S, BOX_Y1 - 2)]),
        manoeuvre=box_manoeuvre(),
        zone=zone((BOX_KERB_X - 2.0 * S, 680, _STEM_X1 + 12, 1000)),
        s0=s_at(BOX_ROUTE_X, 1000), s1=s_after(BOX_ROUTE_X, 1000, s_at(BOX_ROUTE_X, BOX_ROUTE_TOP)),
    )
# 7. Zmeyka (cars the east pad B, trucks the west pad A).
exercise(
    id="zigzag", type="corridor", name=NAMES["zigzag"],
    start_line=line((ZMEYKA[0][0] - 45, ZMEYKA[0][1]), (ZMEYKA[0][0] + 45, ZMEYKA[0][1])),
    end_line=line((ZMEYKA[-1][0] - 45, ZMEYKA[-1][1]), (ZMEYKA[-1][0] + 45, ZMEYKA[-1][1])),
    time_limit=120.0,
    zone=zone((200, 660, 700, 1000) if TRUCK else (600, 680, 925, 1000)),
    s0=s_at(*ZMEYKA[0]), s1=s_at(*ZMEYKA[-1]),
)
# 8. Emergency stop somewhere on the right road (southbound, after the box).
exercise(
    id="emergency", type="emergency", name=NAMES["emergency"],
    stop_within=2.0, hazard_within=3.0, signal_hold=5.0,
    trigger_s0=s_after(2015, 710, s_int2), trigger_s1=s_after(2015, 850, s_int2),
    s0=s_after(2015, 690, s_int2), s1=s_after(2015, 1040, s_int2),
)
# 9. Parallel parking. Cars: the east pocket (north side of the westbound
#    parking road). Trucks: their long pocket in the finish-road island, before
#    the finish (south side of the eastbound finish road). The autopilot's two
#    arcs (radius arc_r), how far off the pocket it passes (drive_off) and its
#    rear axle's offset from the band (axle_half) are sized for the vehicle.
if TRUCK:
    PK = TRUCK_POCKET_PX
    PK_FIX_Y = PK[3] - round(0.80 * S)
    exercise(
        id="parallel", type="parallel", name=NAMES["parallel"],
        pocket=wl([(PK[0], PK[1]), (PK[2], PK[1]), (PK[2], PK[3]), (PK[0], PK[3])]),
        fixation_line=line((PK[0] + 6, PK_FIX_Y), (PK[2] - 6, PK_FIX_Y)), fixation_width=FIX_WIDTH,
        fixation_side="right", park_heading=HEAD["E"],
        arc_r=6.2, drive_off=1.55, axle_half=0.87,
        zone=zone((1180, 330, 1560, 470)),
        s0=s_after(1150, 385, s_int4), s1=s_after(1640, 385, s_int4),
    )
else:
    PK = POCKETS_PX[2]
    PK_FIX_Y = PK[1] + round(0.80 * S)
    exercise(
        id="parallel", type="parallel", name=NAMES["parallel"],
        pocket=wl([(PK[0], PK[1]), (PK[2], PK[1]), (PK[2], PK[3]), (PK[0], PK[3])]),
        fixation_line=line((PK[0] + 6, PK_FIX_Y), (PK[2] - 6, PK_FIX_Y)), fixation_width=FIX_WIDTH,
        fixation_side="right", park_heading=HEAD["W"],
        arc_r=4.3, drive_off=1.1, axle_half=0.71,
        zone=zone((1690, 490, 2035, 622)),
        s0=s_after(2040, 553, s_int2), s1=s_after(1690, 553, s_int2),
    )


def footprint(ra, heading, front=3.42, rear=1.07, half=0.83):
    """Outline (world m) of a car whose rear axle is at `ra`, facing unit `heading`."""
    f, r = np.array(heading, float), np.array([-heading[1], heading[0]], float)
    ra = np.array(ra, float)
    return [[round(float(v), 3) for v in c] for c in
            (ra + f * front + r * half, ra + f * front - r * half, ra - f * rear - r * half, ra - f * rear + r * half)]


def parallel_guide(ex):
    """The rear-axle path the parallel manoeuvre takes (as the autopilot drives it):
    stop just past the pocket, then back in on two arcs, and the spot to park in.
    Worked out facing west with the pocket on the north (the cars' pocket);
    a pocket parked facing east is the same turned round (k = -1)."""
    k = 1.0 if ex["park_heading"] > 0 else -1.0
    pocket = np.array(ex["pocket"]) * k
    px0, edge_z = pocket[:, 0].min(), pocket[:, 1].max()
    z_target = ex["fixation_line"]["a"][1] * k + ex["axle_half"]
    z_drive, r = edge_z + ex["drive_off"], ex["arc_r"]
    x_stop = px0 + 1.2
    sh = z_drive - z_target
    th = math.acos(max(-1.0, min(1.0, 1.0 - sh / (2 * r))))
    c1 = np.array([x_stop, z_drive - r])
    c2 = np.array([x_stop + 2 * r * math.sin(th), z_target + r])
    pts = [c1 + np.array([r * math.sin(t), r * math.cos(t)]) for t in np.linspace(0, th, 8)]
    pts += [c2 + np.array([-r * math.sin(t), -r * math.cos(t)]) for t in np.linspace(th, 0, 8)[1:]]
    end = np.array((x_stop + 2 * r * math.sin(th) + 1.5, z_target))
    pts.append(end)
    if ex["axle_half"] > 0.8:  # a truck: its own size
        spot = footprint(end * k, (-k, 0), front=4.59, rear=1.48, half=1.03)
    else:
        spot = footprint(end * k, (-k, 0))
    return {"paths": [[[round(float(v) * k, 3) for v in q] for q in pts]], "spot": spot}


def box_guide(ex):
    m = ex["manoeuvre"]
    end = np.array(m["reverse"][-1])
    heading = end - np.array(m["reverse"][-2])
    return {"paths": [m["approach"], m["reverse"]], "spot": footprint(end, -heading / np.linalg.norm(heading))}


for _e in EX:
    if _e["type"] == "parallel":
        _e["guide"] = parallel_guide(_e)
    elif _e["type"] == "box":
        _e["guide"] = box_guide(_e)
# 10. Railway crossing (left road, southbound).
exercise(
    id="railway", type="stop_line", name=NAMES["railway"],
    stop_line=line((54, 936), (106, 936)), heading=HEAD["S"],
    max_gap=1.0, min_wait=3.0, skip_penalty="railway",
    s0=s_after(80, 870, s_int3), s1=s_after(80, 1000, s_int3),
)
# 11. Acceleration section (bottom outer lane, eastbound), 40 up / 20 down.
exercise(
    id="accel", type="accel", name=NAMES["accel"],
    min_speed=20.0, max_speed=40.0, gear=2, exit_speed=20.0,
    s0=s_after(420, 1113, s_int3 + 30), s1=s_after(1325, 1113, s_int3 + 30),
)
# 12. Finish line on the finish road (eastbound).
exercise(
    id="finish", type="finish", name=NAMES["finish"],
    finish_line=line((1878, 330), (1878, 407)),
    s0=s_after(1700, 385, s_int4), s1=round(ROUTE_LS.length / S, 2),
)

EX.sort(key=lambda e: e["s0"])
ORDER = [e["id"] for e in EX]

# Where each turn signal is checked (route turns at junctions).
TURNS = []


def turn(x, y, direction, s_min=0.0):
    TURNS.append({"s": s_after(x, y, s_min) if s_min else s_at(x, y), "dir": direction})


turn(128, 380 if TRUCK else 475, "left")  # left road -> the 90° corridor
turn(1049, 1060, "right", s_int1)     # south leg -> bottom road
if TRUCK:
    turn(ZA_ENTRY_X, 1068, "right", s_int1)  # into zmeyka A
    turn(330, 640, "right", s_int1 + 100)     # zmeyka exit
else:
    turn(860, 1068, "right", s_int1)      # into the zmeyka
    turn(700, 640, "right", s_int1 + 100)  # zmeyka exit
turn(2015, 700, "right", s_int2)      # onto the right road
turn(2015, 1060, "right", s_int2)     # onto the bottom road
if TRUCK:
    turn(TRUCK_BOX_X - 12, 648, "right", s_int2)  # into the trucks' box P1
    turn(TRUCK_BOX_X + 12, 648, "right", s_after(TRUCK_BOX_X, TRUCK_BOX_BOTTOM, s_int2))  # out of it, east
else:
    turn(BOX_ROUTE_X, 1060, "right", s_int2)  # into the box pad
    turn(BOX_ROUTE_X + 12, 1060, "right", s_after(BOX_ROUTE_X, BOX_ROUTE_TOP, s_int2))  # out of it, west
turn(1101, 1060, "right", s_int2)     # up the south leg
turn(1101, 640, "left", s_int3 - 5)   # intersection 3
turn(160, 610, "left", s_int3)        # the gore -> left road
turn(80, 1100, "left", s_int3)        # onto the bottom lane
turn(2066, 1100, "left", s_int3 + 100)  # up the right road
turn(2066, 560, "left", s_int3 + 100)   # onto the parking road
turn(1101, 560, "right", s_int4 - 5)  # intersection 4
TURNS.sort(key=lambda t: t["s"])

# ----------------------------------------------------------------------------- markings
lines = []
polys = []
texts = []


def add_line(pts_px, width=0.12, dash=None, color="white"):
    lines.append({"w": width, "p": wl(pts_px), "dash": dash, "color": color})


def add_rect_px(x0, y0, x1, y1):
    polys.append(wl([(x0, y0), (x1, y0), (x1, y1), (x0, y1)]))


def add_stop_line(l, width=0.40):
    a = np.array(px_of(l["a"]))
    b = np.array(px_of(l["b"]))
    d = (b - a) / np.linalg.norm(b - a)
    n = np.array([-d[1], d[0]]) * width * S / 2
    polys.append(wl([tuple(a + n), tuple(b + n), tuple(b - n), tuple(a - n)]))


def zebra(x0, y0, x1, y1, along, stripe=0.5, gap=0.55):
    """Stripes parallel to the traffic direction `along` ('x' or 'y') spread across the other axis."""
    if along == "x":
        span = (y1 - y0) / S
        n = int((span + gap) // (stripe + gap))
        off = (span - (n * stripe + (n - 1) * gap)) / 2
        for i in range(n):
            a = y0 + (off + i * (stripe + gap)) * S
            add_rect_px(x0, a, x1, a + stripe * S)
    else:
        span = (x1 - x0) / S
        n = int((span + gap) // (stripe + gap))
        off = (span - (n * stripe + (n - 1) * gap)) / 2
        for i in range(n):
            a = x0 + (off + i * (stripe + gap)) * S
            add_rect_px(a, y0, a + stripe * S, y1)


zebra(1083, 95, 1146, 174, "x", 0.58, 0.42)
# The crossings at the intersection have seven stripes each too, as on the scheme.
zebra(1020, 524, 1128, 572, "y", 0.62, 0.72)
zebra(1024, 664, 1128, 710, "y", 0.62, 0.72)
zebra(952, 580, 1016, 658, "x", 0.45, 0.52)
zebra(1139, 578, 1203, 656, "x", 0.45, 0.52)

for e in EX:
    for key in ("stop_line", "finish_line"):
        if key in e and e["type"] != "intersection":  # the intersection's four are below
            add_stop_line(e[key])
    if e["type"] == "start":
        add_stop_line(e["start_line"], 0.5)
    # The estakada has only its STOP line painted; the fixation line (how far
    # back the whole vehicle must stand) is the examiner's rule, not a marking.
# The cars' box and the trucks' box P1, painted alike on both routes.
for _fx, _lx, _y0, _y1 in ((BOX_FIX_X, BOX_LIMIT_X, _BY0, _BY1), (TBOX_FIX_X, TBOX_LIMIT_X, _TBY0, _TBY1)):
    add_stop_line(line((_fx, _y0), (_fx, _y1)), FIX_WIDTH)
    add_line([(_lx, _y0), (_lx, _y1)], BOX_LIMIT_WIDTH, color="yellow")
# Every parking pocket has its fixation band, the same distance from its kerb.
for _k in POCKETS_PX:
    _fy = _k[1] + round(0.80 * S)
    add_stop_line(line((_k[0] + 6, _fy), (_k[2] - 6, _fy)), FIX_WIDTH)
_fy = TRUCK_POCKET_PX[3] - round(0.80 * S)
add_stop_line(line((TRUCK_POCKET_PX[0] + 6, _fy), (TRUCK_POCKET_PX[2] - 6, _fy)), FIX_WIDTH)
for l in INTERSECTION["stop_lines"].values():
    add_stop_line(l)

# Painted words are readable by the driver the marking addresses.
texts.append({"text": "СТАРТ", "pos": w(1448, 136), "yaw": HEAD["W"], "size": 2.1})
# Condensed ("squeeze" on the word's length) to stay between the lane's edge lines, as on the scheme.
texts.append({"text": "ФИНИШ", "pos": w(1855, 367), "yaw": HEAD["E"], "size": 2.1, "squeeze": 0.75})

# Start box and the stop-line lane box on the top road.
add_line([(1170, 95), (1419, 95)], 0.15)
# The parking lot north of the finish road: a solid outline that shares its top
# edge with the start box and ends in a rounded head at the east end.
LOT_HEAD_PX = [(1882, 178), (1922, 187), (1950, 205), (1966, 231), (1970, 254), (1968, 279),
               (1955, 300), (1930, 316), (1885, 328)]
add_line([(1157, 178)] + LOT_HEAD_PX + [(1138, 328)], 0.15)


def arc_px(cx, cy, rx, ry, a0, a1, n=10):
    return [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + ry * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


# Outer edge line, 0.45 m inside the fence; the scheme rounds it at the two
# west corners (top-left r ~ 6.5 m, bottom-left r ~ 4.8 m) and keeps the east
# corners square.
_FI = 0.45 * S
_FX0, _FY0, _FX1, _FY1 = FENCE_PX[0] + _FI, FENCE_PX[1] + _FI, FENCE_PX[2] - _FI, FENCE_PX[3] - _FI
FENCE_LINE_PX = ([(_FX1, _FY0), (_FX1, _FY1)] + arc_px(_FX0 + 58, _FY1 - 58, 58, 58, 90, 180) +
                 arc_px(_FX0 + 78, _FY0 + 78, 78, 78, 180, 270))


# Lane dividers.
add_line([(1172, 134), (1417, 134)], 0.12)                               # start box: solid
add_line([(1146, 134), (1165, 134)], 0.12)                               # stop line to crossing
# Top road: a solid divider that bends round the top-left corner into the
# left road, where it turns dashed.
add_line([(1080, 134), (210, 134)] + arc_px(210, 239, 105, 105, 270, 180), 0.12)
# Dash and gap as measured on the scheme (each road has its own).
add_line([(105, 249), (105, 428)], 0.12, dash=[1.05, 0.67])              # left road
add_line([(1216, 372), (1839, 372)], 0.12, dash=[3.0, 3.28])             # finish road, up to the word
add_line([(1254, 574), (2026, 574)], 0.12, dash=[1.7, 1.6])              # parallel road
# North leg: the divider runs up from the stop line and splits into two curves,
# one to the nose of the island west of it, one to the corner of the parking lot.
add_line(arc_px(1138, 400, 60, 70, -90, -180) + [(1078, 512)], 0.12)
add_line([(955, 220.5), (974, 221.2), (982, 222.3), (990, 223.7), (998, 225.6), (1006, 228), (1014, 231),
          (1022, 234.6), (1030, 238.9), (1038, 243.6), (1046, 249), (1054, 255.6), (1059.7, 261), (1064.4, 266.2),
          (1068, 271.3), (1071, 276.5), (1073.4, 281.7), (1075.4, 287), (1077, 293), (1078, 300), (1078, 400)], 0.12)
add_line([(1075, 724), (1080, 1040)], 0.12)                               # south leg divider, to the gore's tip
# One solid line runs from the road north of the zmeyka, down the left road
# (between its two lanes) and along the bottom road, with rounded corners.
add_line([(938, 621), (186, 621)] + arc_px(186, 701, 80, 80, 270, 180) +
         arc_px(160, 1040, 53, 55, 180, 90) + [(1020, 1095)], 0.12)
# One solid line from the east approach of the intersection along the parallel
# road, down the right road and back along the bottom road, with rounded corners.
add_line([(1226, 617), (1975, 617)] + arc_px(1975, 682, 65, 65, 270, 360) +
         arc_px(1980, 1035, 60, 59, 0, 90) + [(1140, 1094)], 0.12)

# Hatched gore areas.


HATCH_POLYS = []


def hatch(poly_px, spacing_m=1.4, angle_deg=45, width=0.3, outline=None):
    """Stripes over a polygon and its outline: closed, or the given open line."""
    poly = Polygon(poly_px)
    HATCH_POLYS.append(poly)
    minx, miny, maxx, maxy = poly.bounds
    diag = math.hypot(maxx - minx, maxy - miny)
    cx, cy = (minx + maxx) / 2, (miny + maxy) / 2
    a = math.radians(angle_deg)
    d = np.array([math.cos(a), math.sin(a)])
    n = np.array([-d[1], d[0]])
    k = -diag / 2
    while k < diag / 2:
        c = np.array([cx, cy]) + n * k
        ls = LineString([tuple(c - d * diag), tuple(c + d * diag)]).intersection(poly)
        for g in ([ls] if ls.geom_type == "LineString" else getattr(ls, "geoms", [])):
            if g.length > 3:
                add_line(list(g.coords), width)
        k += spacing_m * S
    add_line(outline or list(poly.exterior.coords), 0.15)


# West gore between the two curved lane lines (left road / zmeyka road).
# Open towards the island: its two sides run on into the island's edge lines.
_GORE_N = [(62, 501), (75, 512), (88, 521), (100, 527), (125, 535), (150, 541), (175, 545), (200, 547), (214, 548)]
_GORE_S = [(214, 585), (195, 586), (180, 587), (150, 590), (122, 595), (100, 602), (88, 609), (75, 622), (62, 640)]
hatch(_GORE_N + [(210, 567)] + _GORE_S, 1.4, -45,
      outline=[(236, 585.2)] + _GORE_S + _GORE_N + [(236, 547.7)])
# East end of the parallel-parking road: full lane width, next to the island.
hatch([(2033, 403), (2089, 403), (2089, 534), (2033, 534)], 0.9, 16)
# Bottom road: the south-leg divider splits into two curved lines.
hatch([(1080, 1040), (1090, 1051), (1100, 1062), (1110, 1072), (1120, 1081), (1135, 1090), (1150, 1095),
       (1005, 1095), (1030, 1086), (1050, 1078), (1062, 1066), (1070, 1056), (1076, 1047)], 0.9, 7)

# Parking slots: 8 angled bays at the top, fitted to the scheme (7.0 x 8.9 m,
# 7.3 m apart). The outline runs once more over its first side so every corner
# gets a mitred join.
BAY_TOP_LEFT_PX = (1250.5, 182.5)
BAY_TOP_PX = (75.8, 12.5)
BAY_SIDE_PX = (-34.2, 91.8)
BAY_PITCH_PX = 80.0
for k in range(8):
    ax, ay = BAY_TOP_LEFT_PX[0] + k * BAY_PITCH_PX, BAY_TOP_LEFT_PX[1]
    a = (ax, ay)
    b = (ax + BAY_TOP_PX[0], ay + BAY_TOP_PX[1])
    c = (b[0] + BAY_SIDE_PX[0], b[1] + BAY_SIDE_PX[1])
    d = (ax + BAY_SIDE_PX[0], ay + BAY_SIDE_PX[1])
    add_line([a, b, c, d, a, b], 0.12)

# Arrows: (x, y px, heading, kind[, turn]). kind: S, L, R, SL, SR; heading: N, W, S, E
# or a yaw in degrees; turn: how far the arrow bends (90 deg unless given).
# Positions and kinds are the scheme's, and the exam route obeys every one of them.
ARROWS = [
    (1258, 115, "W", "S"), (1258, 156, "W", "S"),
    (238, 115, "W", "L"), (238, 156, "W", "L"),
    (132, 352, "S", "L"), (84, 468, "S", "L"),
    (212, 606, "W", "L"),
    (884, 250, "E", "R"), (890, 388, "E", "R"),
    (1049, 466, "S", "S"),
    (1200, 351, "E", "S"), (1616, 351, "E", "S"), (1201, 390, "E", "SR"), (1616, 390, "E", "S"),
    (1532, 553, "W", "SR"), (1536, 598, "W", "S"),
    (1790, 553, "W", "SR"), (1790, 600, "W", "S"), (1995, 553, "W", "SR"), (2005, 600, "W", "S"),
    (1278, 596, "W", "R"),
    (1294, 638, "E", "SR"), (1746, 638, "E", "SR"),
    (1925, 660, "E", "R"),
    (304, 693, -39, "R", 51), (688, 676, -37.5, "R", 52.5),  # zmeyka exits, slantwise to the right
    (876, 640, "E", "S"),
    (730, 1068, "W", "R"), (967, 1064, "W", "SR"),
    (1205, 1064, "W", "R"),
    (1450, 1070, "W", "SR"), (1853, 1070, "W", "SR"),
    (372, 1116, "E", "S"), (1215, 1116, "E", "S"), (1920, 1112, "E", "L"),
    (2063, 725, "N", "L"), (2012, 945, "S", "R"),
    (1102, 760, "N", "L"),
    (1050, 966, "S", "R"),
    (82, 1058, "S", "L"),
]
arrows = [{"pos": w(x, y), "yaw": HEAD.get(h, h), "kind": k, **({"turn": t[0]} if t else {})}
          for x, y, h, k, *t in ARROWS]

# Railway across the left road, as on the scheme: one track, i.e. two rails (drawn as
# geometry in the game) on seven sleepers, from the fence line to the east kerb.
railway = {"rails": [line((FENCE_PX[0], 965), (168, 965)), line((FENCE_PX[0], 987), (168, 987))],
           "sleepers": [line((x, 957), (x, 995)) for x in (58.3, 74.6, 90.9, 107.2, 123.5, 139.8, 156.1)],
           "sleeper_width": 0.43}

# ----------------------------------------------------------------------------- estakada
# Deck spans the top road between x=946 (foot) and x=355 (foot), crest ~x=695.
EST = {
    "x_foot_east": w(946, 0)[0], "x_crest_east": w(725, 0)[0], "x_crest_west": w(665, 0)[0], "x_foot_west": w(355, 0)[0],
    "z_north": w(0, 90)[1], "z_south": w(0, 181)[1],
    "height": 1.8, "rail_height": 0.8,
}

# ----------------------------------------------------------------------------- signs
SIGNS = []


_ISLANDS_INSET = islands_union_px.buffer(-0.6 * S)


def sign(code, x, y, heading, plates=(), height=2.1, size=0.7):
    """heading: direction of the traffic the sign is for. A sign placed on the
    asphalt inside the fence is moved onto the nearest island (0.6 m in from
    the kerb) — poles never stand on the carriageway."""
    from shapely.ops import nearest_points

    p = Point(x, y)
    inside_fence = FENCE_PX[0] < x < FENCE_PX[2] and FENCE_PX[1] + 8 < y < FENCE_PX[3]
    if inside_fence and not islands_union_px.contains(p):
        q = nearest_points(_ISLANDS_INSET, p)[0]
        if q.distance(p) < 4.0 * S:
            x, y = q.x, q.y
    SIGNS.append({"code": code, "pos": w(x, y), "yaw": HEAD[heading], "plates": list(plates), "height": height,
                  "size": size})


# Top road (westbound): the right-hand side is the north fence line.
sign("3.24-20", 1425, 84, "W", plates=("start",))  # start: 20 km/h zone
sign("4.1.1", 1263, 84, "W")                      # start: straight on
sign("5.16.1", 1150, 84, "W")                     # pedestrian crossing
sign("2.5", 1176, 84, "W")
sign("1.14", 938, 84, "W")                        # steep ascent (estakada)
# STOP stands at the hill stop line, as in the exercise picture (the scheme draws it on the crest).
sign("2.5", HILL_STOP_X - 2, 91.5, "W")
sign("1.13", 616, 91.5, "W")                      # steep descent
# Scheme icons are drawn rotated so that the top of the sign points the way its
# traffic drives; a map arrow is read in that frame (down for southbound = straight).
# Left road, southbound: trucks (plate 7.4.1) turn left into the first 90°
# corridor, cars (7.4.3) go on and turn left into the second one.
sign("4.1.3", 38, 358, "S", plates=("7.4.1",))
sign("4.1.1", 14, 358, "S", plates=("7.4.3",))
sign("4.1.3", 23, 490, "S", plates=("7.4.3",))
sign("1.12.2", 224, 482, "E")                     # 90° corridor (upper): first turn left
sign("1.12.2", 523, 564, "E")                     # 90° corridor (lower): first turn left
sign("4.1.3", 266, 566, "W")                      # the gore: left onto the left road
sign("4.1.2", 892, 293, "E")                      # top loop: right
sign("3.19", 936, 317, "E")
sign("4.1.2", 934, 414, "E")                      # onto the north leg: right, yield
sign("2.4", 934, 430, "E")
sign("4.1.1", 1000, 440, "S")                     # north approach: straight (pass 1)
# The trucks' pocket in the finish-road island: parking on the carriageway
# along the kerb (7.6.1), trucks only (7.4.1), as on the scheme.
sign("5.15", 1202, 436, "E", plates=("7.6.1", "7.4.1"))
# Before the boxes: trucks (plate 7.4.1) and cars (7.4.3) have their own
# boxes, as on the scheme. Eastbound on the box road: trucks right into the
# wide P1, cars straight on; at the next island cars may turn right into their
# box. Westbound on the bottom road: cars may turn right into the two car boxes
# open to the south, trucks go straight on.
sign("4.1.2", 1266, 672, "E", plates=("7.4.1", "4.1.1", "7.4.3"), height=2.9)
sign("4.1.1", 1743, 665, "E", plates=("7.4.1", "4.1.4", "7.4.3"), height=2.9)
sign("4.1.4", 1350, 1030, "W", plates=("7.4.3", "4.1.1", "7.4.1"), height=2.9)
sign("4.1.4", 1797, 1030, "W", plates=("7.4.3", "4.1.1", "7.4.1"), height=2.9)
sign("1.12.2", 910, 955, "N")                     # zmeyka B entrance (as on the scheme)
sign("1.12.2", 690, 955, "N")                     # zmeyka A entrance
# Westbound on the bottom road, at zmeyka B's mouth (the scheme's pair): cars
# (7.4.3) turn right into B, trucks (7.4.1) go straight on to A; at A's mouth
# trucks turn right into it.
sign("4.1.2", 945, 1000, "W", plates=("7.4.3", "4.1.1", "7.4.1"), height=2.9)
sign("4.1.2", 696, 997, "W", plates=("7.4.1",))
sign("2.4", 720, 695, "N")                        # zmeyka B exit: yield, turn right
sign("4.1.2", 703, 712, "N")
sign("2.4", 380, 700, "N")                        # zmeyka A exit: yield, turn right
sign("4.1.2", 362, 718, "N")
sign("3.18.1", 572, 672, "E")                     # no right turn into zmeyka A
sign("5.15", 1382, 760, "S")                      # boxes
sign("5.15", 1769, 753, "S")
sign("5.15", 1359, 994, "N")
sign("5.15", 1762, 991, "N")
sign("2.4", 1517, 700, "N")                       # box exits (north): yield, right only
sign("4.1.2", 1517, 718, "N")
sign("2.4", 1876, 716, "N")
sign("4.1.2", 1876, 734, "N")
sign("4.1.2", 1245, 980, "S")                     # box exits (south): right only, yield
sign("2.4", 1245, 997, "S")
sign("4.1.2", 1650, 1001, "S")
sign("2.4", 1650, 1018, "S")
sign("4.1.1", 1178, 1006, "N")                    # south leg, northbound
sign("4.1.3", 1148, 759, "N")                     # south approach: left
sign("4.1.2", 1943, 702, "E")
# Parallel pockets: parking along the kerb on the carriageway (7.6.1), cars only.
sign("5.15", 1990, 520, "W", plates=("7.6.1", "7.4.3"))
sign("5.15", 1740, 520, "W", plates=("7.6.1", "7.4.3"))
sign("5.15", 1490, 520, "W", plates=("7.6.1", "7.4.3"))
sign("4.1.3", 2110, 554, "N")                     # right road: left onto the parking road
sign("1.3.1", 38, 900, "S")                       # railway (St Andrew's cross)
sign("2.5", 38, 925, "S")
sign("1.2", 38, 790, "S")
sign("4.1.3", 36, 1069, "S")                      # left road: left onto the bottom road
sign("3.24-40", 418, 1150, "E")                   # acceleration section
sign("4.7-20", 430, 1150, "E", height=1.35)
sign("3.24-20", 1325, 1150, "E")
sign("4.1.3", 2004, 1150, "E")                    # bottom road: left up the right road
sign("finish", 1862, 424, "E")                    # the plate beside the FINISH line

# Mandatory-direction signs before the junction turns of the exam route that
# the scheme's own signs above leave uncovered (heading = the traffic they are
# for; placed on its right-hand side).
sign("4.1.2", 1995, 1010, "S")                    # right road -> inner bottom lane (right)
sign("4.1.2", 900, 1040, "W")                     # inner bottom lane -> zmeyka B (right)
sign("4.1.1", 880, 672, "E")                      # intersection, west approach: straight (pass 2)
sign("4.1.2", 1005, 963, "S")                     # south leg -> inner bottom lane (right)
sign("4.1.2", 1240, 518, "W")                     # intersection, east approach: right (pass 4)

LIGHTS = [
    {"id": "N", "pos": w(998, 500), "yaw": HEAD["S"], "group": "NS"},
    {"id": "S", "pos": w(1148, 736), "yaw": HEAD["N"], "group": "NS"},
    {"id": "W", "pos": w(918, 676), "yaw": HEAD["E"], "group": "EW"},
    {"id": "E", "pos": w(1205, 557), "yaw": HEAD["W"], "group": "EW"},
]

# Lamp posts where the scheme shows them (the pole foot, next to the fence; the
# scheme is a perspective render, so the lamp heads lean away from its centre).
LAMP_POSTS = wl([(608, 50), (1350, 80), (2025, 80), (2110, 395), (2110, 888), (2021, 1145), (1346, 1145),
                 (670, 1142), (40, 1120), (45, 630), (45, 138)])


def check_street_furniture():
    """Poles must never stand in the car's way: at least 1.3 m from the route
    centre line, and on an island, on the estakada edge or outside the fence."""
    fence_poly = Polygon([(FENCE_PX[0], FENCE_PX[1]), (FENCE_PX[2], FENCE_PX[1]),
                          (FENCE_PX[2], FENCE_PX[3]), (FENCE_PX[0], FENCE_PX[3])])
    items = [("sign " + s_["code"], s_["pos"]) for s_ in SIGNS] + [("light " + l_["id"], l_["pos"]) for l_ in LIGHTS]
    problems = 0
    for label, pos in items:
        p = Point(*px_of(pos))
        d = ROUTE_LS.distance(p) / S
        on_island = islands_union_px.buffer(1.0).contains(p)
        outside = not fence_poly.contains(p) or p.y < FENCE_PX[1] + 8
        if d < 1.3 or not (on_island or outside):
            problems += 1
            print(f"WARNING: {label} at px {tuple(round(v) for v in px_of(pos))}: {d:.2f} m from the route, "
                  f"{'island' if on_island else ('outside' if outside else 'ON THE ROAD')}")
    return problems

# ----------------------------------------------------------------------------- grids
GRID_CELL = 0.1
fx0, fy0, fx1, fy1 = FENCE_PX
margin_m = 6.0
gx0 = (fx0 - CX) / S - margin_m
gz0 = (fy0 - CY) / S - margin_m
gw = int(((fx1 - fx0) / S + 2 * margin_m) / GRID_CELL)
gh = int(((fy1 - fy0) / S + 2 * margin_m) / GRID_CELL)


def grid_poly(poly_world):
    return np.array([[(x - gx0) / GRID_CELL, (z - gz0) / GRID_CELL] for x, z in poly_world], np.int32)


SURF = {"asphalt": 0, "concrete": 1, "curb": 2, "grass": 3, "outside": 4}
surface = np.full((gh, gw), SURF["outside"], np.uint8)
fence_w = [w(fx0, fy0), w(fx1, fy0), w(fx1, fy1), w(fx0, fy1)]
cv2.fillPoly(surface, [grid_poly(fence_w)], SURF["asphalt"])
for p in pads_out:
    cv2.fillPoly(surface, [grid_poly(p)], SURF["concrete"])
island_mask = np.zeros_like(surface)
for isl in islands_w:
    cv2.fillPoly(island_mask, [grid_poly(isl)], 1)
curb_cells = int(round(0.25 / GRID_CELL))
inner = cv2.erode(island_mask, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * curb_cells + 1, 2 * curb_cells + 1)))
surface[island_mask == 1] = SURF["curb"]
surface[inner == 1] = SURF["grass"]
import zlib  # noqa: E402

if not TRUCK:
    (GRID_DIR / "surface.bin").write_bytes(zlib.compress(surface.tobytes(), 9))

# Distance (cm, clamped 255) from every cell's centre to the nearest island (kerb
# face): the control lines are painted 0.35 m off the kerbs. Measured on the
# outlines themselves; the raster (up to 0.15 m off) only picks the cells near one.
dist = np.full((gh, gw), 255.0)
_near = cv2.distanceTransform(1 - island_mask, cv2.DIST_L2, 5) * GRID_CELL < 2.8
_iz, _ix = np.nonzero(_near)
_centres = shapely.points(gx0 + (_ix + 0.5) * GRID_CELL, gz0 + (_iz + 0.5) * GRID_CELL)
dist[_near] = shapely.distance(_centres, unary_union([Polygon(i).buffer(0) for i in islands_w])) * 100.0
if not TRUCK:
    (GRID_DIR / "edge_distance.bin").write_bytes(
        zlib.compress(np.clip(np.rint(dist), 0, 255).astype(np.uint8).tobytes(), 9))

# ----------------------------------------------------------------------------- output
route_w = [w(x, y) for x, y in ROUTE_PX]
data = {
    "version": 1,
    "source": "reference/scheme_landscape.jpg",
    "px_per_m": S,
    "fence": fence_w,
    "islands": islands_w,
    "pads": pads_out,
    "estakada": EST,
    "markings": {"lines": lines, "polys": polys, "texts": texts, "arrows": arrows,
                 "edge_offset": EDGE_OFFSET, "edge_width": EDGE_WIDTH, "fence_line": wl(FENCE_LINE_PX),
                 # The zmeyka's control lines (the kerb edge lines on its two pads) are yellow.
                 "edge_yellow": [wl(list(Polygon([px_of(q) for q in pads_out[k]]).buffer(0.6 * S, join_style=2)
                                          .simplify(0.1 * S).exterior.coords)[:-1]) for k in ZMEYKA_PADS],
                 # As on the scheme, the kerb edge line stops at each parking pocket:
                 # none inside the pocket and none across its mouth. Across the back
                 # of the box the yellow limit line takes its place.
                 "edge_skip": [wl([(x0, y0), (x1 + 1, y0), (x1 + 1, y1 + 5), (x0, y1 + 5)])
                               for x0, y0, x1, y1 in POCKETS_PX] +
                              [wl([(BOX_KERB_X - 0.3 * S, _BY0), (BOX_LIMIT_X + 0.3 * S, _BY0),
                                   (BOX_LIMIT_X + 0.3 * S, _BY1), (BOX_KERB_X - 0.3 * S, _BY1)]),
                               wl([(TBOX_LIMIT_X - 0.3 * S, _TBY0), (TBOX_KERB_X + 0.3 * S, _TBY0),
                                   (TBOX_KERB_X + 0.3 * S, _TBY1), (TBOX_LIMIT_X - 0.3 * S, _TBY1)])]},
    "railway": railway,
    "signs": SIGNS,
    "lights": LIGHTS,
    "lamp_posts": LAMP_POSTS,
    "route": {"points": route_w, "step": 0.5, "length": round(ROUTE_LS.length / S, 2), "turns": TURNS},
    "exercises": EX,
    "order": ORDER,
    "intersection": INTERSECTION,
    "grids": {"origin": [round(gx0, 3), round(gz0, 3)], "cell": GRID_CELL, "width": gw, "height": gh,
              "surface": "res://data/surface.bin", "edge_distance": "res://data/edge_distance.bin",
              "surface_ids": SURF},
}
OUT.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
print(f"route {data['route']['length']:.0f} m, {len(EX)} exercises, {len(lines)} lines, {len(polys)} polys, "
      f"{len(arrows)} arrows, {len(SIGNS)} signs -> {OUT} ({OUT.stat().st_size // 1024} KB)")
print("order:", " -> ".join(ORDER))

# ----------------------------------------------------------------------------- validation
bad = []
for i, (x, y) in enumerate(ROUTE_PX):
    d = islands_union_px.distance(Point(x, y)) / S
    inside = islands_union_px.contains(Point(x, y))
    if inside or d < CAR_HALF_WIDTH_M:
        bad.append((i, round(x), round(y), round(d, 2)))
if bad:
    print(f"WARNING: {len(bad)} route samples closer than {CAR_HALF_WIDTH_M} m to an island, e.g. {bad[:12]}")
else:
    print("route clearance OK")
# A hatched gore is not to be driven on: the car body must stay off every one.
_gore_hits = [round(ROUTE_LS.distance(g) / S, 2) for g in HATCH_POLYS if ROUTE_LS.distance(g) < CAR_HALF_WIDTH_M * S]
if _gore_hits:
    print(f"WARNING: the route runs over a hatched gore (distances {_gore_hits} m)")
else:
    print("route clear of the hatched gores OK")
if check_street_furniture() == 0:
    print("signs and lights clear of the route OK")

if "--debug" in sys.argv:
    img = cv2.imread(str(SCHEME))
    for isl in islands_px:
        cv2.polylines(img, [np.array(isl.exterior.coords, np.int32)], True, (0, 0, 255), 1)
    cv2.polylines(img, [np.array(ROUTE_PX, np.int32)], False, (255, 0, 255), 2)
    for i in range(0, len(ROUTE_PX), 40):
        cv2.circle(img, (int(ROUTE_PX[i][0]), int(ROUTE_PX[i][1])), 2, (255, 255, 0), -1)
    for e in EX:
        for key in ("stop_line", "start_line", "end_line", "fixation_line", "finish_line", "entry_line"):
            if key in e:
                a, b = px_of(e[key]["a"]), px_of(e[key]["b"])
                cv2.line(img, (int(a[0]), int(a[1])), (int(b[0]), int(b[1])), (0, 255, 255), 2)
        p = ROUTE_PX[min(len(ROUTE_PX) - 1, int(e["s0"] / 0.5))]
        cv2.putText(img, e["id"], (int(p[0]) + 4, int(p[1]) - 4), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 0, 0), 2)
        cv2.putText(img, e["id"], (int(p[0]) + 4, int(p[1]) - 4), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (255, 255, 255), 1)
    for t in TURNS:
        p = ROUTE_PX[min(len(ROUTE_PX) - 1, int(t["s"] / 0.5))]
        cv2.circle(img, (int(p[0]), int(p[1])), 5, (0, 200, 0) if t["dir"] == "left" else (200, 120, 0), -1)
    for i, b in enumerate(bad[:200]):
        cv2.circle(img, (b[1], b[2]), 4, (0, 0, 255), -1)
    for s_ in SIGNS:
        p = px_of(s_["pos"])
        cv2.rectangle(img, (int(p[0]) - 3, int(p[1]) - 3), (int(p[0]) + 3, int(p[1]) + 3), (255, 0, 0), -1)
    _dbg = "debug_course_truck.png" if TRUCK else "debug_course.png"
    cv2.imwrite(str(ROOT / "reference" / _dbg), img)
    print("debug -> reference/" + _dbg)
