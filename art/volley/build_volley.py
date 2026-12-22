"""Gera a praia e a bola do vôlei do Cascapp.

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python art/volley/build_volley.py

Plano "2026-12-22 - Cascapp vôlei de praia arcade" no vault, Fase 3. Saídas:
- assets/volley/beach.glb   `ground` (areia, mar e sombras pintadas), `props` (o que
  fica em volta), `net` (postes e fita), `foam` (a espuma) e `crowd` (quem assiste):
  os dois últimos a cena move;
- assets/volley/ball.glb    a bola, raio 1, em três cores para o giro aparecer.

A malha, a cor nos vértices e os modelos de praia vêm do kit das pistas do kart
(`art/kart/build_tracks.py`). As medidas são as de `core/volley_sim.gd`, em metros;
aqui o ponto (x, z) da Godot é escrito como lá e vira (x, -z) só na saída.

O meio do fundo fica vazio de propósito: é por ali que a bola passa na tela, vista
da câmera parada. O cenário vai para os lados. A câmera olha para baixo: no fundo da
areia só aparece o que tem menos de uns 3 m, e por isso tudo aqui é baixo.
"""

import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(ROOT, "art", "kart"))
import build_tracks as bt  # noqa: E402  só as funções
from build_tracks import Soup, beam, box, lathe, made  # noqa: E402

ASSETS = os.path.join(ROOT, "assets", "volley")
HALF_X, HALF_Z, NET_H = 6.0, 3.0, 2.0
SHORE = -9.0  # o z da Godot em que a areia vira mar

SAND, COURT, WET = "f0d79c", "f8e6b8", "d9bd82"
SHADE = "d8b878"  # a areia na sombra
RND = random.Random(7)


def flat(s, x0, x1, z0, z1, y, color):
    s.poly([(x0, -z1, y), (x1, -z1, y), (x1, -z0, y), (x0, -z0, y)], color)


def blob(s, x, z, rx, rz, y, color, n=14, wobble=0.0):
    """Uma mancha deitada: sombra pintada ou ondulação da areia."""
    points = []
    for k in range(n):
        a = math.tau * k / n
        r = 1.0 + wobble * RND.uniform(-1, 1)
        points.append((x + rx * r * math.cos(a), -z + rz * r * math.sin(a), y))
    s.poly(points, color)


def shore(x):
    """A linha da água, ondulada."""
    return SHORE + 0.35 * math.sin(x * 0.35) + 0.2 * math.sin(x * 0.9 + 1.0)


def strip(s, near, far, y, color, step=1.0, reach=26.0):
    """Faixa entre duas linhas z(x), ao longo da praia."""
    x = -reach
    while x < reach:
        a, b = x, x + step
        s.poly([(a, -near(a), y), (b, -near(b), y), (b, -far(b), y), (a, -far(a), y)], color)
        x = b


def ground():
    s = Soup()
    strip(s, lambda x: 14.0, lambda x: shore(x) + 1.5, 0.0, SAND)
    strip(s, lambda x: shore(x) + 1.5, lambda x: shore(x) - 0.4, 0.0, WET)
    strip(s, shore, lambda x: shore(x) - 2.6, 0.012, "7fd6d8")
    strip(s, lambda x: shore(x) - 2.6, lambda x: shore(x) - 6.0, 0.012, "45b5cf")
    strip(s, lambda x: shore(x) - 6.0, lambda x: -46.0, 0.012, "2f9cc4")
    # Ondulações da areia fora da quadra, bem claras: não podem parecer sombra de bola.
    for _ in range(34):
        x, z = RND.uniform(-17, 17), RND.uniform(-6.6, 7.5)
        if abs(x) < HALF_X + 1.6 and abs(z) < HALF_Z + 1.0:
            continue
        blob(s, x, z, RND.uniform(0.5, 1.3), RND.uniform(0.12, 0.25), 0.006, RND.choice(["e9cd8e", "f5dfa9"]), 10, 0.12)
    flat(s, -HALF_X, HALF_X, -HALF_Z, HALF_Z, 0.012, COURT)
    w = 0.06
    for side in (-1, 1):
        z = side * HALF_Z
        flat(s, -HALF_X - w, HALF_X + w, z - w, z + w, 0.02, "2f6fd6")
        x = side * HALF_X
        flat(s, x - w, x + w, -HALF_Z, HALF_Z, 0.02, "2f6fd6")
    return s


def net():
    s = Soup()
    end = HALF_Z + 0.35
    for side in (-1, 1):
        y = side * end
        beam(s, (0, y, 0), (0, y, NET_H + 0.18), 0.06, "8a5a33", n=8)
        lathe(s, [(0.13, 0.0), (0.13, 1.35, "e94b3c"), (0.0, 1.4, "e94b3c")], "e94b3c", n=8, at=(0, y, 0))
        lathe(s, [(0.09, NET_H + 0.18), (0.0, NET_H + 0.32, "f2c230")], "f2c230", n=8, at=(0, y, 0))
        # A antena, na linha lateral, e a corda até a estaca.
        beam(s, (0, side * HALF_Z, NET_H), (0, side * HALF_Z, NET_H + 0.7), 0.025, "e94b3c", n=4)
        beam(s, (0, y, NET_H), (0, side * (end + 1.1), 0.0), 0.015, "f4f1ea", n=3)
    box(s, (-0.03, -end, NET_H - 0.1), (0.03, end, NET_H), "ffd23f")
    box(s, (-0.02, -end, NET_H - 0.95), (0.02, end, NET_H - 0.88), "ffd23f")
    # A malha: vista de lado é uma linha, mas aparece nas pontas pela perspectiva.
    k = -end
    while k < end:
        box(s, (-0.008, k, NET_H - 0.9), (0.008, k + 0.02, NET_H - 0.08), "fbfaf5")
        k += 0.3
    for row in range(1, 4):
        z = NET_H - 0.9 + row * 0.2
        box(s, (-0.008, -end, z), (0.008, end, z + 0.018), "fbfaf5")
    return s


def foam():
    s = Soup()
    strip(s, lambda x: shore(x) + 0.28, lambda x: shore(x) - 0.1 - 0.12 * math.sin(x * 1.7), 0.02, "ffffff")
    for k, off in enumerate((-2.2, -4.6, -7.4)):
        x = -24.0 + k * 2.3
        while x < 24:
            for j in range(4):
                a, b = x + j, x + j + 1
                za, zb = (off + SHORE + 0.18 * math.sin(t * 1.1 + k) for t in (a, b))
                wa, wb = (0.16 * math.sin(math.pi * i / 4) for i in (j, j + 1))
                s.poly([(a, -za - wa, 0.02), (a, -za, 0.02), (b, -zb, 0.02), (b, -zb - wb, 0.02)][::-1], "e9fbfb")
            x += 8.5 + k
    return s


# --- em volta -------------------------------------------------------------------

def lifeguard(s):
    """A cadeira alta do salva-vidas."""
    for x in (-0.7, 0.7):
        for y in (-0.7, 0.7):
            beam(s, (x, y, 0), (x * 0.7, y * 0.7, 2.1), 0.07, "f4f1ea", n=4)
    for z in (0.6, 1.1, 1.6):
        k = 1 - 0.3 * z / 2.1
        beam(s, (-0.7 * k, -0.7 * k, z), (0.7 * k, -0.7 * k, z), 0.045, "f4f1ea", n=4)
    box(s, (-0.75, -0.75, 2.1), (0.75, 0.75, 2.22), "e94b3c")
    box(s, (-0.6, 0.45, 2.22), (0.6, 0.6, 3.1), "e94b3c")
    for x in (-0.6, 0.6):
        beam(s, (x, 0.5, 2.2), (x, 0.5, 3.9), 0.04, "f4f1ea", n=4)
        beam(s, (x, -0.55, 2.2), (x, -0.55, 3.7), 0.04, "f4f1ea", n=4)
    s.poly([(-0.9, -0.9, 3.7), (0.9, -0.9, 3.7), (0.9, 0.8, 3.95), (-0.9, 0.8, 3.95)], "f2c230")


def board(s, color, stripe):
    """Prancha fincada na areia."""
    outline = [(0.0, 0.0), (0.22, 0.25), (0.3, 0.8), (0.28, 1.4), (0.16, 1.85), (0.0, 2.05)]
    left = [(-x, z) for x, z in reversed(outline[1:-1])]
    ring = outline + left
    for y, order in ((-0.035, 1), (0.035, -1)):
        s.poly([(x, y, z) for x, z in ring[::order]], color)
        s.poly([(x, y * 1.2, z) for x, z in [(-0.05, 0.1), (0.05, 0.1), (0.05, 1.95), (-0.05, 1.95)][::order]], stripe)
    for (xa, za), (xb, zb) in zip(ring, ring[1:] + ring[:1]):
        s.poly([(xa, -0.035, za), (xb, -0.035, zb), (xb, 0.035, zb), (xa, 0.035, za)], stripe)


def cooler(s, body):
    box(s, (-0.4, -0.25, 0), (0.4, 0.25, 0.42), body)
    box(s, (-0.43, -0.28, 0.42), (0.43, 0.28, 0.52), "f7f3ea")


def towel(s, a, b):
    for k in range(5):
        y0, y1 = -0.9 + 0.36 * k, -0.9 + 0.36 * (k + 1)
        s.poly([(-0.42, y0, 0.03), (0.42, y0, 0.03), (0.42, y1, 0.03), (-0.42, y1, 0.03)], b if k % 2 else a)


def fan(s, shirt, skin, hair, up):
    """Quem assiste: sentado na areia, feito de poucas faces, olhando a quadra (-y)."""
    lathe(s, [(0.26, 0.0), (0.24, 0.35, shirt), (0.13, 0.62, shirt)], shirt, n=6)
    for x in (-0.12, 0.12):
        beam(s, (x, 0, 0.12), (x * 1.6, -0.38, 0.3), 0.075, "3a4a6b", n=4)
        beam(s, (x * 1.6, -0.38, 0.3), (x * 1.6, -0.6, 0.03), 0.06, skin, n=4)
        hand = (x * 4.2, -0.1, 1.05) if up else (x * 1.9, -0.36, 0.42)
        beam(s, (x * 1.5, 0, 0.55), hand, 0.065, skin, n=5)
    verts, faces = bt.ICO
    for r, z, y, color in ((0.17, 0.82, 0.0, skin), (0.18, 0.86, 0.04, hair)):
        for face in faces:
            s.poly([(verts[i][0] * r, y + verts[i][1] * r, z + verts[i][2] * r) for i in face], color)


def props():
    """Devolve o cenário em volta, quem assiste e as sombras pintadas deles."""
    s, crowd, shadows = Soup(), Soup(), Soup()

    def put(shape, x, z, turn=0.0, scale=1.0, shade=None, into=s):
        into.add(shape, (x, -z, 0), turn, scale)
        if shade:
            # O sol da cena joga a sombra para a direita e para o fundo.
            r, h = shade
            blob(shadows, x + 0.17 * h, z - 0.38 * h, r + 0.12 * h, r * 0.7 + 0.25 * h, 0.009, SHADE)

    put(made(bt.kiosk, "e94b3c"), -12.6, -6.4, 0.3, 0.68, (2.0, 1.8))
    put(made(lifeguard), 10.6, -6.6, -0.35, 0.74, (0.7, 1.8))
    for x, z, turn, a, b in ((-8.9, -6.6, 0.4, "f2c230", "2f7fd1"), (13.6, -5.4, 2.4, "e94b3c", "f7f3ea"),
                             (-11.4, -2.6, 0.2, "3cb371", "f7f3ea"), (12.4, -1.2, 2.9, "d466a8", "f2c230")):
        put(made(bt.parasol, a, b), x, z, turn, 0.9, (1.3, 1.6))
    for x, z, size, turn in ((-15.2, -3.2, 2.6, 0.5), (-7.4, -7.7, 2.1, 2.0), (-10.2, -7.9, 2.3, 4.4), (15.2, -3.0, 2.6, 3.0), (12.9, -7.4, 2.2, 1.1), (7.0, -7.8, 2.1, 4.0)):
        put(bt.city("palmeira"), x, z, turn, size, (0.9, 1.8))
    for x, z, turn, a, b in ((9.0, -5.9, 0.25, "3a7be8", "f7f3ea"), (8.4, -6.0, -0.1, "f2c230", "e94b3c"), (-11.0, -5.0, 0.3, "ff8a5c", "f7f3ea")):
        put(made(board, a, b), x, z, turn, 0.95, (0.25, 1.0))
    looks = [("e94b3c", "c98a5e", "3b2a20", 1), ("f2c230", "8a5a3c", "1f1a18", 0), ("3cb371", "f0c39a", "a8622c", 0),
             ("3a7be8", "7a4a30", "1f1a18", 1), ("d466a8", "e2ab80", "5a3420", 0), ("ff8a5c", "f0c39a", "d9b04a", 1)]
    for (x, z), look in zip(((-8.6, -4.3), (-9.5, -4.0), (-8.9, -5.3), (8.7, -4.4), (9.6, -4.1), (9.2, -5.1)), looks):
        put(made(fan, *look), x, z, 0.55 if x < 0 else -0.55, 1.15, (0.4, 0.5), crowd)
    put(made(cooler, "3a7be8"), -10.4, -3.8, 0.3, 1.0, (0.45, 0.3))
    put(made(cooler, "e94b3c"), 10.5, -3.6, -0.4, 1.0, (0.45, 0.3))
    for x, z, turn, a, b in ((-9.6, 1.6, 0.25, "3cb371", "f7f3ea"), (9.9, 1.2, -0.3, "e94b3c", "f2c230")):
        put(made(towel, a, b), x, z, turn)
    # Boias da área de banho.
    for x in range(-14, 15, 4):
        lathe(s, [(0.0, -0.05), (0.2, 0.08, "ff8a3c"), (0.0, 0.3, "ff8a3c")], "ff8a3c", n=6, at=(x, 12.6, 0))
    return s, crowd, shadows


# --- a bola ---------------------------------------------------------------------

def ball(n=18, m=12):
    """Raio 1, com gomos em espiral de três cores."""
    s = Soup()
    colors = ("f7c928", "2f6fd6", "ffffff")
    at = lambda i, j: (math.sin(math.pi * j / m) * math.cos(math.tau * i / n), math.sin(math.pi * j / m) * math.sin(math.tau * i / n), -math.cos(math.pi * j / m))  # noqa: E731
    for j in range(m):
        for i in range(n):
            quad = [at(i, j), at(i + 1, j), at(i + 1, j + 1), at(i, j + 1)]
            if j == 0:
                quad = [quad[0], quad[2], quad[3]]
            elif j == m - 1:
                quad = quad[:3]
            s.poly(quad, colors[((i + j // 2) // 3) % 3])
    return s


def main():
    os.makedirs(ASSETS, exist_ok=True)
    bt.kit.reset()
    mat = bt.vertex_material()
    floor = ground()
    around, crowd, shadows = props()
    floor.add(shadows.shape())
    parts = {"ground": floor, "props": around, "crowd": crowd, "net": net(), "foam": foam()}
    objs = [bt.to_object(name, soup, mat) for name, soup in parts.items()]
    print("  triângulos:", ", ".join("%s %d" % (name, soup.tris()) for name, soup in parts.items()))
    bt.to_srgb(objs)
    bt.kit.export(objs, os.path.join(ASSETS, "beach.glb"))
    bt.kit.reset()
    obj = bt.to_object("ball", ball(), bt.vertex_material())
    for face in obj.data.polygons:
        face.use_smooth = True
    print("  bola:", ball().tris())
    bt.to_srgb([obj])
    bt.kit.export([obj], os.path.join(ASSETS, "ball.glb"))


if __name__ == "__main__":
    main()
