"""Cartoon SVG illustrations for the Blueprint component reference.

Each ``draw_<type>()`` returns ``(svg, caption)`` for one component. The
pictures are explanatory sketches, not renders of the headset runtime; they
mirror the matching example in ``examples/<type>.py``. Output is
deterministic so ``generate_blueprint_docs.py --check`` can detect drift.
"""

from __future__ import annotations

import math
from xml.sax.saxutils import escape

W, H = 480, 300
INK = "#27324a"
SKY_TOP, SKY_BOTTOM = "#f3f7ff", "#dfe9fb"
FLOOR = "#cfdcf1"
WHITE = "#ffffff"
BLUE = "#3b82f6"
CYAN = "#22c3ee"
ORANGE = "#f59e0b"
GREEN = "#22c55e"
RED = "#ef4444"
GREY = "#94a3b8"
PURPLE = "#8b5cf6"
SKIN = "#f9d4b4"
MUTED = "#64748b"
SANS = "ui-sans-serif, system-ui, -apple-system, 'Segoe UI', sans-serif"
MONO = "ui-monospace, SFMono-Regular, Menlo, monospace"


# --------------------------------------------------------------------------- primitives


def _f(value: float) -> str:
    text = f"{value:.1f}"
    return text[:-2] if text.endswith(".0") else text


def text(x, y, content, size=13, fill=INK, weight="normal", anchor="middle", mono=False, extra=""):
    family = MONO if mono else SANS
    return (f'<text x="{_f(x)}" y="{_f(y)}" font-family="{family}" font-size="{size}" '
            f'font-weight="{weight}" fill="{fill}" text-anchor="{anchor}"{extra}>{escape(content)}</text>')


def tag(x, y, content, color=BLUE, point=None, mono=True, size=12):
    """Rounded annotation pill; optional dashed leader line to ``point``."""
    width = len(content) * (size * 0.61 if mono else size * 0.56) + 16
    height = size + 10
    parts = []
    if point is not None:
        parts.append(f'<path d="M{_f(point[0])} {_f(point[1])} L{_f(x)} {_f(y)}" stroke="{color}" '
                     'stroke-width="1.6" stroke-dasharray="4 3" fill="none"/>')
        parts.append(f'<circle cx="{_f(point[0])}" cy="{_f(point[1])}" r="3" fill="{color}"/>')
    parts.append(f'<rect x="{_f(x - width / 2)}" y="{_f(y - height / 2)}" width="{_f(width)}" '
                 f'height="{height}" rx="{height / 2:.0f}" fill="{WHITE}" stroke="{color}" stroke-width="1.6"/>')
    parts.append(text(x, y + size * 0.36, content, size=size, fill=color, mono=mono))
    return "".join(parts)


def svg(body: str, title: str, defs: str = "", floor: bool = True) -> str:
    ground = (f'<path d="M0 188 H{W} V{H - 18} Q{W} {H} {W - 18} {H} H18 Q0 {H} 0 {H - 18} Z" '
              f'fill="{FLOOR}"/>') if floor else ""
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" '
        f'role="img" aria-label="{escape(title)}">\n'
        f"<title>{escape(title)}</title>\n"
        '<defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0" stop-color="{SKY_TOP}"/><stop offset="1" stop-color="{SKY_BOTTOM}"/>'
        f"</linearGradient>{defs}</defs>\n"
        f'<rect width="{W}" height="{H}" rx="18" fill="url(#sky)"/>\n'
        f"{ground}\n{body}\n"
        f'<rect x="1" y="1" width="{W - 2}" height="{H - 2}" rx="17" fill="none" stroke="#c7d3e8" stroke-width="2"/>\n'
        "</svg>\n"
    )


def shadow(x, y, rx, ry=None, opacity=0.18):
    return (f'<ellipse cx="{_f(x)}" cy="{_f(y)}" rx="{_f(rx)}" ry="{_f(ry or rx * 0.22)}" '
            f'fill="{INK}" opacity="{opacity}"/>')


def robot(x, y, s=1.0, eye=CYAN, joints=False, stride=0.0):
    """Cartoon humanoid, feet at (x, y). ``stride`` tilts the legs (walking)."""
    j = ""
    if joints:
        for jx, jy in ((-31, -76), (31, -76), (-10, -40), (10, -40), (-10, -20), (10, -20)):
            j += f'<circle cx="{jx}" cy="{jy}" r="5" fill="{ORANGE}" stroke="{INK}" stroke-width="2"/>'
    legs = (
        f'<rect x="-16" y="-40" width="12" height="40" rx="6" fill="{WHITE}" stroke="{INK}" stroke-width="2.5" '
        f'transform="rotate({_f(stride)} -10 -40)"/>'
        f'<rect x="4" y="-40" width="12" height="40" rx="6" fill="{WHITE}" stroke="{INK}" stroke-width="2.5" '
        f'transform="rotate({_f(-stride)} 10 -40)"/>'
    )
    return (
        f'<g transform="translate({_f(x)} {_f(y)}) scale({s})">'
        f"{shadow(0, 2, 34, 7)}{legs}"
        f'<rect x="-37" y="-80" width="11" height="38" rx="5.5" fill="{WHITE}" stroke="{INK}" stroke-width="2.5" '
        f'transform="rotate({_f(stride * 0.8)} -31 -78)"/>'
        f'<rect x="26" y="-80" width="11" height="38" rx="5.5" fill="{WHITE}" stroke="{INK}" stroke-width="2.5" '
        f'transform="rotate({_f(-stride * 0.8)} 31 -78)"/>'
        f'<rect x="-25" y="-84" width="50" height="48" rx="13" fill="{WHITE}" stroke="{INK}" stroke-width="2.5"/>'
        f'<circle cx="0" cy="-62" r="6" fill="{BLUE}" stroke="{INK}" stroke-width="2"/>'
        f'<rect x="-4" y="-91" width="8" height="8" fill="{INK}"/>'
        f'<rect x="-23" y="-122" width="46" height="33" rx="13" fill="{WHITE}" stroke="{INK}" stroke-width="2.5"/>'
        f'<rect x="-16" y="-114" width="32" height="15" rx="7.5" fill="{INK}"/>'
        f'<circle cx="-7" cy="-106.5" r="3.4" fill="{eye}"/><circle cx="7" cy="-106.5" r="3.4" fill="{eye}"/>'
        f'<line x1="0" y1="-122" x2="0" y2="-131" stroke="{INK}" stroke-width="2.5"/>'
        f'<circle cx="0" cy="-134" r="4" fill="{ORANGE}" stroke="{INK}" stroke-width="2"/>'
        f"{j}</g>"
    )


def controller(x, y, s=1.0, rotate=0.0, trigger=None, lamp=None):
    """Cartoon VR controller: tracking ring on top of a grip, centred at the ring."""
    trig = ""
    if trigger:
        trig = f'<rect x="8" y="10" width="11" height="17" rx="5" fill="{trigger}" stroke="{INK}" stroke-width="2"/>'
    light = ""
    if lamp:
        light = (f'<circle cx="0" cy="-30" r="8" fill="{lamp}" stroke="{INK}" stroke-width="2"/>'
                 f'<circle cx="-2.5" cy="-32.5" r="2.5" fill="{WHITE}" opacity="0.8"/>')
    return (
        f'<g transform="translate({_f(x)} {_f(y)}) rotate({_f(rotate)}) scale({s})">'
        f"{trig}"
        f'<rect x="-10" y="4" width="20" height="54" rx="10" fill="#e2e8f0" stroke="{INK}" stroke-width="2.5"/>'
        f'<circle cx="0" cy="-2" r="19" fill="none" stroke="{INK}" stroke-width="10"/>'
        f'<circle cx="0" cy="-2" r="19" fill="none" stroke="#cbd5e1" stroke-width="5"/>'
        f'<circle cx="0" cy="12" r="9" fill="#f8fafc" stroke="{INK}" stroke-width="2.2"/>'
        f'<circle cx="0" cy="12" r="3.5" fill="{INK}"/>'
        f"{light}</g>"
    )


FINGERS = ((-21, 42), (-9, 50), (3, 48), (15, 38))  # (x, length) of index..little


def hand(x, y, s=1.0, rotate=0.0, tips=None):
    """Open cartoon palm (viewer-facing). ``tips`` draws a circle per fingertip."""
    parts = [f'<g transform="translate({_f(x)} {_f(y)}) rotate({_f(rotate)}) scale({s})">']
    for fx, length in FINGERS:
        parts.append(f'<rect x="{fx}" y="{-8 - length}" width="11" height="{length + 12}" rx="5.5" '
                     f'fill="{SKIN}" stroke="{INK}" stroke-width="2.4"/>')
    parts.append(f'<rect x="-44" y="-4" width="12" height="34" rx="6" fill="{SKIN}" stroke="{INK}" '
                 'stroke-width="2.4" transform="rotate(-38 -34 26)"/>')
    parts.append(f'<rect x="-24" y="-10" width="52" height="52" rx="18" fill="{SKIN}" stroke="{INK}" stroke-width="2.4"/>')
    parts.append(f'<path d="M-10 10 Q2 20 16 12" stroke="#e7b893" stroke-width="2" fill="none"/>')
    if tips:
        positions = [(-47, 0)] + [(fx + 5.5, -2 - length) for fx, length in FINGERS]
        for (tx, ty), tip in zip(positions, tips):
            parts.append(tip(tx, ty))
    parts.append("</g>")
    return "".join(parts)


def pointing_hand(x, y, s=1.0, rotate=0.0):
    """Index finger pointing up-left, tip at (x, y)."""
    return (
        f'<g transform="translate({_f(x)} {_f(y)}) rotate({_f(rotate)}) scale({s})">'
        f'<rect x="-5.5" y="0" width="11" height="40" rx="5.5" fill="{SKIN}" stroke="{INK}" stroke-width="2.4"/>'
        f'<rect x="-14" y="30" width="36" height="34" rx="13" fill="{SKIN}" stroke="{INK}" stroke-width="2.4"/>'
        f'<path d="M4 38 H18 M4 46 H18" stroke="#e7b893" stroke-width="2"/>'
        "</g>"
    )


def operator(x, y, s=1.0):
    """Back of the operator's head wearing a headset; (x, y) is the chin line."""
    return (
        f'<g transform="translate({_f(x)} {_f(y)}) scale({s})">'
        f'<path d="M-58 60 Q-56 16 0 14 Q56 16 58 60 Z" fill="#5b6b8c" stroke="{INK}" stroke-width="2.5"/>'
        f'<circle cx="0" cy="-16" r="30" fill="#4a3b33" stroke="{INK}" stroke-width="2.5"/>'
        f'<rect x="-34" y="-26" width="68" height="16" rx="8" fill="{INK}"/>'
        f'<rect x="-31" y="-23" width="10" height="10" rx="3" fill="{BLUE}"/>'
        f'<rect x="21" y="-23" width="10" height="10" rx="3" fill="{BLUE}"/>'
        "</g>"
    )


def panel(x, y, w, h, title=None, fill=WHITE, stroke=INK):
    parts = [f'<rect x="{_f(x + 4)}" y="{_f(y + 6)}" width="{_f(w)}" height="{_f(h)}" rx="14" fill="{INK}" opacity="0.12"/>',
             f'<rect x="{_f(x)}" y="{_f(y)}" width="{_f(w)}" height="{_f(h)}" rx="14" fill="{fill}" '
             f'fill-opacity="0.96" stroke="{stroke}" stroke-width="2.5"/>']
    if title:
        parts.append(text(x + 16, y + 24, title, size=14, weight="700", anchor="start"))
        parts.append(f'<line x1="{_f(x + 12)}" y1="{_f(y + 34)}" x2="{_f(x + w - 12)}" y2="{_f(y + 34)}" '
                     'stroke="#dbe3ef" stroke-width="2"/>')
    return "".join(parts)


def button(x, y, w, label, fill=BLUE, fg=WHITE, h=24):
    return (f'<rect x="{_f(x)}" y="{_f(y)}" width="{_f(w)}" height="{h}" rx="{h / 2:.0f}" fill="{fill}" '
            f'stroke="{INK}" stroke-width="2"/>' + text(x + w / 2, y + h / 2 + 4.5, label, size=12, fill=fg, weight="700"))


def menu_row(x, y, w, title, action, *, fill=BLUE, fg=WHITE, dim=False, highlight=False):
    parts = []
    if highlight:
        parts.append(f'<rect x="{_f(x - 6)}" y="{_f(y - 6)}" width="{_f(w + 12)}" height="36" rx="10" '
                     f'fill="#e0ecff" stroke="{BLUE}" stroke-width="2"/>')
    parts.append(text(x + 4, y + 16, title, size=13, fill=GREY if dim else INK, weight="600", anchor="start"))
    parts.append(button(x + w - 96, y, 96, action, fill=fill, fg=fg))
    return "".join(parts)


def perspective_floor_grid(x_far=(120, 360), y_far=172, x_near=(-10, 490), y_near=292, cols=12, rows=9,
                           major_every=4, minor="#8fa3ba", major="#4f7fb8"):
    lines = []
    for i in range(cols + 1):
        t = i / cols
        xf = x_far[0] + (x_far[1] - x_far[0]) * t
        xn = x_near[0] + (x_near[1] - x_near[0]) * t
        color, width = (major, 2.2) if i % major_every == 0 else (minor, 1.2)
        lines.append(f'<line x1="{_f(xf)}" y1="{y_far}" x2="{_f(xn)}" y2="{y_near}" stroke="{color}" stroke-width="{width}"/>')
    for j in range(rows + 1):
        t = (j / rows) ** 1.7
        y = y_far + (y_near - y_far) * t
        xl = x_far[0] + (x_near[0] - x_far[0]) * t
        xr = x_far[1] + (x_near[1] - x_far[1]) * t
        color, width = (major, 2.2) if j % major_every == 0 else (minor, 1.2)
        lines.append(f'<line x1="{_f(xl)}" y1="{_f(y)}" x2="{_f(xr)}" y2="{_f(y)}" stroke="{color}" stroke-width="{width}"/>')
    return "".join(lines)


def rng(seed: int):
    state = seed

    def next_value() -> float:
        nonlocal state
        state = (1103515245 * state + 12345) % (2 ** 31)
        return state / 2 ** 31

    return next_value


def sun(x, y, r, fill, rays=8):
    parts = []
    for i in range(rays):
        a = 2 * math.pi * i / rays
        parts.append(f'<line x1="{_f(x + math.cos(a) * (r + 5))}" y1="{_f(y + math.sin(a) * (r + 5))}" '
                     f'x2="{_f(x + math.cos(a) * (r + 13))}" y2="{_f(y + math.sin(a) * (r + 13))}" '
                     f'stroke="{INK}" stroke-width="2.5" stroke-linecap="round"/>')
    parts.append(f'<circle cx="{_f(x)}" cy="{_f(y)}" r="{r}" fill="{fill}" stroke="{INK}" stroke-width="2.5"/>')
    return "".join(parts)


def arrow(x1, y1, x2, y2, color=INK, width=2.5, head=9):
    a = math.atan2(y2 - y1, x2 - x1)
    p1 = (x2 - head * math.cos(a - 0.45), y2 - head * math.sin(a - 0.45))
    p2 = (x2 - head * math.cos(a + 0.45), y2 - head * math.sin(a + 0.45))
    return (f'<line x1="{_f(x1)}" y1="{_f(y1)}" x2="{_f(x2 - head * 0.6 * math.cos(a))}" '
            f'y2="{_f(y2 - head * 0.6 * math.sin(a))}" stroke="{color}" stroke-width="{width}" stroke-linecap="round"/>'
            f'<path d="M{_f(x2)} {_f(y2)} L{_f(p1[0])} {_f(p1[1])} L{_f(p2[0])} {_f(p2[1])} Z" fill="{color}"/>')


def vibration(x, y, flip=False):
    sign = -1 if flip else 1
    return "".join(
        f'<path d="M{_f(x + sign * d)} {_f(y - 10 - d * 0.3)} q{_f(sign * 5)} {_f(10 + d * 0.3)} 0 {_f(20 + d * 0.6)}" '
        f'stroke="{ORANGE}" stroke-width="2.5" fill="none" stroke-linecap="round"/>'
        for d in (0, 8)
    )


# --------------------------------------------------------------------------- scenes


def draw_ground_grid():
    defs = ('<radialGradient id="fade" cx="0.5" cy="0.35" r="0.7"><stop offset="0.55" stop-color="#fff"/>'
            '<stop offset="1" stop-color="#000"/></radialGradient><mask id="edge">'
            f'<rect width="{W}" height="{H}" fill="url(#fade)"/></mask>')
    body = (
        f'<g mask="url(#edge)">{perspective_floor_grid()}</g>'
        + robot(240, 252, 0.85)
        + tag(96, 118, "spacing 0.5 m", point=(203, 204))
        + tag(380, 118, "major_every 4", color=PURPLE, point=(320, 177))
        + f'<path d="M30 283 H450" stroke="{INK}" stroke-width="2" marker-start="none"/>'
        + arrow(240, 283, 450, 283, width=2, head=8) + arrow(240, 283, 30, 283, width=2, head=8)
        + f'<rect x="200" y="272" width="80" height="22" rx="11" fill="{WHITE}" stroke="{INK}" stroke-width="1.6"/>'
        + text(240, 287, "size 6 m", size=12, mono=True)
        + text(240, 40, "Transparent floor grid under the robot", size=16, weight="700")
        + text(240, 62, "fades at the edges · no collider", size=12, fill=MUTED)
    )
    return svg(body, "ground_grid: floor grid", defs), "A metre-scaled floor grid that stays put while the robot walks."


def draw_model_lighting():
    defs = (f'<linearGradient id="warm" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fde68a" stop-opacity="0.75"/>'
            f'<stop offset="1" stop-color="#fde68a" stop-opacity="0"/></linearGradient>'
            f'<linearGradient id="cool" x1="1" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#bfdbfe" stop-opacity="0.8"/>'
            f'<stop offset="1" stop-color="#bfdbfe" stop-opacity="0"/></linearGradient>')
    body = (
        '<path d="M92 76 L205 128 L230 250 L150 262 Z" fill="url(#warm)"/>'
        '<path d="M392 94 L290 132 L262 250 L330 256 Z" fill="url(#cool)"/>'
        + robot(242, 262, 1.3)
        + sun(84, 72, 22, "#fde68a") + sun(398, 92, 15, "#bfdbfe", rays=6)
        + tag(90, 128, "key 1.6 · #fff4e8", color=ORANGE)
        + tag(392, 140, "fill 0.6 · #d7e7ff", color=BLUE)
        + tag(240, 30, "no shadows · lights robot_model only", color=INK, mono=False)
    )
    return svg(body, "model_lighting: key and fill lights", defs), "A warm key light and a cool fill light, used only for robot models."


def draw_robot_model():
    body = (
        panel(26, 88, 118, 96)
        + text(85, 112, "robot host", size=13, weight="700")
        + f'<rect x="54" y="124" width="62" height="40" rx="6" fill="#e0ecff" stroke="{INK}" stroke-width="2"/>'
        + f'<path d="M66 132 h26 l10 10 v16 h-36 Z" fill="{WHITE}" stroke="{INK}" stroke-width="2"/>'
        + text(84, 154, "GLB", size=11, weight="700", fill=BLUE)
        + f'<path d="M150 136 C200 120 220 118 262 124" stroke="{BLUE}" stroke-width="3" fill="none" stroke-dasharray="7 5"/>'
        + arrow(250, 122, 266, 125, color=BLUE)
        + text(205, 108, "download once", size=12, fill=BLUE, weight="600")
        + robot(330, 266, 1.3, joints=True, stride=10)
        + tag(142, 230, "robot.q  [0.35, -0.7, 0.35] rad", color=ORANGE, point=(317, 240))
        + tag(142, 264, "robot.base  x y z qx qy qz qw", color=PURPLE, point=(302, 266))
        + tag(240, 30, "/blueprint-assets/<sha256>.glb", color=INK)
    )
    return svg(body, "robot_model: host-served robot mesh"), "The headset downloads the robot mesh once, then animates it from joint state."


def draw_label():
    body = (
        robot(150, 262, 1.1)
        + f'<path d="M150 104 L150 118" stroke="{INK}" stroke-width="2" stroke-dasharray="3 3"/>'
        + text(140, 96, "Battery 87%", size=26, weight="800", fill=WHITE,
               extra=f' stroke="{INK}" stroke-width="7" paint-order="stroke" stroke-linejoin="round"')
        + tag(362, 60, "text ← robot.battery_text", point=(230, 84))
        + tag(362, 140, "font_size 40 · color #fff", color=PURPLE)
        + panel(292, 186, 164, 78)
        + text(374, 210, "anchor options", size=12, weight="700")
        + text(374, 232, "world · head", size=12, fill=MUTED, mono=True)
        + text(374, 250, "controllers · palms", size=12, fill=MUTED, mono=True)
    )
    return svg(body, "label: floating text"), "Outlined text that can float in the world or follow your head, a controller or a palm."


def draw_status_lamp():
    pulse = "".join(
        f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="{c}" stroke-width="2" opacity="{o}"/>'
        for cx, cy, c in ((340, 176, ORANGE), (340, 236, BLUE)) for r, o in ((14, 0.55), (20, 0.3))
    )
    rows = "".join(
        f'<circle cx="340" cy="{y}" r="9" fill="{c}" stroke="{INK}" stroke-width="2"/>'
        + text(362, y + 4.5, label, size=13, anchor="start", mono=True)
        for y, c, label in ((116, GREEN, "active"), (146, GREY, "inactive"), (176, ORANGE, "warning"),
                            (206, RED, "error"), (236, BLUE, "connecting"))
    )
    body = (
        controller(140, 170, 1.9, rotate=-12, lamp=GREEN)
        + f'<rect x="146" y="68" width="116" height="30" rx="15" fill="{INK}"/>'
        + text(204, 88, "Robot · Ready", size=12, fill=WHITE, weight="700")
        + tag(142, 262, "state ← robot.status", color=GREEN)
        + panel(312, 80, 150, 180)
        + text(387, 102, "state → colour", size=12, weight="700")
        + rows + pulse
        + text(387, 280, "rings = pulse_states", size=11, fill=MUTED)
    )
    return svg(body, "status_lamp: coloured status dot", floor=False), "A coloured dot on the controller shows the robot's state; some states pulse."


def draw_path():
    pts = [(120, 262), (170, 238), (250, 216), (300, 200), (352, 184)]
    d = "M" + " L".join(f"{x} {y}" for x, y in pts)
    body = (
        perspective_floor_grid(minor="#bfcde0", major="#bfcde0")
        + f'<path d="{d}" stroke="{INK}" stroke-width="16" fill="none" stroke-linecap="round" stroke-linejoin="round"/>'
        + f'<path d="{d}" stroke="#33ccff" stroke-width="11" fill="none" stroke-linecap="round" stroke-linejoin="round"/>'
        + f'<path d="{d}" stroke="#bff1ff" stroke-width="3" fill="none" stroke-linecap="round" transform="translate(0 -3)"/>'
        + "".join(f'<circle cx="{x}" cy="{y}" r="4" fill="{WHITE}" stroke="{INK}" stroke-width="2"/>' for x, y in pts[1:-1])
        + robot(96, 282, 0.62)
        + f'<line x1="356" y1="186" x2="356" y2="132" stroke="{INK}" stroke-width="3"/>'
        + f'<path d="M356 132 L392 142 L356 154 Z" fill="{RED}" stroke="{INK}" stroke-width="2.2"/>'
        + tag(210, 150, "nav.route  [x0,y0,z0, x1,y1,z1, …]", point=(250, 216))
        + tag(410, 230, "width 0.08 m", color=PURPLE, point=(300, 204))
        + text(240, 40, "Planned route drawn on the floor", size=16, weight="700")
    )
    return svg(body, "path: route polyline"), "A route drawn as a tube on the floor, updated from a list of points."


def draw_marker():
    rings = "".join(
        f'<ellipse cx="150" cy="238" rx="{rx}" ry="{rx * 0.3:.1f}" fill="none" stroke="{RED}" stroke-width="2.5" opacity="{o}"/>'
        for rx, o in ((26, 0.8), (40, 0.45), (54, 0.2))
    )
    pin = (f'<path d="M150 236 C128 196 118 186 118 164 A32 32 0 1 1 182 164 C182 186 172 196 150 236 Z" '
           f'fill="{RED}" stroke="{INK}" stroke-width="2.5"/><circle cx="150" cy="163" r="12" fill="{WHITE}" stroke="{INK}" stroke-width="2"/>')
    small = (
        shadow(300, 246, 16) + f'<circle cx="300" cy="222" r="15" fill="{ORANGE}" stroke="{INK}" stroke-width="2.5"/>'
        '<circle cx="295" cy="217" r="4" fill="#fff" opacity="0.8"/>'
        + f'<ellipse cx="350" cy="240" rx="18" ry="6" fill="none" stroke="{INK}" stroke-width="7"/>'
        f'<ellipse cx="350" cy="240" rx="18" ry="6" fill="none" stroke="{CYAN}" stroke-width="4"/>'
        + f'<path d="M388 246 L402 246 L402 228 L410 228 L395 212 L380 228 L388 228 Z" fill="{GREEN}" stroke="{INK}" '
        'stroke-width="2.2" transform="skewX(-20) translate(86 0)"/>'
        + f'<path d="M444 244 C436 230 432 226 432 218 A12 12 0 1 1 456 218 C456 226 452 230 444 244 Z" fill="{PURPLE}" '
        f'stroke="{INK}" stroke-width="2.2"/>'
        + "".join(text(x, 272, n, size=12, mono=True) for x, n in ((300, "sphere"), (350, "ring"), (398, "arrow"), (444, "pin")))
    )
    body = (
        rings + pin
        + text(150, 110, "Goal A", size=22, weight="800", fill=WHITE,
               extra=f' stroke="{INK}" stroke-width="6" paint-order="stroke"')
        + tag(150, 280, "position ← nav.goal · pulse", color=RED)
        + panel(276, 190, 190, 96, fill="#f8fafc")
        + small
        + text(371, 208, "shape", size=12, weight="700")
        + text(240, 40, "Goal and waypoint markers", size=16, weight="700")
    )
    return svg(body, "marker: goal marker"), "A pin, sphere, ring or arrow marks a goal; its position can move with state."


def draw_menu_item():
    body = (
        panel(20, 50, 250, 206, title="Menu")
        + text(36, 104, "Connection", size=13, weight="600", anchor="start")
        + text(254, 104, "● Connected", size=12, fill=GREEN, weight="700", anchor="end")
        + text(36, 132, "Recenter view", size=13, weight="600", anchor="start")
        + f'<line x1="32" y1="148" x2="258" y2="148" stroke="#dbe3ef" stroke-width="2"/>'
        + text(36, 166, "ROBOT", size=10, fill=MUTED, weight="700", anchor="start")
        + menu_row(36, 178, 218, "Gripper", "Enable", highlight=True)
        + menu_row(36, 218, 218, "Lights", "Unavailable", fill="#e2e8f0", fg=GREY, dim=True)
        + f'<path d="M424 272 L240 196" stroke="{CYAN}" stroke-width="4" stroke-linecap="round" opacity="0.85"/>'
        + f'<circle cx="240" cy="196" r="5" fill="{CYAN}" stroke="{INK}" stroke-width="2"/>'
        + controller(430, 262, 0.9, rotate=-60)
        + tag(372, 70, "system rows (local)", color=MUTED, point=(262, 100), mono=False)
        + tag(372, 150, "value=False → \"Enable\"", point=(262, 186))
        + tag(372, 226, "available=False", color=GREY, point=(262, 230))
    )
    return svg(body, "menu_item: row in the system menu", floor=False), "Adds a toggle row to the headset's own menu; clicking it sends an event to the host."


def draw_text_input():
    keys = []
    rows = ["1234567890", "qwertyuiop", "asdfghjkl.", "zxcvbnm-_:"]
    for r, row in enumerate(rows):
        for c, ch in enumerate(row):
            x, y = 232 + c * 22, 112 + r * 22
            fill = "#dbeafe" if ch == "w" else WHITE
            keys.append(f'<rect x="{x}" y="{y}" width="19" height="18" rx="4" fill="{fill}" stroke="{INK}" stroke-width="1.4"/>'
                        + text(x + 9.5, y + 13, ch, size=10, weight="600"))
    for c, ch in enumerate(",?!"):
        x = 232 + c * 22
        keys.append(f'<rect x="{x}" y="200" width="19" height="18" rx="4" fill="{WHITE}" stroke="{INK}" stroke-width="1.4"/>'
                    + text(x + 9.5, 213, ch, size=10, weight="600"))
    keys.append(f'<rect x="298" y="200" width="151" height="18" rx="4" fill="{WHITE}" stroke="{INK}" stroke-width="1.4"/>'
                + text(373.5, 213, "space", size=10, fill=MUTED, weight="600"))
    body = (
        panel(14, 46, 174, 92, title="Menu")
        + text(28, 72 + 24, "ROBOT", size=10, fill=MUTED, weight="700", anchor="start")
        + menu_row(30, 104, 150, "Prompt", "Type a prompt", fill=WHITE, fg=MUTED, highlight=True)
        + arrow(192, 118, 214, 118, color=BLUE)
        + panel(218, 30, 246, 238, title="Prompt")
        + f'<rect x="232" y="74" width="218" height="28" rx="6" fill="{WHITE}" stroke="{BLUE}" stroke-width="2"/>'
        + text(240, 93, "walk forward two st", size=12, anchor="start", mono=True)
        + f'<line x1="348" y1="80" x2="348" y2="96" stroke="{BLUE}" stroke-width="2"/>'
        + "".join(keys)
        + button(232, 234, 104, "Cancel", fill=WHITE, fg=INK)
        + button(346, 234, 104, "Send", fill=GREEN)
        + tag(100, 176, "value ← prompt.text", color=GREEN, point=(150, 116))
        + tag(100, 212, "max_length=200", color=MUTED, point=(232, 88))
        + tag(341, 284, "Send → action prompt.submit", point=(398, 246))
    )
    return svg(body, "text_input: free-text row in the system menu", floor=False), "Adds a prompt row; the headset opens a keyboard editor and Send delivers the typed string to the host."


def draw_choice_dialog():
    body = (
        panel(50, 30, 380, 240, title="Recording stopped")
        + text(240, 108, "Choose the episode result", size=18, fill=INK)
        + button(64, 184, 112, "Success", fill=GREEN)
        + button(184, 184, 112, "Failure", fill=ORANGE)
        + button(304, 184, 112, "Discard", fill="#c63838")
        + tag(240, 300, "choice + request_id -> host", color=BLUE)
    )
    return svg(body, "choice_dialog: automatic result popup", floor=False), "Automatically offers three immediate choices, waits for host acknowledgement, and allows retry on error."


def draw_menu_select():
    body = (
        panel(16, 40, 190, 120, title="Menu")
        + text(28, 92, "ROBOT", size=10, fill=MUTED, weight="700", anchor="start")
        + menu_row(30, 104, 162, "Task", "Not set", highlight=True)
        + arrow(212, 120, 246, 120, color=BLUE)
        + panel(250, 24, 214, 236, title="Choose a task")
        + button(264, 74, 186, "Pick cup", fill="#e2e8f0", fg=INK)
        + button(264, 106, 186, "Open drawer", fill=BLUE)
        + button(264, 138, 186, "Wipe table", fill="#e2e8f0", fg=INK)
        + button(264, 222, 88, "Cancel", fill=WHITE, fg=INK)
        + button(362, 222, 88, "Confirm", fill=GREEN)
        + f'<path d="M420 292 L404 236" stroke="{CYAN}" stroke-width="4" stroke-linecap="round" opacity="0.85"/>'
        + f'<circle cx="404" cy="236" r="5" fill="{CYAN}" stroke="{INK}" stroke-width="2"/>'
        + tag(110, 214, "options ← task.options", point=(264, 118))
        + tag(110, 252, "value=\"Open drawer\"", color=GREEN, point=(362, 234))
    )
    return svg(body, "menu_select: choose one option from a dialog", floor=False), "Adds a row that opens a choose-one dialog; Confirm sends the chosen option to the host."


def draw_controller_menu():
    body = (
        panel(120, 38, 250, 170, title="Menu")
        + menu_row(136, 90, 218, "Arm power", "Lock", fill=ORANGE, highlight=True)
        + menu_row(136, 130, 218, "Arm power", "Reset", fill=WHITE, fg=INK)
        + text(144, 190, "Joint 3 warm (61 °C)", size=12, fill=MUTED, anchor="start")
        + controller(78, 238, 1.2, rotate=18)
        + f'<circle cx="92" cy="245" r="5" fill="{ORANGE}" stroke="{INK}" stroke-width="2"/>'
        + tag(80, 176, "hold Menu", color=ORANGE, mono=False)
        + f'<path d="M430 270 L316 146" stroke="{CYAN}" stroke-width="4" stroke-linecap="round" opacity="0.85"/>'
        + controller(436, 262, 0.9, rotate=-40)
        + tag(410, 64, "secondary_action", color=PURPLE, point=(356, 142))
        + tag(290, 244, "detail ← arm.detail", color=MUTED, point=(260, 190))
    )
    return svg(body, "controller_menu: rows from the controller menu", floor=False), "Legacy form: adds a main row and an optional secondary row to the system menu."


def draw_palm_menu():
    body = (
        hand(110, 222, 1.5, rotate=-8)
        + f'<path d="M126 140 L170 112" stroke="{INK}" stroke-width="2" stroke-dasharray="4 3"/>'
        + panel(160, 58, 220, 92, title="Teleop")
        + button(250, 106, 112, "Unlock", fill=GREEN)
        + text(178, 123, "locked", size=12, fill=MUTED, anchor="start")
        + pointing_hand(352, 124, 1.2, rotate=-40)
        + f'<circle cx="352" cy="124" r="9" fill="none" stroke="{CYAN}" stroke-width="3"/>'
        + tag(330, 250, "left palm + opposite index touch", mono=False)
        + tag(360, 36, "value ← teleop.unlocked", color=GREEN)
    )
    return svg(body, "palm_menu: row opened from the palm", floor=False), "Legacy form: open your palm and tap the row with the other hand's index finger."


def draw_input_binding():
    ring = 2 * math.pi * 30
    body = (
        controller(78, 132, 1.25, rotate=14, trigger=ORANGE) + controller(402, 132, 1.25, rotate=-14, trigger=ORANGE)
        + f'<circle cx="240" cy="110" r="30" fill="{WHITE}" stroke="#dbe3ef" stroke-width="9"/>'
        + f'<circle cx="240" cy="110" r="30" fill="none" stroke="{ORANGE}" stroke-width="9" stroke-linecap="round" '
        f'stroke-dasharray="{ring * 0.75:.1f} {ring:.1f}" transform="rotate(-90 240 110)"/>'
        + text(240, 115, "1.0 s", size=14, weight="800")
        + text(240, 58, "① hold both triggers", size=13, weight="700")
        + arrow(240, 148, 240, 184, color=INK)
        + panel(150, 190, 180, 64)
        + text(240, 214, "② host: robot.reset", size=13, weight="700")
        + text(240, 236, "request id \"req-7f3a\"", size=12, fill=MUTED, mono=True)
        + arrow(334, 222, 390, 196, color=GREEN)
        + tag(396, 258, "③ ack ✓ success", color=GREEN)
        + vibration(44, 190) + vibration(436, 190, flip=True)
        + text(60, 238, "buzz on success", size=11, fill=ORANGE, weight="700")
    )
    return svg(body, "input_binding: dual trigger hold", floor=False), "Hold both triggers for a confirmed action; the controllers buzz when the host acknowledges it."


def draw_fingertip_tactile():
    heat = (RED, "#f97316", "#facc15", CYAN, CYAN)
    sizes = (14, 11, 8, 0.8, 0.8)

    def make_tip(color, size, shear=False, near=False):
        def tip(x, y):
            parts = ""
            if near:
                parts += f'<circle cx="{x}" cy="{y}" r="8" fill="none" stroke="{CYAN}" stroke-width="2" stroke-dasharray="3 3"/>'
            if color:
                parts += (f'<circle cx="{x}" cy="{y}" r="{size + 4}" fill="{color}" opacity="0.3"/>'
                          f'<circle cx="{x}" cy="{y}" r="{size}" fill="{color}" stroke="{INK}" stroke-width="2"/>')
            if shear:
                parts += arrow(x, y, x + 20, y - 8, color=INK, width=2.2, head=6)
            return parts
        return tip

    tips = [make_tip(heat[i], sizes[i], shear=i < 2, near=i >= 3) for i in range(5)]
    legend = "".join(
        f'<rect x="{330 + i * 26}" y="118" width="26" height="14" fill="{c}" stroke="{INK}" stroke-width="1.2"/>'
        for i, c in enumerate(("#fde68a", "#facc15", "#f97316", RED))
    )
    body = (
        hand(170, 206, 1.7, rotate=-6, tips=tips)
        + panel(310, 76, 150, 170)
        + text(385, 104, "touch / load", size=12, weight="700") + legend
        + text(330, 148, "light", size=11, fill=MUTED, anchor="start") + text(434, 148, "strong", size=11, fill=MUTED, anchor="end")
        + arrow(330, 172, 360, 166, width=2.5, head=7) + text(370, 175, "shear", size=12, anchor="start")
        + f'<circle cx="344" cy="200" r="9" fill="none" stroke="{CYAN}" stroke-width="2" stroke-dasharray="3 3"/>'
        + text(362, 204, "proximity", size=12, anchor="start")
        + text(385, 232, "per fingertip ×5", size=11, fill=MUTED)
        + tag(160, 30, "sample ← tactile.seq (freshness)", color=PURPLE)
    )
    return svg(body, "fingertip_tactile: touch on your fingertips", floor=False), "A tiny point at rest grows into a clearly visible sphere with touch or host-mapped motor load; proximity alone stays small."


def draw_video_panel():
    body = (
        text(130, 30, "Video visible", size=15, weight="700")
        + text(380, 30, "Video hidden or absent", size=15, weight="700")
        + panel(30, 50, 205, 115)
        + '<rect x="40" y="60" width="185" height="95" rx="6" fill="#dbeafe"/>'
        + '<path d="M40 120 L225 120 L225 155 L40 155 Z" fill="#c08457"/>'
        + '<rect x="138" y="100" width="20" height="20" rx="4" fill="#ef4444"/>'
        + panel(30, 177, 205, 34)
        + text(132, 199, "RECORDING · REC 00:42", size=11, fill=RED, weight="700")
        + panel(30, 221, 205, 34)
        + text(132, 243, "Host control loop 72 Hz", size=11, fill=BLUE)
        + operator(305, 128, 0.85)
        + text(407, 128, "Clear operating view", size=12, fill=MUTED)
        + panel(285, 183, 170, 28)
        + text(370, 201, "RECORDING · REC 00:42", size=10, fill=RED, weight="700")
        + panel(296, 219, 148, 28)
        + text(370, 237, "Host control loop 72 Hz", size=10, fill=BLUE)
        + text(256, 202, "⇄", size=21, fill=INK)
        + tag(240, 283, "One live status display · no video required", color=RED)
    )
    return (
        svg(body, "video_panel: status remains visible without video", floor=False),
        "Content-sized read-only host status cards move below the main view when video is hidden or absent.",
    )


def draw_controller_help():
    rows = (("Trigger", "grab", 104), ("Stick", "move", 150), ("Grip", "clutch", 196))
    labels = "".join(
        f'<path d="M{sx} {sy} L292 {y - 4}" stroke="{MUTED}" stroke-width="1.6" fill="none"/>'
        + f'<circle cx="{sx}" cy="{sy}" r="3.5" fill="{BLUE}"/>'
        + text(300, y, name, size=13, weight="700", anchor="start") + text(360, y, desc, size=12, fill=MUTED, anchor="start")
        for (name, desc, y), (sx, sy) in zip(rows, ((219, 178), (194, 171), (185, 224)))
    )
    body = (
        panel(70, 40, 360, 210, title="Controller help")
        + controller(190, 150, 1.8, rotate=-10, trigger=ORANGE)
        + labels
        + text(250, 272, "content is built into the XR mode; Blueprint only shows or hides it", size=11, fill=MUTED)
    )
    return svg(body, "controller_help: built-in help panel", floor=False), "Shows or hides the XR mode's built-in controller help panel."


def draw_control_frame():
    def gizmo(x, y):
        return (arrow(x, y, x + 48, y + 8, color=RED, width=3.5) + arrow(x, y, x, y - 50, color=GREEN, width=3.5)
                + arrow(x, y, x - 30, y + 30, color=BLUE, width=3.5)
                + text(x + 58, y + 14, "X", size=12, fill=RED, weight="800") + text(x, y - 58, "Y", size=12, fill=GREEN, weight="800")
                + text(x - 38, y + 44, "Z", size=12, fill=BLUE, weight="800")
                + f'<circle cx="{x}" cy="{y}" r="5" fill="{WHITE}" stroke="{INK}" stroke-width="2"/>')
    body = (
        controller(130, 190, 1.3, rotate=10) + controller(350, 190, 1.3, rotate=-10)
        + gizmo(130, 150) + gizmo(350, 150)
        + text(200, 262, "left hand", size=12, fill=MUTED) + text(420, 262, "right hand", size=12, fill=MUTED)
        + text(240, 40, "Per-hand control frame gizmos", size=16, weight="700")
        + text(240, 62, "the axes the host maps your hand motion onto", size=12, fill=MUTED)
    )
    return svg(body, "control_frame: control axes on each hand", floor=False), "Draws the control axes on each hand so you can see how your motion is mapped."


def draw_operation_trajectory():
    pts = [(70 + i * 22, 220 - 60 * math.sin(i / 3.2) - i * 4) for i in range(14)]
    dots = "".join(
        f'<circle cx="{_f(x)}" cy="{_f(y)}" r="{_f(3 + i * 0.35)}" fill="{PURPLE}" opacity="{_f(0.15 + i * 0.06)}"/>'
        for i, (x, y) in enumerate(pts)
    )
    end = pts[-1]
    body = (
        dots
        + controller(end[0] + 22, end[1] - 4, 1.2, rotate=-20)
        + tag(150, 70, "recent end-effector path", color=PURPLE, mono=False)
        + tag(120, 262, "older points fade out", color=MUTED, mono=False, point=(92, 212))
    )
    return svg(body, "operation_trajectory: motion trail", floor=False), "Leaves a fading trail behind the tracked end-effector."


def draw_dense_map():
    rand = rng(7)
    world = []
    for _ in range(170):
        x = 20 + rand() * 200
        wall = rand()
        if wall < 0.35:
            y = 70 + rand() * 90
            x = 30 + rand() * 12 if rand() < 0.5 else 198 + rand() * 12
        elif wall < 0.55:
            y = 70 + rand() * 40
        else:
            y = 190 + rand() * 70
        color = (BLUE, CYAN, PURPLE, "#64748b")[int(rand() * 4)]
        world.append(f'<circle cx="{_f(x)}" cy="{_f(y)}" r="2.2" fill="{color}" opacity="0.8"/>')
    mini = []
    for _ in range(90):
        a = rand() * 2 * math.pi
        r = math.sqrt(rand())
        color = (BLUE, CYAN, PURPLE)[int(rand() * 3)]
        mini.append(f'<circle cx="{_f(360 + math.cos(a) * 52 * r)}" cy="{_f(214 + math.sin(a) * 15 * r)}" '
                    f'r="1.8" fill="{color}" opacity="0.85"/>')
    body = (
        f'<rect x="12" y="44" width="222" height="236" rx="14" fill="{WHITE}" opacity="0.5"/>'
        + "".join(world) + robot(120, 250, 0.5)
        + text(123, 34, "display = \"world\"", size=13, weight="700", mono=True)
        + f'<rect x="246" y="44" width="222" height="236" rx="14" fill="{WHITE}" opacity="0.5"/>'
        + text(357, 34, "display = \"minimap\"", size=13, weight="700", mono=True)
        + operator(330, 124, 0.7)
        + f'<ellipse cx="360" cy="214" rx="58" ry="18" fill="{WHITE}" stroke="{INK}" stroke-width="2"/>' + "".join(mini)
        + f'<path d="M340 150 L360 196" stroke="{MUTED}" stroke-width="1.6" stroke-dasharray="4 3"/>'
        + tag(410, 262, "scale 0.2", color=PURPLE)
        + tag(410, 160, "0.3 m below head", color=MUTED, mono=False)
    )
    return svg(body, "dense_map: point cloud map"), "The host's point-cloud map, either life-size around you or as a tabletop minimap."


def render_all() -> dict[str, tuple[str, str]]:
    return {name.removeprefix("draw_"): func() for name, func in globals().items()
            if name.startswith("draw_") and callable(func)}

def draw_controller_model():
    body = '<g opacity="0.4">' + controller(190, 130, 1.5) + controller(300, 130, 1.5) + '</g>'
    body += tag(240, 55, "historical pose + profile", point=(240, 115))
    body += text(240, 260, "Offline mesh · host decides resume")
    return svg(body, "controller_model pause ghosts"), "Independent translucent controller snapshots."


def draw_hand_model():
    body = '<g opacity="0.4">' + hand(185, 160, 1.4) + hand(320, 160, 1.4) + '</g>'
    body += tag(240, 52, "26 spatial joints × 7", point=(250, 120))
    body += text(240, 260, "Historical skin · no live tracker override")
    return svg(body, "hand_model pause ghosts"), "Skinned historical hands; each instance retains its own pose."


def draw_controller_haptic():
    body = controller(160, 135, 1.5) + controller(335, 135, 1.5)
    body += tag(150, 55, "left pulse: 0 → 1", color=BLUE)
    body += tag(340, 55, "right pulse: 0", color=MUTED)
    body += '<path d="M100 115 Q75 140 100 165 M85 100 Q45 140 85 180" stroke="#3b82f6" stroke-width="4" fill="none"/>'
    body += text(240, 245, "60 ms · 0.6 amplitude · no queue")
    body += text(240, 275, "First token is silent; sides are independent", size=12)
    return svg(body, "controller_haptic token feedback"), "Only a changed token pulses the tracked physical controller."


def draw_audio_cue():
    body = text(240, 50, "One pulse · one complete batch", size=20)
    for i, name in enumerate(["do", "re", "mi", "fa"]):
        x = 55 + i * 110
        body += f'<rect x="{x}" y="{155 - i * 20}" width="85" height="65" rx="8" fill="#3b82f6" opacity="0.8"/>'
        body += text(x + 42, 190 - i * 20, name, size=20)
    body += text(240, 250, "80 ms notes + 20 ms gaps = 380 ms")
    body += text(240, 280, "Replace / cancel · local mute wins · no backlog", size=12)
    return svg(body, "audio_cue bounded melody"), "Point-count progress selects a melody; body-part order is host-owned."

def draw_menu_action():
    def cell(x, y, label, fill, fg=WHITE, w=88, h=36, glow=False):
        ring = (f'<rect x="{_f(x - 4)}" y="{_f(y - 4)}" width="{_f(w + 8)}" height="{_f(h + 8)}" rx="12" '
                f'fill="none" stroke="{BLUE}" stroke-width="2.5" opacity="0.6"/>') if glow else ""
        return (ring + f'<rect x="{_f(x)}" y="{_f(y)}" width="{_f(w)}" height="{_f(h)}" rx="10" fill="{fill}" '
                f'stroke="{INK}" stroke-width="2"/>' + text(x + w / 2, y + h / 2 + 4.5, label, size=12, fill=fg, weight="700"))

    body = (
        panel(16, 34, 214, 236, title="Menu")
        + text(30, 86, "ROBOT", size=10, fill=MUTED, weight="700", anchor="start")
        + cell(30, 94, "STOP", RED, w=186, h=40)
        + cell(30, 144, "→ Teleop", "#334155")
        + cell(128, 144, "Success", BLUE)
        + cell(30, 188, "Failure", "#334155")
        + cell(128, 188, "Stop 03:12", "#334155", glow=True)
        + f'<line x1="28" y1="238" x2="218" y2="238" stroke="#dbe3ef" stroke-width="2"/>'
        + text(30, 256, "SYSTEM  ⚙  ⟳  ▣", size=10, fill=MUTED, weight="700", anchor="start")
        + pointing_hand(176, 222, 0.9, rotate=-25)
        + tag(358, 62, "style=\"danger\" · pinned", color=RED, point=(216, 112), mono=False)
        + tag(358, 110, "event value = intent", point=(218, 202), mono=False)
        + tag(358, 150, "highlight · bound text", color=BLUE, mono=False)
        + tag(358, 214, "ack_sequence == event.sequence", color=GREEN, size=11)
        + text(358, 246, "✓ accepted · ✗ rejected · … deferred", size=11, fill=MUTED)
    )
    return (svg(body, "menu_action: momentary buttons in the system menu", floor=False),
            "Momentary button rows (STOP, recording, labels) with intent-checked events and per-row acknowledgement.")


def draw_countdown():
    cx, cy, r = 240, 132, 54
    sweep = 2 * math.pi * (1800 / 3000)
    ex, ey = cx + r * math.sin(sweep), cy - r * math.cos(sweep)
    body = (
        operator(240, 268, 0.7)
        + f'<path d="M150 236 L104 40 H376 L330 236" fill="{WHITE}" opacity="0.35"/>'
        + f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="#dbe3ef" stroke-width="7"/>'
        + f'<path d="M{cx} {cy - r} A{r} {r} 0 1 1 {_f(ex)} {_f(ey)}" fill="none" stroke="{ORANGE}" '
          'stroke-width="7" stroke-linecap="round"/>'
        + text(cx, cy + 22, "2", size=62, weight="800", extra=f' stroke="{WHITE}" stroke-width="2" paint-order="stroke"')
        + text(cx, cy + 82, "Start recording", size=15, weight="700")
        + text(cx, cy + 100, "Press again to cancel", size=11, fill=MUTED)
        + tag(84, 74, "remaining_ms 1800", color=ORANGE)
        + tag(84, 104, "sample 17 (≥10 Hz)", color=PURPLE)
        + tag(400, 74, "total_ms 3000", color=MUTED)
        + tag(400, 104, "head-locked", color=MUTED, mono=False)
        + text(240, 26, "Host owns the deadline; headset extrapolates from receipt", size=12, fill=MUTED)
    )
    return (svg(body, "countdown: head-locked countdown", floor=False),
            "A head-locked countdown driven by host-published remaining time; it never triggers anything itself.")


def draw_hand_joystick():
    ox, oy = 170, 214
    body = (
        f'<ellipse cx="{ox}" cy="{oy}" rx="118" ry="38" fill="{CYAN}" fill-opacity="0.12" stroke="{CYAN}" stroke-width="2.5"/>'
        + f'<ellipse cx="{ox}" cy="{oy}" rx="26" ry="9" fill="{INK}" fill-opacity="0.18" stroke="{GREY}" stroke-width="1.6"/>'
        + arrow(ox, oy, ox + 22, oy - 26, color=ORANGE, width=4)
        + f'<circle cx="{ox + 30}" cy="{oy - 30}" r="6" fill="{WHITE}" stroke="{INK}" stroke-width="2"/>'
        + f'<line x1="{ox + 30}" y1="{oy - 30}" x2="{ox + 30}" y2="{oy - 86}" stroke="{MUTED}" stroke-width="1.6" stroke-dasharray="4 3"/>'
        + f'<g transform="translate({ox + 30} {oy - 112})">'
        + "".join(f'<rect x="{kx}" y="-30" width="11" height="18" rx="5.5" fill="{SKIN}" stroke="{INK}" stroke-width="2.2"/>'
                  for kx in (-22, -11, 0, 11))
        + f'<rect x="-24" y="-20" width="48" height="38" rx="14" fill="{SKIN}" stroke="{INK}" stroke-width="2.4"/>'
        + f'<rect x="-30" y="-12" width="20" height="12" rx="6" fill="{SKIN}" stroke="{INK}" stroke-width="2.2"/></g>'
        + text(ox + 30, oy - 154, "0.42 m/s", size=13, weight="700", fill=CYAN)
        + tag(66, 92, "origin", color=CYAN, point=(ox, oy))
        + tag(300, 260, "axes [0.2, 0.42]", color=ORANGE, point=(ox + 18, oy - 20))
        + tag(92, 274, "dead_zone_m 0.02", color=GREY, point=(ox - 20, oy + 2))
        + f'<rect x="318" y="150" width="140" height="12" rx="6" fill="{CYAN}" fill-opacity="0.15" stroke="{CYAN}" stroke-width="2"/>'
        + f'<rect x="378" y="150" width="20" height="12" fill="{INK}" opacity="0.18"/>'
        + f'<circle cx="420" cy="156" r="9" fill="{WHITE}" stroke="{INK}" stroke-width="2"/>'
        + text(388, 136, "mode=\"lateral\"", size=12, mono=True)
        + text(388, 186, "right hand: turn", size=11, fill=MUTED)
        + tag(372, 90, "same space as xr_state.hands", color=MUTED, mono=False, size=11)
        + text(240, 26, "Host computes everything; headset only draws", size=12, fill=MUTED)
    )
    return (svg(body, "hand_joystick: virtual fist joystick feedback"),
            "Draws the host's virtual joystick around the operator's fist: origin, dead zone, saturation ring and output.")
