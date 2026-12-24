"""Gera a coleção de karts da loja (Fase 6 do plano "Cascapp kart com os avatares").

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python-exit-code 1 \
        --python art/kart/build_karts.py

Saídas:
- assets/kart/skins/<id>.glb e .json   cada kart, no formato do `kart.glb`;
- assets/kart/skins/<id>.png           o ícone na loja (e o do padrão, `kart_default`);
- assets/kart/tires.glb                os pneus das peças (`grip` e `slick`), que a Godot
  estica até as rodas de cada kart;
- art/kart/renders/karts_pecas.png     a folha dos pneus e aerofólios nos 8 karts;
- art/kart/renders/karts_loja.png      a folha de aprovação: o kart padrão, os 6 da
  coleção e o Pioneiro, cada um de 3/4 e na câmera do jogo.

O `<id>` é o do `Cosmetics.ITEMS` da Godot.

Os karts novos usam o chassi do padrão (`kart_a`: banco, volante e pedais no mesmo
lugar), então a pose do piloto é a mesma; Fórmula e Rolimã são as variantes B e C
da Fase 1. As cores são fixas: só o kart padrão pega a cor do assento.
"""

import math
import os
import sys

import bmesh
import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, HERE)
import build_kart as bk  # noqa: E402

av, kit, V = bk.av, bk.kit, bk.V
hull, block, tube = bk.hull, bk.block, bk.tube
PAINT, TIRE, METAL, DARK, SEAT, WOOD, ACCENT, LIGHT = range(8)
SIDES = (-1, 1)


# --- formas -------------------------------------------------------------------

def shell(bm, levels, mat, n=20, p=3.0, thick=0.035, rim=None):
    """Casca aberta em cima (banheira): `levels` são (z, y do centro, meio
    comprimento, meia-largura) de baixo para cima, e `rim(y)` sobe a borda."""
    rings = []
    for i in range(n):
        c, s = av.superellipse(2 * math.pi * (i + 0.5) / n, p)
        side = lambda grow: [(c * (w + grow), yc + s * (l + grow),  # noqa: E731
                              z + (rim(yc + s * l) if rim and z == levels[-1][0] else 0.0))
                             for z, yc, l, w in levels]
        rings.append(side(0.0) + side(-thick)[::-1])
    av.tube_loop(bm, rings, mat, 0)


def ring(bm, z, yc, l, w, radius, mat, n=20, p=3.0, m=6):
    """Um aro deitado (a borda da banheira, a borracha do bate-bate)."""
    rings = []
    for i in range(n):
        c, s = av.superellipse(2 * math.pi * (i + 0.5) / n, p)
        out = V((c / w, s / l, 0)).normalized()
        rings.append([V((c * w, yc + s * l, z)) + out * radius * math.cos(a) + V((0, 0, radius * math.sin(a)))
                      for a in (2 * math.pi * j / m for j in range(m))])
    av.tube_loop(bm, rings, mat, 0)


def blob(bm, at, size, mat, detail=1):
    """Bola facetada, esticada por `size` (número ou três raios)."""
    av.region_layer(bm)
    s = (size,) * 3 if isinstance(size, (int, float)) else size
    verts = bmesh.ops.create_icosphere(bm, subdivisions=detail, radius=1.0)["verts"]
    for v in verts:
        v.co = V((at[0] + v.co.x * s[0], at[1] + v.co.y * s[1], at[2] + v.co.z * s[2]))
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat


def plate(bm, outline, axis, at, thick, mat):
    """Chapa recortada: `outline` no plano perpendicular a `axis` ("x": pontos
    (y, z); "y": pontos (x, z)), centrada em `at`."""
    put = (lambda a, b, d: (d, a, b)) if axis == "x" else (lambda a, b, d: (a, d, b))
    av.loft(bm, [[put(a, b, at + d) for a, b in outline] for d in (-thick / 2, thick / 2)], mat=mat)


def disc(bm, at, radius, depth, mat, n=10):
    """Disco de pé, com a face para a frente (+y)."""
    x, y, z = at
    av.loft(bm, [[(x + radius * math.cos(2 * math.pi * k / n), y + d, z + radius * math.sin(2 * math.pi * k / n))
                  for k in range(n)] for d in (-depth / 2, depth / 2)], mat=mat)


def star(at, radius):
    x, z = at
    return [(x + r * math.sin(math.pi * k / 5), z + r * math.cos(math.pi * k / 5))
            for k in range(10) for r in ((radius if k % 2 == 0 else radius * 0.45),)]


def chassis(**colors):
    """As medidas do kart padrão, o assoalho, os eixos e o banco."""
    _, k = bk.kart_a()
    _.free()
    k["colors"] = colors
    bm = bmesh.new()
    block(bm, (-0.24, -0.5, 0.08), (0.24, 0.62, 0.13), DARK)
    for s in SIDES:
        tube(bm, [(s * 0.05, -0.45, 0.21), (s * 0.42, -0.45, 0.21)], 0.025, METAL, n=4)
        tube(bm, [(s * 0.05, 0.5, 0.18), (s * 0.42, 0.5, 0.18)], 0.022, METAL, n=4)
    bk.seat_shell(bm, k, SEAT)
    return bm, k


# --- a coleção ----------------------------------------------------------------

def formula():
    bm, k = bk.kart_b()
    k["colors"] = {"paint": "1fa35b", "accent": "ffd23f", "metal": "c9ced6"}
    # A faixa amarela no bico e nos pontões, e o número no aerofólio.
    av.slab(bm, [[(-0.045, 0.46, 0.194), (-0.045, 0.62, 0.214), (-0.03, 0.86, 0.164)],
                 [(0.045, 0.46, 0.194), (0.045, 0.62, 0.214), (0.03, 0.86, 0.164)]], (0, 0, 0.02), ACCENT, 0)
    for s in SIDES:
        av.slab(bm, [[(s * 0.33 + d, -0.3, 0.274), (s * 0.31 + d, 0.2, 0.224)] for d in (-0.025, 0.025)],
                (0, 0, 0.02), ACCENT, 0)
        av.slab(k["stock"], [[(s * 0.3 + d, -0.858, 0.604), (s * 0.3 + d, -1.042, 0.584)] for d in (-0.05, 0.05)],
                (0, 0, 0.038), ACCENT, 0)
    return bm, k


def rolima():
    bm, k = bk.kart_c()
    k["colors"] = {"paint": "f2762e", "wood": "c08a52", "accent": "fff4dc"}
    return bm, k


def banheira():
    bm, k = chassis(paint="7fd3f0", accent="fbfaf6", metal="e0b24a", seat="fbfaf6", light="ffcf33", wood="f28a2e")
    k["wings"] = {"stay": (0.2, -0.7, 0.28), "low": (-0.95, 0.62), "high": (-1.0, 1.0)}
    rim = lambda y: 0.14 * max(0.0, (-y - 0.25) / 0.5) ** 1.5  # noqa: E731  as costas altas
    shell(bm, [(0.1, 0.02, 0.66, 0.29), (0.26, 0.02, 0.73, 0.35), (0.44, 0.02, 0.78, 0.365)], PAINT, rim=rim)
    # A borda branca, que acompanha a subida atrás.
    rings = []
    for i in range(20):
        c, s = av.superellipse(2 * math.pi * (i + 0.5) / 20, 3.0)
        at = V((c * 0.36, 0.02 + s * 0.775, 0.445 + rim(0.02 + s * 0.78)))
        out = V((c / 0.36, s / 0.775, 0)).normalized()
        rings.append([at + out * 0.04 * math.cos(a) + V((0, 0, 0.03 * math.sin(a)))
                      for a in (math.pi * j / 3 for j in range(6))])
    av.tube_loop(bm, rings, ACCENT, 0)
    # A torneira na frente, com os dois registros.
    tube(bm, [(0, 0.8, 0.44), (0, 0.8, 0.62), (0, 0.76, 0.67), (0, 0.66, 0.67), (0, 0.63, 0.6)], 0.028, METAL)
    for s in SIDES:
        tube(bm, [(s * 0.13, 0.77, 0.44), (s * 0.13, 0.77, 0.53)], 0.02, METAL)
        block(bm, (s * 0.13 - 0.045, 0.755, 0.52), (s * 0.13 + 0.045, 0.785, 0.55), METAL)
    # A espuma atrás do banco e o patinho em cima dela.
    for x, y, z, r in ((-0.22, -0.58, 0.55, 0.1), (-0.07, -0.64, 0.6, 0.12), (0.1, -0.6, 0.58, 0.11),
                       (0.24, -0.56, 0.54, 0.09), (0.02, -0.55, 0.52, 0.12), (-0.3, -0.5, 0.5, 0.07),
                       (0.31, -0.47, 0.5, 0.07)):
        blob(bm, (x, y, z), r, ACCENT)
    blob(bm, (0.12, -0.66, 0.74), (0.075, 0.1, 0.06), LIGHT)
    blob(bm, (0.12, -0.61, 0.84), 0.055, LIGHT)
    block(bm, (0.095, -0.57, 0.825), (0.145, -0.52, 0.845), WOOD)
    return bm, k


def calhambeque():
    bm, k = chassis(paint="8c2f39", accent="f3e6c8", metal="d9a441", seat="6b4226", dark="2b2430", light="ffe9a8")
    k["axles"] = ((-0.45, 0.25, 0.1), (0.52, 0.23, 0.09))
    k["wings"] = {"stay": (0.26, -0.66, 0.3), "low": (-0.95, 0.62), "high": (-0.96, 0.98)}
    # A carroceria: paredes baixas dos lados e o traseiro arredondado.
    for s in SIDES:
        block(bm, (s * 0.31 - 0.025, -0.5, 0.13), (s * 0.31 + 0.025, 0.4, 0.4), PAINT)
        block(bm, (s * 0.335 - 0.006, -0.5, 0.29), (s * 0.335 + 0.006, 0.8, 0.32), ACCENT)
        block(bm, (s * 0.42 - 0.08, -0.2, 0.12), (s * 0.42 + 0.08, 0.24, 0.15), DARK)  # o estribo
    hull(bm, [(-0.42, 0.34, 0.3, 0.16, 0.2), (-0.56, 0.35, 0.3, 0.17, 0.2), (-0.7, 0.32, 0.22, 0.1, 0.14)], PAINT)
    # O capô sobre os pés, com a frente fechada e a grade de latão.
    block(bm, (-0.31, 0.34, 0.41), (0.31, 0.84, 0.46), PAINT)
    block(bm, (-0.31, 0.6, 0.13), (0.31, 0.84, 0.41), PAINT)
    for s in SIDES:
        block(bm, (s * 0.31 - 0.025, 0.4, 0.13), (s * 0.31 + 0.025, 0.6, 0.41), PAINT)
    plate(bm, [(-0.2, 0.14), (0.2, 0.14), (0.22, 0.44), (0.14, 0.54), (-0.14, 0.54), (-0.22, 0.44)], "y", 0.86, 0.05, METAL)
    for i in range(5):
        block(bm, (-0.15 + i * 0.07, 0.88, 0.18), (-0.13 + i * 0.07, 0.9, 0.44), DARK)
    for s in SIDES:
        tube(bm, [(s * 0.2, 0.8, 0.42), (s * 0.33, 0.8, 0.48)], 0.016, METAL, n=4)
        disc(bm, (s * 0.33, 0.8, 0.5), 0.085, 0.1, METAL)
        disc(bm, (s * 0.33, 0.855, 0.5), 0.068, 0.02, LIGHT)
        # Os para-lamas: um arco por cima de cada roda.
        for yc, r in ((-0.45, 0.31), (0.52, 0.29)):
            row = lambda x: [(x, yc + r * math.cos(a), 0.24 + r * math.sin(a))  # noqa: E731
                             for a in (math.radians(20 + 28 * j) for j in range(6))]
            av.slab(bm, [row(s * 0.36), row(s * 0.56)], (0, 0, 0.03), DARK, 0)
        tube(bm, [(s * 0.29, 0.36, 0.45), (s * 0.27, 0.32, 0.66)], 0.014, METAL, n=4)
    tube(bm, [(-0.27, 0.32, 0.66), (0.27, 0.32, 0.66)], 0.014, METAL, n=4)  # o para-brisa
    # O estepe nas costas e o para-choque.
    disc(bm, (0, -0.76, 0.36), 0.2, 0.09, TIRE)
    disc(bm, (0, -0.815, 0.36), 0.1, 0.02, METAL, n=8)
    tube(bm, [(-0.36, 0.96, 0.17), (0.36, 0.96, 0.17)], 0.025, METAL)
    for s in SIDES:
        tube(bm, [(s * 0.2, 0.84, 0.17), (s * 0.2, 0.96, 0.17)], 0.018, METAL, n=4)
    return bm, k


def tubarao():
    bm, k = chassis(paint="5b7c99", accent="f4f6f7", seat="2f3f52", light="f4f6f7", dark="22303f", wood="d6455a")
    k["wings"] = {"stay": (0.12, -0.62, 0.32), "low": (-0.86, 0.6), "high": (-0.88, 0.98)}
    # O dorso azulado e a barriga branca, abertos em cima para o piloto.
    shell(bm, [(0.12, 0.0, 0.52, 0.27), (0.23, 0.02, 0.62, 0.35)], ACCENT)
    shell(bm, [(0.23, 0.02, 0.62, 0.35), (0.38, 0.0, 0.6, 0.33)], PAINT)
    # A cabeça: o focinho por cima, a boca aberta embaixo.
    hull(bm, [(0.5, 0.34, 0.31, 0.1, 0.06), (0.68, 0.35, 0.3, 0.1, 0.05), (0.9, 0.35, 0.21, 0.07, 0.04),
              (1.06, 0.34, 0.07, 0.03, 0.02)], PAINT)
    hull(bm, [(0.5, 0.17, 0.28, 0.05, 0.06), (0.7, 0.17, 0.25, 0.04, 0.05), (0.88, 0.17, 0.14, 0.03, 0.04)], ACCENT)
    block(bm, (-0.24, 0.48, 0.17), (0.24, 0.6, 0.32), WOOD)  # o céu da boca
    for s in SIDES:
        for i in range(4):  # os dentes, em cima e embaixo
            x, y = s * (0.05 + i * 0.065), 0.93 - i * i * 0.032
            for z, tip in ((0.315, -0.075), (0.195, 0.06)):
                yy = y if tip < 0 else y - 0.1
                base = [(x - 0.028, yy - 0.015, z), (x + 0.028, yy - 0.015, z), (x, yy + 0.02, z)]
                av.loft(bm, [base], end=(x, yy, z + tip), mat=LIGHT)
        blob(bm, (s * 0.255, 0.74, 0.4), (0.035, 0.05, 0.05), LIGHT)
        blob(bm, (s * 0.28, 0.755, 0.405), (0.02, 0.028, 0.03), DARK)
        for i in range(3):  # as guelras
            block(bm, (s * 0.355 - 0.008, 0.1 + i * 0.07, 0.24), (s * 0.355 + 0.008, 0.12 + i * 0.07, 0.35), DARK)
        # As nadadeiras dos lados, entre as rodas.
        av.slab(bm, [[(s * 0.33, 0.06, 0.27), (s * 0.33, -0.2, 0.27)], [(s * 0.58, -0.12, 0.2), (s * 0.58, -0.22, 0.2)]],
                (0, 0, 0.03), PAINT, 0)
    # O rabo, a cauda de pé e a barbatana atrás do banco.
    hull(bm, [(-0.46, 0.28, 0.27, 0.12, 0.13), (-0.66, 0.3, 0.17, 0.1, 0.1), (-0.86, 0.32, 0.06, 0.05, 0.05)], PAINT)
    plate(bm, [(-0.78, 0.32), (-1.08, 0.72), (-0.98, 0.36), (-1.04, 0.14)], "x", 0.0, 0.05, PAINT)
    plate(bm, [(-0.47, 0.34), (-0.7, 0.34), (-0.78, 0.84), (-0.62, 0.7)], "x", 0.0, 0.05, PAINT)
    return bm, k


def batebate():
    bm, k = chassis(paint="7a3fd0", accent="ffd23f", seat="ffd23f", light="fff3b0", wood="ff4f86", metal="d5d9e2")
    k["axles"] = ((-0.45, 0.15, 0.12), (0.5, 0.15, 0.12))
    k["track"] = 0.34
    k["wings"] = {"stay": (0.17, -0.71, 0.36), "low": (-0.93, 0.62), "high": (-0.96, 0.92)}
    # A borracha em volta de tudo e a carroceria redonda em cima dela.
    ring(bm, 0.2, 0.0, 0.8, 0.58, 0.075, TIRE, p=2.6)
    shell(bm, [(0.2, 0.0, 0.76, 0.54), (0.36, 0.0, 0.76, 0.54), (0.47, 0.0, 0.66, 0.44)], PAINT, p=2.6,
          rim=lambda y: 0.06 * max(0.0, -y / 0.66))
    ring(bm, 0.36, 0.0, 0.765, 0.545, 0.016, ACCENT, p=2.6, m=4)
    # As lâmpadas do parque em volta.
    for i in range(14):
        c, s = av.superellipse(2 * math.pi * (i + 0.5) / 14, 2.6)
        blob(bm, (c * 0.505, s * 0.725, 0.425), 0.028, LIGHT, detail=1)
    # A frente: o capô, os faróis e o raio.
    hull(bm, [(0.5, 0.42, 0.34, 0.07, 0.16), (0.62, 0.41, 0.31, 0.07, 0.16), (0.72, 0.38, 0.2, 0.04, 0.12)], PAINT)
    for s in SIDES:
        blob(bm, (s * 0.2, 0.72, 0.42), (0.06, 0.04, 0.06), LIGHT)
    plate(bm, star((0, 0.55), 0.09), "y", 0.62, 0.03, ACCENT)
    # A haste até a rede do teto, com a bandeirinha.
    hull(bm, [(-0.5, 0.4, 0.2, 0.08, 0.12), (-0.62, 0.4, 0.2, 0.08, 0.12)], WOOD)
    # Do lado, para não cortar o piloto ao meio na câmera do jogo.
    tube(bm, [(-0.3, -0.54, 0.46), (-0.33, -0.6, 1.3)], 0.014, METAL)
    plate(bm, [(-0.6, 1.27), (-0.86, 1.19), (-0.6, 1.09)], "x", -0.326, 0.02, WOOD)
    blob(bm, (-0.33, -0.6, 1.32), 0.032, ACCENT)
    return bm, k


def pioneiro():
    """O dos testadores: foguete na paleta Pioneiro (menta, violeta, ouro, noite)."""
    bm, k = chassis(paint="232a63", accent="a66bff", metal="ffd25a", seat="070a1f", dark="11163a", light="3dffd0")
    k["glow"] = "light"
    k["wings"] = {"stay": (0.1, -0.63, 0.32), "low": (-0.97, 0.48), "high": (-1.1, 1.0)}
    for s in SIDES:  # os foguetes dos lados: ponta violeta, bocal de ouro e o jato menta
        x = s * 0.31
        hull(bm, [(-0.5, 0.27, 0.085, 0.085, 0.085, x), (-0.4, 0.27, 0.1, 0.1, 0.1, x), (0.16, 0.27, 0.1, 0.1, 0.1, x)],
             PAINT, p=2.0)
        hull(bm, [(0.16, 0.27, 0.1, 0.1, 0.1, x), (0.27, 0.27, 0.07, 0.07, 0.07, x), (0.36, 0.27, 0.015, 0.015, 0.015, x)],
             ACCENT, p=2.0)
        hull(bm, [(-0.04, 0.27, 0.106, 0.106, 0.106, x), (0.02, 0.27, 0.106, 0.106, 0.106, x)], LIGHT, p=2.0)
        hull(bm, [(-0.5, 0.27, 0.06, 0.06, 0.06, x), (-0.62, 0.27, 0.1, 0.1, 0.1, x)], METAL, p=2.0)
        hull(bm, [(-0.61, 0.27, 0.075, 0.075, 0.075, x), (-0.78, 0.27, 0.01, 0.01, 0.01, x)], LIGHT, p=2.0)
    # O bico de foguete na frente, com o anel de ouro.
    hull(bm, [(0.49, 0.22, 0.27, 0.13, 0.11), (0.66, 0.22, 0.25, 0.13, 0.11)], PAINT)
    hull(bm, [(0.66, 0.22, 0.262, 0.14, 0.12), (0.7, 0.22, 0.255, 0.137, 0.117)], METAL)
    hull(bm, [(0.7, 0.22, 0.24, 0.125, 0.105), (0.86, 0.21, 0.15, 0.08, 0.07), (1.02, 0.2, 0.02, 0.015, 0.015)], ACCENT)
    # As aletas atrás e a estrela no alto.
    hull(bm, [(-0.46, 0.3, 0.17, 0.13, 0.14), (-0.66, 0.3, 0.13, 0.1, 0.11)], PAINT)
    for s in SIDES:
        plate(bm, [(-0.5, 0.36), (-0.7, 0.36), (-0.88, 0.76), (-0.72, 0.7)], "x", s * 0.2, 0.03, ACCENT)
        plate(bm, [(-0.72, 0.7), (-0.88, 0.76), (-0.9, 0.8), (-0.74, 0.74)], "x", s * 0.2, 0.034, LIGHT)
    tube(bm, [(0, -0.62, 0.38), (0, -0.74, 0.62)], 0.018, METAL, n=5)
    plate(bm, star((0, 0.76), 0.16), "y", -0.75, 0.045, METAL)
    return bm, k


# id na loja (sem o `kart_`), nome e quem desenha.
KARTS = [
    ("formula", "Fórmula", formula), ("rolima", "Rolimã", rolima), ("banheira", "Banheira", banheira),
    ("calhambeque", "Calhambeque", calhambeque), ("tubarao", "Tubarão", tubarao), ("batebate", "Bate-bate", batebate),
    ("pioneer", "Pioneiro", pioneiro),
]


def materials(name, k):
    """A paleta do kart com as cores deste por cima."""
    out = []
    for key, (color, rough, metal) in bk.PALETTE.items():
        short = key.replace("kart_", "")
        mat = kit.material("%s_%s" % (name, short), kit.hex_rgb(k["colors"].get(short, color)), roughness=rough,
                           metallic=metal, coat=0.5 if short == "paint" else 0.0)
        if k.get("glow") == short:
            bsdf = mat.node_tree.nodes["Principled BSDF"]
            bsdf.inputs["Emission Color"].default_value = bsdf.inputs["Base Color"].default_value
            bsdf.inputs["Emission Strength"].default_value = 0.35
        out.append(mat)
    return out


def assemble(name, maker):
    """`bk.build_kart` com as cores da coleção (ele pinta só `kart_paint`)."""
    bm, k = maker()
    k["paint"] = k["colors"]["paint"]
    mats = materials(name, k)
    k = bk.build_kart(name, lambda: (bm, k), mats)
    for obj in k["parts"] + k["wing_objs"]:
        obj.data.materials[0] = mats[0]
    return k


def make_tires():
    """Os dois pneus, soltos: `{peça: objeto}`, com as cores das faixas."""
    out = {}
    for kind, color in (("grip", "3fc46b"), ("slick", "ffc933")):
        mats = [kit.material(n, kit.hex_rgb(c), roughness=r, metallic=m)
                for n, (c, r, m) in (("tire", bk.PALETTE["tire"]), ("metal", bk.PALETTE["metal"]),
                                     (kind, (color, 0.6, 0.0)))]
        out[kind], edges = bk.to_object(kind, bk.tire_bm(kind), mats)
        out[kind].hide_render = True
        print("pneu %s: %d triângulos, %d arestas abertas" % (kind, len(out[kind].data.polygons), edges))
    return out


def fit(k, tires, tire, wing):
    """Põe as peças no kart, como a Godot faz: o pneu esticado até a roda, e um aerofólio
    só. `None` é a peça Padrão."""
    for obj in k["parts"]:
        name = obj.name.split("_", 2)[2]
        if name == "wing":
            obj.hide_render = wing is not None
        if not name.startswith("wheel_"):
            continue
        k.setdefault("stock_wheels", {}).setdefault(obj.name, obj.data)
        stock = k["stock_wheels"][obj.name]
        obj.data = tires[tire].data if tire else stock
        obj.scale = (max(v.co.x for v in stock.vertices), obj.location.z, obj.location.z) if tire else (1, 1, 1)
    for obj in k["wing_objs"]:
        obj.hide_render = wing is None or not obj.name.endswith(wing)
    bpy.context.view_layer.update()


def crossings(objs, others):
    """Os pares de peças cujas malhas se cortam, triângulo com triângulo."""
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    trees = lambda group: {o.name: av.islands(*av.evaluated(o, graph)) for o in group}  # noqa: E731
    a, b = trees(objs), trees(others)
    return {(x, y, i) for x in a for y in b for i, s in enumerate(a[x]) for t in b[y] if s.overlap(t)}


def check_parts(name, k, arm, tires):
    """Nada das peças corta o kart nem o piloto, com o volante para os três lados. O pneu
    pode tocar o que o de fábrica já toca (o eixo entra no cubo), e a haste do aerofólio
    nasce dentro da carroceria: dela conta só o que passa do pé."""
    bad = set()
    wheels = [o for o in k["parts"] if "_wheel_" in o.name]
    body = [o for o in k["parts"] if o not in wheels and not o.name.endswith("_wing")]
    pilot = [o for o in arm.children if not o.get("hidden")]
    for steer in (1.0, -1.0, 0.0):
        fit(k, tires, None, None)
        bk.set_steer(k, steer)
        bk.seat(arm, k, steer)
        stock = {pair[:2] for pair in crossings(wheels, body + pilot)}
        for tire in tires:
            fit(k, tires, tire, None)
            new = {(tire,) + pair[:2] for pair in crossings(wheels, body + pilot)} - {(tire,) + pair for pair in stock}
            bad |= {pair + (steer,) for pair in new}
        graph = bpy.context.evaluated_depsgraph_get()
        solid = [av.islands(*av.evaluated(o, graph)) for o in body]
        for wing in k["wing_objs"]:
            # As duas primeiras ilhas são as hastes (`bk.wing_bm`).
            bad |= {pair[:2] for pair in crossings([wing], pilot + wheels)}
            bad |= {pair[:2] for pair in crossings([wing], body) if pair[2] > 1}
            (x, y, z), (ty, tz) = k["wings"]["stay"], k["wings"][wing.name.rsplit("_", 1)[1]]
            for i in range(12, 40):
                p = V((x, y + (ty - y) * i / 40, z + (tz - 0.04 - z) * i / 40))
                bad |= {(wing.name, "haste a %d%%" % (i * 100 // 40)) for trees in solid if av.inside(trees, p)}
    fit(k, tires, None, None)
    print("peças no %s: %s" % (name, sorted(bad) or "nada cortado"))
    return bad


def parts_sheet(scene, built, tires, ink, font, w=560, h=440):
    """Cada kart com Aderente e Baixo e com Liso e Alto, de lado por trás e na câmera do jogo."""
    cells = []
    for name, title, k, arm in built:
        tiles = []
        for tire, wing, text in (("grip", "low", "Aderente + Baixo"), ("slick", "high", "Liso + Alto")):
            for other in built:
                bk.show(bk.everything(other[2], other[3]) + other[2]["wing_objs"], False)
            bk.show(bk.everything(k, arm), True)
            fit(k, tires, tire, wing)
            for i, (eye, back) in enumerate((((2.6, -2.5, 1.5), -0.3), ((-2.3, 2.7, 1.3), -0.05))):
                cam = kit.camera(scene, "parts%d" % i, eye, V((0, back, 0.55)), 48)
                obj = None
                if i == 0:
                    obj = av.label(scene, "%s: %s" % (title.split(" (")[0], text), (0, 0, 0), 0.05, ink, font)
                    bpy.context.view_layer.update()
                    obj.matrix_world = cam.matrix_world @ bk.mathutils.Matrix.Translation((0.0, 0.46, -2.0))
                tiles.append(bk.shot(scene, cam, "p_%s_%s_%d" % (name, tire, i), w, h))
                if obj:
                    bpy.data.objects.remove(obj)
            fit(k, tires, None, None)
        cells.append(np.concatenate(tiles, axis=1))
    av.save(np.concatenate(cells[::-1], axis=0), os.path.join(bk.RENDERS, "karts_pecas.png"))


def views(scene):
    return [kit.camera(scene, "three", (2.35, 2.9, 1.6), V((0, 0.02, 0.5)), 50),
            kit.camera(scene, "chase", (0.9, -2.9, 1.75), V((0, 0.0, 0.5)), 50)]


def icon(scene, k, path):
    """O kart sem piloto, de 3/4, com fundo transparente."""
    pts = [obj.matrix_world @ v.co for obj in k["parts"] for v in obj.data.vertices]
    lo, hi = (V([f(p[i] for p in pts) for i in range(3)]) for f in (min, max))
    centre, radius = (lo + hi) / 2, (hi - lo).length / 2
    cam = kit.camera(scene, "icon", centre + V((0.75, 1.0, 0.5)).normalized() * radius / math.sin(math.radians(17)),
                     centre, 55)
    kit.render(scene, cam, path, 256, 256)
    bpy.data.objects.remove(cam)


def main():
    scene = kit.reset()
    os.makedirs(bk.RENDERS, exist_ok=True)
    av.studio(scene)
    for light in bpy.data.lights:  # a luz da folha do avatar estoura as cores claras
        light.energy *= 0.5
    ink = kit.material("ink", kit.hex_rgb("1b1730"), roughness=1.0)
    font = bpy.data.fonts.load(os.path.join(os.environ.get("WINDIR", "C:/Windows"), "Fonts", "arialbd.ttf"))
    amats = av.materials()
    kmats = [kit.material(n, kit.hex_rgb(c), roughness=r, metallic=m) for n, (c, r, m) in bk.PALETTE.items()]
    built = []
    for name, title, maker in [("padrao", "Padrão (cor do assento)", None)] + KARTS:
        k = bk.build_kart(name, bk.kart_a, kmats) if maker is None else assemble(name, maker)
        arm = av.build("pilot_%s" % name, av.DEFAULT_LOOK, amats)
        for obj in arm.children:
            obj["hidden"] = obj.hide_render
        built.append((name, title, k, arm))
        bad = {n: e for n, e in k["open_edges"].items() if e}
        found = {}
        for steer in (1.0, -1.0, 0.0):
            bk.set_steer(k, steer)
            miss = bk.seat(arm, k, steer)
            found.update(bk.clashes(arm, k, steer))
            if miss > 0:
                found["braço"] = round(miss, 3)
        print("kart %s: %d triângulos; arestas abertas: %s; avatar dentro do kart: %s"
              % (name, k["tris"], bad or "nenhuma", found or "nada"))

    tires = make_tires()
    bad = [name for name, _, k, arm in built if check_parts(name, k, arm, tires)]
    parts_sheet(scene, built, tires, ink, font)
    if bad:
        raise SystemExit("peças cortam: %s" % ", ".join(bad))
    kit.export(tires.values(), os.path.join(bk.ASSETS, "tires.glb"))

    w, h = 660, 520
    cells = []
    for name, title, k, arm in built:
        for other in built:
            bk.show(bk.everything(other[2], other[3]), other[0] == name)
        tiles = []
        for i, cam in enumerate(views(scene)):
            text = None
            if i == 0:
                text = av.label(scene, title, (0, 0, 0), 0.05, ink, font)
                bpy.context.view_layer.update()
                text.matrix_world = cam.matrix_world @ bk.mathutils.Matrix.Translation((0.0, 0.46, -2.0))
            tiles.append(bk.shot(scene, cam, "%s_%d" % (name, i), w, h))
            if text:
                bpy.data.objects.remove(text)
        cells.append(np.concatenate(tiles, axis=1))
    skins = os.path.join(bk.ASSETS, "skins")
    os.makedirs(skins, exist_ok=True)
    scene.render.film_transparent = True
    scene.objects["floor"].hide_render = True
    for name, _, k, arm in built:
        for other in built:
            bk.show(bk.everything(other[2], other[3]), False)
        bk.show(k["parts"], True)
        path = os.path.join(skins, "kart_%s" % ("default" if name == "padrao" else name))
        icon(scene, k, path + ".png")
        if name != "padrao":
            bk.export(k, arm, path)
    rows = [np.concatenate(cells[i:i + 2], axis=1) for i in range(0, len(cells), 2)]
    av.save(np.concatenate(rows[::-1], axis=0), os.path.join(bk.RENDERS, "karts_loja.png"))


if __name__ == "__main__":
    main()
