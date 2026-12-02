#!/usr/bin/env python3
"""단계 A용 임시 스프라이트 생성기.

최종 소재가 아니다. 인계서 3장의 '낡은 사진 콜라주' 방향을 흉내 내어
동작 검증용 레이어(소 몸통·다리·꼬리, UFO, 조명, 광선, 그림자, 쪽지)를 만든다.
레퍼런스 시안 픽셀은 사용하지 않는다.

출력: Sources/UFOCow/Resources/Sprites/*.png (Retina 2x 픽셀 기준)
필요: Python 3 + Pillow
"""
import math
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "Sources/UFOCow/Resources/Sprites"
SS = 4  # 고해상도로 그린 뒤 축소하는 배율
rng = random.Random(20261124)


def canvas(w, h):
    return Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))


def grain(img, amount=28, mono=0.7):
    """채도 낮은 입자 노이즈. 알파는 건드리지 않는다."""
    w, h = img.size
    noise = Image.effect_noise((w, h), amount).convert("L")
    color = Image.merge("RGB", [Image.effect_noise((w, h), amount).convert("L") for _ in range(3)])
    noise_rgb = Image.blend(color, Image.merge("RGB", [noise] * 3), mono)
    r, g, b, a = img.split()
    base = Image.merge("RGB", (r, g, b))
    # 128을 중심으로 더하고 빼는 오버레이
    shifted = ImageChops.add(base, noise_rgb, scale=1.0, offset=-128)
    return Image.merge("RGBA", (*shifted.split(), a))


def degrade(img, out_w, out_h, low_factor=0.55, blur=0.6, colors=48):
    """저해상도로 떨어뜨렸다가 부드럽게 키우고 입자·감색·약한 번짐을 더한다."""
    low = img.resize((max(1, int(out_w * low_factor)), max(1, int(out_h * low_factor))), Image.LANCZOS)
    up = low.resize((out_w, out_h), Image.BILINEAR)
    up = grain(up, amount=34)
    r, g, b, a = up.split()
    rgb = Image.merge("RGB", (r, g, b)).quantize(colors=colors, dither=Image.FLOYDSTEINBERG).convert("RGB")
    # 약한 색 어긋남(오래된 인쇄물 느낌)
    rr, gg, bb = rgb.split()
    rr = ImageChops.offset(rr, 1, 0)
    rgb = Image.merge("RGB", (rr, gg, bb)).filter(ImageFilter.GaussianBlur(blur))
    a = a.filter(ImageFilter.GaussianBlur(0.5))
    return Image.merge("RGBA", (*rgb.split(), a))


def rough_mask_edge(img, strength=2):
    """오려 붙인 듯한 거친 가장자리."""
    r, g, b, a = img.split()
    jitter = Image.effect_noise(img.size, 90).convert("L").point(lambda v: 255 if v > 118 else 0)
    eroded = a.filter(ImageFilter.MinFilter(strength * 2 + 1))
    edge = ImageChops.subtract(a, eroded)
    keep = ImageChops.multiply(edge, jitter)
    a2 = ImageChops.add(eroded, keep)
    return Image.merge("RGBA", (r, g, b, a2))


def save(img, name):
    OUT.mkdir(parents=True, exist_ok=True)
    img.save(OUT / name)
    print("wrote", name, img.size)


# ---------- 소 (오른쪽을 보는 옆모습) ----------
def cow_body():
    W, H = 200, 120  # 2x 픽셀
    im = canvas(W, H)
    d = ImageDraw.Draw(im)
    s = SS
    hide = (232, 228, 214, 255)
    # 몸통
    d.rounded_rectangle([18 * s, 30 * s, 150 * s, 100 * s], radius=26 * s, fill=hide)
    d.ellipse([10 * s, 34 * s, 60 * s, 98 * s], fill=hide)  # 엉덩이
    # 목과 머리
    d.polygon([(132 * s, 38 * s), (170 * s, 28 * s), (176 * s, 66 * s), (140 * s, 84 * s)], fill=hide)
    d.rounded_rectangle([156 * s, 22 * s, 196 * s, 70 * s], radius=12 * s, fill=hide)
    # 주둥이
    d.rounded_rectangle([172 * s, 50 * s, 199 * s, 74 * s], radius=10 * s, fill=(196, 160, 150, 255))
    d.ellipse([186 * s, 58 * s, 191 * s, 63 * s], fill=(70, 50, 50, 255))
    # 귀와 뿔
    d.polygon([(158 * s, 30 * s), (140 * s, 22 * s), (154 * s, 40 * s)], fill=(40, 36, 34, 255))
    d.polygon([(170 * s, 22 * s), (166 * s, 10 * s), (176 * s, 21 * s)], fill=(214, 204, 170, 255))
    # 눈 (무표정)
    d.ellipse([176 * s, 36 * s, 182 * s, 41 * s], fill=(20, 18, 18, 255))
    # 무늬: 몸통 안쪽에만
    body_mask = im.split()[3]
    spots = Image.new("L", im.size, 0)
    sd = ImageDraw.Draw(spots)
    for cx, cy, rx, ry in [(48, 52, 22, 16), (95, 70, 26, 20), (122, 42, 14, 12), (28, 82, 10, 9),
                           (168, 34, 12, 14), (70, 92, 10, 6)]:
        pts = []
        for k in range(14):
            t = k / 14 * math.tau
            jr = 0.75 + rng.random() * 0.45
            pts.append(((cx + math.cos(t) * rx * jr) * s, (cy + math.sin(t) * ry * jr) * s))
        sd.polygon(pts, fill=255)
    spots = ImageChops.multiply(spots, body_mask)
    black = Image.new("RGBA", im.size, (24, 22, 22, 255))
    im = Image.composite(black, im, spots)
    # 배 쪽 음영과 젖
    d = ImageDraw.Draw(im)
    d.ellipse([70 * s, 92 * s, 96 * s, 108 * s], fill=(214, 156, 150, 255))
    shade = Image.new("L", im.size, 0)
    ImageDraw.Draw(shade).rectangle([0, 84 * s, W * s, H * s], fill=70)
    shade = ImageChops.multiply(shade.filter(ImageFilter.GaussianBlur(10 * s)), im.split()[3])
    im = Image.composite(Image.new("RGBA", im.size, (90, 80, 70, 255)), im, shade)
    im = rough_mask_edge(im, strength=2)
    return degrade(im, W, H)


def cow_legs():
    # 엉덩이 쪽 다리 두 개 + 앞다리 두 개. 위쪽 가장자리가 엉덩이선(회전 기준)이다.
    W, H = 160, 64
    im = canvas(W, H)
    d = ImageDraw.Draw(im)
    s = SS
    leg = (226, 222, 208, 255)
    for x in (18, 34, 112, 128):
        d.rounded_rectangle([x * s, 0, (x + 14) * s, 56 * s], radius=5 * s, fill=leg)
        d.rectangle([x * s, 50 * s, (x + 14) * s, 63 * s], fill=(38, 32, 30, 255))  # 발굽
    d.rectangle([30 * s, 10 * s, 46 * s, 30 * s], fill=(28, 26, 26, 255))  # 다리 얼룩
    im = rough_mask_edge(im, strength=1)
    return degrade(im, W, H)


def cow_tail():
    W, H = 30, 70
    im = canvas(W, H)
    d = ImageDraw.Draw(im)
    s = SS
    d.line([(24 * s, 2 * s), (16 * s, 30 * s), (10 * s, 56 * s)], fill=(210, 204, 190, 255), width=4 * s)
    d.ellipse([2 * s, 50 * s, 18 * s, 69 * s], fill=(34, 30, 28, 255))
    return degrade(im, W, H)


# ---------- UFO ----------
def ufo_body():
    W, H = 280, 130
    im = canvas(W, H)
    d = ImageDraw.Draw(im)
    s = SS
    # 돔
    d.ellipse([88 * s, 8 * s, 192 * s, 86 * s], fill=(150, 156, 140, 255))
    d.ellipse([104 * s, 16 * s, 150 * s, 50 * s], fill=(205, 210, 190, 255))  # 반사
    # 접시
    d.ellipse([6 * s, 44 * s, 274 * s, 112 * s], fill=(118, 110, 98, 255))
    d.ellipse([20 * s, 46 * s, 260 * s, 96 * s], fill=(150, 140, 124, 255))
    # 아랫면 고리와 누런 램프
    d.ellipse([60 * s, 84 * s, 220 * s, 124 * s], fill=(70, 64, 56, 255))
    d.ellipse([78 * s, 90 * s, 202 * s, 118 * s], fill=(226, 196, 90, 255))
    d.ellipse([110 * s, 96 * s, 170 * s, 114 * s], fill=(250, 246, 200, 255))
    # 녹·때
    grime = Image.new("L", im.size, 0)
    gd = ImageDraw.Draw(grime)
    for _ in range(70):
        x = rng.uniform(10, 270) * s
        y = rng.uniform(44, 108) * s
        r = rng.uniform(2, 9) * s
        gd.ellipse([x - r, y - r * 0.5, x + r, y + r * 0.5], fill=rng.randint(60, 150))
    grime = ImageChops.multiply(grime.filter(ImageFilter.GaussianBlur(2 * s)), im.split()[3])
    im = Image.composite(Image.new("RGBA", im.size, (64, 48, 36, 255)), im, grime)
    im = rough_mask_edge(im, strength=2)
    return degrade(im, W, H, low_factor=0.5)


def ufo_light():
    W, H = 22, 22
    im = canvas(W, H)
    d = ImageDraw.Draw(im)
    s = SS
    d.ellipse([3 * s, 3 * s, 19 * s, 19 * s], fill=(255, 226, 120, 255))
    d.ellipse([7 * s, 7 * s, 14 * s, 14 * s], fill=(255, 252, 220, 255))
    im = im.filter(ImageFilter.GaussianBlur(1.5 * s))
    return degrade(im, W, H, low_factor=0.7, blur=0.8)


def beam():
    W, H = 340, 540
    im = canvas(W, H)
    top_w, bot_w = 92, 330
    for y in range(H * SS):
        t = y / (H * SS)
        half = (top_w + (bot_w - top_w) * t) / 2 * SS
        cx = W * SS / 2
        alpha = int(205 * (1 - 0.55 * t))
        ImageDraw.Draw(im).line([(cx - half, y), (cx + half, y)], fill=(150, 255, 70, alpha))
    # 가운데가 밝고 가장자리는 옅게
    core = canvas(W, H)
    cd = ImageDraw.Draw(core)
    cd.polygon([(W * SS / 2 - 26 * SS, 0), (W * SS / 2 + 26 * SS, 0),
                (W * SS / 2 + 90 * SS, H * SS), (W * SS / 2 - 90 * SS, H * SS)], fill=(235, 255, 180, 110))
    im = Image.alpha_composite(im, core.filter(ImageFilter.GaussianBlur(18 * SS)))
    im = im.filter(ImageFilter.GaussianBlur(6 * SS))
    return degrade(im, W, H, low_factor=0.4, blur=1.2, colors=40)


def shadow():
    W, H = 150, 30
    im = canvas(W, H)
    ImageDraw.Draw(im).ellipse([10 * SS, 6 * SS, 140 * SS, 24 * SS], fill=(20, 24, 10, 200))
    im = im.filter(ImageFilter.GaussianBlur(5 * SS))
    return im.resize((W, H), Image.LANCZOS)


def note():
    W, H = 56, 44
    im = canvas(W, H)
    d = ImageDraw.Draw(im)
    s = SS
    d.polygon([(4 * s, 8 * s), (50 * s, 3 * s), (53 * s, 38 * s), (7 * s, 41 * s)], fill=(222, 210, 168, 255))
    d.polygon([(40 * s, 4 * s), (50 * s, 3 * s), (51 * s, 14 * s)], fill=(190, 176, 130, 255))  # 접힌 귀퉁이
    for i, y in enumerate((14, 21, 28)):
        d.line([(11 * s, (y + i) * s), ((38 - i * 6) * s, (y - 1) * s)], fill=(70, 60, 80, 255), width=2 * s)
    im = rough_mask_edge(im, strength=1)
    return degrade(im, W, H, low_factor=0.6)


if __name__ == "__main__":
    save(cow_body(), "cow_body.png")
    save(cow_legs(), "cow_legs.png")
    save(cow_tail(), "cow_tail.png")
    save(ufo_body(), "ufo_body.png")
    save(ufo_light(), "ufo_light.png")
    save(beam(), "beam.png")
    save(shadow(), "shadow.png")
    save(note(), "note.png")
