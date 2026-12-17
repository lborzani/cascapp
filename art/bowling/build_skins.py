"""Gera as texturas das bolas da loja e o render de aprovação.

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --python art/bowling/build_skins.py

Saídas:
- assets/bowling/skins/<id>.png    uma textura por bola, no mesmo mapa da `ball.glb`
                                   (equiretangular da UV sphere); a Godot troca a textura
                                   do material `ball` por ela;
- art/bowling/renders/5_bolas.png  as seis lado a lado, para aprovar.

Cada textura é função da direção 3D do texel (`kit.sphere_dirs`), então não há
costura na emenda do mapa nem pinçado nos polos. Os furos ficam com o material
`hole`, como na bola padrão. Os ids são os da loja (`pocketbase/pb_hooks/loja.js`
e `core/cosmetics.gd`).
"""

import math
import os
import sys

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, HERE)
import build_bowling as bb  # noqa: E402  só as funções
kit = bb.kit

SKINS_OUT = os.path.join(bb.OUT, "skins")
H, W = 512, 1024


def waves(d, rng, count=6, freq=2.0):
    """Soma de senos em direções sorteadas: um ruído suave e sem costura na esfera, 0..1."""
    total = np.zeros(d.shape[:2])
    amp_sum = 0.0
    for i in range(count):
        k = kit.unit(rng.normal(size=3)) * freq * (1.6 ** i)
        amp = 0.62 ** i
        total += amp * np.sin(d @ k + rng.random() * 2 * math.pi)
        amp_sum += amp
    return total / amp_sum * 0.5 + 0.5


def ramp(t, stops):
    """Gradiente: `stops` é [(posição, (r, g, b)), ...] em ordem."""
    t = np.clip(t, 0, 1)
    out = np.zeros(t.shape + (3,))
    for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
        inside = (t >= p0) & (t <= p1)
        f = ((t - p0) / max(p1 - p0, 1e-6))[..., None]
        out = np.where(inside[..., None], np.array(c0) * (1 - f) + np.array(c1) * f, out)
    return out


def rgba(rgb):
    return np.dstack([np.clip(rgb, 0, 1), np.ones(rgb.shape[:2])])


def step(x, edge, soft=0.02):
    """0 abaixo de `edge`, 1 acima, com a beirada suavizada."""
    return np.clip((x - edge) / soft + 0.5, 0, 1)


def over(rgb, colour, mask):
    """Pinta `colour` (uma cor ou uma imagem) por cima, onde `mask` é 1."""
    return rgb * (1 - mask[..., None]) + np.array(colour) * mask[..., None]


def lon_of(d):
    return np.arctan2(d[..., 1], d[..., 0])


def galaxy(d, rng):
    """Três espirais em volta da bola (de qualquer lado se vê uma), sobre poeira e
    estrelas de vários tamanhos."""
    gas = waves(d, rng, 6, 1.8)
    rgb = ramp(gas ** 1.6, [(0, (0.02, 0.01, 0.07)), (0.5, (0.09, 0.04, 0.24)), (1, (0.30, 0.10, 0.42))])
    for centre, hand in (((1.0, 0.0, 0.25), 1), ((-0.5, 0.87, -0.1), -1), ((-0.5, -0.87, 0.2), 1)):
        centre = kit.unit(centre)
        east = kit.unit(np.cross((0, 0, 1), centre))
        north = np.cross(centre, east)
        x, y = d @ east, (d @ north) * 1.35
        front = d @ centre > 0
        r = np.hypot(x, y)
        arm = 0.5 + 0.5 * np.cos(2 * np.arctan2(y, x) * hand - 7.0 * np.log(r + 0.09) + 1.3 * gas)
        light = (0.18 + 0.82 * arm ** 1.8) * np.exp(-(r / 0.66) ** 2) * front
        tone = ramp(r / 0.9, [(0, (1.0, 0.86, 0.62)), (0.3, (1.0, 0.45, 0.75)), (0.65, (0.45, 0.45, 1.0)), (1, (0.2, 0.7, 1.0))])
        rgb = rgb + tone * light[..., None] * 1.15
        rgb = rgb + np.array([1.0, 0.93, 0.75]) * (np.exp(-(r / 0.13) ** 2) * front)[..., None]
    stars = rng.normal(size=(320, 3))
    stars /= np.linalg.norm(stars, axis=1, keepdims=True)
    near = np.arccos(np.clip(d @ stars.T, -1, 1))
    size = 0.006 + 0.016 * rng.random(320) ** 5
    return rgba(rgb + (np.exp(-(near / size) ** 2) * rng.uniform(0.35, 1.0, 320)).max(axis=-1)[..., None])


def flames(d, rng):
    """Labaredas em camadas de beirada viva, do carvão ao amarelo, subindo até os furos."""
    z, lon = d[..., 2], lon_of(d)
    ember = waves(d, rng, 5, 5.0)
    rgb = ramp(ember, [(0, (0.05, 0.02, 0.04)), (1, (0.17, 0.04, 0.05))])
    height = np.full(z.shape, -1.0)
    # (línguas em volta da bola, base, altura, fase)
    for count, base, tall, phase in ((7, -0.55, 1.20, 0.0), (9, -0.70, 1.0, 0.37), (5, -0.45, 0.75, 0.71)):
        lean = 0.16 * np.sin(z * 5.5 + phase * 9) + 0.10 * z
        tongue = 1 - np.abs(2 * np.mod(lon * count / (2 * math.pi) + phase + lean, 1) - 1)
        height = np.maximum(height, base + tall * tongue ** 1.5)
    for inset, colour in ((0.0, (0.62, 0.05, 0.05)), (0.14, (0.93, 0.24, 0.04)), (0.33, (1.0, 0.55, 0.06)), (0.56, (1.0, 0.82, 0.22))):
        rgb = over(rgb, colour, step(height - inset - z, 0, 0.025))
    return rgba(rgb)


def ocean(d, rng):
    """Ondas recortadas em camadas, do raso claro ao fundo, cada crista com espuma."""
    z, lon = d[..., 2], lon_of(d)
    rgb = np.zeros(z.shape + (3,)) + np.array([0.72, 0.94, 0.95])
    tones = [(0.42, 0.85, 0.88), (0.16, 0.70, 0.82), (0.06, 0.54, 0.75), (0.03, 0.40, 0.65), (0.03, 0.28, 0.53), (0.03, 0.18, 0.40), (0.02, 0.10, 0.28)]
    for k, tone in enumerate(tones):
        level = 0.80 - 0.27 * k
        girth = math.sqrt(max(1 - level * level, 0.1))
        count = max(round(9 * girth), 4)
        t = np.mod(lon * count / (2 * math.pi) + 0.43 * k, 1)
        # Sobe devagar e cai depressa: a crista fica virada para um lado só.
        crest = np.where(t < 0.68, (t / 0.68) ** 1.9, ((1 - t) / 0.32) ** 0.75)
        edge = level + 0.17 * girth * crest
        rgb = over(rgb, (0.95, 0.99, 1.0), step(edge - z, 0, 0.012))
        rgb = over(rgb, tone, step(edge - z, 0.028 + 0.03 * crest, 0.012))
    return rgba(rgb)


def melon(d, rng):
    lon = np.arctan2(d[..., 1], d[..., 0])
    jag = waves(d, rng, 5, 3.0)
    stripe = np.sin(lon * 8 + 1.2 * np.sin(d[..., 2] * 6) + 2.2 * (jag - 0.5))
    dark = np.clip((stripe + 0.1) / 0.25, 0, 1)
    light = ramp(waves(d, rng, 3, 2.0), [(0, (0.45, 0.72, 0.28)), (1, (0.62, 0.85, 0.4))])
    rgb = light * (1 - dark[..., None]) + np.array([0.07, 0.3, 0.08]) * dark[..., None]
    return rgba(rgb)


def wood(d, rng):
    """Um barril: aduelas com veio em volta, tampa de tábuas e os aros de ferro."""
    z, lon = d[..., 2], lon_of(d)
    tones = np.array([(0.62, 0.36, 0.17), (0.54, 0.30, 0.13), (0.68, 0.41, 0.21), (0.48, 0.26, 0.11)])
    wobble = waves(d, rng, 4, 2.5)

    def planks(across, along, count_tones):
        index = np.floor(across).astype(int)
        t = across - index
        grain = 0.5 + 0.5 * np.sin(t * 17 + 5 * np.sin(along * 2.2 + index * 1.7) + 7 * wobble)
        rgb = tones[count_tones[index % len(count_tones)]] * (0.80 + 0.26 * grain[..., None])
        seam = np.minimum(t, 1 - t)
        return rgb * (0.30 + 0.70 * np.clip(seam / 0.05, 0, 1))[..., None]

    order = np.array([0, 1, 2, 3, 0, 2, 1, 0, 3, 2, 1, 3, 2, 1])
    body = planks(np.mod(lon / (2 * math.pi), 1) * 14, z, order)
    lid = planks(d[..., 0] * 5 + 20.5, d[..., 1], order)
    rgb = np.where((np.abs(z) > 0.87)[..., None], lid, body)
    for level in (-0.84, -0.40, 0.40, 0.84):
        off = (z - level) / 0.062
        iron = np.clip((1 - np.abs(off)) / 0.12, 0, 1)
        shine = 0.17 + 0.25 * np.exp(-((off - 0.35) / 0.35) ** 2)
        rgb = over(rgb, np.array([0.92, 0.97, 1.08]) * shine[..., None], iron)
        turn = np.mod(lon / (2 * math.pi) * 14, 1) - 0.5
        girth = math.sqrt(1 - level * level)
        rivet = np.hypot(turn * 2 * math.pi / 14 * girth, z - level)
        rgb = over(rgb, (0.62, 0.64, 0.68), step(0.020 - rivet, 0, 0.008))
    return rgba(rgb)


def checker(d, rng):
    """Casas de marfim e ébano na faixa do meio, e nos polos, onde elas afinariam,
    uma calota de ébano com friso de ouro."""
    lat, lon = np.arcsin(np.clip(d[..., 2], -1, 1)), lon_of(d)
    cell = math.pi / 6
    soft = np.sin(lon * 6) * np.sin(lat * 6)
    ivory = np.clip(soft * 22 + 0.5, 0, 1)
    cloud = waves(d, rng, 5, 3.0)[..., None]
    rgb = np.array([0.07, 0.06, 0.09]) * (0.8 + 0.5 * cloud)
    rgb = over(rgb, np.array([0.95, 0.91, 0.82]) * (0.90 + 0.12 * cloud), ivory)
    rgb = over(rgb, (0.08, 0.07, 0.10), step(np.abs(lat), 2 * cell, 0.01))
    rgb = over(rgb, (0.90, 0.68, 0.24), step(0.035 - np.abs(np.abs(lat) - 2 * cell), 0, 0.01))
    return rgba(over(rgb, (0.90, 0.68, 0.24), step(0.012 - np.abs(np.abs(lat) - 2 * cell - 0.10), 0, 0.01)))


def ornament(d, rng):
    """Enfeite de Natal: vermelho com flocos de neve e uma faixa de ouro com
    estrelas em volta do meio."""
    z, lon = d[..., 2], lon_of(d)
    rgb = ramp(waves(d, rng, 4, 1.6), [(0, (0.60, 0.04, 0.10)), (1, (0.84, 0.11, 0.19))])
    snow = (1.0, 0.95, 0.89)
    # Três coroas de flocos de cada lado da faixa, desencontradas.
    for lat, count, reach in ((0.50, 7, 0.22), (0.95, 5, 0.17), (1.40, 1, 0.20)):
        for side in (1, -1):
            for k in range(count):
                a = 2 * math.pi * (k + (0.5 if side < 0 else 0)) / count + lat
                centre = np.array([math.cos(lat) * math.cos(a), math.cos(lat) * math.sin(a), side * math.sin(lat)])
                east = kit.unit(np.cross((0, 0, 1), centre))
                x, y = d @ east, d @ np.cross(centre, east)
                r = np.hypot(x, y) / (reach * (1.0 if k % 2 == 0 else 0.72))
                fold = np.abs(np.mod(np.arctan2(y, x) + math.pi / 6, math.pi / 3) - math.pi / 6)
                px, py = r * np.cos(fold), r * np.sin(fold)
                arm = np.hypot(px - np.clip(px, 0, 1), py)
                t = np.clip(((px - 0.55) * 0.27 + py * 0.27) / (2 * 0.27 ** 2), 0, 1)
                barb = np.hypot(px - 0.55 - 0.27 * t, py - 0.27 * t)
                mask = step(0.075 - np.minimum(arm, barb), 0, 0.05) * (d @ centre > 0.5)
                rgb = over(rgb, snow, mask)
    rgb = over(rgb, (0.66, 0.40, 0.04), step(0.165 - np.abs(z), 0, 0.01))
    rgb = over(rgb, (1.0, 0.77, 0.22), step(0.140 - np.abs(z), 0, 0.01))
    # Estrelas de cinco pontas na faixa: o raio da borda em função do ângulo.
    count = 12
    u = (np.mod(lon * count / (2 * math.pi), 1) - 0.5) * 2 * math.pi / count
    around = np.abs(np.mod(np.arctan2(u, z) + math.pi / 5, 2 * math.pi / 5) - math.pi / 5)
    outer, inner = 0.095, 0.042
    edge = outer * inner * math.sin(math.pi / 5) / (
        inner * np.sin(math.pi / 5 - around) + outer * np.sin(around))
    return rgba(over(rgb, (0.66, 0.06, 0.15), step(edge - np.hypot(u, z), 0, 0.008)))


SKINS = [
    ("ball_galaxy", galaxy),
    ("ball_flames", flames),
    ("ball_ocean", ocean),
    ("ball_melon", melon),
    ("ball_wood", wood),
    ("ball_checker", checker),
    ("ball_ornament", ornament),
]


def main():
    scene = kit.reset()
    os.makedirs(SKINS_OUT, exist_ok=True)
    os.makedirs(bb.RENDERS, exist_ok=True)
    dirs = kit.sphere_dirs(H, W)
    mats = {"hole": kit.material("hole", kit.hex_rgb("15121a"), roughness=0.8)}
    images = []
    for index, (skin, paint) in enumerate(SKINS):
        img = kit.image_from_array(skin, paint(dirs, np.random.default_rng(100 + index)))
        kit.save_png(img, os.path.join(SKINS_OUT, skin + ".png"))
        images.append(img)

    # Uma bola com o mármore só para ter a malha com os furos; cada cópia troca o material.
    mats["ball"] = kit.material("ball", (0.7, 0.7, 0.7), roughness=0.15, coat=1.0)
    col = kit.new_collection("skins")
    ball = bb.build_ball(col, mats)
    ball.hide_render = True
    floor = bpy.data.meshes.new("floor")
    floor.from_pydata([(-3, -3, 0), (3, -3, 0), (3, 3, 0), (-3, 3, 0)], [], [(0, 1, 2, 3)])
    floor_obj = bpy.data.objects.new("floor", floor)
    floor_obj.data.materials.append(kit.material("floor", kit.hex_rgb(bb.SURFACE), roughness=0.6))
    col.objects.link(floor_obj)
    for index, img in enumerate(images):
        copy = ball.copy()
        copy.data = ball.data.copy()
        copy.data.materials[0] = kit.material(SKINS[index][0], image=img, roughness=0.15, coat=1.0)
        copy.location = ((index % 3 - 1) * 0.3, (index // 3) * 0.3, bb.BALL_R)
        copy.rotation_euler = (math.radians(35), 0, math.radians(20 + 25 * index))
        copy.hide_render = False
        col.objects.link(copy)

    bb.setup_render(scene)
    lamp = bpy.data.lights.new("key", "AREA")
    lamp.energy = 60
    lamp.size = 1.5
    key = bpy.data.objects.new("key", lamp)
    key.location = (0.4, -0.6, 1.4)
    scene.collection.objects.link(key)
    cam = kit.camera(scene, "skins", (0.0, -1.05, 0.85), (0.0, 0.17, 0.08), 42)
    kit.render(scene, cam, os.path.join(bb.RENDERS, "5_bolas.png"), 1400, 1000)


# O boneco (`build_bowler.py`) importa as texturas daqui sem refazer as bolas.
if __name__ == "__main__":
    main()
