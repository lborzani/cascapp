"""Recorta das fontes Noto (OFL) os símbolos e emojis que as fontes do app não têm.

    python tools/symbols_font.py [pasta com as fontes Noto]

Gera `assets/fonts/NotoSymbols-Subset.ttf` (traço, uma cor) e
`assets/fonts/NotoColorEmoji-Subset.ttf` (PNG colorido, tabela CBDT). A origem são
as fontes que vêm no SDK do Android. Símbolo novo num texto do app: some-o a
`SYMBOLS` ou `EMOJIS` e rode de novo; a `ui_kit_probe` acusa o que faltar.

ponytail: só glifo simples e um tamanho de emoji, que é o que estas fontes trazem.
Se um dia pedir glifo composto ou sequência com ZWJ, trocar por `fonttools`.
"""
import glob
import os
import struct
import sys

SYMBOLS = "→↔⇄▲▴▼▾★♠♣♥♦⚙✓"
# Os emotes do chat e os sinais do Truco, e o que mais se digita no texto livre.
EMOJIS = (
    [chr(c) for c in range(0x1F600, 0x1F650)]
    + [chr(c) for c in range(0x1F910, 0x1F930)]
    + list("❤☕⚡⚽✅❌❓❗✌✨⭐👀👇👈👉👆👊👋👌👍👎👏💀💔💕💖💙💚💛💜💣💤💥💩💪💯"
           "🍀🍺🎁🎂🎉🎮🎯🎱🎲🎳🏁🏆🏎🏐🐔🐢🔥🚀🤴🥇🥈🥉🥰🥳🥺🧡🧠🖤🃏♟")
)
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "fonts")


def tables(data):
    count = struct.unpack(">H", data[4:6])[0]
    found = {}
    for i in range(count):
        tag, _, offset, length = struct.unpack(">4sIII", data[12 + 16 * i:28 + 16 * i])
        found[tag.decode()] = data[offset:offset + length]
    return found


def read_cmap(raw):
    """Código -> glifo, dos formatos 4 e 12 (os únicos que as Noto usam)."""
    result = {}
    for i in range(struct.unpack(">H", raw[2:4])[0]):
        at = struct.unpack(">I", raw[8 + 8 * i:12 + 8 * i])[0]
        kind = struct.unpack(">H", raw[at:at + 2])[0]
        if kind == 12:
            for g in range(struct.unpack(">I", raw[at + 12:at + 16])[0]):
                first, last, glyph = struct.unpack(">III", raw[at + 16 + 12 * g:at + 28 + 12 * g])
                for code in range(first, last + 1):
                    result[code] = glyph + code - first
        elif kind == 4:
            n = struct.unpack(">H", raw[at + 6:at + 8])[0] // 2
            read = lambda start: struct.unpack(">%dH" % n, raw[start:start + 2 * n])
            ends, starts = read(at + 14), read(at + 16 + 2 * n)
            deltas, ranges = read(at + 16 + 4 * n), read(at + 16 + 6 * n)
            for k in range(n):
                for code in range(starts[k], min(ends[k], 0xFFFE) + 1):
                    glyph = code
                    if ranges[k]:
                        spot = at + 16 + 6 * n + 2 * k + ranges[k] + 2 * (code - starts[k])
                        glyph = struct.unpack(">H", raw[spot:spot + 2])[0]
                        if glyph == 0:
                            continue
                    result[code] = (glyph + deltas[k]) & 0xFFFF
    return result


def write_cmap(codes):
    """`codes` em ordem; o glifo é a posição + 1 (o zero é o `.notdef`)."""
    groups = b"".join(struct.pack(">III", ord(c), ord(c), i + 1) for i, c in enumerate(codes))
    table = struct.pack(">HHIII", 12, 0, 16 + len(groups), 0, len(codes)) + groups
    return struct.pack(">HHHHI", 0, 1, 3, 10, 12) + table


def metric(font, glyph):
    """Avanço e recuo de um glifo. Do último avanço em diante só vem o recuo."""
    longs = struct.unpack(">H", font["hhea"][34:36])[0]
    hmtx = font["hmtx"]
    if glyph < longs:
        return hmtx[4 * glyph:4 * glyph + 4]
    recuo = 4 * longs + 2 * (glyph - longs)
    return hmtx[4 * longs - 4:4 * longs - 2] + hmtx[recuo:recuo + 2]


def save(path, base, codes, metrics, extra):
    """Monta o arquivo com as tabelas de `base` que não dependem dos glifos."""
    total = struct.pack(">H", len(codes) + 1)
    # `indexToLocFormat` = 1 (longo), que é como `glyf_tables` escreve.
    out = {tag: base[tag] for tag in ("OS/2", "name")}
    out["head"] = base["head"][:8] + b"\0\0\0\0" + base["head"][12:50] + struct.pack(">h", 1) + base["head"][52:]
    out["hhea"] = base["hhea"][:34] + total
    out["maxp"] = base["maxp"][:4] + total + base["maxp"][6:]
    out["post"] = struct.pack(">I", 0x30000) + base["post"][4:32]
    out["hmtx"] = b"".join(metrics)
    out["cmap"] = write_cmap(codes)
    out.update(extra)
    power = len(out).bit_length() - 1
    header = struct.pack(">IHHHH", 0x10000, len(out), 16 << power, power, 16 * len(out) - (16 << power))
    offset, directory, body = 12 + 16 * len(out), b"", b""
    for tag in sorted(out):
        padded = out[tag] + b"\0" * (-len(out[tag]) % 4)
        checksum = sum(struct.unpack(">%dI" % (len(padded) // 4), padded)) & 0xFFFFFFFF
        directory += struct.pack(">4sIII", tag.encode(), checksum, offset + len(body), len(out[tag]))
        body += padded
    with open(path, "wb") as f:
        f.write(header + directory + body)
    print("%s: %d glifos, %d KB" % (os.path.basename(path), len(codes), os.path.getsize(path) // 1024))


def symbols(sources):
    fonts = [(font, read_cmap(font["cmap"])) for font in sources]
    codes = sorted(SYMBOLS)
    glyphs, metrics = [b""], [struct.pack(">Hh", 1024, 0)]
    for code in codes:
        font, glyph = next(((f, m[ord(code)]) for f, m in fonts if ord(code) in m), (None, 0))
        assert font, "nenhuma fonte tem " + code
        long_format = struct.unpack(">h", font["head"][50:52])[0]
        a, b = struct.unpack(">2I", font["loca"][4 * glyph:4 * glyph + 8]) if long_format \
            else [2 * v for v in struct.unpack(">2H", font["loca"][2 * glyph:2 * glyph + 4])]
        shape = font["glyf"][a:b]
        assert shape and struct.unpack(">h", shape[:2])[0] >= 0, "glifo composto ou vazio: " + code
        glyphs.append(shape + b"\0" * (-len(shape) % 4))
        metrics.append(metric(font, glyph))
    ends = [sum(map(len, glyphs[:i])) for i in range(len(glyphs) + 1)]
    save(os.path.join(OUT, "NotoSymbols-Subset.ttf"), sources[0], codes, metrics,
         {"glyf": b"".join(glyphs), "loca": struct.pack(">%dI" % len(ends), *ends)})


def emojis(font):
    cmap = read_cmap(font["cmap"])
    codes = sorted(set(EMOJIS))
    index, images = font["CBLC"], font["CBDT"]
    array, _, count = struct.unpack(">III", index[8:20])
    pictures = {}
    for i in range(count):
        first, last, extra = struct.unpack(">HHI", index[array + 8 * i:array + 8 * i + 8])
        at = array + extra
        kind, image, start = struct.unpack(">HHI", index[at:at + 8])
        assert (kind, image) == (1, 17), "formato de emoji inesperado"
        spots = struct.unpack(">%dI" % (last - first + 2), index[at + 8:at + 8 + 4 * (last - first + 2)])
        for k in range(last - first + 1):
            pictures[first + k] = images[start + spots[k]:start + spots[k + 1]]
    missing = [c for c in codes if not pictures.get(cmap.get(ord(c), 0))]
    assert not missing, "sem desenho na fonte: " + " ".join(missing)
    chosen = [pictures[cmap[ord(c)]] for c in codes]
    ends = [sum(map(len, chosen[:i])) for i in range(len(chosen) + 1)]
    subtable = struct.pack(">HHI", 1, 17, 4) + struct.pack(">%dI" % len(ends), *ends)
    listing = struct.pack(">HHI", 1, len(codes), 8) + subtable
    # O registro do tamanho: de onde a lista começa, quanto mede e quais glifos cobre.
    strike = struct.pack(">IIII", 56, len(listing), 1, 0) + index[24:48] \
        + struct.pack(">HH", 1, len(codes)) + index[52:56]
    metrics = [struct.pack(">Hh", 2550, 0)] + [metric(font, cmap[ord(c)]) for c in codes]
    save(os.path.join(OUT, "NotoColorEmoji-Subset.ttf"), font, codes, metrics,
         {"CBLC": index[:4] + struct.pack(">I", 1) + strike + listing, "CBDT": images[:4] + b"".join(chosen)})


if __name__ == "__main__":
    sdk = os.environ.get("ANDROID_HOME") or os.path.expanduser("~/AppData/Local/Android/Sdk")
    folder = sys.argv[1] if len(sys.argv) > 1 else sorted(glob.glob(sdk + "/platforms/*/data/fonts"))[0]
    load = lambda name: tables(open(os.path.join(folder, name), "rb").read())
    symbols([load("NotoSansSymbols-Regular-Subsetted.ttf"), load("NotoSansSymbols-Regular-Subsetted2.ttf")])
    emojis(load("NotoColorEmoji.ttf"))
