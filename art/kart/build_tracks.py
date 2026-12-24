"""Gera as pistas do kart do Cascapp: três curtas (ruas da Metrópole, orla e salão
gigante) e três grandes (serra, parque à noite e vila nevada, por ora no cinza: só
asfalto, mureta e uns blocos para sentir a velocidade).

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python art/kart/build_tracks.py
    ... build_tracks.py -- orla            só uma pista
    ... build_tracks.py -- --layout        só confere o traçado e não grava nada

Planos "2026-12-06 - Cascapp kart com os avatares" (Fase 4) e "2026-12-24 - Cascapp
kart campeonato, peças e itens" (Fases 1 e 2) no vault. Saídas:
- art/kart/renders/pista_<nome>.png   a folha: o traçado visto de cima e três
  pontos na câmera do jogo;
- assets/kart/tracks/<nome>.glb       `road*` e `wall*` têm colisão (`road_ghost`
  só colisão, sem desenho: ali quem aparece é o tampo do tabuleiro); `scenery_*`
  é o cenário, em blocos de CHUNK m para a câmera descartar o que não vê;
  `detail_*` e `simple_*` são os mesmos prédios, inteiros e só com as faces
  grandes: a Godot troca um pelo outro com a distância;
- assets/kart/tracks/<nome>.json      a linha central (eixos da Godot), a largura, as
  voltas da corrida e o céu.

O traçado é uma volta de retas ligadas por arcos (vértice e raio), amostrada a
cada STEP m; a altura vem de pontos-chave ao longo da volta. A cor vai nos
vértices, com um material só, como no kit da Metrópole. Metros, chão em z 0,
largada para +y.
"""

import functools
import json
import math
import os
import random
import sys

import bmesh
import bpy
import mathutils
import numpy as np
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.dont_write_bytecode = True
for folder in ("pool", "avatar", "bowling", "kart"):
    sys.path.insert(0, os.path.join(ROOT, "art", folder))
import build_pool as kit  # noqa: E402  só as funções
import build_avatar as av  # noqa: E402
import build_bowling as bowling  # noqa: E402
import build_kart as bk  # noqa: E402

RENDERS = os.path.join(HERE, "renders")
ASSETS = os.path.join(ROOT, "assets", "kart", "tracks")
CITY = os.path.join(ROOT, "assets", "metropole")
FONT = os.path.join(ROOT, "assets", "fonts", "Fredoka-Variable.ttf")
V = mathutils.Vector

WALL_H = 0.9
WALL_T = 0.5
STEP = 2.5
CHUNK = 60.0
BLOCK = 30.0  # os prédios, que mudam de versão com a distância


def set_width(half):
    """A largura muda de pista para pista: `HALF` é a metade dela, `EDGE` vai até o lado
    de fora da mureta e `LANES` são as faixas do asfalto, de lado a lado (zebra, linha,
    pista, eixo, pista, linha, zebra)."""
    global HALF, EDGE, LANES
    HALF, EDGE = half, half + WALL_T
    LANES = [-HALF, 0.6 - HALF, 0.8 - HALF, -0.1, 0.1, HALF - 0.8, HALF - 0.6, HALF]


set_width(5.0)


def rgb(code):
    """Cor em hexadecimal para linear, que é o que o vértice guarda."""
    return tuple(kit.srgb_to_linear(c) for c in kit.hex_rgb(code))


# --- malha --------------------------------------------------------------------

class Soup:
    """Faces soltas com uma cor por face."""

    def __init__(self):
        self.verts, self.faces, self.colors = [], [], []

    def poly(self, points, color):
        base = len(self.verts)
        self.verts.extend(tuple(p) for p in points)
        self.faces.append(tuple(range(base, base + len(points))))
        self.colors.append(rgb(color) if isinstance(color, str) else color)

    def add(self, shape, at=(0, 0, 0), turn=0.0, scale=1.0, tint=None):
        """Um modelo pronto (verts, faces, cores) no lugar. `tint` troca as cores
        nomeadas: {cor do modelo: cor nova}."""
        verts, faces, colors = shape
        c, s = math.cos(turn), math.sin(turn)
        base = len(self.verts)
        for x, y, z in verts:
            x, y, z = x * scale, y * scale, z * scale
            self.verts.append((at[0] + c * x - s * y, at[1] + s * x + c * y, at[2] + z))
        self.faces.extend(tuple(base + i for i in f) for f in faces)
        for color in colors:
            color = tint.get(color, color) if tint else color
            self.colors.append(rgb(color) if isinstance(color, str) else color)

    def shape(self):
        return self.verts, self.faces, self.colors

    def tris(self):
        return sum(len(f) - 2 for f in self.faces)


def to_object(name, soup, material):
    me = bpy.data.meshes.new(name)
    me.from_pydata(soup.verts, [], soup.faces)
    layer = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    values = [(*color, 1.0) for face, color in zip(soup.faces, soup.colors) for _ in face]
    layer.data.foreach_set("color", np.array(values, dtype=np.float32).ravel())
    me.materials.append(material)
    me.update()
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def vertex_material():
    mat = kit.material("track", colour=(1, 1, 1), roughness=0.9)
    node = mat.node_tree.nodes.new("ShaderNodeVertexColor")
    node.layer_name = "Col"
    mat.node_tree.links.new(node.outputs["Color"], mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    return mat


def box(soup, lo, hi, color, top=None):
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    p = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    for i in range(4):
        a, b = p[i], p[(i + 1) % 4]
        soup.poly([(*a, z0), (*b, z0), (*b, z1), (*a, z1)], color)
    soup.poly([(*q, z1) for q in p], top or color)


def lathe(soup, profile, color, n=10, at=(0, 0, 0)):
    """Torno: `profile` é [(raio, z, cor opcional)], de baixo para cima."""
    ring = lambda r, z: [(at[0] + r * math.cos(math.tau * k / n), at[1] + r * math.sin(math.tau * k / n), at[2] + z)  # noqa: E731
                         for k in range(n)]
    for (r0, z0, *_), (r1, z1, *c) in zip(profile, profile[1:]):
        a, b = ring(r0, z0), ring(r1, z1)
        shade = c[0] if c else color
        for k in range(n):
            j = (k + 1) % n
            if r1 < 1e-4:
                soup.poly([a[k], a[j], b[k]], shade)
            elif r0 < 1e-4:
                soup.poly([a[k], b[j], b[k]], shade)
            else:
                soup.poly([a[k], a[j], b[j], b[k]], shade)
    r, z, *c = profile[-1]
    if r > 1e-4:
        soup.poly(ring(r, z), c[0] if c else color)


def beam(soup, a, b, r, color, n=5):
    """Barra de `a` a `b`, sem tampas."""
    a, b = V(a), V(b)
    d = (b - a).normalized()
    u = d.orthogonal().normalized()
    w = d.cross(u)
    ring = lambda p: [p + (u * math.cos(math.tau * k / n) + w * math.sin(math.tau * k / n)) * r for k in range(n)]  # noqa: E731
    ra, rb = ring(a), ring(b)
    for k in range(n):
        j = (k + 1) % n
        soup.poly([ra[k], ra[j], rb[j], rb[k]], color)


_texts = {}


def text(soup, body, at, u, v, size, color):
    """Texto plano centrado em `at`, com a linha ao longo de `u` e a altura em `v`."""
    if body not in _texts:
        curve = bpy.data.curves.new("txt", "FONT")
        curve.body, curve.size, curve.resolution_u = body, 1.0, 1
        curve.align_x = curve.align_y = "CENTER"
        curve.font = bpy.data.fonts.load(FONT, check_existing=True)
        curve.offset = 0.025  # a fonte variável abre no peso mais fino
        obj = bpy.data.objects.new("txt", curve)
        bpy.context.scene.collection.objects.link(obj)
        me = bpy.data.meshes.new_from_object(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        _texts[body] = ([tuple(p.co) for p in me.vertices], [tuple(f.vertices) for f in me.polygons])
        bpy.data.objects.remove(obj)
    verts, faces = _texts[body]
    at, u, v = V(at), V(u), V(v)
    for face in faces:
        soup.poly([at + u * verts[i][0] * size + v * verts[i][1] * size for i in face], color)


_city = {}


def seen(verts, faces):
    """As faces que se veem de fora, também de baixo (sacada, toldo): o kit é feito de caixas
    encaixadas, e boa parte das faces fica enterrada na parede ou no chão."""
    tree = BVHTree.FromPolygons(verts, faces)
    golden = math.pi * (3 - math.sqrt(5))
    rays = [V((math.cos(golden * k) * math.sqrt(1 - z * z), math.sin(golden * k) * math.sqrt(1 - z * z), z))
            for k, z in ((k, -0.55 + 1.5 * k / 63) for k in range(64))]
    out = []
    for face in faces:
        pts = [V(verts[i]) for i in face]
        normal = mathutils.geometry.normal(pts)
        spots = [sum(pts, V()) / len(pts)]
        if normal.z < -0.9 and spots[0].z < 0.01:
            out.append(False)  # a base, no chão
            continue
        spots += [p.lerp(spots[0], 0.15) for p in pts]
        out.append(any(ray.dot(normal) > 0.05 and tree.ray_cast(p + normal * 1e-3, ray)[0] is None for p in spots for ray in rays))
    return out


def covered(verts, faces, colors):
    """As faces atrás de outra maior, de outra cor e no mesmo plano (a parede lateral
    do casario): na Godot as duas brigam pelo mesmo pixel."""
    items = []
    for face, color in zip(faces, colors):
        p = np.array([verts[i] for i in face])
        n = sum(np.cross(b - p[0], c - p[0]) for b, c in zip(p[1:], p[2:]))
        area = np.linalg.norm(n) / 2
        items.append((n / max(2 * area, 1e-12), area, p.min(0), p.max(0), p[0], color))
    return [any(area < a and color != c and n @ m > 0.999 and abs((q - p) @ n) < 1e-3 and (lo >= l - 0.002).all() and (hi <= h + 0.002).all()
                for m, a, l, h, q, c in items) for n, area, lo, hi, p, color in items]


def city(name):
    """Um modelo do kit da Metrópole, do `.glb` já pintado (frente para -y)."""
    if name in LIGHT:
        _city.setdefault(name, made(*LIGHT[name]))
    if name not in _city:
        known = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(CITY, name + ".glb"))
        loaded = [o for o in bpy.data.objects if o not in known]
        obj = next(o for o in loaded if o.type == "MESH")
        me = obj.data
        color = me.color_attributes[0]
        verts = [tuple(obj.matrix_world @ p.co) for p in me.vertices]
        faces = [tuple(f.vertices) for f in me.polygons]
        pick = (lambda f: f.loop_start) if color.domain == "CORNER" else (lambda f: f.vertices[0])
        colors = [tuple(color.data[pick(f)].color)[:3] for f in me.polygons]
        keep = [a and not b for a, b in zip(seen(verts, faces), covered(verts, faces, colors))]
        for k, face in enumerate(faces):
            # As beiradas finas (topo de janela, ponta de laje) somem de longe.
            pts = [V(verts[i]) for i in face]
            area = sum((b - pts[0]).cross(c - pts[0]).length / 2 for b, c in zip(pts[1:], pts[2:]))
            keep[k] = keep[k] and area > 0.002 / (1 if len(face) > 3 else 2)
            # O boteco troca as mesas e o letreiro em relevo (400 triângulos) por um plano.
            if name == "boteco":
                y, z = (sum(p[a] for p in pts) / len(pts) for a in (1, 2))
                keep[k] = keep[k] and y > -0.55 and not (z > 0.45 and max((p - pts[0]).length for p in pts) < 0.12)
        faces, colors = ([v for v, k in zip(values, keep) if k] for values in (faces, colors))
        _city[name] = (verts, faces, colors)
        if name == "boteco":
            sign = Soup()
            sign.add(_city[name])
            text(sign, "BAR", (0, -0.28, 0.51), (1, 0, 0), (0, 0, 1), 0.13, "f7f1e3")
            _city[name] = sign.shape()
        for o in loaded:
            bpy.data.objects.remove(o)
    return _city[name]


BUILDINGS = ("casario_0", "casario_1", "casario_2", "boteco", "predio_0", "predio_1", "predio_2", "predio_3", "torre_0", "torre_1")


@functools.cache
def simple(name):
    """O prédio visto de longe: só as faces grandes, com um terço dos triângulos."""
    verts, faces, colors = city(name)
    big = []
    for face in faces:
        pts = [V(verts[i]) for i in face]
        big.append(sum(((b - pts[0]).cross(c - pts[0]) for b, c in zip(pts[1:], pts[2:])), V()).length / 2 > 0.02)
    return (verts, *([v for v, k in zip(values, big) if k] for values in (faces, colors)))


# --- o traçado ----------------------------------------------------------------

class Track:
    """A linha central amostrada: `p` (n, 3), `t` (direção no chão), `r` (a direita
    de quem corre) e `bend` (curvatura, positiva para a direita)."""

    def __init__(self, corners, start, heights):
        pts, marks = [], []
        n = len(corners)
        fillets = []
        for i in range(n):
            a, b, c = (np.array(corners[(i + k) % n][:2], float) for k in (-1, 0, 1))
            radius = corners[i][2]
            u, w = (b - a) / np.linalg.norm(b - a), (c - b) / np.linalg.norm(c - b)
            turn = math.atan2(u[0] * w[1] - u[1] * w[0], u @ w)
            cut = radius * math.tan(abs(turn) / 2)
            left = np.array([-u[1], u[0]]) * math.copysign(1, turn)
            centre = b - u * cut + left * radius
            arc = []
            steps = max(4, int(abs(turn) * radius / 0.5))
            for k in range(steps + 1):
                ang = turn * k / steps
                d = (b - u * cut) - centre
                arc.append(centre + np.array([d[0] * math.cos(ang) - d[1] * math.sin(ang),
                                              d[0] * math.sin(ang) + d[1] * math.cos(ang)]))
            fillets.append((arc, cut, np.linalg.norm(b - a)))
        for i in range(n):
            length = fillets[i][2]
            assert fillets[i][1] + fillets[i - 1][1] < length, "arcos se atropelam antes do vértice %d" % i
        first = fillets[0][0][-1]
        head = np.array(corners[1][:2], float) - first
        begin = first + head / np.linalg.norm(head) * start
        pts.append(begin)
        for i in list(range(1, n)) + [0]:
            marks.append((i, len(pts), len(pts) + len(fillets[i][0])))
            pts.extend(fillets[i][0])
        pts.append(begin)
        pts = np.array(pts)
        acc = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))])
        self.length = acc[-1]
        # Onde (m desde a largada) fica o meio de cada curva.
        self.mark = {i: (acc[a] + acc[b - 1]) / 2 for i, a, b in marks}
        self.n = round(self.length / STEP)
        s = np.arange(self.n) * self.length / self.n
        xy = np.stack([np.interp(s, acc, pts[:, k]) for k in (0, 1)], axis=1)
        self.s = s
        self.p = np.column_stack([xy, [self._height(heights(self.mark, self.length), x) for x in s]])
        d = np.roll(xy, -1, axis=0) - np.roll(xy, 1, axis=0)
        self.t = d / np.linalg.norm(d, axis=1)[:, None]
        self.r = np.column_stack([self.t[:, 1], -self.t[:, 0]])
        ang = np.unwrap(np.arctan2(self.t[:, 1], self.t[:, 0]))
        self.bend = -(np.roll(ang, -1) - np.roll(ang, 1))
        self.bend = (self.bend + math.pi) % math.tau - math.pi
        self.bend /= 2 * self.length / self.n
        self.bridge = np.zeros(self.n, bool)

    def _height(self, keys, s):
        keys = sorted(keys)
        keys = [(keys[-1][0] - self.length, keys[-1][1])] + keys + [(keys[0][0] + self.length, keys[0][1])]
        for (a, za), (b, zb) in zip(keys, keys[1:]):
            if a <= s <= b:
                f = (s - a) / max(b - a, 1e-6)
                return za + (zb - za) * f * f * (3 - 2 * f)
        return 0.0

    def index(self, s):
        return int(round(s / self.length * self.n)) % self.n

    def at(self, s, side=0.0, up=0.0):
        """O ponto a `side` m para a direita da linha central."""
        i = self.index(s)
        return V((*(self.p[i, :2] + self.r[i] * side), self.p[i, 2] + up))

    def distance(self, x, y):
        return float(np.min(np.hypot(self.p[:, 0] - x, self.p[:, 1] - y)))

    def between(self, i, a, b):
        """Se a amostra `i` está entre `a` e `b` m (dando a volta na largada)."""
        s = self.s[i]
        a, b = a % self.length, b % self.length
        return a <= s <= b if a <= b else s >= a or s <= b

    def corners(self):
        """As curvas para as setas: [(amostras, lado de fora)]."""
        out, run = [], []
        for i in range(self.n):
            if abs(self.bend[i]) > 1 / 24:
                if run and np.sign(self.bend[run[-1]]) != np.sign(self.bend[i]):
                    out.append(run)
                    run = []
                run.append(i)
            elif run:
                out.append(run)
                run = []
        return [(c, -int(np.sign(self.bend[c[len(c) // 2]]))) for c in out + ([run] if run else []) if len(c) >= 6]

    def check(self, name):
        """Fechada, sem cruzar e com folga entre trechos vizinhos. Devolve os erros."""
        errors = []
        closing = np.linalg.norm(self.p[0] - self.p[-1])
        if closing > STEP * 1.2:
            errors.append("não fecha (%.1f m)" % closing)
        gap = math.inf
        for i in range(self.n):
            along = np.abs(self.s - self.s[i])
            along = np.minimum(along, self.length - along)
            far = along > 40
            d = np.hypot(self.p[:, 0] - self.p[i, 0], self.p[:, 1] - self.p[i, 1])[far]
            gap = min(gap, d.min())
        if gap < 2 * EDGE + 1:
            errors.append("trechos a %.1f m um do outro" % gap)
        radius = 1 / np.abs(self.bend).max()
        if radius < 10:
            errors.append("curva de raio %.1f m" % radius)
        slope = np.abs(np.diff(self.p[:, 2], append=self.p[0, 2])) / (self.length / self.n)
        if slope.max() > 0.18:
            errors.append("rampa de %.0f%%" % (slope.max() * 100))
        straight = best = 0
        for b in np.concatenate([self.bend, self.bend]):
            straight = straight + 1 if abs(b) < 1e-3 else 0
            best = max(best, straight)
        print("%s: %.0f m, %d curvas para drift, maior reta %.0f m, raio mínimo %.1f m, rampa máxima %.0f%%, "
              "altura de %.1f a %.1f m, trechos a no mínimo %.0f m: %s"
              % (name, self.length, len(self.corners()), best * STEP, radius, slope.max() * 100,
                 self.p[:, 2].min(), self.p[:, 2].max(), gap, "; ".join(errors) or "ok"))
        return errors


# --- a pista ------------------------------------------------------------------

class World:
    def __init__(self, track, seed):
        self.track = track
        self.road, self.ghost, self.wall, self.scenery = Soup(), Soup(), Soup(), Soup()
        self.rnd = random.Random(seed)
        self.boxes = []
        self.blocks = {}  # {bloco: (prédios inteiros, prédios simples)}

    # O chão embaixo de um ponto: a média dos trechos perto, os de mais perto valendo mais.
    def land(self, x, y):
        tr = self.track
        keep = ~tr.bridge
        d2 = (tr.p[keep, 0] - x) ** 2 + (tr.p[keep, 1] - y) ** 2 + 1.0
        w = 1 / d2 ** 2
        return float((w * tr.p[keep, 2]).sum() / w.sum())

    ground = land

    def surface(self, paint, ghost=lambda i: False):
        """O asfalto: `paint(i, faixa)` dá a cor de cada faixa em cada fatia."""
        tr = self.track
        for i in range(tr.n):
            j = (i + 1) % tr.n
            if ghost(i):
                self.ghost.poly([self.edge(i, -HALF), self.edge(i, HALF), self.edge(j, HALF), self.edge(j, -HALF)], "ffffff")
                for a, b, lane in ((LANES[0], LANES[1], 0), (LANES[6], LANES[7], 6)):
                    up = 0.02
                    self.scenery.poly([self.edge(i, a, up), self.edge(i, b, up), self.edge(j, b, up), self.edge(j, a, up)],
                                      paint(i, lane))
                continue
            for lane, (a, b) in enumerate(zip(LANES, LANES[1:])):
                self.road.poly([self.edge(i, a), self.edge(i, b), self.edge(j, b), self.edge(j, a)], paint(i, lane))

    def edge(self, i, side, up=0.0):
        tr = self.track
        i %= tr.n
        return (tr.p[i, 0] + tr.r[i, 0] * side, tr.p[i, 1] + tr.r[i, 1] * side, tr.p[i, 2] + up)

    def walls(self, paint, skirt):
        """A mureta: face de dentro, topo e a de fora, que desce `skirt(i)` faixas
        [(fundo, cor)] abaixo da pista."""
        for i in range(self.track.n):
            for s in (-1, 1):
                face, top = paint(i, s)
                a, b = s * HALF, s * EDGE
                q = lambda x0, z0, x1, z1: [self.edge(i, x0, z0), self.edge(i + 1, x0, z0),  # noqa: E731
                                            self.edge(i + 1, x1, z1), self.edge(i, x1, z1)]
                self.wall.poly(q(a, 0, a, WALL_H), face)
                self.wall.poly(q(a, WALL_H, b, WALL_H), top)
                self.wall.poly(q(b, WALL_H, b, 0), face)
                z = 0.0
                for deep, color in skirt(i):
                    self.scenery.poly(q(b, z, b, deep), color)
                    z = deep

    def walk(self, i, s, width, colors, drop=1.6, z=0.12):
        """Uma fatia de calçada do lado `s`: faixas de mesma largura e a queda por fora."""
        for k, color in enumerate(colors):
            a, b = (s * (EDGE + width * f / len(colors)) for f in (k, k + 1))
            self.scenery.poly([self.edge(i, a, z), self.edge(i + 1, a, z), self.edge(i + 1, b, z), self.edge(i, b, z)], color)
        out = s * (EDGE + width)
        self.scenery.poly([self.edge(i, out, z), self.edge(i + 1, out, z), self.edge(i + 1, out, -drop), self.edge(i, out, -drop)],
                          colors[-1])

    def waves(self, i0, i1, s, width):
        """Calçadão de pedra portuguesa: três ondas pretas numa faixa clara.
        Fica quase na altura da mureta, senão ela o esconde de quem corre."""
        tr = self.track
        for i in range(i0, i1):
            self.walk(i, s, width, ["e3dccd"], z=0.78)
            for part in range(3):
                f0, f1 = part / 3, (part + 1) / 3
                for w in range(3):
                    corners = []
                    for f in (f0, f1):
                        base = np.array(self.edge(i, 0)) * (1 - f) + np.array(self.edge(i + 1, 0)) * f
                        r = tr.r[i % tr.n] * (1 - f) + tr.r[(i + 1) % tr.n] * f
                        mid = EDGE + width * (w + 0.5) / 3 + math.sin((i + f) * STEP * math.tau / 7.5) * width * 0.07
                        for off in (-width * 0.075, width * 0.075):
                            corners.append((base[0] + r[0] * s * (mid + off), base[1] + r[1] * s * (mid + off), base[2] + 0.8))
                    self.scenery.poly([corners[0], corners[1], corners[3], corners[2]], "4d463f")

    def terrain(self, color, cell=8.0, sink=0.6, reach=10.5, far=(30, 70, 160, 320)):
        """O chão em grade, que segue a pista e afunda embaixo dela."""
        tr = self.track
        axes = []
        for k in (0, 1):
            lo, hi = tr.p[:, k].min() - 40, tr.p[:, k].max() + 40
            mid = np.linspace(lo, hi, int((hi - lo) / cell) + 1)
            axes.append(np.concatenate([[lo - f for f in reversed(far)], mid, [hi + f for f in far]]))
        xs, ys = axes
        z = np.zeros((len(xs), len(ys)))
        for i, x in enumerate(xs):
            for j, y in enumerate(ys):
                z[i, j] = self.ground(x, y)
                keep = ~tr.bridge
                d = np.hypot(tr.p[:, 0] - x, tr.p[:, 1] - y)
                near = np.where(keep & (d < reach))[0]
                if len(near):
                    z[i, j] = min(z[i, j], tr.p[near, 2].min()) - sink
        for i in range(len(xs) - 1):
            for j in range(len(ys) - 1):
                quad = [(xs[a], ys[b], z[a, b]) for a, b in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))]
                cx, cy, cz = (sum(q[k] for q in quad) / 4 for k in range(3))
                self.scenery.poly(quad, color(cx, cy, cz))

    # Colocar coisas sem furar a pista nem umas às outras.
    def free(self, x, y, turn, w, d, margin=0.0):
        c, s = math.cos(turn), math.sin(turn)
        spots = [(x + c * a * w / 2 - s * b * d / 2, y + s * a * w / 2 + c * b * d / 2)
                 for a in (-1, -0.5, 0, 0.5, 1) for b in (-1, 0, 1)]
        if any(self.track.distance(*q) < EDGE + margin for q in spots):
            return False
        for bx, by, bt, bw, bd in self.boxes:
            if math.hypot(bx - x, by - y) > (w + d + bw + bd) / 2:
                continue
            cb, sb = math.cos(-bt), math.sin(-bt)
            for qx, qy in spots:
                u, v = qx - bx, qy - by
                if abs(cb * u - sb * v) < bw / 2 and abs(sb * u + cb * v) < bd / 2:
                    return False
            for a in (-1, 0, 1):
                for b in (-1, 0, 1):
                    qx = bx + math.cos(bt) * a * bw / 2 - math.sin(bt) * b * bd / 2 - x
                    qy = by + math.sin(bt) * a * bw / 2 + math.cos(bt) * b * bd / 2 - y
                    if abs(c * qx + s * qy) < w / 2 and abs(-s * qx + c * qy) < d / 2:
                        return False
        return True

    def put(self, shape, x, y, turn, size, scale=1.0, margin=0.0, z=None, tint=None):
        """Põe se couber: `size` é (largura, fundo) já em metros. Devolve se coube."""
        if not self.free(x, y, turn, *size, margin):
            return False
        self.boxes.append((x, y, turn, *size))
        if z is None:
            c, s = math.cos(turn), math.sin(turn)
            z = min(self.ground(x + c * a * size[0] / 2 - s * b * size[1] / 2, y + s * a * size[0] / 2 + c * b * size[1] / 2)
                    for a in (-1, 0, 1) for b in (-1, 0, 1))
        name = next((n for n in BUILDINGS if _city.get(n) is shape), None)
        if name:
            near, far = self.blocks.setdefault("%d_%d" % (x // BLOCK + 10, y // BLOCK + 10), (Soup(), Soup()))
            near.add(shape, (x, y, z), turn, scale, tint)
            far.add(simple(name), (x, y, z), turn, scale, tint)
        else:
            self.scenery.add(shape, (x, y, z), turn, scale, tint)
        return True

    def row(self, s0, s1, side, pick, back, margin):
        """Uma fileira ao longo da pista, de frente para ela, tão junta quanto couber.
        `pick()` dá (modelo, largura, fundo, escala)."""
        s, item, tries = s0, pick(), 0
        while s < s1:
            shape, w, d, scale = item
            i = self.track.index(s)
            r = self.track.r[i] * side
            x, y = self.track.p[i, :2] + r * (EDGE + back + d / 2)
            if self.put(shape, x, y, math.atan2(-r[1], -r[0]) + math.pi / 2, (w, d), scale, margin):
                s += w * 0.6
                item, tries = pick(), 0
            else:
                s += 1.0
                tries += 1
                if tries % 6 == 0:
                    item = pick()

    def chevrons(self, back, front, every=3):
        """As setas na mureta de fora das curvas fechadas, apontando para dentro."""
        tr = self.track
        for run, out in tr.corners():
            for i in run[1:-1:every]:
                a, b = V(self.edge(i, out * (HALF + 0.25), WALL_H)), V(self.edge(i + 1, out * (HALF + 0.25), WALL_H))
                along = (b - a).normalized()
                inward = V((*(-out * tr.r[i]), 0))
                up = V((0, 0, 1))
                centre = (a + b) / 2 + up * 0.75
                q = [centre + along * (x * 1.05) + up * (z * 0.6) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                self.scenery.poly(q, back)
                for x in (-0.55, 0.15):
                    f = centre + inward * 0.04
                    tip, tail = 0.45, 0.0
                    for z in (-1, 1):
                        self.scenery.poly([f + along * (x + tail) + up * z * 0.45, f + along * (x + tail + 0.3) + up * z * 0.45,
                                           f + along * (x + tip + 0.3), f + along * (x + tip)], front)

    def start(self, post, band, letters, title):
        """A linha quadriculada e o pórtico da largada."""
        tr = self.track
        for row in range(2):
            for k in range(round(2 * HALF)):
                x0 = -HALF + k
                a = V(self.edge(0, x0, 0.03)) + V((*tr.t[0], 0)) * row
                r, t = V((*tr.r[0], 0)), V((*tr.t[0], 0))
                self.scenery.poly([a, a + r, a + r + t, a + t], "f4f1ea" if (k + row) % 2 else "23222a")
        side, up, t = V((*tr.r[0], 0)), V((0, 0, 1)), V((*tr.t[0], 0))
        c = V(tr.p[0])
        for s in (-1, 1):
            q = c + side * s * (EDGE + 0.5)
            beam(self.scenery, q - up * 2.5, q + up * 6.6, 0.28, post, n=6)
        for d in (-0.25, 0.25):
            f = c + t * d
            reach = EDGE + 0.5
            self.scenery.poly([f + side * -reach + up * 4.9, f + side * reach + up * 4.9, f + side * reach + up * 6.5,
                               f + side * -reach + up * 6.5], band)
            for k in range(round(4 * reach)):
                x = -reach + k * 0.5
                z = 4.9
                g = f + t * math.copysign(0.02, d)
                self.scenery.poly([g + side * x + up * z, g + side * (x + 0.5) + up * z, g + side * (x + 0.5) + up * (z + 0.3),
                                   g + side * x + up * (z + 0.3)], "f4f1ea" if k % 2 else "23222a")
        text(self.scenery, title, c - t * 0.29 + up * 5.8, side, up, 1.15, letters)
        text(self.scenery, title, c + t * 0.29 + up * 5.8, -side, up, 1.15, letters)

    def zebra(self, i, a="e94b3c", b="f4f1ea"):
        return a if i % 2 else b


# --- modelos próprios ---------------------------------------------------------

def made(maker, *args, **kw):
    soup = Soup()
    maker(soup, *args, **kw)
    return soup.shape()


def palm(s):
    """A palmeira do kit com um quarto dos triângulos: são dezenas por pista."""
    trunk = [V((0.02 * k * k * 0.9, 0, 0.3 * k)) for k in range(5)]
    for a, b in zip(trunk, trunk[1:]):
        beam(s, a, b, 0.04, "7a5236", n=5)
    top = trunk[-1]
    for k in range(7):
        a = math.tau * k / 7 + 0.2
        d, side = V((math.cos(a), math.sin(a), 0)), V((-math.sin(a), math.cos(a), 0)) * 0.07
        mid, tip = top + d * 0.24 + V((0, 0, 0.05)), top + d * 0.5 - V((0, 0, 0.13))
        for e, shade in ((side, "4f8f3f"), (-side, "457f37")):
            s.poly([top, mid + e, tip, mid], shade)


def ipe(s, flower, shade):
    """O ipê do kit, com três bolas em vez de cinco."""
    beam(s, (0, 0, 0), (0, 0, 0.42), 0.035, "7a5236", n=5)
    for x, y, z, radius, color in ((0, 0.02, 0.56, 0.22, flower), (0.15, -0.06, 0.48, 0.16, shade), (-0.14, 0.05, 0.47, 0.17, flower)):
        verts, faces = ICO
        for face in faces:
            s.poly([(x + verts[i][0] * radius, y + verts[i][1] * radius, z + verts[i][2] * radius * 0.85) for i in face], color)


def icosahedron():
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1.0)
    out = [tuple(v.co) for v in bm.verts], [tuple(v.index for v in f.verts) for f in bm.faces]
    bm.free()
    return out


ICO = icosahedron()
# As árvores se repetem às dezenas: versões leves das do kit.
LIGHT = {"palmeira": (palm,), "ipe_amarelo": (ipe, "f2c230", "e6b322"), "ipe_roxo": (ipe, "d466a8", "c4569a")}


def lamp_post(s):
    beam(s, (0, 0, 0), (0, 0, 5.4), 0.09, "3a3f4b")
    beam(s, (0, 0, 5.3), (0, -1.6, 5.8), 0.07, "3a3f4b")
    box(s, (-0.2, -2.1, 5.7), (0.2, -1.4, 5.9), "3a3f4b", "3a3f4b")
    s.poly([(-0.18, -2.05, 5.69), (0.18, -2.05, 5.69), (0.18, -1.45, 5.69), (-0.18, -1.45, 5.69)], "ffe9a8")


def kiosk(s, stripe):
    """Quiosque de praia: balcão redondo e telhado de palha."""
    lathe(s, [(2.0, 0), (2.0, 1.1, "f4e9d2"), (2.3, 1.15, stripe), (2.3, 1.3, stripe), (0.9, 1.31, "7a4a2a")], stripe, n=8)
    for k in range(4):
        a = math.tau * (k + 0.5) / 4
        beam(s, (1.7 * math.cos(a), 1.7 * math.sin(a), 1.2), (1.7 * math.cos(a), 1.7 * math.sin(a), 3.0), 0.09, "7a4a2a", n=4)
    lathe(s, [(3.3, 2.7), (2.0, 3.6, "d8b064"), (0.0, 4.7, "c99c4e")], "b98a3e", n=8)


def parasol(s, a, b):
    beam(s, (0, 0, 0), (0, 0, 2.3), 0.05, "f4f1ea", n=4)
    for k in range(8):
        p, q = math.tau * k / 8, math.tau * (k + 1) / 8
        s.poly([(1.5 * math.cos(p), 1.5 * math.sin(p), 2.0), (1.5 * math.cos(q), 1.5 * math.sin(q), 2.0), (0, 0, 2.6)], b if k % 2 else a)
    s.poly([(0.9, -0.5, 0.08), (2.4, -0.5, 0.08), (2.4, 0.4, 0.08), (0.9, 0.4, 0.08)], a)


def raft(s, sail):
    """Jangada: casco de tábuas e a vela triangular."""
    box(s, (-1.1, -3.2, 0.0), (1.1, 3.2, 0.45), "a8713f")
    beam(s, (0, 0.8, 0.4), (0, 0.4, 7.2), 0.09, "7a4a2a", n=4)
    s.poly([(0, 0.7, 1.2), (0, -3.6, 1.6), (0, 0.4, 7.0)], sail)


def lighthouse(s):
    lathe(s, [(9.0, -4), (7.0, 1.0, "8c8a7a"), (3.0, 1.6, "8c8a7a"), (2.7, 5.6, "f4f1ea"), (2.4, 9.6, "e05a4d"), (2.1, 13.6, "f4f1ea"),
              (1.9, 16.6, "e05a4d"), (2.6, 16.8, "3a3f4b"), (2.6, 17.4, "3a3f4b"), (1.4, 17.5, "3a3f4b"), (1.4, 19.4, "ffe28a"),
              (1.9, 19.5, "e05a4d"), (0.0, 21.2, "e05a4d")], "8c8a7a", n=10)


# As peças do xadrez: [(raio, altura)] de torno, em metros já no tamanho gigante.
BASE = [(2.9, 0), (2.9, 0.7), (2.4, 1.1), (2.4, 1.5), (1.5, 2.2)]
CHESS = {
    "pawn": BASE + [(1.0, 4.4), (1.7, 4.7), (1.1, 5.0), (1.7, 5.9), (1.6, 7.0), (0.9, 7.8), (0, 8.0)],
    "rook": BASE + [(1.4, 6.0), (2.1, 6.5), (2.1, 8.6), (1.4, 8.6), (1.4, 8.0), (0, 8.0)],
    "bishop": BASE + [(1.0, 6.6), (1.8, 7.0), (1.1, 7.4), (1.8, 8.8), (1.4, 10.2), (0.4, 11.4), (0.5, 11.8), (0, 12.2)],
    "queen": BASE + [(1.1, 8.2), (2.0, 8.7), (1.2, 9.2), (2.1, 12.0), (1.4, 12.3), (0.6, 12.9), (0.6, 13.4), (0, 13.8)],
    "king": BASE + [(1.2, 8.8), (2.1, 9.3), (1.3, 9.8), (2.0, 12.6), (1.2, 13.4), (0, 13.6)],
}
KNIGHT = [(-1.9, 2.0), (1.9, 2.0), (1.6, 3.6), (0.7, 5.2), (2.6, 5.0), (3.2, 5.9), (2.2, 7.6), (1.1, 9.0), (0.5, 10.4), (-0.1, 9.3),
          (-1.5, 8.0), (-2.2, 5.6)]


def chess(s, kind, color, trim):
    if kind == "knight":
        lathe(s, BASE + [(0, 2.3)], color)
        for x in (-0.9, 0.9):
            s.poly([(x, -y, z) for y, z in KNIGHT], color)
        for (y0, z0), (y1, z1) in zip(KNIGHT, KNIGHT[1:] + KNIGHT[:1]):
            s.poly([(-0.9, -y0, z0), (0.9, -y0, z0), (0.9, -y1, z1), (-0.9, -y1, z1)], color)
        for x in (-0.93, 0.93):
            s.poly([(x, -1.1, 7.2), (x, -1.6, 7.2), (x, -1.6, 7.7), (x, -1.1, 7.7)], trim)
        return
    lathe(s, [(r, z, trim) if 0.7 < z <= 1.1 else (r, z) for r, z in CHESS[kind]], color)
    if kind == "king":
        box(s, (-0.25, -0.25, 13.3), (0.25, 0.25, 15.6), trim)
        box(s, (-0.85, -0.25, 14.2), (0.85, 0.25, 14.7), trim)


def pin(s, height=9.0):
    k = height / bowling.PIN_H
    profile = [(r * k, h * k) for h, r in bowling.pin_profile()[::2]] + [(0, height)]
    lo, hi = (v * 0.0254 * k for v in (8.6, 10.8))
    lathe(s, [(r, z, "e05a4d") if lo < z <= hi else (r, z) for r, z in profile], "f7f3ea", n=10)


def ball(s, r, color, stripe=None, spot=None):
    rings = [(r * math.sin(math.pi * k / 8), r - r * math.cos(math.pi * k / 8)) for k in range(9)]
    lathe(s, [(x, z, stripe) if stripe and 3 < k < 6 else (x, z) for k, (x, z) in enumerate(rings)], color, n=12)
    if spot:
        for turn in (0, math.pi):
            f = V((math.sin(turn), -math.cos(turn), 0))
            u = V((math.cos(turn), math.sin(turn), 0))
            c = V((0, 0, r)) + f * r * 1.0
            s.poly([c + u * r * 0.38 * math.cos(a) + V((0, 0, 1)) * r * 0.38 * math.sin(a)
                    for a in (math.tau * k / 10 for k in range(10))], "f7f3ea")
            text(s, spot, c + f * 0.03, u, (0, 0, 1), r * 0.5, "23222a")


PIPS = {1: [(0, 0)], 2: [(-1, -1), (1, 1)], 3: [(-1, -1), (0, 0), (1, 1)], 4: [(-1, -1), (1, 1), (-1, 1), (1, -1)],
        5: [(-1, -1), (1, 1), (-1, 1), (1, -1), (0, 0)], 6: [(-1, -1), (1, 1), (-1, 1), (1, -1), (-1, 0), (1, 0)], 0: []}


def pips(s, n, c, u, v, step, r, color):
    c, u, v = V(c), V(u), V(v)
    for a, b in PIPS[n]:
        q = c + u * a * step + v * b * step
        s.poly([q + (u * math.cos(t) + v * math.sin(t)) * r for t in (math.tau * k / 6 for k in range(6))], color)


def die(s, size, color="f7f3ea", dot="23222a"):
    h = size / 2
    box(s, (-h, -h, 0), (h, h, size), color)
    e = 0.03
    for n, c, u, v in ((1, (0, -h - e, h), (1, 0, 0), (0, 0, 1)), (6, (0, h + e, h), (1, 0, 0), (0, 0, 1)),
                       (3, (h + e, 0, h), (0, 1, 0), (0, 0, 1)), (4, (-h - e, 0, h), (0, 1, 0), (0, 0, 1)),
                       (5, (0, 0, size + e), (1, 0, 0), (0, 1, 0))):
        pips(s, n, c, u, v, size * 0.27, size * 0.1, dot)


def domino(s, top, bottom, h=8.0):
    """Uma peça de dominó em pé, de frente para -y."""
    w, d = h / 2, h * 0.14
    box(s, (-w / 2, -d / 2, 0), (w / 2, d / 2, h), "f7f3ea")
    for f in (-1, 1):
        y = f * (d / 2 + 0.03)
        s.poly([(-w * 0.42, y, h / 2 - 0.08), (w * 0.42, y, h / 2 - 0.08), (w * 0.42, y, h / 2 + 0.08), (-w * 0.42, y, h / 2 + 0.08)], "23222a")
        for n, z in ((top, h * 0.75), (bottom, h * 0.25)):
            pips(s, n, (0, y, z), (1, 0, 0), (0, 0, 1), h * 0.13, h * 0.05, "23222a")


def uno_card(s, color, label, h=13.0, lean=0.18):
    """Uma carta em pé, um pouco inclinada para trás, de frente para -y."""
    w = h * 0.64
    v = V((0, math.sin(lean), math.cos(lean)))
    n = V((0, -math.cos(lean), math.sin(lean)))
    u = V((1, 0, 0))
    for size, shade, out in ((1.0, "f7f3ea", 0.0), (0.9, color, 0.05)):
        c = v * h / 2 + n * out
        s.poly([c + u * a * w / 2 * size + v * b * (h / 2 - w / 2 * (1 - size)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))], shade)
    s.poly([v * h / 2 - n * 0.1 + u * a * w / 2 + v * b * h / 2 for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))], "2d2a33")
    c = v * h / 2 + n * 0.1
    tilt = math.radians(-28)
    s.poly([c + (u * math.cos(tilt) + v * math.sin(tilt)) * math.cos(a) * h * 0.2 + (v * math.cos(tilt) - u * math.sin(tilt)) * math.sin(a) * h * 0.36
            for a in (math.tau * k / 14 for k in range(14))], "f7f3ea")
    text(s, label, c + n * 0.05, u, v, h * 0.42, color)


def books(s, colors, seed):
    rnd = random.Random(seed)
    z = 0.0
    for color in colors:
        h, w, d = rnd.uniform(3.2, 5), rnd.uniform(24, 30), rnd.uniform(16, 20)
        x = rnd.uniform(-1.5, 1.5)
        box(s, (x - w / 2 + 0.4, -d / 2 + 0.6, z + 0.4), (x + w / 2 - 0.6, d / 2, z + h - 0.4), "f1e8d2")
        for lo, hi in ((0, 0.4), (h - 0.4, h)):
            box(s, (x - w / 2, -d / 2, z + lo), (x + w / 2, d / 2 + 0.3, z + hi), color)
        box(s, (x - w / 2, -d / 2, z), (x + w / 2, -d / 2 + 0.5, z + h), color)
        z += h


def mug(s, color):
    lathe(s, [(9, 0), (10, 1.5), (10, 20), (9, 20), (9, 17), (0, 17, "4a2c1c")], color, n=14)
    pts = [V((10 + 6 * math.sin(a), 0, 10 + 6 * math.cos(a))) for a in np.linspace(0.1, math.pi - 0.1, 7)]
    for a, b in zip(pts, pts[1:]):
        beam(s, a, b, 1.2, color, n=6)


def meeple(s, color):
    """Peão de Ludo."""
    lathe(s, [(2.2, 0), (2.2, 0.7), (0.9, 4.0), (1.0, 4.3), (1.6, 5.2), (1.5, 6.3), (0.8, 7.0), (0, 7.2)], color, n=10)


# --- ruas da Metrópole ----------------------------------------------------------

def metropole(track):
    w = World(track, 11)
    L, m = track.length, track.mark
    asphalt, line = "4a4d57", "f4f1ea"

    def paint(i, lane):
        if lane in (0, 6):
            return w.zebra(i) if abs(track.bend[i]) > 1 / 40 else "5a5d68"
        if lane in (1, 5):
            return line
        return "f2c230" if lane == 3 and i % 4 < 2 else asphalt

    w.surface(paint)
    w.walls(lambda i, s: (("d8d2c4", "f7f1e3") if i % 2 else ("c9c2b5", "f7f1e3")), lambda i: [])
    promenade = (track.index(L - 45), track.index(m[1] - 14) + track.n)
    for i in range(track.n):
        for s in (-1, 1):
            if not (promenade[0] <= i < promenade[1] or promenade[0] <= i + track.n < promenade[1]):
                w.walk(i, s, 3.4, ["cfc4ad", "c2b69d"])
    for s in (-1, 1):
        w.waves(promenade[0], promenade[1], s, 3.4)

    square = V((22, 28, 0))  # a praça do coreto, no miolo do primeiro quarteirão

    def colour(x, y, z):
        if math.hypot(x - square.x, y - square.y) < 17 or track.distance(x, y) > 48:
            return "6fae55" if (int(x // 8) + int(y // 8)) % 2 else "68a550"
        return "b9ae97" if (int(x // 8) + int(y // 8)) % 2 else "b2a78f"
    w.terrain(colour)

    # A praça: coreto, ipês e palmeiras.
    w.put(city("coreto"), square.x, square.y, 0, (6.2, 6.2), 11)
    for k in range(8):
        a = math.tau * k / 8
        name, scale = (("ipe_amarelo", 9), ("palmeira", 7), ("ipe_roxo", 9), ("palmeira", 6))[k % 4]
        w.put(city(name), square.x + 12 * math.cos(a), square.y + 12 * math.sin(a), a, (3, 3), scale)

    # Os marcos, nas pontas das retas.
    w.put(city("teatro"), 25, 100, 0, (17, 13), 12)
    w.put(city("elevador"), 178, 62, -math.pi / 2, (26, 12), 12)
    w.scenery.add(city("morro"), (-105, 150, -4), math.radians(40), 42)
    w.scenery.add(city("morro"), (215, -120, -4), math.radians(200), 36)

    old = [("casario_0", 12.8, 6.2, 10), ("casario_1", 12.8, 6.2, 10), ("casario_2", 12.8, 6.2, 10), ("boteco", 7.6, 9.5, 10)]
    new = [("predio_0", 8.8, 8.8, 11), ("predio_1", 8.8, 8.8, 11), ("predio_2", 8.8, 8.8, 11), ("predio_3", 8.8, 8.8, 11),
           ("torre_0", 11, 11, 13), ("casario_1", 12.8, 6.2, 10), ("boteco", 7.6, 9.5, 10)]
    trees = [("ipe_amarelo", 3, 3, 9), ("ipe_roxo", 3, 3, 9), ("palmeira", 3, 3, 7)]
    pick = lambda pool: lambda: (lambda n: (city(n[0]), *n[1:]))(w.rnd.choice(pool))  # noqa: E731
    # A cidade alta é casario; o resto, prédio.
    for side in (1, -1):
        w.row(m[4] - 8, m[7] - 20, side, pick(old), 3.7, 3.2)
        w.row(0, m[4] - 8, side, pick(new), 3.7, 3.2)
        w.row(m[7] - 20, L, side, pick(new), 3.7, 3.2)
        for s in np.arange(6, L, 26):
            w.put(city("palmeira") if int(s) % 2 else city("ipe_amarelo"), *track.at(s, side * (EDGE + 2.6))[:2], s, (0.8, 0.8),
                  5 if int(s) % 2 else 6, margin=1.0)
    for s in np.arange(16, L, 32):
        side = 1 if int(s / 32) % 2 else -1
        i = track.index(s)
        r = track.r[i] * side
        at = track.at(s, side * (EDGE + 0.8))
        w.scenery.add(made(lamp_post), at, math.atan2(-r[1], -r[0]) + math.pi / 2)
    # O segundo plano: mais prédios e árvores longe da pista.
    for _ in range(18):
        a = w.rnd.uniform(0, math.tau)
        x, y = 72 + math.cos(a) * w.rnd.uniform(110, 145), 3 + math.sin(a) * w.rnd.uniform(115, 150)
        name = w.rnd.choice(["torre_0", "torre_1"])
        w.put(city(name), x, y, math.atan2(y, x - 72) - math.pi / 2, (14, 14), w.rnd.uniform(13, 17), margin=16)
    for _ in range(40):
        name, a, b, scale = w.rnd.choice(trees)
        w.put(city(name), w.rnd.uniform(-35, 185), w.rnd.uniform(-110, 115), w.rnd.random() * 6, (a, b), scale, margin=5)

    # Bandeirinhas de festa junina na cidade alta.
    colors = ["e94b3c", "f2c230", "3cb371", "3a7be8", "f7f1e3", "d466a8"]
    for s in np.arange(m[5] - 26, m[6] + 34, 9):
        a, b = track.at(s, -EDGE - 1.2, 6.2), track.at(s, EDGE + 1.2, 6.2)
        for q in (a, b):
            beam(w.scenery, q, q - V((0, 0, 6.2)), 0.07, "7a4a2a", n=4)
        for k in range(12):
            f0, f1 = k / 12, (k + 0.8) / 12
            dip = lambda f: V((0, 0, -4 * f * (1 - f)))  # noqa: E731
            p, q = a.lerp(b, f0) + dip(f0), a.lerp(b, f1) + dip(f1)
            w.scenery.poly([p, q, (p + q) / 2 - V((0, 0, 0.75))], colors[(k + int(s)) % 6])
    # Faixas de pedestre antes das esquinas.
    for v in (1, 4, 7, 0):
        i = track.index(m[v] - 24)
        for k in range(8):
            a = V(w.edge(i, -4.0 + k * 1.02, 0.03))
            r, t = V((*track.r[i], 0)), V((*track.t[i], (track.p[(i + 1) % track.n, 2] - track.p[i, 2]) / STEP))
            w.scenery.poly([a, a + r * 0.55, a + r * 0.55 + t * 2.4, a + t * 2.4], line)
    w.chevrons("23222a", "f2c230")
    w.start("d94f4f", "3f8a52", "f7f1e3", "CASCAPP")
    return w


# --- orla ----------------------------------------------------------------------

COAST_X, COAST_Y, SEA = -39.0, 97.0, -1.6


def orla(track):
    w = World(track, 23)
    L, m = track.length, track.mark
    track.bridge = (track.p[:, 1] > COAST_Y - 5) & (track.p[:, 0] > 18)

    def sea(x, y):
        """Quantos metros para dentro do mar (negativo em terra)."""
        return max(COAST_X - x, y - COAST_Y)

    def ground(x, y):
        f = min(1.0, max(0.0, (sea(x, y) + 14) / 20))
        f = f * f * (3 - 2 * f)
        return w.land(x, y) * (1 - f) - 4.5 * f

    w.ground = ground

    def paint(i, lane):
        if lane in (0, 6):
            return w.zebra(i, "2f7fd1") if abs(track.bend[i]) > 1 / 40 else "8d8b86"
        if lane in (1, 5):
            return "f4f1ea"
        if track.bridge[i]:
            return "6b6e78"
        return "f4f1ea" if lane == 3 and i % 4 < 2 else "5b5e68"

    w.surface(paint)
    w.walls(lambda i, s: ("f7f3ea", "2f7fd1" if track.bridge[i] else "f2c230" if i % 4 < 2 else "f7f3ea"),
            lambda i: [(-1.1, "dcd6c8")] if track.bridge[i] else [])
    beach = (track.index(m[0] + 8), track.index(m[1] - 6) + track.n)
    for i in range(track.n):
        if track.bridge[i]:
            # O fundo do tabuleiro da ponte.
            w.scenery.poly([w.edge(i, -EDGE, -1.1), w.edge(i + 1, -EDGE, -1.1), w.edge(i + 1, EDGE, -1.1), w.edge(i, EDGE, -1.1)], "b9b2a2")
            continue
        for s in (-1, 1):
            if s > 0 or not (beach[0] <= i < beach[1] or beach[0] <= i + track.n < beach[1]):
                w.walk(i, s, 2.6, ["e3dccd", "d6cdb8"])
    w.waves(beach[0], beach[1], -1, 6.0)

    def colour(x, y, z):
        if x < -9 or sea(x, y) > -17:
            return "f0dca8" if z > -0.9 else "dcc48c"
        return "7cbb5c" if (int(x // 8) + int(y // 8)) % 2 else "74b255"
    w.terrain(colour)
    # O mar: raso perto da praia, fundo longe, e a espuma na beira.
    far = 420
    for x0, x1, y0, y1, shade in ((-far, COAST_X - 34, -far, far, "2a8fbd"), (COAST_X - 34, COAST_X + 14, -far, COAST_Y + 34, "45b5cf"),
                                  (COAST_X + 14, far, COAST_Y - 14, COAST_Y + 34, "45b5cf"), (COAST_X - 34, far, COAST_Y + 34, far, "2a8fbd")):
        w.scenery.poly([(x0, y0, SEA), (x1, y0, SEA), (x1, y1, SEA), (x0, y1, SEA)], shade)
    for k, off in enumerate((-4.6, 3.0, 12.0)):
        wide = (0.9, 0.6, 0.45)[k]
        wave = lambda t: off + math.sin(t * 0.21 + k * 2) * 1.3  # noqa: E731
        for t in np.arange(-180, 90, 5):
            if k and int(t / 5 + k) % 5 == 0:
                continue
            x0, x1 = COAST_X - wave(t), COAST_X - wave(t + 5)
            w.scenery.poly([(x0, t, SEA + 0.05), (x0 - wide, t, SEA + 0.05), (x1 - wide, t + 5, SEA + 0.05), (x1, t + 5, SEA + 0.05)], "f4fbfb")
        for t in np.arange(-20, 220, 5):
            if k and int(t / 5 + k) % 5 == 0:
                continue
            y0, y1 = COAST_Y + wave(t), COAST_Y + wave(t + 5)
            w.scenery.poly([(t, y0, SEA + 0.05), (t, y0 + wide, SEA + 0.05), (t + 5, y1 + wide, SEA + 0.05), (t + 5, y1, SEA + 0.05)], "f4fbfb")

    # A ponte: pilares e três arcos cruzando por cima da pista, de um lado ao outro.
    on = np.where(track.bridge)[0]
    for i in on[2::7]:
        for s in (-1, 1):
            q = V(w.edge(i, s * 3.6, -1.0))
            beam(w.scenery, q, (q.x, q.y, -5), 0.7, "cfc8b8", n=6)
    span = len(on) // 3
    for k in range(3):
        i0, i1 = on[k * span], on[min((k + 1) * span, len(on) - 1)]
        s0 = 1 if k % 2 else -1
        a, b = V(w.edge(i0, s0 * (EDGE + 2.0), -1.5)), V(w.edge(i1, -s0 * (EDGE + 2.0), -1.5))
        arc = [a.lerp(b, f) + V((0, 0, 15 * (1 - abs(2 * f - 1) ** 3))) for f in np.linspace(0, 1, 15)]
        low = min((p.z - track.p[np.argmin(np.hypot(*(track.p[:, :2] - np.array(p[:2])).T)), 2]
                   for a0, b0 in zip(arc, arc[1:]) for p in (a0.lerp(b0, f) for f in np.linspace(0, 1, 6))
                   if track.distance(p.x, p.y) < HALF), default=math.inf)
        assert low > 3.0, "o arco %d da ponte passa a %.1f m da pista" % (k, low)
        for p, q in zip(arc, arc[1:]):
            beam(w.scenery, p, q, 0.55, "f7f3ea", n=6)
        for f in (3, 5, 9, 11):
            near = min(on, key=lambda i: (V(track.p[i]) - V((arc[f].x, arc[f].y, track.p[i, 2]))).length)
            side = 1 if (V((arc[f].x, arc[f].y)) - V(track.p[near, :2])).dot(V(track.r[near])) > 0 else -1
            beam(w.scenery, arc[f], w.edge(near, side * (HALF + 0.25), WALL_H), 0.07, "dfe6ea", n=3)

    # A praia: quiosques no calçadão, guarda-sóis, palmeiras e as jangadas.
    for k, s in enumerate(np.arange(-34, m[1] - 20, 38)):
        q = track.at(s % L, -(EDGE + 9.5))
        w.put(made(kiosk, ("e94b3c", "2f7fd1", "f2c230", "3cb371")[k % 4]), q.x, q.y, 0, (6, 6), z=q.z - 0.3)
    for s in np.arange(-44, m[1] - 10, 13):
        q = track.at(s % L, -(EDGE + 6.8))
        w.put(city("palmeira"), q.x, q.y, s, (1.2, 1.2), 7)
    pairs = [("e94b3c", "f7f3ea"), ("f2c230", "2f7fd1"), ("3cb371", "f7f3ea"), ("d466a8", "f2c230")]
    for _ in range(46):
        x, y = w.rnd.uniform(-29.5, -19), w.rnd.uniform(-95, 70)
        w.put(made(parasol, *w.rnd.choice(pairs)), x, y, w.rnd.random() * 6, (4, 4))
    for x, y, a, c in ((-56, -40, 0.4, "f7f3ea"), (-62, 20, -0.5, "f2c230"), (-54, 62, 0.9, "e94b3c"), (-70, -80, 0.2, "f7f3ea"),
                       (40, 140, 1.8, "f7f3ea"), (110, 135, 2.3, "f2c230"), (15, 125, 1.2, "e94b3c")):
        w.scenery.add(made(raft, c), (x, y, SEA - 0.1), a, 1.3)
    w.scenery.add(made(lighthouse), (84, 165, SEA), 0, 1.35)
    w.scenery.add(city("morro"), (-150, 170, SEA - 3), math.radians(50), 46)
    w.scenery.add(city("morro"), (-190, -60, SEA - 3), math.radians(95), 34)

    # A avenida: prédios do lado de terra, e o casario e as árvores no miolo.
    shore = [("predio_0", 8.8, 8.8, 11), ("predio_1", 8.8, 8.8, 11), ("predio_2", 8.8, 8.8, 11), ("predio_3", 8.8, 8.8, 11)]
    inland = [("casario_0", 12.8, 6.2, 10), ("casario_2", 12.8, 6.2, 10), ("boteco", 7.6, 9.5, 10), ("palmeira", 4, 4, 7), ("ipe_amarelo", 4, 4, 10),
              ("palmeira", 4, 4, 8)]
    pick = lambda pool: lambda: (lambda n: (city(n[0]), *n[1:]))(w.rnd.choice(pool))  # noqa: E731
    dry = [s for s in np.arange(0, L, 1.0) if not track.bridge[track.index(s)]]
    after = min(s for s in dry if s > m[2])
    w.row(0, m[1] - 24, 1, pick(shore), 4.0, 2.4)
    w.row(m[0] + 10, L, 1, pick(shore), 4.0, 2.4)
    for side in (1, -1):
        w.row(after + 14, m[0] - 6, side, pick(inland), 4.0, 2.4)
    for _ in range(90):
        x, y = w.rnd.uniform(-5, 165), w.rnd.uniform(-135, 88)
        name, scale = w.rnd.choice([("palmeira", 7), ("ipe_amarelo", 9), ("ipe_roxo", 9), ("palmeira", 8)])
        w.put(city(name), x, y, w.rnd.random() * 6, (4, 4), scale, margin=4)
    for _ in range(14):
        x, y = w.rnd.uniform(165, 215), w.rnd.uniform(-130, 80)
        w.put(city(w.rnd.choice(["torre_0", "predio_3", "torre_1"])), x, y, math.pi / 2 * 3, (13, 13), 14, margin=16)
    w.chevrons("f7f3ea", "2f7fd1")
    w.start("2f7fd1", "f2c230", "23222a", "CASCAPP")
    return w


# --- salão gigante ---------------------------------------------------------------

TABLE = -3.0  # o tampo da mesa; o tabuleiro de xadrez fica com o topo em 0
SQUARE = 14.0
BOARD = (-30.0, -56.0)  # o canto do tabuleiro


def salao(track):
    w = World(track, 37)
    L, m = track.length, track.mark
    w.ground = lambda x, y: TABLE
    x0, y0 = BOARD
    x1, y1 = x0 + 8 * SQUARE, y0 + 8 * SQUARE
    inside = lambda x, y, r=0.0: x0 + r <= x <= x1 - r and y0 + r <= y <= y1 - r  # noqa: E731

    def on_board(i):
        return all(abs(w.edge(k, s)[2]) < 0.02 and inside(*w.edge(k, s)[:2]) for k in (i, i + 1) for s in (-HALF, HALF))

    board = np.array([on_board(i) for i in range(track.n)])
    lane_from, lane_to = m[9] + 14, m[0] - 12
    felt_from, felt_to = m[7] + 6, lane_from

    def zone(i):
        if board[i]:
            return "board"
        if track.between(i, lane_from, lane_to):
            return "lane"
        return "felt" if track.between(i, felt_from, felt_to) else "cards"

    zones = [zone(i) for i in range(track.n)]

    def paint(i, lane):
        z = zones[i]
        curve = abs(track.bend[i]) > 1 / 40
        if lane in (0, 6):
            if z == "board":
                return w.zebra(i, "d9a441", "7a4a2a")
            return w.zebra(i, {"lane": "c8f53c", "felt": "f2c230"}.get(z, "e94b3c")) if curve else {"lane": "8a5a30", "felt": "0b5a14"}.get(z, "f7f3ea")
        if z == "lane":
            # As tábuas e as setas da mira, como na pista do boliche.
            if lane == 3:
                return "a8713f"
            return ("e0b880", "d9ae74")[(lane + i // 6) % 2]
        if z == "felt":
            return "f4f1ea" if lane in (1, 5) else ("1c8a2c" if i % 8 < 4 else "1a8229")
        # Cartas enfileiradas: cada uma com a borda clara e o verso azul ou vermelho.
        if i % 5 == 0 or lane in (1, 5):
            return "f7f3ea"
        return ("3f6fc4", "3967b8")[lane == 3] if (i // 5) % 2 else ("cf4a45", "c1423e")[lane == 3]

    w.surface(paint, lambda i: board[i])

    def wall(i, s):
        z = zones[i]
        if z == "felt":
            return "11831d", "7a4a2a"
        if z == "cards":
            return ("f7f3ea", "e94b3c" if (i // 5) % 2 == 0 else "3f6fc4")
        return ("7a4a2a", "d9a441") if z == "board" else ("8a5a30", "c8f53c" if i % 4 < 2 else "8a5a30")

    def skirt(i):
        if zones[i] == "board":
            return []
        deep = TABLE - min(track.p[i, 2], track.p[(i + 1) % track.n, 2]) - 0.4
        shades = {"felt": ("7a4a2a", "6b3f23"), "lane": ("8a5a30", "6f4522")}.get(zones[i], ("f7f3ea", "cfc8bb"))
        n = max(1, round(-deep / 0.7))
        return [(deep * (k + 1) / n, shades[k % 2]) for k in range(n)]

    w.walls(wall, skirt)

    # A mesa: tábuas largas, e o tabuleiro de xadrez com a moldura.
    for k in range(-14, 30):
        a = k * 11.0
        w.scenery.poly([(a, -230, TABLE), (a + 11, -230, TABLE), (a + 11, 240, TABLE), (a, 240, TABLE)], ("a56a3c", "9b6236", "ae7242")[k * 7 % 3])
    for i in range(8):
        for j in range(8):
            q = [(x0 + (i + a) * SQUARE, y0 + (j + b) * SQUARE, 0.0) for a, b in ((0, 0), (1, 0), (1, 1), (0, 1))]
            w.scenery.poly(q, "e9d3a6" if (i + j) % 2 else "8a5a3a")
    rim = 3.0
    for lo, hi in (((x0 - rim, y0 - rim), (x1 + rim, y0)), ((x0 - rim, y1), (x1 + rim, y1 + rim)), ((x0 - rim, y0), (x0, y1)), ((x1, y0), (x1 + rim, y1))):
        box(w.scenery, (*lo, TABLE), (*hi, -0.02), "5f3820", "6b3f23")

    # As peças, nas casas livres, com as brancas de um lado e as pretas do outro.
    white, black = ("f3ead6", "d9a441"), ("35303d", "c0392b")
    kinds = ["rook", "knight", "bishop", "queen", "king", "bishop", "knight", "rook"]
    order = [(i, j) for i in range(8) for j in range(8)]
    w.rnd.shuffle(order)
    left = {white: kinds + ["pawn"] * 6, black: kinds + ["pawn"] * 6}
    for i, j in sorted(order, key=lambda c: track.distance(x0 + (c[0] + 0.5) * SQUARE, y0 + (c[1] + 0.5) * SQUARE)):
        side = white if j < 4 else black
        if not left[side] or w.rnd.random() < 0.18:
            continue
        kind = left[side][w.rnd.randrange(len(left[side]))]
        x, y = x0 + (i + 0.5) * SQUARE, y0 + (j + 0.5) * SQUARE
        if w.put(made(chess, kind, *side), x, y, w.rnd.choice([0, 0.4, -0.5, 1.2, 3.0]), (5.8, 5.8), z=0.0, margin=0.6):
            left[side].remove(kind)

    # Os dez pinos no fim da pista de boliche, e a bola do lado de fora da curva.
    end = V(track.p[track.index(m[0] - 14)])
    for row in range(4):
        for k in range(row + 1):
            w.put(made(pin), end.x - 34 - row * 5.6, end.y + (k - row / 2) * 6.4, 0, (3, 3))
    w.put(made(ball, 6.5, "6b3fc4", "8a5fe0"), end.x + 12, end.y - 17, 0.3, (12, 12))

    # O feltro: as bolas da sinuca dos dois lados.
    colors = ["e8b92f", "2f5fc4", "d5412f", "5a3a94", "e8782f", "2f8a52", "8a2f35", "26242b"]
    k = 0
    for s in np.arange(felt_from + 4, felt_to, 11):
        for side in (1, -1):
            q = track.at(s, side * (EDGE + 5.5 + (k % 3) * 2.5))
            k += 1
            stripe = "f7f3ea" if k % 3 == 0 else None
            w.put(made(ball, 3.0, colors[k % 8], stripe, str(k % 15 + 1)), q.x, q.y, math.atan2(track.r[track.index(s)][1] * side, track.r[track.index(s)][0] * side) - math.pi / 2 + 0.4,
                  (6, 6), margin=0.4)

    # As cartas do Uno em pé por fora, o dominó enfileirado, os dados e os peões.
    red, blue, green, yellow = "d5322f", "2f6fd0", "3a9a4a", "eeb422"
    labels = [(red, "7"), (blue, "+2"), (green, "3"), (yellow, "9"), (blue, "5"), (red, "+4"), (green, "8"), (yellow, "2")]
    k = 0
    for a, b, out in ((m[1] - 16, m[2] + 14, -1), (m[6] + 4, m[8] + 6, None), (m[3] - 10, m[4] - 14, 1)):
        for s in np.arange(a, b, 11.5):
            i = track.index(s)
            for side in ((out,) if out else (-1, 1)):
                q = track.at(s, side * (EDGE + 6.5))
                r = track.r[i] * side
                color, label = labels[k % 8]
                if w.put(made(uno_card, color, label), q.x, q.y, math.atan2(-r[1], -r[0]) + math.pi / 2, (8.4, 3.4), margin=1.0):
                    k += 1
    for s in np.arange(lane_from + 6, lane_to - 22, 6.5):
        q = track.at(s, -(EDGE + 6.0))
        w.put(made(domino, w.rnd.randint(0, 6), w.rnd.randint(0, 6)), q.x, q.y, math.pi / 2 + 0.12, (4, 1.2))
    for _ in range(60):
        x, y = w.rnd.uniform(-60, 200), w.rnd.uniform(-105, 125)
        if inside(x, y, -5):
            continue
        what = w.rnd.random()
        if what < 0.45:
            w.put(made(die, 6.0, *w.rnd.choice([("f7f3ea", "23222a"), ("d5322f", "f7f3ea"), ("2f6fd0", "f7f3ea")])), x, y, w.rnd.random() * 6, (8, 8), margin=2)
        else:
            w.put(made(meeple, w.rnd.choice([red, blue, green, yellow])), x, y, 0, (5, 5), margin=2)

    # Ao fundo: pilhas de livros e a caneca.
    shelf = [("7a2f35", "2f4f7a", "c98a2f"), ("2f6b4f", "8a5a9a", "d9c9a4", "a33b2f"), ("33506b", "c0672f"), ("5a3a6b", "2f7a7a", "b5453a")]
    for k, (x, y, a) in enumerate(((-75, 60, 1.5), (-70, -30, 1.7), (60, 145, 0.1), (145, 125, -0.3), (215, 50, -1.6), (215, -50, -1.5),
                                   (100, -125, 3.1), (10, -130, 3.2), (-55, 125, 0.7))):
        w.put(made(books, shelf[k % 4], k), x, y, a, (30, 20), 1.15, margin=6)
    w.put(made(mug, "3cb0a0"), 190, 105, 0.8, (24, 24), 1.3, margin=6)
    w.put(made(mug, "e8743a"), -70, -95, 2.0, (24, 24), 1.3, margin=6)
    # A sala: o papel de parede com o lambri, os quadros e a janela.
    cx, cy, far = 70, 10, 300
    for k in range(4):
        d = V((round(math.cos(k * math.pi / 2)), round(math.sin(k * math.pi / 2)), 0))
        u, c = V((-d.y, d.x, 0)), V((cx, cy, 0)) + d * far
        panel = lambda x0, x1, z0, z1, shade, out=0.0: w.scenery.poly(  # noqa: E731
            [c - d * out + u * x + V((0, 0, z)) for x, z in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))], shade)
        panel(-far, far, -60, 34, "5f3820")
        panel(-far, far, 34, 38, "d9a441")
        for i in range(12):
            panel(-far + i * 50, -far + i * 50 + 50, 38, 240, "7c6699" if i % 2 else "735d90")
        for x in (-150, 0, 150):
            window = k == 0 and x == 0
            wide, low, high = (55, 60, 165) if window else (32, 75, 130)
            panel(x - wide - 5, x + wide + 5, low - 5, high + 5, "f1e8d2" if window else "d9a441", 0.6)
            panel(x - wide, x + wide, low, high, "9fd3f2" if window else ("c0672f", "3a7f78", "a33b4f")[(k + x // 150) % 3], 1.2)
            if window:
                panel(x - 2, x + 2, low, high, "f1e8d2", 1.8)
                panel(x - wide, x + wide, 110, 114, "f1e8d2", 1.8)
            else:
                panel(x - 14, x + 14, 85, 118, "f1e8d2", 1.8)
    w.chevrons("23222a", "c8f53c")
    w.start("7a4a2a", "d5322f", "f7f3ea", "CASCAPP")
    return w


# --- as três --------------------------------------------------------------------
#
# `corners` é [(x, y, raio)], `start` os metros da largada depois da curva 0 (a
# grade precisa de 23 m de reta atrás), `heights(m, L)` os pontos-chave da altura
# (m[i] é onde fica o meio da curva i), e `shots` os três pontos das fotos.

def plain(track, title):
    """A pista no cinza, para dirigir antes da arte."""
    w = World(track, 5)

    def paint(i, lane):
        if lane in (0, 6):
            return w.zebra(i) if abs(track.bend[i]) > 1 / 40 else "6a6d74"
        if lane in (1, 5):
            return "f4f1ea"
        return "d8d8d8" if lane == 3 and i % 4 < 2 else "565a63"

    w.surface(paint)
    w.walls(lambda i, s: (("cfd2d6", "f1f2f4") if i % 2 else ("b9bdc3", "f1f2f4")), lambda i: [(-1.6, "8b8f96")])
    w.chevrons("23222a", "f2c230")
    w.start("8b8f96", "3a3d45", "f4f1ea", title)
    w.terrain(lambda x, y, z: "8f9c8a" if (int(x // 8) + int(y // 8)) % 2 else "98a593")
    for s in np.arange(0, track.length, 9.0):
        for side in (-1, 1):
            size, height = w.rnd.uniform(2, 3.5), w.rnd.uniform(2, 7)
            at = track.at(s, side * (EDGE + w.rnd.uniform(3, 7)))
            block = Soup()
            box(block, (-size / 2, -size / 2, -2), (size / 2, size / 2, height), "a9adb5", "c3c6cc")
            w.put(block.shape(), at.x, at.y, s, (size, size), margin=0.5)
    return w


# `half` é a meia largura (m) e `laps` as voltas da corrida.
TRACKS = {
    "serra": {
        "title": "Serra", "sky": "a9d4ea", "ambient": ("d3dde6", 0.6), "sun": 3.2, "build": lambda t: plain(t, "SERRA"), "half": 6.0, "laps": 2,
        # Sobe em três rampas ligadas por grampos, cruza o alto (o túnel) e desce em zigue-zague.
        "corners": [(0, -95, 20), (0, 100, 17), (168, 104, 14.5), (168, 72, 14.5), (42, 66, 14.5), (42, 34, 14.5), (232, 42, 19), (252, -45, 21),
                    (195, -88, 20), (146, -26, 19), (92, -84, 19), (58, -34, 15), (36, -128, 17)],
        "start": 36,
        "heights": lambda m, L: [(m[1] + 10, 0), (m[2], 4.5), (m[4], 9), (m[6] - 90, 14), (m[7], 14), (m[9], 8), (m[11], 3), (m[0] - 5, 0)],
        "shots": lambda m, L: [L - 13, m[3] - 20, m[8] + 20],
    },
    "parque": {
        "title": "Parque", "sky": "a9d4ea", "ambient": ("d3dde6", 0.6), "sun": 3.2, "build": lambda t: plain(t, "PARQUE"), "half": 7.0, "laps": 2,
        # Larga e rápida: dois U de raio longo em volta das atrações e uma reta de 180 m.
        "corners": [(0, -120, 23), (0, 108, 23), (50, 112, 23), (62, 18, 21), (122, 34, 21), (112, 128, 23), (166, 140, 23), (184, 2, 22), (252, 12, 23),
                    (262, -78, 23), (176, -112, 22), (112, -48, 21), (60, -146, 22)],
        "start": 36,
        "heights": lambda m, L: [(m[2], 0), (m[3], 0), (m[5] - 20, 6), (m[6] + 25, 6), (m[7] - 5, 0), (m[9], 0), (m[11], 3), (m[12], 0)],
        "shots": lambda m, L: [L - 13, m[5] - 20, m[8] + 20],
    },
    "vila": {
        "title": "Vila nevada", "sky": "a9d4ea", "ambient": ("d3dde6", 0.6), "sun": 3.2, "build": lambda t: plain(t, "VILA"), "half": 6.0, "laps": 2,
        # As esquinas da vila primeiro; depois a margem do lago, em curvas abertas.
        "corners": [(0, -92, 16), (0, 76, 14), (62, 76, 14), (62, 138, 14), (134, 138, 15), (134, 52, 15), (196, 46, 16), (212, 122, 20), (284, 132, 23),
                    (334, 66, 30), (322, -22, 28), (252, -66, 23), (190, -18, 20), (128, -92, 20), (66, -58, 18)],
        "start": 30,
        "heights": lambda m, L: [(m[2], 0), (m[4], 6), (m[5], 6), (m[7], 0), (m[11], 0), (m[13], 3), (m[0], 0)],
        "shots": lambda m, L: [L - 13, m[4] - 20, m[9] + 10],
    },
    "metropole": {
        "title": "Ruas da Metrópole", "sky": "9fd3f2", "ambient": ("c9d6e8", 0.55), "sun": 3.2, "build": metropole,
        "corners": [(0, -75, 16), (0, 75, 16), (50, 75, 14), (50, 25, 13), (95, 25, 13), (95, 80, 15), (150, 80, 15), (150, -10, 20),
                    (110, -40, 22), (100, -75, 14)],
        "start": 32,
        "heights": lambda m, L: [(m[4] + 2, 0), (m[5] - 4, 5), (m[6] + 10, 5), (m[7] - 8, 0)],
        "shots": lambda m, L: [L - 13, m[5] + 8, m[6] + 16],
    },
    "orla": {
        "title": "Orla", "sky": "8fd0f5", "ambient": ("d3e2ee", 0.6), "sun": 3.4, "build": orla,
        "corners": [(0, -85, 20), (0, 75, 30), (55, 120, 28), (120, 90, 24), (115, 30, 20), (60, 10, 17), (60, -35, 17), (125, -42, 16),
                    (118, -95, 16), (60, -72, 30)],
        "start": 30,
        "heights": lambda m, L: [(m[1] - 14, 0), (m[2] - 26, 5), (m[2] + 30, 5), (m[3] + 22, 0), (m[5] + 10, 0), (m[6] + 20, 3), (m[7] + 10, 3),
                                 (m[8] + 10, 0)],
        "shots": lambda m, L: [L - 13, m[2] - 26, m[7] - 26],
    },
    "salao": {
        "title": "Salão gigante", "sky": "6f5a8c", "ambient": ("e8dccf", 0.6), "sun": 2.9, "build": salao,
        "corners": [(0, -70, 15), (0, 80, 18), (62, 100, 16), (78, 58, 13), (38, 22, 14), (56, -18, 15), (110, 8, 16), (150, 52, 18),
                    (172, 8, 16), (138, -70, 18)],
        "start": 26,
        "heights": lambda m, L: [(m[1] - 14, 0), (m[2] - 8, 3), (m[2] + 6, 3), (m[3] - 7, 0), (m[6] - 22, 0), (m[7] - 8, TABLE + 0.35), (m[8] + 4, TABLE + 0.35),
                                 (m[9] - 4, 0)],
        "shots": lambda m, L: [L - 13, m[5] + 6, m[0] - 62],
    },
}


# --- render ---------------------------------------------------------------------

W, H = 1120, 504  # a proporção de um celular deitado


def light(scene, spec):
    engines = {e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items}
    scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in engines else "BLENDER_EEVEE"
    scene.view_settings.view_transform = "Standard"
    scene.eevee.taa_render_samples = 24
    world = bpy.data.worlds.new("sky")
    world.use_nodes = True
    nodes, links = world.node_tree.nodes, world.node_tree.links
    # A câmera vê o céu; a luz ambiente é outra cor, como na Godot.
    ambient = nodes["Background"]
    ambient.inputs["Color"].default_value = (*rgb(spec["ambient"][0]), 1)
    ambient.inputs["Strength"].default_value = spec["ambient"][1]
    sky = nodes.new("ShaderNodeBackground")
    sky.inputs["Color"].default_value = (*rgb(spec["sky"]), 1)
    mix, path = nodes.new("ShaderNodeMixShader"), nodes.new("ShaderNodeLightPath")
    links.new(path.outputs["Is Camera Ray"], mix.inputs[0])
    links.new(ambient.outputs[0], mix.inputs[1])
    links.new(sky.outputs[0], mix.inputs[2])
    links.new(mix.outputs[0], nodes["World Output"].inputs["Surface"])
    scene.world = world
    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy, sun.angle, sun.color = spec["sun"], math.radians(1), (1.0, 0.96, 0.88)
    obj = bpy.data.objects.new("sun", sun)
    obj.rotation_euler = (math.radians(38), math.radians(12), math.radians(35))
    scene.collection.objects.link(obj)


def drivers():
    """Três karts com piloto, cada um preso num vazio para posar na pista."""
    kmats = [kit.material(n, kit.hex_rgb(c), roughness=r, metallic=mt) for n, (c, r, mt) in bk.PALETTE.items()]
    out = []
    for i, paint in enumerate(("e8443a", "3a7be8", "f2c230")):
        mats = av.materials()
        for k, name in enumerate(av.PALETTE):
            if name == "top":
                mats[k] = kit.material("top_%d" % i, kit.hex_rgb(paint), roughness=0.8)

        def maker():
            bm, k = bk.kart_a()
            return bm, dict(k, paint=paint)
        k = bk.build_kart("K%d" % i, maker, kmats)
        arm = av.build("pilot_%d" % i, av.DEFAULT_LOOK, mats)
        bk.set_steer(k, 0.0)
        bk.seat(arm, k, 0.0)
        root = bpy.data.objects.new("kart_%d" % i, None)
        bpy.context.scene.collection.objects.link(root)
        for obj in k["parts"] + [arm]:
            obj.parent = root
        out.append(root)
    return out


def park(track, root, s, side):
    i = track.index(s)
    root.location = track.at(s, side)
    j = (i + 1) % track.n
    pitch = math.atan2(track.p[j, 2] - track.p[i, 2], STEP)
    root.rotation_euler = (pitch, 0, math.atan2(track.t[i, 1], track.t[i, 0]) - math.pi / 2)


def sheet(name, track, spec):
    scene = bpy.context.scene
    karts = drivers()
    parts = [o for root in karts[:1] for c in root.children for o in [c, *c.children] if o.type == "MESH" and not o.hide_render]
    print("  um kart com piloto: %d triângulos" % sum(len(p.vertices) - 2 for o in parts for p in o.data.polygons))
    tiles = []
    lo, hi = track.p[:, :2].min(axis=0) - 32, track.p[:, :2].max(axis=0) + 32
    mid, size = (lo + hi) / 2, hi - lo
    for root in karts:
        root.location = (0, 0, -500)
    # De cima, deitado: +y da pista (a largada) vai para a direita da folha.
    cam = kit.camera(scene, "top", (mid[0], mid[1], 300), (mid[0], mid[1], 0), 50, ortho=max(size[1], size[0] * W / H))
    cam.rotation_euler = (0, 0, -math.pi / 2)
    cam.data.clip_end = 900
    tiles.append(shot(scene, cam, name + "_top"))
    for k, s in enumerate(spec["shots"](track.mark, track.length)):
        park(track, karts[0], s, -0.6)
        park(track, karts[1], s + 7.5, 2.2)
        park(track, karts[2], s + 14, -2.0)
        # A câmera do jogo: 3,8 m atrás, 1,9 m acima, 68° na vertical.
        i = track.index(s)
        at, fwd = track.at(s, -0.6), V((*track.t[i], 0))
        cam = kit.camera(scene, "chase", at - fwd * 3.8 + V((0, 0, 1.9)), at + fwd * 3.0 + V((0, 0, 0.7)), 50)
        cam.data.sensor_fit = "VERTICAL"
        cam.data.angle = math.radians(68)
        cam.data.clip_end = 900
        tiles.append(shot(scene, cam, "%s_%d" % (name, k)))
    rows = [np.concatenate(tiles[2:], axis=1), np.concatenate(tiles[:2], axis=1)]
    av.save(np.concatenate(rows, axis=0), os.path.join(RENDERS, "pista_%s.png" % name))
    for root in karts:
        for obj in [c for p in root.children for c in p.children] + list(root.children) + [root]:
            bpy.data.objects.remove(obj)


def shot(scene, cam, name):
    path = os.path.join(RENDERS, "_%s.png" % name)
    kit.render(scene, cam, path, W, H)
    out = av.pixels(path)
    os.remove(path)
    bpy.data.objects.remove(cam)
    return out


# --- saída ------------------------------------------------------------------------

def objects(world):
    """A pista, a mureta e o cenário cortado em blocos de CHUNK m."""
    mat = vertex_material()
    out = [to_object("road", world.road, mat), to_object("wall", world.wall, mat)]
    if world.ghost.faces:
        ghost = to_object("road_ghost", world.ghost, mat)
        ghost.hide_render = True
        out.append(ghost)
    chunks = {}
    src = world.scenery
    for face, color in zip(src.faces, src.colors):
        pts = [src.verts[i] for i in face]
        # As faces enormes (mar, mesa) ficam num bloco só delas.
        wide = max(max(p[k] for p in pts) - min(p[k] for p in pts) for k in (0, 1))
        key = "far" if wide > CHUNK else "%d_%d" % tuple(int(sum(p[k] for p in pts) / len(pts) // CHUNK) + 5 for k in (0, 1))
        chunks.setdefault(key, Soup()).poly(pts, color)
    out += [to_object("scenery_" + key, soup, mat) for key, soup in sorted(chunks.items())]
    for key, (near, far) in sorted(world.blocks.items()):
        out += [to_object("detail_" + key, near, mat), to_object("simple_" + key, far, mat)]
        out[-1].hide_render = True
    return out


def to_srgb(objs):
    """A cor dos vértices em sRGB, só no arquivo: em `gl_compatibility` (celular) a
    Godot não converte a cor linear e escurece tudo; em sRGB, com
    `vertex_color_is_srgb`, a cor sai certa nos dois modos de vídeo."""
    for obj in objs:
        data = obj.data.color_attributes[0].data
        c = np.empty(len(data) * 4, dtype=np.float32)
        data.foreach_get("color", c)
        c = c.reshape(-1, 4)
        v = c[:, :3]
        c[:, :3] = np.where(v <= 0.0031308, v * 12.92, 1.055 * np.maximum(v, 0.0031308) ** (1 / 2.4) - 0.055)
        data.foreach_set("color", c.ravel())


def heaviest(track, objs):
    """O máximo de triângulos na câmera do jogo ao longo da volta (os blocos que
    tocam os 68° na vertical, 16:9 deitado de celular), sem karts nem sombra."""
    half = math.atan(math.tan(math.radians(40)) * W / H)
    items = [(np.array([v.co[:2] for v in o.data.vertices]), sum(len(p.vertices) - 2 for p in o.data.polygons)) for o in objs if not o.hide_render]
    items = [([(x, y) for x in (a[:, 0].min(), a[:, 0].max()) for y in (a[:, 1].min(), a[:, 1].max())], n) for a, n in items]
    best = (0, 0)
    for i in range(0, track.n, 4):
        eye, t = track.p[i, :2] - track.t[i] * 3.8, track.t[i]
        planes = [t] + [np.array([t[0] * math.cos(a) - t[1] * math.sin(a), t[0] * math.sin(a) + t[1] * math.cos(a)])
                        for a in (half - math.pi / 2, math.pi / 2 - half)]
        seen_now = sum(n for corners, n in items if all(any(np.dot(np.array(c) - eye, p) > 0 for c in corners) for p in planes))
        best = max(best, (seen_now, round(track.s[i])))
    return best


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    names = [a for a in args if not a.startswith("--")] or list(TRACKS)
    failed = False
    os.makedirs(ASSETS, exist_ok=True)
    os.makedirs(RENDERS, exist_ok=True)
    for name in names:
        spec = TRACKS[name]
        half, laps = spec.get("half", 5.0), spec.get("laps", 3)
        set_width(half)
        track = Track(spec["corners"], spec["start"], spec["heights"])
        failed |= bool(track.check(name))
        data = {"title": spec["title"], "sky": spec["sky"], "ambient": spec["ambient"][0],
                "width": 2 * half, "laps": laps,
                "points": [[round(float(v), 3) for v in (x, z, -y)] for x, y, z in track.p]}
        if "--layout" in args:
            continue
        kit.reset()
        _texts.clear()
        world = spec["build"](track)
        with open(os.path.join(ASSETS, name + ".json"), "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, ensure_ascii=False)
        objs = objects(world)
        near, far = (sum(pair[k].tris() for pair in world.blocks.values()) for k in (0, 1))
        print("  triângulos: pista %d, mureta %d, cenário %d, prédios %d (de longe, %d); %d blocos" % (
            world.road.tris() + world.ghost.tris(), world.wall.tris(), world.scenery.tris(), near, far, len(objs)))
        print("  no pior ponto a câmera pega %d triângulos (a %d m da largada)" % heaviest(track, objs))
        light(bpy.context.scene, spec)
        sheet(name, track, spec)
        to_srgb(objs)
        kit.export(objs, os.path.join(ASSETS, name + ".glb"))
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
