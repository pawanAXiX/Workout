from PIL import Image, ImageDraw, ImageFont
import os

OUT = "/tmp/opencode/gym-mockups"
FONT = os.path.join(os.path.dirname(__file__), "..", "..", "ReferenceAssets", "Inter.ttf")
W, H = 390, 844
S = 3

# Plate Logic palette, derived from the existing app icon
CHALK = "#F4EFE7"
SURFACE = "#FFFDF9"
INK = "#17213B"
INK_SOFT = "#263456"
INK_MUTED = "#5E6578"
LINE = "#DED6CA"
LINE_SOFT = "#EAE3D8"
PEACH = "#FFB6A0"
PEACH_SOFT = "#FFE1D6"
BURNT = "#A94729"
SUCCESS = "#2D6B58"
WHITE = "#FFFFFF"
HERO_MUTED = "#C4CCDE"
HERO_LINE = "#31405F"
TAB_MUTED = "#8C91A0"
DARK = "#0A1020"


def col(hexv, alpha=255):
    h = hexv.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), alpha)


_font_cache = {}


def F(size, weight="Regular"):
    key = (round(size * 10), weight)
    if key not in _font_cache:
        f = ImageFont.truetype(FONT, int(round(size * S)))
        f.set_variation_by_name(weight)
        _font_cache[key] = f
    return _font_cache[key]


def P(v):
    return int(round(v * S))


class Screen:
    def __init__(self, bg=CHALK):
        self.im = Image.new("RGBA", (W * S, H * S), col(bg))
        self.d = ImageDraw.Draw(self.im)

    def rr(self, x, y, w, h, r, fill=None, outline=None, width=1):
        self.d.rounded_rectangle(
            [P(x), P(y), P(x + w), P(y + h)],
            radius=P(r),
            fill=col(fill) if fill else None,
            outline=col(outline) if outline else None,
            width=max(1, P(width)),
        )

    def rect(self, x, y, w, h, fill):
        self.d.rectangle([P(x), P(y), P(x + w), P(y + h)], fill=col(fill))

    def circle(self, cx, cy, r, fill=None, outline=None, width=1):
        self.d.ellipse(
            [P(cx - r), P(cy - r), P(cx + r), P(cy + r)],
            fill=col(fill) if fill else None,
            outline=col(outline) if outline else None,
            width=max(1, P(width)),
        )

    def line(self, x1, y1, x2, y2, color, width=1):
        self.d.line([P(x1), P(y1), P(x2), P(y2)], fill=col(color), width=max(1, P(width)))

    def poly(self, pts, fill=None, outline=None, width=1):
        pp = [(P(x), P(y)) for x, y in pts]
        self.d.polygon(pp, fill=col(fill) if fill else None, outline=col(outline) if outline else None, width=max(1, P(width)))

    def text(self, x, y, s, size, weight="Regular", color=INK, anchor="la"):
        self.d.text((P(x), P(y)), s, font=F(size, weight), fill=col(color), anchor=anchor)

    def tracked(self, x, y, s, size, weight="SemiBold", color=INK_MUTED, anchor="la", tracking=1.2):
        f = F(size, weight)
        tr = tracking * S
        widths = [self.d.textlength(ch, font=f) for ch in s]
        total = sum(widths) + tr * max(0, len(s) - 1)
        if anchor == "ma":
            xx = P(x) - total / 2
            yy = P(y)
            base_anchor = "la"
        elif anchor == "mm":
            xx = P(x) - total / 2
            yy = P(y)
            base_anchor = "ma"
        elif anchor == "ra":
            xx = P(x) - total
            yy = P(y)
            base_anchor = "la"
        else:
            xx = P(x)
            yy = P(y)
            base_anchor = "la"
        for ch, w in zip(s, widths):
            self.d.text((xx, yy), ch, font=f, fill=col(color), anchor=base_anchor)
            xx += w + tr
        return total / S

    def text_w(self, s, size, weight="Regular"):
        return self.d.textlength(s, font=F(size, weight)) / S

    def save(self, name):
        os.makedirs(OUT, exist_ok=True)
        path = os.path.join(OUT, name)
        self.im.convert("RGB").save(path, quality=95)
        print(path)


def status_bar(sc, ink=INK, island=DARK):
    sc.text(28, 16, "9:41", 14, "SemiBold", ink)
    sc.rr(135, 11, 120, 34, 17, fill=island)
    # signal bars
    for i, h in enumerate([4, 6, 8, 10]):
        sc.rr(304 + i * 5, 31 - h, 3, h, 1.4, fill=ink)
    # battery
    sc.rr(336, 21, 24, 12, 3.2, outline=ink, width=1.3)
    sc.rr(338, 23, 17, 8, 1.6, fill=ink)
    sc.rr(361.5, 24.5, 2.2, 5, 1.1, fill=ink)


def home_indicator(sc, color=INK):
    sc.rr(128, 831, 134, 5, 2.5, fill=color)


def profile_button(sc, x=326, y=74, size=40):
    cx, cy = x + size / 2, y + size / 2
    sc.circle(cx, cy, size / 2, fill=SURFACE, outline=LINE, width=1)
    sc.circle(cx, cy - 4.2, 4.4, fill=INK)
    sc.rr(cx - 7.2, cy + 1.5, 14.4, 8, 4, fill=INK)


def draw_today_icon(sc, cx, cy, color, bg):
    sc.rr(cx - 10, cy - 1.5, 20, 3, 1.5, fill=color)
    sc.rr(cx - 7.5, cy - 7.5, 3.6, 15, 1.8, fill=color)
    sc.rr(cx - 12, cy - 4.8, 2.8, 9.6, 1.4, fill=color)
    sc.rr(cx + 3.9, cy - 7.5, 3.6, 15, 1.8, fill=color)
    sc.rr(cx + 9.2, cy - 4.8, 2.8, 9.6, 1.4, fill=color)


def draw_plan_icon(sc, cx, cy, color, bg):
    sc.rr(cx - 7.5, cy - 8, 15, 17, 3, fill=color)
    sc.rr(cx - 4.5, cy - 10, 9, 4, 2, fill=color)
    for j in range(3):
        sc.rr(cx - 3.8, cy - 2.6 + j * 3.4, 7.6, 1.5, 0.7, fill=bg)


def draw_history_icon(sc, cx, cy, color, bg):
    sc.circle(cx, cy, 9.5, fill=color)
    sc.line(cx, cy, cx, cy - 5.2, bg, 1.8)
    sc.line(cx, cy, cx + 4.2, cy + 2.2, bg, 1.8)


def draw_progress_icon(sc, cx, cy, color, bg):
    sc.rr(cx - 9, cy, 5, 9, 2, fill=color)
    sc.rr(cx - 2.5, cy - 4.5, 5, 13.5, 2, fill=color)
    sc.rr(cx + 4, cy - 9, 5, 18, 2, fill=color)


def draw_coach_icon(sc, cx, cy, color, bg):
    sc.rr(cx - 10, cy - 8.5, 20, 15, 6.5, fill=color)
    sc.poly([(cx - 5.5, cy + 5.5), (cx - 1.5, cy + 5.5), (cx - 5.5, cy + 10)], fill=color)
    for dx in (-4.8, 0, 4.8):
        sc.circle(cx + dx, cy - 1, 1.25, fill=bg)


def tab_bar(sc, active):
    sc.rect(0, 760, W, 84, SURFACE)
    sc.line(0, 760, W, 760, LINE_SOFT, 1)
    items = [("Today", draw_today_icon), ("Plan", draw_plan_icon), ("History", draw_history_icon),
             ("Progress", draw_progress_icon), ("Coach", draw_coach_icon)]
    step = W / 5
    for i, (label, fn) in enumerate(items):
        cx = step * i + step / 2
        selected = label == active
        color = INK if selected else TAB_MUTED
        fn(sc, cx, 780, color, SURFACE)
        sc.text(cx, 797, label, 10.2, "SemiBold" if selected else "Medium", color, anchor="ma")
    home_indicator(sc)


def chevron_right(sc, x, y, color=INK_MUTED, size=4.5, width=1.7):
    sc.line(x - size / 2, y - size, x + size / 2, y, color, width)
    sc.line(x + size / 2, y, x - size / 2, y + size, color, width)


def chevron_down(sc, x, y, color=INK_MUTED, size=4.2, width=1.7):
    sc.line(x - size, y - size / 2, x, y + size / 2, color, width)
    sc.line(x, y + size / 2, x + size, y - size / 2, color, width)


def check(sc, cx, cy, color, width=1.7, size=4.4):
    sc.line(cx - size, cy, cx - size * 0.2, cy + size * 0.75, color, width)
    sc.line(cx - size * 0.2, cy + size * 0.75, cx + size * 1.05, cy - size * 0.75, color, width)


def plate_progress(sc, x, y, active=2, total=4, scale=1.0, color_fill=PEACH, color_rest="#4A5879", bar=HERO_MUTED):
    # x,y is left/top of 72x46 motif
    heights = [20, 40, 40, 20]
    widths = [7, 10, 10, 7]
    cx = x
    cy = y + 23
    for i in range(total):
        h = heights[i] * scale
        w = widths[i] * scale
        if i < active:
            sc.rr(cx, cy - h / 2, w, h, w / 2, fill=color_fill)
        else:
            sc.rr(cx, cy - h / 2, w, h, w / 2, outline=color_rest, width=1.4)
        cx += w + 4.5 * scale
    total_w = cx - x - 4.5 * scale
    sc.rr(x - 6, cy - 2.0 * scale, total_w + 12, 4.0 * scale, 2.0 * scale, fill=bar)


def draw_today():
    sc = Screen()
    status_bar(sc)
    sc.tracked(24, 70, "TUESDAY · 22 DEC", 10.8, "SemiBold", INK_MUTED, tracking=1.15)
    sc.text(24, 86, "Today", 34, "Bold", INK)
    profile_button(sc)

    # Hero
    sc.rr(24, 144, 342, 336, 24, fill=INK)
    sc.tracked(46, 168, "WEEK 3 · SESSION 2", 10.2, "SemiBold", PEACH, tracking=1.15)
    sc.text(46, 185, "Lower A", 35, "Bold", WHITE)
    sc.text(46, 232, "5 exercises · 17 working sets", 14, "Medium", HERO_MUTED)
    plate_progress(sc, 287, 171, active=2, total=4, scale=1.0)

    rows = [("Back Squat", "4 × 5"), ("Romanian Deadlift", "3 × 8"), ("+3 more", "")]
    y = 270
    for idx, (name, value) in enumerate(rows):
        c = HERO_MUTED if idx == 2 else WHITE
        sc.text(46, y, name, 14.5, "SemiBold" if idx < 2 else "Medium", c)
        if value:
            sc.text(344, y, value, 14.5, "SemiBold", HERO_MUTED, anchor="ra")
        if idx < 2:
            sc.line(46, y + 30, 344, y + 30, HERO_LINE, 1)
        y += 38

    # Primary CTA
    sc.rr(46, 406, 298, 52, 26, fill=PEACH)
    label = "Start workout"
    tw = sc.text_w(label, 16, "Bold")
    total = tw + 22
    start = 195 - total / 2
    sc.poly([(start, 431), (start, 443), (start + 11, 437)], fill=INK)
    sc.text(start + 20, 431, label, 16, "Bold", INK)

    # This week
    sc.text(24, 502, "This week", 17, "Bold", INK)
    sc.text(366, 507, "Week 3 of 8", 11.5, "Medium", INK_MUTED, anchor="ra")
    sc.rr(24, 532, 342, 68, 16, fill=SURFACE, outline=LINE_SOFT)
    days = ["M", "T", "W", "T", "F", "S", "S"]
    dates = ["21", "22", "23", "24", "25", "26", "27"]
    cell = 342 / 7
    for i, (d, n) in enumerate(zip(days, dates)):
        cx = 24 + cell * i + cell / 2
        sc.text(cx, 541, d, 10.3, "SemiBold", INK_MUTED, anchor="ma")
        if i == 0:
            sc.circle(cx, 571, 13.5, fill=INK)
            check(sc, cx, 571, WHITE, 1.6, 4.1)
        elif i == 1:
            sc.circle(cx, 571, 13.5, fill=PEACH)
            sc.text(cx, 563.5, n, 11.5, "Bold", INK, anchor="ma")
        else:
            sc.circle(cx, 571, 13.5, fill=None, outline=LINE, width=1.2)
            sc.text(cx, 563.5, n, 11.5, "Medium", INK_MUTED, anchor="ma")

    # Up next
    sc.text(24, 619, "Up next", 17, "Bold", INK)
    sc.rr(24, 646, 342, 58, 16, fill=SURFACE, outline=LINE_SOFT)
    sc.tracked(40, 656, "WEDNESDAY · 23 DEC", 9.4, "SemiBold", INK_MUTED, tracking=1.0)
    sc.text(40, 672, "Upper A", 15.5, "SemiBold", INK)
    chevron_right(sc, 345, 675, INK_MUTED, 4.6, 1.7)

    # Secondary link
    sc.circle(34, 732, 9, fill=None, outline=LINE, width=1.2)
    sc.line(30.5, 732, 37.5, 732, INK_MUTED, 1.5)
    sc.line(34, 728.5, 34, 735.5, INK_MUTED, 1.5)
    sc.text(50, 724, "Recovery & measurements", 13.5, "Medium", INK_MUTED)
    chevron_right(sc, 352, 732, INK_MUTED, 4.3, 1.6)

    tab_bar(sc, "Today")
    sc.save("01-today.png")


def draw_logger():
    sc = Screen()
    status_bar(sc)

    # Nav bar
    sc.rr(24, 64, 36, 36, 18, fill=SURFACE, outline=LINE_SOFT)
    sc.line(45, 76, 39, 82, INK, 1.9)
    sc.line(39, 82, 45, 88, INK, 1.9)
    sc.text(195, 74, "Workout", 15, "SemiBold", INK, anchor="ma")
    sc.text(366, 74, "Finish", 15, "SemiBold", BURNT, anchor="ra")

    # Exercise title and progress
    sc.text(24, 114, "Back Squat", 34, "Bold", INK)
    sc.text(24, 158, "Set 2 of 4", 14, "Medium", INK_MUTED)
    plate_progress(sc, 288, 148, active=2, total=4, scale=0.55, color_fill=PEACH,
                   color_rest="#CFC6B8", bar=LINE)

    # Context strip
    sc.rr(24, 188, 342, 84, 18, fill=SURFACE, outline=LINE_SOFT)
    sc.line(195, 204, 195, 256, LINE_SOFT, 1)
    sc.tracked(40, 202, "LAST TIME", 9.6, "SemiBold", INK_MUTED, tracking=1.05)
    sc.text(40, 220, "82.5 kg × 5", 17, "SemiBold", INK)
    sc.tracked(210, 202, "SUGGESTED", 9.6, "SemiBold", INK_MUTED, tracking=1.05)
    sc.text(210, 220, "85 kg × 5", 17, "SemiBold", INK)
    sc.rr(313, 218, 40, 25, 12.5, fill=PEACH)
    sc.text(333, 222.5, "Use", 11.5, "Bold", INK, anchor="ma")

    # Main input card
    sc.rr(24, 288, 342, 188, 24, fill=SURFACE, outline=LINE_SOFT)
    sc.line(195, 308, 195, 456, LINE_SOFT, 1)

    # Weight column
    sc.tracked(112.5, 304, "WEIGHT", 10.2, "SemiBold", INK_MUTED, anchor="ma", tracking=1.05)
    sc.circle(60, 358, 19, fill=CHALK)
    sc.line(54, 358, 66, 358, INK, 2)
    sc.circle(165, 358, 19, fill=CHALK)
    sc.line(159, 358, 171, 358, INK, 2)
    sc.line(165, 352, 165, 364, INK, 2)
    sc.text(112.5, 332, "85", 46, "Bold", INK, anchor="ma")
    sc.text(112.5, 392, "kg", 12.5, "Medium", INK_MUTED, anchor="ma")

    # Reps column
    sc.tracked(282.5, 304, "REPS", 10.2, "SemiBold", INK_MUTED, anchor="ma", tracking=1.05)
    sc.circle(230, 358, 19, fill=CHALK)
    sc.line(224, 358, 236, 358, INK, 2)
    sc.circle(335, 358, 19, fill=CHALK)
    sc.line(329, 358, 341, 358, INK, 2)
    sc.line(335, 352, 335, 364, INK, 2)
    sc.text(282.5, 332, "5", 46, "Bold", INK, anchor="ma")
    sc.text(282.5, 392, "reps", 12.5, "Medium", INK_MUTED, anchor="ma")

    # RIR strip
    sc.rr(24, 490, 342, 38, 14, fill=PEACH_SOFT)
    sc.circle(46, 509, 8, fill=PEACH)
    check(sc, 46, 509, INK, 1.5, 3.5)
    sc.text(62, 501, "Estimated RIR 2  ·  Good form", 12.5, "SemiBold", INK)

    # Completed set
    sc.tracked(24, 550, "COMPLETED", 9.8, "SemiBold", INK_MUTED, tracking=1.1)
    sc.rr(24, 572, 342, 52, 16, fill=SURFACE, outline=LINE_SOFT)
    sc.circle(46, 598, 11.5, fill=INK)
    check(sc, 46, 598, WHITE, 1.5, 3.8)
    sc.text(66, 589, "Set 1", 14.5, "SemiBold", INK)
    sc.text(142, 589, "82.5 kg × 5", 13.8, "SemiBold", INK)
    sc.rr(299, 588, 49, 21, 10.5, fill=CHALK)
    sc.text(323.5, 592, "RIR 2", 10.2, "SemiBold", INK_MUTED, anchor="ma")

    # Rest pill
    sc.rr(145, 704, 100, 30, 15, fill=PEACH_SOFT)
    sc.circle(162, 719, 5.5, fill=None, outline=INK, width=1.3)
    sc.line(162, 715.5, 162, 719, INK, 1.2)
    sc.line(162, 719, 165, 720.5, INK, 1.2)
    sc.text(174, 711, "Rest 1:30", 12, "SemiBold", INK)

    # Bottom CTA bar
    sc.line(0, 752, W, 752, LINE_SOFT, 1)
    sc.rr(24, 766, 342, 52, 26, fill=PEACH)
    sc.text(195, 778, "Log set 2", 16.5, "Bold", INK, anchor="ma")
    home_indicator(sc)
    sc.save("02-logger.png")


def draw_progress():
    sc = Screen()
    status_bar(sc)
    sc.text(24, 68, "Progress", 34, "Bold", INK)
    profile_button(sc)

    # exercise selector
    sc.rr(24, 132, 172, 44, 22, fill=SURFACE, outline=LINE_SOFT)
    sc.text(42, 144, "Back Squat", 15, "SemiBold", INK)
    chevron_down(sc, 172, 154, INK_MUTED, 4.2, 1.7)

    # Hero metric
    sc.rr(24, 194, 342, 140, 24, fill=INK)
    sc.tracked(46, 214, "ESTIMATED 1RM", 10.2, "SemiBold", PEACH, tracking=1.15)
    sc.text(46, 232, "141 kg", 47, "Bold", WHITE)
    sc.text(46, 294, "+2.5 kg this month", 13.5, "SemiBold", PEACH)
    plate_progress(sc, 282, 225, active=3, total=4, scale=0.82, color_fill=PEACH,
                   color_rest="#566586", bar=HERO_MUTED)

    # Chart card
    sc.rr(24, 350, 342, 218, 24, fill=SURFACE, outline=LINE_SOFT)
    sc.text(44, 368, "Load trend", 16.5, "Bold", INK)
    sc.text(346, 372, "8 weeks", 11.5, "Medium", INK_MUTED, anchor="ra")
    # grid
    for gy in (420, 454, 488):
        sc.line(46, gy, 346, gy, LINE_SOFT, 1)
    # area
    pts = [(52, 488), (78, 478), (105, 469), (134, 462), (163, 450), (193, 445),
           (221, 432), (252, 428), (286, 412), (318, 405)]
    area = pts + [(318, 488), (52, 488)]
    sc.poly(area, fill="#F9DFD4")
    sc.d.line([(P(x), P(y)) for x, y in pts], fill=col(INK), width=P(2.6), joint="curve")
    # endpoints
    sc.circle(52, 488, 3.2, fill=INK)
    sc.circle(318, 405, 5.2, fill=PEACH, outline=INK, width=1.6)
    # x labels
    sc.text(52, 510, "W1", 10.5, "Medium", INK_MUTED, anchor="ma")
    sc.text(185, 510, "W4", 10.5, "Medium", INK_MUTED, anchor="ma")
    sc.text(318, 510, "W8", 10.5, "Medium", INK_MUTED, anchor="ma")
    sc.text(44, 540, "Best working set, kg", 11.2, "Medium", INK_MUTED)

    # Coach read
    sc.rr(24, 584, 342, 88, 18, fill=SURFACE, outline=LINE_SOFT)
    sc.rr(24, 598, 4, 60, 2, fill=PEACH)
    sc.tracked(42, 596, "COACH'S READ", 9.6, "SemiBold", BURNT, tracking=1.0)
    sc.text(42, 614, "Add 2.5 kg next session. You hit", 13.6, "Medium", INK)
    sc.text(42, 633, "85 kg at RIR 2 twice.", 13.6, "Medium", INK)

    # Recent sessions
    sc.text(24, 688, "Recent sessions", 16.5, "Bold", INK)
    sc.rr(24, 714, 342, 38, 12, fill=SURFACE, outline=LINE_SOFT)
    sc.text(40, 723, "15 Dec", 12.2, "Medium", INK_MUTED)
    sc.text(92, 722, "85 kg × 5 × 4 sets", 13.2, "SemiBold", INK)
    chevron_right(sc, 345, 733, INK_MUTED, 4.1, 1.6)

    tab_bar(sc, "Progress")
    sc.save("03-progress.png")


def draw_coach():
    sc = Screen()
    status_bar(sc)
    sc.text(24, 68, "Coach", 34, "Bold", INK)
    profile_button(sc)

    # Trust pill
    sc.rr(24, 128, 238, 30, 15, fill=PEACH_SOFT)
    sc.circle(40, 143, 7.5, fill=INK)
    sc.rr(36.5, 142.5, 7, 5.4, 1.3, fill=PEACH)
    sc.d.arc([P(37.8), P(138.5), P(42.2), P(144.2)], 180, 360, fill=col(PEACH), width=P(1.25))
    sc.text(54, 134.5, "History shared  ·  You review changes", 11.6, "SemiBold", INK)

    # User message
    sc.rr(122, 176, 244, 64, 22, fill=INK)
    sc.text(140, 190, "My lower back is tired — can we", 13.8, "Medium", WHITE)
    sc.text(140, 209, "swap RDLs today?", 13.8, "Medium", WHITE)
    sc.text(366, 248, "You · 9:41", 10.5, "Medium", INK_MUTED, anchor="ra")

    # Proposal card
    sc.rr(24, 266, 342, 294, 24, fill=SURFACE, outline=LINE_SOFT)
    sc.tracked(44, 286, "PROPOSED CHANGE", 9.6, "SemiBold", BURNT, tracking=1.05)
    sc.text(44, 304, "Swap Romanian Deadlift", 20.5, "Bold", INK)

    # before row
    sc.rr(44, 340, 302, 40, 12, fill=CHALK)
    sc.text(58, 350, "Romanian Deadlift", 13.8, "Medium", INK_MUTED)
    sc.line(58, 360.5, 177, 360.5, INK_MUTED, 1.1)
    sc.text(332, 350, "3 × 8", 13.2, "Medium", INK_MUTED, anchor="ra")

    # after row
    sc.rr(44, 388, 302, 44, 12, fill=PEACH_SOFT)
    sc.rr(44, 395, 3.5, 30, 1.7, fill=PEACH)
    sc.text(58, 399, "Barbell Hip Thrust", 14.2, "SemiBold", INK)
    sc.text(332, 399, "3 × 10", 13.5, "SemiBold", INK, anchor="ra")

    # explanation
    sc.text(44, 446, "Keeps posterior-chain volume with", 12.5, "Regular", INK_MUTED)
    sc.text(44, 464, "less spinal load.", 12.5, "Regular", INK_MUTED)

    sc.line(44, 490, 346, 490, LINE_SOFT, 1)
    sc.rr(44, 504, 164, 42, 21, fill=INK)
    sc.text(126, 514, "Review changes", 13.2, "SemiBold", WHITE, anchor="ma")
    sc.text(254, 514, "Not now", 13.2, "SemiBold", INK_MUTED)

    # suggestion chips
    chips = [("Review week", 106), ("Adjust today", 114), ("Log a lift", 86)]
    x = 24
    for label, w in chips:
        sc.rr(x, 576, w, 32, 16, fill=CHALK, outline=LINE, width=1)
        sc.text(x + w / 2, 585, label, 12, "SemiBold", INK, anchor="ma")
        x += w + 10

    # composer
    sc.line(0, 678, W, 678, LINE_SOFT, 1)
    sc.rr(24, 696, 288, 44, 22, fill=SURFACE, outline=LINE_SOFT)
    sc.circle(46, 718, 8.5, fill=CHALK)
    sc.line(42, 718, 50, 718, INK, 1.7)
    sc.line(46, 714, 46, 722, INK, 1.7)
    sc.text(64, 709, "Ask Coach…", 14, "Medium", INK_MUTED)
    sc.circle(344, 718, 22, fill=INK)
    sc.line(344, 726, 344, 711, WHITE, 1.8)
    sc.line(338.5, 716, 344, 710.5, WHITE, 1.8)
    sc.line(349.5, 716, 344, 710.5, WHITE, 1.8)

    tab_bar(sc, "Coach")
    sc.save("04-coach.png")


if __name__ == "__main__":
    draw_today()
    draw_logger()
    draw_progress()
    draw_coach()
