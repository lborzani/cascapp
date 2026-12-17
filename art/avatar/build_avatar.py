"""Gera o avatar low-poly do Cascapp.

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python art/avatar/build_avatar.py

Plano "2026-11-30 - Cascapp avatar low-poly" no vault. Saídas:
- art/avatar/renders/poses.png        o avatar padrão em repouso e nas poses do boliche;
- art/avatar/renders/itens_looks.png  avatares vestindo toda a coleção da loja;
- art/avatar/renders/itens_cabeca.png os cabelos, chapéus e óculos de perto;
- assets/avatar/avatar.glb            o esqueleto, o corpo e todos os itens, para a Godot;
- assets/avatar/icons/<item>.png      o ícone de cada item na loja;
- art/avatar/avatar.blend             a cena.
Os conceitos da Fase 1 (renders/conceito_*.png) escolheram o corpo B (5 cabeças)
e o rosto 1 (olho escuro oval e sorriso).

Low-poly facetado, de desenho próprio. Cada peça é um loft: anéis de poucos
lados ligados em sequência, com sombreamento chapado. A roupa é uma casca por
cima do corpo. Rosto, bolso e estampas são adesivos finos projetados na peça.
Medidas em metros, de frente para +y (-Z na Godot), pés no chão; o lado direito
do boneco é +x.

Esqueleto de 17 ossos (`bones`). O peso de cada vértice sai da posição dele em
repouso e da região a que a peça pertence (`weights`): braço, perna, tronco...
A roupa usa a mesma função que o corpo, então os dois dobram juntos.

Item novo da loja: uma função que devolve um bmesh (cada loft diz a sua região
e o seu material da `PALETTE`) e uma linha em `ITEMS`. Cabelo sai também
achatado, para ficar por baixo de qualquer chapéu (`UNDER_HAT`).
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
# Onde a bola fica na mão: o centro a `GRIP` (vezes `bulk`) do pulso, ao longo
# dos dedos, e a um raio e pouco da palma. A pegada na ponta dos dedos dá ao braço
# o alcance que o boliche pede (`reach`).
GRIP = 0.09

# Os materiais: nome -> (cor, aspereza, metal). A Godot pinta os quatro
# primeiros com as cores livres do visual; os outros têm cor fixa.
PALETTE = {
    "skin": ("e0a47c", 0.8, 0.0), "hair": ("3b2618", 0.8, 0.0), "top": ("3f7fe0", 0.8, 0.0),
    "bottom": ("2f3b55", 0.8, 0.0),
    "eye": ("221b26", 0.5, 0.0), "mouth": ("7a3434", 0.7, 0.0),
    "white": ("f4f1ea", 0.7, 0.0), "black": ("24222a", 0.6, 0.0), "red": ("e9503e", 0.7, 0.0),
    "cream": ("efe3c8", 0.8, 0.0), "brown": ("7a5233", 0.7, 0.0), "yellow": ("f2b230", 0.8, 0.0),
    "gold": ("ffd25a", 0.35, 0.6), "lens": ("1a1d24", 0.1, 0.2), "mirror": ("5fd3ff", 0.15, 0.5),
    "mint": ("3dffd0", 0.6, 0.0), "violet": ("a66bff", 0.7, 0.0), "night": ("070a1f", 0.7, 0.0),
    "santa": ("cf1f38", 0.8, 0.0),
}
MATS = list(PALETTE)
SKIN, HAIR, TOP, BOTTOM, EYE, MOUTH, WHITE, BLACK, RED, CREAM, BROWN, YELLOW, GOLD, LENS, MIRROR, MINT, VIOLET, \
    NIGHT, SANTA = range(len(MATS))

# As regiões do corpo, para o peso (`weights`). O lado sai do x do vértice.
# HANG é o cabelo que desce da cabeça para as costas.
HEAD, NECK, TORSO, HIPS, ARM, LEG, FOOT, HANG = range(1, 9)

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


def region_layer(bm):
    """A camada da região dos vértices. Criar camada invalida os vértices que já
    existem, por isso cada construtor a pega antes de criar os seus."""
    return bm.verts.layers.int.get("region") or bm.verts.layers.int.new("region")


def tag(bm, verts, region):
    layer = region_layer(bm)
    for v in verts:
        v[layer] = region


def loft(bm, rings, start=None, end=None, mat=0, region=0):
    """Liga anéis do mesmo tamanho em faces. Tampa: None fecha com um polígono;
    um ponto fecha em leque até ele (ponta); False deixa aberto. `region` vai
    para os vértices novos (o peso sai dela). Devolve as faces na ordem: as de
    cada par de anéis seguidos, e depois as tampas."""
    region_layer(bm)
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
    tag(bm, [v for ring in verts for v in ring], region)
    return faces


def tube_loop(bm, rings, mat, region):
    """Anéis ligados em roda, o último de volta no primeiro: um aro fechado."""
    region_layer(bm)
    verts = [[bm.verts.new(V(p)) for p in ring] for ring in rings]
    n = len(verts[0])
    for a, b in zip(verts, verts[1:] + verts[:1]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k])).material_index = mat
    tag(bm, [v for ring in verts for v in ring], region)


def slab(bm, rows, drop, mat, region):
    """Placa com espessura: `rows` é uma grade de pontos (a face de cima) e a de
    baixo é ela deslocada de `-drop`."""
    region_layer(bm)
    top = [[bm.verts.new(V(p)) for p in row] for row in rows]
    bot = [[bm.verts.new(V(p) - V(drop)) for p in row] for row in rows]
    r, c = len(rows), len(rows[0])
    faces = []
    for i in range(r - 1):
        for j in range(c - 1):
            faces.append(bm.faces.new((top[i][j], top[i][j + 1], top[i + 1][j + 1], top[i + 1][j])))
            faces.append(bm.faces.new((bot[i][j], bot[i + 1][j], bot[i + 1][j + 1], bot[i][j + 1])))
    edge = ([(0, j) for j in range(c)] + [(i, c - 1) for i in range(1, r)] +
            [(r - 1, j) for j in range(c - 2, -1, -1)] + [(i, 0) for i in range(r - 2, 0, -1)])
    for (ai, aj), (bi, bj) in zip(edge, edge[1:] + edge[:1]):
        faces.append(bm.faces.new((top[ai][aj], bot[ai][aj], bot[bi][bj], top[bi][bj])))
    for f in faces:
        f.material_index = mat
    tag(bm, [v for row in top + bot for v in row], region)


def ball(bm, centre, radius, mat, region, subdivisions=1):
    region_layer(bm)
    ret = bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=radius,
                                     matrix=mathutils.Matrix.Translation(centre))
    for f in {f for v in ret["verts"] for f in v.link_faces}:
        f.material_index = mat
    tag(bm, ret["verts"], region)


def stamp(bm, bvh, origins, direction, mat, lift=0.003, sink=0.004):
    """Adesivo: cada ponto de `origins` vai, na direção `direction`, até a
    superfície do `bvh`; o adesivo fica por cima dela, com espessura para fechar
    e não piscar."""
    top, bottom = [], []
    for o in origins:
        loc, nrm, _, _ = bvh.ray_cast(V(o), V(direction))
        if loc is None:
            raise RuntimeError("adesivo fora da peça em %r" % (tuple(o),))
        top.append(bm.verts.new(loc + nrm * lift))
        bottom.append(bm.verts.new(loc - nrm * sink))
    n = len(top)
    faces = [bm.faces.new(top), bm.faces.new(bottom[::-1])]
    for k in range(n):
        faces.append(bm.faces.new((top[k], bottom[k], bottom[(k + 1) % n], top[(k + 1) % n])))
    for f in faces:
        f.material_index = mat


def densify(outline, step):
    """O contorno fechado (u, v) com pontos a cada `step` no máximo: o adesivo
    acompanha a curva da peça em vez de cortar caminho por dentro dela."""
    out = []
    for (u0, v0), (u1, v1) in zip(outline, outline[1:] + outline[:1]):
        parts = max(1, math.ceil(math.hypot(u1 - u0, v1 - v0) / step))
        out += [(u0 + (u1 - u0) * i / parts, v0 + (v1 - v0) * i / parts) for i in range(parts)]
    return out


def front_stamp(bm, bvh, outline, mat, lift=0.003, step=0.012):
    """Adesivo de frente: `outline` em (x, z) do boneco, projetado na peça de +y."""
    stamp(bm, bvh, [(x, 1.0, z) for x, z in densify(outline, step)], (0, -1, 0), mat, lift)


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


def star(u, v, outer, inner, points=5):
    return [(u + (outer if k % 2 == 0 else inner) * math.sin(math.pi * k / points),
             v + (outer if k % 2 == 0 else inner) * math.cos(math.pi * k / points)) for k in range(2 * points)]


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
# A cabeça é montada com o queixo na origem; no boneco ela fica aqui.
HEAD_AT = V((0, 0.012, M["chin"]))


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
    elif region == HANG:
        # Cabelo comprido: a ponta acompanha o tronco, não a cabeça.
        w = blend([(m["chin"] - 0.6 * m["hh"], {"chest": 0.7, "neck": 0.3}),
                   (m["chin"], {"neck": 0.5, "head": 0.5}), (m["chin"] + 0.3 * m["hh"], {"head": 1.0})], p.z)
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
        w = blend([(-0.04, {"chest": 0.35, a: 0.65}), (0.03, {a: 1.0}), (u - 0.05, {a: 1.0}), (u + 0.05, {b: 1.0}),
                   (f - 0.03, {b: 1.0}), (f + 0.012, {b: 0.3, h: 0.7}), (f + 0.03, {h: 1.0})],
                  arm_distance(m, s, p))
    elif region == LEG:
        t, k, f = "thigh_" + side, "shin_" + side, "foot_" + side
        w = blend([(m["ankle"] - 0.01, {k: 0.4, f: 0.6}), (m["ankle"] + 0.03, {k: 1.0}), (m["knee"] - 0.04, {k: 1.0}),
                   (m["knee"] + 0.04, {t: 1.0}), (m["crotch"] - 0.05, {t: 1.0}),
                   (m["crotch"] + 0.05, {"hips": 0.4, t: 0.6})], p.z)
    elif region == FOOT:
        # Do tornozelo para cima, a mesma conta da perna: o cano do calçado e a
        # canela dobram juntos.
        w = blend([(m["ankle"] - 0.03, {"foot_" + side: 1.0}),
                   (m["ankle"] - 0.01, {"shin_" + side: 0.4, "foot_" + side: 0.6}),
                   (m["ankle"] + 0.03, {"shin_" + side: 1.0})], p.z)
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


OPEN_EDGES = {}


def part(name, bm, mats, arm, region, m, offset=V()):
    """A peça na cena, com pele: filha do esqueleto, um grupo de vértices por
    osso. `region` vale para os vértices que não ganharam uma no loft."""
    finish(bm)
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=offset)
    # Toda peça é fechada: aresta com mais ou menos de duas faces é furo ou dobra.
    OPEN_EDGES[name] = sum(1 for e in bm.edges if len(e.link_faces) != 2)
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


def surface(t, z):
    """Ponto e direção para fora na cabeça (em cabeças). Abaixo dos olhos, onde a
    cabeça afina, o cabelo cai reto: o ponto fica na largura dos olhos."""
    if z > HEAD_RINGS[-1][0]:
        f = (z - HEAD_RINGS[-1][0]) / (CROWN.z - HEAD_RINGS[-1][0])
        p = head_at(t, HEAD_RINGS[-1][0]).lerp(CROWN, min(f, 1.0))
        return p, (p - HEAD_CENTRE).normalized()
    if z >= EYE_V:
        p = head_at(t, z)
        return p, (p - HEAD_CENTRE).normalized()
    q = head_at(t, EYE_V)
    return V((q.x, q.y, z)), V((q.x, q.y - HEAD_CENTRE.y, 0)).normalized()


def profile(table, t):
    """Altura (em cabeças) de uma tabela [(graus, z)] no ângulo `t`: 90 é a
    testa, 0 o lado direito, -90 a nuca; o lado esquerdo é o espelho."""
    d = math.degrees(t) % 360
    if 90 < d < 270:
        d = 180 - d
    elif d >= 270:
        d -= 360
    for (d0, z0), (d1, z1) in zip(table, table[1:]):
        if d <= d1:
            return z0 + (z1 - z0) * (d - d0) / (d1 - d0)
    return table[-1][1]


def face(bm, bvh, hh):
    """Rosto 1: olho escuro oval, sobrancelha (na cor do cabelo) e sorriso."""
    def put(outline, mat):
        stamp(bm, bvh, [(u * hh, 1.0, v * hh) for u, v in densify(outline, 0.02)], (0, -1, 0), mat, 0.0025)

    for side in (1, -1):
        u = side * EYE_U
        put(oval(u, EYE_V, 0.03, 0.05), EYE)
        put(strip([(u - side * 0.068, 0.588), (u, 0.596), (u + side * 0.068, 0.574)], 0.036, 0.022), HAIR)
    put(strip([(u, 0.214 - 0.02 * (1 - (u / 0.07) ** 2)) for u in (-0.07, -0.035, 0.0, 0.035, 0.07)], 0.016), MOUTH)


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


# --- corpo --------------------------------------------------------------------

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


def sleeve(bm, m, rows, mat, tip=0.007):
    """Manga dos dois lados: `rows` é (distância do ombro, raio), já com o domo
    sobre o ombro no começo (fechado em ponta `tip` acima dele); a última fileira
    é a borda de dentro."""
    b = m["bulk"]
    faces = []
    for side in (1, -1):
        shoulder, _, _, down, _ = arm_joints(m, side)
        rings = along_arm(m, side, [(d, r * b) for d, r in rows], m["limb_n"])
        faces += loft(bm, rings, start=shoulder - down * (-rows[0][0] + tip), end=None, mat=mat, region=ARM)
    return faces


def arms(bm, m):
    """Os braços (pele, do domo do ombro ao pulso) e as mãos: palma, dedos juntos e polegar."""
    b = m["bulk"]
    rows = [(-0.035, 0.022), (-0.02, 0.036), (0.0, 0.044), (0.03, 0.046), (0.10, 0.046), (0.20, 0.041),
            (0.27, 0.044), (0.36, 0.038), (0.43, 0.031)]
    sleeve(bm, m, rows + [(0.43, 0.02)], SKIN, tip=0.003)
    for side in (1, -1):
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


def trunk(bm, m, rows, mat, region=TORSO, start=None, end=None):
    """Um loft do tronco: `rows` é (z, meia-largura, frente, trás)."""
    n, p = m["body_n"], m["p_body"]
    rings = [[V((x, y, z)) for x, y in section(n, w, f, b, p, flat(n))] for z, w, f, b in rows]
    return loft(bm, rings, start, end, mat, region)


def legs(bm, m, rows, mat, flare=0.95):
    """As duas pernas: `rows` é (z, raio); o eixo abre um pouco até o tornozelo."""
    k = m["limb_n"]
    faces = []
    for side in (1, -1):
        rings = [[V((leg_x(m, side, z) + px, py, z)) for px, py in section(k, r, r * flare, r * flare, phase=flat(k))]
                 for z, r in rows]
        faces += loft(bm, rings, None, None, mat, LEG)
    return faces


def neck_ring(m):
    """O raio do polígono da gola que fica por fora do pescoço."""
    return m["neck_r"] * 1.04 / math.cos(math.pi / m["body_n"])


def torso_skin(bm, m):
    """O tronco de pele, por baixo da roupa (aparece na regata)."""
    nr = neck_ring(m)
    trunk(bm, m, [(m["waist"] - 0.02, 0.118, 0.078, 0.08), (m["waist"], 0.120, 0.080, 0.080),
                  (m["chest"], 0.138, 0.098, 0.086), (m["armpit"], 0.140, 0.090, 0.082),
                  (m["shoulder_top"] - 0.012, 0.138, 0.064, 0.064), (m["shoulder_top"] + 0.006, 0.104, 0.058, 0.056),
                  (m["collar"] - 0.004, nr, nr, nr)], SKIN)


def legs_skin(bm, m):
    """Quadril e pernas de pele, por baixo da roupa (aparecem na bermuda)."""
    c = m["crotch"]
    trunk(bm, m, [(m["waist"] - 0.02, 0.114, 0.076, 0.078), (m["hip"], 0.122, 0.078, 0.088),
                  (c + 0.02, 0.110, 0.072, 0.080), (c - 0.004, 0.05, 0.036, 0.044)], SKIN, HIPS)
    legs(bm, m, [(c + 0.05, 0.05), (c - 0.02, 0.064), (c - 0.15, 0.058), (m["knee"], 0.047),
                 (m["knee"] - 0.07, 0.052), (m["ankle"] + 0.05, 0.036), (m["ankle"] - 0.01, 0.034)], SKIN)


def body(m):
    """As peças do corpo {nome: (bmesh, deslocamento, região padrão)} e as superfícies em que os
    itens se apoiam (`head`, na cabeça montada na origem, e `torso`)."""
    head = build_head(m)
    torso = bmesh.new()
    torso_skin(torso, m)
    finish(torso)
    skin = bmesh.new()
    neck(skin, m)
    arms(skin, m)
    legs_bm = bmesh.new()
    legs_skin(legs_bm, m)
    surfaces = {"head": BVHTree.FromBMesh(head), "torso": BVHTree.FromBMesh(torso)}
    parts = {"body_head": (head, HEAD_AT, HEAD), "body_skin": (skin, V(), 0), "body_torso": (torso, V(), 0),
             "body_legs": (legs_bm, V(), 0)}
    return parts, surfaces


# --- cabelos ------------------------------------------------------------------

# Onde o cabelo acaba (em cabeças), pelo ângulo em graus (ver `profile`).
HAIRLINE = [(-90, 0.24), (-60, 0.3), (-30, 0.42), (0, 0.54), (30, 0.6), (60, 0.7), (90, 0.79)]
# Acima desta linha, o cabelo achatado (o de baixo do chapéu) fica rente.
UNDER_HAT = [(-90, 0.37), (-60, 0.4), (-30, 0.45), (0, 0.47), (30, 0.53), (60, 0.61), (90, 0.65)]
FLAT = 0.022  # a espessura do cabelo achatado, em cabeças


def tufts(seed, n):
    rng = random.Random(seed)
    return [rng.uniform(-1.0, 1.0) for _ in range(n)]


def hair_shell(m, edge, thick, flat_hair, levels=(0.0, 0.3, 0.6, 0.85, 0.96), crown=0.1, region=HEAD):
    """A casca do cabelo, com espessura: por fora, da borda (`edge`: (k, t) ->
    (t, z da borda)) ao alto; por dentro, rente à cabeça (ou, onde o cabelo
    desce abaixo dela, a espessura de uma mecha). `thick(k, j, t, s, z)` é o
    quanto ele sai da cabeça na coluna `k` e na fileira `j`; `crown`, o quanto
    o alto sobe. Achatado, fica rente acima de `UNDER_HAT`."""
    hh, n = m["hh"], m["hair_n"]
    cols = [edge(k, math.pi / 2 + 2 * math.pi * k / n) for k in range(n)]
    outer, inner = [], []
    for j, s in enumerate(levels):
        o_ring, i_ring = [], []
        for k, (t, zb) in enumerate(cols):
            z = zb + (0.99 - zb) * s
            p, out = surface(t, z)
            th = thick(k, j, t, s, z)
            lift = 0.025 * s * s
            if flat_hair and z > profile(UNDER_HAT, t) - 0.04:
                th, lift = min(th, FLAT), 0.0
            o_ring.append((p + out * th + V((0, 0, lift))) * hh)
            i_ring.append((p - out * 0.02 if z >= EYE_V else p + out * max(th - 0.04, 0.004)) * hh)
        outer.append(o_ring)
        inner.append(i_ring)
    bm = bmesh.new()
    top = FLAT + 0.01 if flat_hair else crown
    loft(bm, inner[::-1] + outer, start=(CROWN - V((0, 0, 0.1))) * hh, end=(CROWN + V((0, -0.02, top))) * hh,
         mat=HAIR, region=region)
    return bm


def hair_short(m, ctx, flat_hair):
    """Curto, com franja de lado: as pontas da borda descem e puxam para um lado."""
    tuft = tufts(7, m["hair_n"])

    def edge(k, t):
        front, back = max(0.0, math.sin(t)), max(0.0, -math.sin(t))
        z = profile(HAIRLINE, t)
        if k % 2 == 0:
            z -= 0.09 * front ** 1.5 + 0.06 * back ** 2
            t -= math.radians(9) * front
        else:
            z += 0.015 * front
        side = math.degrees(t) % 180
        if math.sin(t) > 0 and (8 < side < 25 or 155 < side < 172):
            z -= 0.12  # costeleta, na frente da orelha
        return t, z

    return hair_shell(m, edge, lambda k, j, t, s, z: (0.035 + 0.06 * s + 0.03 * max(0.0, math.sin(t)) * s)
                      * (1 + 0.3 * tuft[k] * s), flat_hair)


def hair_buzz(m, ctx, flat_hair):
    """Raspado: rente à cabeça, sem franja."""
    return hair_shell(m, lambda k, t: (t, profile(HAIRLINE, t) + (0.012 if k % 2 else 0.0)),
                      lambda k, j, t, s, z: 0.016 + 0.008 * s, flat_hair, crown=0.025)


# Comprido: emoldura o rosto até o queixo e desce nas costas.
LONG = [(-90, -0.55), (-60, -0.5), (-30, -0.3), (0, -0.05), (30, 0.0), (45, 0.1), (55, 0.62), (70, 0.76), (90, 0.8)]


def hair_long(m, ctx, flat_hair):
    tuft = tufts(11, m["hair_n"])

    def edge(k, t):
        z = profile(LONG, t)
        if k % 2 == 0 and z < 0.3:
            z -= 0.05  # pontas desfiadas
        return t, z

    def thick(k, j, t, s, z):
        if z < EYE_V:
            return 0.05
        part = 0.45 if k == 0 and s > 0.2 else 1.0  # risca no meio
        return ((0.03 + 0.045 * s) * (1 + 0.15 * tuft[k] * s) + 0.02 * max(0.0, math.sin(t)) * s) * part

    return hair_shell(m, edge, thick, flat_hair, crown=0.07, region=HANG)


def hair_bun(m, ctx, flat_hair):
    """Coque: puxado para trás, com o coque no alto da cabeça."""
    bm = hair_shell(m, lambda k, t: (t, profile(HAIRLINE, t) + 0.02 * max(0.0, math.sin(t))),
                    lambda k, j, t, s, z: 0.026 + 0.014 * s, flat_hair, crown=0.045)
    if not flat_hair:
        hh = m["hh"]
        ball(bm, (CROWN + V((0, -0.08, 0.13))) * hh, 0.15 * hh, HAIR, HEAD)
    return bm


CURLY = [(-90, 0.3), (-30, 0.38), (0, 0.45), (30, 0.56), (60, 0.68), (90, 0.75)]


def hair_curly(m, ctx, flat_hair):
    """Cacheado: volume grande; as colunas e as fileiras alternam para dentro e
    para fora, e isso faz os cachos. Debaixo do chapéu, eles escapam embaixo."""
    tuft = tufts(3, m["hair_n"])
    return hair_shell(m, lambda k, t: (t, profile(CURLY, t) + (-0.035 if k % 2 == 0 else 0.0)),
                      lambda k, j, t, s, z: (0.1 + 0.07 * s) * (1 + 0.15 * tuft[k] + (0.22 if (k + j) % 2 else -0.12)),
                      flat_hair, levels=(0.0, 0.2, 0.4, 0.6, 0.78, 0.92, 1.0), crown=0.17)


def hair_spiky(m, ctx, flat_hair):
    """Espetado: lados curtos e pontas para cima e para trás."""
    hh = m["hh"]
    bm = hair_shell(m, lambda k, t: (t, profile(HAIRLINE, t) - (0.03 if k % 2 == 0 else 0.0)),
                    lambda k, j, t, s, z: 0.03 + 0.04 * s, flat_hair, crown=0.07)
    if flat_hair:
        return bm
    for d, z, reach in ((90, 0.9, 0.17), (50, 0.86, 0.16), (130, 0.86, 0.16), (10, 0.78, 0.13), (170, 0.78, 0.13),
                        (-40, 0.84, 0.15), (-140, 0.84, 0.15), (-90, 0.88, 0.17), (-90, 0.99, 0.19)):
        t = math.radians(d)
        p, out = surface(t, z)
        base = p + out * 0.05
        aim_dir = (out + V((0, -0.35, 0.9))).normalized()
        lat, fwd = frame(aim_dir, out.cross(aim_dir) if out.cross(aim_dir).length > 1e-3 else V((1, 0, 0)))
        ring = ring_on(base * hh, lat, fwd, [(x * hh, y * hh) for x, y in section(3, 0.085, 0.085, 0.085)])
        loft(bm, [ring], start=None, end=(base + aim_dir * reach) * hh, mat=HAIR, region=HEAD)
    return bm


# --- chapéus ------------------------------------------------------------------

HAT_LINE = [(-90, 0.5), (-60, 0.53), (-30, 0.58), (0, 0.62), (30, 0.66), (60, 0.71), (90, 0.74)]
BEANIE_LINE = [(-90, 0.42), (-60, 0.45), (-30, 0.5), (0, 0.52), (30, 0.58), (60, 0.66), (90, 0.7)]


def hat_ring(m, line, s, off, n=24):
    hh = m["hh"]
    ring = []
    for k in range(n):
        t = math.pi / 2 + 2 * math.pi * k / n
        zb = profile(line, t)
        p, out = surface(t, zb + (0.95 - zb) * s)
        ring.append((p + out * off) * hh)
    return ring


def hat_shell(m, line, steps, mat, crown):
    """A copa: da borda (`line`) ao alto, afastada da cabeça (`steps`: [(s,
    afastamento)]); por dentro, uma borda rente ao cabelo achatado. Devolve o
    bmesh e as faces de cada faixa entre anéis (para pintar)."""
    hh, n = m["hh"], 24
    rings = [hat_ring(m, line, 0.0, FLAT + 0.008)] + [hat_ring(m, line, s, off) for s, off in steps]
    bm = bmesh.new()
    faces = loft(bm, rings, start=HEAD_CENTRE * hh, end=(CROWN + V((0, -0.02, crown))) * hh, mat=mat, region=HEAD)
    return bm, [faces[i * n:(i + 1) * n] for i in range(len(rings) - 1)]


def hat_cap(m, ctx):
    """Boné: copa, aba na frente e botão no alto."""
    hh = m["hh"]
    bm, _ = hat_shell(m, HAT_LINE, [(0.0, 0.05), (0.3, 0.052), (0.6, 0.055), (0.85, 0.055)], RED, 0.07)
    rows = [[], [], []]
    for d in range(35, 146, 11):
        t = math.radians(d)
        p, out = surface(t, profile(HAT_LINE, t))
        root = (p + out * 0.05) * hh
        reach = 0.34 * math.sin(t) ** 0.8 * hh
        tip = root + V((math.cos(t) * 0.12 * hh, reach, -0.05 * hh))
        rows[0].append(root)
        rows[1].append(root + (tip - root) * 0.55 - V((0, 0, 0.006 * hh)))
        rows[2].append(tip)
    slab(bm, rows, (0, 0, 0.022 * hh), RED, HEAD)
    ball(bm, (CROWN + V((0, -0.02, 0.07))) * hh, 0.035 * hh, WHITE, HEAD, 0)
    return bm


def hat_beanie(m, ctx):
    """Gorro: rente, com a barra dobrada e um pompom."""
    hh = m["hh"]
    bm, _ = hat_shell(m, BEANIE_LINE, [(0.0, 0.072), (0.13, 0.072), (0.15, 0.05), (0.45, 0.052), (0.75, 0.054),
                                      (0.9, 0.052)], YELLOW, 0.06)
    ball(bm, (CROWN + V((0, -0.03, 0.12))) * hh, 0.09 * hh, WHITE, HEAD)
    return bm


def hat_bucket(m, ctx):
    """Chapéu de pescador: copa baixa, fita e aba caída em volta."""
    hh = m["hh"]
    bm, bands = hat_shell(m, HAT_LINE, [(0.0, 0.056), (0.14, 0.062), (0.2, 0.056), (0.55, 0.056), (0.82, 0.05)],
                          CREAM, 0.03)
    for f in bands[1] + bands[2]:
        f.material_index = BROWN
    root = hat_ring(m, HAT_LINE, 0.0, 0.056)
    outer = []
    for k, p in enumerate(root):
        t = math.pi / 2 + 2 * math.pi * k / 24
        _, out = surface(t, profile(HAT_LINE, t))
        outer.append(p + V((out.x, out.y, 0)).normalized() * 0.2 * hh - V((0, 0, 0.09 * hh)))
    drop = V((0, 0, 0.022 * hh))
    tube_loop(bm, [root, outer, [p - drop for p in outer], [p - drop for p in root]], CREAM, HEAD)
    return bm


def hat_crown(m, ctx):
    """Coroa: aro de ouro com pontas e quatro pedras."""
    hh, n = m["hh"], 16
    rings = [[], [], [], []]
    for k in range(n):
        t = math.pi / 2 + 2 * math.pi * k / n
        p, out = surface(t, 0.83)
        rise = V((0, 0, 0.2 if k % 2 == 0 else 0.11)) + out * 0.015
        rings[0].append((p + out * 0.045) * hh)
        rings[1].append((p + out * 0.045 + rise) * hh)
        rings[2].append((p + out * 0.025 + rise) * hh)
        rings[3].append((p + out * 0.025) * hh)
    bm = bmesh.new()
    tube_loop(bm, rings, GOLD, HEAD)
    for d in (90, 0, 180, 270):
        p, out = surface(math.radians(d), 0.87)
        ball(bm, (p + out * 0.06) * hh, 0.028 * hh, RED, HEAD, 1)
    return bm


def hat_santa(m, ctx):
    """Gorro de Papai Noel: a barra branca fofa, o cone vermelho que tomba para o
    lado e o pompom na ponta."""
    hh, n = m["hh"], 24
    rings = [hat_ring(m, BEANIE_LINE, 0.0, FLAT + 0.008)]
    rings += [hat_ring(m, BEANIE_LINE, s, off) for s, off in
              ((0.0, 0.09), (0.06, 0.12), (0.22, 0.12), (0.28, 0.095), (0.29, 0.055), (0.5, 0.058), (0.72, 0.06))]
    # O cone: anéis em volta de uma linha que sobe e cai para o lado direito dele.
    spine = [(V((-0.02, -0.05, 1.07)), 0.265), (V((-0.09, -0.05, 1.18)), 0.205), (V((-0.21, -0.05, 1.25)), 0.155),
             (V((-0.35, -0.04, 1.23)), 0.115), (V((-0.46, -0.03, 1.12)), 0.080), (V((-0.51, -0.02, 0.98)), 0.050)]
    ahead = V((0, 1, 0))
    for i, (c, radius) in enumerate(spine):
        along = (spine[min(i + 1, len(spine) - 1)][0] - spine[max(i - 1, 0)][0]).normalized()
        side = ahead.cross(along).normalized()
        front = along.cross(side)
        ring = []
        for k in range(n):
            t = math.pi / 2 + 2 * math.pi * k / n
            ring.append((c + (side * math.cos(t) + front * math.sin(t)) * radius) * hh)
        rings.append(ring)
    bm = bmesh.new()
    faces = loft(bm, rings, start=HEAD_CENTRE * hh, mat=SANTA, region=HEAD)
    for f in faces[:5 * n]:
        f.material_index = WHITE
    ball(bm, V((-0.525, -0.015, 0.9)) * hh, 0.115 * hh, WHITE, HEAD)
    return bm


# --- óculos -------------------------------------------------------------------

def eye_front(ctx, hh, u, v=EYE_V):
    loc, _, _, _ = ctx["head"].ray_cast(V((u * hh, 1.0, v * hh)), V((0, -1, 0)))
    return loc


def frames(bm, ctx, hh, rx, rz, p, mat, lens=None):
    """Dois aros na frente dos olhos, a ponte e as hastes até as orelhas."""
    depth = 0.006 * hh
    for side in (1, -1):
        c = eye_front(ctx, hh, side * EYE_U) + V((0, 0.05 * hh, 0))

        def ring(scale, dy):
            return [c + V((x * scale * hh, dy, z * scale * hh)) for x, z in section(12, rx, rz, rz, p, 0.0)]

        tube_loop(bm, [ring(1.0, depth), ring(0.8, depth), ring(0.8, -depth), ring(1.0, -depth)], mat, HEAD)
        if lens is not None:
            loft(bm, [ring(0.82, 0.002 * hh), ring(0.82, -0.002 * hh)], None, None, lens, HEAD)
        arm_from = c + V((side * rx * hh, 0, 0.02 * hh))
        arm_to = V((side * 0.36 * hh, -0.06 * hh, 0.47 * hh))
        square = [V((0, 0, 0.012 * hh)), V((0, 0.008 * hh, 0)), V((0, 0, -0.012 * hh)), V((0, -0.008 * hh, 0))]
        loft(bm, [[arm_from + q for q in square], [arm_to + q for q in square]], None, None, mat, HEAD)
    c = eye_front(ctx, hh, 0.0, 0.47) + V((0, 0.05 * hh, 0))
    bridge = [V((0, 0, 0.01 * hh)), V((0, 0.006 * hh, 0)), V((0, 0, -0.01 * hh)), V((0, -0.006 * hh, 0))]
    half = (EYE_U - rx * 0.9) * hh
    loft(bm, [[c + V((-half, 0, 0)) + q for q in bridge], [c + V((half, 0, 0)) + q for q in bridge]], None, None,
         mat, HEAD)


def face_glasses(m, ctx):
    """Óculos de grau: aros redondos."""
    bm = bmesh.new()
    frames(bm, ctx, m["hh"], 0.085, 0.085, 2.0, BLACK)
    return bm


def face_shades(m, ctx):
    """Óculos escuros: aros quadrados e lente escura."""
    bm = bmesh.new()
    frames(bm, ctx, m["hh"], 0.1, 0.07, 3.2, BLACK, LENS)
    return bm


def face_visor(m, ctx):
    """Óculos esportivo: uma lente espelhada que dá a volta no rosto."""
    hh = m["hh"]
    bm = bmesh.new()
    rings = []
    for i in range(9):
        u = -0.3 + 0.6 * i / 8
        loc, nrm, _, _ = ctx["head"].ray_cast(V((u * hh, 1.0, 0.46 * hh)), V((0, -1, 0)))
        c = loc + nrm * 0.05 * hh
        up, down = (0.065 - 0.03 * abs(u) / 0.3) * hh, (0.05 - 0.025 * abs(u) / 0.3) * hh
        t = nrm * 0.006 * hh
        rings.append([c + V((0, 0, up)) + t, c + V((0, 0, up)) - t, c - V((0, 0, down)) - t, c - V((0, 0, down)) + t])
    loft(bm, rings, None, None, MIRROR, HEAD)
    square = [V((0, 0, 0.012 * hh)), V((0, 0.008 * hh, 0)), V((0, 0, -0.012 * hh)), V((0, -0.008 * hh, 0))]
    for side, end in ((-1, rings[0]), (1, rings[-1])):
        start = (end[0] + end[2]) / 2
        target = V((side * 0.36 * hh, -0.06 * hh, 0.47 * hh))
        loft(bm, [[start + q for q in square], [target + q for q in square]], None, None, BLACK, HEAD)
    return bm


# --- partes de cima -------------------------------------------------------------

def tee_rows(m, loose=0.0, hem=0.07):
    nr = neck_ring(m)
    return [
        (m["crotch"] + hem, 0.144 + loose, 0.096 + loose, 0.106 + loose),
        (m["waist"], 0.132 + loose, 0.092 + loose, 0.092 + loose),
        (m["chest"], 0.150 + loose, 0.110 + loose, 0.097 + loose),
        (m["armpit"], 0.152 + loose, 0.102 + loose, 0.094 + loose),
        (m["shoulder_top"] - 0.008, 0.150 + loose, 0.075 + loose, 0.075 + loose),
        (m["shoulder_top"] + 0.01, 0.115 + loose, 0.068 + loose, 0.066 + loose),
        (m["collar"] + 0.004, nr + 0.02, nr + 0.016, nr + 0.016),
        (m["collar"] - 0.008, nr + 0.008, nr + 0.008, nr + 0.008),
    ]


SHORT_SLEEVE = [(-0.035, 0.026), (-0.02, 0.042), (0.0, 0.05), (0.04, 0.052), (0.10, 0.051), (0.135, 0.052),
                (0.128, 0.042)]
LONG_SLEEVE = [(-0.035, 0.028), (-0.02, 0.046), (0.0, 0.055), (0.05, 0.056), (0.20, 0.054), (0.30, 0.051),
               (0.39, 0.046), (0.40, 0.042), (0.43, 0.040), (0.425, 0.032)]


def top_tee(m, ctx):
    """Camiseta: o tronco e as mangas curtas."""
    bm = bmesh.new()
    trunk(bm, m, tee_rows(m), TOP)
    sleeve(bm, m, SHORT_SLEEVE, TOP)
    return bm


def top_tank(m, ctx):
    """Regata: o tronco até o peito e as alças por cima dos ombros."""
    bm = bmesh.new()
    rows = tee_rows(m, -0.006)[:3] + [(m["armpit"] + 0.012, 0.148, 0.098, 0.09)]
    trunk(bm, m, rows, TOP)
    st, ap = m["shoulder_top"], m["armpit"]
    for s in (1, -1):
        path = [V((s * 0.088, 0.11, ap - 0.005)), V((s * 0.094, 0.07, st - 0.005)), V((s * 0.098, 0.0, st + 0.012)),
                V((s * 0.094, -0.06, st - 0.005)), V((s * 0.088, -0.095, ap - 0.005))]
        rings = []
        for i, p in enumerate(path):
            loc, nrm, _, _ = ctx["torso"].find_nearest(p)
            ahead = path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]
            lat = ahead.cross(nrm).normalized() * 0.019
            out = nrm * 0.005
            rings.append([loc + lat + out, loc + lat + out * 2.4, loc - lat + out * 2.4, loc - lat + out])
        loft(bm, rings, None, None, TOP, TORSO)
    return bm


def top_hoodie(m, ctx):
    """Moletom: folgado, com capuz caído, bolso canguru, cordões e mangas compridas."""
    bm = bmesh.new()
    rows = tee_rows(m, 0.008, 0.035)
    rows.insert(1, (m["crotch"] + 0.06, 0.158, 0.11, 0.12))  # o barrado
    trunk(bm, m, rows, TOP)
    shell = BVHTree.FromBMesh(bm)
    sleeve(bm, m, LONG_SLEEVE, TOP)
    nr, z = neck_ring(m), m["collar"] + 0.012
    rings = []
    steps = 11
    for i in range(steps):
        a = math.radians(10 - 200 * i / (steps - 1))
        r = 0.022 + 0.03 * max(0.0, -math.sin(a))
        centre = V((math.cos(a) * (nr + 0.035), math.sin(a) * (nr + 0.035) - 0.005, z + r * 0.6))
        tangent = V((-math.sin(a), math.cos(a), 0))
        lat, fwd = frame(tangent, V((0, 0, 1)))
        rings.append(ring_on(centre, lat, fwd, section(6, r, r * 0.8, r * 0.8)))
    loft(bm, rings, None, None, TOP, TORSO)
    w = m["waist"]
    front_stamp(bm, shell, [(-0.085, w - 0.07), (0.085, w - 0.07), (0.07, w + 0.03), (-0.07, w + 0.03)], TOP, 0.006)
    for s in (1, -1):
        front_stamp(bm, shell, strip([(s * 0.026, m["collar"] - 0.012), (s * 0.03, m["collar"] - 0.09)], 0.009),
                    WHITE, 0.009, 0.01)
    return bm


def top_bowling(m, ctx):
    """Camisa de boliche: duas faixas de cor no peito, pala clara e botões."""
    bm = bmesh.new()
    faces = trunk(bm, m, tee_rows(m, 0.004), TOP)
    for f in faces:
        c = f.calc_center_median()
        angle = math.degrees(math.atan2(c.y, c.x))
        if 45 < angle < 75 or 105 < angle < 135:
            f.material_index = CREAM
    shell = BVHTree.FromBMesh(bm)
    sleeve(bm, m, SHORT_SLEEVE, TOP)
    for f in faces:
        if f.calc_center_median().z > m["shoulder_top"] + 0.012:
            f.material_index = CREAM  # a pala, em volta da gola
    for i in range(4):
        z = m["collar"] - 0.075 - i * 0.07
        front_stamp(bm, shell, [(-0.008, z - 0.008), (0.008, z - 0.008), (0.008, z + 0.008), (-0.008, z + 0.008)],
                    WHITE, 0.006)
    return bm


def top_pioneer(m, ctx):
    """Jaqueta Pioneira (dos testadores): azul da noite, mangas violeta, punhos e
    barra menta, estrela de ouro no peito."""
    bm = bmesh.new()
    rows = tee_rows(m, 0.01, 0.035)
    rows.insert(1, (m["crotch"] + 0.06, 0.16, 0.112, 0.122))
    faces = trunk(bm, m, rows, NIGHT)
    for f in faces:
        c = f.calc_center_median()
        if c.z < m["crotch"] + 0.065 or c.z > m["collar"] - 0.004:
            f.material_index = MINT
    shell = BVHTree.FromBMesh(bm)
    for f in sleeve(bm, m, LONG_SLEEVE, VIOLET):
        c = f.calc_center_median()
        if arm_distance(m, 1 if c.x >= 0 else -1, c) > 0.395:
            f.material_index = MINT
    front_stamp(bm, shell, star(-0.075, m["chest"] + 0.03, 0.034, 0.015), GOLD, 0.005, 0.008)
    for i in range(4):
        z = m["collar"] - 0.06 - i * 0.075
        front_stamp(bm, shell, oval(0.0, z, 0.009, 0.009, 6), GOLD, 0.006)
    return bm


# --- partes de baixo ------------------------------------------------------------

HIPS_ROWS = lambda m: [(m["waist"] - 0.012, 0.124, 0.086, 0.086), (m["hip"], 0.132, 0.086, 0.096),  # noqa: E731
                       (m["crotch"] + 0.02, 0.120, 0.080, 0.088), (m["crotch"] - 0.012, 0.07, 0.05, 0.06)]


def bottom_jeans(m, ctx):
    """Calça: o quadril e as pernas, um pouco abertas."""
    bm = bmesh.new()
    c, ankle = m["crotch"], m["ankle"]
    trunk(bm, m, HIPS_ROWS(m), BOTTOM, HIPS)
    legs(bm, m, [(c + 0.05, 0.054), (c - 0.02, 0.072), (c - 0.15, 0.070), (m["knee"], 0.061),
                 (m["knee"] - 0.09, 0.063), (ankle + 0.045, 0.061), (ankle + 0.06, 0.042)], BOTTOM)
    return bm


def bottom_shorts(m, ctx):
    """Bermuda: até acima do joelho."""
    bm = bmesh.new()
    c = m["crotch"]
    trunk(bm, m, HIPS_ROWS(m), BOTTOM, HIPS)
    legs(bm, m, [(c + 0.05, 0.056), (c - 0.02, 0.076), (c - 0.15, 0.074), (m["knee"] + 0.07, 0.071),
                 (m["knee"] + 0.08, 0.052)], BOTTOM)
    return bm


def bottom_joggers(m, ctx):
    """Calça de moletom: afina até o punho no tornozelo, com uma faixa branca do lado."""
    bm = bmesh.new()
    c, ankle = m["crotch"], m["ankle"]
    trunk(bm, m, HIPS_ROWS(m), BOTTOM, HIPS)
    faces = legs(bm, m, [(c + 0.05, 0.054), (c - 0.02, 0.074), (c - 0.15, 0.071), (m["knee"], 0.063),
                         (m["knee"] - 0.09, 0.062), (ankle + 0.09, 0.054), (ankle + 0.075, 0.05),
                         (ankle + 0.045, 0.05), (ankle + 0.06, 0.04)], BOTTOM)
    for f in faces:
        cen = f.calc_center_median()
        side = 1 if cen.x >= 0 else -1
        angle = math.degrees(math.atan2(cen.y, (cen.x - leg_x(m, side, cen.z)) * side))
        if abs(angle) < 12 and ankle + 0.07 < cen.z < c - 0.01:
            f.material_index = WHITE
    return bm


# --- calçados -----------------------------------------------------------------

# De cima, em metros: o contorno da sola, do calcanhar à ponta, lado de fora em +x.
SOLE_OUTLINE = [(0.0, -0.078), (0.032, -0.07), (0.044, -0.04), (0.045, 0.02), (0.05, 0.075), (0.046, 0.12),
                (0.03, 0.15), (0.0, 0.16), (-0.03, 0.15), (-0.042, 0.12), (-0.042, 0.075), (-0.04, 0.02),
                (-0.04, -0.04), (-0.03, -0.07)]


def shoe(m, sole_h, sole_mat, upper, tip, paint):
    """Um par: a sola (`SOLE_OUTLINE` com altura `sole_h`) e o cabedal (`upper`:
    (y, meia-largura, altura do alto), do calcanhar ao bico, fechado em `tip`).
    `paint(y local)` dá o material de cada face do cabedal."""
    size = 1.05 + (m["bulk"] - 1)
    bm = bmesh.new()
    for side in (1, -1):
        at = V((side * (m["leg_x"] + 0.014), 0.012, 0.0))
        turn = mathutils.Matrix.Rotation(math.radians(-side * 8), 3, "Z")

        def place(x, y, z):
            return at + turn @ (V((side * x, y, z)) * size)

        loft(bm, [[place(x, y, z) for x, y in SOLE_OUTLINE] for z in (0.0, sole_h)], None, None, sole_mat, FOOT)
        rings = []
        for y, w, top in upper:
            shape = [(-w, sole_h - 0.004), (-w, top * 0.55), (-w * 0.7, top), (0.0, top + 0.006), (w * 0.7, top),
                     (w, top * 0.55), (w, sole_h - 0.004)]
            rings.append([(x, y, z) for x, z in shape])
        faces = loft(bm, [[place(*p) for p in ring] for ring in rings], start=None, end=place(*tip), mat=0,
                     region=FOOT)
        n = len(rings[0])
        for i, f in enumerate(faces):
            band = min(i // n, len(upper) - 2)
            f.material_index = paint((upper[band][0] + upper[band + 1][0]) / 2 if i < (len(upper) - 1) * n
                                     else (upper[0][0] if i < (len(upper) - 1) * n + 1 else tip[1]))
    return bm


SNEAKER = [(-0.072, 0.034, 0.075), (-0.05, 0.039, 0.1), (0.0, 0.041, 0.098), (0.045, 0.043, 0.075),
           (0.095, 0.045, 0.055), (0.135, 0.036, 0.045)]


def shoes_sneakers(m, ctx):
    """Tênis: cabedal vermelho, sola branca."""
    return shoe(m, 0.028, WHITE, SNEAKER, (0, 0.155, 0.035), lambda y: RED)


def shoes_boots(m, ctx):
    """Bota: cano alto de couro e sola grossa."""
    upper = [(-0.072, 0.036, 0.11), (-0.05, 0.041, 0.165), (0.0, 0.043, 0.165), (0.045, 0.045, 0.085),
             (0.095, 0.047, 0.062), (0.135, 0.04, 0.05)]
    return shoe(m, 0.036, BLACK, upper, (0, 0.157, 0.042), lambda y: BROWN)


def shoes_bowling(m, ctx):
    """Sapato de boliche: baixo, bico e calcanhar vermelhos, meio creme."""
    upper = [(-0.072, 0.034, 0.068), (-0.05, 0.039, 0.088), (0.0, 0.041, 0.085), (0.045, 0.043, 0.068),
             (0.095, 0.045, 0.05), (0.135, 0.036, 0.04)]
    return shoe(m, 0.02, BLACK, upper, (0, 0.155, 0.032), lambda y: RED if y > 0.07 or y < -0.035 else CREAM)


# --- catálogo -----------------------------------------------------------------

# id -> (encaixe, nome na loja, função, opções). Opções: `head` (montado na cabeça),
# `hides` (peças do corpo que somem por baixo), `exposes` (peças do corpo que podem
# sair dele numa pose, como o ombro pela cava da regata), `testers` (só dos testadores).
ITEMS = {
    "hair_short": ("hair", "Curto", hair_short, {"head": True}),
    "hair_buzz": ("hair", "Raspado", hair_buzz, {"head": True}),
    "hair_long": ("hair", "Comprido", hair_long, {"head": True}),
    "hair_bun": ("hair", "Coque", hair_bun, {"head": True}),
    "hair_curly": ("hair", "Cacheado", hair_curly, {"head": True}),
    "hair_spiky": ("hair", "Espetado", hair_spiky, {"head": True}),
    "hat_cap": ("hat", "Boné", hat_cap, {"head": True}),
    "hat_beanie": ("hat", "Gorro", hat_beanie, {"head": True}),
    "hat_bucket": ("hat", "Chapéu de pescador", hat_bucket, {"head": True}),
    "hat_crown": ("hat", "Coroa", hat_crown, {"head": True}),
    "hat_santa": ("hat", "Gorro de Papai Noel", hat_santa, {"head": True}),
    "face_glasses": ("face", "Óculos de grau", face_glasses, {"head": True}),
    "face_shades": ("face", "Óculos escuros", face_shades, {"head": True}),
    "face_visor": ("face", "Óculos esportivo", face_visor, {"head": True}),
    "top_tee": ("top", "Camiseta", top_tee, {"hides": ["body_torso"]}),
    "top_tank": ("top", "Regata", top_tank, {"exposes": ["body_skin"]}),
    "top_hoodie": ("top", "Moletom", top_hoodie, {"hides": ["body_torso"]}),
    "top_bowling": ("top", "Camisa de boliche", top_bowling, {"hides": ["body_torso"]}),
    "top_pioneer": ("top", "Jaqueta Pioneira", top_pioneer, {"hides": ["body_torso"], "testers": True}),
    "bottom_jeans": ("bottom", "Calça", bottom_jeans, {"hides": ["body_legs"]}),
    "bottom_shorts": ("bottom", "Bermuda", bottom_shorts, {}),
    "bottom_joggers": ("bottom", "Calça de moletom", bottom_joggers, {"hides": ["body_legs"]}),
    "shoes_sneakers": ("shoes", "Tênis", shoes_sneakers, {}),
    "shoes_boots": ("shoes", "Bota", shoes_boots, {}),
    "shoes_bowling": ("shoes", "Sapato de boliche", shoes_bowling, {}),
}
DEFAULT_LOOK = {"hair": "hair_short", "top": "top_tee", "bottom": "bottom_jeans", "shoes": "shoes_sneakers"}


def build(name, look, mats, m=M):
    """Um avatar vestindo `look` ({encaixe: id}): o esqueleto e as peças com
    pele, filhas dele. Com chapéu, o cabelo sai achatado."""
    arm = armature(name, m)
    parts, ctx = body(m)
    hidden = set()
    for slot, item in look.items():
        if not item:
            continue
        _, _, builder, opts = ITEMS[item]
        hidden |= set(opts.get("hides", []))
        if slot == "hair":
            bm = builder(m, ctx, bool(look.get("hat")))
        else:
            bm = builder(m, ctx)
        part("%s_%s" % (name, item), bm, mats, arm, HEAD if opts.get("head") else TORSO, m,
             HEAD_AT if opts.get("head") else V())
    for key, (bm, offset, region) in parts.items():
        obj = part("%s_%s" % (name, key), bm, mats, arm, region, m, offset)
        obj.hide_render = key in hidden
    return arm


def tint(arm, colours):
    """Cores livres de um avatar (`skin`, `hair`, `top`, `bottom`): uma cópia do
    material só para ele."""
    for key, hex_colour in colours.items():
        rough = PALETTE[key][1]
        copy = kit.material("%s_%s" % (key, arm.name), kit.hex_rgb(hex_colour), roughness=rough)
        for obj in arm.children:
            for slot in obj.material_slots:
                if slot.material and slot.material.name == key:
                    slot.link = "OBJECT"
                    slot.material = copy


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
        if obj.type != "MESH" or obj.hide_render:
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
    rest = wrist + fore * GRIP * m["bulk"] - lat * (BALL_R + 0.012)
    pb = arm.pose.bones["hand_r"]
    return arm.matrix_world @ (pb.matrix @ pb.bone.matrix_local.inverted() @ rest)


# --- renders ------------------------------------------------------------------

def materials():
    return [kit.material(name, kit.hex_rgb(c), roughness=r, metallic=mt) for name, (c, r, mt) in PALETTE.items()]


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
    floor.from_pydata([(-14, -9, 0), (14, -9, 0), (14, 9, 0), (-14, 9, 0)], [], [(0, 1, 2, 3)])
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


def hide(arm):
    for obj in [arm] + list(arm.children):
        obj.hide_render = True


def place(arm, x, turn):
    arm.location = (x, 0, 0)
    arm.rotation_euler = (0, 0, math.radians(turn))
    arm.location.z -= lowest(arm)


class Sheet:
    """Uma folha de renders: a tinta e a fonte das legendas e a câmera."""

    def __init__(self, scene):
        self.scene = scene
        self.ink = kit.material("ink", kit.hex_rgb("3a3550"), roughness=0.9)
        self.font = bpy.data.fonts.load(os.path.join(ROOT, "assets", "fonts", "Nunito-Variable.ttf"))

    def label(self, text, location, size):
        return label(self.scene, text, location, size, self.ink, self.font)


def pose_sheet(sheet, mats):
    """O avatar padrão nas poses, lado a lado: uma fileira vista pela direita (o
    braço da bola) e outra pela esquerda."""
    scene = sheet.scene
    ball_mat = kit.material("ball", kit.hex_rgb("5b3fd6"), roughness=0.25, coat=0.6)
    spacing = 1.15
    figures, labels = [], []
    for i, (title, fn) in enumerate(POSES):
        x = (len(POSES) - 1) / 2 * spacing - i * spacing
        arm = build("pose_%d" % i, DEFAULT_LOOK, mats)
        turns, shift, ball_at = fn(arm, M)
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
        ball_obj.hide_render = ball_at is None
        labels.append(sheet.label(title, (x, 1.0, 0.03), 0.06))
        figures.append((arm, x, ball_at, ball_obj))
    cam = kit.camera(scene, "poses", (0.0, 10.0, 2.6), (0.0, 0.0, 0.7), 50, ortho=5.8)
    rows = []
    for row, turn in enumerate((55, -30)):
        for arm, x, ball_at, ball_obj in figures:
            place(arm, x, turn)
            bpy.context.view_layer.update()
            if ball_at == "hand":
                ball_obj.location = ball_in_hand(arm, M)
            elif ball_at == "floor":
                ball_obj.location = arm.matrix_world @ V((0.15, 0.85, 0))
                ball_obj.location.z = BALL_R
        for lab in labels:
            lab.hide_render = row > 0
        rows.append(shot(scene, cam, "poses_%d" % row, 1800, 900))
    save(np.concatenate(rows[::-1], axis=0), os.path.join(RENDERS, "poses.png"))
    for arm, _, _, ball_obj in figures:
        hide(arm)
        ball_obj.hide_render = True
    for lab in labels:
        lab.hide_render = True


# Os avatares da folha da coleção: cada item aparece pelo menos uma vez.
LOOKS = [
    ({}, {}),
    ({"hair": "hair_long", "top": "top_tank", "bottom": "bottom_shorts"},
     {"skin": "f6d5bd", "hair": "c88a3c", "top": "f2b230", "bottom": "3b4a6b"}),
    ({"hair": "hair_curly", "face": "face_glasses", "top": "top_hoodie", "bottom": "bottom_joggers"},
     {"skin": "8d5a3b", "hair": "1a1a1a", "top": "2fb67a", "bottom": "6b6f78"}),
    ({"hair": "hair_bun", "top": "top_bowling", "shoes": "shoes_bowling"},
     {"skin": "d9a07a", "hair": "b23a2a", "top": "2aa79b"}),
    ({"hair": "hair_spiky", "face": "face_shades", "bottom": "bottom_shorts", "shoes": "shoes_boots"},
     {"skin": "b67852", "hair": "1a1a1a", "top": "e8443a", "bottom": "5a4632"}),
    ({"hair": "hair_buzz", "hat": "hat_cap", "top": "top_hoodie", "bottom": "bottom_joggers"},
     {"skin": "5e3a24", "top": "2b2d42", "bottom": "2b2d42"}),
    ({"hair": "hair_long", "hat": "hat_beanie", "face": "face_visor", "shoes": "shoes_boots"},
     {"hair": "4a2c1a", "top": "9b59d0"}),
    ({"hair": "hair_curly", "hat": "hat_bucket", "top": "top_bowling", "bottom": "bottom_shorts",
      "shoes": "shoes_bowling"}, {"skin": "f1c09a", "hair": "e8c66a", "top": "f07ab0", "bottom": "f1ece2"}),
    ({"hat": "hat_crown", "top": "top_pioneer", "bottom": "bottom_joggers"}, {"bottom": "070a1f"}),
]


def caption(look):
    """Os itens que não são o padrão, para a legenda."""
    names = [ITEMS[item][1] for slot, item in look.items() if item and DEFAULT_LOOK.get(slot) != item]
    return "\n".join([", ".join(names[:2]), ", ".join(names[2:])]) if names else "Padrão"


def looks_sheet(sheet, mats):
    """Avatares vestindo a coleção, em duas fileiras."""
    scene = sheet.scene
    spacing = 0.95
    cam = kit.camera(scene, "looks", (0.0, 10.0, 2.4), (0.0, 0.0, 0.62), 50, ortho=4.9)
    rows = []
    for row, chunk in enumerate((LOOKS[:5], LOOKS[5:])):
        made = []
        for i, (changes, colours) in enumerate(chunk):
            x = 2 * spacing - i * spacing
            look = dict(DEFAULT_LOOK, **changes)
            arm = build("look_%d_%d" % (row, i), look, mats)
            tint(arm, colours)
            place(arm, x, 20)
            made.append(arm)
            made.append(sheet.label(caption(look), (x, 0.95, 0.03), 0.05))
        rows.append(shot(scene, cam, "looks_%d" % row, 1800, 1000))
        for obj in made:
            if obj.type == "ARMATURE":
                hide(obj)
            else:
                obj.hide_render = True
    save(np.concatenate(rows[::-1], axis=0), os.path.join(RENDERS, "itens_looks.png"))


# Os bustos da folha de cabeça: (título, visual).
BUSTS = [("Curto", {}), ("Raspado", {"hair": "hair_buzz"}), ("Comprido", {"hair": "hair_long"}),
         ("Coque", {"hair": "hair_bun"}), ("Cacheado", {"hair": "hair_curly"}), ("Espetado", {"hair": "hair_spiky"}),
         ("Boné", {"hat": "hat_cap"}), ("Gorro", {"hair": "hair_curly", "hat": "hat_beanie"}),
         ("Chapéu de pescador", {"hair": "hair_long", "hat": "hat_bucket"}),
         ("Coroa", {"hair": "hair_spiky", "hat": "hat_crown"}),
         ("Gorro de Papai Noel", {"hair": "hair_long", "hat": "hat_santa"}), ("Óculos de grau", {"face": "face_glasses"}),
         ("Óculos escuros", {"hair": "hair_buzz", "face": "face_shades"}),
         ("Óculos esportivo", {"hair": "hair_bun", "face": "face_visor"})]


def heads_sheet(sheet, mats):
    """Cabelos, chapéus e óculos de perto, num 3/4 pela direita, sete por fileira."""
    scene = sheet.scene
    size, per_row = 380, 7
    tiles = []
    for i, (title, changes) in enumerate(BUSTS):
        arm = build("bust_%d" % i, dict(DEFAULT_LOOK, **changes), mats)
        z = M["chin"] + 0.35 * M["hh"]
        cam = kit.camera(scene, "bust_cam_%d" % i, (0.62, 1.45, z + 0.12), (0.0, 0.0, z), 85)
        lab = sheet.label(title, (-0.05, 0.16, z - 0.25), 0.035)
        tiles.append(shot(scene, cam, "bust_%d" % i, size, size))
        lab.hide_render = True
        hide(arm)
    rows = (len(tiles) + per_row - 1) // per_row
    canvas = np.ones((rows * size, per_row * size, 4), dtype=np.float32)
    canvas[..., :3] = np.array(kit.hex_rgb("eeeaf3"))
    for i, tile in enumerate(tiles):
        r, c = divmod(i, per_row)
        y0 = (rows - 1 - r) * size
        canvas[y0:y0 + size, c * size:(c + 1) * size] = tile
    save(canvas, os.path.join(RENDERS, "itens_cabeca.png"))


ASSETS = os.path.join(ROOT, "assets", "avatar")


def export_glb(mats):
    """O avatar com o corpo e todos os itens (cada cabelo também achatado, com o
    sufixo `__hat`), em repouso, para a Godot. Os nós têm o id do item."""
    arm = armature("avatar", M)
    parts, ctx = body(M)
    objs = [arm]
    for key, (bm, offset, region) in parts.items():
        objs.append(part(key, bm, mats, arm, region, M, offset))
    for item, (slot, _, builder, opts) in ITEMS.items():
        head = opts.get("head")
        variants = [(item, False), (item + "__hat", True)] if slot == "hair" else [(item, None)]
        for name, flat_hair in variants:
            bm = builder(M, ctx, flat_hair) if slot == "hair" else builder(M, ctx)
            obj = part(name, bm, mats, arm, HEAD if head else TORSO, M, HEAD_AT if head else V())
            if opts.get("hides"):
                obj["hides"] = ",".join(opts["hides"])  # vai para a Godot como metadado (extras)
            objs.append(obj)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objs:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = arm
    os.makedirs(ASSETS, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(ASSETS, "avatar.glb"), export_format="GLB", use_selection=True,
                              export_yup=True, export_apply=False, export_animations=False, export_extras=True)
    return arm


def icons(scene, arm):
    """Um ícone de 256 px por item, com fundo transparente: o item sozinho, de
    3/4; o cabelo vai numa cabeça."""
    out = os.path.join(ASSETS, "icons")
    os.makedirs(out, exist_ok=True)
    scene.render.film_transparent = True
    floor = scene.objects["floor"]
    floor.hide_render = True
    meshes = {obj.name: obj for obj in arm.children}
    for item, (slot, _, _, _) in ITEMS.items():
        show = {item, "body_head"} if slot == "hair" else {item}
        for name, obj in meshes.items():
            obj.hide_render = name not in show
        pts = [obj.matrix_world @ v.co for name in show for v in meshes[name].data.vertices]
        lo = V((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        hi = V((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        centre, radius = (lo + hi) / 2, (hi - lo).length / 2
        aim_from = V((0.55, 1.0, 0.35)).normalized()
        cam = kit.camera(scene, "icon_" + item, centre + aim_from * radius / math.sin(math.radians(18)), centre, 55)
        kit.render(scene, cam, os.path.join(out, item + ".png"), 256, 256)
    scene.render.film_transparent = False
    floor.hide_render = False


def evaluated(obj, graph):
    """Os vértices (no mundo) e as faces da malha deformada."""
    ev = obj.evaluated_get(graph)
    me = ev.to_mesh()
    out = [ev.matrix_world @ v.co for v in me.vertices], [tuple(p.vertices) for p in me.polygons]
    ev.to_mesh_clear()
    return out


RAY = V((0.0123, 0.0217, 1.0)).normalized()  # torto, para não passar raspando numa aresta


def islands(verts, polys):
    """Um bvh por pedaço fechado da malha (tronco, manga, bolso...): a conta de
    cruzamentos erra onde dois pedaços se sobrepõem, então cada um é testado sozinho."""
    root = list(range(len(verts)))

    def find(i):
        while root[i] != i:
            root[i] = root[root[i]]
            i = root[i]
        return i

    for poly in polys:
        for v in poly[1:]:
            root[find(v)] = find(poly[0])
    groups = {}
    for poly in polys:
        groups.setdefault(find(poly[0]), []).append(poly)
    return [BVHTree.FromPolygons(verts, group) for group in groups.values()]


def inside(trees, p):
    """Se `p` está dentro de algum pedaço fechado: cruzamentos ímpares num raio."""
    for bvh in trees:
        count, origin = 0, V(p)
        while True:
            loc, _, _, _ = bvh.ray_cast(origin, RAY)
            if loc is None:
                break
            count += 1
            origin = loc + RAY * 1e-5
        if count % 2 == 1:
            return True
    return False


def pokes(arm, poses):
    """Pele que fura a roupa: vértice do corpo que está dentro de um item em
    repouso e sai dele numa pose. Devolve {(item, pose): quantos}. Não contam:
    vértice a menos de 2 mm do item em repouso (na borda, o raio fica ambíguo),
    peça que o item expõe (`exposes`) e o quadril de pele, que está sempre
    dentro da parte de baixo."""
    meshes = {obj.name: obj for obj in arm.children}
    items = [name for name in meshes if not name.startswith("body_")]

    def snapshot():
        bpy.context.view_layer.update()
        graph = bpy.context.evaluated_depsgraph_get()
        return {name: evaluated(obj, graph) for name, obj in meshes.items()}

    apply_pose(arm, {})
    rest = snapshot()
    candidates = {}
    for item in items:
        slot, _, _, opts = ITEMS[item.split("__")[0]]
        skip = set(opts.get("hides", [])) | set(opts.get("exposes", []))
        bvh = islands(*rest[item])
        whole = BVHTree.FromPolygons(*rest[item])
        candidates[item] = [(body, i) for body in meshes if body.startswith("body_") and body not in skip
                            for i, p in enumerate(rest[body][0])
                            if not (body == "body_legs" and slot != "bottom" and p.z > M["crotch"] - 0.02)
                            and inside(bvh, p) and whole.find_nearest(p)[3] > 0.002]
    report = {}
    for title, fn in poses:
        turns, shift, _ = fn(arm, M)
        apply_pose(arm, turns, shift)
        posed = snapshot()
        for item in items:
            bvh = islands(*posed[item])
            out = [(body, i) for body, i in candidates[item] if not inside(bvh, posed[body][0][i])]
            report[(item, title)] = len(out)
            for body, i in out[:3]:
                p = rest[body][0][i]
                print("  furo %s / %s: %s em (%.3f, %.3f, %.3f)" % (item, title, body, p.x, p.y, p.z))
    apply_pose(arm, {})
    return report


def reach(m):
    """Do ombro ao centro da bola na mão, com o braço esticado: o braço do pêndulo
    do boliche (`Bowler.REACH` na Godot)."""
    shoulder, elbow, wrist, down, fore = arm_joints(m, 1)
    lat, _ = frame(fore, V((1, 0, 0)))
    ball_at = wrist + fore * GRIP * m["bulk"] - lat * (BALL_R + 0.012)
    straight = elbow + fore.rotation_difference(down) @ (ball_at - elbow)
    return (straight - shoulder).length


def main():
    scene = kit.reset()
    os.makedirs(RENDERS, exist_ok=True)
    studio(scene)
    mats = materials()

    print("alcance do ombro à bola (Bowler.REACH): %.4f m" % reach(M))
    arm = build("check", DEFAULT_LOOK, mats)
    for obj in arm.children:
        worst, most = check_skin(obj)
        tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
        print("%-26s %4d triângulos  soma dos pesos fora de 1: %.6f  ossos por vértice: %d"
              % (obj.name, tris, worst, most))
    hide(arm)
    sheet = Sheet(scene)
    pose_sheet(sheet, mats)
    looks_sheet(sheet, mats)
    heads_sheet(sheet, mats)
    exported = export_glb(mats)
    icons(scene, exported)
    # Braços cruzados fica de fora: com manga comprida, seis vértices da dobra de
    # dentro do cotovelo saem da manga, e a própria dobra os esconde (conferido
    # de perto em 2026-11-30).
    checked = [pose for pose in POSES[1:] if pose[0] != "Braços cruzados"]
    report = pokes(exported, checked)
    holes = {k: v for k, v in report.items() if v}
    print("pele furando a roupa, em %d itens x %d poses: %s" % (len({k[0] for k in report}), len(checked),
                                                                 holes or "nenhuma"))
    bad = {k: v for k, v in OPEN_EDGES.items() if v}
    print("arestas abertas: %s" % (bad or "nenhuma"))

    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "avatar.blend"))


if __name__ == "__main__":
    main()
