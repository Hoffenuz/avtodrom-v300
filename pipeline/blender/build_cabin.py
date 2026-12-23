"""
The cabin as the driver sees it, one mesh per car (game/assets/cars/cabin/<car>.glb).

    blender -b --python pipeline/blender/build_cabin.py -- [car ...]

The car models were made to be looked at from outside: from the seat their body
is one skin whose inside is not drawn (no roof, no doors), with gaps the road
shows through and bright outside trim round the windows. The driver's head only
turns, it never moves, so what can be seen from that one point is known exactly:

  * rays are cast from the eye in every direction the head can turn to. What
    they hit without passing a window is the cabin: it is kept, turned to face
    the eye whatever side was hit, and drawn as trim / headliner. What they hit
    through a window (bonnet, mirrors, wipers) keeps its own material, except
    right at the glass (the window's outer frame): dark rubber;
  * directions that meet neither the car nor a window are holes: closed;
  * everything the rays never meet is left out (the cabin costs a phone less
    than the whole car did);
  * each vertex carries the daylight that reaches it through the windows
    (vertex colour), so the cabin is drawn without any light of its own.
"""
import json
import math
import struct
import sys
from pathlib import Path

import bpy  # noqa: F401  (mathutils comes with it)
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
CARS = ROOT / "game/assets/cars"
OUT = CARS / "cabin"
# id -> (model, eye offset from SteeringPivot: car.gd MODELS "eye_offset")
SPEC = {
    "nexia2": ("nexia2/nexia2.glb", (-0.01, 0.34, 0.52)),
    "cobalt_at": ("cobalt/cobalt.glb", (-0.01, 0.34, 0.52)),
    "gentra": ("gentra/gentra.glb", (-0.01, 0.34, 0.52)),
    "onix": ("onix/onix.glb", (-0.01, 0.34, 0.52)),
    "gazelle": ("gazelle/gazelle.glb", (-0.01, 0.42, 0.55)),
}
# What turns or is drawn by itself, and what cannot be seen from the seat.
SKIP = ("SteeringWheel", "CollisionHull", "Gauge", "Spin_", "Hub_", "Lamp_", "LampGlass")
OWN = ("interior", "interior_light", "interior_black", "dash", "dash_panel", "dash_trim", "headliner")
YAW, PITCH_LO, PITCH_HI, STEP = 140.0, -80.0, 70.0, 0.2  # degrees; + yaw = left, + pitch = up
FRAME = 0.10  # m behind the glass: the window's outer frame
DOME = 2.5  # degrees: cell of the backstop behind the trim (cracks finer than the rays)
LIGHT_RAYS = 64

CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def read_glb(path):
    b = path.read_bytes()
    n = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + n])
    data = b[20 + n + 8:]

    def acc(i):
        a = j["accessors"][i]
        v = j["bufferViews"][a["bufferView"]]
        dt, nc = CT[a["componentType"]], NC[a["type"]]
        off = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        size = np.dtype(dt).itemsize * nc
        stride = v.get("byteStride", size)
        raw = np.frombuffer(data, np.uint8, stride * (a["count"] - 1) + size, off)
        if stride != size:
            idx = (np.arange(a["count"])[:, None] * stride + np.arange(size)[None]).ravel()
            raw = raw[idx]
        out = np.frombuffer(raw.tobytes(), dt).reshape(a["count"], nc)
        return out[:, 0] if nc == 1 else out

    def local(nd):
        if "matrix" in nd:
            return np.array(nd["matrix"]).reshape(4, 4).T
        m = np.eye(4)
        x, y, z, w = nd.get("rotation", (0, 0, 0, 1))
        m[:3, :3] = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                              [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                              [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
        m[:3, :3] = m[:3, :3] * np.array(nd.get("scale", (1, 1, 1)))
        m[:3, 3] = nd.get("translation", (0, 0, 0))
        return m

    nodes = []

    def walk(i, parent):
        nd = j["nodes"][i]
        m = parent @ local(nd)
        nodes.append((nd.get("name", ""), m, nd.get("mesh")))
        for c in nd.get("children", []):
            walk(c, m)

    for r in j["scenes"][j.get("scene", 0)]["nodes"]:
        walk(r, np.eye(4))
    mats = [m["name"].split(".")[0] for m in j["materials"]]
    parts = []
    for name, m, mesh in nodes:
        if mesh is None:
            continue
        for p in j["meshes"][mesh]["primitives"]:
            pos = acc(p["attributes"]["POSITION"]).astype(float)
            nor = acc(p["attributes"]["NORMAL"]).astype(float)
            tri = acc(p["indices"]).astype(np.int64).reshape(-1, 3)
            parts.append((name, mats[p["material"]] if "material" in p else "",
                          pos @ m[:3, :3].T + m[:3, 3], nor @ m[:3, :3].T, tri))
    pivot = next(m[:3, 3] for name, m, _ in nodes if name == "SteeringPivot")
    return parts, pivot


def direction(yaw, pitch):
    y, p = np.broadcast_arrays(np.radians(yaw), np.radians(pitch))
    return np.stack([-np.sin(y) * np.cos(p), np.sin(p), -np.cos(y) * np.cos(p)], -1)


def grow(mask, n=1):
    for _ in range(n):
        m = mask.copy()
        m[1:] |= mask[:-1]
        m[:-1] |= mask[1:]
        m[:, 1:] |= mask[:, :-1]
        m[:, :-1] |= mask[:, 1:]
        mask = m
    return mask


def fill_depth(depth):
    """Holes (nan) take the mean depth of what is round them, ring by ring."""
    d = depth.copy()
    while np.isnan(d).any():
        s = np.zeros_like(d)
        c = np.zeros_like(d)
        ok = ~np.isnan(d)
        v = np.where(ok, d, 0.0)
        for ax, sh in ((0, 1), (0, -1), (1, 1), (1, -1)):
            rv, ro = np.roll(v, sh, ax), np.roll(ok, sh, ax)
            edge = [slice(None)] * 2
            edge[ax] = 0 if sh == 1 else -1
            ro[tuple(edge)] = False
            s += np.where(ro, rv, 0.0)
            c += ro
        new = (~ok) & (c > 0)
        if not new.any():
            break
        d[new] = s[new] / c[new]
    return d


def build(car):
    model, off = SPEC[car]
    parts, pivot = read_glb(CARS / model)
    eye = pivot + np.array(off)
    P, N, T, M, names = [], [], [], [], []
    gP, gT = [], []
    base = gbase = 0
    for name, mat, pos, nor, tri in parts:
        if name.startswith(SKIP):
            continue
        if mat == "window":
            a, b, c = (pos[tri[:, k]] for k in range(3))
            n = np.cross(b - a, c - a)
            n /= np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]
            mid = (a + b + c) / 3
            # A sunroof is closed: headliner.
            roof = (np.abs(n[:, 1]) > 0.93) & (mid[:, 1] > eye[1] + 0.08) & (np.abs(mid[:, 2] - eye[2]) < 1.2)
            gP.append(pos)
            gT.append(tri[~roof] + gbase)
            gbase += len(pos)
            tri = tri[roof]
            if not len(tri):
                continue
            mat = "roofglass"
        if mat == "lamp_glass":
            continue
        P.append(pos)
        N.append(nor)
        T.append(tri + base)
        M += [mat] * len(tri)
        names += [name] * len(tri)
        base += len(pos)
    P, N, T = np.concatenate(P), np.concatenate(N), np.concatenate(T)
    M, names = np.array(M), np.array(names)
    if car == "onix":
        # The model has no right door card: the left one, mirrored (and the
        # shreds of the right one dropped).
        c = P[T].mean(1)
        own = np.isin(M, OWN) & (names == "Interior")
        door = own & (c[:, 1] > 0.3) & (c[:, 1] < 1.06) & (c[:, 2] > -0.72) & (c[:, 2] < 1.1)
        left, right = door & (c[:, 0] < -0.60), door & (c[:, 0] > 0.60)
        print("   door card: %d triangles mirrored, %d dropped" % (left.sum(), right.sum()))
        flip = np.array([-1.0, 1.0, 1.0])
        T2 = T[left][:, [0, 2, 1]] + len(P)
        P, N = np.concatenate([P, P * flip]), np.concatenate([N, N * flip])
        T = np.concatenate([T[~right], T2])
        M, names = np.concatenate([M[~right], M[left]]), np.concatenate([names[~right], names[left]])
    G, GT = np.concatenate(gP), np.concatenate(gT)
    solid = BVHTree.FromPolygons([Vector(p) for p in P], T.tolist())
    glass = BVHTree.FromPolygons([Vector(p) for p in G], GT.tolist())
    a, b, c = (P[T[:, k]] for k in range(3))
    FN = np.cross(b - a, c - a)
    FN /= np.maximum(np.linalg.norm(FN, axis=1), 1e-12)[:, None]
    mid = (a + b + c) / 3
    faces_eye = ((eye - mid) * FN).sum(1) > 0

    yaws = np.arange(-YAW, YAW + 1e-6, STEP)
    pits = np.arange(PITCH_LO, PITCH_HI + 1e-6, STEP)
    nY, nP = len(yaws), len(pits)
    OPEN, IN, VIA, HOLE = 0, 1, 2, 3
    kind = np.zeros((nP, nY), np.uint8)
    depth = np.full((nP, nY), np.nan)
    votes = np.zeros((len(T), 3), np.int32)  # in, frame, out
    pane = np.zeros(len(GT), bool)
    E = Vector(eye)
    own = np.isin(M, OWN)
    skip = own & ~faces_eye

    def first(o, d):
        """Nearest hit, not counting the inside of the interior's own parts
        (seats, the dash: closed things whose inside is never drawn)."""
        gone = 0.0
        for _ in range(12):
            h = solid.ray_cast(o, d)
            if h[2] is None or not skip[h[2]]:
                return h if h[2] is None else (h[0], h[1], h[2], h[3] + gone)
            gone += h[3] + 1e-4
            o = h[0] + d * 1e-4
        return (None, None, None, None)

    for ip, p in enumerate(pits):
        dirs = direction(yaws, p)
        for iy in range(nY):
            d = Vector(dirs[iy])
            g = glass.ray_cast(E, d)
            h = first(E, d)
            if h[2] is not None and (g[2] is None or h[3] <= g[3] + 1e-4):
                kind[ip, iy] = IN
                depth[ip, iy] = h[3]
                votes[h[2], 0] += 1
                continue
            if g[2] is None:
                kind[ip, iy] = HOLE
                continue
            kind[ip, iy] = OPEN
            pane[g[2]] = True
            travelled = 0.0
            o = E
            for _ in range(6):
                if h[2] is None:
                    break
                dist = travelled + h[3]
                if dist - g[3] < FRAME:
                    votes[h[2], 1] += 1
                    kind[ip, iy] = VIA
                    break
                if faces_eye[h[2]]:
                    votes[h[2], 2] += 1
                    kind[ip, iy] = VIA
                    break
                o = h[0] + d * 1e-4
                travelled = dist + 1e-4
                h = solid.ray_cast(o, d)
    print(car, "eye", np.round(eye, 3), "rays", kind.size, "in %.1f%% via %.1f%% open %.1f%% HOLES %.2f%%" % tuple(
        100.0 * (kind == k).mean() for k in (IN, VIA, OPEN, HOLE)))

    # Triangles the rays met, and their neighbours (slivers between the rays).
    cls = np.where(votes.sum(1) > 0, votes.argmax(1), -1)
    key = np.unique(np.round(P, 4), axis=0, return_inverse=True)[1].reshape(-1)
    kt = key[T]
    for _ in range(1):
        near = [np.zeros(key.max() + 1, bool) for _ in range(3)]
        for k in range(3):
            near[k][kt[cls == k].ravel()] = True
        touch = [near[k][kt].any(1) for k in range(3)]
        new = cls.copy()
        for k in (2, 1, 0):  # the cabin wins
            # Seen through a window only the side that faces the driver counts.
            ok = (cls < 0) & touch[k] & (faces_eye if k == 2 else ~skip)
            new[ok] = k
        cls = new

    # The window sill beside the driver: light trim above it, dark below.
    sill = G[(G[:, 0] < -0.35) & (np.abs(G[:, 2] - eye[2]) < 0.35) & (G[:, 1] < eye[1])]
    belt = float(np.percentile(sill[:, 1], 2)) if len(sill) else eye[1] - 0.16
    belt += 0.02  # the top of the door card
    print("   sill %.3f (eye %.3f)" % (belt, eye[1]))

    def glass_distance(pts, far=0.2):
        out = np.full(len(pts), far)
        for i, q in enumerate(pts):
            h = glass.find_nearest(Vector(q), far)
            if h[2] is not None:
                out[i] = h[3]
        return out

    groups = {}

    def add(mat, pos, nor):
        groups.setdefault(mat, []).append((pos, nor))

    for k in (0, 1, 2):
        sel = np.where(cls == k)[0]
        if not len(sel):
            continue
        tri = T[sel].copy()
        fn = FN[sel].copy()
        vn = N[tri].copy()
        back = ~faces_eye[sel]
        tri[back] = tri[back][:, [0, 2, 1]]
        vn[back] = -vn[back][:, [0, 2, 1]]
        fn[back] *= -1
        bad = (vn * fn[:, None]).sum(2) < 0.25
        vn[bad] = np.repeat(fn[:, None], 3, 1)[bad]
        pos = P[tri]
        m = M[sel].astype(object)
        if k == 2:
            names_out = m.copy()
            # A door mirror modelled without its glass (the Cobalt).
            c0 = mid[sel]
            names_out[(m == "trim_black") & (fn[:, 2] > 0.8) & (np.abs(c0[:, 0]) > np.abs(P[:, 0]).max() - 0.24)
                      & (c0[:, 2] < eye[2] - 0.15) & (car == "cobalt_at")] = "mirror"
        else:
            names_out = m.copy()
            body = ~np.isin(m, OWN)
            names_out[body] = "cab_body"
            # The roof, whatever the model made it of.
            roof = (fn[:, 1] < -0.55) & (mid[sel][:, 1] > eye[1] + 0.03)
            names_out[roof] = "cab_body"
            # The rubber round the windows, the same width all along.
            if k == 1:
                names_out[:] = "cab_frame"
            # The pillars beside the dash, where the models' own trim is torn.
            c0 = mid[sel]
            names_out[~body & ~np.char.startswith(m.astype(str), "dash") & (np.abs(c0[:, 0]) > 0.5 * np.abs(P[:, 0]).max() / 0.9)
                      & (c0[:, 2] < eye[2] - 0.3) & (c0[:, 1] > belt) & (car != "gazelle")] = "cab_body"
            names_out[m == "mirror"] = "mirror"
            # The rear-view mirror: the face turned to the driver.
            c0 = mid[sel]
            rear = ((np.abs(c0[:, 0]) < 0.2) & (c0[:, 1] > eye[1] - 0.17) & (c0[:, 1] < eye[1] + 0.25)
                    & (c0[:, 2] < eye[2] - 0.2) & (fn[:, 2] > 0.72) & (m != "dash") & (np.abs(fn[:, 1]) < 0.6))
            if car != "gazelle":
                names_out[rear & ~roof & (names_out != "cab_frame")] = "mirror"
        if k == 0:
            # One flat glass for the rear-view mirror (its decimated faces wave).
            s = names_out == "mirror"
            if s.any():
                q = fn[s].mean(0)
                vn[s] = q / np.linalg.norm(q)
        for mat in np.unique(names_out.astype(str)):
            s = names_out == mat
            add(mat, pos[s].reshape(-1, 3), vn[s].reshape(-1, 3))

    # The panes (the first layer the driver looks through), turned to the eye.
    gk = np.unique(np.round(G, 4), axis=0, return_inverse=True)[1].reshape(-1)[GT]
    seen = np.zeros(gk.max() + 1, bool)
    seen[gk[pane].ravel()] = True
    ga, gb, gc = (G[GT[:, k]] for k in range(3))
    gn = np.cross(gb - ga, gc - ga)
    gn /= np.maximum(np.linalg.norm(gn, axis=1), 1e-12)[:, None]
    side = ((eye - (ga + gb + gc) / 3) * gn).sum(1) > 0
    # Edge slivers the rays missed: the same layer only (it faces the same way).
    way = side[pane].mean() > 0.5
    use = pane | (seen[gk].all(1) & (side == way))
    tri = GT[use].copy()
    tri[~side[use]] = tri[~side[use]][:, [0, 2, 1]]
    fn = gn[use] * np.where(side[use], 1.0, -1.0)[:, None]
    add("pane", G[tri].reshape(-1, 3), np.repeat(fn, 3, 0))

    # --- holes -----------------------------------------------------------------------
    full = fill_depth(np.where(kind == IN, depth, np.nan))
    openish = (kind == OPEN) | (kind == VIA)
    n = int(round(DOME / STEP))
    rows, cols = (nP - 1) // n, (nY - 1) // n
    cell_open = np.zeros((rows, cols), bool)
    dmax = np.zeros((rows, cols))
    for r in range(rows):
        for q in range(cols):
            sl = (slice(r * n, r * n + n + 1), slice(q * n, q * n + n + 1))
            cell_open[r, q] = openish[sl].any()
            dmax[r, q] = full[sl].max()
    covered = np.zeros((nP, nY), bool)

    def corner_depth(r, q):
        sl = (slice(max(r - 1, 0), min(r + 1, rows)), slice(max(q - 1, 0), min(q + 1, cols)))
        return dmax[sl].max() + 0.05

    quads = []
    for r in range(rows):
        for q in range(cols):
            if cell_open[r, q]:
                continue
            cs = [(r, q), (r, q + 1), (r + 1, q + 1), (r + 1, q)]
            quads.append([(pits[cr * n], yaws[cq * n], corner_depth(cr, cq)) for cr, cq in cs])
            covered[r * n:r * n + n, q * n:q * n + n] = True
    # What is left of the holes: next to the windows, at the rays' own resolution.
    left = (kind == HOLE) & ~covered
    left = grow(left, 1) & ~openish & ~(covered & (kind == IN))
    todo = left.copy()
    runs = 0
    for r in range(nP):
        q = 0
        while q < nY:
            if not todo[r, q]:
                q += 1
                continue
            e = q
            while e + 1 < nY and todo[r, e + 1]:
                e += 1
            h = r
            while h + 1 < nP and todo[h + 1, q:e + 1].all():
                h += 1
            todo[r:h + 1, q:e + 1] = False
            y0, y1 = yaws[q] - 0.65 * STEP, yaws[e] + 0.65 * STEP
            p0, p1 = pits[r] - 0.65 * STEP, pits[h] + 0.65 * STEP
            quads.append([(p0, y0, full[r, q] + 0.01), (p0, y1, full[r, e] + 0.01),
                          (p1, y1, full[h, e] + 0.01), (p1, y0, full[h, q] + 0.01)])
            runs += 1
            q = e + 1
    print("   holes left beside windows: %d rays, %d patches; dome %d cells" % (left.sum(), runs, len(quads) - runs))
    for qd in quads:
        pts = np.array([eye + direction(y, p) * dd for p, y, dd in qd])
        t = pts[[0, 1, 2, 0, 2, 3]]
        fn = np.cross(t[1] - t[0], t[2] - t[0])
        if (fn * (eye - t[0])).sum() < 0:
            t = t[[0, 2, 1, 3, 5, 4]]
        nn = eye - t
        nn /= np.linalg.norm(nn, axis=1)[:, None]
        add("cab_body", t, nn)

    # --- daylight per vertex -----------------------------------------------------------
    rng = np.random.default_rng(3)
    i = np.arange(LIGHT_RAYS) + 0.5
    ph = np.arccos(np.sqrt(1 - i / LIGHT_RAYS))
    th = math.pi * (1 + 5 ** 0.5) * i
    hemi = np.stack([np.cos(th) * np.sin(ph), np.sin(th) * np.sin(ph), np.cos(ph)], 1)

    def daylight(p, n):
        z = n / max(np.linalg.norm(n), 1e-9)
        x = np.cross(z, [0.0, 1.0, 0.0] if abs(z[1]) < 0.9 else [1.0, 0.0, 0.0])
        x /= np.linalg.norm(x)
        y = np.cross(z, x)
        o = Vector(p + z * 0.02)
        s = 0.0
        for d in hemi[:, :1] * x + hemi[:, 1:2] * y + hemi[:, 2:] * z:
            d = Vector(d)
            g = glass.ray_cast(o, d)
            if g[2] is None:
                continue
            h = solid.ray_cast(o, d)
            if h[2] is not None and h[3] < g[3]:
                continue
            s += 1.0 if d[1] > 0.0 else 0.5
        return s / LIGHT_RAYS

    out = []
    tris = 0
    for mat, chunks in sorted(groups.items()):
        pos = np.concatenate([p for p, _ in chunks])
        nor = np.concatenate([q for _, q in chunks])
        nor /= np.maximum(np.linalg.norm(nor, axis=1), 1e-9)[:, None]
        packed = np.concatenate([np.round(pos, 4), np.round(nor, 2)], 1)
        u, first, inv = np.unique(packed, axis=0, return_index=True, return_inverse=True)
        inv = inv.reshape(-1)
        pos, nor = pos[first], nor[first]
        col = None
        if mat in ("cab_body", "cab_frame") or mat in OWN:
            col = np.array([daylight(p, q) for p, q in zip(pos, nor)])
            # Neighbours averaged: 64 rays are noisy.
            pk = np.unique(np.round(pos, 3), axis=0, return_inverse=True)[1].reshape(-1)
            tri = inv.reshape(-1, 3)
            for _ in range(2):
                s = np.zeros(pk.max() + 1)
                w = np.zeros(pk.max() + 1)
                for t0, t1 in ((0, 1), (1, 2), (2, 0)):
                    for x0, x1 in ((t0, t1), (t1, t0)):
                        np.add.at(s, pk[tri[:, x0]], col[tri[:, x1]])
                        np.add.at(w, pk[tri[:, x0]], 1.0)
                col = 0.5 * col + 0.5 * (s / np.maximum(w, 1.0))[pk]
            # How far the windows are: the rubber round them is drawn by the
            # shader, so its edge is a clean line whatever the triangles are.
            gd = glass_distance(pos) / 0.2 if mat == "cab_body" else np.ones(len(pos))
            col = np.stack([col, gd], 1)
        out.append((mat, pos, nor, col, inv))
        tris += len(inv) // 3
    OUT.mkdir(exist_ok=True)
    write_glb(OUT / (car + ".glb"), out, belt)
    print("   %d triangles, %s" % (tris, ", ".join("%s %d" % (m, len(v) // 3) for m, _, _, _, v in out)))


def write_glb(path, groups, belt):
    blob = bytearray()
    views, accs, prims, mats = [], [], [], []

    def put(arr, target, ctype, typ, minmax=False, norm=False):
        while len(blob) % 4:
            blob.append(0)
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": arr.nbytes, "target": target})
        blob.extend(arr.tobytes())
        a = {"bufferView": len(views) - 1, "componentType": ctype, "count": len(arr), "type": typ}
        if norm:
            a["normalized"] = True
        if minmax:
            a["min"], a["max"] = arr.min(0).tolist(), arr.max(0).tolist()
        accs.append(a)
        return len(accs) - 1

    for mat, pos, nor, col, idx in groups:
        mats.append({"name": mat, "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 1]}})
        at = {"POSITION": put(pos.astype(np.float32), 34962, 5126, "VEC3", True),
              "NORMAL": put(nor.astype(np.float32), 34962, 5126, "VEC3")}
        if col is not None:
            v = np.clip(np.round(col * 255), 0, 255).astype(np.uint8)
            at["COLOR_0"] = put(np.stack([v[:, 0], v[:, 1], v[:, 0], np.full_like(v[:, 0], 255)], 1), 34962, 5121, "VEC4", norm=True)
        prims.append({"attributes": at, "indices": put(idx.astype(np.uint32), 34963, 5125, "SCALAR"),
                      "material": len(mats) - 1})
    while len(blob) % 4:
        blob.append(0)
    j = {"asset": {"version": "2.0", "generator": "build_cabin.py"}, "scene": 0, "scenes": [{"nodes": [0, 1]}],
         "nodes": [{"name": "Cabin", "mesh": 0}, {"name": "Sill", "translation": [0, belt, 0]}], "meshes": [{"name": "Cabin", "primitives": prims}],
         "materials": mats, "accessors": accs, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}
    js = json.dumps(j).encode()
    js += b" " * (-len(js) % 4)
    path.write_bytes(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(blob)) + struct.pack("<II", len(js), 0x4E4F534A)
                     + js + struct.pack("<II", len(blob), 0x004E4942) + bytes(blob))


argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
for c in argv or SPEC:
    build(c)
