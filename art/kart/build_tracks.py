"""Gera as pistas do kart do Cascapp: três curtas (ruas da Metrópole, orla e salão
gigante) e quatro grandes (serra com túnel, parque à noite, vila nevada e o fliperama).

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python art/kart/build_tracks.py
    ... build_tracks.py -- orla            só uma pista
    ... build_tracks.py -- --layout        só confere o traçado e não grava nada

Planos "2026-12-06 - Cascapp kart com os avatares" (Fase 4) e "2026-12-24 - Cascapp
kart campeonato, peças e itens" (Fases 1 e 2) no vault. Saídas:
- art/kart/renders/pista_<nome>.png   a folha: o traçado visto de cima e três
  pontos na câmera do jogo;
- assets/kart/tracks/<nome>.glb       `road*` e `wall*` têm colisão (`road_ghost`
  só colisão, sem desenho: ali quem aparece é o tampo do tabuleiro; `wall_ghost` é o vidro
  que segura quem salta); `scenery_*`
  é o cenário, em blocos de CHUNK m para a câmera descartar o que não vê;
  `detail_*` e `simple_*` são os mesmos prédios, inteiros e só com as faces
  grandes: a Godot troca um pelo outro com a distância; `glow_*` é o que brilha,
  sem luz nem sombra;
- assets/kart/tracks/<nome>.json      a linha central (eixos da Godot), a largura, as
  voltas da corrida, o céu e, na pista noturna, a força do sol (`sun`). No fliperama,
  também as peças (`pieces`): rampas, placas de turbo, bumpers e bolas de aço, cada uma
  pela amostra da linha central em que fica.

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


def glow_material():
    """O que brilha (lâmpada, janela acesa): a cor do vértice crua, sem luz nem sombra."""
    mat = bpy.data.materials.new("glow")
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    color, shine = nodes.new("ShaderNodeVertexColor"), nodes.new("ShaderNodeEmission")
    color.layer_name = "Col"
    links.new(color.outputs["Color"], shine.inputs["Color"])
    links.new(shine.outputs[0], nodes["Material Output"].inputs["Surface"])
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


def thicken(obj, offset):
    """A malha do texto com o traço engrossado. Cada contorno cheio vai sozinho, com os furos
    dele: a barra do A começa dentro da perna, e a Blender a toma por furo e a afina até sumir."""
    link = bpy.context.scene.collection.objects.link
    whole = obj.to_curve(bpy.context.evaluated_depsgraph_get()).copy()
    rings = [[p.co.to_2d() for p in s.bezier_points] for s in whole.splines]
    pairs = lambda ring: list(zip(ring, ring[1:] + ring[:1]))  # noqa: E731
    area = [sum(a.cross(b) for a, b in pairs(ring)) / 2 for ring in rings]
    inside = lambda p, ring: sum((a.y > p.y) != (b.y > p.y) and p.x < a.x + (b.x - a.x) * (p.y - a.y) / (b.y - a.y) for a, b in pairs(ring)) % 2  # noqa: E731
    groups = {k: [k] for k in range(len(rings)) if area[k] < 0}
    for k in range(len(rings)):
        if area[k] >= 0:
            groups[min((g for g in groups if inside(rings[k][0], rings[g])), key=lambda g: -area[g])].append(k)
    verts, faces = [], []
    for group in groups.values():
        part = whole.copy()
        for k, s in reversed(list(enumerate(part.splines))):
            if k not in group:
                part.splines.remove(s)
        part.offset = offset
        one = bpy.data.objects.new("txt", part)
        link(one)
        me = bpy.data.meshes.new_from_object(one.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        faces += [[len(verts) + i for i in f.vertices] for f in me.polygons]
        verts += [tuple(p.co) for p in me.vertices]
        bpy.data.objects.remove(one)
    bpy.data.objects.remove(obj)
    me = bpy.data.meshes.new("txt")
    me.from_pydata(verts, [], faces)
    return me


def text(soup, body, at, u, v, size, color, keep=1.0):
    """Texto plano centrado em `at`, com a linha ao longo de `u` e a altura em `v`. `keep`
    é a fração dos triângulos que fica, para o letreiro que se repete pela pista."""
    if (body, keep) not in _texts:
        curve = bpy.data.curves.new("txt", "FONT")
        curve.body, curve.size, curve.resolution_u = body, 1.0, 1
        curve.align_x = curve.align_y = "CENTER"
        curve.font = bpy.data.fonts.load(FONT, check_existing=True)
        obj = bpy.data.objects.new("txt", curve)
        bpy.context.scene.collection.objects.link(obj)
        me = thicken(obj, 0.025)  # a fonte variável abre no peso mais fino
        if keep < 1:
            obj = bpy.data.objects.new("txt", me)
            bpy.context.scene.collection.objects.link(obj)
            obj.modifiers.new("less", "DECIMATE").ratio = keep
            me = bpy.data.meshes.new_from_object(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()))
            bpy.data.objects.remove(obj)
        # O preenchimento da fonte deixa uns fios de uma letra à outra, que o letreiro grande mostra.
        thick = lambda f: f.area > 0.002 * max((me.vertices[a].co - me.vertices[b].co).length for a, b in f.edge_keys)  # noqa: E731
        _texts[body, keep] = ([tuple(p.co) for p in me.vertices], [tuple(f.vertices) for f in me.polygons if thick(f)])
    verts, faces = _texts[body, keep]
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
        self.road, self.ghost, self.wall, self.scenery, self.glow = Soup(), Soup(), Soup(), Soup(), Soup()
        self.glass = Soup()  # segura quem salta; só colisão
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

    def surface(self, paint, ghost=lambda i: False, lift=lambda i: 0.0):
        """O asfalto: `paint(i, faixa)` dá a cor de cada faixa em cada fatia. Onde há outro chão
        na mesma altura, `lift(i)` põe uma cópia pintada por cima, sem colisão."""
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
                if lift(i) or lift(j):
                    self.scenery.poly([self.edge(i, a, lift(i)), self.edge(i, b, lift(i)), self.edge(j, b, lift(j)), self.edge(j, a, lift(j))],
                                      paint(i, lane))

    def clashes(self):
        """Quantas faixas do asfalto à vista estão no mesmo plano do cenário: na Godot os dois
        brigam pelo mesmo pixel."""
        tree = BVHTree.FromPolygons(self.scenery.verts, self.scenery.faces)
        middles = [sum((V(self.road.verts[i]) for i in face), V()) / len(face) for face in self.road.faces]
        hits = [(p, tree.ray_cast(p + V((0, 0, 0.05)), V((0, 0, -1)), 0.06)[0]) for p in middles]
        return sum(hit is not None and hit.z < p.z + 0.005 for p, hit in hits)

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

    def put(self, shape, x, y, turn, size, scale=1.0, margin=0.0, z=None, tint=None, lit=None):
        """Põe se couber: `size` é (largura, fundo) já em metros. `lit` é a parte do modelo
        que brilha. Devolve se coube."""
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
        if lit:
            self.glow.add(lit, (x, y, z), turn, scale)
        return True

    def beside(self, s, side, out):
        """O ponto a `out` m da mureta do lado `side`, e o giro de quem olha para a pista."""
        r = self.track.r[self.track.index(s)] * side
        q = self.track.at(s, side * (EDGE + out))
        return q.x, q.y, math.atan2(-r[1], -r[0]) + math.pi / 2

    def row(self, s0, s1, side, pick, back, margin):
        """Uma fileira ao longo da pista, de frente para ela, tão junta quanto couber.
        `pick()` dá (modelo, largura, fundo, escala), e a parte que brilha se houver."""
        s, item, tries = s0, pick(), 0
        while s < s1:
            shape, w, d, scale, lit = (*item, None)[:5]
            i = self.track.index(s)
            r = self.track.r[i] * side
            x, y = self.track.p[i, :2] + r * (EDGE + back + d / 2)
            if self.put(shape, x, y, math.atan2(-r[1], -r[0]) + math.pi / 2, (w, d), scale, margin, lit=lit):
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

    # Na borda, o asfalto e as casas do tabuleiro ficam os dois em z 0.
    def lift(i):
        return 0.02 if any(abs(z) < 0.02 and inside(x, y) for x, y, z in (w.edge(i, s) for s in (-HALF, 0, HALF))) else 0.0

    w.surface(paint, lambda i: board[i], lift)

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


# --- peças das pistas grandes ----------------------------------------------------

def both(maker, *args, **kw):
    """Um modelo com luzes: (a malha, a parte que brilha)."""
    solid, lit = Soup(), Soup()
    maker(solid, lit, *args, **kw)
    return solid.shape(), lit.shape()


def smooth(f):
    f = min(1.0, max(0.0, f))
    return f * f * (3 - 2 * f)


def blob(s, at, r, color, top=None, flat=0.85):
    """Bola de folhas; `top` pinta as faces que olham para cima (neve, flor)."""
    verts, faces = ICO
    for face in faces:
        up = sum(verts[i][2] for i in face) / 3
        s.poly([(at[0] + verts[i][0] * r, at[1] + verts[i][1] * r, at[2] + verts[i][2] * r * flat) for i in face],
               top if top and up > 0.1 else color)


def pine(s, leaf, dark, snow=None, far=False):
    """Pinheiro de três saias (duas com `far`); com `snow`, a ponta de cada uma é branca."""
    beam(s, (0, 0, -0.5), (0, 0, 1.6), 0.24, "6b4a32", n=3)
    for r, z0, z1, color in ((2.2, 1.2, 5.0, dark), (1.6, 3.6, 7.6, leaf)) if far else ((2.2, 1.2, 4.2, dark), (1.75, 2.9, 5.8, leaf), (1.2, 4.6, 7.6, leaf)):
        if snow:
            lathe(s, [(r, z0), (r * 0.52, z0 + (z1 - z0) * 0.48, color), (0, z1, snow)], color, n=6)
        else:
            lathe(s, [(r, z0), (0, z1)], color, n=7)


def araucaria(s):
    """O pinheiro do sul: tronco alto e a copa em taça."""
    beam(s, (0, 0, -0.5), (0, 0, 9.2), 0.26, "6f5138", n=5)
    lathe(s, [(0.5, 7.6), (3.3, 9.1, "2f6a3a"), (2.5, 9.9, "3d7d45"), (0, 10.2, "3d7d45")], "2f6a3a", n=9)
    lathe(s, [(0.4, 6.0), (2.0, 7.0, "2b6236"), (1.2, 7.5, "387441"), (0, 7.7, "387441")], "2b6236", n=7)


def leafy(s, leaf, shade):
    beam(s, (0, 0, -0.5), (0, 0, 2.6), 0.2, "6b4a32", n=5)
    blob(s, (0, 0, 3.9), 1.9, leaf)
    blob(s, (1.0, -0.5, 3.1), 1.3, shade)


def boulder(s, r, color, top):
    blob(s, (0, 0, r * 0.25), r, color, top, 0.7)


def chalet(s, g, wall, roof, timber, w=7.0, d=6.5, h=3.4, snow=None, lamp=None, floors=1):
    """Casa de enxaimel de empena para a rua (-y): vigas aparentes, janelas, chaminé."""
    h *= floors
    x, y, peak = w / 2, d / 2, h + w * 0.52
    box(s, (-x, -y, -2.5), (x, y, h), wall)
    for f in (-1, 1):
        s.poly([(-x, f * y, h), (x, f * y, h), (0, f * y, peak)], wall)
    over, thick = 0.7, 0.32
    drop = over * (peak - h) / x
    for f in (-1, 1):
        a, b = (f * (x + over), h - drop), (0, peak)
        up = snow or roof
        s.poly([(a[0], -y - over, a[1] + thick), (b[0], -y - over, b[1] + thick), (b[0], y + over, b[1] + thick), (a[0], y + over, a[1] + thick)], up)
        s.poly([(a[0], -y - over, a[1]), (b[0], -y - over, b[1]), (b[0], y + over, b[1]), (a[0], y + over, a[1])], timber)
        for e in (-y - over, y + over):
            s.poly([(a[0], e, a[1]), (b[0], e, b[1]), (b[0], e, b[1] + thick), (a[0], e, a[1] + thick)], up if snow else timber)
        s.poly([(a[0], -y - over, a[1]), (a[0], y + over, a[1]), (a[0], y + over, a[1] + thick), (a[0], -y - over, a[1] + thick)], up if snow else timber)
    front = -y - 0.05

    def bar(p, q, r=0.13):
        p, q = V((p[0], front, p[1])), V((q[0], front, q[1]))
        n = (q - p).normalized().cross(V((0, 1, 0))) * r
        s.poly([p - n, q - n, q + n, p + n], timber)
    for z in [h / floors * k for k in range(1, floors + 1)]:
        bar((-x, z), (x, z))
    for u in (-x + 0.13, x - 0.13):
        bar((u, 0), (u, h))
    bar((0, h), (0, peak))
    bar((-x * 0.5, h), (0, h + (peak - h) * 0.55))
    bar((x * 0.5, h), (0, h + (peak - h) * 0.55))
    glass, soup = (lamp, g) if lamp else ("86aebf", s)

    def window(u, z, size=0.55, side=0):
        for r, shade, out, where in ((size + 0.14, timber, 0.03, s), (size, glass, 0.06, soup)):
            c = [(-r, -r * 1.15), (r, -r * 1.15), (r, r * 1.15), (-r, r * 1.15)]
            where.poly([(u + a, front - out, z + b) if not side else (side * (x + out), u + a, z + b) for a, b in c], shade)
    for k in range(floors):
        z = h / floors * (k + 0.55)
        for u in ((-x * 0.55, x * 0.55) if k == 0 else (-x * 0.55, 0, x * 0.55)):
            window(u, z)
        for side in (-1, 1):
            for u in (-y * 0.45, y * 0.45):
                window(u, z, side=side)
    s.poly([(-0.55, front - 0.04, 0), (0.55, front - 0.04, 0), (0.55, front - 0.04, 2.2), (-0.55, front - 0.04, 2.2)], timber)
    box(s, (x * 0.45, y * 0.2, h), (x * 0.45 + 0.8, y * 0.2 + 0.8, peak + 0.5), "8a6a5a", snow or "6f5347")


def fan(s, shirt, skin="e2b48c"):
    """A torcida: um peão de gente, do tamanho de uma pessoa."""
    lathe(s, [(0.34, 0), (0.14, 1.12), (0.26, 1.36, skin), (0.17, 1.6, skin)], shirt, n=5)


def bulb(g, p, r, color):
    """Uma lâmpada: dois losangos cruzados, que de qualquer lado parecem um."""
    p = V(p)
    for e in (V((r, 0, 0)), V((0, r, 0))):
        g.poly([p + e, p + V((0, 0, r)), p - e, p - V((0, 0, r))], color)


def garland(w, s, colors, up=6.4, n=9, post="4a4450", r=0.16):
    """Um varal de lâmpadas de um lado ao outro da pista, com os postes."""
    a, b = w.track.at(s, -EDGE - 0.9, up), w.track.at(s, EDGE + 0.9, up)
    for q in (a, b):
        beam(w.scenery, q, q - V((0, 0, up + 1.5)), 0.09, post, n=3)
    at = lambda f: a.lerp(b, f) - V((0, 0, 4.4 * f * (1 - f)))  # noqa: E731
    for k in range(n + 1):
        p, q, wire = at(k / (n + 1)), at((k + 1) / (n + 1)), V((0, 0, 0.05))
        w.scenery.poly([p, q, q + wire, p + wire], post)
        if k:
            bulb(w.glow, at(k / (n + 1)) - V((0, 0, r)), r, colors[k % len(colors)])


def ranges(w, layers, seed, step=48, gap=lambda a: False):
    """As serras do horizonte: anéis de picos em volta da pista, os de trás mais claros.
    `layers`: [(raio, altura, base, cor, cor da sombra, cor do cume ou None)]."""
    rnd = random.Random(seed)
    lo, hi = w.track.p[:, :2].min(axis=0), w.track.p[:, :2].max(axis=0)
    cx, cy = (lo + hi) / 2
    for radius, height, low, light_side, dark_side, cap in layers:
        peaks = [height * rnd.uniform(0.45, 1.0) * (1.0 if k % 2 else 0.62) for k in range(step)]
        for k in range(step):
            if gap(math.tau * k / step):
                continue
            a, b = math.tau * k / step, math.tau * (k + 1) / step
            za, zb = peaks[k], peaks[(k + 1) % step]
            spot = lambda t, r, z: (cx + math.cos(t) * r, cy + math.sin(t) * r, z)  # noqa: E731
            shade = light_side if zb > za else dark_side
            w.scenery.poly([spot(a, radius, low), spot(b, radius, low), spot(b, radius * 1.12, low + (zb - low) * 0.55),
                            spot(a, radius * 1.12, low + (za - low) * 0.55)], shade)
            w.scenery.poly([spot(a, radius * 1.12, low + (za - low) * 0.55), spot(b, radius * 1.12, low + (zb - low) * 0.55),
                            spot(b, radius * 1.2, zb), spot(a, radius * 1.2, za)], cap or shade)


# --- serra ------------------------------------------------------------------------

def serra(track):
    w = World(track, 41)
    L, m = track.length, track.mark
    t0, t1 = track.index(m[5] + 78), track.index(m[6] - 34)  # o túnel, na reta do alto
    peak = V((168, 4, 0))
    hollow = lambda i: t0 <= i < t1  # noqa: E731

    def ground(x, y):
        d = track.distance(x, y)
        base = w.land(x, y)
        rough = smooth((d - 11) / 24) * (3.2 + 3.0 * math.sin(x * 0.06 + 1) * math.cos(y * 0.07) + 1.6 * math.sin(x * 0.13 + y * 0.11))
        crown = smooth((d - 8) / 14) * 36 * math.exp(-((x - peak.x) ** 2 + (y - peak.y) ** 2) / (2 * 17.0 ** 2))
        around = smooth((d - 45) / 90) * 24
        # A leste o morro acaba: é a vista do mirante.
        cliff = smooth((x - 254) / 40)
        return (base + rough + crown + around) * (1 - cliff) - 16 * cliff

    w.ground = ground
    rail = lambda i, s: s < 0 and track.between(i, m[6] - 6, m[8] - 12)  # noqa: E731

    def paint(i, lane):
        dark = hollow(i)
        if lane in (0, 6):
            return w.zebra(i) if abs(track.bend[i]) > 1 / 40 else "3a3c45" if dark else "6d6f77"
        if lane in (1, 5):
            return "b9b4a6" if dark else "f4f1ea"
        if lane == 3:
            return "b98f1f" if dark else "f2c230"
        return "33353e" if dark else "4f525b"

    def wall(i, s):
        if hollow(i):
            return ("4a4650", "e0a030" if i % 4 < 2 else "2b2a31")
        if rail(i, s):
            return ("e6e8ea", "d94f4f" if i % 4 < 2 else "f7f7f5")
        return (("a89c88", "cdbfa6") if i % 2 else ("9b8f7c", "c4b69d"))

    w.surface(paint)
    w.walls(wall, lambda i: [(-1.6, "857a6a")])

    def colour(x, y, z):
        d = track.distance(x, y)
        flat = (int(x // 8) + int(y // 8)) % 2
        if x > 262:
            return "4d8745" if flat else "467d3f"
        if math.hypot(x - peak.x, y - peak.y) < 25 and d > 13:
            return ("8f887c" if flat else "857e72") if z < 38 else "a39c8f"
        if d > 30:
            return "4f8a43" if flat else "487f3d"
        return "6aa552" if flat else "619b4b"
    w.terrain(colour)

    # O túnel: a abóbada por dentro, o morro por cima e as duas bocas de pedra.
    top = 6.8
    arch = [(-EDGE, -0.3), (-EDGE, 3.4), (-EDGE * 0.72, 5.7), (0, top), (EDGE * 0.72, 5.7), (EDGE, 3.4), (EDGE, -0.3)]
    rnd = random.Random(8)
    knots = [[(-17.5, -3.5), (-13.5 + rnd.random() * 1.5, 4.0 + rnd.random() * 2), (-7.5, 8.6 + rnd.random() * 2), (0.5, 10.6 + rnd.random() * 2.4),
              (8, 11.0 + rnd.random() * 2.2), (14.5, 10.5 + rnd.random()), (22, 6.0)] for _ in range((t1 - t0) // 4 + 2)]
    bulk = {i: [((1 - f) * a[0] + f * b[0], (1 - f) * a[1] + f * b[1]) for a, b in zip(knots[(i - t0) // 4], knots[(i - t0) // 4 + 1])]
            for i in range(t0, t1 + 1) for f in [(i - t0) % 4 / 4]}
    for i in range(t0, t1):
        for k in range(6):
            shade = ("57525c", "4d4852", "433f49", "433f49", "4d4852", "57525c")[k]
            w.scenery.poly([w.edge(i, *arch[k]), w.edge(i + 1, *arch[k]), w.edge(i + 1, *arch[k + 1]), w.edge(i, *arch[k + 1])], shade)
            a, b = bulk[i], bulk[i + 1]
            green = 1 < k < 4
            w.scenery.poly([w.edge(i, *a[k]), w.edge(i + 1, *b[k]), w.edge(i + 1, *b[k + 1]), w.edge(i, *a[k + 1])],
                           (("5c9648", "548c42") if green else ("8f887c", "837c70"))[((i - t0) // 4 + k) % 2])
        if (i - t0) % 3 == 1:
            for x in (-2.2, 2.2):
                w.glow.poly([w.edge(i, x - 0.35, 6.1), w.edge(i + 1, x - 0.35, 6.1), w.edge(i + 1, x + 0.35, 6.1), w.edge(i, x + 0.35, 6.1)], "ffd27a")
        if (i - t0) % 4 == 2:
            for x in (-1, 1):
                q = [w.edge(i, x * (EDGE - 0.12), 1.5), w.edge(i + 1, x * (EDGE - 0.12), 1.5)]
                w.glow.poly([*q, V(q[1]) + V((0, 0, 0.35)), V(q[0]) + V((0, 0, 0.35))], "f2902b")
    for i, sign in ((t0, -1), (t1, 1)):
        out = V((*track.t[i], 0)) * sign
        ring = [(x * 1.2, z * 1.17 + (0.0 if z > 0 else -1.5)) for x, z in arch]
        for k in range(6):
            q = lambda p, o: V(w.edge(i, *p)) + out * o  # noqa: E731
            w.scenery.poly([q(arch[k], 0.7), q(arch[k + 1], 0.7), q(ring[k + 1], 0.7), q(ring[k], 0.7)], "cdbfa6" if k % 2 else "bfb096")
            w.scenery.poly([q(arch[k], 0.0), q(arch[k + 1], 0.0), q(arch[k + 1], 0.7), q(arch[k], 0.7)], "a4967f")
            w.scenery.poly([q(ring[k], 0.7), q(ring[k + 1], 0.7), q(ring[k + 1], 0.0), q(ring[k], 0.0)], "a4967f")
            w.scenery.poly([q(ring[k], 0.05), q(ring[k + 1], 0.05), q(bulk[i][k + 1], 0.05), q(bulk[i][k], 0.05)], "7d766a" if k % 2 else "888175")
        side = V((*track.r[i], 0)) * -sign
        c = V(track.p[i]) + out * 0.95 + V((0, 0, 8.9))
        w.scenery.poly([c + side * a + V((0, 0, b)) for a, b in ((-4.6, -0.75), (4.6, -0.75), (4.6, 0.75), (-4.6, 0.75))], "2f6a4a")
        text(w.scenery, "TÚNEL DA SERRA", c + out * 0.05, side, (0, 0, 1), 0.95, "f7f3ea")
    for s in (track.s[t0] - 6, track.s[t1] + 6):
        for side in (1, -1):
            x, y, turn = w.beside(s, side, 2.4)
            w.boxes.append((x, y, turn, 18, 8))  # nada na frente das bocas
    w.boxes.append(((track.p[t0, 0] + track.p[t1, 0]) / 2, (track.p[t0, 1] + track.p[t1, 1]) / 2, 0, abs(track.p[t1, 0] - track.p[t0, 0]), 42))

    # O mirante: o deque sobre o vale, com luneta, bancos e o café.
    spot = m[6] + 34
    x, y, turn = w.beside(spot, -1, 6.2)
    z = track.at(spot).z
    deck = Soup()
    box(deck, (-15, -5.4, -0.5), (15, 5.4, 0.12), "8a5d38", "b98352")
    for k in range(11):
        beam(deck, (-15 + 3 * k, 5.2, 0.1), (-15 + 3 * k, 5.2, 1.3), 0.08, "6f4a2c", n=4)
    for up in (0.7, 1.3):
        beam(deck, (-15, 5.2, up), (15, 5.2, up), 0.07, "6f4a2c", n=4)
    for k in range(4):
        beam(deck, (-13.5 + 9 * k, 4, -0.4), (-13.5 + 9 * k, 1.5, -13), 0.3, "6f4a2c", n=5)
    for a in (-6, 6):
        beam(deck, (a, 3.8, 0.1), (a, 3.8, 1.2), 0.1, "3a3f4b", n=5)
        beam(deck, (a, 3.3, 1.35), (a, 4.4, 1.5), 0.2, "2f7fd1", n=6)
    for a in (-10, 0, 10):
        box(deck, (a - 1.1, 1.8, 0.1), (a + 1.1, 2.4, 0.6), "d94f4f")
    for f in (-1, 1):
        beam(deck, (f * 3.4, -4.4, 0), (f * 3.4, -4.4, 4.6), 0.12, "6f4a2c", n=5)
    deck.poly([(-3.8, -4.5, 3.2), (3.8, -4.5, 3.2), (3.8, -4.5, 4.7), (-3.8, -4.5, 4.7)], "2f6a4a")
    text(deck, "MIRANTE", (0, -4.56, 3.95), (1, 0, 0), (0, 0, 1), 1.1, "f7f3ea")
    w.put(deck.shape(), x, y, turn, (30, 10.4), z=z)
    for k in range(9):
        a = w.rnd.uniform(-13, 13)
        q = V((x, y, z + 0.12)) + V((math.cos(turn), math.sin(turn), 0)) * a + V((-math.sin(turn), math.cos(turn), 0)) * w.rnd.uniform(-2, 3)
        w.scenery.add(made(fan, w.rnd.choice(["e94b3c", "f2c230", "3a7be8", "f7f3ea", "d466a8"])), q, 0)

    # O teleférico: do alto até o vale, com as cabines coloridas.
    a, b = V((262, 62, 27)), V((430, 180, 34))
    for q, foot in ((a, ground(a.x, a.y)), (b, -16)):
        for f in (-1, 1):
            beam(w.scenery, (q.x + f * 2.2, q.y - f * 2.2, foot - 2), (q.x, q.y, q.z), 0.4, "8b93a1", n=5)
        box(w.scenery, (q.x - 1.4, q.y - 1.4, q.z - 0.6), (q.x + 1.4, q.y + 1.4, q.z + 0.6), "d94f4f")
    low = V((168, -4, 45))
    for p, q, cars in ((a, b, 4), (low, a, 3)):
        line = lambda f: p.lerp(q, f) - V((0, 0, 26 * f * (1 - f)))  # noqa: E731
        for k in range(10):
            beam(w.scenery, line(k / 10), line((k + 1) / 10), 0.09, "3a3f4b", n=3)
        for k in range(cars):
            c = line((k + 0.6) / cars)
            beam(w.scenery, c, c - V((0, 0, 1.6)), 0.07, "3a3f4b", n=3)
            box(w.scenery, (c.x - 1.3, c.y - 1.3, c.z - 4.2), (c.x + 1.3, c.y + 1.3, c.z - 1.6), ("e94b3c", "f2c230", "3a7be8", "3cb371")[k % 4], "f7f3ea")
            for f in (-1, 1):
                w.scenery.poly([(c.x + f * 1.33, c.y - 1.0, c.z - 3.1), (c.x + f * 1.33, c.y + 1.0, c.z - 3.1), (c.x + f * 1.33, c.y + 1.0, c.z - 2.0), (c.x + f * 1.33, c.y - 1.0, c.z - 2.0)], "bfe3f2")
                w.scenery.poly([(c.x - 1.0, c.y + f * 1.33, c.z - 3.1), (c.x + 1.0, c.y + f * 1.33, c.z - 3.1), (c.x + 1.0, c.y + f * 1.33, c.z - 2.0), (c.x - 1.0, c.y + f * 1.33, c.z - 2.0)], "bfe3f2")

    # A cachoeira: do pico para o sul, à vista de quem desce.
    fall = [V((168 - 0.95 * k, 0 - 2.0 * k, 0)) for k in range(12)]
    fall = [V((p.x, p.y, ground(p.x, p.y) + 1.0)) for p in fall if track.distance(p.x, p.y) > EDGE + 5]
    for k, (p, q) in enumerate(zip(fall, fall[1:])):
        for x0, x1, shade in ((-2.4, -0.8, "d8eef8"), (-0.8, 0.9, "f7fcff"), (0.9, 2.4, "bfe0f0")):
            u = V((0.9, -0.43, 0))
            w.scenery.poly([p + u * x0, p + u * x1, q + u * x1, q + u * x0], shade)
    pool = fall[-1]
    w.scenery.poly([(pool.x + 5 * math.cos(math.tau * k / 9), pool.y + 4 * math.sin(math.tau * k / 9), pool.z - 0.3) for k in range(9)], "8fd0ea")
    w.boxes.append((pool.x, pool.y, 0, 11, 9))

    # A vila na largada, de enxaimel, com canteiros de hortênsia.
    walls, roofs = ["f4ead6", "f7f3ea", "e9d2a8", "f0dcc0"], ["b5533c", "a5483a", "8a4a3a"]
    homes = [both(chalet, a, r, "6b4530", w=wide, d=6.5, floors=f)
             for a, r, wide, f in ((walls[0], roofs[0], 8, 1), (walls[1], roofs[1], 7.5, 2), (walls[2], roofs[2], 8, 1), (walls[3], roofs[0], 9, 2))]
    pick = lambda: (lambda h: (h[0], 9.6, 8.2, 1.0, h[1]))(w.rnd.choice(homes))  # noqa: E731
    for side in (1, -1):
        w.row(0, m[1] - 22, side, pick, 3.6, 2.6)
        w.row(m[0] + 14, L, side, pick, 3.6, 2.6)
    w.row(m[8] + 6, m[8] + 34, 1, pick, 4.0, 2.6)
    w.row(m[7] + 10, m[8] - 12, 1, pick, 4.0, 2.6)
    bush = [made(blob, (0, 0, 0.55), 1.0, "4f8a43", flower) for flower in ("6f8fe0", "8a78d8", "d98ac0", "5f9be8")]
    for s in np.arange(4, L, 5.0):
        for side in (1, -1):
            if hollow(track.index(s)) or w.rnd.random() < 0.4:
                continue
            x, y, _ = w.beside(s, side, w.rnd.uniform(1.3, 2.2))
            w.put(w.rnd.choice(bush), x, y, w.rnd.random() * 6, (1.6, 1.6), w.rnd.uniform(0.8, 1.25), margin=0.3)

    # A mata: araucárias e pinheiros perto da pista, e a mata cheia mais longe.
    woods = [(made(araucaria), 3.2), (made(araucaria), 3.2), (made(pine, "3f7d47", "346d3d"), 3.0), (made(leafy, "5a9a45", "4c8a3b"), 3.0),
             (made(leafy, "74ab4b", "5f9a45"), 3.0)]
    for s in np.arange(m[1] - 16, L - 40, 5.5):
        for side in (1, -1):
            shape, size = w.rnd.choice(woods)
            x, y, _ = w.beside(s, side, w.rnd.uniform(4, 12))
            if x < 256:
                w.put(shape, x, y, w.rnd.random() * 6, (size, size), w.rnd.uniform(0.8, 1.2), margin=2.6)
    lo, hi = track.p[:, :2].min(axis=0) - 45, track.p[:, :2].max(axis=0) + 45
    for _ in range(330):
        x, y = w.rnd.uniform(lo[0], hi[0]), w.rnd.uniform(lo[1], hi[1])
        shape, size = w.rnd.choice(woods)
        if math.hypot(x - peak.x, y - peak.y) > 24:
            w.put(shape, x, y, w.rnd.random() * 6, (size, size), w.rnd.uniform(0.9, 1.35), margin=9)
    for _ in range(26):
        x, y = w.rnd.uniform(20, 235), w.rnd.uniform(-110, 95)
        r = w.rnd.uniform(1.0, 2.4)
        w.put(made(boulder, r, "857e72", "a39c8f"), x, y, w.rnd.random() * 6, (2 * r, 2 * r), margin=2.2)
    ranges(w, [(250, 66, -20, "5f9a72", "558d69", None), (330, 118, -20, "7fb0a6", "74a59d", None), (430, 175, -20, "a3cbd6", "98c1ce", None)], 4)
    w.chevrons("23222a", "f2c230")
    w.start("6b4530", "2f6a4a", "f7f1e3", "CASCAPP")
    return w


# --- parque à noite ----------------------------------------------------------------
#
# A noite está na cor: chão, tendas e prédios já são escuros nos vértices, e a luz da
# cena só cai pela metade. Assim os karts continuam claros. O que brilha vai em `glow`.

NEON = ["ff5d8f", "ffd23f", "3ddc97", "4cc9f0", "c77dff", "ff9f1c"]


def ferris(s, g, r=18.0, cabins=12):
    """Roda-gigante de frente para -y, com o eixo a `r` + 4 m do chão."""
    c = r + 4.0
    spot = lambda k, n, rad, y: (rad * math.cos(math.tau * k / n), y, c + rad * math.sin(math.tau * k / n))  # noqa: E731
    for y in (-1.6, 1.6):
        for rad, thick in ((r, 0.22), (r * 0.62, 0.13)):
            for k in range(24):
                beam(s, spot(k, 24, rad, y), spot(k + 1, 24, rad, y), thick, "6f6aa8", n=4)
        for k in range(cabins):
            beam(s, (0, y, c), spot(k, cabins, r, y), 0.11, "6f6aa8", n=3)
            a, b = V((0, y * 1.12, c)), V(spot(k, cabins, r, y * 1.12))
            for f in (0.3, 0.46, 0.76, 0.9):
                bulb(g, a.lerp(b, f), 0.24, NEON[(k + int(f * 10)) % 6])
        for k in range(48):
            bulb(g, spot(k, 48, r, y * 1.16), 0.3, NEON[k // 4 % 6])
        for f in (-1, 1):
            beam(s, (0, y * 1.5, c), (f * r * 0.52, y * 2.4, -1), 0.42, "4a4680", n=5)
    beam(s, (0, -2.6, c), (0, 2.6, c), 1.0, "ffd23f", n=8)
    g.poly([(1.6 * math.cos(math.tau * k / 10), -2.7, c + 1.6 * math.sin(math.tau * k / 10)) for k in range(10)], "ffd23f")
    for k in range(cabins):
        x, _, z = spot(k, cabins, r, 0)
        color = NEON[k % 6]
        lathe(s, [(0.6, z - 2.7), (1.25, z - 2.2), (1.25, z - 1.4)], color, n=8, at=(x, 0, 0))
        lathe(s, [(1.5, z - 0.5), (0, z + 0.3)], color, n=8, at=(x, 0, 0))
        lathe(g, [(1.0, z - 1.4), (1.0, z - 0.5)], "ffe9b0", n=6, at=(x, 0, 0))


def carousel(s, g, r=7.5):
    lathe(s, [(r + 0.8, -0.5), (r + 0.8, 0.5, "8a3f6b"), (0, 0.5, "6b3560")], "8a3f6b", n=16)
    lathe(s, [(1.6, 0.5), (1.6, 5.0)], "c9a13a", n=8)
    lathe(g, [(1.7, 1.2), (1.7, 4.2)], "ffdf9a", n=8)
    n = 16
    for k in range(n):
        a, b = math.tau * k / n, math.tau * (k + 1) / n
        rim = lambda t, rad, z: (rad * math.cos(t), rad * math.sin(t), z)  # noqa: E731
        s.poly([rim(a, r + 1, 5.2), rim(b, r + 1, 5.2), (0, 0, 8.6)], "d9517f" if k % 2 else "f1e4ee")
        s.poly([rim(a, r + 1, 5.2), rim(b, r + 1, 5.2), rim(b, r + 1, 4.4), rim(a, r + 1, 4.4)], "ffd23f" if k % 2 else "c03f6b")
        bulb(g, rim(a, r + 1.05, 4.4), 0.2, "ffe9b0")
        if k % 2 == 0:
            x, y, _ = rim(a, r - 1.2, 0)
            z = 1.6 + 0.6 * math.sin(k * 1.9)
            beam(s, (x, y, 0.5), (x, y, 5.2), 0.07, "ffd23f", n=4)
            t = V((-math.sin(a), math.cos(a), 0))
            c = V((x, y, z))
            color = ("f7f3ea", "c98a5a", "8fb8e8", "f0a8c4")[k // 2 % 4]
            beam(s, c - t * 0.9, c + t * 0.9, 0.42, color, n=6)
            beam(s, c + t * 0.7, c + t * 1.3 + V((0, 0, 1.0)), 0.24, color, n=5)
            beam(s, c + t * 1.2 + V((0, 0, 1.0)), c + t * 1.8 + V((0, 0, 0.7)), 0.2, color, n=5)
            for f in (-0.6, 0.6):
                beam(s, c + t * f, c + t * (f + 0.4) - V((0, 0, 1.0)), 0.12, color, n=3)
    bulb(g, (0, 0, 9.0), 0.6, "ffd23f")


def bigtop(s, g, r=15.0):
    """A lona do circo."""
    n = 16
    rim = lambda k, rad, z: (rad * math.cos(math.tau * k / n), rad * math.sin(math.tau * k / n), z)  # noqa: E731
    for k in range(n):
        color = "c9364f" if k % 2 else "e8dcea"
        dark = "8f2740" if k % 2 else "b9aac6"
        s.poly([rim(k, r, -0.5), rim(k + 1, r, -0.5), rim(k + 1, r, 5), rim(k, r, 5)], dark)
        s.poly([rim(k, r + 0.8, 4.6), rim(k + 1, r + 0.8, 4.6), rim(k + 1, r * 0.5, 9.4), rim(k, r * 0.5, 9.4)], color)
        s.poly([rim(k, r * 0.5, 9.4), rim(k + 1, r * 0.5, 9.4), rim(k + 1, 0.5, 14), rim(k, 0.5, 14)], color)
        bulb(g, rim(k, r + 0.85, 4.5), 0.26, NEON[k % 6])
        for f in (0.3, 0.6):
            bulb(g, V(rim(k, r + 0.9, 4.75)).lerp(V(rim(k, r * 0.5, 9.6)), f), 0.18, "ffe9b0")
    g.poly([(-2.4, -r - 0.05, 0), (2.4, -r - 0.05, 0), (2.4, -r - 0.05, 3.2), (0, -r - 0.05, 4.4), (-2.4, -r - 0.05, 3.2)], "ffc76b")
    beam(s, (0, 0, 13.5), (0, 0, 17), 0.12, "e8dcea", n=4)
    s.poly([(0, 0, 17), (2.4, 0, 16.4), (0, 0, 15.8)], "ffd23f")


def drop_tower(s, g, h=34.0):
    for x in (-1.2, 1.2):
        for y in (-1.2, 1.2):
            beam(s, (x, y, -1), (x, y, h), 0.18, "6f6aa8", n=4)
    for k in range(int(h / 2.6)):
        z = k * 2.6
        for a, b in (((-1.2, -1.2), (1.2, -1.2)), ((1.2, 1.2), (-1.2, 1.2)), ((1.2, -1.2), (1.2, 1.2)), ((-1.2, 1.2), (-1.2, -1.2))):
            beam(s, (*a, z), (*b, z + 2.6), 0.08, "6f6aa8", n=3)
        for x in (-1.45, 1.45):
            for y in (-1.45, 1.45):
                bulb(g, (x, y, z + 1.3), 0.24, NEON[k % 6])
    lathe(s, [(3.0, h * 0.62), (3.0, h * 0.62 + 1.6, "ff9f1c"), (1.6, h * 0.62 + 1.7, "ff9f1c")], "c9364f", n=8)
    lathe(g, [(3.05, h * 0.62 + 0.6), (3.05, h * 0.62 + 1.0)], "ffe9b0", n=8)
    lathe(s, [(2.6, h), (0, h + 3.4)], "c9364f", n=6)
    bulb(g, (0, 0, h + 4), 0.7, "ff5d8f")


def swings(s, g, h=11.0, r=6.5):
    """Chapéu mexicano: as cadeirinhas abertas pela volta."""
    lathe(s, [(2.2, -0.5), (1.6, 1.0, "8a3f6b"), (0.8, 1.2), (0.8, h - 1)], "5a4f9a", n=8)
    n = 14
    for k in range(n):
        a, b = math.tau * k / n, math.tau * (k + 1) / n
        rim = lambda t, rad, z: (rad * math.cos(t), rad * math.sin(t), z)  # noqa: E731
        s.poly([rim(a, r, h), rim(b, r, h), (0, 0, h + 2.6)], "3aa5c9" if k % 2 else "e8dcea")
        s.poly([rim(a, r, h), rim(b, r, h), rim(b, r, h - 0.9), rim(a, r, h - 0.9)], "ff9f1c" if k % 2 else "2f7fa8")
        bulb(g, rim(a, r + 0.05, h - 0.95), 0.2, "ffe9b0")
        seat = V(rim(a, r + 3.4, h - 5.6))
        beam(s, rim(a, r - 0.4, h - 0.5), seat, 0.04, "b9b4d6", n=3)
        box(s, tuple(seat - V((0.35, 0.35, 0.5))), tuple(seat + V((0.35, 0.35, 0.0))), NEON[k % 6])
    bulb(g, (0, 0, h + 3), 0.5, "4cc9f0")


def stall(s, g, color, label, snow=None):
    """Barraca de feira: balcão, toldo listrado e o letreiro aceso; a frente é -y."""
    w, d = 2.6, 1.9
    box(s, (-w, -d + 0.7, -1), (w, d, 1.0), "4f4785" if not snow else "8a5d38", color)
    box(s, (-w, d - 0.15, 1.0), (w, d, 3.0), "3f386f" if not snow else "6f4a2c")
    g.poly([(-w + 0.15, d - 0.2, 1.1), (w - 0.15, d - 0.2, 1.1), (w - 0.15, d - 0.2, 2.9), (-w + 0.15, d - 0.2, 2.9)], "ffd58a")
    for x in (-w, w):
        for y in (-d, d):
            beam(s, (x, y, -1), (x, y, 3.1), 0.09, "e8dcea" if not snow else "6f4a2c", n=3)
    for k in range(6):
        x0, x1 = -w - 0.3 + k * (2 * w + 0.6) / 6, -w - 0.3 + (k + 1) * (2 * w + 0.6) / 6
        shade = color if k % 2 else "f1e8f0"
        s.poly([(x0, -d - 0.6, 2.9), (x1, -d - 0.6, 2.9), (x1, 0, 4.0), (x0, 0, 4.0)], snow or shade)
        s.poly([(x0, d + 0.3, 3.0), (x1, d + 0.3, 3.0), (x1, 0, 4.0), (x0, 0, 4.0)], snow or shade)
        s.poly([(x0, -d - 0.6, 2.9), (x1, -d - 0.6, 2.9), ((x0 + x1) / 2, -d - 0.6, 2.35)], shade)
    if label:
        s.poly([(-w * 0.9, -0.62, 3.75), (w * 0.9, -0.62, 3.75), (w * 0.9, -0.62, 4.85), (-w * 0.9, -0.62, 4.85)], "23203f")
        text(g, label, (0, -0.68, 4.3), (1, 0, 0), (0, 0, 1), min(0.95, 7.6 / len(label)), "ffd23f", keep=0.35)
    else:
        for k in range(7):
            bulb(g, (-w + k * w / 3, -d - 0.65, 2.95), 0.17, NEON[k % 6])
    for k in range(5):
        a = -2 + k
        s.poly([(a - 0.24, -d + 1.0, 1.0), (a + 0.24, -d + 1.0, 1.0), (a + 0.24, -d + 1.0, 1.55), (a - 0.24, -d + 1.0, 1.55)], NEON[k])


def castle(s, g):
    """O castelo no fim da reta, com as janelas acesas."""
    stone, dark = "6a62a8", "575093"
    box(s, (-13, -3, -2), (13, 5, 9), stone, dark)
    for k in range(9):
        box(s, (-13 + k * 3.1, -3.2, 9), (-11.6 + k * 3.1, -2.0, 10.4), stone)
    g.poly([(-2.6, -3.05, -0.2), (2.6, -3.05, -0.2), (2.6, -3.05, 4.0), (0, -3.05, 6.0), (-2.6, -3.05, 4.0)], "ffc76b")
    for x, y, r, h, roof in ((-13, -2, 3.0, 15, "c9364f"), (13, -2, 3.0, 15, "c9364f"), (-6.5, 3, 2.6, 20, "3a6fc9"), (6.5, 3, 2.6, 20, "3a6fc9"), (0, 4, 3.6, 27, "8a3fb0")):
        lathe(s, [(r, -2), (r, h - 1), (r * 1.2, h), (r * 1.2, h + 1), (r * 1.3, h + 1, roof), (0, h + 1 + r * 3.0, roof)], stone, n=9, at=(x, y, 0))
        for z in np.arange(5, h - 2, 5.0):
            g.poly([(x - 0.5, y - r - 0.03, z), (x + 0.5, y - r - 0.03, z), (x + 0.5, y - r - 0.03, z + 1.5), (x, y - r - 0.03, z + 2.1), (x - 0.5, y - r - 0.03, z + 1.5)], "ffe08a")
        beam(s, (x, y, h + r * 3), (x, y, h + r * 3 + 3.4), 0.08, "e8dcea", n=3)
        s.poly([(x, y, h + r * 3 + 3.4), (x + 1.8, y, h + r * 3 + 2.8), (x, y, h + r * 3 + 2.2)], "ffd23f")
        for k in range(8):
            a = math.tau * k / 8
            bulb(g, (x + r * 1.28 * math.cos(a), y + r * 1.28 * math.sin(a), h + 0.9), 0.24, "ffe9b0")


def teacups(s, g, r=8.0):
    lathe(s, [(r, -0.5), (r, 0.4, "3a6fa8"), (0, 0.4, "3a6fa8")], "2f5a8f", n=16)
    for k in range(16):
        bulb(g, (r * math.cos(math.tau * k / 16), r * math.sin(math.tau * k / 16), 0.6), 0.18, NEON[k % 6])
    for k in range(6):
        a = math.tau * k / 6
        x, y = (r - 2.6) * math.cos(a), (r - 2.6) * math.sin(a)
        lathe(s, [(0.8, 0.5), (1.7, 1.9), (1.45, 1.9, "4a3f7a"), (0, 1.0, "4a3f7a")], NEON[k], n=9, at=(x, y, 0))


def night_tree(s, g, leaf, lights):
    beam(s, (0, 0, -0.5), (0, 0, 2.6), 0.2, "3f3340", n=5)
    blob(s, (0, 0, 3.9), 1.9, leaf, "2f6b62")
    for k in range(7):
        a, z = k * 2.4, 3.0 + k * 0.32
        r = 1.75 * math.cos((z - 3.9) / 1.5)
        bulb(g, (r * math.cos(a), r * math.sin(a), z), 0.13, lights[k % len(lights)])


def spline(keys, step, closed=True):
    """A curva lisa que passa por `keys`, em pontos a uns `step` m."""
    n = len(keys)
    pts = []
    for i in range(n if closed else n - 1):
        p0, p1, p2, p3 = (V(keys[(i + k) % n if closed else min(max(i + k, 0), n - 1)]) for k in (-1, 0, 1, 2))
        parts = max(2, round((p2 - p1).length / step))
        for k in range(parts):
            f = k / parts
            pts.append(0.5 * ((2 * p1) + (p2 - p0) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f + (3 * p1 - p0 - 3 * p2 + p3) * f ** 3))
    return pts if closed else pts + [V(keys[-1])]


def coaster(w, keys, step=3.0):
    """Montanha-russa fechada por `keys`, com pilares só onde não há pista embaixo."""
    pts = spline(keys, step)
    tr = w.track
    for i, p in enumerate(pts):
        q, prev = pts[(i + 1) % len(pts)], pts[i - 1]
        side = (q - prev).cross(V((0, 0, 1))).normalized() * 0.75
        after = (pts[(i + 2) % len(pts)] - p).cross(V((0, 0, 1))).normalized() * 0.75
        near = int(np.argmin(np.hypot(tr.p[:, 0] - p.x, tr.p[:, 1] - p.y)))
        away = tr.distance(p.x, p.y)
        assert away > EDGE + 1.5 or p.z - tr.p[near, 2] > 7.2, "a montanha-russa passa a %.1f m da pista" % (p.z - tr.p[near, 2])
        for f in (-1, 1):
            beam(w.scenery, p + side * f, q + after * f, 0.13, "ff5d8f", n=3)
        beam(w.scenery, p - V((0, 0, 0.6)), q - V((0, 0, 0.6)), 0.2, "c9417a", n=4)
        w.scenery.poly([p - side, p + side, p - V((0, 0, 0.6))], "c9417a")
        if i % 2:
            bulb(w.glow, p - V((0, 0, 0.95)), 0.24, NEON[i // 2 % 6])
        if i % 4 == 0 and away > EDGE + 1.2:
            beam(w.scenery, p - V((0, 0, 0.6)), (p.x, p.y, w.ground(p.x, p.y) - 1), 0.24, "e8dcea", n=5)
    return pts


def parque(track):
    w = World(track, 59)
    L, m = track.length, track.mark
    w.ground = lambda x, y: w.land(x, y)

    def paint(i, lane):
        if lane in (0, 6):
            return w.zebra(i, "ff4f7b", "f4f1ea") if abs(track.bend[i]) > 1 / 40 else "4a4580"
        if lane in (1, 5):
            return "f4f1ea"
        return "ffd23f" if lane == 3 and i % 4 < 2 else "464a66"

    w.surface(paint)
    w.walls(lambda i, s: ("5a4fa0" if i % 2 else "52478f", "3a3470"), lambda i: [(-1.6, "3a3470")])
    # A fita de luz no topo da mureta: é ela que desenha a curva no escuro.
    for i in range(track.n):
        for s, color in ((-1, "4cc9f0"), (1, "ff5d8f")):
            a, b, low, high = s * (HALF - 0.12), s * (HALF + 0.1), WALL_H - 0.06, WALL_H + 0.1
            w.glow.poly([w.edge(i, a, low), w.edge(i + 1, a, low), w.edge(i + 1, b, high), w.edge(i, b, high)], color)

    def colour(x, y, z):
        flat = (int(x // 8) + int(y // 8)) % 2
        if track.distance(x, y) > 42:
            return "24473f" if flat else "213f3a"
        return "4b4580" if flat else "443e77"
    w.terrain(colour, cell=11.0)

    # Os brinquedos, cada um no seu vão do traçado.
    def ride(maker, x, y, turn, size, *args):
        shape, lit = both(maker, *args)
        assert w.put(shape, x, y, turn, size, lit=lit), "%s não coube" % maker.__name__

    ride(ferris, 28.5, 62, 0, (33, 7))
    ride(castle, 6, 152, 0, (34, 13))
    ride(carousel, 88, 88, 0, (17, 17))
    ride(bigtop, 48, -42, -0.9, (31, 31))
    ride(swings, 42, -92, 0, (20, 20))
    ride(drop_tower, 143, 84, 0.4, (7, 7))
    ride(teacups, 108, -4, 0, (16, 16))
    track_line = coaster(w, [(172, -58, 4), (166, -34, 9), (184, -22, 15), (205, -2, 19), (214, 34, 21), (231, 54, 14), (246, 40, 10), (240, 10, 12),
                             (233, -20, 13), (238, -48, 5), (216, -72, 9), (190, -80, 5)])
    for k in range(5):
        a, b = track_line[34 + k], track_line[35 + k]
        c = (a + b) / 2 + V((0, 0, 0.75))
        t = (b - a).normalized()
        side = t.cross(V((0, 0, 1))).normalized()
        beam(w.scenery, c - t * 1.25, c + t * 1.25, 0.75, "ffd23f" if k else "ff9f1c", n=6)
        for f in (-0.35, 0.35):
            w.scenery.add(made(fan, NEON[(k + int(f > 0)) % 6]), c + side * f - V((0, 0, 0.1)), 0, 0.8)

    # As barracas nas retas, com a torcida na frente, e os varais por cima da pista.
    names = ["PIPOCA", "PESCARIA", "ALGODÃO DOCE", "TIRO AO ALVO", "PASTEL", "ARGOLAS", "MILHO", "CHURROS"]
    stalls = [both(stall, NEON[k % 6], names[k // 2] if k % 2 else "") for k in range(16)]
    turns = [0]

    def pick():
        turns[0] += 1
        solid, lit = stalls[turns[0] % 16]
        return solid, 6.4, 5.2, 1.0, lit
    for a, b, sides in ((0, m[1] - 24, (1, -1)), (m[0] + 20, L, (1, -1)), (m[3] + 14, m[4] - 12, (1,)), (m[8] + 18, m[9] - 18, (-1, 1)), (m[9] + 20, m[10] - 20, (-1,)),
                        (m[6] + 40, m[7] - 26, (1,)), (m[11] + 24, m[12] - 24, (-1, 1))):
        for side in sides:
            w.row(a, b, side, pick, 4.2, 3.4)
    shirts = NEON + ["f7f3ea", "e94b3c"]
    fans = [made(fan, c, skin) for c in shirts for skin in ("e2b48c", "8a5a3a")]
    for s in np.arange(4, L, 3.1):
        for side in (1, -1):
            if w.rnd.random() < 0.34:
                x, y, turn = w.beside(s, side, w.rnd.uniform(1.0, 2.6))
                w.put(w.rnd.choice(fans), x, y, turn, (0.7, 0.7), w.rnd.uniform(0.95, 1.2), margin=0.4)
    for a, b in ((14, m[1] - 24), (m[0] + 22, L - 20), (m[4] + 16, m[5] - 16), (m[6] + 24, m[7] - 24), (m[9] + 22, m[10] - 20), (m[11] + 24, m[12] - 22)):
        for s in np.arange(a, b, 17):
            garland(w, s, NEON, r=0.2)
    trees = [both(night_tree, "285a52", [color, "ffe9b0"]) for color in NEON[:4]]
    for s in np.arange(8, L, 12):
        for side in (1, -1):
            x, y, _ = w.beside(s, side, w.rnd.uniform(4, 10))
            solid, lit = w.rnd.choice(trees)
            w.put(solid, x, y, w.rnd.random() * 6, (3, 3), w.rnd.uniform(0.9, 1.3), margin=2.6, lit=lit)
    lo, hi = track.p[:, :2].min(axis=0) - 45, track.p[:, :2].max(axis=0) + 45
    grove = Soup()
    blob(grove, (0, 0, 2.6), 2.4, "21504a", flat=1.2)
    for _ in range(170):
        x, y = w.rnd.uniform(lo[0], hi[0]), w.rnd.uniform(lo[1], hi[1])
        w.put(grove.shape(), x, y, w.rnd.random() * 6, (3, 3), w.rnd.uniform(1.0, 1.6), margin=18)
    # A cidade ao fundo, só silhueta e janela acesa; a lua e as estrelas.
    cx, cy = (lo + hi) / 2
    for k in range(64):
        a = math.tau * k / 64
        r, h, wide = w.rnd.uniform(265, 300), w.rnd.uniform(16, 58), w.rnd.uniform(9, 14)
        c, u = V((cx + math.cos(a) * r, cy + math.sin(a) * r, -3)), V((-math.sin(a), math.cos(a), 0))
        w.scenery.poly([c - u * wide, c + u * wide, c + u * wide + V((0, 0, h)), c - u * wide + V((0, 0, h))], "2b2760" if k % 2 else "322d6b")
        near = c - V((math.cos(a), math.sin(a), 0)) * 0.5
        for _ in range(6):
            q = near + u * w.rnd.uniform(-wide * 0.75, wide * 0.75) + V((0, 0, w.rnd.uniform(0.2, 0.9) * h))
            w.glow.poly([q - u * 0.9, q + u * 0.9, q + u * 0.9 + V((0, 0, 1.6)), q - u * 0.9 + V((0, 0, 1.6))], w.rnd.choice(["ffd98a", "ffc76b", "9fc4ff"]))
    for _ in range(170):
        a, up = w.rnd.uniform(0, math.tau), math.asin(w.rnd.uniform(0.16, 0.95))
        d = V((math.cos(a) * math.cos(up), math.sin(a) * math.cos(up), math.sin(up)))
        u = d.cross(V((0, 0, 1))).normalized()
        v, c, r = u.cross(d), V((cx, cy, 0)) + d * 400, w.rnd.uniform(0.5, 1.15)
        w.glow.poly([c + u * r, c + v * r, c - u * r, c - v * r], w.rnd.choice(["ffffff", "cfd8ff", "ffe9c4"]))
    d = V((0.32, 0.82, 0.47)).normalized()
    u = d.cross(V((0, 0, 1))).normalized()
    v, c = u.cross(d), V((cx, cy, 0)) + d * 390
    w.glow.poly([c + (u * math.cos(math.tau * k / 20) + v * math.sin(math.tau * k / 20)) * 24 for k in range(20)], "f6efcf")
    for a, b, r in ((-8, 5, 5), (7, 8, 3.4), (4, -9, 6)):
        w.glow.poly([c - d + u * a + v * b + (u * math.cos(math.tau * k / 9) + v * math.sin(math.tau * k / 9)) * r for k in range(9)], "e2d8b0")
    w.chevrons("23203f", "ffd23f")
    w.start("5a4fa0", "ff4f7b", "f7f1e3", "CASCAPP")
    return w


# --- vila nevada -------------------------------------------------------------------

SNOW, SHADE = "e9f1f8", "d6e3f0"


def church(s, g):
    wall, roof = "efe3cf", "5a6f8f"
    box(s, (-5, -4, -2), (5, 14, 7), wall)
    for f in (-1, 1):
        s.poly([(f * 5.8, -4.6, 6.6), (0, -4.6, 12.4), (0, 14.6, 12.4), (f * 5.8, 14.6, 6.6)], SNOW)
        for y in (0, 4.5, 9):
            g.poly([(f * 5.05, y - 0.7, 2), (f * 5.05, y + 0.7, 2), (f * 5.05, y + 0.7, 4.6), (f * 5.05, y, 5.5), (f * 5.05, y - 0.7, 4.6)], "ffcf7a")
    for y in (-4, 14):
        s.poly([(-5, y, 7), (5, y, 7), (0, y, 12)], wall)
    box(s, (-2.4, -7.6, -2), (2.4, -2.8, 15), wall)
    lathe(s, [(3.6, 15), (1.9, 19.5, roof), (0, 26, SNOW)], roof, n=8, at=(0, -5.2, 0))
    g.poly([(-0.9, -7.66, 9.2), (0.9, -7.66, 9.2), (0.9, -7.66, 11.4), (0, -7.66, 12.6), (-0.9, -7.66, 11.4)], "ffcf7a")
    s.poly([(-1.1, -7.66, -0.2), (1.1, -7.66, -0.2), (1.1, -7.66, 2.8), (0, -7.66, 3.9), (-1.1, -7.66, 2.8)], "6b4530")
    beam(s, (0, -5.2, 25.6), (0, -5.2, 28.4), 0.12, "f2c230", n=4)
    beam(s, (-0.9, -5.2, 27.4), (0.9, -5.2, 27.4), 0.12, "f2c230", n=4)


def big_tree(s, g, h=20.0):
    """A árvore de Natal da praça."""
    beam(s, (0, 0, -1), (0, 0, 3), 0.8, "6b4a32", n=6)
    for k in range(5):
        z, r = 2.0 + k * (h - 4) / 5.4, 6.6 * (1 - k / 5.6)
        lathe(s, [(r, z), (r * 0.42, z + 3.6, "2f7a4a"), (0, z + 5.2, SNOW if k == 4 else "2f7a4a")], "276840", n=11)
        for j in range(11):
            a = math.tau * (j + k * 0.5) / 11
            bulb(g, (r * math.cos(a), r * math.sin(a), z - 0.1), 0.26, ("ff5a4d", "ffd23f", "5ab4ff", "ffffff")[(j + k) % 4])
    c = V((0, 0, h - 0.6))
    for turn in (0, math.pi / 2):
        u = V((math.cos(turn), math.sin(turn), 0))
        g.poly([c + (u * math.cos(math.pi / 2 + math.pi * k / 5) + V((0, 0, 1)) * math.sin(math.pi / 2 + math.pi * k / 5)) * (1.7 if k % 2 == 0 else 0.7)
                for k in range(10)], "ffe066")


def snowman(s, scarf):
    for z, r in ((0.75, 0.95), (2.0, 0.68), (2.95, 0.46)):
        blob(s, (0, 0, z), r, "dfe9f3", "f3f8fc", 0.95)
    lathe(s, [(0.62, 2.4), (0.5, 2.66)], scarf, n=6)
    lathe(s, [(0.66, 3.3), (0.36, 3.36), (0.36, 3.95)], "2b2a35", n=5)
    beam(s, (0, -0.4, 2.95), (0, -1.05, 2.9), 0.09, "f2902b", n=3)
    for x in (-0.17, 0.17):
        s.poly([(x - 0.06, -0.47, 3.05), (x + 0.06, -0.47, 3.05), (x + 0.06, -0.47, 3.18), (x - 0.06, -0.47, 3.18)], "23222a")
    for f in (-1, 1):
        beam(s, (f * 0.6, 0, 2.1), (f * 1.5, -0.2, 2.8), 0.05, "6b4a32", n=3)


def lantern(s, g):
    beam(s, (0, 0, -0.5), (0, 0, 3.4), 0.09, "2f3440", n=5)
    lathe(g, [(0.2, 3.4), (0.34, 4.1)], "ffd58a", n=6)
    lathe(s, [(0.46, 4.1), (0, 4.6)], SNOW, n=6)


def vila(track):
    w = World(track, 73)
    L, m = track.length, track.mark
    lake, wide = V((266, 34, 0)), (50, 64)
    ring = lambda x, y: math.hypot((x - lake.x) / wide[0], (y - lake.y) / wide[1])  # noqa: E731

    def ground(x, y):
        d = track.distance(x, y)
        rough = smooth((d - 11) / 26) * (1.7 + 1.6 * math.sin(x * 0.07 + 0.5) * math.cos(y * 0.06) + 0.8 * math.sin(x * 0.15 + y * 0.1))
        around = smooth((d - 40) / 90) * 26
        basin = 1 - smooth((ring(x, y) - 0.86) / 0.2)
        return (w.land(x, y) + rough + around) * (1 - basin) - 2.6 * basin

    w.ground = ground

    def paint(i, lane):
        if lane in (0, 6):
            return w.zebra(i, "d8424a", "f4f7fa") if abs(track.bend[i]) > 1 / 40 else SNOW
        if lane in (1, 5):
            return "c9d6e4"
        return "eef3f8" if lane == 3 and i % 4 < 2 else "66707f"

    w.surface(paint)
    w.walls(lambda i, s: (("8a93a6", "f6fafd") if i % 2 else ("7e879b", "f6fafd")), lambda i: [(-1.6, "aebccd")])

    def colour(x, y, z):
        flat = (int(x // 8) + int(y // 8)) % 2
        return (SNOW if flat else "e1ebf4") if track.distance(x, y) < 34 else (SHADE if flat else "cddbea")
    w.terrain(colour)

    # O lago gelado: a margem é o chão que desce; por cima, riscos de patins e rachaduras.
    ice = -0.95
    shore = [V((lake.x + wide[0] * 1.06 * math.cos(a), lake.y + wide[1] * 1.06 * math.sin(a), ice)) for a in (math.tau * k / 30 for k in range(30))]
    for r0, r1, shade in ((0.0, 0.45, "9fd0e8"), (0.45, 0.78, "abd8ed"), (0.78, 1.0, "bfe3f2")):
        for k in range(30):
            a, b = shore[k], shore[(k + 1) % 30]
            c = V((lake.x, lake.y, ice))
            w.scenery.poly([c.lerp(a, r0), c.lerp(a, r1), c.lerp(b, r1), c.lerp(b, r0)] if r0 else [c, c.lerp(a, r1), c.lerp(b, r1)], shade)
    for _ in range(16):
        a, r = w.rnd.uniform(0, math.tau), w.rnd.uniform(0.1, 0.75)
        p = V((lake.x + wide[0] * r * math.cos(a), lake.y + wide[1] * r * math.sin(a), ice + 0.04))
        turn = w.rnd.uniform(0, math.tau)
        for _ in range(4):
            q = p + V((math.cos(turn), math.sin(turn), 0)) * w.rnd.uniform(3, 7)
            n = (q - p).cross(V((0, 0, 1))).normalized() * 0.13
            w.scenery.poly([p - n, q - n, q + n, p + n], "eaf6fb")
            p, turn = q, turn + w.rnd.uniform(-0.8, 0.8)
    coats = ["e94b3c", "f2c230", "3a7be8", "3cb371", "d466a8", "f2902b"]
    fans = [made(fan, c, skin) for c in coats for skin in ("e2b48c", "8a5a3a")]
    for _ in range(26):
        a, r = w.rnd.uniform(0, math.tau), w.rnd.uniform(0.2, 0.85)
        w.scenery.add(w.rnd.choice(fans), (lake.x + wide[0] * r * math.cos(a), lake.y + wide[1] * r * math.sin(a), ice), 0, 1.15)
    for x, y, a in ((250, 58, 0.3), (250, 26, 0.3 + math.pi)):
        c, u, v = V((x, y, ice)), V((math.cos(a), math.sin(a), 0)), V((-math.sin(a), math.cos(a), 0))
        for p, q in ((c - u * 2, c - u * 2 + V((0, 0, 2.2))), (c + u * 2, c + u * 2 + V((0, 0, 2.2))), (c - u * 2 + V((0, 0, 2.2)), c + u * 2 + V((0, 0, 2.2)))):
            beam(w.scenery, p, q, 0.13, "d8424a", n=5)
        for p, q in ((c - u * 2 + V((0, 0, 2.2)), c - u * 2 + v * 1.4), (c + u * 2 + V((0, 0, 2.2)), c + u * 2 + v * 1.4)):
            beam(w.scenery, p, q, 0.06, "f4f7fa", n=3)
    for x, y, color in ((286, 62, "d8424a"), (292, 10, "3a7be8"), (268, -4, "f2c230")):
        shape, lit = both(chalet, color, "6b4530", "5a3d2a", w=3.4, d=3.4, h=2.2, snow=SNOW, lamp="ffcf7a")
        w.scenery.add(shape, (x, y, ice), 0.4)
        w.glow.add(lit, (x, y, ice), 0.4)

    # A praça: a árvore, a igreja e a feira de Natal.
    shape, lit = both(big_tree)
    assert w.put(shape, 98, 106, 0, (14, 14), lit=lit), "a árvore não coube"
    shape, lit = both(church)
    assert w.put(shape, 26, 118, math.radians(28), (12, 24), lit=lit), "a igreja não coube"
    names = ["CHOCOLATE", "QUENTÃO", "PANETONE", "GORROS", "BISCOITO", "CANELA"]
    fair = [both(stall, coats[k], name, SNOW) for k, name in enumerate(names)]
    for k in range(9):
        a = math.tau * k / 9 + 0.2
        solid, lit = fair[k % 6]
        w.put(solid, 98 + 14.5 * math.cos(a), 105 + 14.5 * math.sin(a), a + math.pi / 2, (6, 4.6), lit=lit, margin=2)

    # As ruas: chalés de telhado branco e janela acesa, dos dois lados.
    paint_box = [("d98a6a", "6b4530", 8, 2), ("f0dcc0", "6b4530", 7.5, 1), ("8fb3c9", "4f5f78", 8, 2), ("e3c06a", "6b4530", 8, 1), ("c96a5a", "5a3d2a", 9, 2),
                 ("a9c49a", "4f6650", 7.5, 2)]
    homes = [both(chalet, wall, "6b4530", timber, w=size, d=6.5, floors=f, snow=SNOW, lamp="ffcf7a") for wall, timber, size, f in paint_box]
    pick = lambda: (lambda h: (h[0], 9.6, 8.2, 1.0, h[1]))(w.rnd.choice(homes))  # noqa: E731
    # À direita, entre as curvas 2 e 5, o vão fica aberto para a praça.
    for a, b, side in ((0, m[7] - 16, -1), (0, m[2] - 6, 1), (m[5] - 4, m[7] - 16, 1)):
        w.row(a, b, side, pick, 3.8, 2.8)
    for side in (1, -1):
        w.row(m[0] + 10, L, side, pick, 3.8, 2.8)
        w.row(m[13] - 30, m[14] - 8, side, pick, 5.0, 3.4)
    shape, lit = both(lantern)
    for s in np.arange(10, m[7] - 20, 15):
        for side in (1, -1):
            x, y, turn = w.beside(s, side, 1.5)
            w.put(shape, x, y, turn, (0.8, 0.8), lit=lit, margin=0.6)
    for a, b in ((16, m[1] - 14), (m[1] + 14, m[2] - 8), (m[3] + 14, m[4] - 12), (m[4] + 16, m[5] - 12), (m[0] + 14, L - 14)):
        for s in np.arange(a, b, 16):
            garland(w, s, ["ff5a4d", "ffd23f", "5ab4ff", "7be08a"], post="4a5568", r=0.18)
    for s in np.arange(5, L, 4.2):
        for side in (1, -1):
            chance = w.rnd.random()
            x, y, turn = w.beside(s, side, w.rnd.uniform(1.0, 2.4))
            if chance < 0.22:
                w.put(w.rnd.choice(fans), x, y, turn, (0.7, 0.7), w.rnd.uniform(1.0, 1.2), margin=0.4)
            elif chance < 0.29:
                w.put(made(snowman, w.rnd.choice(coats)), x, y, turn, (1.9, 1.9), w.rnd.uniform(0.9, 1.15), margin=0.4)
            elif chance < 0.6:
                r = w.rnd.uniform(0.7, 1.3)
                w.put(made(boulder, r, "d3e0ee", "f3f8fc"), x, y, s, (2 * r, 2 * r), margin=0.2)

    # Os pinheiros nevados: na beira das curvas do lago e no miolo.
    woods = [(made(pine, "3f7a5c", "356b52", SNOW), 3.4), (made(pine, "4a876a", "3c7359", SNOW), 3.4)]
    for s in np.arange(m[7] - 10, L - 26, 5.0):
        for side in (1, -1):
            x, y, _ = w.beside(s, side, w.rnd.uniform(3.5, 12))
            shape, size = w.rnd.choice(woods)
            if ring(x, y) > 1.12:
                w.put(shape, x, y, w.rnd.random() * 6, (size, size), w.rnd.uniform(0.8, 1.35), margin=2.4)
    lo, hi = track.p[:, :2].min(axis=0) - 45, track.p[:, :2].max(axis=0) + 45
    distant = [(made(pine, "3f7a5c", "356b52", SNOW, True), 3.4), (made(pine, "4a876a", "3c7359", SNOW, True), 3.4)]
    for _ in range(300):
        x, y = w.rnd.uniform(lo[0], hi[0]), w.rnd.uniform(lo[1], hi[1])
        shape, size = w.rnd.choice(distant)
        if ring(x, y) > 1.15:
            w.put(shape, x, y, w.rnd.random() * 6, (size, size), w.rnd.uniform(0.9, 1.6), margin=9)
    ranges(w, [(255, 84, -10, "9fb8d0", "8fa9c4", "f1f6fb"), (335, 140, -10, "b0c8de", "a3bcd4", "eaf2f9"), (430, 185, -10, "bdd3e6", "b2cadf", "dce9f4")], 6)
    w.chevrons("23222a", "f2c230")
    w.start("8a5d38", "d8424a", "f7f1e3", "CASCAPP")
    return w


# --- as sete --------------------------------------------------------------------
#
# `corners` é [(x, y, raio)], `start` os metros da largada depois da curva 0 (a
# grade precisa de 23 m de reta atrás), `heights(m, L)` os pontos-chave da altura
# (m[i] é onde fica o meio da curva i), e `shots` os três pontos das fotos.

# `half` é a meia largura (m), `laps` as voltas da corrida e `shine` a força do sol na
# Godot e nas fotos (1 de dia).
# --- fliperama ------------------------------------------------------------------

# A rampa é uma cunha por cima do asfalto, da largura toda: sobe numa parábola e acaba no
# ar, e a pista continua embaixo. `KartHazards` tem a mesma conta. O pouso precisa de
# `LANDING` m de reta plana depois dela: é o maior salto, de rainha e com turbo.
RAMP_L = 10.0
RAMP_H = 2.0
LANDING = 42.0
GLASS_H = 14.0


def fliperama_pieces(track):
    """As peças, cada uma pela amostra da linha central: rampas `[amostra, comprimento, altura]`,
    placas `[amostra, lado]`, bumpers `[amostra, lado, raio]` e bolas de aço
    `[amostra, segundos de um lado ao outro, fase]`."""
    m, k = track.mark, lambda s: track.index(s)  # noqa: E731
    down = m[2] + 20   # a reta que desce, depois do primeiro U
    back = m[6] + 20   # a reta comprida da direita
    return {
        "ramps": [[k(s), RAMP_L, RAMP_H] for s in (52, down + 4, back + 6, back + 82)],
        "pads": [[k(s), side] for s, side in ((30, -3.5), (30, 3.5), (m[3] + 24, 0.0), (m[4] + 24, -4.0), (back + 62, 4.0), (m[8] + 20, 0.0),
                                              (m[10] + 22, -3.5))],
        "bumpers": [[k(s), side, 1.1] for s, side in ((m[4] + 40, 3.0), (m[4] + 50, -2.5), (m[4] + 60, 2.0), (m[5] + 34, -3.0), (m[5] + 42, 3.0),
                                                      (m[9] + 26, 0.0), (m[9] + 36, -4.0), (m[9] + 36, 4.0), (m[7] + 32, 2.5))],
        "balls": [[k(s), every, phase] for s, every, phase in ((122, 2.6, 0.0), (back + 142, 2.2, 0.5), (m[8] + 34, 2.4, 0.2), (m[11] + 28, 2.8, 0.7))],
    }


def check_leaps(track, ramps):
    """Da subida ao fim do pouso, a pista tem de ser reta e plana."""
    errors = []
    for i, length, _ in ramps:
        run = [(i + k) % track.n for k in range(int((length + LANDING) / STEP) + 1)]
        if max(abs(track.bend[k]) for k in run) > 1e-3 or np.ptp(track.p[run, 2]) > 0.05:
            errors.append("a rampa a %d m não tem pouso reto e plano" % track.s[i])
    print("  %d rampas: %s" % (len(ramps), "; ".join(errors) or "ok"))
    return errors


def pop_bumper(s, g, r, h, color):
    """O cogumelo do pinball, com o anel e as lâmpadas da aba acesos."""
    lathe(s, [(r * 0.62, -2), (r * 0.62, h * 0.6)], "e9e6f2", n=12)
    lathe(g, [(r * 0.65, h * 0.18), (r * 0.65, h * 0.36)], color, n=12)
    lathe(s, [(r * 0.5, h * 0.56), (r, h * 0.62, "f7f3ea"), (r, h * 0.76, color), (r * 0.72, h * 0.95, color), (r * 0.4, h, "f7f3ea"), (0, h * 1.02, color)], color, n=14)
    for k in range(14):
        a = math.tau * (k + 0.5) / 14
        bulb(g, (r * 1.02 * math.cos(a), r * 1.02 * math.sin(a), h * 0.69), r * 0.07, "fff1c2")


def steel(s, r):
    """A bola de aço: o reflexo da mesa está nas faixas de cor."""
    tones = ["4a4f63", "4a4f63", "6c7290", "8f96b3", "3f4358", "aeb6cc", "dfe5f2", "ffffff", "dfe5f2", "ffffff"]
    rings = [(r * math.sin(math.pi * k / 10), r - r * math.cos(math.pi * k / 10)) for k in range(11)]
    lathe(s, [rings[0]] + [(x, z, tones[k]) for k, (x, z) in enumerate(rings[1:])], tones[0], n=16)


def rubber_post(s, g, color):
    """O pino com borracha que acompanha a pista."""
    lathe(s, [(0.42, -1.2), (0.42, 0.95), (0.62, 1.0, "f7f3ea"), (0.5, 1.6, "f7f3ea"), (0, 1.75)], color, n=5)
    bulb(g, (0, 0, 2.0), 0.36, color)


def bank(s, g, word, color):
    """O painel de alvos: uma letra por alvo, com a lâmpada embaixo."""
    wide = len(word) * 2.6
    box(s, (-wide / 2 - 0.4, 0.2, -2), (wide / 2 + 0.4, 1.4, 4.6), "3a3470", "6f6aa8")
    for k, letter in enumerate(word):
        x = (k - (len(word) - 1) / 2) * 2.6
        box(s, (x - 1.15, -0.15, 0.9), (x + 1.15, 0.2, 4.3), color, "f7f3ea")
        text(s, letter, (x, -0.2, 2.6), (1, 0, 0), (0, 0, 1), 2.7, "f7f3ea", keep=0.6)
        g.poly([(x - 0.6, 0.1, 0.2), (x + 0.6, 0.1, 0.2), (x + 0.6, 0.1, 0.65), (x - 0.6, 0.1, 0.65)], "fff1c2")


def slingshot(s, g, color):
    """O triângulo de borracha, com o lado comprido virado para -y."""
    corners = [(-9, -4), (9, -4), (-5, 7)]
    for k, (x, y) in enumerate(corners):
        (x1, y1) = corners[(k + 1) % 3]
        s.poly([(x, y, -2), (x1, y1, -2), (x1, y1, 3.2), (x, y, 3.2)], color)
        g.poly([(x * 1.02, y * 1.02, 1.5), (x1 * 1.02, y1 * 1.02, 1.5), (x1 * 1.02, y1 * 1.02, 2.2), (x * 1.02, y * 1.02, 2.2)], "fff1c2")
        lathe(s, [(1.1, -2), (1.1, 3.6), (1.4, 3.7, "f7f3ea"), (1.4, 4.4, "f7f3ea"), (0, 4.8, "f7f3ea")], "8d89a6", n=8, at=(x, y, 0))
    s.poly([(x, y, 3.2) for x, y in corners], "f7f3ea")
    s.poly([(x * 0.7, y * 0.7, 3.25) for x, y in corners], color)


def flipper(s, g, color, length=42.0):
    """A palheta: gira na origem e aponta para +x."""
    big, small, high = 7.0, 3.4, 7.0
    rim = [(big * math.cos(a), big * math.sin(a)) for a in np.linspace(math.pi / 2, math.pi * 1.5, 9)]
    rim += [(length + small * math.cos(a), small * math.sin(a)) for a in np.linspace(-math.pi / 2, math.pi / 2, 7)]
    for k, (x, y) in enumerate(rim):
        x1, y1 = rim[(k + 1) % len(rim)]
        for lo, hi, shade in ((0, 2, "f7f3ea"), (2, 5, color), (5, high, "f7f3ea")):
            s.poly([(x, y, lo), (x1, y1, lo), (x1, y1, hi), (x, y, hi)], shade)
    s.poly([(x, y, high) for x, y in rim], "f7f3ea")
    s.poly([(x * 0.93 + 1, y * 0.7, high + 0.1) for x, y in rim], color)
    lathe(s, [(4, high), (4, high + 2), (0, high + 2.6)], "8d89a6", n=12)
    lathe(g, [(4.1, high + 0.5), (4.1, high + 1.3)], "fff1c2", n=12)


def plunger(s, g):
    """O lançador: a mola, a haste e o puxador, de pé para +y."""
    for k in range(9):
        c = V((0, -k * 2.6, 6))
        ring = [c + V((4 * math.cos(a), 0.18 * 2.6 * a / math.pi, 4 * math.sin(a))) for a in (math.tau * j / 10 for j in range(11))]
        for p, q in zip(ring, ring[1:]):
            beam(s, p, q, 0.55, "c9ced8", n=4)
    beam(s, (0, 5, 6), (0, -34, 6), 1.3, "8d89a6", n=8)
    box(s, (-5, 3, -1), (5, 6, 11.5), "e94b3c")
    ball_at = made(ball, 5.0, "e94b3c", "f7f3ea")
    s.add(ball_at, (0, -37, 1))
    for x in (-8, 8):
        box(s, (x - 0.6, -32, -1), (x + 0.6, 34, 4), "6f6aa8", "8d89a6")
        g.poly([(x - 0.4, -32, 4.1), (x + 0.4, -32, 4.1), (x + 0.4, 34, 4.1), (x - 0.4, 34, 4.1)], "4cc9f0")


def cabinet(s, g, color, screen):
    """Outra máquina do salão, ao fundo, de frente para -y."""
    box(s, (-22, 0, -60), (22, 40, 60), "2b2760")
    box(s, (-24, -6, 60), (24, 40, 78), "322d6b")
    # A folga é grande de propósito: a 450 m, a profundidade do celular não separa 20 cm.
    g.poly([(-21, -7.5, 63), (21, -7.5, 63), (21, -7.5, 75), (-21, -7.5, 75)], color)
    g.poly([(-17, -1.5, 22), (17, -1.5, 22), (17, -1.5, 52), (-17, -1.5, 52)], screen)
    for x in (-23, 23):
        g.poly([(x - 0.6, -1.5, -40), (x + 0.6, -1.5, -40), (x + 0.6, -1.5, 60), (x - 0.6, -1.5, 60)], color)


def wire_ramp(w, keys, color, balls=()):
    """O trilho de arame por cima da mesa, com as bolas que descem por ele."""
    pts = spline(keys, 3.4, False)
    tr = w.track
    for i, p in enumerate(pts[:-1]):
        q = pts[i + 1]
        side = (q - p).cross(V((0, 0, 1))).normalized()
        near, away = int(np.argmin(np.hypot(tr.p[:, 0] - p.x, tr.p[:, 1] - p.y))), tr.distance(p.x, p.y)
        assert away > EDGE + 1.5 or p.z - tr.p[near, 2] > 9, "o trilho passa a %.1f m da pista em %s" % (p.z - tr.p[near, 2], p)
        after = (pts[min(i + 2, len(pts) - 1)] - q).cross(V((0, 0, 1)))
        after = after.normalized() if after.length > 1e-6 else side
        for x, z in ((-1.5, 1.6), (-0.9, 0), (0.9, 0), (1.5, 1.6)):
            beam(w.scenery, p + side * x + V((0, 0, z)), q + after * x + V((0, 0, z)), 0.14, "c9ced8" if z else color, n=3)
        if i % 2 == 0:
            hoop = [p + side * x + V((0, 0, z)) for x, z in ((-1.5, 1.6), (-0.9, 0), (0.9, 0), (1.5, 1.6))]
            for a, b in zip(hoop, hoop[1:]):
                beam(w.scenery, a, b, 0.12, "8d89a6", n=3)
            bulb(w.glow, p - V((0, 0, 0.5)), 0.34, color)
        if i % 5 == 0 and away > EDGE + 1.2:
            beam(w.scenery, p, (p.x, p.y, w.ground(p.x, p.y) - 1.5), 0.3, "6f6aa8", n=5)
    for f in balls:
        w.scenery.add(made(steel, 1.5), pts[int(f * (len(pts) - 1))])


def fliperama(track):
    """Uma mesa de pinball por dentro. O que se usa ou se evita na pista tem cor só dele:
    laranja é rampa, verde é turbo, rosa é bumper e a faixa de perigo é onde a bola cruza."""
    w = World(track, 53)
    pieces, m, L = fliperama_pieces(track), track.mark, track.length
    up = V((0, 0, 1))

    def paint(i, lane):
        if lane in (0, 6):
            return w.zebra(i, "ff4f7b", "f4f1ea") if abs(track.bend[i]) > 1 / 40 else "5a4fa0"
        if lane in (1, 5):
            return "f4f1ea"
        return "9a93d6" if lane == 3 and i % 4 < 2 else ("454270", "413e6a")[i // 4 % 2]

    w.surface(paint)
    w.walls(lambda i, s: ("8d89a6" if i % 2 else "817d9c", "c9ced8"), lambda i: [(-1.6, "3a3470")])
    for i in range(track.n):
        for s, color in ((-1, "4cc9f0"), (1, "c77dff")):
            a, b, low, high = s * (HALF - 0.12), s * (HALF + 0.1), WALL_H - 0.06, WALL_H + 0.1
            w.glow.poly([w.edge(i, a, low), w.edge(i + 1, a, low), w.edge(i + 1, b, high), w.edge(i, b, high)], color)

    # As rampas: a cunha, as setas acesas, a borda e o vidro que segura quem salta.
    for i0, length, height in pieces["ramps"]:
        n = 10
        base, along, right = track.p[i0], V((*track.t[i0], 0)), V((*track.r[i0], 0))
        spot = lambda d, side, z: V(base) + up * z + along * d + right * side  # noqa: E731
        rise = lambda d: height * (d / length) ** 2 + 0.01  # noqa: E731
        for k in range(n):
            a, b = length * k / n, length * (k + 1) / n
            za, zb = rise(a), rise(b)
            for c in range(7):
                x0, x1 = -HALF + 2 * HALF * c / 7, -HALF + 2 * HALF * (c + 1) / 7
                w.road.poly([spot(a, x0, za), spot(a, x1, za), spot(b, x1, zb), spot(b, x0, zb)], "ff9f1c" if k % 2 else "f28a12")
            for s in (-1, 1):
                w.wall.poly([spot(a, s * EDGE, za), spot(b, s * EDGE, zb), spot(b, s * EDGE, 0), spot(a, s * EDGE, 0)], "c96a10")
                w.wall.poly([spot(a, s * HALF, za), spot(b, s * HALF, zb), spot(b, s * EDGE, zb), spot(a, s * EDGE, za)], "ffd23f")
        w.road.poly([spot(length, -EDGE, 0), spot(length, EDGE, 0), spot(length, EDGE, height), spot(length, -EDGE, height)], "b5541f")
        for d in (2.2, 4.8, 7.4):
            for x in (-4.4, 0, 4.4):
                for s in (-1, 1):
                    q = [(d - 0.7, s * 1.5), (d - 0.1, s * 1.5), (d + 0.9, 0), (d + 0.3, 0)]
                    w.glow.poly([spot(e, x + y, rise(e) + 0.05) for e, y in q], "fff1c2")
        w.glow.poly([spot(length - 0.5, -HALF, rise(length - 0.5) + 0.05), spot(length - 0.5, HALF, rise(length - 0.5) + 0.05),
                     spot(length, HALF, height + 0.05), spot(length, -HALF, height + 0.05)], "ffffff")
        for s in (-1, 1):
            far = length + LANDING
            w.glass.poly([spot(0, s * HALF, 0), spot(far, s * HALF, 0), spot(far, s * HALF, GLASS_H), spot(0, s * HALF, GLASS_H)], "ffffff")
            # A placa com a seta para cima, que se vê antes da rampa.
            q = spot(4, s * (EDGE + 1.6), 0)
            beam(w.scenery, q - up * 2, q + up * 3.4, 0.2, "8d89a6", n=4)
            w.scenery.poly([q + right * x * 1.1 + up * z - along * 0.05 for x, z in ((-1, 3.0), (1, 3.0), (1, 5.6), (-1, 5.6))], "23203f")
            for z in (3.3, 4.25):
                for e in (-1, 1):
                    w.glow.poly([q - along * 0.12 + right * x * e + up * (z + y) for x, y in ((0.85, 0), (0.85, 0.5), (0, 1.2), (0, 0.7))], "ff9f1c")

    for i, side in pieces["pads"]:
        at, along, right = track.at(track.s[i], side, 0.04), V((*track.t[i], 0)), V((*track.r[i], 0))
        climb = (track.p[(i + 1) % track.n, 2] - track.p[i - 1, 2]) / (2 * track.length / track.n)
        spot = lambda d, x, z=0.0: at + along * d + right * x + up * (d * climb + z)  # noqa: E731
        w.scenery.poly([spot(-1.6, -1.7), spot(-1.6, 1.7), spot(1.6, 1.7), spot(1.6, -1.7)], "145a44")
        for d in (-1.2, -0.3, 0.6):
            for x in (-1, 1):
                w.glow.poly([spot(d, x * 1.4, 0.02), spot(d + 0.45, x * 1.4, 0.02), spot(d + 0.95, 0, 0.02), spot(d + 0.5, 0, 0.02)], "3dffa8")

    for i, side, r in pieces["bumpers"]:
        at = track.at(track.s[i], side)
        lathe(w.wall, [(r, -0.3), (r, 0.7), (r * 1.15, 0.8, "f7f3ea"), (r * 1.15, 1.1), (r * 0.7, 1.35), (0.01, 1.4, "f7f3ea")], "ff4f7b", 14, at)
        lathe(w.glow, [(r * 1.03, 0.2), (r * 1.03, 0.55)], "ffd1df", 14, at)
        lathe(w.glow, [(r * 1.18, 0.86), (r * 1.18, 1.04)], "ff8fb0", 14, at)

    # Onde a bola de aço cruza: a canaleta, a faixa de perigo e um sinal vermelho de cada lado.
    for i, *_ in pieces["balls"]:
        along, right = V((*track.t[i], 0)), V((*track.r[i], 0))
        climb = (track.p[(i + 1) % track.n, 2] - track.p[i - 1, 2]) / (2 * track.length / track.n)
        spot = lambda d, x, z=0.04: V(track.p[i]) + along * d + right * x + up * (d * climb + z)  # noqa: E731
        w.scenery.poly([spot(-1, -HALF), spot(-1, HALF), spot(1, HALF), spot(1, -HALF)], "2a2748")
        for d in (-1.9, 1.0):
            for k in range(10):
                x, wide = -HALF + k * HALF / 5, HALF / 5
                w.glow.poly([spot(d, x), spot(d, x + wide), spot(d + 0.9, x + wide), spot(d + 0.9, x)], "ffd23f" if k % 2 else "23222a")
        for s in (-1, 1):
            q = spot(0, s * (EDGE + 1.0), 0)
            lathe(w.scenery, [(0.7, -1.5), (0.7, 2.4), (1.0, 2.5, "f7f3ea"), (1.0, 2.8, "f7f3ea")], "8d89a6", 8, q)
            lathe(w.glow, [(0.85, 2.8), (0.7, 3.6), (0, 3.9)], "ff3b30", 8, q)

    # O tampo pintado: anéis em volta dos cogumelos grandes e raios que saem do ralo.
    towers = [(31, 74, 8, "ff5d8f"), (18, 42, 6, "4cc9f0"), (43, 40, 6, "ffd23f"), (92, 62, 8, "4cc9f0"), (79, 100, 6.5, "ff5d8f"), (106, 104, 6.5, "ffd23f"),
              (156, 74, 8, "c77dff"), (147, 20, 6.5, "ff5d8f"), (166, -58, 7, "4cc9f0")]

    def colour(x, y, z):
        near = min(math.hypot(x - a, y - b) - r for a, b, r, _ in towers)
        if near < 24:
            return ("5b3f9c", "3a3488", "7a3f92")[int(max(near, 0) // 6) % 3]
        ray = math.atan2(y + 185, x - 92) / math.tau * 44
        return "2f2b6e" if int(ray) % 2 else "292560"
    w.terrain(colour, cell=6.0)

    for x, y, r, color in towers:
        solid, lit = both(pop_bumper, r, r * 1.35, color)
        assert w.put(solid, x, y, 0, (2 * r, 2 * r), lit=lit), "o cogumelo em %d, %d não coube" % (x, y)
    for x, y, turn, color in ((30, 8, 0.2, "3ddc97"), (92, 24, math.pi, "ff9f1c"), (152, -20, 1.2, "3ddc97"), (92, -78, 0, "ff5d8f")):
        solid, lit = both(slingshot, color)
        assert w.put(solid, x, y, turn, (20, 14), lit=lit), "o triângulo em %d, %d não coube" % (x, y)
    for x, y, r in ((44, 92, 4.5), (172, 40, 5), (24, -22, 5), (150, -88, 4.5), (-32, -66, 6)):
        assert w.put(made(steel, r), x, y, 0, (2 * r, 2 * r)), "a bola em %d, %d não coube" % (x, y)
    solid, lit = both(plunger)
    assert w.put(solid, -32, -112, 0, (18, 78), lit=lit), "o lançador não coube"
    solid, lit = both(flipper, "ff4f7b")
    w.scenery.add(solid, (34, -168, -4), 0.42)
    w.glow.add(lit, (34, -168, -4), 0.42)
    w.scenery.add(solid, (150, -168, -4), math.pi - 0.42)
    w.glow.add(lit, (150, -168, -4), math.pi - 0.42)

    wire_ramp(w, [(-34, 20, 6), (-32, 52, 12), (-14, 78, 16), (14, 84, 16), (34, 98, 13), (50, 70, 9), (33, 56, 5)], "4cc9f0", (0.3, 0.62))
    wire_ramp(w, [(178, -20, 5), (160, 4, 10), (172, 40 + 14, 14), (150, 48, 16), (122, 44, 17), (96, 40, 14), (78, 60, 10), (74, 84, 6)], "ff9f1c", (0.35, 0.75))
    wire_ramp(w, [(214, 40, 6), (216, 0, 12), (204, -40, 15), (176, -34, 14), (160, -40, 9), (146, -56, 5)], "ff5d8f", (0.5,))

    # Os painéis de alvos ao longo da pista e os pinos de borracha entre eles.
    banks = [both(bank, word, color) + (len(word) * 2.6 + 0.8,) for word, color in (
        ("TURBO", "e0457a"), ("CASCAPP", "2f8fc4"), ("BONUS", "2f9a6c"), ("JACKPOT", "8a52c9"), ("TILT", "d9482f"), ("MULTIBOLA", "c98a1c"))]
    turns = [0]

    def pick():
        turns[0] += 1
        solid, lit, wide = banks[turns[0] % len(banks)]
        return solid, wide * 1.7, 1.8, 1.0, lit
    for a, b, sides in ((6, m[1] - 20, (1, -1)), (m[0] + 16, L - 4, (-1,)), (m[2] + 14, m[3] - 16, (1, -1)), (m[4] + 16, m[5] - 18, (1, -1)),
                        (m[6] + 16, m[7] - 20, (1, -1)), (m[8] + 14, m[9] - 14, (1,)), (m[10] + 10, m[11] - 10, (-1,))):
        for side in sides:
            w.row(a, b, side, pick, 4.0, 2.6)
    posts = [both(rubber_post, color) for color in NEON]
    for k, s in enumerate(np.arange(3, L, 7.5)):
        for side in (1, -1):
            x, y, turn = w.beside(s, side, 1.7)
            solid, lit = posts[(k // 2 + (side > 0) * 2) % 6]
            w.put(solid, x, y, turn, (1.3, 1.3), margin=0.5, lit=lit)
    # As lâmpadas do tampo.
    for k in range(220):
        x, y = w.rnd.uniform(-52, 242), w.rnd.uniform(-150, 165)
        dome = Soup()
        r = w.rnd.uniform(0.9, 1.7)
        lathe(dome, [(r, -0.1), (0, 0.6)], NEON[k % 6], n=8)
        if w.free(x, y, 0, 2 * r, 2 * r, 3.0):
            w.boxes.append((x, y, 0, 2 * r, 2 * r))
            w.glow.add(dome.shape(), (x, y, w.ground(x, y)))

    # A caixa da mesa: as laterais de madeira, o avental das palhetas e o placar.
    for x, s in ((-62, 1), (252, -1)):
        box(w.scenery, (min(x, x - s * 8), -205, -12), (max(x, x - s * 8), 205, 15), "7a3b2e", "a65a3f")
        w.glow.poly([(x + s * 0.2, -205, 10), (x + s * 0.2, 205, 10), (x + s * 0.2, 205, 11.4), (x + s * 0.2, -205, 11.4)], "ff5d8f")
    box(w.scenery, (-62, -213, -12), (252, -192, 13), "3a2f7d", "4b3f96")
    text(w.scenery, "CASCAPP", (95, -191.7, 4), (-1, 0, 0), up, 13, "ffd23f")
    for x in (-10, 200):
        w.scenery.poly([(x - 26, -191.7, -4), (x + 26, -191.7, -4), (x + 26, -191.7, 11), (x - 26, -191.7, 11)], "f7f3ea")
        for z in (8, 5, 2, -1):
            w.scenery.poly([(x - 21, -191.4, z - 0.5), (x + 21 - z, -191.4, z - 0.5), (x + 21 - z, -191.4, z + 0.5), (x - 21, -191.4, z + 0.5)], "8d89a6")
    y, x0, x1, z0, z1 = 210, -62, 252, -12, 128
    box(w.scenery, (x0 - 6, y + 0.5, z0), (x1 + 6, y + 14, z1 + 6), "23203f")
    # Os raios do placar, que saem de trás do nome.
    c = V((95, y, 78))
    rim = [(x0 + (x1 - x0) * k / 12, z1) for k in range(12)] + [(x1, z1 - (z1 - 26) * k / 6) for k in range(6)]
    rim += [(x1 - (x1 - x0) * k / 12, 26) for k in range(12)] + [(x0, 26 + (z1 - 26) * k / 6) for k in range(6)]
    for k, (x, z) in enumerate(rim):
        xn, zn = rim[(k + 1) % len(rim)]
        w.glow.poly([c, (x, y, z), (xn, y, zn)], "6a2f8f" if k % 2 else "4a2a86")
    for r, color in ((62, "c23a78"), (55, "3a2378")):
        y -= 0.5
        w.glow.poly([(95 + r * 2.0 * math.cos(math.tau * k / 28), y, 78 + r * 0.62 * math.sin(math.tau * k / 28)) for k in range(28)], color)
    text(w.glow, "FLIPERAMA", (95 + 1.6, y - 0.5, 76.4), (1, 0, 0), up, 36, "ff4f7b")
    text(w.glow, "FLIPERAMA", (95, y - 1.0, 78), (1, 0, 0), up, 36, "ffe066")
    w.scenery.poly([(x0, 209, z0), (x1, 209, z0), (x1, 209, 26), (x0, 209, 26)], "1a1730")
    text(w.glow, "JOGADOR 1", (0, 208.5, 14), (1, 0, 0), up, 13, "ff9f1c")
    text(w.glow, "8.250.300", (100, 208.5, 14), (1, 0, 0), up, 19, "ff9f1c")
    text(w.glow, "BOLA 3", (208, 208.5, 14), (1, 0, 0), up, 13, "ff9f1c")
    for k in range(40):
        for z in (27.5, z1 + 2):
            bulb(w.glow, (x0 + (x1 - x0) * (k + 0.5) / 40, 207.5, z), 1.5, "fff1c2" if k % 2 else "ff9f1c")
    # O salão de fliperamas em volta, só silhueta e tela acesa.
    screens = ["3ddc97", "4cc9f0", "ff9f1c", "ff5d8f"]
    for k in range(18):
        a = math.tau * (k + 0.5) / 18
        if abs(a - math.pi / 2) < 0.5:
            continue
        x, y = 95 + 390 * math.cos(a), 400 * math.sin(a)
        solid, lit = both(cabinet, NEON[k % 6], screens[k % 4])
        w.scenery.add(solid, (x, y, 0), a - math.pi / 2, 1.2)
        w.glow.add(lit, (x, y, 0), a - math.pi / 2, 1.2)
    w.chevrons("23203f", "ffd23f")
    w.start("8d89a6", "c77dff", "f7f3ea", "FLIPERAMA")
    return w


TRACKS = {
    "fliperama": {
        "title": "Fliperama gigante", "sky": "1b1838", "ambient": ("b9b4dc", 0.6), "sun": 3.0, "shine": 0.7, "build": fliperama,
        "pieces": fliperama_pieces, "half": 7.0, "laps": 2,
        # A mesa do pinball: a reta do lançador, dois U com salto e o fundo cheio de bumpers.
        "corners": [(0, -112, 22), (0, 112, 23), (62, 112, 23), (62, -8, 20), (122, 4, 20), (122, 118, 22), (190, 118, 24), (190, -112, 23),
                    (128, -104, 20), (120, -46, 18), (62, -52, 18), (54, -112, 18)],
        "start": 32,
        "heights": lambda m, L: [(m[1], 0), (m[2] - 5, 4), (m[3] - 12, 4), (m[4], 0), (m[5], 5), (m[7] - 14, 5), (m[9], 0), (m[0], 0)],
        "shots": lambda m, L: [40, m[2] + 16, m[4] + 30],
    },
    "serra": {
        "title": "Serra", "sky": "a9d4ea", "ambient": ("d3dde6", 0.6), "sun": 3.2, "build": serra, "half": 6.0, "laps": 2,
        # Sobe em três rampas ligadas por grampos, cruza o alto (o túnel) e desce em zigue-zague.
        "corners": [(0, -95, 20), (0, 100, 17), (168, 104, 14.5), (168, 72, 14.5), (42, 66, 14.5), (42, 34, 14.5), (232, 42, 19), (252, -45, 21),
                    (195, -88, 20), (146, -26, 19), (92, -84, 19), (58, -34, 15), (36, -128, 17)],
        "start": 36,
        "heights": lambda m, L: [(m[1] + 10, 0), (m[2], 4.5), (m[4], 9), (m[6] - 90, 14), (m[7], 14), (m[9], 8), (m[11], 3), (m[0] - 5, 0)],
        "shots": lambda m, L: [L - 13, m[5] + 45, m[6] + 18],
    },
    "parque": {
        "title": "Parque à noite", "sky": "1d1a45", "ambient": ("a9a6dc", 0.6), "sun": 3.2, "shine": 0.5, "build": parque, "half": 7.0, "laps": 2,
        # Larga e rápida: dois U de raio longo em volta das atrações e uma reta de 180 m.
        "corners": [(0, -120, 23), (0, 108, 23), (50, 112, 23), (62, 18, 21), (122, 34, 21), (112, 128, 23), (166, 140, 23), (184, 2, 22), (252, 12, 23),
                    (262, -78, 23), (176, -112, 22), (112, -48, 21), (60, -146, 22)],
        "start": 36,
        "heights": lambda m, L: [(m[2], 0), (m[3], 0), (m[5] - 20, 6), (m[6] + 25, 6), (m[7] - 5, 0), (m[9], 0), (m[11], 3), (m[12], 0)],
        "shots": lambda m, L: [40, m[7] + 8, m[11] + 25],
    },
    "vila": {
        "title": "Vila nevada", "sky": "bcd8ec", "ambient": ("cfdcf0", 0.6), "sun": 2.7, "build": vila, "half": 6.0, "laps": 2,
        # As esquinas da vila primeiro; depois a margem do lago, em curvas abertas.
        "corners": [(0, -92, 16), (0, 76, 14), (62, 76, 14), (62, 138, 14), (134, 138, 15), (134, 52, 15), (196, 46, 16), (212, 122, 20), (284, 132, 23),
                    (334, 66, 30), (322, -22, 28), (252, -66, 23), (190, -18, 20), (128, -92, 20), (66, -58, 18)],
        "start": 30,
        "heights": lambda m, L: [(m[2], 0), (m[4], 6), (m[5], 6), (m[7], 0), (m[11], 0), (m[13], 3), (m[0], 0)],
        "shots": lambda m, L: [L - 13, m[3] + 10, m[9] + 10],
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
    sun.energy, sun.angle, sun.color = spec["sun"] * spec.get("shine", 1.0), math.radians(1), (1.0, 0.96, 0.88)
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
    for name, soup in (("road_ghost", world.ghost), ("wall_ghost", world.glass)):
        if soup.faces:
            out.append(to_object(name, soup, mat))
            out[-1].hide_render = True
    for kind, src, paint in (("scenery", world.scenery, mat), ("glow", world.glow, glow_material())):
        chunks = {}
        for face, color in zip(src.faces, src.colors):
            pts = [src.verts[i] for i in face]
            # As faces enormes (mar, mesa) ficam num bloco só delas.
            wide = max(max(p[k] for p in pts) - min(p[k] for p in pts) for k in (0, 1))
            key = "far" if wide > CHUNK else "%d_%d" % tuple(int(sum(p[k] for p in pts) / len(pts) // CHUNK) + 5 for k in (0, 1))
            chunks.setdefault(key, Soup()).poly(pts, color)
        out += [to_object("%s_%s" % (kind, key), soup, paint) for key, soup in sorted(chunks.items())]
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
        if "pieces" in spec:
            failed |= bool(check_leaps(track, spec["pieces"](track)["ramps"]))
        data = {"title": spec["title"], "sky": spec["sky"], "ambient": spec["ambient"][0],
                "width": 2 * half, "laps": laps, **({"sun": spec["shine"]} if "shine" in spec else {}),
                **({"pieces": spec["pieces"](track)} if "pieces" in spec else {}),
                "points": [[round(float(v), 3) for v in (x, z, -y)] for x, y, z in track.p]}
        if "--layout" in args:
            continue
        kit.reset()
        _texts.clear()
        world = spec["build"](track)
        if world.clashes():
            print("  %d faixas do asfalto no mesmo plano do cenário" % world.clashes())
            failed = True
        with open(os.path.join(ASSETS, name + ".json"), "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, ensure_ascii=False)
        objs = objects(world)
        near, far = (sum(pair[k].tris() for pair in world.blocks.values()) for k in (0, 1))
        print("  triângulos: pista %d, mureta %d, cenário %d, brilho %d, prédios %d (de longe, %d); %d blocos" % (
            world.road.tris() + world.ghost.tris(), world.wall.tris(), world.scenery.tris(), world.glow.tris(), near, far, len(objs)))
        print("  no pior ponto a câmera pega %d triângulos (a %d m da largada)" % heaviest(track, objs))
        light(bpy.context.scene, spec)
        sheet(name, track, spec)
        to_srgb(objs)
        # O exportador só leva a cor do vértice pelo material da pista; a Godot troca os dois.
        for obj in objs:
            obj.data.materials[0] = objs[0].data.materials[0]
        kit.export(objs, os.path.join(ASSETS, name + ".glb"))
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
