"""Checks a translated lesson against its Dutch original (#209).

For every lesson with a file in `lessons/<module>/<lang>/`:

1. **Structure**: the translation has exactly the same HTML tags, in the
   same order, as the Dutch body (headings, `callout info|warn|tip`, code
   blocks, tables), and says `<html lang="<lang>">`.
2. **Code**: every code block runs, in both languages, and prints what the
   lesson says it prints. A block followed by an "Output:" / "Uitvoer:" block
   must print exactly that; an error in such a block counts as its last line
   (`IndexError: list index out of range`). Blocks that read `input()` get
   the stdin in [CASES]; claims the text makes in prose ("the script shows
   `The average is 8.5`") are in [CASES] too. The blocks of one lesson run
   in one namespace, in order, because later blocks use earlier variables.
   `turtle` is a headless stub that follows the turtle, so a drawing that
   should close (a square) is checked to end where it started. A block whose
   output is random has a `seed` in [CASES]: the lesson shows, under "Een
   mogelijke uitvoer:" / "One possible output:", what that seed prints.
   `matplotlib.pyplot` is a headless stub too: it records what a block draws
   (lines, points, bars, histogram counts, texts) and whether `plt.show()`
   was called, and [CASES] can state it under `plot`. A lesson that imports
   `numpy` or `pandas` is only run where both are installed (the app's Python bundle:
   `build/python_bundle/python/python.exe tooling/translations/check_lessons.py`);
   elsewhere it is counted as skipped.
3. **Inline claims** in [INLINE]: short inline snippets whose result the
   text states (`"5" == 5` gives `False`, `int("3.5")` fails, ...).

    python tooling/translations/check_lessons.py            # en against nl
    python tooling/translations/check_lessons.py --lang en --verbose

Exit status 0 when everything passes.
"""

from __future__ import annotations

import argparse
import ast
import builtins
import contextlib
import html
import io
import math
import os
import random
import re
import sys
import types
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from translations import GENERATOR, lessons  # noqa: E402

_PRE = re.compile(r"<pre><code>([\s\S]*?)</code></pre>")
_TAG = re.compile(r"<[^>]+>")
_OUTPUT_LABEL = re.compile(r"(Output|output|Uitvoer|uitvoer):\s*</p>\s*$")

# Per lesson, per code block (index among the code blocks, output blocks not
# counted): stdin, expected output from the prose, an expected error, or a
# check. Language-specific values are {"nl": ..., "en": ...}.
CASES: dict[str, dict[int, dict]] = {
    "variabelen": {5: {"expect": ""}},
    "invoer-input": {
        0: {"stdin": {"nl": ["Mira"], "en": ["Mira"]}, "expect": {"nl": "Hallo Mira", "en": "Hello Mira"}},
        1: {"stdin": ["16"], "error": "TypeError"},
        2: {"stdin": ["5", "3"], "expect": "53"},
        3: {"stdin": ["16"], "expect": {"nl": "Volgend jaar word je 17", "en": "Next year you will be 17"}},
        4: {"stdin": ["3.5"], "expect": {"nl": "In gram: 3500.0", "en": "In grams: 3500.0"}},
    },
    "klein-script": {
        0: {"stdin": ["7", "10"], "expect": {"nl": "Het gemiddelde is 8.5", "en": "The average is 8.5"}},
        1: {"stdin": ["2.5", "4"], "expect": {"nl": "Totaal: 10.0 euro", "en": "Total: 10.0 euro"}},
        2: {"stdin": ["5", "3"], "expect": "53"},
    },
    "elif-samengestelde-voorwaarden": {
        # "With score = 95 both conditions are true, but only excellent is shown."
        0: {"variant": ("score = 65", "score = 95"), "variant_expect": {"nl": "uitstekend", "en": "excellent"}},
    },
    "tekenen-turtle": {
        0: {"turtle": {"segments": 1}},
        1: {"turtle": {"segments": 4, "closed": True}},
        2: {"stdin": {"nl": ["rood"], "en": ["red"]}, "turtle": {"colors": ["red"]}},
    },
    "herhalen-for": {3: {"turtle": {"segments": 4, "closed": True}}},
    "herhalen-while": {
        1: {"infinite": True},
        2: {"stdin": ["12", "5"], "expect": {"nl": "Gekozen: 5", "en": "Chosen: 5"}},
    },
    "testen-debuggen": {0: {"stdin": ["4", "6"]}},  # its output block: "Average: 7.0"
    "probleem-naar-programma": {
        0: {"stdin": ["3", "5", "0"], "expect": {"nl": "Som: 8", "en": "Sum: 8"}},
    },
    "lijsten-doorlopen": {
        6: {"turtle": {"segments": 4, "colors": ["red", "orange", "green", "blue"], "lengths": [50, 100, 150, 200]}},
    },
    "geneste-lussen": {1: {"lines": 9}},
    # A triangle and a hexagon, each drawn by one call of the same function.
    "return-waarden": {5: {"turtle": {"segments": 9, "closed": True}}},
    # Goal 6: the output of these blocks is random. The lesson shows what the
    # seed prints; if a new Python version draws differently, pick the output
    # again (in both languages) rather than a seed that happens to fit.
    "toevalsgetallen": {0: {"seed": 5}, 1: {"seed": 5}, 3: {"seed": 2}, 5: {"seed": 5}},
    "kans-schatten": {0: {"seed": 1}, 1: {"seed": 5}, 2: {"seed": 1}, 3: {"seed": 1}},
    "oppervlakte-schatten": {0: {"seed": 5}, 2: {"seed": 4}, 3: {"seed": 1}},
    "toevalswandeling": {
        0: {"seed": 1},
        1: {"seed": 5},
        2: {"seed": 3},
        3: {"seed": 1},
        4: {"turtle": {"segments": 200}},
    },
    "situatie-simuleren": {1: {"seed": 1}, 3: {"seed": 5}},
    # Goal 7: what each plotting block draws, on the pyplot stub.
    "eerste-grafiek": {
        0: {"plot": {"lines": 1, "points": [5]}},
        1: {"plot": {"lines": 1, "x": [0, 1, 2, 3, 4]}},
        2: {"error": "ValueError"},
        3: {"plot": {"scatter": 1}},
    },
    "grafiek-afwerken": {
        0: {"plot": {"lines": 1, "texts": ["title", "xlabel", "ylabel"]}},
        1: {"plot": {"lines": 2, "legend": True, "texts": ["xlabel", "ylabel"]}},
        2: {"plot": {"lines": 2, "legend": True}},
        3: {"plot": {"lines": 1, "after_show": ["title"]}},
    },
    "functiegrafiek": {
        1: {"plot": {"lines": 1, "points": [5], "texts": ["title", "xlabel", "ylabel"]}},
        3: {"plot": {"lines": 1, "points": [201]}},
        4: {"plot": {"lines": 2, "points": [51, 51], "legend": True, "texts": ["xlabel", "ylabel"]}},
    },
    "staafdiagram-histogram": {
        0: {"plot": {"bars": 1, "texts": ["ylabel"]}},
        1: {"plot": {"hist": 1, "counts": [2, 2, 3], "texts": ["xlabel", "ylabel"]}},
        2: {"seed": 1, "plot": {"bars": 1, "texts": ["xlabel", "ylabel"]}},
        3: {"seed": 1, "plot": {"hist": 1, "texts": ["xlabel", "ylabel"]}},
    },
    "rekenen-numpy": {
        3: {"error": "TypeError"},
        5: {"plot": {"lines": 1, "points": [200], "texts": ["xlabel", "ylabel"]}},
    },
    # Goal 8: the graphs that go with the search methods.
    "benaderen": {3: {"plot": {"lines": 1, "texts": ["xlabel", "ylabel"]}}},
    "bisectie": {3: {"plot": {"lines": 1, "scatter": 1}}},
    "functie-als-argument": {1: {"error": "TypeError"}},
    "probleem-als-nulpunt": {3: {"plot": {"lines": 1, "scatter": 1, "texts": ["xlabel", "ylabel"]}}},
    # Goal 9: the course of every model on a graph.
    "toestand-en-verandering": {4: {"plot": {"lines": 2, "points": [31, 31], "legend": True, "texts": ["xlabel", "ylabel"]}}},
    "tijdstap": {2: {"plot": {"lines": 2, "points": [7, 301], "legend": True, "texts": ["xlabel", "ylabel"]}}},
    "gekoppelde-grootheden": {2: {"plot": {"lines": 3, "points": [601, 601, 601], "legend": True, "texts": ["xlabel", "ylabel"]}}},
    "oppervlakte-als-som": {2: {"plot": {"bars": 1, "lines": 1, "texts": ["xlabel", "ylabel"]}}},
    # Goal 10: errors the lessons show, and the graphs of the data.
    "dictionary": {2: {"error": "KeyError"}},
    "dictionary-doorlopen": {4: {"plot": {"bars": 1, "texts": ["xlabel", "ylabel"]}}},
    "geneste-structuren": {2: {"error": "TypeError"}, 4: {"plot": {"scatter": 1, "texts": ["xlabel", "ylabel"]}}},
    "json": {4: {"plot": {"scatter": 1, "texts": ["xlabel", "ylabel"]}}},
    # Goal 11: the graphs of the data files, with the number of points per
    # line (a moving average is shorter than its data; pandas keeps the length).
    "csv-inlezen": {4: {"plot": {"lines": 2, "points": [134, 31], "legend": True, "texts": ["title", "xlabel", "ylabel"]}}},
    "voortschrijdend-gemiddelde": {3: {"plot": {"lines": 2, "points": [146, 137], "legend": True, "texts": ["xlabel", "ylabel"]}}},
    "trendlijn": {2: {"plot": {"scatter": 1, "lines": 1, "points": [2], "legend": True, "texts": ["xlabel", "ylabel"]}}},
    "pandas": {4: {"plot": {"lines": 3, "points": [146, 146, 51], "legend": True, "texts": ["xlabel", "ylabel"]}}},
    # Goal 12: a recursion that never reaches its base case, the fractal tree
    # (15 branches, each drawn forward and back) and the graph of the steps.
    "recursie": {3: {"error": "RecursionError"}},
    "vertakkende-recursie": {3: {"turtle": {"segments": 30, "closed": True}}},
    "verdeel-en-heers": {1: {"plot": {"lines": 2, "points": [7, 7], "legend": True, "texts": ["xlabel", "ylabel"]}}},
    # Goal 13: a conversion that fails on purpose.
    "fouten-opvangen": {0: {"error": "ValueError"}},
    # Goal 14: the while True loop that asks until the input is valid, and
    # the changed pass mark that only changes the constant.
    "lusbesturing": {
        7: {
            "stdin": ["25", "abc", "14"],
            "expect": {
                "nl": "Dat is geen geldig cijfer.\nDat is geen geldig cijfer.\nJe cijfer is 14",
                "en": "That is not a valid grade.\nThat is not a valid grade.\nYour grade is 14",
            },
        },
    },
    "leesbare-code": {5: {"variant": ("= 10", "= 12"), "variant_expect": "2"}},
}

# Inline code whose result the prose states, run in the lesson's namespace
# after its blocks: (language, code, expected repr or exception name).
INLINE: dict[str, list[tuple[str, str, str]]] = {
    "uitvoer-print": [
        ("nl", "print(hallo)", "NameError"),
        ("en", "print(hello)", "NameError"),
        ("*", 'print("score: " + 5)', "TypeError"),
    ],
    "variabelen": [("*", "pi = 3,14; pi", "(3, 14)")],
    "rekenen-getallen": [("*", "8 / 2", "4.0"), ("*", "8 // 2", "4"), ("*", "2 ^ 3", "1")],
    "invoer-input": [
        ("*", 'int("16")', "16"),
        ("nl", 'int("zestien")', "ValueError"),
        ("en", 'int("sixteen")', "ValueError"),
        ("*", 'int("3.5")', "ValueError"),
        ("*", 'float("3,14")', "ValueError"),
    ],
    "vergelijkingen-booleans": [("*", '"5" == 5', "False")],
    "beslissingen-if-else": [
        ("nl", "if getal = 5:\n    pass", "SyntaxError"),
        ("en", "if number = 5:\n    pass", "SyntaxError"),
    ],
    "elif-samengestelde-voorwaarden": [("*", "x = 7; bool(x == 5 or 6)", "True")],
    "lijsten-indexeren": [
        ("nl", "punten[len(punten)]", "IndexError"),
        ("en", "scores[len(scores)]", "IndexError"),
        ("nl", "punten[len(punten) - 1] == punten[-1]", "True"),
        ("en", "scores[len(scores) - 1] == scores[-1]", "True"),
    ],
    "lijsten-aanpassen": [
        ("*", "l = [3, 0, 1]; l.remove(0); l", "[3, 1]"),
        ("*", "l = [3, 0, 1]; l.pop(0); l", "[0, 1]"),
        ("nl", "temperaturen = temperaturen.sort(); temperaturen", "None"),
        ("en", "temperatures = temperatures.sort(); temperatures", "None"),
        ("nl", 'boodschappen.remove("vis")', "ValueError"),
        ("en", 'groceries.remove("fish")', "ValueError"),
    ],
    "lijstpatronen": [
        ("nl", "getallen = [-4, -11, -2]\ngrootste = 0\nfor getal in getallen:\n    if getal > grootste:\n        grootste = getal\ngrootste", "0"),
        ("en", "numbers = [-4, -11, -2]\nlargest = 0\nfor number in numbers:\n    if number > largest:\n        largest = number\nlargest", "0"),
    ],
    "tuples": [
        ("*", "(5)", "5"),
        ("*", "(5,)", "(5,)"),
        ("nl", 'woord = "python"; woord[0] = "m"', "TypeError"),
        ("en", 'word = "python"; word[0] = "m"', "TypeError"),
        ("nl", 'kleuren = ["rood", "groen", "blauw"]; kleuren[0], kleuren[2] = kleuren[2], kleuren[0]; kleuren', "['blauw', 'groen', 'rood']"),
        ("en", 'colors = ["red", "green", "blue"]; colors[0], colors[2] = colors[2], colors[0]; colors', "['blue', 'green', 'red']"),
        ("*", "a = [1, 2, 3]; b = a[:]; b.append(4); a", "[1, 2, 3]"),
    ],
    "geneste-lussen": [
        ("nl", "rooster = [[1, 2, 3], [4, 5, 6]]; rooster[2][1]", "IndexError"),
        ("en", "grid = [[1, 2, 3], [4, 5, 6]]; grid[2][1]", "IndexError"),
    ],
    "functies-definieren": [
        ("nl", "kwadraat(5)", "25"),
        ("en", "square(5)", "25"),
        # "The definition has to be above the first call."
        ("*", "print(cube(3))\ndef cube(x):\n    return x ** 3", "NameError"),
    ],
    "parameters-argumenten": [
        ("nl", "oppervlakte(5, 3, 2)", "TypeError"),
        ("en", "area(5, 3, 2)", "TypeError"),
    ],
    "return-waarden": [
        ("nl", "toon_dubbel(4) + 1", "TypeError"),
        ("en", "show_double(4) + 1", "TypeError"),
    ],
    "lokale-variabelen": [
        ("nl", "prijs", "NameError"),
        ("en", "price", "NameError"),
        ("nl", "def maak_leeg(lijst):\n    lijst = []\ngetallen = [1, 2, 3]\nmaak_leeg(getallen)\ngetallen", "[1, 2, 3]"),
        ("en", "def make_empty(my_list):\n    my_list = []\nnumbers = [1, 2, 3]\nmake_empty(numbers)\nnumbers", "[1, 2, 3]"),
        ("nl", "def zet_negen(lijst):\n    lijst[0] = 9\ngetallen = [1, 2, 3]\nzet_negen(getallen)\ngetallen", "[9, 2, 3]"),
        ("en", "def set_nine(my_list):\n    my_list[0] = 9\nnumbers = [1, 2, 3]\nset_nine(numbers)\nnumbers", "[9, 2, 3]"),
    ],
    "functies-combineren": [("*", "list(range(2, 1))", "[]")],
    "toevalsgetallen": [("*", "6 in range(1, 6)", "False")],
    "oppervlakte-schatten": [("*", "round(0.9 ** 2 + 0.8 ** 2, 2)", "1.45"), ("*", "f(2)", "4")],
    "toevalswandeling": [("*", "abs(-8)", "8")],
    "grafiek-afwerken": [
        ("nl", "kosten[4] == opbrengst[4]", "True"),
        ("en", "costs[4] == revenue[4]", "True"),
    ],
    "functiegrafiek": [
        ("nl", "kosten(100) == opbrengst(100)", "True"),
        ("en", "costs(100) == revenue(100)", "True"),
    ],
    "staafdiagram-histogram": [
        ("nl", "len(tellingen[2:])", "11"),
        ("en", "len(counts[2:])", "11"),
    ],
    "rekenen-numpy": [
        ("nl", "lijst ** 2", "TypeError"),
        ("en", "my_list ** 2", "TypeError"),
        ("*", "def f(x):\n    return x ** 2 - 4 * x + 3\nlist(f(np.array([0, 1, 2])))", "[np.int64(3), np.int64(0), np.int64(-1)]"),
    ],
    "bisectie": [("*", "f(1.5) > 0", "True"), ("*", "round(1 / 2 ** 10, 4)", "0.001"), ("*", "(-2) ** 2 - 1 > 0 and 2 ** 2 - 1 > 0", "True")],
    "functie-als-argument": [("nl", "kwadraat(2)", "4"), ("en", "square(2)", "4")],
    "tijdstap": [
        ("*", "round(10 / 0.5)", "20"),
        ("nl", "round(max(abs(a - b) for a, b in zip(w_grof, w_fijn[::50])), 1) == 8.1", "True"),
        ("en", "round(max(abs(a - b) for a, b in zip(v_coarse, v_fine[::50])), 1) == 8.1", "True"),
    ],
    "gekoppelde-grootheden": [("*", "round((2 * 100 / 9.81) ** 0.5, 2)", "4.52")],
    "oppervlakte-als-som": [("*", "3 ** 3 / 3", "9.0"), ("*", "10 * 30 / 2", "150.0")],
    "csv-inlezen": [("*", 'float("")', "ValueError")],
    "voortschrijdend-gemiddelde": [
        ("nl", "plt.plot(jaren, glad)", "ValueError"),
        ("en", "plt.plot(years, smooth)", "ValueError"),
        ("nl", "len(jaren[9:]) == len(glad)", "True"),
        ("en", "len(years[9:]) == len(smooth)", "True"),
        ("nl", "abs(gemiddelde_periode(jaren, afwijking, 1951, 1980)) < 0.005", "True"),
        ("en", "abs(period_mean(years, difference, 1951, 1980)) < 0.005", "True"),
    ],
    "trendlijn": [("*", "ppm[33] < a * 1992 + b and ppm[-1] > a * 2025 + b", "True")],
    "recursie": [
        ("nl", "ggd(18, 12) == ggd(12, 6) == ggd(6, 0) == 6", "True"),
        ("en", "gcd(18, 12) == gcd(12, 6) == gcd(6, 0) == 6", "True"),
    ],
    "vertakkende-recursie": [
        ("nl", "aanroepen(25) == 2 * fib(26) - 1 and 2 * 1346269 - 1 > 2600000 and fib(31) == 1346269", "True"),
        ("en", "calls(25) == 2 * fib(26) - 1 and 2 * 1346269 - 1 > 2600000 and fib(31) == 1346269", "True"),
        ("*", "2 ** 10 - 1", "1023"),
    ],
    "verdeel-en-heers": [
        ("nl", "binair_zoeken([8, 3, 12], 8)", "-1"),
        ("en", "binary_search([8, 3, 12], 8)", "-1"),
    ],
    "memoization": [
        ("*", "fib(41, {}) * 2 - 1 > 300000000", "True"),
        ("*", "fib(5)", "TypeError"),
        ("*", "{[1, 2]: 3}", "TypeError"),
        ("*", "2 * routes(16, 16, {}) - 1 > 1000000000", "True"),
    ],
    "stringmethodes": [
        ("nl", 'zin.count("het")', "1"),
        ("en", 'sentence.count("the")', "1"),
        ("*", '"warm," == "warm"', "False"),
    ],
    "f-strings": [
        ("*", "round(3.5, 2)", "3.5"),
        ("*", 'float("50.40") + 1', "51.4"),
        ("*", 'len("{aantal} keer")', "13"),
    ],
    "sets": [
        ("nl", "uniek[0]", "TypeError"),
        ("en", "unique[0]", "TypeError"),
        ("*", "type({}) == dict", "True"),
    ],
    "tekstbestanden": [
        ("nl", "len(regels[0]) - len(regels[0].strip())", "1"),
        ("en", "len(lines[0]) - len(lines[0].strip())", "1"),
    ],
    "csv-schrijven": [
        ("nl", "len(rijen[0])", "3"),
        ("en", "len(rows[0])", "3"),
    ],
    "fouten-opvangen": [
        ("nl", 'naar_getal("n/a") is None', "True"),
        ("en", 'to_number("n/a") is None', "True"),
        ("*", 'int("twaalf")', "ValueError"),
        ("*", '"3" + 4', "TypeError"),
    ],
    "dynamisch-programmeren": [
        ("nl", "trappen(1)", "[1, 1]"),
        ("en", "stairs(1)", "[1, 1]"),
        ("nl", "minste_munten([1, 2, 5, 10, 20, 50], 6)[6]", "2"),
        ("en", "fewest_coins([1, 2, 5, 10, 20, 50], 6)[6]", "2"),
    ],
    "pandas": [
        ("nl", "int(glad.isna().sum())", "9"),
        ("en", "int(smooth.isna().sum())", "9"),
        ("*", "round(float(a) * 10, 1)", "0.2"),
        ("*", "int(temp.isna().sum().sum())", "0"),
    ],
    "stap-voor-stap-verbeteren": [("*", "round(2 - 5 / 11, 3)", "1.545"), ("*", "1 / 2 ** 20 < 0.000001 < 1 / 2 ** 19", "True")],
    # Goal 14.
    "nieuwe-lijsten": [
        ("*", "a = [1, 2]; b = a[:]; b.append(3); a", "[1, 2]"),
        ("*", "a = [[1, 2], [3]]; b = a.copy(); b[0].append(9); a", "[[1, 2, 9], [3]]"),
    ],
    "sorteren-op-kenmerk": [
        ("nl", "[cijfersom(g) for g in getallen]", "[6, 7, 7, 3]"),
        ("en", "[digit_sum(n) for n in numbers]", "[6, 7, 7, 3]"),
        ("nl", "sorted(getallen, key=cijfersom())", "TypeError"),
        ("en", "sorted(numbers, key=digit_sum())", "TypeError"),
        ("nl", "len(max(woorden, key=len))", "7"),
        ("en", "len(max(words, key=len))", "8"),
        ("*", "[3, 1, 2].sort()", "None"),
    ],
    "leesbare-code": [("*", "sum(range(1, 11))", "55")],
    "algoritmes-beoordelen": [
        ("*", "[7 - 2 * k for k in range(5)]", "[7, 5, 3, 1, -1]"),
        ("*", "sum([]) / len([])", "ZeroDivisionError"),
        # The halving column of the table: binary search for a value above the list.
        ("nl", "[stappen_binair(list(range(n)), n) for n in (10, 20, 100, 1000)]", "[4, 5, 7, 10]"),
        ("en", "[steps_binary(list(range(n)), n) for n in (10, 20, 100, 1000)]", "[4, 5, 7, 10]"),
        ("nl", "len(getallen)", "1000"),
        ("en", "len(numbers)", "1000"),
    ],
    "extremum-benaderen": [
        ("*", "round((5 - 3) / 0.1) + 1", "21"),
        ("nl", "helling(lambda x: x ** 3, -0.1) > 0 and helling(lambda x: x ** 3, 0.1) > 0", "True"),
        ("en", "slope(lambda x: x ** 3, -0.1) > 0 and slope(lambda x: x ** 3, 0.1) > 0", "True"),
        ("nl", "helling(tijd, 0) < 0 < helling(tijd, 40)", "True"),
        ("en", "slope(time, 0) < 0 < slope(time, 40)", "True"),
        ("nl", "bisectie(lambda x: helling(tijd, x), 0, 40, 0.0001) == x", "True"),
        ("en", "bisection(lambda x: slope(time, x), 0, 40, 0.0001) == x", "True"),
        ("nl", "round(verfijn(g, 0, 10, 1, 4), 2)", "8.16"),
        ("en", "round(refine(g, 0, 10, 1, 4), 2)", "8.16"),
        ("nl", "beste_x(g, 0, 7, 1)", "7"),
        ("en", "best_x(g, 0, 7, 1)", "7"),
    ],
}


def _pick(value, lang: str):
    return value[lang] if isinstance(value, dict) else value


# ---- turtle ------------------------------------------------------------------


class _Pen:
    """Headless turtle: follows position and heading, records the segments
    drawn with the pen down and their colors."""

    def __init__(self, log: list):
        self.x = self.y = 0.0
        self.heading = 0.0
        self.down = True
        self.color = "black"
        self.log = log

    def _move(self, d):
        nx = self.x + d * math.cos(math.radians(self.heading))
        ny = self.y + d * math.sin(math.radians(self.heading))
        if self.down:
            self.log.append({"length": d, "color": self.color})
        self.x, self.y = nx, ny

    def forward(self, d):
        self._move(d)

    def backward(self, d):
        self._move(-d)

    def left(self, a):
        self.heading += a

    def right(self, a):
        self.heading -= a

    def penup(self):
        self.down = False

    def pendown(self):
        self.down = True

    def pencolor(self, c):
        self.color = c


def _turtle_module(state: dict) -> types.ModuleType:
    m = types.ModuleType("turtle")

    def make():
        pen = _Pen(state.setdefault("segments", []))
        state["pen"] = pen
        return pen

    m.Turtle = make
    m.done = lambda: state.__setitem__("done", True)
    return m


# ---- matplotlib ----------------------------------------------------------------


def _new_figure() -> dict:
    return {"lines": [], "scatter": [], "bars": [], "hist": [], "texts": {}, "labels": [], "legend": False, "grid": False}


def _pyplot_module(state: dict) -> types.ModuleType:
    """Headless `matplotlib.pyplot`: the commands of goal 7, recorded per
    figure. `show()` closes the figure, as the real window does when it is
    closed, so a command after it lands in a figure that is never shown."""
    m = types.ModuleType("matplotlib.pyplot")

    def fig() -> dict:
        return state.setdefault("figure", _new_figure())

    def named(kw: dict, allowed: tuple) -> None:
        for k in kw:
            if k not in allowed:
                raise TypeError(f"the lessons do not use the argument {k!r} here")
        if "label" in kw:
            fig()["labels"].append(kw["label"])

    def plot(*args, **kw):
        named(kw, ("label", "color"))
        if len(args) == 1:
            x, y = list(range(len(args[0]))), list(args[0])
        elif len(args) == 2:
            x, y = list(args[0]), list(args[1])
        else:
            raise TypeError("plot takes one list or an x and a y list in the lessons")
        if len(x) != len(y):
            raise ValueError(
                f"x and y must have same first dimension, but have shapes ({len(x)},) and ({len(y)},)"
            )
        fig()["lines"].append({"x": x, "y": y, "color": kw.get("color")})

    def scatter(x, y, **kw):
        named(kw, ("label", "color"))
        if len(x) != len(y):
            raise ValueError("x and y must be the same size")
        fig()["scatter"].append({"x": list(x), "y": list(y)})

    def bar(x, height, **kw):
        named(kw, ("label", "color", "width", "align"))
        if len(x) != len(height):
            raise ValueError("shape mismatch: objects cannot be broadcast to a single shape")
        fig()["bars"].append({"x": list(x), "heights": list(height)})

    def hist(values, bins=10, **kw):
        named(kw, ("label", "color"))
        values = list(values)
        if isinstance(bins, int):
            lo, hi = min(values), max(values)
            edges = [lo + (hi - lo) * i / bins for i in range(bins + 1)]
        else:
            edges = list(bins)
        counts = [0] * (len(edges) - 1)
        for v in values:
            for i in range(len(counts)):
                last = i == len(counts) - 1
                if edges[i] <= v < edges[i + 1] or (last and v == edges[-1]):
                    counts[i] += 1
                    break
        fig()["hist"].append({"edges": edges, "counts": counts})

    def text(kind):
        def set_text(value):
            fig()["texts"][kind] = value

        return set_text

    def show():
        state.setdefault("shown", []).append(state.pop("figure", _new_figure()))

    m.plot, m.scatter, m.bar, m.hist, m.show = plot, scatter, bar, hist, show
    m.title, m.xlabel, m.ylabel = text("title"), text("xlabel"), text("ylabel")
    m.legend = lambda: fig().__setitem__("legend", True)
    m.grid = lambda: fig().__setitem__("grid", True)
    return m


def _check_plot(where: str, want: dict, state: dict) -> list[str]:
    """Compares the first figure a block showed with what [CASES] states."""
    shown = state.get("shown", [])
    if not shown:
        return [f"{where}: a plotting script without plt.show()"]
    f = shown[0]
    out = []
    for key in ("lines", "scatter", "bars", "hist"):
        if len(f[key]) != want.get(key, 0):
            out.append(f"{where}: draws {len(f[key])} {key}, expected {want.get(key, 0)}")
    if "points" in want and [len(line["x"]) for line in f["lines"]] != want["points"]:
        out.append(f"{where}: lines of {[len(line['x']) for line in f['lines']]} points, expected {want['points']}")
    if "x" in want and (not f["lines"] or f["lines"][0]["x"] != want["x"]):
        out.append(f"{where}: the first line has x {f['lines'][0]['x'] if f['lines'] else None}, expected {want['x']}")
    if "counts" in want and (not f["hist"] or f["hist"][0]["counts"] != want["counts"]):
        out.append(f"{where}: histogram counts {f['hist'][0]['counts'] if f['hist'] else None}, expected {want['counts']}")
    if f["legend"] != want.get("legend", False):
        out.append(f"{where}: legend {f['legend']}, expected {want.get('legend', False)}")
    if f["legend"] and len(f["labels"]) != len(f["lines"]) + len(f["scatter"]):
        out.append(f"{where}: a legend, but not every line has a label")
    if sorted(f["texts"]) != sorted(want.get("texts", [])):
        out.append(f"{where}: sets {sorted(f['texts'])}, expected {sorted(want.get('texts', []))}")
    late = sorted(state.get("figure", {}).get("texts", {}))
    if late != sorted(want.get("after_show", [])):
        out.append(f"{where}: after plt.show() it sets {late}, expected {sorted(want.get('after_show', []))}")
    return out


def needs_numpy(body: str) -> bool:
    """A lesson on numpy or pandas: both come with the app's Python bundle."""
    return "import numpy" in body or "import pandas" in body


def has_numpy() -> bool:
    try:
        import numpy  # noqa: F401
        import pandas  # noqa: F401
    except ImportError:
        return False
    return True


# ---- data files and the web -------------------------------------------------------

# A lesson that reads a data file runs in the folder of its goal's data files
# (`goals/data/<folder>/`), and `requests.get(url).json()` gives the file that
# goes with the URL there: no lesson is checked against the live web. The
# CSV files of goal 11 have their address on the project's own site, and
# `pd.read_csv(url)` reads the file of that name.
LESSON_DATA = {
    "json": "10-dictionaries",
    "csv-inlezen": "11-echte-data",
    "voortschrijdend-gemiddelde": "11-echte-data",
    "trendlijn": "11-echte-data",
    "pandas": "11-echte-data",
    "tekstbestanden": "13-tekst-en-bestanden",
    "csv-schrijven": "13-tekst-en-bestanden",
    "fouten-opvangen": "13-tekst-en-bestanden",
}
# The lessons of these folders write files too: they run in a copy of the
# folder that is thrown away afterwards, so the data folder stays as it is.
WRITING_FOLDERS = {"13-tekst-en-bestanden"}
DATA_SITE = "https://yvanvds.github.io/AI-tutor-Python/data/"
URL_FILES = {
    "https://earthquake.usgs.gov/earthquakes/feed/": "bevingen.json",
    "http://api.open-notify.org/iss-now.json": "iss.json",
    "http://api.open-notify.org/astros.json": "astronauten.json",
    "https://api.frankfurter.dev/v1/latest": "wisselkoersen.json",
    "https://api.open-meteo.com/v1/forecast": "weer.json",
    "https://api.worldbank.org/v2/country/BE/indicator/NY.GDP.PCAP.CD": "bbp.json",
}


def _utf8_open(file, mode="r", *args, **kw):
    """`open` as in the app, which runs Python in UTF-8 mode."""
    if "b" not in mode and "encoding" not in kw and len(args) < 2:
        kw["encoding"] = "utf-8"
    return builtins.open(file, mode, *args, **kw)


def _requests_module() -> types.ModuleType:
    m = types.ModuleType("requests")

    class Response:
        def __init__(self, name):
            self._name = name

        def json(self):
            import json as _json

            with builtins.open(self._name, encoding="utf-8") as f:
                return _json.load(f)

    def get(url, **kw):
        for start, name in URL_FILES.items():
            if url.startswith(start):
                return Response(name)
        raise ValueError(f"the lessons only fetch the URLs of the goal's data files, not {url}")

    m.get = get
    return m


@contextlib.contextmanager
def lesson_environment(lid: str):
    """The folder and the web a lesson's code runs in."""
    folder = LESSON_DATA.get(lid)
    here = os.getcwd()
    pandas, read_csv = None, None
    scratch = None
    if folder:
        source = GENERATOR / "goals" / "data" / folder
        if folder in WRITING_FOLDERS:
            import shutil
            import tempfile

            scratch = tempfile.mkdtemp(prefix="lesson-data-")
            source = shutil.copytree(source, os.path.join(scratch, folder))
        os.chdir(source)
        sys.modules["requests"] = _requests_module()
        try:
            import pandas
        except ImportError:
            pandas = None
        if pandas is not None:
            read_csv = pandas.read_csv

            def local_read_csv(source, *args, **kw):
                if isinstance(source, str) and source.startswith(("http://", "https://")):
                    if not source.startswith(DATA_SITE):
                        raise ValueError(f"the lessons only read the URLs of the goal's data files, not {source}")
                    source = source[len(DATA_SITE):]
                return read_csv(source, *args, **kw)

            pandas.read_csv = local_read_csv
    try:
        yield
    finally:
        os.chdir(here)
        if scratch:
            shutil.rmtree(scratch, ignore_errors=True)
        sys.modules.pop("requests", None)
        if read_csv is not None:
            pandas.read_csv = read_csv


# ---- running -----------------------------------------------------------------


class _TooMuchOutput(Exception):
    pass


def _run(code: str, ns: dict, stdin: list[str], max_lines: int = 2000) -> tuple[str, str | None]:
    """Runs [code] in [ns]. Returns (stdout, error line or None)."""
    feed = list(stdin)
    buf = io.StringIO()
    count = [0]

    def fake_input(prompt=""):
        if not feed:
            raise EOFError("no stdin left for input()")
        return feed.pop(0)

    def fake_print(*args, **kw):
        count[0] += 1
        if count[0] > max_lines:
            raise _TooMuchOutput()
        builtins.print(*args, **kw, file=buf)

    ns["input"] = fake_input
    ns["print"] = fake_print
    ns["open"] = _utf8_open
    err = None
    try:
        exec(compile(code, "<lesson>", "exec"), ns)
    except _TooMuchOutput:
        err = "_TooMuchOutput"
    except SyntaxError as e:
        err = f"SyntaxError: {e.msg}"
    except Exception as e:  # noqa: BLE001 — a lesson may show any error
        err = f"{type(e).__name__}: {e}"
    return buf.getvalue(), err


def _eval_inline(code: str, ns: dict) -> str:
    """The repr of [code]'s last expression (`None` when it ends in a
    statement), or the name of the error it raises, a SyntaxError included."""
    try:
        tree = ast.parse(code)
    except SyntaxError:
        return "SyntaxError"
    try:
        if tree.body and isinstance(tree.body[-1], ast.Expr):
            last = ast.Expression(tree.body.pop().value)
            exec(compile(tree, "<inline>", "exec"), ns)
            return repr(eval(compile(last, "<inline>", "eval"), ns))
        exec(compile(tree, "<inline>", "exec"), ns)
        return "None"
    except Exception as e:  # noqa: BLE001 — the claim may be any error
        return type(e).__name__


def split_blocks(body: str) -> list[dict]:
    """The code blocks of [body], each with the output block after it."""
    blocks: list[dict] = []
    last_end = 0
    for m in _PRE.finditer(body):
        text = html.unescape(m.group(1))
        between = body[last_end : m.start()]
        if blocks and _OUTPUT_LABEL.search(between) and blocks[-1]["output"] is None:
            blocks[-1]["output"] = text
        else:
            blocks.append({"code": text, "output": None})
        last_end = m.end()
    return blocks


def check_lesson(lid: str, body: str, lang: str, verbose: bool = False) -> tuple[int, list[str]]:
    """Runs the blocks of one lesson. Returns (blocks run, failures)."""
    with lesson_environment(lid):
        return _check_lesson(lid, body, lang, verbose)


def _check_lesson(lid: str, body: str, lang: str, verbose: bool = False) -> tuple[int, list[str]]:
    failures: list[str] = []
    ns: dict = {"__name__": "__lesson__"}
    state: dict = {}
    sys.modules["turtle"] = _turtle_module(state)
    pyplot = _pyplot_module(state)
    package = types.ModuleType("matplotlib")
    package.pyplot = pyplot
    sys.modules["matplotlib"], sys.modules["matplotlib.pyplot"] = package, pyplot
    blocks = split_blocks(body)
    cases = CASES.get(lid, {})
    for i, b in enumerate(blocks):
        case = cases.get(i, {})
        where = f"{lang}/{lid} block {i}"
        state.clear()
        stdin = _pick(case.get("stdin", []), lang)
        code = b["code"]
        if "seed" in case:
            random.seed(case["seed"])
        out, err = _run(code, ns, stdin)
        shown = out + (err + "\n" if err and err != "_TooMuchOutput" else "")
        if case.get("infinite"):
            if err != "_TooMuchOutput":
                failures.append(f"{where}: meant to loop forever, but stopped ({err or 'no error'})")
            continue
        if err == "_TooMuchOutput":
            failures.append(f"{where}: does not stop")
            continue
        expected_error = case.get("error")
        if expected_error:
            if not err or not err.startswith(expected_error):
                failures.append(f"{where}: expected {expected_error}, got {err or 'no error'}")
        elif err and b["output"] is None:
            failures.append(f"{where}: {err}")
        if b["output"] is not None and shown.rstrip("\n") != b["output"].rstrip("\n"):
            failures.append(f"{where}: prints\n{shown.rstrip()}\n  but the lesson shows\n{b['output'].rstrip()}")
        if "expect" in case and out.rstrip("\n") != _pick(case["expect"], lang):
            failures.append(f"{where}: prints {out.rstrip()!r}, the text says {_pick(case['expect'], lang)!r}")
        if "lines" in case and len(out.splitlines()) != case["lines"]:
            failures.append(f"{where}: prints {len(out.splitlines())} lines, the text says {case['lines']}")
        if "turtle" in case:
            t = case["turtle"]
            segs = state.get("segments", [])
            pen = state.get("pen")
            if not state.get("done"):
                failures.append(f"{where}: turtle script without turtle.done()")
            if "segments" in t and len(segs) != t["segments"]:
                failures.append(f"{where}: draws {len(segs)} lines, expected {t['segments']}")
            if t.get("closed") and pen and (abs(pen.x) > 1e-6 or abs(pen.y) > 1e-6):
                failures.append(f"{where}: the figure does not close ({pen.x:.1f}, {pen.y:.1f})")
            if "colors" in t and [s["color"] for s in segs][: len(t["colors"])] != t["colors"]:
                failures.append(f"{where}: colors {[s['color'] for s in segs]}, expected {t['colors']}")
            if "lengths" in t and [s["length"] for s in segs] != t["lengths"]:
                failures.append(f"{where}: lengths {[s['length'] for s in segs]}, expected {t['lengths']}")
        if "plot" in case:
            failures.extend(_check_plot(where, case["plot"], state))
        elif "plt." in code and not err:
            failures.append(f"{where}: a plotting block without a `plot` entry in CASES")
        if "variant" in case:
            old, new = case["variant"]
            if old not in code:
                failures.append(f"{where}: variant needs {old!r} in the block")
            else:
                vout, verr = _run(code.replace(old, new), dict(ns), stdin)
                want = _pick(case["variant_expect"], lang)
                if verr or vout.rstrip("\n") != want:
                    failures.append(f"{where}: with {new!r} prints {vout.rstrip()!r}, the text says {want!r}")
        if verbose:
            print(f"  {where}: ok" if not any(f.startswith(where + ":") for f in failures) else f"  {where}: FAIL")
    for claim_lang, code, want in INLINE.get(lid, []):
        if claim_lang not in ("*", lang):
            continue
        got = _eval_inline(code, dict(ns))
        if got != want:
            failures.append(f"{lang}/{lid} inline {code!r}: gives {got}, the text says {want}")
    for name in ("turtle", "matplotlib", "matplotlib.pyplot"):
        sys.modules.pop(name, None)
    return len(blocks), failures


def tags(body: str) -> list[str]:
    return _TAG.findall(body)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--lang", default="en")
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args(argv)

    nl = lessons("nl")
    tr = lessons(args.lang)
    failures: list[str] = []
    runs = {"nl": 0, args.lang: 0}
    inline = {"nl": 0, args.lang: 0}
    skipped: list[str] = []
    for lid in sorted(set(nl) | set(tr)):
        if lid not in tr:
            failures.append(f"{lid}: no {args.lang} file")
            continue
        if lid not in nl:
            failures.append(f"{lid}: {args.lang} file without a Dutch lesson")
            continue
        if tr[lid]["lang"] != args.lang:
            failures.append(f"{lid}: <html lang={tr[lid]['lang']!r}>")
        if tags(nl[lid]["body"]) != tags(tr[lid]["body"]):
            a, b = tags(nl[lid]["body"]), tags(tr[lid]["body"])
            at = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
            failures.append(f"{lid}: HTML structure differs at tag {at}: nl {a[at:at+3]} vs {args.lang} {b[at:at+3]}")
        if needs_numpy(nl[lid]["body"]) and not has_numpy():
            skipped.append(lid)
            continue
        for lang, body in (("nl", nl[lid]["body"]), (args.lang, tr[lid]["body"])):
            n, f = check_lesson(lid, body, lang, args.verbose)
            runs[lang] += n
            inline[lang] += sum(1 for c, _, _ in INLINE.get(lid, []) if c in ("*", lang))
            failures.extend(f)
    print(
        f"{len(tr)} {args.lang} lessons: structure checked against nl; code blocks run: "
        f"{runs[args.lang]} {args.lang} + {runs['nl']} nl; inline claims: "
        f"{inline[args.lang]} {args.lang} + {inline['nl']} nl"
    )
    for lid in skipped:
        print(f"SKIPPED {lid}: its code needs numpy and pandas, which this Python does not have (structure was checked)")
    for f in failures:
        print("FAIL", f)
    print("all pass" if not failures else f"{len(failures)} failures")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
