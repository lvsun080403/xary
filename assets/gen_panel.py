"""合成一张面板示意图（不来自真实截图，全部占位内容），供 README / docs 使用。"""
import io

from PIL import Image, ImageDraw, ImageFont

OUT = r"D:\1\_gh_publish\xary\assets\panel.png"

S = 2                                   # 先按 2 倍画，再缩到 1280x800
W, H = 1180 * S, 800 * S
BG = (11, 15, 20)
CARD = (18, 24, 33)
CARD2 = (22, 29, 39)
LINE = (32, 41, 53)
TXT = (230, 237, 245)
DIM = (127, 142, 161)
FAINT = (86, 99, 115)
GREEN = (52, 211, 153)
AMBER = (245, 181, 74)
CYAN = (96, 190, 235)

CJK = r"C:\Windows\Fonts\msyh.ttc"
CJK_B = r"C:\Windows\Fonts\msyhbd.ttc"
MONO = r"C:\Windows\Fonts\consola.ttf"

im = Image.new("RGB", (W, H), BG)
d = ImageDraw.Draw(im)


def f(path, size):
    return ImageFont.truetype(path, int(size * S))


def text(xy, s, font, fill, anchor="la"):
    d.text((xy[0] * S, xy[1] * S), s, font=font, fill=fill, anchor=anchor)


def card(x, y, w, h, fill=CARD, radius=10):
    d.rounded_rectangle([x * S, y * S, (x + w) * S, (y + h) * S], radius * S, fill=fill, outline=LINE, width=max(1, S // 2))


def chip(x, y, s, fg, bg, font):
    tw = d.textlength(s, font=font) / S
    d.rounded_rectangle([x * S, y * S, (x + tw + 14) * S, (y + 18) * S], 5 * S, fill=bg)
    text((x + 7, y + 3), s, font, fg)


def toggle(x, y, on=True):
    d.rounded_rectangle([x * S, y * S, (x + 34) * S, (y + 19) * S], 10 * S, fill=(38, 82, 66) if on else (40, 48, 60))
    cx = x + (23 if on else 11)
    d.ellipse([(cx - 7) * S, (y + 2.5) * S, (cx + 7) * S, (y + 16.5) * S], fill=GREEN if on else FAINT)


f_title = f(CJK_B, 17)
f_sub = f(MONO, 10)
f_h = f(CJK_B, 13)
f_b = f(CJK, 12)
f_small = f(CJK, 10)
f_mono = f(MONO, 10)
f_mono_s = f(MONO, 9)
f_big = f(MONO, 17)

# ── 标题栏
d.rectangle([0, 0, W, 34 * S], fill=(16, 21, 28))
for i, c in enumerate([(237, 106, 94), (245, 191, 79), (97, 197, 84)]):
    d.ellipse([(14 + i * 17) * S, 12 * S, (26 + i * 17) * S, 24 * S], fill=c)
text((62, 9), "Xary", f(CJK_B, 12), DIM)
text((1070, 9), "14:04:17", f_mono_s, FAINT)

# ── 页头
d.rounded_rectangle([24 * S, 50 * S, 62 * S, 88 * S], 10 * S, fill=(30, 84, 66))
text((34, 57), "x", f(MONO, 16), GREEN)
text((74, 50), "Xary Panel", f(CJK_B, 16), TXT)
text((74, 72), "VLESS · REALITY · 203.0.113.10", f_sub, DIM)

# ── 左栏：连接状态
card(24, 104, 556, 150)
text((40, 116), "连接状态", f_h, DIM)
d.ellipse([40 * S, 146 * S, 48 * S, 154 * S], fill=GREEN)
text((56, 140), "内核运行中", f(CJK_B, 14), TXT)
for i, (k, v, col) in enumerate([("出口 IP", "203.0.113.10", TXT), ("位置", "US / LAX", TXT), ("延迟", "329 ms", AMBER)]):
    x = 40 + i * 176
    d.rounded_rectangle([x * S, 168 * S, (x + 164) * S, 212 * S], 8 * S, fill=CARD2)
    text((x + 12, 175), k, f_small, FAINT)
    text((x + 12, 189), v, f_big if i == 0 else f(CJK_B, 12), col)
for i, (s, col, bg) in enumerate([("启动内核", (150, 226, 197), (27, 63, 51)), ("重启", TXT, (39, 47, 59)),
                                 ("停止", (240, 150, 140), (66, 32, 33)), ("关闭系统代理", TXT, BG)]):
    x = 40 + i * 92
    if i != 3:
        d.rounded_rectangle([x * S, 222 * S, (x + 84) * S, 246 * S], 7 * S, fill=bg)
    text((x + 10, 226), s, f_small, col)

# ── 节点列表
text((40, 264), "节点", f_h, DIM)
nodes = [
    ("LA-HY2-8443", "HY2", "203.0.113.10:8443 · www.bing.com", "UDP", DIM, False),
    ("LA-REALITY", "TLS", "203.0.113.10:443 · www.cloudflare.com", "314 ms", GREEN, False),
    ("LA-REALITY-22", "TLS", "203.0.113.10:22 · www.cloudflare.com", "315 ms", GREEN, False),
    ("LA-REALITY-2053", "TLS", "203.0.113.10:2053 · www.cloudflare.com", "313 ms", GREEN, True),
    ("LA-CF-WS", "WS", "sub.example.com:443 · sub.example.com", "208 ms", GREEN, False),
]
y = 286
for name, tag, addr, lat, lcol, sel in nodes:
    hgt = 52
    d.rounded_rectangle([24 * S, y * S, 580 * S, (y + hgt) * S], 8 * S,
                        fill=(17, 38, 30) if sel else CARD, outline=(45, 92, 72) if sel else LINE, width=max(1, S // 2))
    text((38, y + 8), name, f(CJK_B, 12), TXT)
    tw = d.textlength(name, font=f(CJK_B, 12)) / S
    chip(38 + tw + 8, y + 8, tag, CYAN, (23, 44, 56), f_mono_s)
    text((38, y + 26), addr, f_mono, DIM)
    if lat == "UDP":
        chip(38, y + 40, "UDP", FAINT, CARD2, f_mono_s)
    else:
        chip(38, y + 40, lat, lcol, (24, 40, 34) if lcol == GREEN else CARD2, f_mono_s)
    d.rounded_rectangle([470 * S, (y + 14) * S, (518) * S, (y + 34) * S], 6 * S, fill=(33, 41, 52) if not sel else (21, 58, 45))
    text((482, y + 18), "使用中" if sel else "切换", f_small, TXT)
    y += hgt + 8

# 添加节点输入框
d.rounded_rectangle([24 * S, y * S, 580 * S, (y + 36) * S], 8 * S, fill=CARD, outline=LINE, width=max(1, S // 2))
text((38, y + 11), "粘贴 vless:// 或 hy2:// 链接添加节点", f_small, FAINT)
d.rounded_rectangle([536 * S, (y + 5) * S, 572 * S, (y + 31) * S], 6 * S, fill=(28, 36, 47))
text((546, y + 11), "添加", f_small, DIM)

# ── 右栏：路由模式
card(600, 104, 556, 112)
text((616, 116), "路由模式", f_h, DIM)
for i, (s, on) in enumerate([("规则分流", True), ("全局代理", False), ("全部直连", False)]):
    x = 616 + i * 84
    if on:
        d.rounded_rectangle([x * S, 140 * S, (x + 78) * S, 162 * S], 7 * S, fill=(30, 45, 62), outline=(54, 84, 116), width=S // 2)
    text((x + 12, 144), s, f_small, TXT if on else DIM)
d.rounded_rectangle([616 * S, 176 * S, 780 * S, 204 * S], 8 * S, fill=CARD2)
d.rounded_rectangle([796 * S, 176 * S, 960 * S, 204 * S], 8 * S, fill=CARD2)
text((628, 180), "上行", f_small, FAINT)
text((628, 190), "1.31 MB", f(CJK_B, 11), TXT)
text((808, 180), "下行", f_small, FAINT)
text((808, 190), "1.81 MB", f(CJK_B, 11), TXT)

# ── 快捷开关
card(600, 230, 556, 186)
text((616, 242), "快捷开关", f_h, DIM)
switches = [("广告拦截", "geosite:category-ads-all → block"), ("国内直连", "CN 域名 / IP 不走代理"),
            ("开机自启", "登录时启动 · launchd"), ("自动选路", "15s/轮 · 复探不过才切 · 跳过 hy2 候选")]
sy = 268
for name, sub in switches:
    text((616, sy), name, f_b, TXT)
    text((616, sy + 16), sub, f_small, FAINT)
    toggle(1096, sy + 1)
    sy += 34

# ── 分流规则
card(600, 430, 556, 214)
text((616, 442), "分流规则 · 7", f_h, DIM)
rules = [("阻断 udp:443", "0", (224, 122, 95)), ("拦截广告域名", "1", (224, 122, 95)),
         ("局域网 IP / 域名直连", "2", (96, 190, 235)), ("DeepSeek 直连", "3", (96, 190, 235)),
         ("国内域名直连 geosite:cn", "7", (96, 190, 235)), ("国内 IP 直连 geoip:cn", "1", (96, 190, 235))]
ry = 470
for name, n, col in rules:
    d.ellipse([618 * S, (ry + 4) * S, 623 * S, (ry + 9) * S], fill=col)
    text((630, ry), name, f_small, TXT)
    text((1120, ry), n, f_mono_s, FAINT, anchor="ra")
    ry += 24
text((616, 620), "geosite / geoip 判据 · 面板开关可即时禁用其中分类", f_mono_s, FAINT)

# ── 运行日志
card(24, 686, 1132, 96, fill=(14, 18, 25))
text((40, 696), "运行日志", f_h, DIM)
logs = ["08:14:10.071492 from 127.0.0.1:55943 accepted //www.cloudflare.com:443 [http -> proxy]",
        "08:14:15.216178 from 127.0.0.1:55967 accepted //api.example.com:443 [http -> proxy]",
        "08:14:15.216483 from 127.0.0.1:55968 accepted //cdn.example.net:443 [http -> direct]"]
ly = 718
for s in logs:
    text((40, ly), s, f_mono_s, (110, 128, 148))
    ly += 16

out = im.resize((1280, int(H * 1280 / W)), Image.LANCZOS)
with io.open(OUT, "wb") as fh:
    out.save(fh, "PNG", optimize=True)
print("wrote", OUT, out.size)

