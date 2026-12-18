# Creature specs for creature_kit. Roblox axes, studs, floor at y = 0, -z forward.
import math
from creature_kit import ell, box, chain, line, sym, mirror

DARK_EYE = "#231f26"


def eyes(x, y, z, w=0.26, h=0.3, d=0.14, yaw=16, col=DARK_EYE):
    """Glossy eye shells plus highlight paints (left/right)."""
    shells = sym(ell((-x, y, z), (w, h, d), col, rot=(0, yaw, 0)))
    paints = []
    for s in (-1, 1):
        paints.append({"shape": ell((s * x - 0.03 * s + 0.0, y + h * 0.22, z - d * 0.42), (w * 0.38, h * 0.36, d * 0.7)), "col": "#ffffff", "soft": 0.008})
        paints.append({"shape": ell((s * x + 0.04 * s, y - h * 0.22, z - d * 0.45), (w * 0.18, h * 0.16, d * 0.6)), "col": "#cfd6ff", "soft": 0.008, "alpha": 0.8})
    return shells, paints


def mouth_w(y, z, half=0.1, r=0.022, col="#7a4d48", gate=0.2):
    return [
        {"shape": line([(0, y + 0.03, z), (0, y, z)], r, gate), "col": col, "soft": 0.008},
        {"shape": line([(-half, y + 0.01, z), (-half * 0.5, y - 0.035, z), (0, y, z)], r, gate), "col": col, "soft": 0.008},
        {"shape": line([(0, y, z), (half * 0.5, y - 0.035, z), (half, y + 0.01, z)], r, gate), "col": col, "soft": 0.008},
    ]


def smile(y, z, half=0.22, r=0.018, sag=0.07, col="#6a4a50", gate=0.25):
    pts = []
    for i in range(9):
        t = -1 + i / 4
        pts.append((t * half, y - sag * (1 - t * t), z))
    return [{"shape": line(pts, r, gate), "col": col, "soft": 0.008}]


def side_pair(name_l, part):
    """Builds the mirrored right-side part from a left-side spec."""
    def mir(p):
        return mirror(p)
    r = dict(part)
    r["blob"] = [mir(p) for p in part.get("blob", [])]
    r["shells"] = [mir(p) for p in part.get("shells", [])]
    if part.get("joint"):
        j = part["joint"]
        r["joint"] = (-j[0], j[1], j[2])
    if part.get("weld"):
        w = part["weld"]
        r["weld"] = w[:-1] + ("R" if w.endswith("L") else "L") if w[-1] in "LR" else w
    name_r = name_l[:-1] + "R"
    return {name_l: part, name_r: r}


def leg_set(names_pts, make):
    out = {}
    for name, (x, z) in names_pts.items():
        out.update({name: make(name, x, z)})
    return out


# ------------------------------------------------------------------ Cottonbun
def cottonbun():
    cream, cream2, leaf, leaf2 = "#f2e2c4", "#faf0e0", "#6ebe5a", "#b6e29a"
    shells, eye_paint = eyes(0.33, 1.93, -1.2, 0.27, 0.32, 0.15, 18)
    body = {
        "blob": [
            box((0, 0.95, 0.2), (1.95, 1.62, 2.0), cream, p=2.5),
            ell((0, 1.12, -0.5), (1.3, 1.2, 0.95), cream2),
            *sym(ell((-0.62, 0.66, 0.45), (0.8, 1.0, 1.25), cream)),
            *sym(ell((-0.6, 0.12, 0.05), (0.44, 0.24, 1.0), cream)),
            box((0, 1.86, -0.62), (1.48, 1.32, 1.32), cream, p=2.6),
            ell((0, 1.53, -1.1), (0.95, 0.56, 0.5), cream2),
            ell((0, 1.67, -1.36), (0.22, 0.16, 0.14), "#f07a6e"),
        ],
        "shells": shells,
        "tris": 3400, "voxel": 0.028, "smooth": 12,
    }
    ear = {
        "blob": [ell((-0.34, 2.55, -0.5), (0.48, 1.12, 0.24), leaf, rot=(0, 0, 14)),
                 ell((-0.33, 2.1, -0.5), (0.3, 0.3, 0.22), leaf)],
        "joint": (-0.3, 2.1, -0.5), "weld": "EarL", "tris": 420, "voxel": 0.018, "smooth": 5,
    }
    tail = {
        "blob": [ell((0, 0.98, 1.22), (0.62, 0.62, 0.58), "#ffffff"),
                 ell((0.15, 1.12, 1.3), (0.34, 0.34, 0.32), "#ffffff"),
                 ell((-0.16, 1.1, 1.28), (0.34, 0.34, 0.32), "#ffffff"),
                 ell((0.02, 0.8, 1.32), (0.34, 0.3, 0.3), "#ffffff")],
        "joint": (0, 0.98, 1.05), "weld": "Tail", "tris": 520, "voxel": 0.02, "smooth": 4,
    }
    leg = {
        "blob": [ell((-0.38, 0.34, -0.72), (0.36, 0.6, 0.4), cream),
                 ell((-0.38, 0.1, -0.8), (0.4, 0.2, 0.5), cream)],
        "joint": (-0.38, 0.62, -0.66), "weld": "LegFL", "tris": 320, "voxel": 0.02, "smooth": 5,
    }
    parts = {"Body": body}
    parts.update(side_pair("EarL", ear))
    parts["Tail"] = tail
    parts.update(side_pair("LegFL", leg))
    paint = eye_paint + mouth_w(1.5, -1.36, 0.09) + [
        {"shape": e, "col": "#ffb3a8", "soft": 0.06, "alpha": 0.55, "parts": ["Body"]}
        for e in sym(ell((-0.44, 1.64, -1.18), (0.28, 0.18, 0.2)))
    ] + [
        {"shape": e, "col": leaf2, "soft": 0.03, "parts": ["EarL", "EarR"]}
        for e in sym(ell((-0.34, 2.58, -0.58), (0.26, 0.78, 0.2), rot=(0, 0, 14)))
    ] + [
        {"shape": e, "col": "#4d9a3e", "soft": 0.01, "parts": ["EarL", "EarR"]}
        for e in sym(chain([(-0.27, 2.2, -0.63, 0.018), (-0.34, 2.6, -0.63, 0.018), (-0.42, 2.95, -0.6, 0.014)]))
    ] + [
        {"shape": e, "col": "#f2c9b8", "soft": 0.02, "parts": ["LegFL", "LegFR", "Body"]}
        for e in sym(ell((-0.38, 0.02, -0.82), (0.3, 0.08, 0.36))) + sym(ell((-0.6, 0.01, 0.05), (0.34, 0.06, 0.8)))
    ]
    return {"id": "cottonbun", "parts": parts, "paint": paint, "tex": 1024}


# ------------------------------------------------------------------ helpers 2
def limb(x, z, top, bottom, r_top, r_bot, col, foot=None, weld="LegFL", tris=360, lean=0.0):
    """A leg from (x, top, z) down to the floor with an optional foot form."""
    blob = [chain([(x, top, z, r_top), (x, (top + bottom) / 2, z + lean * 0.5, (r_top + r_bot) / 2), (x, bottom, z + lean, r_bot)], col)]
    if foot:
        blob.append(foot)
    return {"blob": blob, "joint": (x, top, z), "weld": weld, "tris": tris, "voxel": 0.022, "smooth": 5}


def four_legs(parts, pts, make):
    names = ["LegFL", "LegFR", "LegBL", "LegBR"]
    for name, (x, z) in zip(names, pts):
        parts[name] = make(name, x, z)


def paint(shapes, col, soft=0.03, alpha=1.0, parts=None):
    out = []
    for s in shapes:
        d = {"shape": s, "col": col, "soft": soft, "alpha": alpha}
        if parts:
            d["parts"] = parts
        out.append(d)
    return out


def cluster(center, radius, count, col, spread, seed=1, flat=1.0):
    """A soft cloud of overlapping balls (wool, fluff)."""
    import random
    rnd = random.Random(seed)
    cx, cy, cz = center
    sx, sy, sz = spread
    out = []
    for i in range(count):
        r = radius * (0.75 + rnd.random() * 0.45)
        out.append(ell((cx + (rnd.random() * 2 - 1) * sx, cy + (rnd.random() * 2 - 1) * sy, cz + (rnd.random() * 2 - 1) * sz), (r * 2, r * 2 * flat, r * 2), col))
    return out


def blush(x, y, z, w=0.28, h=0.18, col="#ff9e98", alpha=0.55):
    return paint(sym(ell((-x, y, z), (w, h, 0.3))), col, soft=0.05, alpha=alpha, parts=["Body"])


# ---------------------------------------------------------------- Pebblechick
def pebblechick():
    gold, gold2, orange, red = "#f4c03c", "#ffe08a", "#ec7a26", "#e8603a"
    shells, ep = eyes(0.27, 1.9, -0.76, 0.2, 0.25, 0.12, 22)
    body = {"blob": [
        ell((0, 1.02, 0.12), (1.6, 1.45, 1.7), gold),
        ell((0, 0.92, -0.3), (1.25, 1.1, 1.0), gold2),
        ell((0, 1.78, -0.32), (1.12, 1.06, 1.05), gold),
        ell((0, 1.7, -0.92), (0.36, 0.17, 0.38), orange),
        ell((0, 1.6, -0.88), (0.28, 0.12, 0.28), orange),
        chain([(0, 2.25, -0.42, 0.11), (0, 2.5, -0.5, 0.07), (0, 2.62, -0.62, 0.04)], red),
        chain([(0.02, 2.25, -0.28, 0.09), (0.04, 2.44, -0.22, 0.06), (0.06, 2.52, -0.12, 0.035)], red),
        chain([(-0.04, 2.25, -0.2, 0.08), (-0.08, 2.4, -0.06, 0.05)], red),
    ], "shells": shells, "tris": 3200, "voxel": 0.024, "smooth": 10}
    wing = {"blob": [ell((-0.8, 1.12, 0.12), (0.26, 0.78, 1.0), "#e6aa2e", rot=(0, 0, 12)),
                     ell((-0.86, 0.9, 0.5), (0.18, 0.36, 0.42), "#e6aa2e", rot=(30, 0, 12))],
            "joint": (-0.72, 1.4, 0.05), "weld": "EarL", "tris": 380, "voxel": 0.018, "smooth": 4}
    tail = {"blob": [ell((0, 1.28, 0.95), (0.34, 0.5, 0.36), "#e6aa2e", rot=(-35, 0, 0)),
                     ell((-0.18, 1.24, 0.92), (0.24, 0.42, 0.3), "#e6aa2e", rot=(-35, 0, 22)),
                     ell((0.18, 1.24, 0.92), (0.24, 0.42, 0.3), "#e6aa2e", rot=(-35, 0, -22))],
            "joint": (0, 1.2, 0.8), "weld": "Tail", "tris": 360, "voxel": 0.018, "smooth": 3}

    def leg(name, x):
        toes = [ell((x + dx, 0.05, -0.16 + dz), (0.11, 0.08, 0.3), orange, rot=(0, a, 0)) for dx, dz, a in ((-0.1, 0, 25), (0, -0.04, 0), (0.1, 0, -25))]
        b = [chain([(x, 0.48, 0.05, 0.075), (x, 0.08, -0.02, 0.06)], orange)] + toes
        return {"blob": b, "joint": (x, 0.48, 0.05), "weld": name, "tris": 300, "voxel": 0.016, "smooth": 3}
    parts = {"Body": body}
    parts.update(side_pair("WingL", wing))
    parts["WingR"]["weld"] = "EarR"
    parts["Tail"] = tail
    parts["LegFL"] = leg("LegFL", -0.3)
    parts["LegFR"] = leg("LegFR", 0.3)
    pt = ep + blush(0.42, 1.7, -0.72, 0.22, 0.14) + paint(sym(line([(-0.1, 1.68, -1.06), (-0.03, 1.66, -1.08)], 0.015)), "#9a4a1c", soft=0.008, parts=["Body"])
    pt += paint(sym(ell((-0.84, 1.0, 0.45), (0.3, 0.5, 0.6))), "#f7d36a", soft=0.06, parts=["WingL", "WingR"])
    return {"id": "pebblechick", "parts": parts, "paint": pt}


# ------------------------------------------------------------------ Woolbleat
def woolbleat():
    wool, wool2, mint, mint2, hoof = "#f4efe2", "#e6dfcc", "#86c9b0", "#b6e2d0", "#4e6b62"
    shells, ep = eyes(0.28, 1.72, -1.95, 0.2, 0.25, 0.12, 22)
    fleece = cluster((0, 1.55, 0.15), 0.62, 22, wool, (0.75, 0.3, 1.0), seed=7)
    body = {"blob": fleece + [
        ell((0, 1.45, 0.15), (2.2, 1.45, 2.8), wool),
        box((0, 1.6, -1.45), (0.95, 1.0, 1.12), mint, p=2.4),
        ell((0, 1.38, -1.88), (0.7, 0.55, 0.5), mint2),
        *cluster((0, 2.12, -1.35), 0.24, 7, wool, (0.3, 0.08, 0.25), seed=3),
    ], "shells": shells, "tris": 4200, "voxel": 0.028, "smooth": 4}
    ear = {"blob": [ell((-0.62, 1.66, -1.38), (0.64, 0.22, 0.34), mint, rot=(0, 0, -28)),
                    ell((-0.4, 1.76, -1.38), (0.2, 0.2, 0.24), mint)],
           "joint": (-0.42, 1.78, -1.38), "weld": "EarL", "tris": 320, "voxel": 0.018, "smooth": 4}

    def leg(name, x, z):
        return limb(x, z, 1.0, 0.12, 0.2, 0.17, mint, ell((x, 0.1, z - 0.03), (0.4, 0.2, 0.44), hoof), name, 300)
    parts = {"Body": body}
    parts.update(side_pair("EarL", ear))
    parts["Tail"] = {"blob": cluster((0, 1.65, 1.6), 0.2, 5, wool, (0.12, 0.1, 0.08), seed=5), "joint": (0, 1.6, 1.4), "weld": "Tail", "tris": 360, "voxel": 0.02, "smooth": 3}
    four_legs(parts, [(-0.62, -0.85), (0.62, -0.85), (-0.62, 0.95), (0.62, 0.95)], leg)
    pt = ep + blush(0.36, 1.5, -1.9, 0.2, 0.13)
    pt += paint(sym(ell((-0.11, 1.4, -2.14), (0.08, 0.06, 0.2))), "#3c5a50", soft=0.01, parts=["Body"])
    pt += smile(1.24, -2.1, 0.1, 0.018, 0.04, "#4e6e64")
    pt += paint(sym(ell((-0.66, 1.62, -1.44), (0.44, 0.12, 0.2), rot=(0, 0, -28))), "#f2b8b0", soft=0.03, parts=["EarL", "EarR"])
    pt += paint([ell((0, 1.9, 0.2), (2.4, 0.9, 3.0))], wool2, soft=0.5, alpha=0.0, parts=["Body"])
    return {"id": "woolbleat", "parts": parts, "paint": pt}


# ------------------------------------------------------------------- Amberfox
def amberfox():
    copper, cream, dark, amber, leaf = "#d4682c", "#f6e4c8", "#4a3028", "#ee9a34", "#6aa848"
    shells, ep = eyes(0.29, 2.34, -1.7, 0.2, 0.24, 0.12, 24)
    body = {"blob": [
        chain([(0, 1.6, -0.75, 0.62), (0, 1.5, 0.2, 0.66), (0, 1.55, 0.95, 0.58)], copper),
        ell((0, 1.5, -0.95), (0.95, 1.05, 0.85), cream),
        ell((0, 2.2, -1.25), (1.18, 1.05, 1.08), copper),
        sym(ell((-0.48, 2.0, -1.35), (0.42, 0.42, 0.5), cream, rot=(0, 0, 20)))[0],
        sym(ell((-0.48, 2.0, -1.35), (0.42, 0.42, 0.5), cream, rot=(0, 0, 20)))[1],
        ell((0, 1.98, -1.85), (0.55, 0.42, 0.76), cream),
        ell((0, 2.1, -2.2), (0.2, 0.15, 0.15), dark),
    ], "shells": shells, "tris": 3800, "voxel": 0.026, "smooth": 9}
    ear = {"blob": [chain([(-0.36, 2.58, -1.18, 0.22), (-0.42, 2.9, -1.15, 0.14), (-0.46, 3.18, -1.12, 0.04)], copper)],
           "joint": (-0.34, 2.55, -1.18), "weld": "EarL", "tris": 300, "voxel": 0.016, "smooth": 3}
    tail = {"blob": [chain([(0, 1.7, 1.15, 0.24), (0, 1.95, 1.6, 0.42), (0, 2.35, 2.05, 0.46), (0, 2.65, 2.4, 0.3), (0, 2.82, 2.56, 0.1)], amber),
                     ell((0, 2.62, 2.0), (0.12, 0.5, 0.9), leaf, rot=(-40, 0, 0))],
            "joint": (0, 1.72, 1.08), "weld": "Tail", "tris": 900, "voxel": 0.022, "smooth": 6}

    def leg(name, x, z):
        return limb(x, z, 1.25, 0.12, 0.2, 0.15, copper, ell((x, 0.11, z - 0.06), (0.34, 0.22, 0.44), dark), name, 300)
    parts = {"Body": body}
    parts.update(side_pair("EarL", ear))
    parts["Tail"] = tail
    four_legs(parts, [(-0.38, -0.75), (0.38, -0.75), (-0.38, 0.95), (0.38, 0.95)], leg)
    pt = ep + blush(0.42, 2.12, -1.68, 0.2, 0.14, alpha=0.4)
    pt += paint(sym(ell((-0.38, 2.82, -1.22), (0.2, 0.5, 0.1))), "#f3c9a6", soft=0.03, parts=["EarL", "EarR"])
    pt += paint(sym(ell((-0.46, 3.18, -1.12), (0.16, 0.24, 0.2))), dark, soft=0.04, parts=["EarL", "EarR"])
    pt += paint([ell((0, 2.82, 2.56), (0.6, 0.6, 0.6))], cream, soft=0.06, parts=["Tail"])
    pt += paint([line([(0, 2.62, 1.65), (0, 2.66, 2.3)], 0.02, 0.4)], "#3f7a30", soft=0.01, parts=["Tail"])
    pt += paint(sym(ell((-0.38, 0.2, -0.8), (0.4, 0.7, 0.6))) + sym(ell((-0.38, 0.2, 0.9), (0.4, 0.7, 0.6))), dark, soft=0.08, parts=["LegFL", "LegFR", "LegBL", "LegBR"])
    pt += smile(1.86, -2.2, 0.09, 0.016, 0.035, "#5a3428")
    return {"id": "amberfox", "parts": parts, "paint": pt}


# ----------------------------------------------------------------- Clovercalf
def clovercalf():
    cream, brown, pink, teal, horn, hoof = "#f0e2c8", "#8a5a3a", "#eeaaa0", "#2aa890", "#e0c690", "#5a3a28"
    shells, ep = eyes(0.4, 3.02, -2.28, 0.24, 0.28, 0.14, 22)
    clover = []
    for i, (dx, dy, dz, a) in enumerate(((0, 0.1, -0.05, 0), (-0.2, 0, 0.06, 30), (0.2, 0, 0.06, -30))):
        clover.append(ell((dx, 3.52 + dy, -1.55 + dz), (0.32, 0.12, 0.34), teal, rot=(0, a, 0)))
    body = {"blob": [
        box((0, 2.05, 0.35), (2.45, 1.95, 3.3), cream, p=2.4),
        box((0, 2.8, -1.62), (1.5, 1.38, 1.45), cream, p=2.6),
        box((0, 2.45, -2.3), (1.1, 0.66, 0.62), pink, p=2.6),
        chain([(0, 2.6, -1.0, 0.55), (0, 2.75, -1.5, 0.5)], cream),
        *sym(ell((-0.42, 3.48, -1.62), (0.24, 0.34, 0.24), horn)),
        ell((0, 3.42, -1.55), (0.1, 0.2, 0.1), "#3a8a50"),
        *clover,
    ], "shells": shells, "tris": 4200, "voxel": 0.03, "smooth": 9}
    ear = {"blob": [ell((-0.98, 3.08, -1.55), (0.72, 0.3, 0.44), brown, rot=(0, 0, -15)), ell((-0.72, 3.12, -1.55), (0.25, 0.22, 0.25), brown)],
           "joint": (-0.72, 3.14, -1.55), "weld": "EarL", "tris": 320, "voxel": 0.02, "smooth": 4}
    tail = {"blob": [chain([(0, 2.6, 1.98, 0.08), (0, 2.1, 2.2, 0.06), (0, 1.7, 2.22, 0.05)], cream), ell((0, 1.6, 2.22), (0.24, 0.36, 0.24), brown)],
            "joint": (0, 2.62, 1.95), "weld": "Tail", "tris": 300, "voxel": 0.018, "smooth": 3}

    def leg(name, x, z):
        return limb(x, z, 1.5, 0.14, 0.3, 0.27, cream, box((x, 0.14, z), (0.6, 0.28, 0.6), hoof, p=2.6), name, 360)
    parts = {"Body": body}
    parts.update(side_pair("EarL", ear))
    parts["Tail"] = tail
    four_legs(parts, [(-0.75, -0.85), (0.75, -0.85), (-0.75, 1.4), (0.75, 1.4)], leg)
    pt = ep
    pt += paint([ell((1.2, 2.3, 0.7), (0.6, 1.1, 1.3)), ell((-1.2, 1.95, -0.15), (0.6, 0.95, 1.0)), ell((0.25, 3.0, 1.05), (1.2, 0.5, 1.0)),
                 ell((-0.6, 3.25, -1.75), (0.6, 0.5, 0.6))], brown, soft=0.05, parts=["Body"])
    pt += paint(sym(ell((-0.22, 2.5, -2.62), (0.12, 0.14, 0.2))), "#7a4038", soft=0.012, parts=["Body"])
    pt += paint(sym(ell((-0.95, 3.04, -1.62), (0.42, 0.14, 0.2), rot=(0, 0, -15))), "#f2b0a6", soft=0.03, parts=["EarL", "EarR"])
    pt += paint(sym(ell((-0.75, 0.35, -0.85), (0.7, 0.4, 0.7))) + sym(ell((-0.75, 0.35, 1.4), (0.7, 0.4, 0.7))), brown, soft=0.06, alpha=0.0, parts=["LegFL"])
    pt += smile(2.28, -2.6, 0.16, 0.018, 0.04, "#8a4a44")
    return {"id": "clovercalf", "parts": parts, "paint": pt}


# ------------------------------------------------------------------ Reedbill
def reedbill():
    mint, mint2, cream, orange, cat, stem = "#7ec4cc", "#5aaab6", "#f8ecd2", "#f08a2a", "#8a5634", "#6aa84a"
    shells, ep = eyes(0.29, 1.98, -1.2, 0.2, 0.25, 0.12, 22)
    body = {"blob": [
        ell((0, 1.0, 0.2), (1.8, 1.5, 2.2), mint),
        ell((0, 0.86, -0.12), (1.38, 1.08, 1.55), cream),
        ell((0, 1.85, -0.72), (1.15, 1.1, 1.1), mint),
        box((0, 1.68, -1.35), (0.95, 0.26, 0.74), orange, p=2.4),
        box((0, 1.56, -1.28), (0.8, 0.14, 0.56), orange, p=2.4),
    ], "shells": shells, "tris": 3200, "voxel": 0.024, "smooth": 9}
    tuft = {"blob": [chain([(0, 2.35, -0.7, 0.06), (0.05, 2.7, -0.7, 0.05), (0.08, 2.95, -0.7, 0.045)], stem),
                     chain([(0.09, 2.95, -0.7, 0.12), (0.1, 3.25, -0.7, 0.12)], cat),
                     chain([(0.1, 3.3, -0.7, 0.03), (0.1, 3.42, -0.7, 0.02)], stem),
                     chain([(-0.02, 2.38, -0.68, 0.05), (-0.22, 2.7, -0.66, 0.04), (-0.38, 2.92, -0.64, 0.015)], stem),
                     chain([(-0.12, 2.4, -0.72, 0.045), (-0.18, 2.72, -0.72, 0.09), (-0.2, 2.95, -0.72, 0.09)], cat)],
            "joint": (0, 2.36, -0.7), "weld": "EarTuft", "tris": 500, "voxel": 0.014, "smooth": 3}
    wing = {"blob": [ell((-0.88, 1.12, 0.26), (0.26, 0.82, 1.3), mint2, rot=(8, 0, 8)), ell((-0.92, 0.95, 0.8), (0.2, 0.45, 0.5), mint2, rot=(35, 0, 8))],
            "joint": (-0.8, 1.42, 0.0), "weld": "EarWingL", "tris": 380, "voxel": 0.018, "smooth": 4}
    tail = {"blob": [ell((0, 1.32, 1.3), (0.62, 0.36, 0.58), mint2, rot=(-30, 0, 0)), ell((0, 1.5, 1.48), (0.36, 0.22, 0.34), mint2, rot=(-50, 0, 0))],
            "joint": (0, 1.2, 1.12), "weld": "Tail", "tris": 300, "voxel": 0.018, "smooth": 3}

    def leg(name, x):
        foot = [box((x, 0.06, -0.2), (0.5, 0.1, 0.56), orange, p=2.2)] + [ell((x + dx, 0.06, -0.46), (0.15, 0.1, 0.16), orange) for dx in (-0.16, 0, 0.16)]
        return {"blob": [chain([(x, 0.45, -0.05, 0.1), (x, 0.08, -0.12, 0.08)], orange)] + foot, "joint": (x, 0.45, -0.05), "weld": name, "tris": 320, "voxel": 0.016, "smooth": 3}
    parts = {"Body": body, "Tuft": tuft}
    parts.update(side_pair("WingL", wing))
    parts["WingR"]["weld"] = "EarWingR"
    parts["Tail"] = tail
    parts["LegFL"] = leg("LegFL", -0.4)
    parts["LegFR"] = leg("LegFR", 0.4)
    pt = ep + blush(0.45, 1.86, -1.05, 0.2, 0.14, alpha=0.45)
    pt += paint(sym(ell((-0.12, 1.79, -1.62), (0.07, 0.04, 0.12))), "#a6521a", soft=0.01, parts=["Body"])
    pt += paint([line([(-0.34, 1.62, -1.6), (0, 1.6, -1.66), (0.34, 1.62, -1.6)], 0.012, 0.3)], "#b85e1c", soft=0.01, parts=["Body"])
    pt += paint(sym(ell((-0.92, 0.9, 0.8), (0.3, 0.5, 0.6))), "#3d8a98", soft=0.05, parts=["WingL", "WingR"])
    return {"id": "reedbill", "parts": parts, "paint": pt}


# ---------------------------------------------------------------- Shellotter
def shellotter():
    teal, teal2, cream, dark, shell, shell2 = "#3aa6a6", "#2b8c90", "#f4e4c6", "#2e3c44", "#f4b4c0", "#ffd8de"
    shells, ep = eyes(0.3, 2.06, -1.66, 0.2, 0.23, 0.12, 22)
    ribs = [ell((math.sin(math.radians(a)) * 0.16, 1.38 + math.cos(math.radians(a)) * 0.16, -1.08), (0.13, 0.42, 0.1), shell, rot=(0, 0, -a)) for a in (-50, -25, 0, 25, 50)]
    body = {"blob": [
        chain([(0, 1.3, -0.75, 0.66), (0, 1.15, 0.25, 0.68), (0, 1.0, 1.1, 0.52)], teal),
        ell((0, 0.98, 0.05), (1.05, 0.9, 2.1), cream),
        ell((0, 1.92, -1.18), (1.26, 1.12, 1.2), teal),
        ell((0, 1.74, -1.7), (0.78, 0.52, 0.56), cream),
        ell((0, 1.86, -1.98), (0.26, 0.18, 0.16), dark),
        ell((0, 1.22, -1.0), (0.2, 0.16, 0.14), shell2),
        *ribs,
    ], "shells": shells, "tris": 3800, "voxel": 0.024, "smooth": 8}
    ear = {"blob": [ell((-0.5, 2.42, -1.08), (0.32, 0.32, 0.18), teal)], "joint": (-0.46, 2.32, -1.08), "weld": "EarL", "tris": 200, "voxel": 0.016, "smooth": 3}
    tail = {"blob": [chain([(0, 0.85, 1.35, 0.26), (0, 0.6, 1.8, 0.2)], teal2), ell((0, 0.5, 2.2), (0.72, 0.2, 0.9), teal2, rot=(-10, 0, 0))],
            "joint": (0, 0.9, 1.25), "weld": "Tail", "tris": 420, "voxel": 0.02, "smooth": 4}

    def leg(name, x, z):
        return limb(x, z, 0.75, 0.1, 0.19, 0.16, teal, ell((x, 0.09, z - 0.06), (0.36, 0.18, 0.44), dark), name, 300)
    parts = {"Body": body}
    parts.update(side_pair("EarL", ear))
    parts["Tail"] = tail
    four_legs(parts, [(-0.5, -0.7), (0.5, -0.7), (-0.5, 1.0), (0.5, 1.0)], leg)
    pt = ep + blush(0.45, 1.86, -1.55, 0.2, 0.13, alpha=0.4)
    pt += paint(sym(ell((-0.5, 2.42, -1.15), (0.18, 0.18, 0.1))), "#f0c4b4", soft=0.02, parts=["EarL", "EarR"])
    pt += mouth_w(1.68, -1.98, 0.09, 0.016, "#3a3a3a")
    for s in (-1, 1):
        for k, dy in enumerate((-0.04, 0.04)):
            pt += paint([line([(s * 0.3, 1.75 + dy, -1.85), (s * 0.62, 1.78 + dy * 2.5, -1.7)], 0.01, 0.3)], "#e8e8e8", soft=0.006, parts=["Body"])
    pt += paint([line([(math.sin(math.radians(a)) * 0.3, 1.38 + math.cos(math.radians(a)) * 0.3, -1.15) for a in (-60, -30, 0, 30, 60)], 0.012, 0.25)], "#d88a98", soft=0.01, parts=["Body"])
    return {"id": "shellotter", "parts": parts, "paint": pt}





# --------------------------------------------------------------- Lilypadleap
def lilypadleap():
    lav, lav2, belly, leaf, leaf2, coral, pink = "#b096dc", "#9a7cc8", "#ece0f4", "#5aa85a", "#8ccc78", "#f28a8a", "#f6a6c6"
    shells = sym(ell((-0.52, 2.62, -0.86), (0.34, 0.36, 0.16), DARK_EYE, rot=(0, 18, 0)))
    ep = []
    for s in (-1, 1):
        ep += paint([ell((s * 0.48, 2.7, -0.92), (0.13, 0.13, 0.12))], "#ffffff", soft=0.008)
        ep += paint([ell((s * 0.56, 2.54, -0.93), (0.06, 0.06, 0.1))], "#cfd6ff", soft=0.008)
    collar = []
    for i in range(10):
        a = math.radians(i * 36 + 18)
        collar.append(ell((math.sin(a) * 0.95, 1.68, -0.25 + math.cos(a) * -0.85), (0.62, 0.1, 0.42), leaf, rot=(0, math.degrees(a), 0)))
    lotus = [ell((math.sin(math.radians(a)) * 0.13, 1.72 + math.cos(math.radians(a)) * 0.13, -1.12), (0.16, 0.3, 0.1), pink, rot=(0, 0, -a)) for a in (-70, -35, 0, 35, 70)]
    body = {"blob": [
        ell((0, 1.05, 0.15), (2.25, 1.75, 2.15), lav),
        ell((0, 0.9, -0.38), (1.7, 1.2, 1.35), belly),
        ell((0, 2.12, -0.38), (1.85, 1.0, 1.5), lav),
        *sym(ell((-0.55, 2.55, -0.68), (0.62, 0.62, 0.6), lav)),
        *collar, *lotus,
        ell((0, 1.74, -1.16), (0.16, 0.16, 0.12), "#ffe07a"),
    ], "shells": shells, "tris": 4200, "voxel": 0.026, "smooth": 8}
    thigh = {"blob": [ell((-1.02, 0.66, 0.55), (0.78, 0.86, 1.22), lav), ell((-1.15, 0.1, 0.12), (0.62, 0.18, 0.55), coral),
                      *[ell((-1.15 + dx, 0.07, -0.18), (0.16, 0.12, 0.2), coral) for dx in (-0.2, 0, 0.2)]],
             "joint": (-0.85, 0.95, 0.5), "weld": "LegBL", "tris": 560, "voxel": 0.02, "smooth": 5}
    arm = {"blob": [chain([(-0.62, 0.75, -0.85, 0.16), (-0.62, 0.12, -0.95, 0.13)], lav),
                    *[ell((-0.62 + dx, 0.06, -1.08), (0.14, 0.1, 0.2), coral) for dx in (-0.14, 0, 0.14)]],
           "joint": (-0.62, 0.75, -0.85), "weld": "LegFL", "tris": 340, "voxel": 0.016, "smooth": 3}
    parts = {"Body": body}
    parts.update(side_pair("LegBL", thigh))
    parts.update(side_pair("LegFL", arm))
    parts["Tail"] = {"blob": [ell((0, 1.0, 1.2), (0.32, 0.32, 0.32), lav2)], "joint": (0, 1.0, 1.1), "weld": "Tail", "tris": 160, "voxel": 0.018, "smooth": 3}
    pt = ep + smile(1.96, -1.12, 0.36, 0.02, 0.08, "#6e4e96")
    pt += blush(0.66, 2.0, -0.95, 0.24, 0.14, alpha=0.5)
    pt += paint([ell((0, 1.7, -0.25), (1.1, 0.4, 1.0))], leaf2, soft=0.15, alpha=0.6, parts=["Body"])
    pt += paint([ell((0.5, 2.3, 0.6), (0.3, 0.2, 0.3)), ell((-0.6, 1.9, 0.8), (0.25, 0.2, 0.25)), ell((0.8, 1.4, 0.7), (0.2, 0.2, 0.2))], lav2, soft=0.03, parts=["Body"])
    return {"id": "lilypadleap", "parts": parts, "paint": pt}


# -------------------------------------------------------------------- Glowfin
def glowfin():
    coral, coral2, peach, lav, gill, glow = "#ee8270", "#d86a5a", "#fcd8be", "#c49ae8", "#f27e9a", "#ffe48a"
    shells, ep = eyes(0.36, 1.5, -1.74, 0.19, 0.22, 0.12, 30)
    body = {"blob": [
        chain([(0, 0.95, -0.65, 0.5), (0, 0.95, 0.2, 0.52), (0, 0.9, 0.9, 0.42)], coral),
        ell((0, 0.72, 0.0), (1.15, 0.55, 2.0), peach),
        box((0, 1.25, -1.3), (1.45, 0.95, 1.2), coral, p=2.3),
        ell((0, 1.6, 0.0), (0.12, 0.35, 1.5), coral2),
    ], "shells": shells, "tris": 3600, "voxel": 0.024, "smooth": 8}

    def gill_side(s):
        g = []
        for k in range(3):
            ang = math.radians(25 + k * 22)
            bx, by = s * 0.72, 1.32 + (k - 1) * 0.26
            tx, ty = bx + s * math.cos(ang) * 0.55, by + math.sin(ang) * 0.4 + (k - 1) * 0.1
            g.append(chain([(bx, by, -1.05, 0.08), (tx, ty, -1.0, 0.06)], gill))
            for j in range(3):
                t = 0.35 + j * 0.25
                fx, fy = bx + (tx - bx) * t, by + (ty - by) * t
                g.append(ell((fx, fy + 0.06, -1.0), (0.1, 0.2, 0.08), gill, rot=(0, 0, s * -20)))
        return g
    gl = {"blob": gill_side(-1), "joint": (-0.7, 1.32, -1.05), "weld": "EarL", "tris": 700, "voxel": 0.014, "smooth": 2}
    tail = {"blob": [chain([(0, 0.92, 1.0, 0.36), (0, 0.85, 1.7, 0.26), (0, 0.8, 2.3, 0.14), (0, 0.85, 2.65, 0.05)], coral),
                     ell((0, 1.15, 1.85), (0.1, 0.62, 1.5), lav), ell((0, 0.6, 2.0), (0.08, 0.3, 1.0), lav)],
            "joint": (0, 0.92, 0.9), "weld": "Tail", "tris": 800, "voxel": 0.018, "smooth": 4}

    def leg(name, x, z):
        toes = [ell((x + dx * (1 if x > 0 else -1), 0.06, z - 0.2), (0.12, 0.1, 0.2), coral, rot=(0, a, 0)) for dx, a in ((-0.1, 20), (0.02, 0), (0.14, -20))]
        return {"blob": [chain([(x, 0.62, z, 0.16), (x * 1.08, 0.12, z - 0.05, 0.12)], coral)] + toes, "joint": (x, 0.62, z), "weld": name, "tris": 320, "voxel": 0.016, "smooth": 3}
    parts = {"Body": body}
    parts.update(side_pair("GillL", gl))
    parts["GillR"]["weld"] = "EarR"
    parts["Tail"] = tail
    four_legs(parts, [(-0.72, -0.62), (0.72, -0.62), (-0.72, 0.72), (0.72, 0.72)], leg)
    pt = ep + smile(1.06, -1.9, 0.32, 0.018, 0.06, "#8a3a3a") + blush(0.52, 1.18, -1.8, 0.2, 0.12, alpha=0.5)
    spots = [ell((x, 1.38, z), (0.16, 0.12, 0.16)) for x, z in ((-0.3, -0.4), (0.3, -0.1), (-0.25, 0.35), (0.28, 0.7))]
    pt += paint(spots, glow, soft=0.02, parts=["Body"])
    pt += paint([ell((0, 1.12, 1.2 + k * 0.42), (0.24, 0.2, 0.22)) for k in range(1, 4)], glow, soft=0.02, parts=["Tail"])
    return {"id": "glowfin", "parts": parts, "paint": pt}


# ------------------------------------------------------------------ Duneshell
def duneshell():
    beige, beige2, ochre, sand, groove, moss = "#dcc496", "#c8ae80", "#cc8c44", "#e6b878", "#8a5a30", "#7aa848"
    shells, ep = eyes(0.27, 1.38, -2.2, 0.19, 0.22, 0.12, 24)
    plates, plate_paint = [], []
    C, Hh = (0, 1.42, 0.25), (1.55, 0.925, 1.7)
    dirs = [(0, 1, 0)]
    for k in range(6):
        a = math.radians(k * 60 + 30)
        dirs.append((math.sin(a) * 0.62, 0.78, math.cos(a) * 0.62))
    for k in range(10):
        a = math.radians(k * 36)
        dirs.append((math.sin(a) * 0.95, 0.32, math.cos(a) * 0.95))
    for d in dirs:
        n = math.sqrt(sum(x * x for x in d))
        d = tuple(x / n for x in d)
        p = tuple(C[i] + d[i] * Hh[i] for i in range(3))
        nrm = tuple(d[i] / Hh[i] for i in range(3))
        size = (0.95, 0.2, 0.95) if d[1] > 0.5 else (0.64, 0.18, 0.6)
        plates.append(ell(p, size, sand, up=nrm))
        plate_paint.append(ell(p, (size[0] * 0.8, 0.5, size[2] * 0.8), up=nrm))
    body = {"blob": [
        ell((0, 1.42, 0.25), (3.1, 1.85, 3.4), groove),
        *plates,
        ell((0, 0.95, 0.25), (3.3, 0.42, 3.65), sand),
        chain([(0, 0.95, -1.2, 0.3), (0, 1.05, -1.6, 0.32)], beige),
        ell((0, 1.15, -1.78), (1.0, 0.88, 1.08), beige),
        *cluster((0.5, 2.38, 0.5), 0.14, 6, moss, (0.25, 0.03, 0.2), seed=11),
        *cluster((-0.7, 2.2, -0.6), 0.11, 4, moss, (0.15, 0.03, 0.15), seed=12),
    ], "shells": shells, "tris": 4800, "voxel": 0.03, "smooth": 5}

    def leg(name, x, z):
        nails = [ell((x + dx, 0.08, z - 0.38), (0.12, 0.08, 0.1), "#f4ead2") for dx in (-0.18, 0, 0.18)]
        return {"blob": [chain([(x, 0.8, z, 0.34), (x, 0.18, z, 0.33)], beige), ell((x, 0.14, z - 0.05), (0.76, 0.26, 0.82), beige)] + nails,
                "joint": (x, 0.85, z), "weld": name, "tris": 360, "voxel": 0.02, "smooth": 4}
    parts = {"Body": body}
    four_legs(parts, [(-1.15, -0.9), (1.15, -0.9), (-1.15, 1.3), (1.15, 1.3)], leg)
    parts["Tail"] = {"blob": [chain([(0, 0.85, 1.95, 0.16), (0, 0.7, 2.25, 0.06)], beige)], "joint": (0, 0.85, 1.9), "weld": "Tail", "tris": 160, "voxel": 0.016, "smooth": 3}
    pt = ep + smile(1.06, -2.3, 0.16, 0.016, 0.04, "#6a4a30") + blush(0.4, 1.18, -2.1, 0.18, 0.12, alpha=0.45)
    pt += paint(plate_paint, "#ecc48a", soft=0.06, alpha=0.7, parts=["Body"])
    pt += paint([ell((0, 2.38, 0.25), (0.7, 0.3, 0.7))], "#3aa898", soft=0.05, alpha=0.5, parts=["Body"])
    pt += paint([ell((0, 0.6, 0.25), (3.6, 0.5, 3.8))], beige2, soft=0.2, alpha=0.5, parts=["Body"])
    return {"id": "duneshell", "parts": parts, "paint": pt}


# -------------------------------------------------------------------- Sunhorn
def sunhorn():
    orange, cream, horn, hoof, brass = "#e2843c", "#f8e8cc", "#eadcc0", "#583a2a", "#e0b040"
    shells, ep = eyes(0.34, 3.5, -2.12, 0.19, 0.22, 0.12, 26)

    def horn_pts(s):
        pts = []
        for i in range(9):
            t = i / 8
            a = math.radians(-20 + t * 250)
            r = 0.42 * (1 - t * 0.45)
            pts.append((s * (0.36 + t * 0.32), 3.95 + math.sin(a) * r * 0.9, -1.45 + (1 - math.cos(a)) * r * 0.9, 0.17 * (1 - t * 0.6)))
        return pts
    body = {"blob": [
        chain([(0, 2.25, -0.75, 0.82), (0, 2.15, 0.35, 0.86), (0, 2.2, 1.35, 0.8)], orange),
        ell((0, 2.12, -0.98), (1.4, 1.35, 0.95), cream),
        chain([(0, 2.6, -1.0, 0.42), (0, 3.15, -1.4, 0.38)], orange),
        box((0, 3.38, -1.65), (1.08, 1.0, 1.3), orange, p=2.5),
        ell((0, 3.1, -2.2), (0.7, 0.56, 0.6), cream),
        chain([(0, 2.86, -2.12, 0.08), (0, 2.7, -2.08, 0.05)], cream),
        chain(horn_pts(-1), horn), chain(horn_pts(1), horn),
    ], "shells": shells, "tris": 4800, "voxel": 0.026, "smooth": 7}
    ear = {"blob": [ell((-0.74, 3.55, -1.45), (0.62, 0.22, 0.32), orange, rot=(0, 0, 18)), ell((-0.5, 3.6, -1.45), (0.2, 0.2, 0.2), orange)],
           "joint": (-0.5, 3.6, -1.45), "weld": "EarL", "tris": 280, "voxel": 0.016, "smooth": 3}

    def leg(name, x, z):
        return limb(x, z, 1.7, 0.14, 0.24, 0.17, orange, box((x, 0.13, z - 0.03), (0.42, 0.26, 0.48), hoof, p=2.8), name, 340)
    parts = {"Body": body}
    parts.update(side_pair("EarL", ear))
    parts["Tail"] = {"blob": [chain([(0, 2.6, 1.95, 0.16), (0, 2.95, 2.1, 0.2), (0, 3.15, 2.12, 0.1)], cream)], "joint": (0, 2.6, 1.9), "weld": "Tail", "tris": 260, "voxel": 0.016, "smooth": 3}
    four_legs(parts, [(-0.6, -0.85), (0.6, -0.85), (-0.6, 1.4), (0.6, 1.4)], leg)
    pt = ep + smile(2.98, -2.48, 0.1, 0.016, 0.035, "#7a4a30") + blush(0.44, 3.28, -2.15, 0.18, 0.12, alpha=0.45)
    pt += paint([ell((0, 3.82, -2.22), (0.16, 0.26, 0.3))], brass, soft=0.012, parts=["Body"])
    pt += paint([line([(0, 3.72, -2.3), (0, 3.92, -2.25)], 0.012, 0.3)], "#a87a20", soft=0.006, parts=["Body"])
    bands = []
    for s in (-1, 1):
        hp = horn_pts(s)
        for i in (2, 4, 6):
            x, y, z, r = hp[i]
            bands.append(ell((x, y, z), (r * 2.4, r * 0.5, r * 2.4)))
    pt += paint(bands, "#c8b894", soft=0.02, parts=["Body"])
    pt += paint(sym(ell((-0.74, 3.58, -1.5), (0.4, 0.1, 0.16), rot=(0, 0, 18))), "#f8c0a0", soft=0.02, parts=["EarL", "EarR"])
    pt += paint(sym(ell((-0.6, 0.55, -0.85), (0.6, 0.5, 0.6))) + sym(ell((-0.6, 0.55, 1.4), (0.6, 0.5, 0.6))), cream, soft=0.06, alpha=0.8, parts=["LegFL", "LegFR", "LegBL", "LegBR"])
    return {"id": "sunhorn", "parts": parts, "paint": pt}


# ------------------------------------------------------------------ Prismtail
def prismtail():
    slate, slate2, pale, crys, crys2 = "#6478a6", "#53658e", "#c8d2e4", "#5ed6d4", "#a6f0ec"
    shells, ep = eyes(0.33, 1.8, -1.93, 0.2, 0.24, 0.12, 26)
    spikes = []
    for i, (z, h) in enumerate(((-0.75, 0.55), (-0.2, 0.62), (0.35, 0.55), (0.85, 0.45))):
        spikes.append(box((0, 1.85 + h * 0.3, z), (0.18, h, 0.32), crys, rot=(-12, 0, 0), p=5.0))
    body = {"blob": [
        chain([(0, 1.15, -0.85, 0.66), (0, 1.12, 0.1, 0.7), (0, 1.0, 0.95, 0.55)], slate),
        ell((0, 0.92, -0.1), (1.2, 0.75, 1.9), pale),
        box((0, 1.58, -1.45), (1.22, 0.98, 1.2), slate, p=2.4),
        ell((0, 1.32, -1.95), (0.86, 0.5, 0.42), slate),
    ], "shells": shells + spikes, "tris": 3800, "voxel": 0.024, "smooth": 8}

    def frill(s):
        out = []
        for k, a in enumerate((25, 55, 85)):
            r = math.radians(a)
            out.append(box((s * (0.45 + math.sin(r) * 0.35), 1.95 + math.cos(r) * 0.32, -1.1), (0.16, 0.62 - k * 0.08, 0.3), crys, rot=(0, 0, -s * a), p=5.0))
        return out
    fr = {"shells": frill(-1), "joint": (-0.45, 1.95, -1.1), "weld": "EarL", "tris": 600}
    tail = {"blob": [chain([(0, 1.0, 0.95, 0.46), (0, 0.85, 1.7, 0.32), (0, 0.65, 2.4, 0.18), (0, 0.55, 2.85, 0.07)], slate)],
            "shells": [box((0, 1.2 + (0.2 - k * 0.12), 1.3 + k * 0.48), (0.14, 0.4 - k * 0.08, 0.26), crys, rot=(-20, 0, 0), p=5.0) for k in range(3)],
            "joint": (0, 1.0, 0.9), "weld": "Tail", "tris": 800, "voxel": 0.018, "smooth": 5}

    def leg(name, x, z):
        toes = [ell((x + dx, 0.06, z - 0.22), (0.12, 0.1, 0.22), slate, rot=(0, a, 0)) for dx, a in ((-0.12, 20), (0, 0), (0.12, -20))]
        return {"blob": [chain([(x, 0.78, z, 0.17), (x * 1.06, 0.12, z - 0.06, 0.13)], slate)] + toes, "joint": (x, 0.78, z), "weld": name, "tris": 320, "voxel": 0.016, "smooth": 3}
    parts = {"Body": body}
    parts.update(side_pair("FrillL", fr))
    parts["FrillR"]["weld"] = "EarR"
    parts["Tail"] = tail
    four_legs(parts, [(-0.8, -0.75), (0.8, -0.75), (-0.8, 0.6), (0.8, 0.6)], leg)
    pt = ep + smile(1.3, -2.12, 0.3, 0.018, 0.05, "#3a4466") + blush(0.48, 1.5, -1.98, 0.18, 0.12, alpha=0.4)
    dots = [ell((x, 1.62, z), (0.16, 0.14, 0.16)) for x, z in ((-0.45, -0.6), (0.48, -0.3), (-0.5, 0.25), (0.45, 0.6))]
    pt += paint(dots, crys2, soft=0.02, parts=["Body"])
    pt += paint([ell((0, 0.9, 1.6), (0.7, 0.35, 1.8))], pale, soft=0.08, parts=["Tail"])
    return {"id": "prismtail", "parts": parts, "paint": pt}


# ------------------------------------------------------------------ Cloudmane
def cloudmane():
    cream, cream2, gold, ochre, muzzle = "#f6ecd6", "#e8dcc0", "#f0c878", "#c88438", "#f2dcc4"
    shells, ep = eyes(0.33, 4.3, -1.93, 0.19, 0.23, 0.12, 24)
    body = {"blob": [
        ell((0, 2.45, 0.4), (2.35, 1.95, 3.1), cream),
        *cluster((0, 2.75, 0.4), 0.48, 16, cream, (0.7, 0.35, 1.1), seed=21),
        *cluster((0, 3.15, 0.7), 0.36, 9, gold, (0.55, 0.12, 0.7), seed=22, flat=0.75),
        chain([(0, 2.9, -0.9, 0.52), (0, 3.55, -1.1, 0.46), (0, 3.95, -1.25, 0.44)], cream),
        *cluster((0, 3.4, -1.0), 0.32, 8, cream, (0.3, 0.45, 0.2), seed=23),
        box((0, 4.18, -1.38), (1.12, 1.02, 1.28), cream, p=2.4),
        *cluster((0, 4.72, -1.3), 0.26, 8, gold, (0.32, 0.1, 0.3), seed=24),
        box((0, 3.92, -1.95), (0.7, 0.52, 0.55), muzzle, p=2.6),
    ], "shells": shells, "tris": 5200, "voxel": 0.03, "smooth": 4}
    ear = {"blob": [chain([(-0.42, 4.6, -1.35, 0.15), (-0.55, 4.95, -1.35, 0.15), (-0.6, 5.12, -1.33, 0.1)], gold)],
           "joint": (-0.4, 4.6, -1.35), "weld": "EarL", "tris": 260, "voxel": 0.016, "smooth": 3}

    def leg(name, x, z):
        return {"blob": [chain([(x, 1.85, z, 0.27), (x, 0.9, z, 0.24), (x, 0.2, z, 0.25)], cream), box((x, 0.2, z - 0.03), (0.6, 0.42, 0.68), ochre, p=2.4)],
                "joint": (x, 1.85, z), "weld": name, "tris": 380, "voxel": 0.022, "smooth": 4}
    parts = {"Body": body}
    parts.update(side_pair("EarL", ear))
    parts["Tail"] = {"blob": cluster((0, 2.95, 2.05), 0.25, 6, gold, (0.15, 0.18, 0.12), seed=25), "joint": (0, 2.9, 1.85), "weld": "Tail", "tris": 420, "voxel": 0.02, "smooth": 3}
    four_legs(parts, [(-0.7, -0.8), (0.7, -0.8), (-0.7, 1.55), (0.7, 1.55)], leg)
    pt = ep + mouth_w(3.8, -2.22, 0.09, 0.018, "#8a6450") + blush(0.42, 4.05, -1.98, 0.2, 0.13, alpha=0.55)
    pt += paint(sym(ell((-0.12, 3.98, -2.22), (0.08, 0.06, 0.12))), "#8a6450", soft=0.01, parts=["Body"])
    pt += paint(sym(ell((-0.55, 4.95, -1.42), (0.14, 0.34, 0.1))), "#f6b8a8", soft=0.02, parts=["EarL", "EarR"])
    pt += paint([ell((0, 0.5, 0), (5, 0.8, 5))], ochre, soft=0.05, alpha=0.0, parts=["LegFL"])
    return {"id": "cloudmane", "parts": parts, "paint": pt}
