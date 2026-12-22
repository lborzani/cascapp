"""Gera os cenários e a bola do vôlei do Cascapp.

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python art/volley/build_volley.py
    ... build_volley.py -- snow            só um cenário (sem nome: todos e a bola)

Plano "2026-12-22 - Cascapp vôlei de praia arcade" no vault, Fase 3, e
"2026-12-22 - Cascapp vôlei toques e cenários", Fase 2. Saídas:
- assets/volley/<nome>.glb  um por cenário (SCENES): `ground` (chão e sombras
  pintadas), `props` (o que fica em volta), `net` (postes e fita), `crowd` (quem
  assiste) e, onde há mar, `foam` (a espuma): os dois últimos a cena move;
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


def court(s, floor, line):
    """A quadra, igual em todo cenário: o piso e as quatro linhas."""
    flat(s, -HALF_X, HALF_X, -HALF_Z, HALF_Z, 0.012, floor)
    w = 0.06
    for side in (-1, 1):
        z = side * HALF_Z
        flat(s, -HALF_X - w, HALF_X + w, z - w, z + w, 0.02, line)
        x = side * HALF_X
        flat(s, x - w, x + w, -HALF_Z, HALF_Z, 0.02, line)


def around_court(x, z):
    """Encostado na quadra: ali o chão fica liso, para nada parecer sombra de bola."""
    return abs(x) < HALF_X + 1.6 and abs(z) < HALF_Z + 1.0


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
        if around_court(x, z):
            continue
        blob(s, x, z, RND.uniform(0.5, 1.3), RND.uniform(0.12, 0.25), 0.006, RND.choice(["e9cd8e", "f5dfa9"]), 10, 0.12)
    court(s, COURT, "2f6fd6")
    return s


def net(post="8a5a33", pad="e94b3c", tip="f2c230", tape="ffd23f"):
    s = Soup()
    end = HALF_Z + 0.35
    for side in (-1, 1):
        y = side * end
        beam(s, (0, y, 0), (0, y, NET_H + 0.18), 0.06, post, n=8)
        lathe(s, [(0.13, 0.0), (0.13, 1.35, pad), (0.0, 1.4, pad)], pad, n=8, at=(0, y, 0))
        lathe(s, [(0.09, NET_H + 0.18), (0.0, NET_H + 0.32, tip)], tip, n=8, at=(0, y, 0))
        # A antena, na linha lateral, e a corda até a estaca.
        beam(s, (0, side * HALF_Z, NET_H), (0, side * HALF_Z, NET_H + 0.7), 0.025, "e94b3c", n=4)
        beam(s, (0, y, NET_H), (0, side * (end + 1.1), 0.0), 0.015, "f4f1ea", n=3)
    box(s, (-0.03, -end, NET_H - 0.1), (0.03, end, NET_H), tape)
    box(s, (-0.02, -end, NET_H - 0.95), (0.02, end, NET_H - 0.88), tape)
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


def stage(color):
    """O que fica em volta, quem assiste, as sombras pintadas deles (em `color`) e o
    `put` que põe um modelo no lugar."""
    s, crowd, shadows = Soup(), Soup(), Soup()

    def put(shape, x, z, turn=0.0, scale=1.0, shade=None, into=s):
        into.add(shape, (x, -z, 0), turn, scale)
        if shade:
            # O sol da cena joga a sombra para a direita e para o fundo.
            r, h = shade
            blob(shadows, x + 0.17 * h, z - 0.38 * h, r + 0.12 * h, r * 0.7 + 0.25 * h, 0.009, color)

    return s, crowd, shadows, put


# Quem assiste: roupa, pele, cabelo, de braço para cima; e onde, dos dois lados.
LOOKS = [("e94b3c", "c98a5e", "3b2a20", 1), ("f2c230", "8a5a3c", "1f1a18", 0), ("3cb371", "f0c39a", "a8622c", 0),
         ("3a7be8", "7a4a30", "1f1a18", 1), ("d466a8", "e2ab80", "5a3420", 0), ("ff8a5c", "f0c39a", "d9b04a", 1)]
SEATS = ((-8.6, -4.3), (-9.5, -4.0), (-8.9, -5.3), (8.7, -4.4), (9.6, -4.1), (9.2, -5.1))


def props():
    s, crowd, shadows, put = stage(SHADE)
    put(made(bt.kiosk, "e94b3c"), -12.6, -6.4, 0.3, 0.68, (2.0, 1.8))
    put(made(lifeguard), 10.6, -6.6, -0.35, 0.74, (0.7, 1.8))
    for x, z, turn, a, b in ((-8.9, -6.6, 0.4, "f2c230", "2f7fd1"), (13.6, -5.4, 2.4, "e94b3c", "f7f3ea"),
                             (-11.4, -2.6, 0.2, "3cb371", "f7f3ea"), (12.4, -1.2, 2.9, "d466a8", "f2c230")):
        put(made(bt.parasol, a, b), x, z, turn, 0.9, (1.3, 1.6))
    for x, z, size, turn in ((-15.2, -3.2, 2.6, 0.5), (-7.4, -7.7, 2.1, 2.0), (-10.2, -7.9, 2.3, 4.4), (15.2, -3.0, 2.6, 3.0), (12.9, -7.4, 2.2, 1.1), (7.0, -7.8, 2.1, 4.0)):
        put(bt.city("palmeira"), x, z, turn, size, (0.9, 1.8))
    for x, z, turn, a, b in ((9.0, -5.9, 0.25, "3a7be8", "f7f3ea"), (8.4, -6.0, -0.1, "f2c230", "e94b3c"), (-11.0, -5.0, 0.3, "ff8a5c", "f7f3ea")):
        put(made(board, a, b), x, z, turn, 0.95, (0.25, 1.0))
    for (x, z), look in zip(SEATS, LOOKS):
        put(made(fan, *look), x, z, 0.55 if x < 0 else -0.55, 1.15, (0.4, 0.5), crowd)
    put(made(cooler, "3a7be8"), -10.4, -3.8, 0.3, 1.0, (0.45, 0.3))
    put(made(cooler, "e94b3c"), 10.5, -3.6, -0.4, 1.0, (0.45, 0.3))
    for x, z, turn, a, b in ((-9.6, 1.6, 0.25, "3cb371", "f7f3ea"), (9.9, 1.2, -0.3, "e94b3c", "f2c230")):
        put(made(towel, a, b), x, z, turn)
    # Boias da área de banho.
    for x in range(-14, 15, 4):
        lathe(s, [(0.0, -0.05), (0.2, 0.08, "ff8a3c"), (0.0, 0.3, "ff8a3c")], "ff8a3c", n=6, at=(x, 12.6, 0))
    return s, crowd, shadows


def beach():
    floor = ground()
    around, crowd, shadows = props()
    floor.add(shadows.shape())
    return {"ground": floor, "props": around, "crowd": crowd, "net": net(), "foam": foam()}


# --- luau -----------------------------------------------------------------------

def dusk(s, k=(0.26, 0.25, 0.55)):
    """A mesma cena de noite: a cor escurece e azula. O fogo entra depois."""
    s.colors = [tuple(c * f for c, f in zip(color, k)) for color in s.colors]
    return s


def flame(s, r, h, z):
    lathe(s, [(r * 0.6, z), (r, z + h * 0.28, "fff0a0"), (r * 0.6, z + h * 0.6, "ffc93a"), (0.0, z + h, "ff8a2a")], "fff0a0", n=6)


def torch(s):
    beam(s, (0, 0, 0), (0, 0, 1.55), 0.05, "6b4426", n=5)
    lathe(s, [(0.06, 1.45), (0.13, 1.7, "8a5a33")], "8a5a33", n=6)
    flame(s, 0.13, 0.55, 1.68)


def bonfire(s):
    for k in range(7):
        a = math.tau * k / 7
        lathe(s, [(0.16, 0.0), (0.13, 0.16, "5d5a72"), (0.0, 0.2, "6b6884")], "5d5a72", n=5, at=(0.75 * math.cos(a), 0.75 * math.sin(a), 0))
    for k in range(5):
        a = math.tau * k / 5
        beam(s, (0.55 * math.cos(a), 0.55 * math.sin(a), 0.05), (-0.08 * math.cos(a), -0.08 * math.sin(a), 0.75), 0.08, "5a3420", n=5)
    flame(s, 0.42, 1.35, 0.15)


def luau():
    floor = ground()
    # A quadra fica mais clara que a areia em volta: é onde a bola se lê.
    dusk(floor, (0.12, 0.115, 0.6))
    court(floor, "9186bd", "f7e6b4")
    around, crowd, shadows, put = stage("3d3566")
    put(made(bt.kiosk, "e94b3c"), -12.6, -6.4, 0.3, 0.68)
    for x, z, size, turn in ((-15.2, -3.2, 2.6, 0.5), (-7.4, -7.7, 2.1, 2.0), (-10.2, -7.9, 2.3, 4.4), (15.2, -3.0, 2.6, 3.0), (12.9, -7.4, 2.2, 1.1), (7.0, -7.8, 2.1, 4.0)):
        put(bt.city("palmeira"), x, z, turn, size)
    for x, z, turn, a, b in ((-11.0, -5.0, 0.3, "ff8a5c", "f7f3ea"), (14.0, -4.6, -0.2, "f2c230", "3a7be8")):
        put(made(board, a, b), x, z, turn, 0.95)
    dusk(around)
    glow = Soup()
    # A luz do fogo na areia: três manchas, uma dentro da outra.
    def lit(x, z, r):
        for k, color in ((1.0, "7d5a80"), (0.68, "a86f66"), (0.4, "e8a052")):
            blob(glow, x, z, r * k, r * k * 0.8, 0.008 + 0.001 * (1 - k), color, 16)
    fire = (11.0, -5.4)
    lit(*fire, 3.0)
    put(made(bonfire), *fire)
    for x, z in ((-7.6, -4.2), (-3.2, -5.6), (3.2, -5.6), (7.6, -3.8), (-9.4, 1.4), (9.4, 1.4)):
        lit(x, z, 1.0)
        put(made(torch), x, z)
    # As lampadinhas do quiosque e entre os coqueiros.
    for a, b in (((-14.6, -5.0, 1.9), (-10.4, -5.0, 1.9)), ((-10.2, -7.9, 2.5), (-7.4, -7.7, 2.3))):
        for k in range(9):
            f = k / 8
            x, z, y = (p + (q - p) * f for p, q in zip(a, b))
            verts, faces = bt.ICO
            for face in faces:
                around.poly([(x + verts[i][0] * 0.07, -z + verts[i][1] * 0.07, y - 1.4 * f * (1 - f) + verts[i][2] * 0.07) for i in face], ("ffe28a", "ff9a6a", "9be8c8")[k % 3])
    # O caminho da lua no mar, fora do meio da tela.
    for k in range(9):
        z = -10.4 - k * 0.95
        blob(glow, -4.6 + 0.35 * math.sin(k * 2.1), z, 0.6 + 0.16 * k, 0.13, 0.03, "cfd6f2", 10, 0.1)
    # Quem assiste senta em volta da fogueira e na esteira do outro lado.
    for (x, z), look in zip(((9.3, -4.6), (9.4, -6.2), (12.7, -4.9), (-8.8, -5.2), (-9.8, -4.8), (-9.4, -3.6)), LOOKS):
        put(made(fan, *look), x, z, 0.75 if x < 0 else (-0.75 if x > 12 else 0.6), 1.15, None, crowd)
    dusk(crowd, (0.62, 0.52, 0.62))
    floor.add(shadows.shape())
    floor.add(glow.shape())
    return {"ground": floor, "props": around, "crowd": crowd, "net": net("6b4a5a", "c2453f", "f2c230", "ffd23f"), "foam": dusk(foam(), (0.42, 0.5, 0.85))}


# --- a praça --------------------------------------------------------------------

def bench(s):
    for x in (-0.8, 0.8):
        box(s, (x - 0.06, -0.25, 0), (x + 0.06, 0.25, 0.42), "3a3f4b")
        beam(s, (x, 0.22, 0.4), (x, 0.34, 0.95), 0.05, "3a3f4b", n=4)
    for y in (-0.2, 0.02):
        box(s, (-1.0, y, 0.42), (1.0, y + 0.18, 0.48), "b5733c")
    for z in (0.6, 0.8):
        box(s, (-1.0, 0.24, z), (1.0, 0.3, z + 0.14), "b5733c")


def car(s, paint):
    """Fusquinha de poucas faces, de lado para a câmera."""
    box(s, (-1.35, -0.6, 0.28), (1.35, 0.6, 0.78), paint)
    lo, hi = [(-0.95, 0.55), (0.75, 0.55)], [(-0.6, 0.45), (0.45, 0.45)]
    base = [(lo[0][0], -0.55), (lo[1][0], -0.55), (lo[1][0], 0.55), (lo[0][0], 0.55)]
    roof = [(hi[0][0], -0.45), (hi[1][0], -0.45), (hi[1][0], 0.45), (hi[0][0], 0.45)]
    for k in range(4):
        j = (k + 1) % 4
        s.poly([(*base[k], 0.78), (*base[j], 0.78), (*roof[j], 1.28), (*roof[k], 1.28)], "bfe3ee")
    s.poly([(*q, 1.28) for q in roof], paint)
    for x in (-0.85, 0.85):
        for y in (-0.62, 0.62):
            beam(s, (x, y - 0.08, 0.28), (x, y + 0.08, 0.28), 0.28, "2b2d36", n=10)
            for q in (y - 0.08, y + 0.08):
                s.poly([(x + 0.28 * math.cos(math.tau * k / 10), q, 0.28 + 0.28 * math.sin(math.tau * k / 10)) for k in range(10)], "3b3e49")
                s.poly([(x + 0.13 * math.cos(math.tau * k / 8), q + math.copysign(0.01, y), 0.28 + 0.13 * math.sin(math.tau * k / 8)) for k in range(8)], "e8e6de")


def planter(s):
    box(s, (-1.1, -0.3, 0), (1.1, 0.3, 0.4), "c9b79a", "7a5236")
    for k in range(6):
        verts, faces = bt.ICO
        x, r, color = -0.85 + k * 0.34, 0.24 + 0.05 * (k % 2), ("4f8f3f", "5fa24c")[k % 2]
        for face in faces:
            s.poly([(x + verts[i][0] * r, verts[i][1] * r, 0.52 + verts[i][2] * r) for i in face], color)


def plaza():
    s = Soup()
    walk, tile, shade = "dccdb0", "d3c3a4", "b3a183"
    flat(s, -26, 26, -6.6, 14, 0.0, walk)
    # A calçada em xadrez largo, quase da mesma cor.
    for i in range(-13, 13):
        for j in range(-4, 7):
            if (i + j) % 2 and not around_court(i * 2 + 1, j * 2 + 1):
                flat(s, i * 2, i * 2 + 2, max(j * 2, -6.6), j * 2 + 2, 0.004, tile)
    # O piso pintado da quadra, com a faixa em volta.
    flat(s, -HALF_X - 1.5, HALF_X + 1.5, -HALF_Z - 1.2, HALF_Z + 1.2, 0.008, "e59a5c")
    court(s, "7cc4bd", "fbfaf5")
    # O meio-fio, a rua e a calçada de lá.
    flat(s, -26, 26, -6.9, -6.6, 0.01, "f4f1ea")
    flat(s, -26, 26, -10.3, -6.9, 0.0, "5a5d68")
    for k in range(-9, 10):
        flat(s, k * 2.4 - 0.7, k * 2.4 + 0.7, -8.68, -8.54, 0.006, "f2c230")
    flat(s, -26, 26, -10.6, -10.3, 0.01, "f4f1ea")
    flat(s, -26, 26, -30, -10.6, 0.0, "cdbf9f")
    # O gramado do meio: o fundo da bola é liso.
    flat(s, -5.2, 5.2, -30, -11.2, 0.01, "86bd63")
    around, crowd, shadows, put = stage(shade)
    for name, x, size in (("casario_0", -8.2, 3.9), ("casario_1", -13.2, 3.9), ("casario_2", -18.2, 3.9), ("casario_2", 13.6, 3.9), ("casario_1", 18.6, 3.9)):
        put(bt.city(name), x, -12.4, 0.0, size)
    put(bt.city("boteco"), 8.4, -13.0, 0.0, 4.6)
    for x, z, size, name in ((-10.6, -5.6, 2.9, "ipe_amarelo"), (13.2, -5.4, 3.0, "ipe_roxo"), (-14.6, -2.6, 3.0, "ipe_roxo"), (14.8, -1.6, 2.9, "ipe_amarelo")):
        put(bt.city(name), x, z, x, size, (0.8, 1.6))
    for x in (-3.6, 3.6):
        put(bt.city("ipe_amarelo" if x > 0 else "ipe_roxo"), x, -14.2, x, 2.0)
    for x in (-7.0, 7.0):
        put(made(bt.lamp_post), x, -6.1, 0.0, 0.5, (0.1, 1.6))
    put(made(car, "f2c230"), -9.6, -9.6, 0.0, 1.0)
    put(made(car, "3a7be8"), 12.4, -9.6, math.pi, 1.0)
    for x, z, turn in ((-11.8, -3.6, 0.5), (11.6, -3.4, -0.5)):
        put(made(bench), x, z, turn, 1.0, (0.9, 0.4))
    for x in (-4.4, 4.4):
        put(made(planter), x, -6.0, 0.0, 0.9, (1.0, 0.3))
    for (x, z), look in zip(SEATS, LOOKS):
        put(made(fan, *look), x, z, 0.55 if x < 0 else -0.55, 1.15, (0.4, 0.5), crowd)
    # Bandeirinhas, do poste para fora: não passam atrás da bola.
    colors = ["e94b3c", "f2c230", "3cb371", "3a7be8", "f7f1e3", "d466a8"]
    for side in (-1, 1):
        for k in range(14):
            at = lambda f: (side * (7.0 + 9.0 * f), 6.1 - 1.5 * f, 2.5 - 1.6 * f * (1 - f))  # noqa: E731
            a, b = at(k / 14), at((k + 0.8) / 14)
            tri = [a, b, tuple((p + q) / 2 - (0.36 if i == 2 else 0) for i, (p, q) in enumerate(zip(a, b)))]
            around.poly(tri, colors[k % 6])
    s.add(shadows.shape())
    return {"ground": s, "props": around, "crowd": crowd, "net": net("3a3f4b", "3a7be8", "f2c230", "fbfaf5")}


# --- neve -----------------------------------------------------------------------

def pine(s):
    beam(s, (0, 0, 0), (0, 0, 0.5), 0.12, "6b4426", n=5)
    for r, z, h in ((0.85, 0.4, 0.95), (0.65, 0.95, 0.85), (0.42, 1.45, 0.8)):
        lathe(s, [(r * 0.5, z), (r, z + 0.05, "2f6b4a"), (r * 0.6, z + h * 0.42, "37805a"), (0.0, z + h, "f4f9fd")], "2f6b4a", n=7)


def snowman(s):
    for r, z in ((0.55, 0.45), (0.4, 1.15), (0.28, 1.68)):
        lathe(s, [(r * math.sin(math.pi * k / 6), z - r * math.cos(math.pi * k / 6)) for k in range(1, 6)] + [(0, z + r)], "f7fbff", n=9)
    lathe(s, [(0.36, 1.88), (0.36, 1.93, "2b2d36"), (0.22, 1.94, "2b2d36"), (0.22, 2.25, "2b2d36")], "2b2d36", n=8)
    lathe(s, [(0.33, 1.4), (0.33, 1.52, "e94b3c")], "e94b3c", n=9)
    beam(s, (0, -0.24, 1.68), (0, -0.58, 1.64), 0.045, "ff8a3c", n=4)
    for x, y, z in ((-0.1, -0.27, 1.78), (0.1, -0.27, 1.78), (0, -0.41, 1.2), (0, -0.39, 1.0)):
        box(s, (x - 0.035, y - 0.02, z - 0.035), (x + 0.035, y + 0.03, z + 0.035), "2b2d36")
    for side in (-1, 1):
        beam(s, (side * 0.36, 0, 1.25), (side * 0.95, -0.1, 1.6), 0.035, "6b4426", n=4)


def cabin(s):
    """Cabana de toras com neve no telhado."""
    for k in range(6):
        z = 0.14 + k * 0.27
        for y in (-1.2, 1.2):
            beam(s, (-1.75, y, z), (1.75, y, z), 0.145, ("9a6238", "8a5630")[k % 2], n=6)
        for x in (-1.6, 1.6):
            beam(s, (x, -1.35, z), (x, 1.35, z), 0.145, ("8a5630", "9a6238")[k % 2], n=6)
    box(s, (-0.35, -1.4, 0.0), (0.35, -1.34, 1.15), "5a3420")
    for x in (-1.05, 1.05):
        box(s, (x - 0.32, -1.4, 0.6), (x + 0.32, -1.35, 1.15), "ffd98a")
        box(s, (x - 0.02, -1.42, 0.6), (x + 0.02, -1.39, 1.15), "5a3420")
    for x in (-1.6, 1.6):
        s.poly([(x, -1.3, 1.65), (x, 1.3, 1.65), (x, 0, 2.5)], "9a6238")
    for side in (-1, 1):
        lo, hi = side * 1.65, 0.0
        s.poly([(-2.0, lo, 1.5), (2.0, lo, 1.5), (2.0, hi, 2.62), (-2.0, hi, 2.62)], "f4f9fd")
        s.poly([(-2.0, lo, 1.36), (2.0, lo, 1.36), (2.0, lo, 1.5), (-2.0, lo, 1.5)], "d3e3f0")
    box(s, (0.8, 0.2, 2.0), (1.2, 0.6, 2.95), "8c8a94", "f4f9fd")


def igloo(s):
    lathe(s, [(1.3, 0.0), (1.25, 0.45, "e3eef7"), (1.05, 0.85, "cfe0ee"), (0.65, 1.18, "e3eef7"), (0.0, 1.32, "f4f9fd")], "e3eef7", n=10)
    lathe(s, [(0.55, 0.0), (0.5, 0.5, "cfe0ee"), (0.0, 0.75, "e3eef7")], "cfe0ee", n=8, at=(0, -1.25, 0))
    s.poly([(-0.32, -1.82, 0.01), (0.32, -1.82, 0.01), (0.3, -1.8, 0.4), (0.0, -1.7, 0.56), (-0.3, -1.8, 0.4)], "4a6480")


def beanie(s, color):
    lathe(s, [(0.2, 0.86), (0.2, 0.95, "f7f3ea"), (0.17, 1.02, color), (0.0, 1.14, color)], "f7f3ea", n=8)
    lathe(s, [(0.0, 1.1), (0.06, 1.17, "f7f3ea"), (0.0, 1.23, "f7f3ea")], "f7f3ea", n=5)


def snow():
    s = Soup()
    base, shade = "dfeaf4", "b4cadf"
    strip(s, lambda x: 14.0, shore, 0.0, base)
    # O lago congelado, onde na praia é o mar.
    strip(s, shore, lambda x: shore(x) - 0.5, 0.006, "f4f9fd")
    strip(s, lambda x: shore(x) - 0.5, lambda x: -46.0, 0.006, "a9d5e8")
    for k in range(14):
        x, z, a = RND.uniform(-16, 16), RND.uniform(-18, -10.4), RND.uniform(-0.5, 0.5)
        n = RND.uniform(0.6, 1.8)
        dx, dz = n * math.cos(a), n * math.sin(a)
        s.poly([(x - dx, -z + dz, 0.02), (x, -z - 0.05, 0.02), (x + dx, -z - dz, 0.02), (x, -z + 0.05, 0.02)], "d5eef7")
    for _ in range(34):
        x, z = RND.uniform(-17, 17), RND.uniform(-7.4, 7.5)
        if not around_court(x, z):
            blob(s, x, z, RND.uniform(0.6, 1.5), RND.uniform(0.15, 0.3), 0.006, RND.choice(["eef5fa", "d2e1ee"]), 10, 0.12)
    court(s, "c3dbec", "2f6fd6")
    around, crowd, shadows, put = stage(shade)
    put(made(cabin), -12.4, -6.6, 0.3, 1.0, (1.9, 1.4))
    put(made(igloo), 12.4, -6.6, -0.35, 1.05, (1.3, 0.9))
    for x, z, size in ((-15.4, -2.8, 1.1), (-8.4, -7.6, 0.95), (-16.6, -5.4, 1.2), (15.4, -3.0, 1.15), (9.4, -7.6, 0.9), (16.4, -6.4, 1.2), (5.6, -8.4, 0.7), (-6.6, -8.2, 0.7), (-13.6, 0.6, 1.0), (13.8, 0.8, 1.0)):
        put(made(pine), x, z, x, size, (0.7 * size, 1.5 * size))
    put(made(snowman), 7.2, -5.8, -0.3, 0.95, (0.5, 1.2))
    for x, z, turn, a, b in ((-9.9, -5.9, 0.25, "e94b3c", "f7f3ea"), (-10.4, -6.0, -0.1, "3a7be8", "f2c230")):
        put(made(board, a, b), x, z, turn, 0.85, (0.25, 1.0))
    for (x, z), look, hat in zip(SEATS, LOOKS, ("3a7be8", "e94b3c", "f2c230", "d466a8", "3cb371", "e94b3c")):
        turn = 0.55 if x < 0 else -0.55
        put(made(fan, *look), x, z, turn, 1.15, (0.4, 0.5), crowd)
        put(made(beanie, hat), x, z, turn, 1.15, None, crowd)
    s.add(shadows.shape())
    return {"ground": s, "props": around, "crowd": crowd, "net": net("8a5a33", "e94b3c", "f4f9fd", "e94b3c")}


# --- o salão --------------------------------------------------------------------

def table():
    """A quadra num pano verde, em cima da mesa de jogos: o resto é gigante."""
    s = Soup()
    shade = "7d4c29"
    for k in range(-9, 9):
        flat(s, k * 3.0, k * 3.0 + 3.0, -46, 14, 0.0, ("a56a3c", "9b6236", "ae7242")[k * 7 % 3])
    flat(s, -HALF_X - 1.6, HALF_X + 1.6, -HALF_Z - 1.3, HALF_Z + 1.3, 0.006, "7a4a2a")
    flat(s, -HALF_X - 1.4, HALF_X + 1.4, -HALF_Z - 1.1, HALF_Z + 1.1, 0.008, "24774a")
    court(s, "3c9f66", "f7f3ea")
    # O tabuleiro, à esquerda, com a moldura.
    x0, z0, q = -18.4, -16.4, 1.5
    flat(s, x0 - 0.4, x0 + 8 * q + 0.4, z0 - 0.4, z0 + 8 * q - 1.1, 0.01, "7a4a2a")
    for i in range(8):
        for j in range(7):
            flat(s, x0 + i * q, x0 + i * q + q, z0 + j * q, z0 + j * q + q, 0.014, "ecd9b4" if (i + j) % 2 else "b07a4a")
    around, crowd, shadows, put = stage(shade)
    square = lambda i, j: (x0 + (i + 0.5) * q, z0 + (j + 0.5) * q)  # noqa: E731
    light, dark = ("f1e6cf", "d9a441"), ("3a3140", "d9a441")
    for kind, i, j, paint, size in (("rook", 2, 6, light, 0.24), ("knight", 4, 5, dark, 0.22), ("queen", 3, 4, light, 0.17), ("pawn", 6, 6, dark, 0.22),
                                    ("bishop", 1, 5, dark, 0.2), ("pawn", 5, 3, light, 0.2), ("king", 6, 3, dark, 0.14)):
        put(made(bt.chess, kind, *paint), *square(i, j), 0.3 * i, size, (0.6, 1.3))
    # À direita: dados, dominó, cartas, bolas de sinuca, o pino e a caneca.
    put(made(bt.die, 1.3), 10.6, -6.2, 0.5, 1.0, (0.8, 0.8))
    put(made(bt.die, 1.0, "e94b3c", "f7f3ea"), 12.5, -5.0, -0.3, 1.0, (0.6, 0.6))
    for k, (a, b) in enumerate(((6, 4), (3, 5), (2, 1))):
        put(made(bt.domino, a, b), 14.2 + k * 1.1, -3.6 + k * 0.9, -0.5, 0.27, (0.6, 1.2))
    put(made(bt.uno_card, "3a7be8", "7"), 14.4, -8.4, -0.3, 0.2, (0.8, 1.4))
    put(made(bt.uno_card, "e94b3c", "2"), 12.3, -9.2, 0.05, 0.2, (0.8, 1.4))
    put(made(bt.pin), 9.2, -8.2, 0.0, 0.29, (0.4, 1.5))
    for x, z, color, stripe, label in ((7.4, -7.2, "23222a", None, "8"), (-8.6, 3.4, "f7f3ea", "f2c230", "9")):
        put(made(bt.ball, 0.62, color, stripe, label), x, z, 0.2, 1.0, (0.55, 0.6))
    put(made(bt.mug, "3cb371"), -14.9, -2.4, 2.4, 0.105, (1.1, 1.1))
    # Cartas e fichas deitadas.
    for x, z, turn, color in ((9.6, 2.0, 0.4, "e94b3c"), (10.8, 0.4, -0.2, "3a7be8"), (-10.6, 1.0, -0.5, "3a7be8")):
        for w, h, y, paint in ((0.8, 1.2, 0.02, "f7f3ea"), (0.66, 1.06, 0.03, color)):
            c, d = math.cos(turn), math.sin(turn)
            s.poly([(x + c * a * w - d * b * h, -z + d * a * w + c * b * h, y) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))], paint)
    for x, z, n, color in ((-9.9, -1.8, 4, "e94b3c"), (-10.9, -2.6, 2, "3a7be8"), (10.4, -1.6, 3, "f2c230")):
        for k in range(n):
            lathe(around, [(0.42, 0.16 * k), (0.42, 0.16 * k + 0.13, color), (0.3, 0.16 * k + 0.13, color), (0.3, 0.16 * k + 0.15, "f7f3ea")], color, n=12, at=(x + 0.05 * (k % 2), -z, 0))
    # Quem assiste são os peões do Ludo.
    for (x, z), look in zip(SEATS, LOOKS):
        put(made(bt.meeple, look[0]), x, z, 0.0, 0.17, (0.35, 0.8), crowd)
    s.add(shadows.shape())
    return {"ground": s, "props": around, "crowd": crowd, "net": net("f2c230", "e94b3c", "23222a", "f7f3ea")}


SCENES = {"beach": beach, "luau": luau, "plaza": plaza, "snow": snow, "table": table}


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
    names = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    os.makedirs(ASSETS, exist_ok=True)
    for name in names or SCENES:
        bt.kit.reset()
        RND.seed(7)
        parts = SCENES[name]()
        mat = bt.vertex_material()
        objs = [bt.to_object(part, soup, mat) for part, soup in parts.items()]
        print("  %s, triângulos:" % name, ", ".join("%s %d" % (part, soup.tris()) for part, soup in parts.items()))
        bt.to_srgb(objs)
        bt.kit.export(objs, os.path.join(ASSETS, name + ".glb"))
    if names:
        return
    bt.kit.reset()
    obj = bt.to_object("ball", ball(), bt.vertex_material())
    for face in obj.data.polygons:
        face.use_smooth = True
    print("  bola:", ball().tris())
    bt.to_srgb([obj])
    bt.kit.export([obj], os.path.join(ASSETS, "ball.glb"))


if __name__ == "__main__":
    main()
