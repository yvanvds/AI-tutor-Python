"""Figures for the lessons, as inline SVG.

A lesson body cannot hold an image file (there is no hosting for lesson
images), but the lesson view renders the HTML as it is, so a drawing can be
part of the text itself: an `<svg>` element with no script and no `style`
attribute, coloured with the variables of `assets/lesson/lesson.css`. It
scales with the width of the page and follows the app's colours.

Every figure is a function of the language, because its labels are text.
The Dutch and the English figure have the same elements in the same order,
so `tooling/translations/check_lessons.py` still sees the same structure.

    python tooling/curriculum/figures.py            # list the figures
    python tooling/curriculum/figures.py preview    # write build/figures_preview.html

A lesson is written with the figure in place: paste the output of
`figure(name, language)` where it belongs. Standard library only.
"""

from __future__ import annotations

import html
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

COLOURS = {
    "fg": "var(--fg)",
    "mute": "var(--fg-mute)",
    "faint": "var(--fg-faint)",
    "line": "var(--ink-4)",
    "accent": "var(--accent)",
    "blue": "var(--syntax-fn)",
    "yellow": "var(--syntax-num)",
    "red": "var(--danger)",
    "pink": "var(--syntax-kw)",
}


class Plot:
    """A small coordinate system: curves, points, lines and labels in data
    coordinates, written out as one `<svg>` element."""

    def __init__(self, x0, x1, y0, y1, label, width=640, height=300, left=46, right=18, top=16, bottom=34):
        self.x0, self.x1, self.y0, self.y1 = x0, x1, y0, y1
        self.w, self.h = width, height
        self.l, self.r, self.t, self.b = left, right, top, bottom
        self.label = label
        self.parts: list[str] = []

    # ---- coordinates ---------------------------------------------------------

    def px(self, x):
        return round(self.l + (x - self.x0) / (self.x1 - self.x0) * (self.w - self.l - self.r), 1)

    def py(self, y):
        return round(self.t + (self.y1 - y) / (self.y1 - self.y0) * (self.h - self.t - self.b), 1)

    # ---- elements ------------------------------------------------------------

    def axes(self, xticks=(), yticks=(), grid=False):
        """The horizontal axis at y = 0 (or the bottom edge when 0 is out of
        range), the vertical axis at the left edge, and numbered ticks."""
        base = self.py(0) if self.y0 <= 0 <= self.y1 else self.py(self.y0)
        for x in xticks:
            if grid:
                self.parts.append(f'<line x1="{self.px(x)}" y1="{self.t}" x2="{self.px(x)}" y2="{self.h - self.b}" stroke="{COLOURS["line"]}" stroke-width="1"/>')
            self.parts.append(f'<text x="{self.px(x)}" y="{self.h - self.b + 20}" text-anchor="middle" fill="{COLOURS["faint"]}" font-family="var(--font-mono)" font-size="13">{_num(x)}</text>')
        for y in yticks:
            if grid:
                self.parts.append(f'<line x1="{self.l}" y1="{self.py(y)}" x2="{self.w - self.r}" y2="{self.py(y)}" stroke="{COLOURS["line"]}" stroke-width="1"/>')
            self.parts.append(f'<text x="{self.l - 8}" y="{self.py(y) + 4}" text-anchor="end" fill="{COLOURS["faint"]}" font-family="var(--font-mono)" font-size="13">{_num(y)}</text>')
        self.parts.append(f'<line x1="{self.l}" y1="{base}" x2="{self.w - self.r}" y2="{base}" stroke="{COLOURS["mute"]}" stroke-width="1.5"/>')
        self.parts.append(f'<line x1="{self.l}" y1="{self.t}" x2="{self.l}" y2="{self.h - self.b}" stroke="{COLOURS["mute"]}" stroke-width="1.5"/>')

    def curve(self, f, colour="blue", start=None, end=None, n=120, width=2.5):
        start = self.x0 if start is None else start
        end = self.x1 if end is None else end
        pts = []
        for i in range(n + 1):
            x = start + (end - start) * i / n
            y = f(x)
            if self.y0 <= y <= self.y1:
                pts.append(f"{self.px(x)},{self.py(y)}")
        self.parts.append(f'<polyline points="{" ".join(pts)}" fill="none" stroke="{COLOURS[colour]}" stroke-width="{width}"/>')

    def path(self, points, colour="blue", width=2.5):
        """Straight pieces through [points], as `plt.plot` draws a list."""
        pts = " ".join(f"{self.px(x)},{self.py(y)}" for x, y in points)
        self.parts.append(f'<polyline points="{pts}" fill="none" stroke="{COLOURS[colour]}" stroke-width="{width}"/>')

    def column(self, xa, xb, y, colour="blue", opacity=0.7):
        """A vertical bar from the horizontal axis up to height y."""
        self.parts.append(f'<rect x="{self.px(xa)}" y="{self.py(y)}" width="{round(self.px(xb) - self.px(xa), 1)}" height="{round(self.py(0) - self.py(y), 1)}" fill="{COLOURS[colour]}" opacity="{opacity}"/>')

    def segment(self, xa, ya, xb, yb, colour="mute", width=1.5, dashed=False):
        dash = ' stroke-dasharray="5 4"' if dashed else ""
        self.parts.append(f'<line x1="{self.px(xa)}" y1="{self.py(ya)}" x2="{self.px(xb)}" y2="{self.py(yb)}" stroke="{COLOURS[colour]}" stroke-width="{width}"{dash}/>')

    def bar(self, xa, xb, y, colour="accent", thickness=10, opacity=0.45):
        """A horizontal band from xa to xb, centred on height y."""
        self.parts.append(f'<rect x="{self.px(xa)}" y="{self.py(y) - thickness / 2}" width="{round(self.px(xb) - self.px(xa), 1)}" height="{thickness}" rx="3" fill="{COLOURS[colour]}" opacity="{opacity}"/>')

    def point(self, x, y, colour="fg", radius=5):
        self.parts.append(f'<circle cx="{self.px(x)}" cy="{self.py(y)}" r="{radius}" fill="{COLOURS[colour]}"/>')

    def text(self, x, y, s, colour="fg", anchor="middle", dx=0, dy=0, mono=False, size=14):
        font = "var(--font-mono)" if mono else "var(--font-sans)"
        self.parts.append(f'<text x="{round(self.px(x) + dx, 1)}" y="{round(self.py(y) + dy, 1)}" text-anchor="{anchor}" fill="{COLOURS[colour]}" font-family="{font}" font-size="{size}">{html.escape(s, quote=False)}</text>')

    def svg(self) -> str:
        # The description is a <title> child, not an attribute: the tags of
        # the Dutch and the English figure stay identical, and the text
        # travels with the page when it is read as plain text.
        head = f'<svg viewBox="0 0 {self.w} {self.h}" width="100%" role="img">'
        title = f"<title>{html.escape(self.label, quote=False)}</title>"
        return "\n".join([head, title, *self.parts, "</svg>"])


def _num(v) -> str:
    return str(int(v)) if float(v) == int(v) else str(v)


# ---- goal 7: grafieken maken ----------------------------------------------------


def _line_graph(lang):
    t = {
        "nl": ("Een lijn door de vijf punten van de twee lijsten", "uren", "temperatuur"),
        "en": ("A line through the five points of the two lists", "hours", "temperature"),
    }[lang]
    hours, temps = [8, 10, 12, 14, 16], [11, 14, 18, 19, 16]
    p = Plot(7, 17, 9, 21, t[0], bottom=40)
    p.axes(xticks=hours, yticks=(10, 12, 14, 16, 18, 20), grid=True)
    p.path(list(zip(hours, temps)))
    for x, y in zip(hours, temps):
        p.point(x, y, "fg", 4.5)
    p.text(12, 18, "(12, 18)", "yellow", anchor="end", dx=-10, dy=-8, mono=True, size=13)
    p.text(8, 11, "(8, 11)", "yellow", anchor="start", dx=10, dy=14, mono=True, size=13)
    p.text(17, 9, t[1], "mute", anchor="end", dy=34, mono=True, size=13)
    p.text(7, 21, t[2], "mute", anchor="start", dx=10, dy=12, mono=True, size=13)
    return p.svg()


def _scatter(lang):
    t = {
        "nl": ("Vijf losse punten: een leerling per punt", "lengte", "gewicht"),
        "en": ("Five separate points: one student per point", "height", "weight"),
    }[lang]
    heights, weights = [158, 172, 165, 181, 169], [50, 68, 57, 77, 60]
    p = Plot(150, 190, 40, 85, t[0], bottom=40)
    p.axes(xticks=(150, 160, 170, 180, 190), yticks=(50, 60, 70, 80), grid=True)
    for x, y in zip(heights, weights):
        p.point(x, y, "blue", 6)
    p.text(181, 77, "(181, 77)", "yellow", anchor="end", dx=-12, dy=4, mono=True, size=13)
    p.text(190, 40, t[1], "mute", anchor="end", dy=34, mono=True, size=13)
    p.text(150, 85, t[2], "mute", anchor="start", dx=10, dy=12, mono=True, size=13)
    return p.svg()


def _readable_graph(lang):
    t = {
        "nl": ("Een afgewerkte grafiek: titel, aslabels met eenheid, twee lijnen en een legende", "Kosten en opbrengst per maand", "maand", "bedrag (euro)", "kosten", "opbrengst"),
        "en": ("A finished graph: title, axis labels with a unit, two lines and a legend", "Costs and revenue per month", "month", "amount (euros)", "costs", "revenue"),
    }[lang]
    months = [1, 2, 3, 4, 5, 6]
    costs = [500, 600, 700, 800, 900, 1000]
    revenue = [0, 225, 450, 675, 900, 1125]
    p = Plot(0.5, 6.5, 0, 1250, t[0], height=330, left=58, top=44, bottom=50)
    p.axes(xticks=months, yticks=(250, 500, 750, 1000), grid=True)
    p.path(list(zip(months, costs)), "red")
    p.path(list(zip(months, revenue)), "accent")
    p.text(3.5, 1250, t[1], "fg", dy=-18, size=16)
    p.text(3.5, 0, t[2], "mute", dy=42, size=13)
    p.text(0.5, 1250, t[3], "mute", anchor="start", dx=-50, dy=-6, size=13)
    p.segment(0.75, 1130, 1.15, 1130, "red", 2.5)
    p.text(1.25, 1130, t[4], "fg", anchor="start", dy=5, size=13)
    p.segment(0.75, 1010, 1.15, 1010, "accent", 2.5)
    p.text(1.25, 1010, t[5], "fg", anchor="start", dy=5, size=13)
    return p.svg()


def _angular_smooth(lang):
    t = {
        "nl": ("Dezelfde parabool met 5 punten is hoekig, met 201 punten vloeiend", "5 punten", "201 punten"),
        "en": ("The same parabola is angular with 5 points and smooth with 201 points", "5 points", "201 points"),
    }[lang]

    def f(x):
        return x ** 2 - 4 * x + 3

    p = Plot(-0.3, 4.3, -1.6, 3.6, t[0])
    p.axes(xticks=(0, 1, 2, 3, 4), yticks=(-1, 0, 1, 2, 3))
    p.curve(f, "blue", 0, 4, n=200)
    p.path([(x, f(x)) for x in range(5)], "yellow", 2)
    for x in range(5):
        p.point(x, f(x), "yellow", 4.5)
    p.text(0.5, 1.5, t[1], "yellow", anchor="start", dx=10, dy=-4, size=13)
    p.text(2.6, f(2.6), t[2], "blue", anchor="start", dx=10, dy=16, size=13)
    return p.svg()


def _histogram_classes(lang):
    t = {
        "nl": ("Zeven waarden in drie klassen: de staven zijn 2, 2 en 3 hoog", "punten op 30", "aantal"),
        "en": ("Seven values in three classes: the bars are 2, 2 and 3 high", "score out of 30", "count"),
    }[lang]
    scores = [3, 12, 14, 25, 27, 28, 8]
    p = Plot(-2, 32, 0, 3.6, t[0], bottom=58)
    for edge, height in ((0, 2), (10, 2), (20, 3)):
        p.column(edge + 0.25, edge + 9.75, height)
        p.text(edge + 5, height, str(height), "fg", dy=-8, mono=True)
    p.axes(yticks=(1, 2, 3))
    for edge in (0, 10, 20, 30):
        p.text(edge, 0, str(edge), "faint", dy=18, mono=True, size=13)
    for v in scores:
        p.point(v, 0, "yellow", 4.5)
        p.text(v, 0, str(v), "yellow", dy=36, mono=True, size=12)
    p.text(32, 0, t[1], "mute", anchor="end", dy=54, size=13)
    p.text(-2, 3.6, t[2], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


def _linspace(lang):
    t = {
        "nl": ("np.linspace(0, 2, 5): vijf punten, vier stappen van 0.5", "5 punten", "4 stappen van 0.5"),
        "en": ("np.linspace(0, 2, 5): five points, four steps of 0.5", "5 points", "4 steps of 0.5"),
    }[lang]
    p = Plot(-0.25, 2.25, -1, 1, t[0], height=150, left=18, top=10, bottom=10)
    p.segment(0, 0, 2, 0, "mute", 1.5)
    for i in range(5):
        x = i * 0.5
        p.point(x, 0, "blue", 6)
        p.text(x, 0, _num(x), "fg", dy=28, mono=True)
        if i < 4:
            p.segment(x + 0.04, 0.42, x + 0.46, 0.42, "yellow", 2)
            p.text(x + 0.25, 0.42, "0.5", "yellow", dy=-8, mono=True, size=13)
    p.text(0, -1, t[1], "blue", anchor="start", dy=-6, size=13)
    p.text(2, -1, t[2], "yellow", anchor="end", dy=-6, size=13)
    return p.svg()


# ---- goal 8: vergelijkingen oplossen -------------------------------------------


def _cubic(x):
    return x ** 3 - x - 1


def _zero_of_cubic(lang):
    t = {
        "nl": ("De grafiek van f snijdt de horizontale as tussen 1 en 2", "nulpunt", "f(x) = x³ - x - 1"),
        "en": ("The graph of f crosses the horizontal axis between 1 and 2", "zero", "f(x) = x³ - x - 1"),
    }[lang]
    p = Plot(0, 2, -2, 5, t[0])
    p.axes(xticks=(0, 0.5, 1, 1.5, 2), yticks=(-2, 0, 2, 4), grid=True)
    p.curve(_cubic)
    p.point(1.3247, 0, "accent", 6)
    p.text(1.3247, 0, t[1], "accent", anchor="start", dx=10, dy=18)
    p.text(0.1, 4.2, t[2], "blue", anchor="start", mono=True)
    return p.svg()


def _bisection_step(lang):
    t = {
        "nl": ("Een bisectiestap: het midden m van het interval van a tot b", "f(a) is negatief", "f(m) is positief", "f(b) is positief", "nieuw interval"),
        "en": ("A bisection step: the midpoint m of the interval from a to b", "f(a) is negative", "f(m) is positive", "f(b) is positive", "new interval"),
    }[lang]
    p = Plot(0.8, 2.2, -2.2, 6, t[0])
    p.axes()
    p.bar(1, 1.5, 0, thickness=12)
    p.curve(_cubic)
    for x, name, colour in ((1, "a", "fg"), (1.5, "m", "yellow"), (2, "b", "fg")):
        p.segment(x, 0, x, _cubic(x), colour, 1, dashed=True)
        p.point(x, _cubic(x), colour)
    p.text(1, 0, "a = 1", "fg", dy=-12, mono=True)
    p.text(1, _cubic(1), t[1], "mute", dy=22, size=13)
    p.text(1.5, 0, "m = 1.5", "yellow", dy=22, mono=True)
    p.text(1.5, _cubic(1.5), t[2], "mute", anchor="start", dx=12, dy=16, size=13)
    p.text(2, 0, "b = 2", "fg", dy=22, mono=True)
    p.text(2, _cubic(2), t[3], "mute", anchor="end", dx=-10, dy=-2, size=13)
    p.text(1.25, 0, t[4], "accent", dy=-14, size=13)
    return p.svg()


def _halving(lang):
    t = {
        "nl": ("Het interval wordt bij elke stap half zo breed", "start", "stap", "breedte"),
        "en": ("The interval becomes half as wide at every step", "start", "step", "width"),
    }[lang]
    p = Plot(0.8, 2.25, -0.5, 5.6, t[0], height=250, left=70, bottom=30)
    a, b = 1.0, 2.0
    for step in range(6):
        y = 5 - step
        p.bar(a, b, y, thickness=14, opacity=0.5)
        p.text(0.8, y, t[1] if step == 0 else f"{t[2]} {step}", "mute", anchor="end", dx=42, dy=5, size=13)
        p.text(2.25, y, f"{t[3]} {_num(b - a)}", "faint", anchor="end", dy=5, mono=True, size=12)
        m = (a + b) / 2
        if _cubic(a) * _cubic(m) < 0:
            b = m
        else:
            a = m
    p.segment(1.3247, -0.4, 1.3247, 5.5, "accent", 1.5, dashed=True)
    base = p.py(-0.5)
    p.parts.append(f'<line x1="{p.px(1)}" y1="{base}" x2="{p.px(2)}" y2="{base}" stroke="{COLOURS["mute"]}" stroke-width="1.5"/>')
    for x in (1, 1.25, 1.5, 1.75, 2):
        p.text(x, -0.5, _num(x), "faint", dy=18, mono=True, size=13)
    return p.svg()


def _newton_step(lang):
    t = {
        "nl": ("Een Newton-stap: de raaklijn in de schatting snijdt de as in de volgende schatting", "raaklijn", "schatting", "volgende schatting", "nulpunt"),
        "en": ("A Newton step: the tangent line at the estimate crosses the axis at the next estimate", "tangent line", "estimate", "next estimate", "zero"),
    }[lang]
    x0 = 2.0
    slope = 3 * x0 ** 2 - 1
    x1 = x0 - _cubic(x0) / slope
    p = Plot(0.9, 2.3, -2, 8.5, t[0])
    p.axes()
    p.curve(_cubic)
    p.segment(x1 - 0.12, -0.12 * slope, 2.25, _cubic(x0) + 0.25 * slope, "yellow", 2)
    p.segment(x0, 0, x0, _cubic(x0), "faint", 1, dashed=True)
    p.point(x0, _cubic(x0), "fg")
    p.point(x0, 0, "fg", 4)
    p.point(x1, 0, "yellow", 6)
    p.point(1.3247, 0, "accent", 5)
    p.text(x0, 0, f"{t[2]}: x = 2", "fg", dy=22, mono=True, size=13)
    p.text(x1, 0, f"{t[3]}: x = {round(x1, 3)}", "yellow", dx=-14, dy=-34, anchor="end", mono=True, size=13)
    p.text(1.3247, 0, t[4], "accent", dy=22, size=13)
    p.text(2.12, _cubic(x0) + 0.12 * slope, t[1], "yellow", anchor="end", dx=-12, dy=-2, size=13)
    return p.svg()


def _cooling(lang):
    t = {
        "nl": ("De temperatuur daalt en bereikt 40 graden na ongeveer 11,9 minuten", "tijd (minuten)", "temperatuur", "40 graden", "t = 11.89"),
        "en": ("The temperature falls and reaches 40 degrees after about 11.9 minutes", "time (minutes)", "temperature", "40 degrees", "t = 11.89"),
    }[lang]

    def temp(x):
        return 20 + 70 * 0.9 ** x

    p = Plot(0, 30, 0, 100, t[0], bottom=50)
    p.axes(xticks=(0, 5, 10, 15, 20, 25, 30), yticks=(20, 40, 60, 80), grid=True)
    p.curve(temp)
    p.segment(0, 40, 30, 40, "yellow", 1.5, dashed=True)
    p.segment(11.89, 0, 11.89, 40, "accent", 1.5, dashed=True)
    p.point(11.89, 40, "accent", 6)
    p.text(29.5, 40, t[3], "yellow", anchor="end", dy=-8, size=13)
    p.text(11.89, 40, t[4], "accent", anchor="start", dx=10, dy=-10, mono=True, size=13)
    p.text(2.5, 88, t[2], "blue", anchor="start", size=13)
    p.text(15, 0, t[1], "mute", dy=44, size=13)
    return p.svg()


# ---- goal 9: de wereld in tijdstappen ---------------------------------------------


def _fixed_percentage(lang):
    t = {
        "nl": ("Een vast bedrag per jaar geeft een rechte, een percentage een kromme die versnelt", "100 euro per jaar", "10 procent per jaar", "jaar", "saldo (euro)"),
        "en": ("A fixed amount per year gives a straight line, a percentage a curve that speeds up", "100 euros per year", "10 percent per year", "year", "balance (euros)"),
    }[lang]
    fixed, percent = [1000.0], [1000.0]
    for _ in range(30):
        fixed.append(fixed[-1] + 100)
        percent.append(percent[-1] * 1.10)
    p = Plot(0, 30, 0, 18000, t[0], left=62, bottom=50)
    p.axes(xticks=(0, 5, 10, 15, 20, 25, 30), yticks=(5000, 10000, 15000), grid=True)
    p.path(list(enumerate(fixed)), "blue")
    p.path(list(enumerate(percent)), "yellow")
    p.text(30, fixed[-1], t[1], "blue", anchor="end", dx=-6, dy=22, size=13)
    p.text(24, percent[24], t[2], "yellow", anchor="end", dx=-10, dy=-4, size=13)
    p.text(15, 0, t[3], "mute", dy=42, size=13)
    p.text(0, 18000, t[4], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


def _cooling_true(x):
    return 20 + 70 * 2.718281828459045 ** (-0.1 * x)


def _euler_step(lang):
    t = {
        "nl": ("Een stap volgt de raaklijn en komt onder de werkelijke kromme uit", "werkelijk verloop", "één stap langs de raaklijn", "werkelijk: 62.5", "model: 55", "dt = 5", "tijd (minuten)"),
        "en": ("A step follows the tangent line and ends up below the real curve", "real course", "one step along the tangent line", "real: 62.5", "model: 55", "dt = 5", "time (minutes)"),
    }[lang]
    p = Plot(-0.5, 10.5, 30, 96, t[0], bottom=50)
    p.axes(xticks=(0, 5, 10), yticks=(40, 60, 80))
    p.curve(_cooling_true, "blue", 0, 10.5)
    p.segment(0, 90, 5, 55, "yellow", 2.5)
    p.segment(5, 30, 5, _cooling_true(5), "faint", 1, dashed=True)
    p.point(0, 90, "fg")
    p.point(5, 55, "yellow", 5.5)
    p.point(5, _cooling_true(5), "blue", 5.5)
    p.text(7.4, _cooling_true(7.4), t[1], "blue", anchor="start", dx=8, dy=-10, size=13)
    p.text(0.3, 52, t[2], "yellow", anchor="start", size=13)
    p.text(5, _cooling_true(5), t[3], "blue", anchor="start", dx=10, dy=-6, mono=True, size=13)
    p.text(5, 55, t[4], "yellow", anchor="start", dx=10, dy=12, mono=True, size=13)
    p.text(2.5, 30, t[5], "mute", dy=-8, mono=True, size=13)
    p.text(5, 30, t[6], "mute", dy=42, size=13)
    return p.svg()


def _euler_course(dt, duration=30):
    temp, time, points = 90.0, 0.0, [(0.0, 90.0)]
    for _ in range(round(duration / dt)):
        temp = temp - 0.1 * (temp - 20) * dt
        time = time + dt
        points.append((time, temp))
    return points


def _time_step_comparison(lang):
    t = {
        "nl": ("Met een grote tijdstap ligt het verloop onder dat met een kleine tijdstap", "dt = 5", "dt = 0.1", "kamertemperatuur", "tijd (minuten)", "temperatuur (graden)"),
        "en": ("With a big time step the course lies below the one with a small time step", "dt = 5", "dt = 0.1", "room temperature", "time (minutes)", "temperature (degrees)"),
    }[lang]
    coarse, fine = _euler_course(5), _euler_course(0.1)
    p = Plot(0, 30, 10, 95, t[0], bottom=50)
    p.axes(xticks=(0, 5, 10, 15, 20, 25, 30), yticks=(20, 40, 60, 80), grid=True)
    p.segment(0, 20, 30, 20, "faint", 1.5, dashed=True)
    p.path(fine, "blue")
    p.path(coarse, "yellow", 2)
    for x, y in coarse:
        p.point(x, y, "yellow", 4)
    p.text(8, fine[80][1], t[2], "blue", anchor="start", dx=12, dy=-8, mono=True, size=13)
    p.text(5, coarse[1][1], t[1], "yellow", anchor="end", dx=-10, dy=14, mono=True, size=13)
    p.text(0, 20, t[3], "faint", anchor="start", dx=10, dy=17, size=13)
    p.text(15, 10, t[4], "mute", dy=42, size=13)
    p.text(0, 95, t[5], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


def _epidemic(lang):
    t = {
        "nl": ("Het aantal zieken stijgt, bereikt een piek en zakt weer", "gezond", "ziek", "hersteld", "tijd (dagen)", "aantal mensen"),
        "en": ("The number of sick people rises, reaches a peak and drops again", "healthy", "sick", "recovered", "time (days)", "number of people"),
    }[lang]
    healthy, sick, recovered, dt = 990.0, 10.0, 0.0, 0.1
    h, s, r = [(0.0, healthy)], [(0.0, sick)], [(0.0, recovered)]
    for i in range(600):
        new, rec = 0.0005 * healthy * sick * dt, 0.1 * sick * dt
        healthy, sick, recovered = healthy - new, sick + new - rec, recovered + rec
        time = (i + 1) * dt
        h.append((time, healthy))
        s.append((time, sick))
        r.append((time, recovered))
    p = Plot(0, 60, 0, 1040, t[0], left=58, bottom=50)
    p.axes(xticks=(0, 10, 20, 30, 40, 50, 60), yticks=(250, 500, 750, 1000), grid=True)
    p.path(h[::5], "blue")
    p.path(s[::5], "red")
    p.path(r[::5], "accent")
    p.text(1.5, 820, t[1], "blue", anchor="start", size=13)
    peak = max(s, key=lambda q: q[1])
    p.text(peak[0], peak[1], t[2], "red", dy=-10, size=13)
    p.text(56, r[560][1], t[3], "accent", anchor="end", dy=-10, size=13)
    p.text(30, 0, t[4], "mute", dy=42, size=13)
    p.text(0, 1040, t[5], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


def _rectangles(lang):
    t = {
        "nl": ("Zes rechthoeken onder de kromme: wat ertussen ligt, mist de som", "f(x) = x²", "6 rechthoeken, hoogte aan de linkerkant"),
        "en": ("Six rectangles under the curve: what lies in between, the sum misses", "f(x) = x²", "6 rectangles, height at the left edge"),
    }[lang]
    p = Plot(-0.15, 3.15, 0, 9.6, t[0])
    for i in range(6):
        left = i * 0.5
        if left > 0:
            p.column(left + 0.012, left + 0.488, left ** 2, "blue", 0.55)
    p.axes(xticks=(0, 0.5, 1, 1.5, 2, 2.5, 3), yticks=(2, 4, 6, 8))
    p.curve(lambda x: x * x, "red", 0, 3)
    p.text(2.72, 2.72 ** 2, t[1], "red", anchor="end", dx=-12, dy=-2, mono=True, size=13)
    p.text(0, 9.6, t[2], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


# ---- goal 10: dictionaries ----------------------------------------------------------


def _cell(p, x, y, w, text, colour="fg", mono=True, fill=None):
    """A box of width w centred on (x, y) with a text in it."""
    if fill:
        p.bar(x - w / 2, x + w / 2, y, fill, thickness=30, opacity=0.28)
    p.text(x, y, text, colour, dy=5, mono=mono, size=14)


def _list_or_dictionary(lang):
    t = {
        "nl": ("Een lijst vindt een waarde via een positie, een dictionary via een sleutel", "lijst", "dictionary", "positie", "sleutel", "waarde"),
        "en": ("A list finds a value by a position, a dictionary by a key", "list", "dictionary", "position", "key", "value"),
    }[lang]
    p = Plot(0, 10, 0, 5, t[0], height=250, left=10, right=10, top=10, bottom=10)
    p.text(2.3, 4.5, t[1], "mute", size=14)
    p.text(7.5, 4.5, t[2], "mute", size=14)
    p.text(1.2, 3.7, t[3], "faint", size=12)
    p.text(3.4, 3.7, t[5], "faint", size=12)
    p.text(6.2, 3.7, t[4], "faint", size=12)
    p.text(8.8, 3.7, t[5], "faint", size=12)
    rows = (("H", "1.008"), ("C", "12.011"), ("O", "15.999"))
    for i, (key, value) in enumerate(rows):
        y = 2.9 - i * 1.0
        _cell(p, 1.2, y, 1.0, str(i), "yellow", fill="yellow")
        p.segment(1.85, y, 2.55, y, "faint", 1.5)
        _cell(p, 3.4, y, 1.5, value, "fg", fill="blue")
        _cell(p, 6.2, y, 1.2, f'"{key}"', "accent", fill="accent")
        p.segment(6.95, y, 7.85, y, "faint", 1.5)
        _cell(p, 8.8, y, 1.5, value, "fg", fill="blue")
    p.segment(5, 0.4, 5, 4.7, "line", 1)
    return p.svg()


def _blood_group_count(lang):
    t = {
        "nl": ("De telling als staafdiagram: de sleutels zijn de staven, de waarden de hoogtes", "bloedgroep", "aantal"),
        "en": ("The count as a bar chart: the keys are the bars, the values the heights", "blood group", "count"),
    }[lang]
    counts = (("A", 3), ("O", 4), ("B", 1), ("AB", 1))
    p = Plot(0, 4, 0, 4.6, t[0], bottom=50)
    for i, (name, n) in enumerate(counts):
        p.column(i + 0.15, i + 0.85, n)
        p.text(i + 0.5, n, str(n), "fg", dy=-8, mono=True)
        p.text(i + 0.5, 0, name, "accent", dy=20, mono=True)
    p.axes(yticks=(1, 2, 3, 4))
    p.text(2, 0, t[1], "mute", dy=42, size=13)
    p.text(0, 4.6, t[2], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


def _nested_path(lang):
    t = {
        "nl": ("Een pad lees je stap voor stap: elke stap geeft een dictionary, een lijst of een waarde", "dictionary", "dictionary", "lijst", "waarde"),
        "en": ("You read a path step by step: every step gives a dictionary, a list or a value", "dictionary", "dictionary", "list", "value"),
    }[lang]
    p = Plot(0, 10, 0, 4, t[0], height=210, left=10, right=10, top=10, bottom=10)
    steps = (("weer", t[1], "fg"), ('["hourly"]', t[2], "accent"), ('["temperature_2m"]', t[3], "accent"), ("[2]", t[4], "yellow"))
    xs = (0.9, 3.0, 6.0, 9.0)
    widths = (1.2, 2.0, 3.2, 1.0)
    for (code, kind, colour), x, w in zip(steps, xs, widths):
        _cell(p, x, 2.9, w, code, colour, fill="blue" if colour == "fg" else colour)
        p.text(x, 1.9, kind, "mute", size=13)
    for a, b in ((1.6, 1.9), (4.1, 4.3), (7.7, 8.4)):
        p.segment(a, 2.9, b, 2.9, "faint", 1.5)
    p.text(0.9, 1.1, "{...}", "faint", mono=True, size=13)
    p.text(3.0, 1.1, '{"time": [...], ...}', "faint", mono=True, size=13)
    p.text(6.0, 1.1, "[4.1, 3.2, 7.5, 5.9]", "faint", mono=True, size=13)
    p.text(9.0, 1.1, "7.5", "yellow", mono=True, size=14)
    return p.svg()


def _earthquake_map(lang):
    t = {
        "nl": ("De zes aardbevingen als punten: lengtegraad horizontaal, breedtegraad verticaal", "lengtegraad", "breedtegraad", "evenaar"),
        "en": ("The six earthquakes as points: longitude horizontal, latitude vertical", "longitude", "latitude", "equator"),
    }[lang]
    import json as _json

    data = _json.loads((ROOT / "Goal Generator Cowork Project" / "AI Tutor for Python Goals Generator" / "goals" / "data" / "10-dictionaries" / "bevingen.json").read_text(encoding="utf-8"))
    p = Plot(-180, 180, -90, 90, t[0], bottom=50)
    p.axes(xticks=(-180, -90, 0, 90, 180), yticks=(-90, -45, 45, 90), grid=True)
    p.segment(-180, 0, 180, 0, "faint", 1.5, dashed=True)
    for f in data["features"]:
        lon, lat = f["geometry"]["coordinates"][:2]
        p.point(lon, lat, "red", 6)
    first = data["features"][0]
    lon, lat = first["geometry"]["coordinates"][:2]
    p.text(lon, lat, f"{first['properties']['mag']}", "red", anchor="start", dx=10, dy=4, mono=True, size=13)
    p.text(178, 0, t[3], "faint", anchor="end", dy=-6, size=12)
    p.text(0, -90, t[1], "mute", dy=42, size=13)
    p.text(-180, 90, t[2], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


# ---- goal 11: echte data -------------------------------------------------------------


def _data11(name, *columns):
    """The columns of a data file of goal 11 as lists of numbers; a row with
    an empty cell in one of them is left out."""
    import csv as _csv

    path = ROOT / "Goal Generator Cowork Project" / "AI Tutor for Python Goals Generator" / "goals" / "data" / "11-echte-data" / name
    with open(path, encoding="ascii", newline="") as f:
        rows = [r for r in _csv.DictReader(f) if all(r[c] != "" for c in columns)]
    return [[float(r[c]) for r in rows] for c in columns]


def _moving_average(values, window):
    return [sum(values[i:i + window]) / window for i in range(len(values) - window + 1)]


def _trend_line(xs, ys):
    mx, my = sum(xs) / len(xs), sum(ys) / len(ys)
    a = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sum((x - mx) ** 2 for x in xs)
    return a, my - a * mx


def _csv_rows(lang):
    t = {
        "nl": ("Elke regel van het CSV-bestand wordt een dictionary; de kopregel levert de sleutels", "het bestand co2.csv", "de lijst rijen", "kopregel", "de sleutels"),
        "en": ("Every line of the CSV file becomes a dictionary; the header line gives the keys", "the file co2.csv", "the list rows", "header line", "the keys"),
    }[lang]
    p = Plot(0, 10, 0, 5, t[0], height=240, left=10, right=10, top=10, bottom=10)
    p.text(1.6, 4.5, t[1], "mute", size=14)
    p.text(6.9, 4.5, t[2], "mute", size=14)
    _cell(p, 1.6, 3.5, 2.4, "jaar,ppm", "accent", fill="accent")
    p.segment(2.95, 3.5, 4.15, 3.5, "faint", 1.5)
    p.text(6.9, 3.5, t[4], "faint", dy=5, size=13)
    p.text(1.6, 2.85, t[3], "faint", size=12)
    for i, (year, ppm) in enumerate((("1959", "315.98"), ("1960", "316.91"))):
        y = 1.9 - i * 1.0
        _cell(p, 1.6, y, 2.4, f"{year},{ppm}", "fg", fill="blue")
        p.segment(2.95, y, 4.15, y, "faint", 1.5)
        _cell(p, 6.9, y, 5.3, f'{{"jaar": "{year}", "ppm": "{ppm}"}}', "fg", fill="blue")
    return p.svg()


def _sea_level(lang):
    t = {
        "nl": ("Het zeeniveau sinds 1880: de peilmeters tot 2013, de satellieten vanaf 1993", "peilmeters", "satelliet", "jaar", "mm boven 1880"),
        "en": ("The sea level since 1880: the tide gauges up to 2013, the satellites from 1993", "tide gauges", "satellite", "year", "mm above 1880"),
    }[lang]
    years_g, gauges = _data11("zeespiegel.csv", "jaar", "peilmeters")
    years_s, sat = _data11("zeespiegel.csv", "jaar", "satelliet")
    p = Plot(1875, 2030, 0, 280, t[0], bottom=50)
    p.axes(xticks=(1880, 1910, 1940, 1970, 2000), yticks=(50, 100, 150, 200, 250), grid=True)
    p.path(list(zip(years_g, gauges)), "blue")
    p.path(list(zip(years_s, sat)), "yellow")
    p.text(1950, 105, t[1], "blue", anchor="end", dx=-12, dy=-14, size=13)
    p.text(2023, 259, t[2], "yellow", anchor="end", dx=-14, dy=2, size=13)
    p.text(1952, 0, t[3], "mute", dy=42, size=13)
    p.text(1875, 280, t[4], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


def _window(lang):
    t = {
        "nl": ("Een venster van drie waarden schuift over de lijst; elk venster geeft één gemiddelde", "venster = 3", "5 waarden geven 3 gemiddelden"),
        "en": ("A window of three values slides over the list; every window gives one average", "window = 3", "5 values give 3 averages"),
    }[lang]
    values = (4, 8, 6, 10, 2)
    p = Plot(0, 10, 0, 5, t[0], height=250, left=10, right=10, top=10, bottom=10)
    xs = [1.2 + i * 1.15 for i in range(5)]
    for x, v in zip(xs, values):
        _cell(p, x, 4.2, 0.9, str(v), "fg", fill="blue")
    for i in range(3):
        y = 3.1 - i * 0.9
        p.bar(xs[i] - 0.5, xs[i + 2] + 0.5, y, "accent", thickness=26, opacity=0.3)
        for x, v in zip(xs[i:i + 3], values[i:i + 3]):
            p.text(x, y, str(v), "mute", dy=5, mono=True, size=13)
        p.segment(xs[4] + 0.75, y, 7.45, y, "faint", 1.5)
        p.text(8.1, y, f"{sum(values[i:i + 3]) / 3:.1f}", "yellow", dy=5, mono=True, size=15)
    p.text(8.1, 4.2, t[1], "mute", dy=5, mono=True, size=13)
    p.text(5, 0.45, t[2], "faint", size=13)
    return p.svg()


def _temperature_axes(label, t):
    p = Plot(1875, 2030, -0.6, 1.5, label, height=320, bottom=30)
    p.axes(xticks=(1880, 1910, 1940, 1970, 2000), yticks=(-0.5, 0.5, 1), grid=True)
    return p


def _temperature_smooth(lang):
    t = {
        "nl": ("De temperatuur per jaar springt op en neer; het gemiddelde van tien jaar toont de trend", "per jaar", "gemiddelde van 10 jaar", "verschil in °C"),
        "en": ("The temperature per year jumps up and down; the ten-year average shows the trend", "per year", "10-year average", "difference in °C"),
    }[lang]
    years, diff = _data11("temperatuur.csv", "jaar", "afwijking")
    p = _temperature_axes(t[0], t)
    p.path(list(zip(years, diff)), "mute", 1.2)
    p.path(list(zip(years[9:], _moving_average(diff, 10))), "red", 3)
    p.segment(1885, 1.3, 1897, 1.3, "mute", 1.2)
    p.text(1900, 1.3, t[1], "fg", anchor="start", dy=5, size=13)
    p.segment(1885, 1.1, 1897, 1.1, "red", 3)
    p.text(1900, 1.1, t[2], "fg", anchor="start", dy=5, size=13)
    p.text(1875, 1.5, t[3], "mute", anchor="start", dx=10, dy=4, size=13)
    return p.svg()


def _temperature_trend(lang):
    t = {
        "nl": ("De temperatuur per jaar, het gemiddelde van tien jaar en de trendlijn sinds 1975", "per jaar", "gemiddelde van 10 jaar", "trend sinds 1975", "verschil in °C"),
        "en": ("The temperature per year, the ten-year average and the trend line since 1975", "per year", "10-year average", "trend since 1975", "difference in °C"),
    }[lang]
    years, diff = _data11("temperatuur.csv", "jaar", "afwijking")
    p = _temperature_axes(t[0], t)
    p.path(list(zip(years, diff)), "mute", 1.2)
    p.path(list(zip(years[9:], _moving_average(diff, 10))), "red", 2.5)
    start = years.index(1975)
    a, b = _trend_line(years[start:], diff[start:])
    p.segment(1975, a * 1975 + b, 2025, a * 2025 + b, "accent", 3)
    for i, colour, width in ((0, "mute", 1.2), (1, "red", 2.5), (2, "accent", 3)):
        y = 1.3 - i * 0.2
        p.segment(1885, y, 1897, y, colour, width)
        p.text(1900, y, t[1 + i], "fg", anchor="start", dy=5, size=13)
    p.text(1875, 1.5, t[4], "mute", anchor="start", dx=10, dy=4, size=13)
    return p.svg()


def _spring_trend(lang):
    t = {
        "nl": ("De twaalf metingen op de veer met de trendlijn erdoor", "massa (g)", "uitrekking (cm)", "trendlijn", "meting"),
        "en": ("The twelve measurements on the spring with the trend line through them", "mass (g)", "extension (cm)", "trend line", "measurement"),
    }[lang]
    mass, ext = _data11("veer.csv", "massa", "uitrekking")
    a, b = _trend_line(mass, ext)
    p = Plot(0, 260, 0, 11, t[0], bottom=50)
    p.axes(xticks=(0, 40, 80, 120, 160, 200, 240), yticks=(2, 4, 6, 8, 10), grid=True)
    p.segment(0, b, 250, a * 250 + b, "accent", 2.5)
    for x, y in zip(mass, ext):
        p.point(x, y, "blue", 5)
    p.text(100, 4.3, "(100, 4.3)", "yellow", anchor="end", dx=-10, dy=-8, mono=True, size=13)
    p.text(200, a * 200 + b, t[3], "accent", anchor="start", dx=6, dy=22, size=13)
    p.text(130, 0, t[1], "mute", dy=42, size=13)
    p.text(0, 11, t[2], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


def _co2_trend(lang):
    t = {
        "nl": ("De CO2-metingen buigen omhoog; de trendlijn, doorgetrokken tot 2050, blijft eronder", "metingen", "trendlijn", "doorgetrokken", "ppm", "jaar"),
        "en": ("The CO2 measurements bend upwards; the trend line, extended to 2050, stays below them", "measurements", "trend line", "extended", "ppm", "year"),
    }[lang]
    years, ppm = _data11("co2.csv", "jaar", "ppm")
    a, b = _trend_line(years, ppm)
    p = Plot(1955, 2056, 300, 470, t[0], bottom=50)
    p.axes(xticks=(1960, 1980, 2000, 2020, 2040), yticks=(350, 400, 450), grid=True)
    p.segment(1959, a * 1959 + b, 2025, a * 2025 + b, "accent", 2.5)
    p.segment(2025, a * 2025 + b, 2050, a * 2050 + b, "accent", 2.5, dashed=True)
    for x, y in zip(years, ppm):
        p.point(x, y, "blue", 2.6)
    p.point(2050, a * 2050 + b, "red", 5.5)
    p.text(2050, a * 2050 + b, f"{a * 2050 + b:.0f}?", "red", dy=-12, mono=True, size=13)
    p.text(1990, 354, t[1], "blue", anchor="end", dx=-10, dy=-22, size=13)
    p.text(1975, a * 1975 + b, t[2], "accent", anchor="start", dx=8, dy=24, size=13)
    p.text(2038, a * 2038 + b, t[3], "accent", anchor="start", dx=-4, dy=26, size=13)
    p.text(1955, 470, t[4], "mute", anchor="start", dx=10, dy=12, size=13)
    p.text(2005, 300, t[5], "mute", dy=42, size=13)
    return p.svg()


# ---- goal 12: recursie, verdeel en heers, dynamisch programmeren ------------------------


def _call_chain(lang):
    t = {
        "nl": ("De aanroepen van faculteit(3) gaan naar beneden tot het basisgeval; de resultaten komen in omgekeerde volgorde terug", "faculteit", "basisgeval", "aanroepen", "resultaten"),
        "en": ("The calls of factorial(3) go down to the base case; the results come back in the opposite order", "factorial", "base case", "calls", "results"),
    }[lang]
    p = Plot(0, 10, 0, 5, t[0], height=260, left=10, right=10, top=10, bottom=10)
    results = ("3 · 2 = 6", "2 · 1 = 2", "1 · 1 = 1", "1")
    for i in range(4):
        x, y = 1.6 + i * 2.2, 4.2 - i * 1.05
        _cell(p, x, y, 2.3, f"{t[1]}({3 - i})", "fg", fill="blue" if i < 3 else "accent")
        p.text(x, y, results[i], "yellow", dy=30, mono=True, size=13)
        if i < 3:
            p.segment(x + 1.0, y - 0.3, x + 1.5, y - 0.75, "faint", 1.5)
    p.text(8.2, 1.05, t[2], "accent", dy=-24, size=12)
    p.text(8.4, 4.2, t[3] + "  ↘", "mute", dy=5, size=13)
    p.text(1.6, 1.0, "↖  " + t[4], "yellow", dy=5, size=13)
    return p.svg()


def _tree(p, nodes, edges, name, marked=(), mark_colour="yellow"):
    for a, b in edges:
        (xa, ya), (xb, yb) = nodes[a][1:], nodes[b][1:]
        p.segment(xa, ya - 0.22, xb, yb + 0.22, "faint", 1.5)
    for i, (n, x, y) in enumerate(nodes):
        hit = i in marked
        _cell(p, x, y, 1.25, f"{name}({n})", mark_colour if hit else "fg", fill=mark_colour if hit else "blue")


def _fib_tree(lang):
    t = {
        "nl": ("De boom van aanroepen van fib(4): negen aanroepen, en fib(2) wordt twee keer berekend", "fib(2) wordt twee keer berekend"),
        "en": ("The tree of calls of fib(4): nine calls, and fib(2) is calculated twice", "fib(2) is calculated twice"),
    }[lang]
    p = Plot(0, 10, 0, 5, t[0], height=270, left=10, right=10, top=10, bottom=10)
    nodes = [(4, 5.2, 4.5), (3, 3.0, 3.4), (2, 7.6, 3.4), (2, 1.8, 2.3), (1, 4.2, 2.3), (1, 6.8, 2.3), (0, 8.6, 2.3), (1, 1.0, 1.2), (0, 2.6, 1.2)]
    edges = [(0, 1), (0, 2), (1, 3), (1, 4), (2, 5), (2, 6), (3, 7), (3, 8)]
    _tree(p, nodes, edges, "fib", marked=(2, 3))
    p.text(6.6, 0.9, t[1], "yellow", size=13)
    return p.svg()


def _fib_memo_tree(lang):
    t = {
        "nl": ("fib(5) met geheugen: zes berekeningen, en drie aanroepen krijgen hun antwoord uit de dictionary", "uit het geheugen", "één keer berekend"),
        "en": ("fib(5) with a memory: six calculations, and three calls get their answer from the dictionary", "from the memory", "calculated once"),
    }[lang]
    p = Plot(0, 10, 0, 5.4, t[0], height=290, left=10, right=10, top=10, bottom=10)
    nodes = [(5, 5.6, 4.9), (4, 4.2, 3.9), (3, 7.4, 3.9), (3, 3.0, 2.9), (2, 5.6, 2.9), (2, 1.9, 1.9), (1, 4.3, 1.9), (1, 1.0, 0.9), (0, 2.8, 0.9)]
    edges = [(0, 1), (0, 2), (1, 3), (1, 4), (3, 5), (3, 6), (5, 7), (5, 8)]
    _tree(p, nodes, edges, "fib", marked=(2, 4, 6))
    p.text(8.2, 2.9, t[1], "yellow", size=13)
    p.text(8.2, 2.9, t[2], "blue", dy=22, size=13)
    return p.svg()


def _fractal_tree(lang):
    t = {
        "nl": ("De fractaalboom van diepte 4: elke tak eindigt in twee kleinere bomen", "diepte 4: 15 takken"),
        "en": ("The fractal tree of depth 4: every branch ends in two smaller trees", "depth 4: 15 branches"),
    }[lang]
    import math as _math

    p = Plot(-130, 130, -5, 215, t[0], height=300, left=10, right=10, top=10, bottom=10)

    def tree(x, y, heading, length, depth):
        if depth > 0:
            nx = x + length * _math.cos(_math.radians(heading))
            ny = y + length * _math.sin(_math.radians(heading))
            p.segment(x, y, nx, ny, "accent" if depth < 3 else "fg", 1 + depth * 0.9)
            tree(nx, ny, heading + 30, length * 0.7, depth - 1)
            tree(nx, ny, heading - 30, length * 0.7, depth - 1)

    tree(0, 0, 90, 80, 4)
    p.text(-125, 200, t[1], "mute", anchor="start", size=13)
    return p.svg()


def _binary_search(lang):
    t = {
        "nl": ("Binair zoeken naar 34: elke stap bekijkt het midden en gooit de helft weg", "17 is te klein", "30 is te klein", "gevonden", "index"),
        "en": ("Binary search for 34: every step looks at the middle and throws half away", "17 is too small", "30 is too small", "found", "index"),
    }[lang]
    values = (3, 8, 12, 17, 21, 30, 34, 41)
    p = Plot(0, 10, 0, 5, t[0], height=250, left=10, right=10, top=10, bottom=10)
    xs = [0.9 + i * 0.85 for i in range(8)]
    for i, x in enumerate(xs):
        p.text(x, 4.5, str(i), "faint", dy=5, mono=True, size=12)
    p.text(8.6, 4.5, t[4], "faint", dy=5, size=12)
    for row, (lo, hi, mid) in enumerate(((0, 7, 3), (4, 7, 5), (6, 7, 6))):
        y = 3.6 - row * 1.15
        for i, x in enumerate(xs):
            if i == mid:
                _cell(p, x, y, 0.7, str(values[i]), "accent" if row == 2 else "yellow", fill="accent" if row == 2 else "yellow")
            elif lo <= i <= hi:
                _cell(p, x, y, 0.7, str(values[i]), "fg", fill="blue")
            else:
                p.text(x, y, str(values[i]), "faint", dy=5, mono=True, size=14)
        p.text(8.6, y, t[1 + row], "accent" if row == 2 else "yellow", dy=5, size=13)
    return p.svg()


def _step_counts(lang):
    t = {
        "nl": ("Het aantal stappen tegenover de lengte van de lijst: element per element groeit mee, binair zoeken nauwelijks", "element per element", "binair zoeken", "lengte van de lijst", "stappen"),
        "en": ("The number of steps against the length of the list: element by element grows along, binary search hardly", "element by element", "binary search", "length of the list", "steps"),
    }[lang]
    lengths = (1, 2, 4, 8, 16, 32, 64)
    p = Plot(0, 68, 0, 68, t[0], bottom=50)
    p.axes(xticks=(8, 16, 32, 64), yticks=(8, 16, 32, 48, 64), grid=True)
    p.path([(n, n) for n in lengths], "red")
    p.path([(n, len(bin(n)) - 2) for n in lengths], "accent")
    for n in lengths:
        p.point(n, n, "red", 3.5)
        p.point(n, len(bin(n)) - 2, "accent", 3.5)
    p.text(40, 40, t[1], "red", anchor="end", dx=-10, dy=-6, size=13)
    p.text(48, 7, t[2], "accent", dy=-10, size=13)
    p.text(34, 0, t[3], "mute", dy=42, size=13)
    p.text(0, 68, t[4], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


def _coin_table(lang):
    t = {
        "nl": ("De tabel met het kleinste aantal munten van 1, 3 en 4 voor elk bedrag; de cel van 6 kijkt naar de cellen van 5, 3 en 2", "bedrag", "munten", "tabel[6] = 1 + de kleinste van tabel[5], tabel[3] en tabel[2]", "6 - 1, 6 - 3 en 6 - 4"),
        "en": ("The table with the fewest coins of 1, 3 and 4 for every amount; the cell of 6 looks at the cells of 5, 3 and 2", "amount", "coins", "table[6] = 1 + the smallest of table[5], table[3] and table[2]", "6 - 1, 6 - 3 and 6 - 4"),
    }[lang]
    table = (0, 1, 2, 1, 1, 2, 2)
    p = Plot(0, 10, 0, 5, t[0], height=230, left=10, right=10, top=10, bottom=10)
    xs = [2.6 + i * 1.0 for i in range(7)]
    p.text(1.2, 4.2, t[1], "faint", dy=5, size=13)
    p.text(1.2, 3.2, t[2], "mute", dy=5, size=13)
    for i, x in enumerate(xs):
        p.text(x, 4.2, str(i), "faint", dy=5, mono=True, size=13)
        colour = "accent" if i == 6 else ("yellow" if i in (2, 3, 5) else "fg")
        _cell(p, x, 3.2, 0.8, str(table[i]), colour, fill=colour if colour != "fg" else "blue")
    for i in (2, 3, 5):
        p.segment(xs[i], 2.85, xs[i], 2.3, "yellow", 1.5)
    p.segment(xs[2], 2.3, xs[5], 2.3, "yellow", 1.5)
    p.text(xs[3] + 0.5, 1.8, t[4], "yellow", dy=5, mono=True, size=12)
    p.text(5, 0.8, t[3], "fg", dy=5, size=13)
    return p.svg()


def _grid_table(lang):
    t = {
        "nl": ("De tabel met het aantal routes naar elke cel: elke cel is de cel erboven plus de cel links ervan", "van boven: 3", "van links: 3", "3 + 3 = 6", "de eerste rij en kolom zijn 1"),
        "en": ("The table with the number of routes to every cell: every cell is the cell above it plus the cell to its left", "from above: 3", "from the left: 3", "3 + 3 = 6", "the first row and column are 1"),
    }[lang]
    table = ((1, 1, 1, 1), (1, 2, 3, 4), (1, 3, 6, 10), (1, 4, 10, 20))
    p = Plot(0, 10, 0, 5, t[0], height=250, left=10, right=10, top=10, bottom=10)
    for r, row in enumerate(table):
        for k, v in enumerate(row):
            x, y = 1.2 + k * 1.1, 4.3 - r * 1.05
            colour = "accent" if (r, k) == (2, 2) else ("yellow" if (r, k) in ((1, 2), (2, 1)) else ("mute" if r == 0 or k == 0 else "fg"))
            _cell(p, x, y, 0.9, str(v), colour, fill=colour if colour in ("accent", "yellow") else "blue")
    p.text(6.2, 3.6, t[1], "yellow", anchor="start", size=13)
    p.text(6.2, 3.0, t[2], "yellow", anchor="start", size=13)
    p.text(6.2, 2.3, t[3], "accent", anchor="start", mono=True, size=14)
    p.text(6.2, 1.2, t[4], "mute", anchor="start", size=13)
    return p.svg()


# ---- goal 13: tekst, sets en bestanden ----------------------------------------------------


def _arrow_down(p, x, ya, yb, colour="faint"):
    p.segment(x, ya, x, yb, colour, 1.5)
    p.segment(x - 0.08, yb + 0.14, x, yb, colour, 1.5)
    p.segment(x + 0.08, yb + 0.14, x, yb, colour, 1.5)


def _arrow_right(p, xa, xb, y, colour="faint"):
    p.segment(xa, y, xb, y, colour, 1.5)
    p.segment(xb - 0.12, y + 0.1, xb, y, colour, 1.5)
    p.segment(xb - 0.12, y - 0.1, xb, y, colour, 1.5)


def _split_join(lang):
    t = {
        "nl": ("split knipt een string in een lijst van stukken op het scheidingsteken; join plakt een lijst van strings weer aan elkaar", "een string", "een lijst van drie strings", "weer een string"),
        "en": ("split cuts a string into a list of pieces at the separator; join glues a list of strings together again", "one string", "a list of three strings", "one string again"),
    }[lang]
    p = Plot(0, 10, 0, 5, t[0], height=260, left=10, right=10, top=10, bottom=10)
    _cell(p, 4, 4.4, 3.4, '"Fe;ijzer;55.845"', "fg", fill="blue")
    p.text(8.2, 4.4, t[1], "mute", dy=5, size=13)
    _arrow_down(p, 4, 4.0, 3.2)
    p.text(4.25, 3.6, '.split(";")', "yellow", anchor="start", dy=5, mono=True, size=13)
    for x, s in ((2.2, '"Fe"'), (4, '"ijzer"'), (5.9, '"55.845"')):
        _cell(p, x, 2.7, 1.6, s, "fg", fill="accent")
    p.text(8.2, 2.7, t[2], "mute", dy=5, size=13)
    _arrow_down(p, 4, 2.3, 1.5)
    p.text(4.25, 1.9, '" - ".join(...)', "yellow", anchor="start", dy=5, mono=True, size=13)
    _cell(p, 4, 1.0, 3.8, '"Fe - ijzer - 55.845"', "fg", fill="blue")
    p.text(8.2, 1.0, t[3], "mute", dy=5, size=13)
    return p.svg()


def _columns(lang):
    t = {
        "nl": ("Drie kolommen met een vaste breedte: tekst links uitgelijnd in 14 plaatsen, het aantal rechts in 7 en de prijs rechts in 8 met twee decimalen", "14 plaatsen, links", "7, rechts", "8, rechts, 2 decimalen", "schrift", "rekenmachine"),
        "en": ("Three columns of a fixed width: text aligned left in 14 places, the number right in 7 and the price right in 8 with two decimals", "14 places, left", "7, right", "8, right, 2 decimals", "notebook", "calculator"),
    }[lang]
    p = Plot(0, 31, 0, 5, t[0], height=220, left=14, right=14, top=10, bottom=10)
    spans = ((0.2, 13.8, "blue"), (14.2, 20.8, "accent"), (21.2, 28.8, "yellow"))
    for a, b, colour in spans:
        p.text((a + b) / 2, 4.4, ("{product:<14}", "{aantal:>7}", "{prijs:>8.2f}")[spans.index((a, b, colour))] if lang == "nl" else ("{product:<14}", "{number:>7}", "{price:>8.2f}")[spans.index((a, b, colour))], colour, dy=5, mono=True, size=13)
    for y, row in ((3.3, (t[4], "42", "1.20")), (2.3, (t[5], "3", "14.50"))):
        for (a, b, colour), value, left in zip(spans, row, (True, False, False)):
            p.bar(a, b, y, colour, thickness=30, opacity=0.28)
            p.text(a + 0.5 if left else b - 0.5, y, value, "fg", anchor="start" if left else "end", dy=5, mono=True, size=14)
    for (a, b, colour), label in zip(spans, t[1:4]):
        p.text((a + b) / 2, 1.2, label, colour, dy=5, size=12)
    return p.svg()


def _venn(lang):
    t = {
        "nl": ("De delers van 12 en van 18 als twee verzamelingen: de doorsnede bevat 1, 2, 3 en 6", "delers van 12", "delers van 18", "a & b: doorsnede", "a | b: unie, alles samen", "a - b: alleen links"),
        "en": ("The divisors of 12 and of 18 as two sets: the intersection holds 1, 2, 3 and 6", "divisors of 12", "divisors of 18", "a & b: intersection", "a | b: union, everything together", "a - b: only on the left"),
    }[lang]
    p = Plot(0, 10, 0, 5, t[0], height=270, left=10, right=10, top=10, bottom=10)
    for x, colour in ((3.2, "blue"), (5.2, "yellow")):
        p.parts.append(f'<circle cx="{p.px(x)}" cy="{p.py(2.7)}" r="96" fill="{COLOURS[colour]}" opacity="0.22"/>')
    p.text(2.3, 4.75, t[1], "blue", dy=5, size=13)
    p.text(6.1, 4.75, t[2], "yellow", dy=5, size=13)
    for x, y, s in ((2.2, 3.2, "4"), (2.4, 2.2, "12"), (3.9, 3.4, "1"), (4.5, 3.0, "2"), (3.9, 2.4, "3"), (4.5, 2.0, "6"), (6.1, 3.2, "9"), (6.0, 2.2, "18")):
        p.text(x, y, s, "fg", dy=5, mono=True, size=15)
    p.text(7.3, 1.3, t[3], "accent", anchor="start", dy=5, size=13)
    p.text(7.3, 0.85, t[4], "mute", anchor="start", dy=5, size=13)
    p.text(7.3, 0.4, t[5], "blue", anchor="start", dy=5, size=13)
    return p.svg()


def _line_ends(lang):
    t = {
        "nl": ("Een tekstbestand is een rij regels, en elke regel eindigt op een regeleinde dat strip weghaalt", "wat je in het bestand ziet", "wat de lus je geeft", "na strip()"),
        "en": ("A text file is a sequence of lines, and every line ends with a line end that strip takes off", "what you see in the file", "what the loop gives you", "after strip()"),
    }[lang]
    p = Plot(0, 10, 0, 5, t[0], height=230, left=10, right=10, top=10, bottom=10)
    for x, s in ((1.7, t[1]), (5.0, t[2]), (8.4, t[3])):
        p.text(x, 4.4, s, "mute", dy=5, size=13)
    for i, line in enumerate(("Gent", " Brugge", "gent")):
        y = 3.4 - i * 1.0
        p.text(1.0, y, line.replace(" ", "·"), "fg", anchor="start", dy=5, mono=True, size=14)
        _arrow_right(p, 2.7, 3.3, y)
        p.bar(3.6, 5.6, y, "blue", thickness=30, opacity=0.28)
        p.text(3.75, y, '"' + line, "fg", anchor="start", dy=5, mono=True, size=14)
        p.bar(5.6, 6.3, y, "red", thickness=30, opacity=0.4)
        p.text(5.95, y, "\\n", "fg", dy=5, mono=True, size=14)
        p.text(6.45, y, '"', "fg", dy=5, mono=True, size=14)
        _arrow_right(p, 6.8, 7.4, y)
        _cell(p, 8.5, y, 1.7, '"' + line.strip() + '"', "fg", fill="accent")
    return p.svg()


def _csv_chain(lang):
    t = {
        "nl": ("De keten van een dataprogramma: een bestand lezen, met de gegevens rekenen en het resultaat naar een nieuw bestand schrijven", "lezen", "berekenen", "schrijven", "bestand", "lijst in het geheugen", "nieuwe lijst", "nieuw bestand", "csv.DictReader", "aantal * prijs", "csv.writer"),
        "en": ("The chain of a data program: read a file, calculate with the data and write the result to a new file", "read", "calculate", "write", "file", "list in memory", "new list", "new file", "csv.DictReader", "number * price", "csv.writer"),
    }[lang]
    names = ("verkoop.csv", "rijen", "omzet", "omzet.csv") if lang == "nl" else ("verkoop.csv", "rows", "revenue", "revenue.csv")
    p = Plot(0, 10, 0, 5, t[0], height=210, left=10, right=10, top=10, bottom=10)
    xs = (1.1, 3.7, 6.3, 8.9)
    for i, x in enumerate(xs):
        _cell(p, x, 2.8, 1.7, names[i], "fg", fill="yellow" if i in (0, 3) else "blue")
        p.text(x, 1.9, t[4 + i], "mute", dy=5, size=12)
    for i in range(3):
        _arrow_right(p, xs[i] + 0.95, xs[i + 1] - 0.95, 2.8, "fg")
        mid = (xs[i] + xs[i + 1]) / 2
        p.text(mid, 3.9, t[1 + i], "accent", dy=5, size=14)
        p.text(mid, 3.4, t[8 + i], "faint", dy=5, mono=True, size=11)
    return p.svg()


def _try_flow(lang):
    t = {
        "nl": ("Het verloop van try en except: zonder fout wordt het except-blok overgeslagen, met een fout de rest van het try-blok", "zonder fout", "met een fout", "overgeslagen", 'tekst = "19.9"', 'tekst = "19,9"', 'print("gelukt")', 'print("geen getal")', 'print("verder")'),
        "en": ("The flow of try and except: without an error the except block is skipped, with an error the rest of the try block", "without an error", "with an error", "skipped", 'text = "19.9"', 'text = "19,9"', 'print("worked")', 'print("not a number")', 'print("go on")'),
    }[lang]
    var = "tekst" if lang == "nl" else "text"
    num = "getal" if lang == "nl" else "number"
    lines = ("try:", f"    {num} = float({var})", "    " + t[6], "except ValueError:", "    " + t[7], t[8])
    p = Plot(0, 10, 0, 6.4, t[0], height=310, left=10, right=10, top=10, bottom=10)
    for col, (x, title, first, run, fail) in enumerate(((0.4, t[1], t[4], (0, 1, 2, 5), None), (5.3, t[2], t[5], (0, 1, 3, 4, 5), 1))):
        p.text(x, 6.0, title, "accent" if col == 0 else "red", anchor="start", dy=5, size=14)
        p.text(x, 5.3, first, "mute", anchor="start", dy=5, mono=True, size=13)
        for i, line in enumerate(lines):
            y = 4.5 - i * 0.75
            on = i in run
            if on:
                p.bar(x - 0.15, x + 4.2, y, "red" if i == fail else "accent", thickness=26, opacity=0.3 if i == fail else 0.2)
            p.text(x, y, line, "fg" if on else "faint", anchor="start", dy=5, mono=True, size=13)
    p.text(9.7, 0.15, t[3] + ": " + ("grijs" if lang == "nl" else "grey"), "faint", anchor="end", dy=0, size=12)
    return p.svg()


# ---- goal 14: examenklaar --------------------------------------------------------


def _box_volume(x):
    return x * (20 - 2 * x) * (30 - 2 * x)


def _refine(lang):
    t = {
        "nl": ("Het volume van de doos: de waardetabel met stap 1 vindt x = 4, de volgende ronde zoekt van 3 tot 5 met stap 0.1", "beste: x = 4", "volgende ronde", "volume"),
        "en": ("The volume of the box: the table of values with step 1 finds x = 4, the next round searches from 3 to 5 with step 0.1", "best: x = 4", "next round", "volume"),
    }[lang]
    p = Plot(0, 10, 0, 1250, t[0])
    p.axes(xticks=range(0, 11), yticks=(400, 800, 1200), grid=True)
    p.bar(3, 5, 0, thickness=12)
    p.curve(_box_volume)
    for x in range(11):
        best = x == 4
        p.point(x, _box_volume(x), "accent" if best else "fg", 6 if best else 4)
    p.text(4, _box_volume(4), t[1], "accent", dy=-14)
    p.text(4, 0, t[2], "accent", dy=-14, size=13)
    p.text(0, 1250, t[3], "mute", anchor="start", dx=10, dy=12, size=13)
    return p.svg()


def _hills(x):
    return math.sin(x) + 0.3 * x


def _two_hills(lang):
    t = {
        "nl": ("De grafiek van g(x) = sin(x) + 0.3x van 0 tot 10: bisectie op de helling tussen 0 en 4 vindt de lage top bij 1.88, de hoogste top ligt bij 8.16", "plaatselijk maximum", "grootste waarde", "zoekinterval van 0 tot 4"),
        "en": ("The graph of g(x) = sin(x) + 0.3x from 0 to 10: bisection on the slope between 0 and 4 finds the low peak at 1.88, the highest peak is at 8.16", "local maximum", "largest value", "search interval from 0 to 4"),
    }[lang]
    p = Plot(0, 10, -0.6, 4, t[0])
    p.axes(xticks=range(0, 11, 2), yticks=(1, 2, 3, 4), grid=True)
    p.bar(0, 4, 0, thickness=12)
    p.curve(_hills)
    p.point(1.875, _hills(1.875), "yellow")
    p.text(1.875, _hills(1.875), t[1], "yellow", dy=-14, size=13)
    p.point(8.159, _hills(8.159), "accent", 6)
    p.text(8.159, _hills(8.159), t[2], "accent", dy=-14, size=13)
    p.text(2, 0, t[3], "accent", dy=24, size=13)
    return p.svg()


FIGURES = {
    "lijngrafiek": _line_graph,
    "puntenwolk": _scatter,
    "leesbare-grafiek": _readable_graph,
    "hoekig-vloeiend": _angular_smooth,
    "histogram-klassen": _histogram_classes,
    "linspace": _linspace,
    "nulpunt": _zero_of_cubic,
    "bisectiestap": _bisection_step,
    "halveren": _halving,
    "newtonstap": _newton_step,
    "afkoeling": _cooling,
    "vast-procentueel": _fixed_percentage,
    "eulerstap": _euler_step,
    "tijdstap-vergelijking": _time_step_comparison,
    "epidemie": _epidemic,
    "rechthoeken": _rectangles,
    "lijst-of-dictionary": _list_or_dictionary,
    "telling": _blood_group_count,
    "pad": _nested_path,
    "bevingenkaart": _earthquake_map,
    "csv-rijen": _csv_rows,
    "zeespiegel": _sea_level,
    "venster": _window,
    "temperatuur-glad": _temperature_smooth,
    "veer-trendlijn": _spring_trend,
    "co2-trendlijn": _co2_trend,
    "temperatuur-trend": _temperature_trend,
    "aanroepen": _call_chain,
    "fib-boom": _fib_tree,
    "fractaalboom": _fractal_tree,
    "binair-zoeken": _binary_search,
    "stappen": _step_counts,
    "fib-geheugen": _fib_memo_tree,
    "muntentabel": _coin_table,
    "roostertabel": _grid_table,
    "split-join": _split_join,
    "kolommen": _columns,
    "venn": _venn,
    "regeleinde": _line_ends,
    "csv-keten": _csv_chain,
    "try-verloop": _try_flow,
    "verfijnen": _refine,
    "twee-toppen": _two_hills,
}


def figure(name: str, language: str) -> str:
    """The `<svg>` element of figure [name] with its labels in [language]."""
    return FIGURES[name](language)


def preview(out: Path | None = None) -> Path:
    """Every figure in both languages on one page with the lesson stylesheet."""
    css = (ROOT / "assets" / "lesson" / "lesson.css").read_text(encoding="utf-8")
    body = "".join(f"<h2>{name} ({lang})</h2>\n{figure(name, lang)}\n" for name in FIGURES for lang in ("nl", "en"))
    out = out or ROOT / "build" / "figures_preview.html"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(
        f'<!doctype html>\n<html lang="nl">\n<head>\n<meta charset="utf-8">\n<title>Figuren</title>\n<style>\n{css}\n</style>\n</head>\n<body class="lesson">\n{body}</body>\n</html>\n',
        encoding="utf-8",
    )
    return out


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if args[:1] == ["preview"]:
        print(preview(Path(args[1]) if len(args) > 1 else None))
        return 0
    for name in FIGURES:
        print(f"{name}: {len(figure(name, 'nl'))} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
