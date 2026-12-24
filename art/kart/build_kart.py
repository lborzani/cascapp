"""Gera o kart do Cascapp com o avatar sentado.

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python art/kart/build_kart.py

Plano "2026-12-06 - Cascapp kart com os avatares" no vault, Fase 1 (conceito).
Saídas:
- art/kart/renders/conceito_kart.png    as três variantes (A, B, C, uma por
  linha) com o piloto, de frente, de 3/4, de lado e de cima;
- art/kart/renders/conceito_piloto.png  o piloto em cada variante, de 3/4 e na
  câmera do jogo (por trás) virando para a esquerda, reto e para a direita;
- art/kart/kart.blend                   a cena.

Variantes: A, compacto de rodas grandes; B, baixo e comprido, com aerofólio;
C, carrinho de rolimã com santantônio. Low-poly facetado como o avatar, de
desenho próprio. Medidas em metros, chão em z 0, frente para +y, o lado direito
do piloto é +x (a mesma convenção de `art/avatar/build_avatar.py`).

A pose sentada usa o esqueleto do avatar: as pernas vão aos pedais por dois
ossos (`two_bone`), os braços ao volante pelo mesmo cálculo e o quadril é
ajustado até o avatar encostar no banco e no encosto sem afundar.
"""

import math
import os
import sys

import bmesh
import bpy
import mathutils
import numpy as np
from mathutils import Quaternion

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(ROOT, "art", "pool"))
sys.path.insert(0, os.path.join(ROOT, "art", "avatar"))
import build_pool as kit  # noqa: E402  só as funções
import build_avatar as av  # noqa: E402  só as funções

RENDERS = os.path.join(HERE, "renders")
V = mathutils.Vector
q_axis = av.q_axis

# Os materiais do kart: nome -> (cor, aspereza, metal). `kart_paint` é a pintura
# que a Godot troca pela cor do assento (como `top` no avatar).
PALETTE = {
    "kart_paint": ("e8443a", 0.45, 0.0), "tire": ("26242b", 0.85, 0.0), "metal": ("9aa0aa", 0.35, 0.7),
    "dark": ("3a3f4b", 0.6, 0.2), "seat": ("2d2a33", 0.7, 0.0), "wood": ("b9844f", 0.8, 0.0),
    "accent": ("f4f1ea", 0.6, 0.0), "light": ("ffd25a", 0.4, 0.0),
}
PAINT, TIRE, METAL, DARK, SEAT, WOOD, ACCENT, LIGHT = range(len(PALETTE))


# --- formas -------------------------------------------------------------------

def hull(bm, rows, mat, n=8, p=2.6):
    """Casca fechada ao longo de y: cada linha é (y, z do centro, meia-largura,
    altura acima do centro, altura abaixo, x do centro)."""
    rings = []
    for y, zc, w, top, bot, *rest in rows:
        xc = rest[0] if rest else 0.0
        rings.append([(xc + x, y, zc + s) for x, s in av.section(n, w, top, bot, p, av.flat(n))])
    av.loft(bm, rings, mat=mat)


def block(bm, lo, hi, mat):
    """Caixa de `lo` a `hi`."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    ring = lambda y: [(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)]  # noqa: E731
    av.loft(bm, [ring(y0), ring(y1)], mat=mat)


def tube(bm, points, radius, mat, n=6):
    """Tubo fechado ao longo de uma linha; nas quinas o anel fica na bissetriz."""
    points = [V(p) for p in points]
    rings = []
    for i, p in enumerate(points):
        a = points[max(i - 1, 0)]
        b = points[min(i + 1, len(points) - 1)]
        tangent = (b - a).normalized()
        hint = V((0, 0, 1)) if abs(tangent.z) < 0.9 else V((1, 0, 0))
        lat = (hint - tangent * hint.dot(tangent)).normalized()
        fwd = tangent.cross(lat)
        rings.append(av.ring_on(p, lat, fwd, [(radius * math.cos(2 * math.pi * k / n),
                                               radius * math.sin(2 * math.pi * k / n)) for k in range(n)]))
    av.loft(bm, rings, mat=mat)


def wheel_bm(r, width, n=10):
    """Roda com o eixo em x e o cubo virado para +x: pneu facetado e calota."""
    bm = bmesh.new()
    h = width / 2
    ring = lambda x, rad: [(x, rad * math.cos(2 * math.pi * k / n), rad * math.sin(2 * math.pi * k / n))  # noqa: E731
                           for k in range(n)]
    av.loft(bm, [ring(-h, 0.74 * r), ring(-0.8 * h, r), ring(0.8 * h, r), ring(h, 0.74 * r)],
            start=(-h + 0.012, 0, 0), end=(h - 0.012, 0, 0), mat=TIRE)
    hub = lambda x, rad: [(x, rad * math.cos(2 * math.pi * (k + 0.5) / 6),  # noqa: E731
                           rad * math.sin(2 * math.pi * (k + 0.5) / 6)) for k in range(6)]
    av.loft(bm, [hub(h - 0.03, 0.46 * r), hub(h + 0.006, 0.42 * r), hub(h + 0.012, 0.2 * r)], mat=METAL)
    return bm


def tire_bm(kind, n=16):
    """O pneu de uma peça, em medida de roda unitária: raio 1 e o eixo em x de -1 a 1,
    com o cubo virado para +x. A Godot (e a folha) o estica até a roda de cada kart. O
    Aderente (`grip`) tem cravos desencontrados; o Liso (`slick`) é redondo. A faixa
    na lateral, da cor da peça, é o que se vê de longe."""
    bm = bmesh.new()
    ring = lambda x, rad: [(x, rad(k) * math.cos(2 * math.pi * k / n), rad(k) * math.sin(2 * math.pi * k / n))  # noqa: E731
                           for k in range(n)]
    flat = lambda r: lambda k: r  # noqa: E731
    if kind == "grip":
        knob = lambda turn: lambda k: 1.0 if (k + turn) % 2 else 0.86  # noqa: E731
        rows = [(-0.98, flat(0.72)), (-0.72, knob(0)), (-0.06, knob(0)), (0.06, knob(1)), (0.8, knob(1)),
                (0.98, flat(0.78)), (0.98, flat(0.62))]
    else:
        rows = [(-0.98, flat(0.72)), (-0.7, flat(0.98)), (0.78, flat(0.98)), (0.98, flat(0.84)), (0.98, flat(0.62))]
    faces = av.loft(bm, [ring(x, rad) for x, rad in rows], start=(-0.35, 0, 0), end=(0.86, 0, 0), mat=0)
    for f in faces[n * (len(rows) - 2):n * (len(rows) - 1)]:
        f.material_index = 2
    hub = lambda x, rad: [(x, rad * math.cos(2 * math.pi * (k + 0.5) / 6),  # noqa: E731
                           rad * math.sin(2 * math.pi * (k + 0.5) / 6)) for k in range(6)]
    av.loft(bm, [hub(0.7, 0.46), hub(0.95, 0.42), hub(1.0, 0.2)], mat=1)
    return bm


def wing_bm(kind, stay, at):
    """O aerofólio de uma peça: duas hastes do pé `stay` (x, y, z) até a lâmina, com
    o meio dela em `at` (y, z). O Baixo (`low`) é uma lâmina fina; o Alto (`high`),
    duas, com as placas dos lados grandes."""
    bm = bmesh.new()
    (x, fy, fz), (y, z) = stay, at
    wide, chord, rise = (0.4, 0.17, 0.02) if kind == "low" else (0.44, 0.22, 0.04)
    for s in (-1, 1):
        tube(bm, [(s * x, fy, fz), (s * x, y, z - 0.02)], 0.014, DARK, n=4)
    av.slab(bm, [[(sx, y + chord / 2, z), (sx, y - chord / 2, z + rise)] for sx in (-wide, wide)], (0, 0, 0.026), PAINT, 0)
    if kind == "high":
        av.slab(bm, [[(sx, y - 0.05, z + 0.09), (sx, y - 0.16, z + 0.13)] for sx in (-wide, wide)], (0, 0, 0.02), ACCENT, 0)
    front, back, low, top = (0.1, 0.11, 0.05, 0.06) if kind == "low" else (0.11, 0.17, 0.07, 0.15)
    for s in (-1, 1):
        block(bm, (s * wide - 0.011, y - back, z - low), (s * wide + 0.011, y + front, z + top),
              ACCENT if kind == "low" else DARK)
    return bm


def steer_bm(radius):
    """Volante no plano xz, olhando para -y (para o piloto): aro, três raios e
    o cubo. O centro fica na origem."""
    bm = bmesh.new()
    rim = []
    for k in range(10):
        a = 2 * math.pi * k / 10
        c = V((radius * math.sin(a), 0, radius * math.cos(a)))
        out = c.normalized()
        rim.append([c + out * 0.018 * math.cos(t) + V((0, 0.018, 0)) * math.sin(t)
                    for t in (2 * math.pi * j / 4 + math.pi / 4 for j in range(4))])
    av.tube_loop(bm, rim, DARK, 0)
    for a in (90, 210, 330):
        d = V((math.cos(math.radians(a)), 0, -math.sin(math.radians(a))))
        tube(bm, [d * 0.03, d * (radius - 0.01)], 0.011, METAL, n=4)
    av.loft(bm, [[(0.035 * math.cos(2 * math.pi * k / 6), y, 0.035 * math.sin(2 * math.pi * k / 6))
                  for k in range(6)] for y in (-0.025, 0.02)], mat=PAINT)
    return bm


def mirror(rows):
    """As mesmas linhas de `hull` do outro lado (x do centro trocado)."""
    return [(y, zc, w, top, bot, -xc) for y, zc, w, top, bot, xc in rows]


# --- as variantes -------------------------------------------------------------
#
# Cada variante devolve o corpo (bmesh) e as medidas que a pose e as rodas usam:
# `axles` (y traseiro, raio, largura; y dianteiro, raio, largura), `track` (x do
# centro da roda), `seat_top`, `seat_y` (onde fica o quadril), `seat` (y de trás
# e da frente do assento), `back` (y da frente do encosto no assento e a altura
# dele), `floor_top`, `pedal_y`, `wheel` (centro do volante), `column` (para onde
# a coluna desce) e `recline` (graus do encosto). `wings` diz onde vão os
# aerofólios das peças (`wing_bm`): o pé das hastes e o meio de cada lâmina, longe do
# que o kart tem atrás. `stock` é o aerofólio com que o kart é vendido, à parte
# porque some quando outro é escolhido.

def seat_shell(bm, k, mat):
    """Assento em concha: o assento, o encosto inclinado e as abas dos lados."""
    y0, y1 = k["seat"]
    top, back_y, back_h = k["seat_top"], k["back"][0], k["back"][1]
    lean = math.tan(math.radians(k["recline"]))
    block(bm, (-0.2, y0, k["floor_top"]), (0.2, y1, top), mat)
    # O encosto é uma placa inclinada: a frente dele passa por `back_y` no assento.
    rows = [[(x, back_y - dz * lean, top + dz) for x in (-0.2, 0.2)] for dz in (0.0, back_h)]
    av.slab(bm, rows, (0, 0.05, 0), mat, 0)
    for s in (-1, 1):
        block(bm, (s * 0.2 - (0.035 if s > 0 else 0), y0, top - 0.02),
              (s * 0.2 + (0.035 if s < 0 else 0), y1 - 0.05, top + 0.07), mat)


def kart_a():
    """A: compacto, de rodas grandes, motor atrás e para-choque gordo."""
    k = {"axles": ((-0.45, 0.21, 0.18), (0.5, 0.18, 0.14)), "track": 0.48, "floor_top": 0.13,
         "seat_top": 0.25, "seat_y": -0.2, "seat": (-0.36, -0.06), "back": (-0.33, 0.36), "pedal_y": 0.26,
         "recline": 14, "wheel": V((0, 0.0, 0.6)), "column": V((0, 0.46, 0.24)), "paint": "e8443a",
         "wings": {"stay": (0.26, -0.82, 0.19), "low": (-0.92, 0.58), "high": (-0.95, 0.95)}}
    bm = bmesh.new()
    block(bm, (-0.24, -0.5, 0.08), (0.24, 0.62, 0.13), DARK)  # o assoalho
    for s in (-1, 1):  # os pontões dos lados, por fora das pernas
        hull(bm, [(-0.3, 0.2, 0.06, 0.07, 0.07, s * 0.32), (-0.18, 0.21, 0.09, 0.11, 0.1, s * 0.32),
                  (0.22, 0.2, 0.09, 0.1, 0.09, s * 0.31), (0.34, 0.18, 0.05, 0.05, 0.06, s * 0.29)], PAINT)
    # O bico: um para-choque largo e baixo à frente dos pés, com a placa do número.
    hull(bm, [(0.5, 0.2, 0.2, 0.06, 0.07), (0.62, 0.21, 0.34, 0.08, 0.09), (0.76, 0.19, 0.36, 0.07, 0.08),
              (0.84, 0.17, 0.28, 0.04, 0.05)], PAINT)
    block(bm, (-0.11, 0.7, 0.24), (0.11, 0.74, 0.34), ACCENT)
    # O motor atrás do banco e os dois escapamentos.
    hull(bm, [(-0.48, 0.3, 0.12, 0.1, 0.12), (-0.56, 0.32, 0.17, 0.12, 0.14), (-0.68, 0.3, 0.15, 0.1, 0.12)], METAL)
    for s in (-1, 1):
        tube(bm, [(s * 0.1, -0.66, 0.3), (s * 0.12, -0.76, 0.36), (s * 0.13, -0.8, 0.46)], 0.03, METAL)
    block(bm, (-0.44, -0.86, 0.12), (0.44, -0.78, 0.2), DARK)  # o para-choque de trás, preso no assoalho
    for s in (-1, 1):
        block(bm, (s * 0.2 - 0.025, -0.8, 0.09), (s * 0.2 + 0.025, -0.48, 0.13), DARK)
    for s in (-1, 1):  # os eixos
        tube(bm, [(s * 0.05, -0.45, 0.21), (s * 0.42, -0.45, 0.21)], 0.025, METAL, n=4)
        tube(bm, [(s * 0.2, 0.5, 0.18), (s * 0.42, 0.5, 0.18)], 0.022, METAL, n=4)
    seat_shell(bm, k, SEAT)
    return bm, k


def kart_b():
    """B: baixo e comprido, bico em ponta, asa na frente e aerofólio atrás."""
    k = {"axles": ((-0.62, 0.16, 0.17), (0.66, 0.14, 0.12)), "track": 0.5, "floor_top": 0.09,
         "seat_top": 0.17, "seat_y": -0.3, "seat": (-0.46, -0.16), "back": (-0.43, 0.34), "pedal_y": 0.24,
         "recline": 22, "wheel": V((0, -0.12, 0.5)), "column": V((0, 0.42, 0.18)), "paint": "3f7fe0",
         "wings": {"stay": (0.12, -0.76, 0.22), "low": (-0.94, 0.42), "high": (-0.95, 0.9)}}
    bm = bmesh.new()
    block(bm, (-0.24, -0.66, 0.05), (0.24, 0.5, 0.09), DARK)
    for s in (-1, 1):  # pontões em cunha, compridos
        hull(bm, [(-0.48, 0.14, 0.05, 0.05, 0.06, s * 0.32), (-0.3, 0.17, 0.1, 0.1, 0.1, s * 0.33),
                  (0.2, 0.15, 0.1, 0.07, 0.08, s * 0.31), (0.44, 0.12, 0.05, 0.03, 0.05, s * 0.28)], PAINT)
    # O bico comprido e baixo à frente dos pés, afinando até a ponta.
    hull(bm, [(0.44, 0.14, 0.2, 0.05, 0.06), (0.62, 0.15, 0.17, 0.06, 0.06), (0.86, 0.12, 0.1, 0.04, 0.05),
              (1.0, 0.1, 0.04, 0.02, 0.03)], PAINT)
    block(bm, (-0.42, 0.84, 0.04), (0.42, 0.95, 0.07), DARK)  # a asa da frente
    for s in (-1, 1):
        block(bm, (s * 0.42 - 0.01, 0.82, 0.04), (s * 0.42 + 0.01, 0.97, 0.13), PAINT)
    # O motor, mais baixo, e o aerofólio em duas hastes.
    hull(bm, [(-0.6, 0.22, 0.13, 0.08, 0.1), (-0.72, 0.23, 0.15, 0.09, 0.1), (-0.84, 0.2, 0.11, 0.06, 0.08)], METAL)
    k["stock"] = wing = bmesh.new()
    for s in (-1, 1):
        tube(wing, [(s * 0.18, -0.8, 0.26), (s * 0.2, -0.92, 0.56)], 0.018, DARK, n=4)
    av.slab(wing, [[(x, -0.86, 0.6), (x, -1.04, 0.58)] for x in (-0.46, 0.46)], (0, 0, 0.03), PAINT, 0)
    for s in (-1, 1):
        block(wing, (s * 0.46 - 0.012, -1.06, 0.48), (s * 0.46 + 0.012, -0.84, 0.66), DARK)
        tube(bm, [(s * 0.05, -0.62, 0.16), (s * 0.44, -0.62, 0.16)], 0.022, METAL, n=4)
        tube(bm, [(s * 0.2, 0.66, 0.14), (s * 0.44, 0.66, 0.14)], 0.02, METAL, n=4)
    block(bm, (-0.08, 0.66, 0.16), (0.08, 0.7, 0.23), ACCENT)
    seat_shell(bm, k, SEAT)
    return bm, k


def kart_c():
    """C: carrinho de rolimã com santantônio: tábua, travessas, caixote de banco."""
    k = {"axles": ((-0.46, 0.13, 0.08), (0.56, 0.13, 0.08)), "track": 0.38, "floor_top": 0.21,
         "seat_top": 0.36, "seat_y": -0.2, "seat": (-0.38, -0.04), "back": (-0.35, 0.3), "pedal_y": 0.46,
         "recline": 8, "wheel": V((0, 0.04, 0.72)), "column": V((0, 0.5, 0.22)), "paint": "f2b230",
         "wings": {"stay": (0.16, -0.55, 0.2), "low": (-0.74, 0.5), "high": (-0.74, 0.96)}}
    bm = bmesh.new()
    block(bm, (-0.2, -0.58, 0.17), (0.2, 0.68, 0.21), WOOD)  # a tábua
    block(bm, (-0.34, -0.5, 0.11), (0.34, -0.42, 0.17), WOOD)  # as travessas dos eixos
    block(bm, (-0.34, 0.52, 0.11), (0.34, 0.6, 0.17), WOOD)
    for s in (-1, 1):
        tube(bm, [(s * 0.2, -0.46, 0.13), (s * 0.36, -0.46, 0.13)], 0.015, METAL, n=4)
        tube(bm, [(s * 0.2, 0.56, 0.13), (s * 0.36, 0.56, 0.13)], 0.015, METAL, n=4)
    # O caixote de banco pintado e o encosto de ripa.
    seat_shell(bm, k, PAINT)
    # O santantônio: um arco de tubo atrás do banco, preso na tábua.
    bar = [(-0.22, -0.46, 0.21), (-0.22, -0.48, 0.8), (-0.16, -0.48, 0.98), (0.0, -0.48, 1.02),
           (0.16, -0.48, 0.98), (0.22, -0.48, 0.8), (0.22, -0.46, 0.21)]
    tube(bm, bar, 0.026, DARK)
    tube(bm, [(0, -0.48, 1.0), (0, -0.6, 0.21)], 0.02, DARK)
    # A placa do número na frente da tábua e o para-choque de borracha.
    block(bm, (-0.12, 0.66, 0.21), (0.12, 0.7, 0.33), ACCENT)
    block(bm, (-0.22, 0.68, 0.15), (0.22, 0.76, 0.22), TIRE)
    return bm, k


VARIANTS = [("A", kart_a), ("B", kart_b), ("C", kart_c)]


# --- montagem -----------------------------------------------------------------

def to_object(name, bm, mats):
    av.finish(bm)
    open_edges = sum(1 for e in bm.edges if len(e.link_faces) != 2)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for mat in mats:
        me.materials.append(mat)
    for poly in me.polygons:
        poly.use_smooth = False
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj, open_edges


def column_axis(k):
    """A direção da coluna do volante: do centro dele para frente e para baixo."""
    return (k["column"] - k["wheel"]).normalized()


def steer_rotation(k, steer):
    """O giro do volante em volta da coluna. `steer` 1 vira tudo para a esquerda:
    visto pelo piloto, o volante gira no sentido anti-horário."""
    return Quaternion(column_axis(k), math.radians(-70 * steer))


def steer_basis(k):
    """O volante em repouso: o plano dele é perpendicular à coluna."""
    d = column_axis(k)
    up = V((1, 0, 0)).cross(d).normalized()
    return V((1, 0, 0)), up


def build_kart(label, maker, kmats):
    bm, k = maker()
    paint = kit.material("kart_paint_%s" % label, kit.hex_rgb(k["paint"]), roughness=0.45, coat=0.5)
    mats = [paint] + kmats[1:]
    parts = []
    body, edges = to_object("kart_%s_body" % label, bm, mats)
    parts.append(body)
    k["open_edges"] = {body.name: edges}
    if "stock" in k:
        obj, k["open_edges"]["kart_%s_wing" % label] = to_object("kart_%s_wing" % label, k["stock"], mats)
        parts.append(obj)
    # Os aerofólios das peças vão no arquivo de cada kart, escondidos: a Godot mostra um.
    k["wing_objs"] = []
    for kind in ("low", "high"):
        name = "kart_%s_wing_%s" % (label, kind)
        obj, k["open_edges"][name] = to_object(name, wing_bm(kind, k["wings"]["stay"], k["wings"][kind]), mats)
        obj.hide_render = True
        k["wing_objs"].append(obj)
    for i, (y, r, width) in enumerate(k["axles"]):
        for s, side in ((1, "r"), (-1, "l")):
            obj, edges = to_object("kart_%s_wheel_%s%s" % (label, "rf"[i], side), wheel_bm(r, width), mats)
            obj.location = (s * k["track"], y, r)
            obj.rotation_mode = "QUATERNION"
            obj.rotation_quaternion = Quaternion() if s > 0 else Quaternion((0, 0, 1), math.pi)
            obj["base_rot"] = list(obj.rotation_quaternion)
            obj["front"] = i == 1
            k["open_edges"][obj.name] = edges
            parts.append(obj)
    # A coluna é parte do corpo; o volante é peça própria, para girar.
    col_bm = bmesh.new()
    tube(col_bm, [k["wheel"] + column_axis(k) * 0.03, k["column"]], 0.02, METAL, n=6)
    obj, edges = to_object("kart_%s_column" % label, col_bm, mats)
    k["open_edges"][obj.name] = edges
    parts.append(obj)
    obj, edges = to_object("kart_%s_steer" % label, steer_bm(0.13), mats)
    obj.location = k["wheel"]
    obj.rotation_mode = "QUATERNION"
    # O volante foi feito olhando para -y: gira para ficar perpendicular à coluna.
    k["steer_rest"] = V((0, 1, 0)).rotation_difference(column_axis(k))
    obj.rotation_quaternion = k["steer_rest"]
    k["open_edges"][obj.name] = edges
    parts.append(obj)
    k["parts"] = parts
    k["steer_obj"] = obj
    k["tris"] = sum(len(p.data.polygons) for p in parts)
    return k


def set_steer(k, steer):
    k["steer_obj"].rotation_quaternion = steer_rotation(k, steer) @ k["steer_rest"]
    for obj in k["parts"]:
        if obj.get("front"):
            base = Quaternion(obj["base_rot"])
            obj.rotation_quaternion = Quaternion((0, 0, 1), math.radians(18 * steer)) @ base


# --- a pose sentada ------------------------------------------------------------

def grips(k, steer):
    """Onde as mãos pegam o aro: às 10 e às 2 horas, girados com o volante."""
    lat, up = steer_basis(k)
    rot = steer_rotation(k, steer)
    out = {}
    for s, side in ((1, "r"), (-1, "l")):
        a = math.radians(62)
        rest = lat * (s * math.sin(a) * 0.13) + up * (math.cos(a) * 0.13)
        out[side] = k["wheel"] + rot @ rest
    return out


def arm_ik(arm, shoulder, wrist, side):
    """O cotovelo que leva o pulso a `wrist`, dobrando para fora e para baixo."""
    l1 = arm.data.bones["upper_arm_" + side].length
    l2 = arm.data.bones["forearm_" + side].length
    s = 1 if side == "r" else -1
    to = wrist - shoulder
    d = min(to.length, l1 + l2 - 1e-4)
    u = to.normalized()
    hint = V((s * 0.8, -0.2, -0.6))
    v = (hint - u * hint.dot(u)).normalized()
    a = math.acos(max(-1.0, min(1.0, (l1 * l1 + d * d - l2 * l2) / (2 * l1 * d))))
    return shoulder + (u * math.cos(a) + v * math.sin(a)) * l1, to.length - (l1 + l2)


def pose_driver(arm, k, steer, shift, foot_lift):
    """A pose no kart. `steer` de -1 (direita) a 1 (esquerda): o tronco e a cabeça
    pendem para dentro da curva e o volante gira. Devolve o quanto o braço não
    alcança o aro (negativo: sobra)."""
    m = av.M
    lean = 16 * steer
    rec = k["recline"]
    t = {"hips": q_axis("x", rec * 0.6),
         "spine": q_axis("y", -lean * 0.6) @ q_axis("x", rec),
         "chest": q_axis("y", -lean) @ q_axis("x", rec - 4),
         "neck": q_axis("y", -lean * 0.6) @ q_axis("x", 4),
         "head": q_axis("z", 20 * steer) @ q_axis("y", -lean * 0.4) @ q_axis("x", -2)}
    for s, side in ((1, "r"), (-1, "l")):
        ankle = V((s * 0.11, k["pedal_y"], k["floor_top"] + 0.075 + foot_lift))
        t["thigh_" + side], t["shin_" + side] = av.two_bone(arm, side, shift, ankle,
                                                           V((s * 0.25, 0.3, 1.0)).normalized())
        t["foot_" + side] = q_axis("x", 22)
    av.apply_pose(arm, t, shift)
    bpy.context.view_layer.update()
    miss = -math.inf
    for side, grip in grips(k, steer).items():
        s = 1 if side == "r" else -1
        shoulder = arm.pose.bones["upper_arm_" + side].head.copy()
        # O pulso fica atrás do aro, do lado do piloto, e a mão atravessa o aro
        # para a frente, ao longo da coluna: a mão do avatar não fecha, e assim os
        # dedos não entram no cubo do volante.
        reach_dir = (column_axis(k) + V((s * 0.25, 0, 0))).normalized()
        wrist = grip - reach_dir * 0.065
        elbow, short = arm_ik(arm, shoulder, wrist, side)
        miss = max(miss, short)
        t["upper_arm_" + side], t["forearm_" + side] = av.arm_to(arm, m, side, t["chest"], elbow - shoulder,
                                                                 wrist - elbow, (-s * 0.8, 0.6, 0.0))
        t["hand_" + side] = av.aim(arm, "hand_" + side, t["forearm_" + side], reach_dir)
    av.apply_pose(arm, t, shift)
    k["pose"] = (dict(t), shift.copy())
    return miss


def avatar_points(arm):
    """Os vértices (no mundo) das peças visíveis do avatar, por peça."""
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    return {obj.name: av.evaluated(obj, graph) for obj in arm.children if not obj.hide_render}


def seat(arm, k, steer):
    """Põe o avatar no banco: o quadril desce até o assento, recua até o encosto
    e os pés descem até o assoalho, sem afundar em nada. Devolve o que falta ao
    braço."""
    rest_hip = arm.data.bones["thigh_r"].head_local.z
    shift = V((0, k["seat_y"], k["seat_top"] + 0.09 - rest_hip))
    foot_lift = 0.0
    lean = math.tan(math.radians(k["recline"]))
    y0, y1 = k["seat"]
    top, back_y, back_h = k["seat_top"], k["back"][0], k["back"][1]
    for _ in range(5):
        miss = pose_driver(arm, k, steer, shift, foot_lift)
        pts = avatar_points(arm)
        butt, back, feet = math.inf, -math.inf, math.inf
        for name, (verts, _) in pts.items():
            for p in verts:
                if abs(p.x) < 0.2 and y0 + 0.02 < p.y < y1 and p.z < top + 0.12:
                    butt = min(butt, p.z)
                if abs(p.x) < 0.18 and top + 0.03 < p.z < top + back_h:
                    back = max(back, (back_y - (p.z - top) * lean) - p.y)
                if "shoes" in name:
                    feet = min(feet, p.z)
        shift.z += top + 0.004 - butt
        shift.y += back + 0.006
        foot_lift += k["floor_top"] + 0.004 - feet
    return pose_driver(arm, k, steer, shift, foot_lift)


def clashes(arm, k, steer):
    """Vértices do avatar dentro de alguma peça do kart: {(peça do avatar, peça do
    kart): quantos}. A mão fechada no aro (a menos de 8 cm da pegada) não conta:
    é a pegada."""
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    trees = {obj.name: av.islands(*av.evaluated(obj, graph)) for obj in k["parts"]}
    held = list(grips(k, steer).values())
    out = {}
    for name, (verts, _) in avatar_points(arm).items():
        for part, tree in trees.items():
            hits = [p for p in verts if av.inside(tree, p)
                    and not (part.endswith("steer") and min((p - g).length for g in held) < 0.08)]
            if hits:
                out[(name.split("_", 2)[2], part.split("_", 2)[2])] = len(hits)
                for p in hits[:2]:
                    print("    furo %s em %s: (%.3f, %.3f, %.3f)" % (name, part, p.x, p.y, p.z))
    return out


# --- renders ------------------------------------------------------------------

def shot(scene, cam, name, w, h):
    path = os.path.join(RENDERS, "_%s.png" % name)
    kit.render(scene, cam, path, w, h)
    rgba = av.pixels(path)
    os.remove(path)
    bpy.data.objects.remove(cam)
    return rgba


def show(group, visible):
    for obj in group:
        obj.hide_render = not visible


def everything(k, arm):
    return k["parts"] + [arm] + [o for o in arm.children if not o.get("hidden")]


W, H = 720, 540
CENTRE = V((0, -0.05, 0.45))


def kart_views(scene):
    """De frente, de 3/4, de lado e de cima."""
    return [
        kit.camera(scene, "front", (0, 6.0, 0.62), CENTRE, 50, ortho=2.3),
        kit.camera(scene, "three", (2.7, 3.1, 1.75), CENTRE, 50),
        kit.camera(scene, "side", (6.0, -0.05, 0.62), CENTRE, 50, ortho=2.6),
        kit.camera(scene, "top", (0, -0.05, 6.0), (0, -0.0499, 0), 50, ortho=2.6),
    ]


def pilot_views(scene):
    """De 3/4 de perto e três da câmera do jogo, por trás e de cima."""
    return [kit.camera(scene, "close", (1.6, 1.9, 1.25), V((0, -0.1, 0.6)), 50)] + [
        kit.camera(scene, "chase%d" % i, (0, -2.6, 2.0), V((0, 0.6, 0.4)), 45) for i in range(3)]


def main():
    scene = kit.reset()
    os.makedirs(RENDERS, exist_ok=True)
    av.studio(scene)
    mats = av.materials()
    kmats = [kit.material(name, kit.hex_rgb(c), roughness=r, metallic=mt) for name, (c, r, mt) in PALETTE.items()]

    karts = []
    for label, maker in VARIANTS:
        k = build_kart(label, maker, kmats)
        arm = av.build("pilot_%s" % label, av.DEFAULT_LOOK, mats)
        for obj in arm.children:
            obj["hidden"] = obj.hide_render
        karts.append((label, k, arm))
        bad = {n: e for n, e in k["open_edges"].items() if e}
        print("kart %s: %d triângulos, arestas abertas: %s" % (label, k["tris"], bad or "nenhuma"))

    # As poses e a conferência: nada do avatar dentro do kart.
    poses = [("esquerda", 1.0), ("reto", 0.0), ("direita", -1.0)]
    for label, k, arm in karts:
        for title, steer in poses:
            set_steer(k, steer)
            miss = seat(arm, k, steer)
            hits = clashes(arm, k, steer)
            print("kart %s, %s: braço %s; avatar dentro do kart: %s"
                  % (label, title, "alcança (sobra %.3f m)" % -miss if miss <= 0 else "NÃO alcança (%.3f m)" % miss,
                     hits or "nada"))

    rows = []
    for label, k, arm in karts:
        for other in karts:
            show(everything(other[1], other[2]), other[0] == label)
        set_steer(k, 0.0)
        seat(arm, k, 0.0)
        rows.append(np.concatenate([shot(scene, cam, "%s_%d" % (label, i), W, H)
                                    for i, cam in enumerate(kart_views(scene))], axis=1))
    av.save(np.concatenate(rows[::-1], axis=0), os.path.join(RENDERS, "conceito_kart.png"))

    rows = []
    for label, k, arm in karts:
        for other in karts:
            show(everything(other[1], other[2]), other[0] == label)
        tiles = []
        for i, cam in enumerate(pilot_views(scene)):
            steer = 0.0 if i == 0 else (1.0, 0.0, -1.0)[i - 1]
            set_steer(k, steer)
            seat(arm, k, steer)
            tiles.append(shot(scene, cam, "%s_p%d" % (label, i), W, H))
        rows.append(np.concatenate(tiles, axis=1))
    av.save(np.concatenate(rows[::-1], axis=0), os.path.join(RENDERS, "conceito_piloto.png"))

    export(next(k for label, k, _ in karts if label == CHOSEN), next(a for label, _, a in karts if label == CHOSEN))

    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "kart.blend"))


# --- para a Godot -------------------------------------------------------------

CHOSEN = "A"  # a variante escolhida na Fase 1 (2026-12-06)
ASSETS = os.path.join(ROOT, "assets", "kart")
STEER_DEG = 70  # o giro do volante em `steer_rotation`
WHEEL_STEER_DEG = 18  # o giro das rodas da frente em `set_steer`


def godot(v):
    """Do Blender (z para cima, frente +y) para a Godot (y para cima, frente -z)."""
    return [v.x, v.z, -v.y]


def godot_q(q):
    """O mesmo giro nos eixos da Godot, como [x, y, z, w]."""
    return [q.x, q.z, -q.y, q.w]


def export(k, arm, path=os.path.join(ASSETS, "kart")):
    """O kart em `<path>.glb` (nós `body`, `wheel_fr`,
    `wheel_fl`, `wheel_rr`, `wheel_rl`, `column` e `steer`, a pintura em
    `kart_paint`) e, em `<path>.json`, as três poses do piloto (curva para a
    esquerda, reto, curva para a direita), já nos eixos da Godot, e o que a
    Godot precisa para girar o volante e as rodas. A pose vai pronta: a Godot só
    interpola entre elas, pelo `steer`, sem refazer o encaixe no banco."""
    import json

    show(everything(k, arm), True)
    poses = {}
    for key, steer in (("left", 1.0), ("straight", 0.0), ("right", -1.0)):
        seat(arm, k, steer)
        turns, shift = k["pose"]
        poses[key] = {"turns": {bone: godot_q(q) for bone, q in turns.items()}, "shift": godot(shift)}
    set_steer(k, 0.0)
    # Os nomes curtos valem só durante a exportação: dois karts na cena não podem
    # ter os dois um `body`.
    objs = k["parts"] + k["wing_objs"]
    names = [obj.name for obj in objs]
    for obj in objs:
        obj.name = obj.name.split("_", 2)[2]
        for slot in obj.material_slots:
            if slot.material and slot.material.name.startswith("kart_paint"):
                slot.material.name = "kart_paint"
    wheels = {obj.name: obj.location.z for obj in k["parts"] if obj.name.startswith("wheel_")}
    data = {"poses": poses, "column": godot(column_axis(k)), "steer_deg": STEER_DEG,
            "wheel_steer_deg": WHEEL_STEER_DEG, "wheels": wheels}
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".json", "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)
    kit.export(objs, path + ".glb")
    print("exportado: %s.glb e .json (%s)" % (os.path.basename(path), ", ".join(o.name for o in objs)))
    for obj, name in zip(objs, names):
        obj.name = name


if __name__ == "__main__":
    main()
