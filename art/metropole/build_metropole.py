"""Gera o kit 3D da cidade do Metrópole e as peças do tabuleiro, do zero.

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python art/metropole/build_metropole.py

Saídas:
- art/metropole/metropole.blend   a cena montada, para abrir e mexer à mão;
- art/metropole/renders/*.png     renders de aprovação;
- assets/metropole/*.glb          um modelo por arquivo, com a cor nos vértices e
                                   um material branco (ver `bake_and_export`);
- assets/metropole/calcadao.png    a textura do calçadão de ondas.

Escala em casas de borda do tabuleiro (uma casa comum mede 1), Z para cima,
cada modelo com a origem no centro da base e a frente virada para -Y (na Godot,
depois do glTF, a frente fica em +Z).

O estilo é de brinquedo: formas simples, quinas chanfradas, cor chapada e
sombreamento flat. A personalidade vem do que é reconhecível de cidade
brasileira (casario colonial, caixa d'água azul, toldo listrado de boteco, ipê,
palmeira) e de um marco por cidade do tabuleiro.
"""

import math
import os
import random
import sys

import bpy
import bmesh
import mathutils
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(HERE, "..", "pool"))
import build_pool as kit  # noqa: E402  só as funções; a sinuca não roda no import

RENDERS = os.path.join(HERE, "renders")
FONT = kit.FONT

# Tabuleiro, em casas (o mesmo de ui/monopoly_face.gd).
CORNER = 1.55
SPAN = CORNER * 2 + 9
BOARD_T = 0.34

# Paleta. Fachadas quentes e saturadas, como as da Godot (ui/monopoly_city.gd).
FACADES = ["e0a46a", "d4735a", "6fa8c2", "b5c46e", "e6c25a", "a68ac2", "7fbfa0", "f0e6d2", "e889a6"]
TRIM = "f7f1e3"
GLASS = "2f5d73"
DARK = "3a2f2a"
ROOF = "b8553a"
CONCRETE = "c9c2b5"
TANK = "2f7fd1"
LEAF = "4f8f3f"
IPE_YELLOW = "f2c230"
IPE_PINK = "d466a8"
TRUNK = "7a5236"
ROCK = "8c8a7a"
GRASS = "5f9a4a"
WOOD = "7a4a2a"
BRASS = "d9a441"
SIDEWALK = "cfc4ad"
PARK_GRASS = "6fae55"
ASPHALT = "3a3d43"
HOUSE_GREEN = "7ec27f"
HOTEL_RED = "e05a4d"


# --- materiais ------------------------------------------------------------------

_mats = {}


def mat(code, roughness=0.7, metallic=0.0):
    """Um material por cor, reaproveitado entre os modelos."""
    key = (code, roughness, metallic)
    if key not in _mats:
        _mats[key] = kit.material("m_" + code, colour=kit.hex_rgb(code), roughness=roughness, metallic=metallic)
    return _mats[key]


# --- peças de malha -----------------------------------------------------------------


class Model:
    """Junta primitivas numa malha só, com um material por peça."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []

    def _slot(self, material):
        if material not in self.mats:
            self.mats.append(material)
        return self.mats.index(material)

    def _paint(self, verts, material):
        slot = self._slot(material)
        faces = {f for v in verts for f in v.link_faces}
        for f in faces:
            f.material_index = slot

    def box(self, center, size, material, rot_z=0.0):
        matrix = mathutils.Matrix.LocRotScale(
            mathutils.Vector(center), mathutils.Euler((0, 0, rot_z)), mathutils.Vector(size)
        )
        made = bmesh.ops.create_cube(self.bm, size=1.0, matrix=matrix)
        self._paint(made["verts"], material)

    def cylinder(self, center, radius, height, material, segments=12, top_radius=None, tilt=None):
        rot = mathutils.Euler(tilt or (0, 0, 0)).to_matrix().to_4x4()
        matrix = mathutils.Matrix.Translation(mathutils.Vector(center)) @ rot
        made = bmesh.ops.create_cone(
            self.bm, cap_ends=True, cap_tris=False, segments=segments,
            radius1=radius, radius2=radius if top_radius is None else top_radius,
            depth=height, matrix=matrix,
        )
        self._paint(made["verts"], material)

    def blob(self, center, scale, material, subdivisions=1):
        matrix = mathutils.Matrix.LocRotScale(
            mathutils.Vector(center), None, mathutils.Vector(scale)
        )
        made = bmesh.ops.create_icosphere(self.bm, subdivisions=subdivisions, radius=1.0, matrix=matrix)
        self._paint(made["verts"], material)

    def gable(self, center, width, depth, height, material, overhang=0.04):
        """Telhado de duas águas: prisma triangular com a cumeeira ao longo de X."""
        cx, cy, cz = center
        w, d = width / 2 + overhang, depth / 2 + overhang
        verts = [
            self.bm.verts.new((cx - w, cy - d, cz)), self.bm.verts.new((cx + w, cy - d, cz)),
            self.bm.verts.new((cx + w, cy + d, cz)), self.bm.verts.new((cx - w, cy + d, cz)),
            self.bm.verts.new((cx - w, cy, cz + height)), self.bm.verts.new((cx + w, cy, cz + height)),
        ]
        a, b, c, e, r0, r1 = verts
        for face in ([a, b, c, e], [a, b, r1, r0], [c, e, r0, r1], [a, r0, e], [b, c, r1]):
            self.bm.faces.new(face)
        self._paint(verts, material)

    def build(self, col, bevel=0.012):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces[:])
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        for poly in me.polygons:
            poly.use_smooth = False
        obj = bpy.data.objects.new(self.name, me)
        col.objects.link(obj)
        if bevel > 0:
            mod = obj.modifiers.new("chanfro", "BEVEL")
            mod.width = bevel
            mod.segments = 1
            mod.limit_method = "ANGLE"
        return obj


def text(col, body, location, size, material, rot=(math.radians(90), 0, 0), extrude=0.01):
    curve = bpy.data.curves.new("txt_" + body, "FONT")
    curve.body = body
    curve.size = size
    curve.extrude = extrude
    # Curva grossa: o letreiro é pequeno, e a resolução padrão punha mil
    # triângulos num "BAR" de boteco repetido pela cidade inteira.
    curve.resolution_u = 2
    curve.align_x = "CENTER"
    curve.align_y = "CENTER"
    if os.path.exists(FONT):
        curve.font = bpy.data.fonts.load(FONT, check_existing=True)
    obj = bpy.data.objects.new("txt_" + body, curve)
    obj.location = location
    obj.rotation_euler = rot
    obj.data.materials.append(material)
    col.objects.link(obj)
    return obj


def windows(m, x0, x1, z_rows, y_face, width=0.09, height=0.12, gap=0.16, frame=True):
    """Janelas de casario na fachada da frente (y = y_face, frente para -Y)."""
    count = max(1, int((x1 - x0) / gap))
    step = (x1 - x0) / count
    for z in z_rows:
        for i in range(count):
            x = x0 + step * (i + 0.5)
            if frame:
                m.box((x, y_face - 0.006, z), (width + 0.03, 0.02, height + 0.03), mat(TRIM))
            m.box((x, y_face - 0.012, z), (width, 0.02, height), mat(GLASS, 0.3))


# --- cidade -------------------------------------------------------------------------


def casario(col, name, colors, seed=0):
    """Três sobrados coloniais geminados, com cornija branca e telhado de barro."""
    m = Model(name)
    rnd = random.Random(seed)
    w, d = 0.42, 0.6
    for i, color in enumerate(colors):
        x = (i - (len(colors) - 1) / 2) * w
        h = 0.62 + rnd.choice([0.0, 0.08])
        m.box((x, 0, h / 2), (w - 0.01, d, h), mat(color))
        # Cunhais (os pilares brancos dos cantos) e a cornija.
        for side in (-1, 1):
            m.box((x + side * (w / 2 - 0.025), -0.003, h / 2), (0.04, d + 0.006, h), mat(TRIM))
        m.box((x, -0.004, h - 0.03), (w, d + 0.01, 0.05), mat(TRIM))
        m.box((x, -0.004, 0.3), (w - 0.02, d + 0.006, 0.025), mat(TRIM))
        # Porta e janelas.
        m.box((x - 0.07, -d / 2 - 0.006, 0.12), (0.11, 0.02, 0.22), mat(DARK))
        m.box((x + 0.09, -d / 2 - 0.006, 0.15), (0.09, 0.02, 0.12), mat(GLASS, 0.3))
        windows(m, x - w / 2 + 0.04, x + w / 2 - 0.04, [0.45], -d / 2, gap=0.17)
        m.gable((x, 0.03, h - 0.005), w - 0.04, d - 0.08, 0.16, mat(ROOF), overhang=0.0)
    return m.build(col)


def predio(col, name, color, floors=6):
    """Prédio de apartamentos com varandas e a caixa d'água azul no topo."""
    m = Model(name)
    w, d, floor_h = 0.78, 0.7, 0.24
    h = floors * floor_h
    m.box((0, 0, h / 2), (w, d, h), mat(color))
    for f in range(1, floors):
        z = f * floor_h
        # Varanda corrida na frente: laje branca e vidro escuro atrás.
        m.box((0, -d / 2 - 0.05, z), (w * 0.86, 0.1, 0.025), mat(TRIM))
        m.box((0, -d / 2 - 0.095, z + 0.05), (w * 0.86, 0.012, 0.07), mat(TRIM))
        m.box((0, -d / 2 - 0.004, z + 0.11), (w * 0.7, 0.02, 0.13), mat(GLASS, 0.3))
        # Janelas do lado.
        for side in (-1, 1):
            m.box((side * (w / 2 + 0.004), 0, z + 0.11), (0.02, d * 0.6, 0.11), mat(GLASS, 0.3))
    # Térreo de pilotis: porta de vidro e marquise.
    m.box((0, -d / 2 - 0.004, 0.1), (w * 0.5, 0.02, 0.18), mat(GLASS, 0.3))
    m.box((0, -d / 2 - 0.06, 0.22), (w * 0.6, 0.14, 0.02), mat(CONCRETE))
    # Casa de máquinas e a caixa d'água.
    m.box((0.1, 0.08, h + 0.08), (0.3, 0.26, 0.16), mat(CONCRETE))
    m.cylinder((-0.2, 0.1, h + 0.09), 0.1, 0.18, mat(TANK, 0.4), segments=14, top_radius=0.085)
    m.cylinder((-0.2, 0.1, h + 0.2), 0.05, 0.03, mat(TANK, 0.4), segments=10)
    return m.build(col)


def boteco(col, name):
    """O boteco da esquina: toldo listrado, letreiro e mesas de plástico na calçada."""
    m = Model(name)
    w, d, h = 0.72, 0.6, 0.42
    m.box((0, 0, h / 2), (w, d, h), mat("e8c84a"))
    m.box((0, -0.004, h - 0.02), (w + 0.02, d + 0.01, 0.05), mat("3f8a52"))
    # Portas de enrolar abertas, o balcão lá dentro.
    for x in (-0.18, 0.18):
        m.box((x, -d / 2 - 0.006, 0.14), (0.26, 0.02, 0.26), mat(DARK))
    # Toldo: listras vermelhas e brancas, inclinadas para a rua.
    stripes = 8
    for i in range(stripes):
        x = -w / 2 + (i + 0.5) * w / stripes
        color = "d94f4f" if i % 2 == 0 else TRIM
        m.box((x, -d / 2 - 0.1, 0.34), (w / stripes + 0.002, 0.22, 0.015), mat(color), rot_z=0.0)
    # Letreiro em cima.
    m.box((0, -d / 2 + 0.05, h + 0.09), (0.5, 0.04, 0.14), mat("d94f4f"))
    # Mesas e banquinhos vermelhos na calçada.
    for x in (-0.22, 0.22):
        m.cylinder((x, -d / 2 - 0.36, 0.09), 0.07, 0.015, mat("e85d4d"), segments=10)
        m.cylinder((x, -d / 2 - 0.36, 0.04), 0.012, 0.08, mat("e85d4d"), segments=6)
        for dx in (-0.09, 0.09):
            m.cylinder((x + dx, -d / 2 - 0.36, 0.035), 0.03, 0.07, mat("e85d4d"), segments=8)
    obj = m.build(col)
    sign = text(col, "BAR", (0, -d / 2 + 0.027, h + 0.085), 0.11, mat(TRIM))
    sign.parent = obj
    return obj


def torre(col, name, glass=GLASS):
    """Torre comercial: faixas de vidro e laje, coroa recuada e antena."""
    m = Model(name)
    w, floors, floor_h = 0.82, 12, 0.22
    for f in range(floors):
        z = f * floor_h
        m.box((0, 0, z + floor_h * 0.6), (w, w, floor_h * 0.8), mat(glass, 0.25, 0.2))
        m.box((0, 0, z + 0.02), (w + 0.03, w + 0.03, 0.04), mat(CONCRETE))
    top = floors * floor_h
    m.box((0, 0, top + 0.1), (w * 0.7, w * 0.7, 0.2), mat(CONCRETE))
    m.box((0, 0, top + 0.25), (w * 0.45, w * 0.45, 0.1), mat(glass, 0.25, 0.2))
    m.cylinder((0, 0, top + 0.55), 0.012, 0.5, mat("d94f4f"), segments=6)
    return m.build(col)


def palmeira(col, name, seed=1):
    """Palmeira: tronco em gomos que curva, e uma coroa de folhas caídas."""
    m = Model(name)
    rnd = random.Random(seed)
    x = y = 0.0
    z = 0.0
    lean = rnd.uniform(0.04, 0.08)
    for i in range(6):
        seg = 0.2
        m.cylinder((x, y, z + seg / 2), 0.045 - i * 0.003, seg, mat(TRUNK), segments=7,
                   top_radius=0.04 - i * 0.003, tilt=(0, lean * (i + 1), 0))
        x += math.sin(lean * (i + 1)) * seg
        z += math.cos(lean * (i + 1)) * seg
    top = (x, y, z)
    for k in range(7):
        a = k * math.tau / 7 + rnd.uniform(-0.2, 0.2)
        dx, dy = math.cos(a), math.sin(a)
        center = (top[0] + dx * 0.18, top[1] + dy * 0.18, top[2] - 0.03)
        matrix_scale = (0.2, 0.05, 0.015)
        lm = mathutils.Matrix.LocRotScale(
            mathutils.Vector(center), mathutils.Euler((0, math.radians(18), a)), mathutils.Vector(matrix_scale)
        )
        made = bmesh.ops.create_icosphere(m.bm, subdivisions=0, radius=1.0, matrix=lm)
        m._paint(made["verts"], mat(LEAF))
    m.blob(top, (0.05, 0.05, 0.04), mat("8a6a3a"))
    return m.build(col, bevel=0)


def ipe(col, name, flower=IPE_YELLOW, seed=2):
    """Ipê florido: tronco curto e copa de bolas amarelas (ou roxas)."""
    m = Model(name)
    rnd = random.Random(seed)
    m.cylinder((0, 0, 0.2), 0.04, 0.4, mat(TRUNK), segments=7, top_radius=0.03)
    for _ in range(5):
        c = (rnd.uniform(-0.14, 0.14), rnd.uniform(-0.14, 0.14), 0.48 + rnd.uniform(-0.05, 0.12))
        r = rnd.uniform(0.15, 0.22)
        m.blob(c, (r, r, r * 0.85), mat(flower, 0.8))
    return m.build(col, bevel=0)


def coreto(col, name):
    """O coreto da praça: base branca, seis colunas e o telhado vermelho de chapéu."""
    m = Model(name)
    m.cylinder((0, 0, 0.04), 0.28, 0.08, mat(TRIM), segments=8)
    for k in range(6):
        a = k * math.tau / 6
        m.cylinder((math.cos(a) * 0.22, math.sin(a) * 0.22, 0.2), 0.015, 0.25, mat(TRIM), segments=5)
    m.cylinder((0, 0, 0.38), 0.3, 0.12, mat("d94f4f"), segments=8, top_radius=0.02)
    return m.build(col)


# --- marcos -------------------------------------------------------------------------


def morro(col, name):
    """Rio: dois morros de pedra arredondada, mata embaixo e o bondinho no cabo."""
    m = Model(name)
    m.blob((-0.7, 0, 0.9), (0.75, 0.6, 1.25), mat(ROCK, 0.9), subdivisions=2)
    m.blob((0.9, 0.1, 0.55), (0.55, 0.5, 0.8), mat(ROCK, 0.9), subdivisions=2)
    # A mata em volta da base esconde a metade de baixo das esferas.
    for x, s in ((-0.7, 0.85), (0.9, 0.65), (0.1, 0.5)):
        m.blob((x, 0, 0.1), (s, s * 0.8, 0.35), mat(GRASS, 0.9), subdivisions=1)
    # Cabo e bondinho.
    a, b = mathutils.Vector((-0.55, -0.1, 2.0)), mathutils.Vector((0.8, 0.0, 1.3))
    mid = (a + b) / 2
    span = (b - a)
    tilt = math.atan2(span.z, span.x)
    m.cylinder(tuple(mid), 0.008, span.length, mat(DARK), segments=5, tilt=(0, math.pi / 2 - tilt, 0))
    car = a + span * 0.4
    m.box((car.x, car.y, car.z - 0.1), (0.14, 0.09, 0.09), mat("e85d4d"))
    return m.build(col, bevel=0.0)


def elevador(col, name):
    """Salvador: a torre art déco do elevador, a passarela e a cidade alta na encosta."""
    m = Model(name)
    # A encosta (cidade alta) atrás: barranco de terra com mata, e o casario em cima.
    m.box((0.55, 0.45, 0.6), (1.4, 0.7, 1.2), mat("a07a52", 0.95))
    m.box((0.55, 0.45, 1.25), (1.42, 0.72, 0.1), mat(GRASS, 0.9))
    for x, s in ((0.0, 0.32), (0.45, 0.4), (0.95, 0.34), (1.2, 0.28)):
        m.blob((x, 0.08, 0.35 + s * 0.5), (s, 0.16, s), mat(GRASS, 0.9))
    for i, color in enumerate(("e0a46a", "6fa8c2", "e889a6", "b5c46e")):
        x = 0.05 + i * 0.32
        m.box((x, 0.45, 1.3 + 0.17), (0.3, 0.42, 0.34), mat(color))
        m.gable((x, 0.45, 1.64), 0.28, 0.38, 0.1, mat(ROOF), overhang=0.0)
    # A torre, com frisos verticais.
    m.box((-0.5, -0.2, 1.05), (0.42, 0.42, 2.1), mat("efe2c4"))
    for dx in (-0.12, 0.0, 0.12):
        m.box((-0.5 + dx, -0.42, 1.0), (0.04, 0.03, 1.8), mat("d9c8a2"))
    m.box((-0.5, -0.2, 2.16), (0.5, 0.5, 0.14), mat("d9c8a2"))
    m.box((-0.5, -0.2, 2.3), (0.36, 0.36, 0.14), mat("efe2c4"))
    # Passarela até a encosta.
    m.box((-0.06, -0.05, 1.98), (0.5, 0.16, 0.12), mat("efe2c4"))
    m.box((-0.06, -0.135, 1.98), (0.5, 0.01, 0.05), mat(GLASS, 0.3))
    return m.build(col)


def teatro(col, name):
    """Manaus: teatro rosa com colunata, frontão e a cúpula de azulejos."""
    m = Model(name)
    w, d, h = 1.3, 0.9, 0.55
    m.box((0, 0, h / 2), (w, d, h), mat("e89aa8"))
    m.box((0, 0, h + 0.03), (w + 0.04, d + 0.04, 0.06), mat(TRIM))
    # Colunata na frente.
    for i in range(6):
        x = -0.45 + i * 0.18
        m.cylinder((x, -d / 2 - 0.08, h / 2), 0.035, h, mat(TRIM), segments=10)
    m.box((0, -d / 2 - 0.08, h + 0.02), (1.0, 0.18, 0.05), mat(TRIM))
    # Frontão triangular sobre a colunata, de frente para a rua.
    fx, fy, fz = 0.5, -d / 2 - 0.17, h + 0.045
    tri = [m.bm.verts.new(p) for p in (
        (-fx, fy, fz), (fx, fy, fz), (0, fy, fz + 0.2),
        (-fx, fy + 0.12, fz), (fx, fy + 0.12, fz), (0, fy + 0.12, fz + 0.2),
    )]
    a, b, c, a2, b2, c2 = tri
    for face in ([a, b, c], [a2, c2, b2], [a, a2, b2, b], [b, b2, c2, c], [c, c2, a2, a]):
        m.bm.faces.new(face)
    m._paint(tri, mat(TRIM))
    # Tambor e cúpula em gomos verde, amarelo e azul.
    m.cylinder((0, 0.05, h + 0.14), 0.3, 0.2, mat(TRIM), segments=16)
    dome = mathutils.Matrix.LocRotScale(
        mathutils.Vector((0, 0.05, h + 0.24)), None, mathutils.Vector((0.3, 0.3, 0.36))
    )
    made = bmesh.ops.create_uvsphere(m.bm, u_segments=16, v_segments=10, radius=1.0, matrix=dome)
    tiles = [mat("3f9a55", 0.4), mat("f2c230", 0.4), mat("2f6fc1", 0.4)]
    for t in tiles:
        m._slot(t)
    faces = {f for v in made["verts"] for f in v.link_faces}
    for f in faces:
        c = f.calc_center_median()
        if c.z < h + 0.24:
            # A metade de baixo da esfera fica dentro do tambor: some.
            f.material_index = m._slot(mat(TRIM))
            continue
        angle = math.atan2(c.y - 0.05, c.x)
        band = int((angle + math.pi) / (math.tau / 16))
        f.material_index = m._slot(tiles[band % 3])
    m.cylinder((0, 0.05, h + 0.66), 0.05, 0.1, mat(BRASS, 0.3, 0.6), segments=8)
    return m.build(col)


# --- tabuleiro ----------------------------------------------------------------------


def board_texture(size=1024):
    """Um tampo provisório, só para o render: o de verdade é desenhado na Godot."""
    img = np.zeros((size, size, 4), dtype=np.float32)
    beige = np.array(kit.hex_rgb("e4d5bb") + (1.0,), dtype=np.float32)
    img[:] = beige
    unit = size / SPAN
    groups = ["8d6748", "7fc6e8", "d96fa8", "e8913f", "d94f4f", "e8cf4f", "4fa36b", "4f6fd9"]
    line = np.array(kit.hex_rgb("241d18") + (1.0,), dtype=np.float32)
    inner0, inner1 = int(CORNER * unit), int((SPAN - CORNER) * unit)
    img[inner0:inner1, inner0:inner1] = np.array(kit.hex_rgb("cdbb9d") + (1.0,))
    for k in range(10):
        p = int((CORNER + k) * unit)
        img[:inner0, p - 1:p + 1] = line
        img[inner1:, p - 1:p + 1] = line
        img[p - 1:p + 1, :inner0] = line
        img[p - 1:p + 1, inner1:] = line
    band = int(0.3 * unit)
    for k in range(9):
        a, b = int((CORNER + k) * unit) + 2, int((CORNER + k + 1) * unit) - 2
        col = np.array(kit.hex_rgb(groups[(k * 8) // 9]) + (1.0,))
        img[inner0 - band:inner0, a:b] = col
        img[inner1:inner1 + band, a:b] = np.array(kit.hex_rgb(groups[(k * 8 + 3) // 9 % 8]) + (1.0,))
    img[inner0 - 2:inner0, :] = line
    img[inner1:inner1 + 2, :] = line
    img[:, inner0 - 2:inner0] = line
    img[:, inner1:inner1 + 2] = line
    return kit.image_from_array("tampo", img[::-1].copy())


def moldura(col, name="moldura"):
    """Só a moldura de madeira com o friso de latão, em volta de um tampo de lado
    SPAN centrado na origem. É o que vai para a Godot: lá o tampo e a caixa já
    existem."""
    m = Model(name)
    half = SPAN / 2
    rim = 0.32
    for side in range(4):
        rot = side * math.pi / 2
        c, s = math.cos(rot), math.sin(rot)
        off = half + rim / 2
        m.box((-s * off, c * off, BOARD_T / 2 + 0.03), (SPAN + rim * 2, rim, BOARD_T + 0.06), mat(WOOD, 0.55), rot_z=rot)
        off_in = half + 0.03
        m.box((-s * off_in, c * off_in, BOARD_T + 0.035), (SPAN + 0.06, 0.05, 0.03), mat(BRASS, 0.3, 0.7), rot_z=rot)
    return m.build(col, bevel=0.04)


def board(col):
    """O tabuleiro como peça de mesa: tampo, moldura de madeira chanfrada com friso
    de latão, e quatro pés de bola."""
    m = Model("tabuleiro")
    half = SPAN / 2
    rim = 0.32
    # Moldura: quatro réguas, com friso de latão por dentro.
    for side in range(4):
        rot = side * math.pi / 2
        c, s = math.cos(rot), math.sin(rot)
        off = half + rim / 2
        length = SPAN + rim * 2
        m.box((c * 0 - s * off, s * 0 + c * off, BOARD_T / 2 + 0.03),
              (length, rim, BOARD_T + 0.06), mat(WOOD, 0.55), rot_z=rot)
        off_in = half + 0.03
        m.box((-s * off_in, c * off_in, BOARD_T + 0.035), (SPAN + 0.06, 0.05, 0.03), mat(BRASS, 0.3, 0.7), rot_z=rot)
    m.box((0, 0, BOARD_T / 2 - 0.01), (SPAN, SPAN, BOARD_T - 0.02), mat(WOOD, 0.55))
    for sx in (-1, 1):
        for sy in (-1, 1):
            m.blob((sx * (half + 0.05), sy * (half + 0.05), -0.08), (0.22, 0.22, 0.14), mat(WOOD, 0.55))
    frame = m.build(col, bevel=0.04)
    # O tampo impresso por cima, com a textura provisória.
    top_mat = kit.material("tampo", image=board_texture(), roughness=0.8)
    bpy.ops.mesh.primitive_plane_add(size=SPAN, location=(0, 0, BOARD_T))
    top = bpy.context.active_object
    top.name = "tampo"
    kit.link(top, col)
    top.data.materials.append(top_mat)
    return frame, top


def calcadao_texture(size=1024, waves=18):
    """Pedra portuguesa em ondas pretas e brancas, como o calçadão de Copacabana."""
    y, x = np.mgrid[0:size, 0:size] / size
    phase = (y * waves + 0.25 * np.sin(x * math.tau * 3)) % 1.0
    dark = phase < 0.5
    img = np.ones((size, size, 4), dtype=np.float32)
    img[..., :3] = np.where(dark[..., None], kit.hex_rgb("4d463f"), kit.hex_rgb("e3dccd"))
    return kit.image_from_array("calcadao", img)


def calcadao(col, inner, width):
    """Faixa de calçadão em volta do tabuleiro: quatro tiras com a mesma textura."""
    material = kit.material("calcadao", image=calcadao_texture(), roughness=0.85)
    for side in range(4):
        rot = side * math.pi / 2
        off = inner + width / 2
        length = inner * 2 + width * 2
        bpy.ops.mesh.primitive_plane_add(size=1, location=(-math.sin(rot) * off, math.cos(rot) * off, 0.01))
        strip = bpy.context.active_object
        strip.name = f"calcadao_{side}"
        strip.scale = (length, width, 1)
        strip.rotation_euler = (0, 0, rot)
        kit.link(strip, col)
        strip.data.materials.append(material)
        # As ondas correm ao longo da tira: repete a textura no comprimento.
        for loop in strip.data.uv_layers.active.data:
            loop.uv = (loop.uv[0] * length / width / 2, loop.uv[1])


def casa(col, name):
    """A casa do jogo: paredes verdes, telhado mais escuro, porta e janela."""
    m = Model(name)
    w, d, h = 0.22, 0.24, 0.2
    m.box((0, 0, h / 2), (w, d, h), mat(HOUSE_GREEN, 0.5))
    m.gable((0, 0, h), w, d, 0.13, mat("4f8a52", 0.5), overhang=0.015)
    m.box((-0.045, -d / 2 - 0.004, 0.06), (0.05, 0.012, 0.1), mat(TRIM))
    m.box((0.05, -d / 2 - 0.004, 0.12), (0.05, 0.012, 0.05), mat(TRIM))
    m.box((0.06, 0.05, h + 0.1), (0.035, 0.035, 0.09), mat("4f8a52", 0.5))
    return m.build(col, bevel=0.008)


def hotel(col, name):
    """O hotel: vermelho, dois andares de janelas, telhado e um letreiro H."""
    m = Model(name)
    w, d, h = 0.62, 0.24, 0.4
    m.box((0, 0, h / 2), (w, d, h), mat(HOTEL_RED, 0.5))
    m.gable((0, 0, h), w, d, 0.13, mat("a83a30", 0.5), overhang=0.015)
    for z in (0.17, 0.3):
        for i in range(5):
            x = -0.22 + i * 0.11
            m.box((x, -d / 2 - 0.004, z), (0.06, 0.012, 0.07), mat("f3e6c4", 0.4))
    m.box((0, -d / 2 - 0.004, 0.05), (0.1, 0.012, 0.1), mat(DARK))
    m.box((0, -d / 2 - 0.02, h + 0.12), (0.12, 0.02, 0.14), mat(BRASS, 0.3, 0.6))
    obj = m.build(col, bevel=0.008)
    sign = text(col, "H", (0, -d / 2 - 0.032, h + 0.115), 0.12, mat(HOTEL_RED, 0.5), extrude=0.004)
    sign.parent = obj
    return obj


# --- exportação para a Godot ------------------------------------------------------------

OUT = os.path.join(kit.ROOT, "assets", "metropole")


def bake_and_export(obj, path, bevel=True):
    """Uma malha só, com a cor de cada material gravada nos vértices e um material
    branco. Na Godot cada modelo vira um `MultiMesh` de uma superfície só: um draw
    call por modelo, por mais cores que ele tenha.

    `bevel=False` tira o chanfro antes de aplicar. Os prédios da cidade são
    centenas na tela, e o chanfro em cada janelinha triplicava os triângulos: a
    cidade passou de 580 mil triângulos por quadro e pesou no celular. De longe a
    quina chanfrada não aparece."""
    if not bevel:
        for mod in list(obj.modifiers):
            if mod.type == "BEVEL":
                obj.modifiers.remove(mod)
    bpy.ops.object.select_all(action="DESELECT")
    # O texto (letreiros) vira malha e entra no modelo.
    for child in list(obj.children):
        if child.type == "FONT":
            bpy.context.view_layer.objects.active = child
            child.select_set(True)
            bpy.ops.object.convert(target="MESH")
            child.select_set(False)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    for child in obj.children:
        child.select_set(True)
    if obj.children:
        bpy.ops.object.join()
    # Aplica o chanfro.
    bpy.ops.object.convert(target="MESH")
    obj.location = (0, 0, 0)
    obj.rotation_euler = (0, 0, 0)
    me = obj.data
    colors = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for poly in me.polygons:
        slot = me.materials[poly.material_index] if me.materials else None
        rgba = (1, 1, 1, 1)
        if slot is not None and slot.node_tree:
            rgba = tuple(slot.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value)
        for li in poly.loop_indices:
            colors.data[li].color = rgba
    me.color_attributes.active_color = colors
    me.materials.clear()
    me.materials.append(_white())
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    options = dict(filepath=path, export_format="GLB", use_selection=True, export_apply=True, export_yup=True)
    for key, value in (("export_vertex_color", "ACTIVE"), ("export_colors", True)):
        try:
            bpy.ops.export_scene.gltf(**options, **{key: value})
            return
        except TypeError:
            continue
    bpy.ops.export_scene.gltf(**options)


_white_mat = []


def _white():
    if not _white_mat:
        _white_mat.append(kit.material("kit", colour=(1, 1, 1), roughness=0.7))
    return _white_mat[0]


def export_kit(scene):
    os.makedirs(OUT, exist_ok=True)
    col = kit.new_collection("export")
    makers = {
        "casario_0": lambda n: casario(col, n, ["e0a46a", "6fa8c2", "e889a6"], seed=1),
        "casario_1": lambda n: casario(col, n, ["b5c46e", "f0e6d2", "d4735a"], seed=2),
        "casario_2": lambda n: casario(col, n, ["a68ac2", "e6c25a", "7fbfa0"], seed=3),
        "predio_0": lambda n: predio(col, n, "e6c25a", floors=5),
        "predio_1": lambda n: predio(col, n, "a68ac2", floors=7),
        "predio_2": lambda n: predio(col, n, "e889a6", floors=6),
        "predio_3": lambda n: predio(col, n, "7fbfa0", floors=8),
        "boteco": lambda n: boteco(col, n),
        "torre_0": lambda n: torre(col, n),
        "torre_1": lambda n: torre(col, n, glass="3d6b5a"),
        "palmeira": lambda n: palmeira(col, n),
        "ipe_amarelo": lambda n: ipe(col, n, IPE_YELLOW),
        "ipe_roxo": lambda n: ipe(col, n, IPE_PINK, seed=5),
        "coreto": lambda n: coreto(col, n),
        "morro": lambda n: morro(col, n),
        "elevador": lambda n: elevador(col, n),
        "teatro": lambda n: teatro(col, n),
        "casa": lambda n: casa(col, n),
        "hotel": lambda n: hotel(col, n),
        "moldura": lambda n: moldura(col, n),
    }
    for name, make in makers.items():
        # Só as peças vistas de perto e uma vez só ficam chanfradas.
        beveled = name in ("casa", "hotel", "moldura", "morro", "elevador", "teatro")
        bake_and_export(make(name), os.path.join(OUT, name + ".glb"), bevel=beveled)
    kit.save_png(calcadao_texture(512), os.path.join(OUT, "calcadao.png"))
    col.hide_render = True


# --- cena e renders ------------------------------------------------------------------


def ground(col, size, sidewalks=()):
    bpy.ops.mesh.primitive_plane_add(size=size, location=(0, 0, -0.001))
    g = bpy.context.active_object
    g.name = "chao"
    kit.link(g, col)
    g.data.materials.append(mat(ASPHALT, 0.95))
    for (x, y, w, d) in sidewalks:
        bpy.ops.mesh.primitive_cube_add(size=1, location=(x, y, 0.025))
        s = bpy.context.active_object
        s.scale = (w, d, 0.05)
        kit.link(s, col)
        s.data.materials.append(mat(SIDEWALK, 0.9))


def place(obj, x, y, rot_deg=0.0):
    obj.location = (x, y, obj.location.z)
    obj.rotation_euler = (0, 0, math.radians(rot_deg))


def setup_light(scene):
    engines = {e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items}
    scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in engines else "BLENDER_EEVEE"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    world = bpy.data.worlds.new("ceu")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.32, 0.36, 0.5, 1)
    bg.inputs["Strength"].default_value = 0.55
    scene.world = world
    sun = bpy.data.lights.new("sol", "SUN")
    sun.energy = 3.4
    sun.angle = math.radians(6)
    sun.color = (1.0, 0.95, 0.86)
    obj = bpy.data.objects.new("sol", sun)
    obj.rotation_euler = (math.radians(48), math.radians(8), math.radians(-38))
    scene.collection.objects.link(obj)


def hide_all_but(cols, keep):
    for c in cols:
        c.hide_render = c is not keep


def main():
    scene = kit.reset()
    setup_light(scene)
    os.makedirs(RENDERS, exist_ok=True)

    # 1. O kit da cidade, em fila.
    c_kit = kit.new_collection("kit_cidade")
    ground(c_kit, 14, [(0, 0, 9.5, 2.4)])
    row = [
        casario(c_kit, "casario_a", ["e0a46a", "6fa8c2", "e889a6"], seed=1),
        casario(c_kit, "casario_b", ["b5c46e", "f0e6d2", "d4735a"], seed=2),
        predio(c_kit, "predio_a", "e6c25a"),
        predio(c_kit, "predio_b", "a68ac2", floors=8),
        boteco(c_kit, "boteco"),
        torre(c_kit, "torre"),
    ]
    xs = [-3.7, -2.3, -0.9, 0.2, 1.4, 2.8]
    for obj, x in zip(row, xs):
        place(obj, x, 0.3)
    for x, f in ((-3.0, ipe), (-1.6, palmeira), (0.8, ipe), (2.1, palmeira), (3.8, ipe)):
        t = f(c_kit, f"arvore_{x}") if f is palmeira else f(c_kit, f"arvore_{x}", IPE_PINK if x > 0 else IPE_YELLOW)
        place(t, x, -0.75)

    # 2. Os marcos.
    c_marcos = kit.new_collection("marcos")
    ground(c_marcos, 14, [(0, 0, 8, 3)])
    place(morro(c_marcos, "morro_rio"), -2.6, 0.2)
    place(elevador(c_marcos, "elevador_salvador"), 0.1, 0.2)
    place(teatro(c_marcos, "teatro_manaus"), 2.6, 0.1)

    # 3. As peças do tabuleiro, de perto, sobre uma faixa de casas.
    c_pecas = kit.new_collection("pecas")
    ground(c_pecas, 6, [(0, 0, 2.6, 0.9)])
    for i, x in enumerate((-0.9, -0.62, -0.34)):
        place(casa(c_pecas, f"casa_{i}"), x, 0, 0)
    place(hotel(c_pecas, "hotel"), 0.55, 0, 0)

    # 4. O diorama: tabuleiro com moldura no meio da cidade.
    c_dio = kit.new_collection("diorama")
    ground(c_dio, 60)
    frame, top = board(c_dio)
    calcadao(c_dio, SPAN / 2 + 0.32, 1.1)
    rnd = random.Random(1985)
    makers = [
        lambda n: casario(c_dio, n, rnd.sample(FACADES, 3), seed=rnd.randint(0, 99)),
        lambda n: predio(c_dio, n, rnd.choice(FACADES), floors=rnd.randint(4, 8)),
        lambda n: boteco(c_dio, n),
        lambda n: torre(c_dio, n),
        lambda n: ipe(c_dio, n, rnd.choice([IPE_YELLOW, IPE_PINK]), seed=rnd.randint(0, 99)),
        lambda n: palmeira(c_dio, n, seed=rnd.randint(0, 99)),
    ]
    half = SPAN / 2 + 0.32
    lot = 1.9
    landmarks = {(1, 1): morro, (-1, 1): elevador, (1, -1): teatro}
    for gx in range(-6, 7):
        for gy in range(-6, 7):
            x, y = gx * lot, gy * lot
            reach = max(abs(x), abs(y))
            if reach < half + 1.0 or reach > 11.5:
                continue
            key = (int(math.copysign(1, gx)), int(math.copysign(1, gy)))
            if abs(gx) == 5 and abs(gy) == 5 and key in landmarks:
                place(landmarks.pop(key)(c_dio, f"marco_{gx}_{gy}"), x, y, rnd.choice([0, 90, 180, 270]))
                continue
            park = rnd.random() < 0.15
            bpy.ops.mesh.primitive_cube_add(size=1, location=(x, y, 0.025))
            s = bpy.context.active_object
            s.scale = (lot - 0.35, lot - 0.35, 0.05)
            kit.link(s, c_dio)
            s.data.materials.append(mat(PARK_GRASS if park else SIDEWALK, 0.9))
            if park:
                # Praça: árvores e um coreto no meio.
                for k in range(3):
                    tree = (ipe if k % 2 == 0 else palmeira)(c_dio, f"praca_{gx}_{gy}_{k}")
                    a = k * math.tau / 3 + rnd.random()
                    place(tree, x + math.cos(a) * 0.55, y + math.sin(a) * 0.55)
                place(coreto(c_dio, f"coreto_{gx}_{gy}"), x, y)
                continue
            # Mais alto quanto mais longe: perto do tabuleiro só casario e boteco.
            pool = makers[:3] + makers[4:] if reach < half + 3 else makers
            # A frente (-Y) de cada prédio encara o tabuleiro.
            face = round(math.degrees(math.atan2(-x, y)) / 90) * 90
            obj = rnd.choice(pool)(f"lote_{gx}_{gy}")
            place(obj, x, y, face)

    cols = [c_kit, c_marcos, c_pecas, c_dio]
    shots = [
        (c_kit, "1_kit_cidade", (0.0, -9.0, 4.6), (0.0, 0.0, 0.7), 38, 1600, 700),
        (c_marcos, "2_marcos", (0.0, -8.2, 3.8), (0.0, 0.0, 0.9), 40, 1600, 800),
        (c_pecas, "3_pecas", (0.4, -2.1, 1.0), (0.0, 0.0, 0.15), 50, 1200, 700),
        (c_dio, "4_diorama", (0.0, -17.0, 13.0), (0.0, -1.5, 0.0), 32, 1600, 900),
    ]
    for col, name, loc, target, lens, w, h in shots:
        hide_all_but(cols, col)
        cam = kit.camera(scene, "cam_" + name, loc, target, lens)
        kit.render(scene, cam, os.path.join(RENDERS, name + ".png"), w, h)
    for c in cols:
        c.hide_render = False
    export_kit(scene)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "metropole.blend"))
    print("PRONTO", RENDERS)


main()
