"""Gera o avatar low-poly do Cascapp.

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python art/avatar/build_avatar.py

Plano "2026-11-30 - Cascapp avatar low-poly" no vault. Saídas:
- art/avatar/renders/poses.png  o avatar em repouso e nas poses do boliche (Fase 2);
- art/avatar/avatar.blend       a cena.
Os conceitos da Fase 1 (renders/conceito_*.png) escolheram o corpo B (5 cabeças)
e o rosto 1 (olho escuro oval e sorriso).

Low-poly facetado, de desenho próprio. Cada peça é um loft: anéis de poucos
lados ligados em sequência, com sombreamento chapado. A roupa é uma casca por
cima do corpo. O rosto são adesivos finos projetados na cabeça. Medidas em
metros, de frente para +y (-Z na Godot), pés no chão; o lado direito do boneco
é +x.

Esqueleto de 17 ossos (`bones`). O peso de cada vértice sai da posição dele em
repouso e da região a que a peça pertence (`weights`): braço, perna, tronco...
A roupa usa a mesma função que o corpo, então os dois dobram juntos, e um item
novo não pinta peso nenhum: só diz a região de cada loft.
"""

import math
import os
import random
import sys

import bmesh
import bpy
import mathutils
import numpy as np
from mathutils import Quaternion
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(ROOT, "art", "pool"))
import build_pool as kit  # noqa: E402  só as funções

RENDERS = os.path.join(HERE, "renders")
V = mathutils.Vector
FWD = V((0, 1, 0))
BALL_R = 0.109  # a bola de boliche de verdade (art/bowling/build_bowling.py)

# Os materiais, na ordem dos índices das faces. A Godot vai pintar skin, hair,
# top e bottom; o resto tem cor fixa.
SLOTS = ["skin", "hair", "top", "bottom", "shoe", "sole", "eye", "mouth"]
SKIN, HAIR, TOP, BOTTOM, SHOE, SOLE, EYE, MOUTH = range(len(SLOTS))
COLOURS = {
    "skin": "e0a47c", "hair": "3b2618", "top": "3f7fe0", "bottom": "2f3b55", "shoe": "e9503e",
    "sole": "f4f1ea", "eye": "221b26", "mouth": "7a3434",
}

# As regiões do corpo, para o peso (`weights`). O lado sai do x do vértice.
HEAD, NECK, TORSO, HIPS, ARM, LEG, FOOT = range(1, 8)

P_FACE, P_BACK = 2.6, 2.1  # a frente da cabeça é mais chapada que a nuca


# --- formas -------------------------------------------------------------------

def superellipse(t, p):
    """(cos, sin) do ângulo `t` na superelipse de expoente `p` (2 é o círculo)."""
    c, s = math.cos(t), math.sin(t)
    e = 2.0 / p
    return math.copysign(abs(c) ** e, c), math.copysign(abs(s) ** e, s)


def section(n, w, front, back, p=2.0, phase=math.pi / 2):
    """Anel de `n` pontos (x, y): meia-largura `w`, `front` à frente (+y) e
    `back` atrás. Com a fase padrão, um vértice fica no meio da frente."""
    pts = []
    for k in range(n):
        c, s = superellipse(phase + 2 * math.pi * k / n, p)
        pts.append((w * c, (front if s >= 0 else back) * s))
    return pts


def flat(n):
    """A fase que põe uma face, e não um vértice, no meio da frente."""
    return math.pi / 2 + math.pi / n


def ring_on(centre, lat, fwd, pts):
    """Os pontos 2D de `section` num plano: x em `lat`, y em `fwd`."""
    return [centre + lat * x + fwd * y for x, y in pts]


def frame(tangent, hint):
    """Eixos (lat, fwd) perpendiculares a `tangent`: `lat` perto de `hint`, `fwd` para +y."""
    lat = (hint - tangent * hint.dot(tangent)).normalized()
    fwd = lat.cross(tangent)
    return lat, (fwd if fwd.y >= 0 else -fwd)


def loft(bm, rings, start=None, end=None, mat=0, region=0):
    """Liga anéis do mesmo tamanho em faces. Tampa: None fecha com um polígono;
    um ponto fecha em leque até ele (ponta); False deixa aberto. `region` vai
    para os vértices novos (o peso sai dela)."""
    layer = bm.verts.layers.int.get("region") or bm.verts.layers.int.new("region")
    verts = [[bm.verts.new(V(p)) for p in ring] for ring in rings]
    n = len(verts[0])
    faces = []
    for a, b in zip(verts, verts[1:]):
        for k in range(n):
            faces.append(bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k])))
    for ring, cap in ((verts[0], start), (verts[-1], end)):
        if cap is False:
            continue
        if cap is None:
            faces.append(bm.faces.new(ring))
        else:
            tip = bm.verts.new(V(cap))
            verts.append([tip])
            for k in range(n):
                faces.append(bm.faces.new((ring[k], ring[(k + 1) % n], tip)))
    for f in faces:
        f.material_index = mat
    for ring in verts:
        for v in ring:
            v[layer] = region
    return faces


def finish(bm):
    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])


# --- medidas ------------------------------------------------------------------

def measures(heads=5.0, head_n=12, body_n=12, limb_n=8, bulk=1.1, p_body=2.4):
    """As medidas do avatar (a variante B da Fase 1). A cabeça tem `1/heads` da
    altura; o resto do corpo se mede pela base do pescoço. `bulk` engrossa
    braço, mão e pé; `p_body` é o quanto a seção do tronco e da calça é quadrada."""
    m = {"H": 1.5, "head_n": head_n, "body_n": body_n, "limb_n": limb_n, "hair_n": 2 * head_n,
         "bulk": bulk, "p_body": p_body}
    m["hh"] = hh = m["H"] / heads
    m["chin"] = m["H"] - hh
    m["neck_r"] = 0.2 * hh
    m["collar"] = m["chin"] - 0.12 * hh
    m["crotch"] = 0.575 * m["collar"]
    torso = m["collar"] - m["crotch"]
    for key, f in (("hip", 0.16), ("waist", 0.42), ("chest", 0.70), ("armpit", 0.80),
                   ("shoulder", 0.87), ("shoulder_top", 0.95)):
        m[key] = m["crotch"] + f * torso
    m["knee"] = 0.555 * m["crotch"]
    m["ankle"] = 0.10 * m["crotch"]
    m["shoulder_x"] = 0.158 * (1 + (bulk - 1) * 0.5)
    m["upper_arm"], m["forearm"] = 0.20, 0.23
    m["arm_tilt"] = math.radians(10)
    m["elbow_bend"] = math.radians(14)
    m["leg_x"] = 0.072
    return m


M = measures()


def arm_joints(m, side):
    """Ombro, cotovelo, pulso e as direções do braço e do antebraço em repouso:
    aberto para fora, com o cotovelo um pouco dobrado para a frente."""
    t = m["arm_tilt"]
    down = V((side * math.sin(t), 0, -math.cos(t)))
    fore = (down * math.cos(m["elbow_bend"]) + FWD * math.sin(m["elbow_bend"])).normalized()
    shoulder = V((side * m["shoulder_x"], 0, m["shoulder"]))
    elbow = shoulder + down * m["upper_arm"]
    return shoulder, elbow, elbow + fore * m["forearm"], down, fore


def leg_x(m, side, z):
    """O x do eixo da perna na altura `z`: as pernas abrem um pouco até o tornozelo."""
    top = m["crotch"] + 0.05
    return side * (m["leg_x"] + 0.012 * (1 - (z - m["ankle"]) / (top - m["ankle"])))


def leg_joints(m, side):
    top = m["crotch"] + 0.05
    return tuple(V((leg_x(m, side, z), 0, z)) for z in (top, m["knee"], m["ankle"]))


# --- esqueleto e pesos ------------------------------------------------------------

def bones(m):
    """Os 17 ossos: (nome, cabeça, cauda, pai), no espaço do boneco em repouso."""
    hh = m["hh"]
    out = [("hips", V((0, 0, m["crotch"] + 0.06)), V((0, 0, m["waist"])), None),
           ("spine", V((0, 0, m["waist"])), V((0, 0, m["chest"])), "hips"),
           ("chest", V((0, 0, m["chest"])), V((0, 0, m["collar"])), "spine"),
           ("neck", V((0, 0, m["collar"])), V((0, 0.012, m["chin"] + 0.1 * hh)), "chest"),
           ("head", V((0, 0.012, m["chin"] + 0.1 * hh)), V((0, 0.012, m["H"])), "neck")]
    for s, side in ((1, "r"), (-1, "l")):
        shoulder, elbow, wrist, _, fore = arm_joints(m, s)
        out += [("upper_arm_" + side, shoulder, elbow, "chest"),
                ("forearm_" + side, elbow, wrist, "upper_arm_" + side),
                ("hand_" + side, wrist, wrist + fore * 0.13 * m["bulk"], "forearm_" + side)]
        hip, knee, ankle = leg_joints(m, s)
        out += [("thigh_" + side, hip, knee, "hips"),
                ("shin_" + side, knee, ankle, "thigh_" + side),
                ("foot_" + side, ankle, V((ankle.x, 0.15, 0.03)), "shin_" + side)]
    return out


def smoothstep(e0, e1, x):
    t = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def blend(points, x):
    """Pesos interpolados por `x` entre pontos de controle [(x, {osso: peso})]."""
    if x <= points[0][0]:
        return dict(points[0][1])
    for (x0, a), (x1, b) in zip(points, points[1:]):
        if x <= x1:
            f = (x - x0) / (x1 - x0)
            return {k: a.get(k, 0.0) * (1 - f) + b.get(k, 0.0) * f for k in set(a) | set(b)}
    return dict(points[-1][1])


def mix(a, b, f):
    return {k: a.get(k, 0.0) * (1 - f) + b.get(k, 0.0) * f for k in set(a) | set(b)}


def arm_distance(m, side, p):
    """Quanto `p` está ao longo do braço, do ombro (0) para a ponta dos dedos;
    negativo acima do ombro."""
    shoulder, elbow, wrist, _, fore = arm_joints(m, side)
    segments = [(shoulder, elbow), (elbow, wrist), (wrist, wrist + fore * 0.14)]
    best, start = None, 0.0
    for i, (a, b) in enumerate(segments):
        length = (b - a).length
        u = (b - a) / length
        t = (p - a).dot(u)
        if not (i == 0 and t < 0) and not (i == 2 and t > length):
            t = min(max(t, 0.0), length)
        dist = (p - (a + u * t)).length
        if best is None or dist < best[0]:
            best = (dist, start + t)
        start += length
    return best[1]


def weights(region, p, m):
    """Os pesos (até 4 ossos, somando 1) de um vértice em `p`, em repouso."""
    side = "r" if p.x >= 0 else "l"
    s = 1 if p.x >= 0 else -1
    if region == HEAD:
        w = {"head": 1.0}
    elif region == NECK:
        w = blend([(m["collar"] - 0.04, {"chest": 0.6, "neck": 0.4}), (m["collar"] + 0.01, {"neck": 1.0}),
                   (m["chin"] + 0.2 * m["hh"], {"neck": 0.4, "head": 0.6})], p.z)
    elif region in (TORSO, HIPS):
        # Tronco e quadril seguem a mesma conta pela altura: a barra da camiseta e
        # o cós da calça, na mesma altura, dobram juntos.
        w = blend([(m["crotch"], {"hips": 1.0}), (m["waist"] - 0.03, {"hips": 0.75, "spine": 0.25}),
                   (m["waist"] + 0.05, {"spine": 1.0}), (m["chest"], {"spine": 0.3, "chest": 0.7}),
                   (m["armpit"], {"chest": 1.0})], p.z)
        shoulder = smoothstep(0.10, 0.17, abs(p.x)) * smoothstep(m["armpit"] - 0.03, m["shoulder_top"], p.z)
        w = mix(w, {"upper_arm_" + side: 1.0}, 0.6 * shoulder)
        thigh = smoothstep(m["crotch"] + 0.06, m["crotch"] - 0.02, p.z) * smoothstep(0.02, 0.08, abs(p.x))
        w = mix(w, {"thigh_" + side: 1.0}, 0.7 * thigh)
    elif region == ARM:
        u, f = m["upper_arm"], m["upper_arm"] + m["forearm"]
        a, b, h = "upper_arm_" + side, "forearm_" + side, "hand_" + side
        w = blend([(-0.04, {"chest": 0.35, a: 0.65}), (0.03, {a: 1.0}), (u - 0.035, {a: 1.0}), (u + 0.035, {b: 1.0}),
                   (f - 0.03, {b: 1.0}), (f + 0.012, {b: 0.3, h: 0.7}), (f + 0.03, {h: 1.0})],
                  arm_distance(m, s, p))
    elif region == LEG:
        t, k, f = "thigh_" + side, "shin_" + side, "foot_" + side
        w = blend([(m["ankle"] - 0.01, {k: 0.4, f: 0.6}), (m["ankle"] + 0.03, {k: 1.0}), (m["knee"] - 0.04, {k: 1.0}),
                   (m["knee"] + 0.04, {t: 1.0}), (m["crotch"] - 0.05, {t: 1.0}),
                   (m["crotch"] + 0.05, {"hips": 0.4, t: 0.6})], p.z)
    elif region == FOOT:
        w = blend([(m["ankle"] - 0.02, {"foot_" + side: 1.0}),
                   (m["ankle"] + 0.05, {"shin_" + side: 0.5, "foot_" + side: 0.5})], p.z)
    else:
        raise ValueError("vértice sem região")
    top = sorted(((v, k) for k, v in w.items() if v > 1e-4), reverse=True)[:4]
    total = sum(v for v, _ in top)
    return {k: v / total for v, k in top}


def armature(name, m):
    data = bpy.data.armatures.new(name)
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    for bone, head, tail, parent in bones(m):
        eb = data.edit_bones.new(bone)
        eb.head, eb.tail = head, tail
        if parent:
            eb.parent = data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return obj


def part(name, bm, mats, arm, region, m, offset=V()):
    """A peça na cena, com pele: filha do esqueleto, um grupo de vértices por
    osso. `region` vale para os vértices que não ganharam uma no loft."""
    finish(bm)
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=offset)
    layer = bm.verts.layers.int.get("region")
    bm.verts.index_update()
    skin = [weights((v[layer] if layer and v[layer] else region), v.co, m) for v in bm.verts]
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for mat in mats:
        me.materials.append(mat)
    for poly in me.polygons:
        poly.use_smooth = False
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = arm
    for i, w in enumerate(skin):
        for bone, value in w.items():
            group = obj.vertex_groups.get(bone) or obj.vertex_groups.new(name=bone)
            group.add([i], value, "REPLACE")
    obj.modifiers.new("armature", "ARMATURE").object = arm
    return obj


def check_skin(obj):
    """(maior desvio da soma 1, mais ossos num vértice)."""
    worst, most = 0.0, 0
    for v in obj.data.vertices:
        worst = max(worst, abs(sum(g.weight for g in v.groups) - 1.0))
        most = max(most, len(v.groups))
    return worst, most


# --- cabeça e rosto -------------------------------------------------------------

# Anéis do queixo (z 0) ao alto (z 1), em cabeças: (z, meia-largura, y da frente,
# y de trás). y 0 é o eixo do pescoço.
HEAD_RINGS = [
    (0.00, 0.13, 0.25, 0.08),
    (0.08, 0.24, 0.29, -0.05),
    (0.20, 0.305, 0.31, -0.20),
    (0.32, 0.335, 0.32, -0.34),
    (0.45, 0.345, 0.315, -0.44),
    (0.57, 0.345, 0.31, -0.48),
    (0.71, 0.33, 0.27, -0.47),
    (0.85, 0.27, 0.19, -0.39),
    (0.95, 0.17, 0.08, -0.25),
]
CROWN = V((0.0, -0.09, 1.0))
HEAD_CENTRE = V((0.0, -0.08, 0.5))
EYE_U, EYE_V = 0.15, 0.45


def head_ring(n, z, w, yf, yb):
    mid, half = (yf + yb) / 2, (yf - yb) / 2
    pts = []
    for k in range(n):
        t = math.pi / 2 + 2 * math.pi * k / n
        c, s = superellipse(t, P_FACE if math.sin(t) >= 0 else P_BACK)
        pts.append(V((w * c, mid + half * s, z)))
    return pts


def head_at(t, z):
    """Ponto da cabeça lisa (em cabeças) no ângulo `t` e na altura `z`."""
    z = min(max(z, HEAD_RINGS[0][0]), HEAD_RINGS[-1][0])
    for (z0, *a), (z1, *b) in zip(HEAD_RINGS, HEAD_RINGS[1:]):
        if z <= z1:
            f = (z - z0) / (z1 - z0)
            w, yf, yb = (a[i] + (b[i] - a[i]) * f for i in range(3))
            break
    c, s = superellipse(t, P_FACE if math.sin(t) >= 0 else P_BACK)
    return V((w * c, (yf + yb) / 2 + (yf - yb) / 2 * s, z))


def densify(outline, step):
    """O contorno fechado com pontos a cada `step` no máximo: o adesivo acompanha a
    curva da cabeça em vez de cortar caminho por dentro dela."""
    out = []
    for (u0, v0), (u1, v1) in zip(outline, outline[1:] + outline[:1]):
        parts = max(1, math.ceil(math.hypot(u1 - u0, v1 - v0) / step))
        out += [(u0 + (u1 - u0) * i / parts, v0 + (v1 - v0) * i / parts) for i in range(parts)]
    return out


def decal(bm, bvh, outline, hh, mat, lift=0.0025):
    """Adesivo do rosto: o contorno (u, v em cabeças, de frente) projetado na
    cabeça, com espessura para fechar e não piscar."""
    top, bottom = [], []
    for u, v in densify(outline, 0.02):
        loc, nrm, _, _ = bvh.ray_cast(V((u * hh, 1.0, v * hh)), V((0, -1, 0)))
        if loc is None:
            raise RuntimeError("adesivo fora da cabeça em %r" % ((u, v),))
        top.append(bm.verts.new(loc + nrm * lift))
        bottom.append(bm.verts.new(loc - nrm * 0.004))
    n = len(top)
    faces = [bm.faces.new(top), bm.faces.new(bottom[::-1])]
    for k in range(n):
        faces.append(bm.faces.new((top[k], bottom[k], bottom[(k + 1) % n], top[(k + 1) % n])))
    for f in faces:
        f.material_index = mat


def oval(u, v, a, b, n=8):
    return [(u + a * math.cos(2 * math.pi * k / n), v + b * math.sin(2 * math.pi * k / n)) for k in range(n)]


def strip(points, thick_a, thick_b=None):
    """Faixa ao longo de uma linha (u, v): espessura de `thick_a` no começo a
    `thick_b` no fim."""
    thick_b = thick_a if thick_b is None else thick_b
    upper, lower = [], []
    for i, (u, v) in enumerate(points):
        a = points[max(i - 1, 0)]
        b = points[min(i + 1, len(points) - 1)]
        du, dv = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(du, dv)
        nu, nv = -dv / ln, du / ln
        h = (thick_a + (thick_b - thick_a) * i / (len(points) - 1)) / 2
        upper.append((u + nu * h, v + nv * h))
        lower.append((u - nu * h, v - nv * h))
    return upper + lower[::-1]


def face(bm, bvh, hh):
    """Rosto 1: olho escuro oval, sobrancelha (na cor do cabelo) e sorriso."""
    for side in (1, -1):
        u = side * EYE_U
        decal(bm, bvh, oval(u, EYE_V, 0.03, 0.05), hh, EYE)
        brow = [(u - side * 0.068, 0.588), (u, 0.596), (u + side * 0.068, 0.574)]
        decal(bm, bvh, strip(brow, 0.036, 0.022), hh, HAIR)
    smile = [(u, 0.214 - 0.02 * (1 - (u / 0.07) ** 2)) for u in (-0.07, -0.035, 0.0, 0.035, 0.07)]
    decal(bm, bvh, strip(smile, 0.016), hh, MOUTH)


def nose(bm, hh):
    front = lambda z: head_at(math.pi / 2, z).y  # noqa: E731
    top = V((0, front(0.47) - 0.004, 0.47))
    left = V((-0.055, front(0.3) - 0.03, 0.30))
    right = V((0.055, front(0.3) - 0.03, 0.30))
    tip = V((0, front(0.32) + 0.065, 0.325))
    base = V((0, front(0.285) + 0.012, 0.283))
    t, l, r, p, b = [bm.verts.new(q * hh) for q in (top, left, right, tip, base)]
    for f in ((t, l, p), (t, p, r), (l, b, p), (p, b, r), (t, r, b, l)):
        bm.faces.new(f).material_index = SKIN


def ears(bm, hh):
    outline = [(-0.02, 0.535), (0.02, 0.5), (0.025, 0.4), (-0.01, 0.32), (-0.06, 0.34), (-0.075, 0.46), (-0.05, 0.53)]
    for side in (1, -1):
        inner = [V((side * 0.30, y, z)) * hh for y, z in outline]
        outer = [V((side * 0.37, y - 0.01, z)) * hh for y, z in outline]
        concha = V((side * 0.352, -0.03, 0.43)) * hh
        loft(bm, [inner, outer], start=None, end=concha, mat=SKIN, region=HEAD)


def build_head(m):
    hh, n = m["hh"], m["head_n"]
    bm = bmesh.new()
    rings = [[p * hh for p in head_ring(n, z, w, yf, yb)] for z, w, yf, yb in HEAD_RINGS]
    loft(bm, rings, start=None, end=CROWN * hh, mat=SKIN, region=HEAD)
    nose(bm, hh)
    ears(bm, hh)
    finish(bm)
    face(bm, BVHTree.FromBMesh(bm), hh)
    return bm


# --- cabelo -------------------------------------------------------------------

# Onde o cabelo acaba (em cabeças), pelo ângulo em graus: 90 é a testa, 0 o lado,
# -90 a nuca. O outro lado é o espelho.
HAIRLINE = [(-90, 0.24), (-60, 0.3), (-30, 0.42), (0, 0.54), (30, 0.6), (60, 0.7), (90, 0.79)]


def hairline(t):
    d = math.degrees(t) % 360
    if 90 < d < 270:
        d = 180 - d
    elif d >= 270:
        d -= 360
    for (d0, z0), (d1, z1) in zip(HAIRLINE, HAIRLINE[1:]):
        if d <= d1:
            return z0 + (z1 - z0) * (d - d0) / (d1 - d0)
    return HAIRLINE[-1][1]


def hair_short(m):
    """Curto, com franja de lado. Uma casca sobre a cabeça: a borda em dente de
    serra faz as pontas da franja, da costeleta e da nuca, e a espessura que
    varia por coluna faz os tufos."""
    hh, n = m["hh"], m["hair_n"]
    rng = random.Random(7)
    tuft = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    sweep = math.radians(9)
    rings = []
    for s in (None, 0.0, 0.3, 0.6, 0.85):
        ring = []
        for k in range(n):
            t = math.pi / 2 + 2 * math.pi * k / n
            front, back = max(0.0, math.sin(t)), max(0.0, -math.sin(t))
            z = hairline(t)
            if s is None or s == 0.0:
                if k % 2 == 0:
                    # Ponta: desce e puxa para o lado da franja.
                    z -= 0.09 * front ** 1.5 + 0.06 * back ** 2
                    t -= sweep * front
                else:
                    z += 0.015 * front
                side = math.degrees(t) % 180
                if math.sin(t) > 0 and (8 < side < 25 or 155 < side < 172):
                    z -= 0.12  # costeleta, na frente da orelha
            else:
                z = z + (0.95 - z) * s
            p = head_at(t, z)
            out = (p - HEAD_CENTRE).normalized()
            if s is None:
                ring.append((p - out * 0.02) * hh)
                continue
            thick = (0.035 + 0.06 * s + 0.03 * front * s) * (1 + 0.3 * tuft[k] * s)
            ring.append((p + out * thick + V((0, 0, 0.025 * s * s))) * hh)
        rings.append(ring)
    bm = bmesh.new()
    loft(bm, rings, start=HEAD_CENTRE * hh, end=(CROWN + V((0, -0.02, 0.12))) * hh, mat=HAIR, region=HEAD)
    return bm


# --- corpo e roupa ---------------------------------------------------------------

def neck(bm, m):
    n, r = m["head_n"], m["neck_r"]
    rows = [(m["collar"] - 0.04, r * 0.95), (m["collar"], r * 1.04), (m["chin"] + 0.24 * m["hh"], r)]
    rings = [[V((x, y, z)) for x, y in section(n, rr, rr, rr)] for z, rr in rows]
    loft(bm, rings, None, None, SKIN, NECK)


def along_arm(m, side, rows, k):
    """Anéis ao longo do braço dobrado; `rows` é (distância do ombro, raio)."""
    shoulder, elbow, _, down, fore = arm_joints(m, side)
    rings = []
    for d, r in rows:
        if d < m["upper_arm"] - 1e-6:
            centre, tangent = shoulder + down * d, down
        elif d > m["upper_arm"] + 1e-6:
            centre, tangent = elbow + fore * (d - m["upper_arm"]), fore
        else:
            centre, tangent = elbow, (down + fore).normalized()
        lat, fwd = frame(tangent, V((side, 0, 0)))
        rings.append(ring_on(centre, lat, fwd, section(k, r, r, r, phase=flat(k))))
    return rings


def tee(bm, m):
    """Camiseta: o tronco e as mangas curtas."""
    n, p = m["body_n"], m["p_body"]
    nr = m["neck_r"] * 1.04 / math.cos(math.pi / n)  # o polígono da gola por fora do pescoço
    rows = [
        (m["crotch"] + 0.07, 0.144, 0.096, 0.106),
        (m["waist"], 0.132, 0.092, 0.092),
        (m["chest"], 0.150, 0.110, 0.097),
        (m["armpit"], 0.152, 0.102, 0.094),
        (m["shoulder_top"] - 0.008, 0.150, 0.075, 0.075),
        (m["shoulder_top"] + 0.01, 0.115, 0.068, 0.066),
        (m["collar"] + 0.004, nr + 0.02, nr + 0.016, nr + 0.016),
        (m["collar"] - 0.008, nr + 0.008, nr + 0.008, nr + 0.008),
    ]
    rings = [[V((x, y, z)) for x, y in section(n, w, f, b, p, flat(n))] for z, w, f, b in rows]
    loft(bm, rings, None, None, TOP, TORSO)
    b = m["bulk"]
    for side in (1, -1):
        shoulder, _, _, down, _ = arm_joints(m, side)
        # Começa num domo sobre o ombro, que encosta na linha do tronco.
        rows = [(-0.035, 0.026), (-0.02, 0.042), (0.0, 0.05), (0.04, 0.052), (0.10, 0.051), (0.135, 0.052),
                (0.128, 0.042)]
        rings = along_arm(m, side, [(d, r * b) for d, r in rows], m["limb_n"])
        loft(bm, rings, start=shoulder - down * 0.042, end=None, mat=TOP, region=ARM)


def arms(bm, m):
    """Os braços (pele, da manga ao pulso) e as mãos: palma, dedos juntos e polegar."""
    b = m["bulk"]
    for side in (1, -1):
        rows = [(0.03, 0.047), (0.10, 0.046), (0.20, 0.041), (0.27, 0.044), (0.36, 0.038), (0.43, 0.031)]
        loft(bm, along_arm(m, side, [(d, r * b) for d, r in rows], m["limb_n"]), None, None, SKIN, ARM)
        _, _, wrist, _, fore = arm_joints(m, side)
        lat, fwd = frame(fore, V((side, 0, 0)))
        # A palma olha para a coxa: fina em `lat`, larga em `fwd`; os dedos curvam para dentro.
        rows = [(-0.012, 0.024, 0.017, 0.0), (0.025, 0.034, 0.02, 0.0), (0.066, 0.037, 0.019, 0.002),
                (0.10, 0.034, 0.016, 0.008), (0.128, 0.027, 0.012, 0.016)]
        rings = [ring_on(wrist + fore * d * b - lat * curl * b, lat, fwd, section(8, th * b, wd * b, wd * b, 2.6, 0.0))
                 for d, wd, th, curl in rows]
        loft(bm, rings, None, None, SKIN, ARM)
        base = wrist + (fore * 0.025 + fwd * 0.024 - lat * 0.004) * b
        aim_dir = (fore * 0.5 + fwd * 0.8 - lat * 0.3).normalized()
        t_lat, t_fwd = frame(aim_dir, lat)
        rings = [ring_on(base + aim_dir * d * b, t_lat, t_fwd, section(5, r * b, r * b, r * b))
                 for d, r in ((0.0, 0.016), (0.03, 0.013))]
        loft(bm, rings, start=None, end=base + aim_dir * 0.056 * b, mat=SKIN, region=ARM)


def jeans(bm, m):
    """Calça comprida: o quadril e as pernas, um pouco abertas."""
    n, k, p = m["body_n"], m["limb_n"], m["p_body"]
    rows = [
        (m["waist"] - 0.012, 0.124, 0.086, 0.086),
        (m["hip"], 0.132, 0.086, 0.096),
        (m["crotch"] + 0.02, 0.120, 0.080, 0.088),
        (m["crotch"] - 0.012, 0.07, 0.05, 0.06),
    ]
    rings = [[V((x, y, z)) for x, y in section(n, w, f, b, p, flat(n))] for z, w, f, b in rows]
    loft(bm, rings, None, None, BOTTOM, HIPS)
    c, ankle = m["crotch"], m["ankle"]
    rows = [(c + 0.05, 0.054), (c - 0.02, 0.072), (c - 0.15, 0.070), (m["knee"], 0.061),
            (m["knee"] - 0.09, 0.063), (ankle + 0.045, 0.061), (ankle + 0.06, 0.042)]
    for side in (1, -1):
        rings = [[V((leg_x(m, side, z) + px, py, z)) for px, py in section(k, r, r * 0.95, r * 0.95, phase=flat(k))]
                 for z, r in rows]
        loft(bm, rings, None, None, BOTTOM, LEG)


# Tênis (de cima, em metros): o contorno da sola, do calcanhar à ponta, lado de fora em +x.
SOLE_OUTLINE = [(0.0, -0.078), (0.032, -0.07), (0.044, -0.04), (0.045, 0.02), (0.05, 0.075), (0.046, 0.12),
                (0.03, 0.15), (0.0, 0.16), (-0.03, 0.15), (-0.042, 0.12), (-0.042, 0.075), (-0.04, 0.02),
                (-0.04, -0.04), (-0.03, -0.07)]
# O cabedal: (y, meia-largura, altura do alto), do calcanhar ao bico.
UPPER = [(-0.072, 0.034, 0.075), (-0.05, 0.039, 0.1), (0.0, 0.041, 0.098), (0.045, 0.043, 0.075),
         (0.095, 0.045, 0.055), (0.135, 0.036, 0.045)]


def sneakers(bm, m):
    size = 1.05 + (m["bulk"] - 1)
    for side in (1, -1):
        at = V((side * (m["leg_x"] + 0.014), 0.012, 0.0))
        turn = mathutils.Matrix.Rotation(math.radians(-side * 8), 3, "Z")

        def place(x, y, z):
            return at + turn @ (V((side * x, y, z)) * size)

        sole = [[place(x, y, z) for x, y in SOLE_OUTLINE] for z in (0.0, 0.028)]
        loft(bm, sole, None, None, SOLE, FOOT)
        rings = []
        for y, w, top in UPPER:
            shape = [(-w, 0.024), (-w, top * 0.55), (-w * 0.7, top), (0.0, top + 0.006), (w * 0.7, top),
                     (w, top * 0.55), (w, 0.024)]
            rings.append([place(x, y, z) for x, z in shape])
        loft(bm, rings, start=None, end=place(0, 0.155, 0.035), mat=SHOE, region=FOOT)


def build(name, m, mats):
    """O avatar: o esqueleto e as peças com pele, filhas dele."""
    arm = armature(name, m)
    head_at_chin = V((0, 0.012, m["chin"]))
    part(name + "_head", build_head(m), mats, arm, HEAD, m, head_at_chin)
    part(name + "_hair", hair_short(m), mats, arm, HEAD, m, head_at_chin)
    for suffix, builders in (("_skin", (neck, arms)), ("_top", (tee,)), ("_bottom", (jeans,)), ("_shoes", (sneakers,))):
        bm = bmesh.new()
        for fn in builders:
            fn(bm, m)
        part(name + suffix, bm, mats, arm, 0, m)
    return arm


# --- poses --------------------------------------------------------------------

def q_axis(axis, degrees):
    return Quaternion({"x": (1, 0, 0), "y": (0, 1, 0), "z": (0, 0, 1)}[axis], math.radians(degrees))


def bone_dir(arm, name):
    b = arm.data.bones[name]
    return (b.tail_local - b.head_local).normalized()


def aim(arm, name, parent_w, target, twist=0.0):
    """O giro do osso (no espaço do boneco) que o aponta para `target`, a partir de
    onde o pai já o levou; `twist` gira em volta do próprio osso depois."""
    target = V(target).normalized()
    q = (parent_w @ bone_dir(arm, name)).rotation_difference(target) @ parent_w
    return Quaternion(target, math.radians(twist)) @ q if twist else q


def palm_rest(m, side):
    """Para onde a palma olha em repouso: para a coxa."""
    _, _, _, _, fore = arm_joints(m, side)
    lat, _ = frame(fore, V((side, 0, 0)))
    return -lat


def arm_to(arm, m, side, parent_w, upper_dir, fore_dir, palm):
    """Braço e antebraço apontados para `upper_dir` e `fore_dir`, com o giro do
    braço em volta de si mesmo que deixa a palma mais virada para `palm`."""
    best = None
    for twist in range(-180, 180, 10):
        upper = aim(arm, "upper_arm_" + side, parent_w, upper_dir, twist)
        fore = aim(arm, "forearm_" + side, upper, fore_dir)
        score = (fore @ palm_rest(m, 1 if side == "r" else -1)).dot(V(palm).normalized())
        if best is None or score > best[0]:
            best = (score, upper, fore)
    return best[1], best[2]


def two_bone(arm, side, shift, ankle, knee_hint=FWD):
    """Coxa e canela que levam o tornozelo até `ankle` com o quadril deslocado de
    `shift`; o joelho dobra para o lado de `knee_hint`."""
    thigh, shin = arm.data.bones["thigh_" + side], arm.data.bones["shin_" + side]
    hip = thigh.head_local + shift
    l1, l2 = thigh.length, shin.length
    to = V(ankle) - hip
    d = min(to.length, l1 + l2 - 1e-4)
    u = to.normalized()
    v = (knee_hint - u * knee_hint.dot(u)).normalized()
    a = math.acos(max(-1.0, min(1.0, (l1 * l1 + d * d - l2 * l2) / (2 * l1 * d))))
    knee = hip + (u * math.cos(a) + v * math.sin(a)) * l1
    w_thigh = aim(arm, "thigh_" + side, Quaternion(), knee - hip)
    return w_thigh, aim(arm, "shin_" + side, w_thigh, hip + u * d - knee)


def apply_pose(arm, turns, shift=V()):
    """Põe o esqueleto na pose. `turns`: {osso: giro no espaço do boneco, a partir
    do repouso}; osso fora dele acompanha o pai. `shift` desloca o quadril."""
    def visit(bone, parent_w):
        w = turns.get(bone.name, parent_w)
        rest = bone.matrix_local.to_quaternion()
        pb = arm.pose.bones[bone.name]
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = rest.inverted() @ parent_w.inverted() @ w @ rest
        pb.location = (0, 0, 0)
        for child in bone.children:
            visit(child, w)

    for bone in arm.data.bones:
        if bone.parent is None:
            visit(bone, Quaternion())
    hips = arm.pose.bones["hips"]
    hips.location = hips.bone.matrix_local.to_quaternion().inverted() @ shift


def stride(arm, m, shift, front, back, back_toe):
    """As pernas no passo do arremesso (destro): a esquerda à frente, com o joelho
    dobrado, e a direita atrás, apoiada no bico."""
    turns = {}
    turns["thigh_l"], turns["shin_l"] = two_bone(arm, "l", shift, front)
    turns["thigh_r"], turns["shin_r"] = two_bone(arm, "r", shift, back)
    turns["foot_l"] = Quaternion()
    turns["foot_r"] = q_axis("x", -back_toe)
    return turns


def pose_stand(arm, m):
    return {}, V(), None


def pose_backswing(arm, m):
    shift = V((0.0, 0.05, -0.13))
    t = stride(arm, m, shift, (-0.10, 0.40, m["ankle"]), (0.12, -0.42, m["ankle"] + 0.03), 35)
    t["spine"] = q_axis("x", -12)
    t["chest"] = q_axis("z", -18) @ q_axis("x", -28)
    t["neck"] = q_axis("x", -12)
    t["head"] = q_axis("x", 4)
    t["upper_arm_r"], t["forearm_r"] = arm_to(arm, m, "r", t["chest"], (0.12, -0.75, -0.65), (0.12, -0.75, -0.65),
                                              (0, 1, 0))
    t["upper_arm_l"] = aim(arm, "upper_arm_l", t["chest"], (-0.8, 0.3, -0.5))
    t["forearm_l"] = aim(arm, "forearm_l", t["upper_arm_l"], (-0.7, 0.55, -0.2))
    return t, shift, "hand"


def pose_release(arm, m):
    shift = V((0.0, 0.10, -0.15))
    t = stride(arm, m, shift, (-0.10, 0.46, m["ankle"]), (0.14, -0.40, m["ankle"] + 0.04), 40)
    t["spine"] = q_axis("x", -15)
    t["chest"] = q_axis("z", 10) @ q_axis("x", -32)
    t["neck"] = q_axis("x", -10)
    t["head"] = q_axis("x", 6)
    t["upper_arm_r"], t["forearm_r"] = arm_to(arm, m, "r", t["chest"], (0.1, 0.9, -0.15), (0.1, 0.85, 0.15),
                                              (0, 0.5, 0.86))
    t["upper_arm_l"] = aim(arm, "upper_arm_l", t["chest"], (-0.75, -0.25, -0.55))
    t["forearm_l"] = aim(arm, "forearm_l", t["upper_arm_l"], (-0.6, -0.1, -0.7))
    return t, shift, "floor"


def pose_crossed(arm, m):
    t = {}
    t["upper_arm_r"] = aim(arm, "upper_arm_r", Quaternion(), (0.15, 0.55, -0.82))
    t["forearm_r"] = aim(arm, "forearm_r", t["upper_arm_r"], (-0.95, 0.3, 0.2))
    t["upper_arm_l"] = aim(arm, "upper_arm_l", Quaternion(), (-0.15, 0.58, -0.8))
    t["forearm_l"] = aim(arm, "forearm_l", t["upper_arm_l"], (0.95, 0.38, -0.02))
    t["head"] = q_axis("z", -6) @ q_axis("y", 5)
    return t, V(), None


def pose_wave(arm, m):
    t = {}
    t["upper_arm_r"], t["forearm_r"] = arm_to(arm, m, "r", Quaternion(), (0.85, 0.15, 0.35), (0.25, 0.2, 0.95),
                                              (0, 1, 0))
    t["chest"] = q_axis("z", 6)
    t["head"] = q_axis("z", 10) @ q_axis("y", -6)
    return t, V(), None


POSES = [("Em pé", pose_stand), ("Bola atrás", pose_backswing), ("Bola solta", pose_release),
         ("Braços cruzados", pose_crossed), ("Acenando", pose_wave)]


def lowest(arm):
    """O z mais baixo do avatar deformado, no mundo."""
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    low = math.inf
    for obj in arm.children:
        if obj.type != "MESH":
            continue
        ev = obj.evaluated_get(graph)
        me = ev.to_mesh()
        low = min(low, min((ev.matrix_world @ v.co).z for v in me.vertices))
        ev.to_mesh_clear()
    return low


def ball_in_hand(arm, m):
    """Onde fica o centro da bola na mão direita posada: na frente da palma."""
    _, _, wrist, _, fore = arm_joints(m, 1)
    lat, _ = frame(fore, V((1, 0, 0)))
    rest = wrist + fore * 0.065 * m["bulk"] - lat * (BALL_R + 0.012)
    pb = arm.pose.bones["hand_r"]
    return arm.matrix_world @ (pb.matrix @ pb.bone.matrix_local.inverted() @ rest)


# --- renders ------------------------------------------------------------------

def materials():
    return [kit.material(name, kit.hex_rgb(COLOURS[name]), roughness=0.8) for name in SLOTS]


def studio(scene):
    engines = {e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items}
    scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in engines else "BLENDER_EEVEE"
    scene.view_settings.view_transform = "Standard"
    scene.eevee.taa_render_samples = 48
    world = bpy.data.worlds.new("studio")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.42, 0.40, 0.50, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.45
    scene.world = world
    floor = bpy.data.meshes.new("floor")
    floor.from_pydata([(-12, -9, 0), (12, -9, 0), (12, 9, 0), (-12, 9, 0)], [], [(0, 1, 2, 3)])
    floor.materials.append(kit.material("floor", kit.hex_rgb("d8d4e2"), roughness=0.9))
    scene.collection.objects.link(bpy.data.objects.new("floor", floor))
    for name, loc, energy, size in (("key", (2.0, 3.4, 3.2), 300, 2.5), ("fill", (-3.0, 2.2, 1.8), 70, 4.0),
                                    ("rim", (0.6, -3.4, 2.9), 260, 2.0)):
        light = bpy.data.lights.new(name, "AREA")
        # Mais longe e maior que na Fase 1, para cobrir a fileira toda; a energia
        # sobe com o quadrado da distância.
        light.energy = energy * 1.4 ** 2
        light.size = size * 1.6
        obj = bpy.data.objects.new(name, light)
        obj.location = V(loc) * 1.4
        obj.rotation_euler = (V((0, 0, 0.9)) - obj.location).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(obj)


def label(scene, text, location, size, ink, font):
    curve = bpy.data.curves.new("label", "FONT")
    curve.body = text
    curve.size = size
    curve.align_x = "CENTER"
    curve.font = font
    curve.materials.append(ink)
    obj = bpy.data.objects.new("label", curve)
    obj.location = location
    obj.rotation_euler = (math.radians(90), 0, math.radians(180))
    scene.collection.objects.link(obj)
    return obj


def pixels(path):
    """A imagem como (altura, largura, 4), linha 0 embaixo."""
    img = bpy.data.images.load(path)
    w, h = img.size
    px = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    bpy.data.images.remove(img)
    return px.reshape(h, w, 4)


def shot(scene, cam, name, w, h):
    path = os.path.join(RENDERS, "_%s.png" % name)
    kit.render(scene, cam, path, w, h)
    rgba = pixels(path)
    os.remove(path)
    return rgba


def save(rgba, path):
    img = kit.image_from_array(os.path.basename(path), rgba)
    kit.save_png(img, path)
    bpy.data.images.remove(img)


def pose_sheet(scene, mats):
    """O avatar nas poses, lado a lado: uma fileira vista pela direita (o braço da
    bola) e outra pela esquerda."""
    ink = kit.material("ink", kit.hex_rgb("3a3550"), roughness=0.9)
    font = bpy.data.fonts.load("C:/Windows/Fonts/segoeui.ttf")
    ball_mat = kit.material("ball", kit.hex_rgb("5b3fd6"), roughness=0.25, coat=0.6)
    spacing = 1.15
    figures = []
    for i, (title, fn) in enumerate(POSES):
        x = (len(POSES) - 1) / 2 * spacing - i * spacing
        arm = build("pose_%d" % i, M, mats)
        turns, shift, ball = fn(arm, M)
        apply_pose(arm, turns, shift)
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=2, radius=BALL_R)
        mesh = bpy.data.meshes.new("ball")
        bm.to_mesh(mesh)
        bm.free()
        mesh.materials.append(ball_mat)
        for poly in mesh.polygons:
            poly.use_smooth = False
        ball_obj = bpy.data.objects.new("ball_%d" % i, mesh)
        scene.collection.objects.link(ball_obj)
        ball_obj.hide_render = ball is None
        label(scene, title, (x, 1.0, 0.03), 0.06, ink, font)
        figures.append((arm, x, ball, ball_obj))
    cam = kit.camera(scene, "poses", (0.0, 10.0, 2.6), (0.0, 0.0, 0.7), 50, ortho=5.8)
    rows = []
    for row, turn in enumerate((55, -30)):
        for arm, x, ball, ball_obj in figures:
            arm.location = (x, 0, 0)
            arm.rotation_euler = (0, 0, math.radians(turn))
            arm.location.z -= lowest(arm)
            bpy.context.view_layer.update()
            if ball == "hand":
                ball_obj.location = ball_in_hand(arm, M)
            elif ball == "floor":
                ball_obj.location = arm.matrix_world @ V((0.15, 0.85, 0))
                ball_obj.location.z = BALL_R
        for obj in scene.objects:
            if obj.name.startswith("label"):
                obj.hide_render = row > 0
        rows.append(shot(scene, cam, "poses_%d" % row, 1800, 900))
    save(np.concatenate(rows[::-1], axis=0), os.path.join(RENDERS, "poses.png"))


def main():
    scene = kit.reset()
    os.makedirs(RENDERS, exist_ok=True)
    studio(scene)
    mats = materials()

    arm = build("avatar", M, mats)
    for obj in arm.children:
        worst, most = check_skin(obj)
        tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
        print("%-14s %4d triângulos  soma dos pesos fora de 1: %.6f  ossos por vértice: %d" % (obj.name, tris, worst, most))
    for obj in [arm] + list(arm.children):
        obj.hide_render = True
    pose_sheet(scene, mats)

    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "avatar.blend"))


if __name__ == "__main__":
    main()
