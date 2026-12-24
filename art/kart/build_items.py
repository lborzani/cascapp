"""Gera os itens da corrida de kart do Cascapp: a caixa e os oito itens, tirados dos
jogos do app.

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python art/kart/build_items.py

Plano "2026-12-24 - Cascapp kart campeonato, peças e itens" (Fase 7) no vault. As formas
são as do cenário do Salão (`build_tracks.py`), em outro tamanho. Saídas:
- assets/kart/items.glb          uma malha por item, com o nome de `KartItems.NAMES`, mais
  `box` e `queen`. A cor vai nos vértices, em sRGB, como nas pistas;
- assets/kart/items/<nome>.png   o ícone do botão;
- art/kart/renders/itens.png     a folha.

Metros. A origem fica no meio da peça, e só a do dominó no chão: é a única que para na
pista. A frente é +y.
"""

import math
import os
import sys

import bpy
import mathutils
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_tracks as bt  # noqa: E402

V = mathutils.Vector
ASSETS = os.path.join(bt.ROOT, "assets", "kart")
ICONS = os.path.join(ASSETS, "items")
LIME, NIGHT, PURPLE, IVORY = "c8f53c", "15122b", "6b3fc4", "f7f3ea"
ICON = 160


def placed(shape, scale=1.0, up=0.0, turn=0.0):
    """Um modelo do Salão no tamanho do kart, com o meio na origem."""
    soup = bt.Soup()
    soup.add(shape, (0, 0, up), turn, scale)
    return soup


def crate(s, h=0.48, edge=0.07):
    """A caixa: um cubo roxo de quinas verdes, com um ? em cada lado."""
    bt.box(s, (-h, -h, -h), (h, h, h), PURPLE, "7d4fd8")
    s.poly([(-h, -h, -h), (-h, h, -h), (h, h, -h), (h, -h, -h)], PURPLE)
    g = h + 0.02
    for a in (-1, 1):
        for b in (-1, 1):
            for lo, hi in (((a * g, b * g, -g), (a * g, b * g, g)), ((a * g, -g, b * g), (a * g, g, b * g)), ((-g, a * g, b * g), (g, a * g, b * g))):
                pad = [edge / 2 if p == q else 0 for p, q in zip(lo, hi)]
                bt.box(s, [p - e for p, e in zip(lo, pad)], [q + e for q, e in zip(hi, pad)], LIME)
    for k in range(4):
        a = math.tau * k / 4
        n, u = V((math.sin(a), -math.cos(a), 0)), V((math.cos(a), math.sin(a), 0))
        bt.text(s, "?", n * (h + 0.015), u, (0, 0, 1), 0.95, LIME, 0.6)


def bowling_ball(s, r=0.45):
    s.add(bt.made(bt.ball, r, PURPLE, "8a5fe0"), (0, 0, -r))
    for x, z in ((-0.1, 0.12), (0.1, 0.12), (0.0, -0.08)):
        c = V((x, -math.sqrt(r * r - x * x - z * z) - 0.012, z))
        n = c.normalized()
        u = n.cross(V((0, 0, 1))).normalized()
        w = n.cross(u)
        s.poly([c + (u * math.cos(t) + w * math.sin(t)) * 0.05 for t in (math.tau * k / 8 for k in range(8))], NIGHT)


def models():
    h = 0.075  # as peças do xadrez têm de 8 a 14 m no Salão
    return {
        "box": placed(bt.made(crate)),
        "coffee": placed(bt.made(bt.mug, "f7f3ea"), 0.036, -0.36, 0.5),
        "domino": placed(bt.made(bt.domino, 5, 3), 0.15),
        "bowl": placed(bt.made(bowling_ball)),
        "rook": placed(bt.made(bt.chess, "rook", IVORY, "c99c4e"), h, -0.32),
        "card": placed(bt.made(bt.uno_card, "2b2738", "+4", 13.0, 0.0), 0.055, -0.36),
        "eight": placed(bt.made(bt.ball, 0.45, "23222a", None, "8"), 1.0, -0.45),
        "dice": placed(bt.made(bt.die, 0.7, "e8443a", IVORY), 1.0, -0.35),
        "pawn": placed(bt.made(bt.chess, "pawn", IVORY, "c99c4e"), h, -0.3),
        "queen": placed(bt.made(bt.chess, "queen", "f2c230", "e8443a"), 0.055, -0.38),
    }


def main():
    bt.kit.reset()
    mat = bt.vertex_material()
    objs = [bt.to_object(name, soup, mat) for name, soup in models().items()]
    scene = bpy.context.scene
    bt.light(scene, {"sky": "2a2350", "ambient": ("ffffff", 0.75), "sun": 2.6})
    scene.render.film_transparent = True
    os.makedirs(ICONS, exist_ok=True)
    cells = []
    for obj in objs:
        print("  %-7s %4d triângulos" % (obj.name, sum(len(p.vertices) - 2 for p in obj.data.polygons)))
        for other in objs:
            other.hide_render = other is not obj
        pts = np.array([v.co for v in obj.data.vertices])
        centre, radius = V((pts.max(0) + pts.min(0)) / 2), float(np.linalg.norm(pts - (pts.max(0) + pts.min(0)) / 2, axis=1).max())
        cam = bt.kit.camera(scene, "icon", centre + V((0.45, -1.0, 0.45)).normalized() * radius * 1.02 / math.sin(math.radians(17)), centre, 55)
        path = os.path.join(ICONS if obj.name in ("coffee", "domino", "bowl", "rook", "card", "eight", "dice", "pawn") else bt.RENDERS, obj.name + ".png")
        bt.kit.render(scene, cam, path, ICON, ICON)
        cells.append(bt.av.pixels(path))
        bpy.data.objects.remove(cam)
        if not path.startswith(ICONS):
            os.remove(path)
    sheet = np.concatenate([np.concatenate(cells[i:i + 5], axis=1) for i in (5, 0)], axis=0)
    # Sobre o azul da pista, para julgar o contorno.
    back = np.array([0.23, 0.24, 0.29, 1.0])
    sheet = np.concatenate([sheet[..., :3] * sheet[..., 3:] + back[:3] * (1 - sheet[..., 3:]), np.ones_like(sheet[..., 3:])], axis=2)
    bt.av.save(sheet, os.path.join(bt.RENDERS, "itens.png"))
    bt.to_srgb(objs)
    for obj in objs:
        obj.hide_render = False
    bt.kit.export(objs, os.path.join(ASSETS, "items.glb"))


if __name__ == "__main__":
    main()
