# -*- coding: utf-8 -*-
"""Generate the repository banner and the routing diagram for xary."""
from PIL import Image, ImageDraw, ImageFont

F = "C:/Windows/Fonts/"
def font(name, size):
    return ImageFont.truetype(F + name, size)

BOLD, SEMI, REG, MONO = "seguisb.ttf", "seguisb.ttf", "segoeui.ttf", "consola.ttf"
BG = (11, 13, 17)
PANEL = (18, 21, 27)
TXT = (233, 238, 245)
DIM = (146, 156, 171)
MINT = (94, 234, 212)
BLUE = (96, 165, 250)
AMBER = (251, 191, 36)


def bg(w, h, glow_x=None):
    img = Image.new("RGB", (w, h), BG)
    d = ImageDraw.Draw(img)
    for x in range(0, w, 40):
        d.line([(x, 0), (x, h)], fill=(16, 18, 23))
    for y in range(0, h, 40):
        d.line([(0, y), (w, y)], fill=(16, 18, 23))
    gx = w - 460 if glow_x is None else glow_x
    glow = Image.new("RGB", (w, h), BG)
    gd = ImageDraw.Draw(glow)
    gd.ellipse([gx, -220, gx + 580, 380], fill=(9, 40, 39))
    return Image.blend(img, glow, 0.5)


def dashed(d, p0, p1, fill, step=10, dash=6, width=2):
    (x0, y0), (x1, y1) = p0, p1
    n = max(1, int(((x1 - x0) ** 2 + (y1 - y0) ** 2) ** 0.5))
    for i in range(0, n, step):
        a, b = i / n, min(1.0, (i + dash) / n)
        d.line([(x0 + (x1 - x0) * a, y0 + (y1 - y0) * a),
                (x0 + (x1 - x0) * b, y0 + (y1 - y0) * b)], fill=fill, width=width)


def arrow(d, x0, x1, y, col=(90, 98, 112)):
    d.line([(x0, y), (x1 - 8, y)], fill=col, width=2)
    d.polygon([(x1, y), (x1 - 9, y - 4), (x1 - 9, y + 4)], fill=col)


def banner(path):
    W, H = 1280, 400
    img = bg(W, H, glow_x=900)
    d = ImageDraw.Draw(img)
    x = 64
    d.rectangle([x, 84, x + 4, 306], fill=MINT)
    x += 26
    d.text((x, 80), "M A C O S   ·   W I N D O W S   ·   X R A Y   2 6 . 1 1", font=font(SEMI, 15), fill=(120, 210, 200))
    d.text((x, 110), "Xary", font=font(BOLD, 92), fill=TXT)
    d.text((x + 268, 158), "one core, two OSes", font=font(REG, 25), fill=DIM)
    d.text((x, 232), "Native AppKit shell and a local control panel on macOS.", font=font(REG, 21), fill=(203, 211, 222))
    d.text((x, 262), "Portable batch + PowerShell launcher on Windows.", font=font(REG, 21), fill=(203, 211, 222))
    d.text((x, 292), "The routing table lives outside the core — a rule edit is never a reinstall.", font=font(REG, 21), fill=(150, 220, 208))

    chips = [("macOS 13+", MINT), ("Windows 10/11", BLUE), ("13 routing groups", AMBER)]
    cx = x
    for text, col in chips:
        tw = d.textlength(text, font=font(SEMI, 15))
        d.rounded_rectangle([cx, 334, cx + tw + 26, 362], radius=14,
                            outline=(col[0] // 2, col[1] // 2, col[2] // 2), width=1,
                            fill=(col[0] // 10, col[1] // 10, col[2] // 10))
        d.text((cx + 13, 341), text, font=font(SEMI, 15), fill=col)
        cx += tw + 38

    # motif: two shells over one core
    ox, oy = 1006, 78
    bw = 214
    d.rounded_rectangle([ox, oy, ox + bw, oy + 74], radius=13, outline=(45, 212, 191), width=2)
    d.text((ox + 18, oy + 14), "macOS", font=font(SEMI, 18), fill=MINT)
    d.text((ox + 18, oy + 42), "app + panel :2080", font=font(REG, 14), fill=DIM)
    d.rounded_rectangle([ox, oy + 232, ox + bw, oy + 306], radius=13, outline=(96, 165, 250), width=2)
    d.text((ox + 18, oy + 246), "Windows", font=font(SEMI, 18), fill=BLUE)
    d.text((ox + 18, oy + 274), "bat + ps1 + exe", font=font(REG, 14), fill=DIM)
    cx0 = ox + bw // 2
    dashed(d, (cx0, oy + 76), (cx0, oy + 138), (70, 78, 90))
    dashed(d, (cx0, oy + 178), (cx0, oy + 230), (70, 78, 90))
    d.ellipse([cx0 - 58, oy + 136, cx0 + 58, oy + 180], outline=AMBER, width=2, fill=(32, 27, 12))
    d.text((cx0, oy + 158), "xray core", font=font(MONO, 14), fill=AMBER, anchor="mm")
    img.save(path)
    print("wrote", path)


def routing(path):
    W, H = 1120, 470
    img = bg(W, H, glow_x=760)
    d = ImageDraw.Draw(img)
    d.text((48, 38), "One request, three possible exits", font=font(BOLD, 30), fill=TXT)
    d.text((48, 78), "Xary is the left half; every outbound after the tunnel is your own server.", font=font(REG, 17), fill=DIM)

    chain = [
        ("App", "browser / CLI", 44, 166, 116, MINT),
        ("local ports", "socks 10809 · http 10810", 190, 166, 226, MINT),
        ("xray core", "routing table → outbound", 430, 166, 220, AMBER),
        ("transport", "REALITY · VLESS-WS · hysteria2", 680, 166, 250, AMBER),
        ("server", ":443 · uuid", 960, 166, 112, BLUE),
    ]
    for title, sub, bx, by, bw, col in chain:
        d.rounded_rectangle([bx, by, bx + bw, by + 82], radius=12, fill=PANEL,
                            outline=(col[0] // 2, col[1] // 2, col[2] // 2))
        d.text((bx + 16, by + 14), title, font=font(SEMI, 18), fill=col)
        d.text((bx + 16, by + 44), sub, font=font(REG, 13), fill=DIM)
    arrow(d, 160, 190, 207)
    arrow(d, 400, 430, 207)
    arrow(d, 650, 680, 207)
    arrow(d, 930, 960, 207)

    # fan-out
    y = 300
    outs = [
        ("direct", "domestic sites, LAN, CN DNS", 54, 236, MINT, "94,234,212"),
        ("proxy", "AI tools, Google, Telegram, GitHub", 330, 300, AMBER, "251,191,36"),
        ("block", "ad domains, udp:443 QUIC", 650, 280, (244, 114, 114), "244,114,114"),
    ]
    for title, sub, bx, bw, col, _ in outs:
        d.rounded_rectangle([bx, y, bx + bw, y + 76], radius=12, fill=PANEL,
                            outline=(col[0] // 2, col[1] // 2, col[2] // 2))
        d.text((bx + 16, y + 12), title, font=font(SEMI, 18), fill=col)
        d.text((bx + 16, y + 42), sub, font=font(REG, 13), fill=DIM)
    cxc = 430 + 220 // 2
    d.line([(cxc, 248), (cxc, 274)], fill=(90, 98, 112), width=2)
    d.line([(172, 274), (790, 274)], fill=(90, 98, 112), width=2)
    for bx in (172, 480, 790):
        d.line([(bx, 274), (bx, 300)], fill=(90, 98, 112), width=2)

    d.text((48, 414), "Fallback is tcp,udp → proxy. UDP 443 is blocked on purpose: QUIC over a lossy path stalls in the handshake.",
           font=font(REG, 14), fill=(96, 104, 118))
    img.save(path)
    print("wrote", path)


if __name__ == "__main__":
    banner("D:/1/_gh_publish/xary/assets/banner.png")
    routing("D:/1/_gh_publish/xary/assets/routing.png")



