#!/usr/bin/env python3
"""Generate the static Blueprint component reference site.

Every fact on the site comes from the repository sources:

- ``specs/blueprint/v1.json`` (normalized by ``generate_blueprint_spec.load_spec``)
  supplies components, anchors, properties, bindings, groups, and events;
- ``python/operator_xr/blueprint.py`` supplies the Python builder signature and
  docstring of each component (read with ``ast``; nothing is imported).

Output goes to ``docs/blueprint/``: ``index.html`` (self-contained, open it
directly), ``components/<type>.md``, ``llms.txt``, ``llms-full.txt``, and
``spec.json``. ``--check`` fails when any generated file is stale or when a
spec component has no documented Python builder.
"""

from __future__ import annotations

import argparse
import ast
import hashlib
import html
import inspect
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

from generate_blueprint_spec import load_spec  # noqa: E402

OUT_DIR = ROOT / "docs/blueprint"
BLUEPRINT_PY = ROOT / "python/operator_xr/blueprint.py"
SPEC_REL = "specs/blueprint/v1.json"
TITLE = "Operator Blueprint Components"
HOST_SECTIONS = (
    (
        "node3d",
        "Scene components",
        "Rendered by the headset's BlueprintRuntime as nodes attached to an anchor.",
    ),
    (
        "system_menu",
        "System menu contributions",
        "Rows in the system-owned hand/controller menu; they never allocate their own panel.",
    ),
    (
        "external_view",
        "Mode-owned views",
        "Toggle and configure views the active XR mode already owns (for example the video panel).",
    ),
)
ANCHOR_NOTES = {
    "origin": "XR origin (world-locked)",
    "head": "follows the headset camera",
    "controller": "follows a tracked controller",
    "hand": "follows a tracked hand palm",
}


# --------------------------------------------------------------------------- sources


def spec_digest(spec: dict) -> str:
    canonical = json.dumps(spec, separators=(",", ":"), sort_keys=True).encode()
    return hashlib.sha256(canonical).hexdigest()


def _resolve_default(node: ast.expr, constants: dict[str, ast.expr], spec: dict) -> str:
    """Render a builder default, resolving private spec-derived constants."""
    if isinstance(node, ast.Name) and node.id in constants:
        value = constants[node.id]
        for call in ast.walk(value):
            if not isinstance(call, ast.Call) or not isinstance(call.func, ast.Name):
                continue
            args = [a.value for a in call.args if isinstance(a, ast.Constant)]
            if call.func.id == "_primitive_default_anchor" and len(args) == 1:
                return repr(spec["primitives"][args[0]]["default_anchor"])
            if call.func.id == "_primitive_property_default" and len(args) == 2:
                return repr(spec["primitives"][args[0]]["properties"][args[1]]["default"])
    return ast.unparse(node)


def _allowed_values(constants: dict[str, ast.expr], spec: dict) -> dict[tuple[str, str], list[str]]:
    """Authoring-helper enumerations named ``_<TYPE>_<PROPERTY>S``."""
    allowed: dict[tuple[str, str], list[str]] = {}
    for name, value in constants.items():
        try:
            items = ast.literal_eval(value)
        except ValueError:
            continue
        if not isinstance(items, tuple) or not all(isinstance(i, str) for i in items):
            continue
        for type_name, primitive in spec["primitives"].items():
            for prop in primitive["properties"]:
                if name == f"_{type_name.upper()}_{prop.upper()}S":
                    allowed[(type_name, prop)] = list(items)
    return allowed


def load_builders(spec: dict) -> tuple[dict[str, dict], dict[tuple[str, str], list[str]]]:
    tree = ast.parse(BLUEPRINT_PY.read_text(encoding="utf-8"))
    constants: dict[str, ast.expr] = {}
    component_class: ast.ClassDef | None = None
    for node in tree.body:
        if isinstance(node, ast.Assign) and len(node.targets) == 1:
            target = node.targets[0]
            if isinstance(target, ast.Name):
                constants[target.id] = node.value
        if isinstance(node, ast.ClassDef) and node.name == "BlueprintComponent":
            component_class = node
    if component_class is None:
        raise ValueError("BlueprintComponent class not found")
    builders: dict[str, dict] = {}
    for node in component_class.body:
        if not isinstance(node, ast.FunctionDef) or node.name.startswith("_"):
            continue
        if not any(isinstance(d, ast.Name) and d.id == "classmethod" for d in node.decorator_list):
            continue
        args = node.args
        params: list[str] = []
        positional = args.args[1:]  # drop cls
        pos_defaults = [None] * (len(positional) - len(args.defaults)) + list(args.defaults)
        for arg, default in zip(positional, pos_defaults):
            params.append(arg.arg if default is None else
                          f"{arg.arg}={_resolve_default(default, constants, spec)}")
        if args.kwonlyargs:
            params.append("*")
        for arg, default in zip(args.kwonlyargs, args.kw_defaults):
            params.append(arg.arg if default is None else
                          f"{arg.arg}={_resolve_default(default, constants, spec)}")
        doc = ast.get_docstring(node) or ""
        builders[node.name] = {
            "signature": f"BlueprintComponent.{node.name}({', '.join(params)})",
            "doc": inspect.cleandoc(doc) if doc else "",
        }
    return builders, _allowed_values(constants, spec)


def collect(spec: dict | None = None) -> dict:
    spec = spec or load_spec()
    builders, allowed = load_builders(spec)
    missing = [name for name in spec["primitives"] if name not in builders]
    if missing:
        raise ValueError(f"spec components without a BlueprintComponent builder: {', '.join(missing)}")
    undocumented = [name for name in spec["primitives"] if not builders[name]["doc"]]
    if undocumented:
        raise ValueError(
            "BlueprintComponent builders without a docstring: " + ", ".join(undocumented)
        )
    components = []
    for name, primitive in spec["primitives"].items():
        doc = builders[name]["doc"]
        components.append({
            "name": name,
            "summary": _markdown_code(doc.split("\n\n", 1)[0].replace("\n", " ").strip()),
            "doc": _markdown_code(doc),
            "signature": builders[name]["signature"],
            "primitive": primitive,
            "allowed": {prop: values for (t, prop), values in allowed.items() if t == name},
            "example": example_component(name, primitive, spec),
        })
    return {"spec": spec, "digest": spec_digest(spec), "components": components}


# --------------------------------------------------------------------------- helpers


def _placeholder(field_name: str, field_spec: dict) -> object:
    value_type = field_spec["type"]
    if value_type == "boolean":
        return True
    if value_type == "string":
        return f"example_{field_name}"
    if value_type in ("integer", "number"):
        return field_spec.get("minimum", field_spec.get("maximum", 1))
    if value_type == "color":
        return "#ffffff"
    if value_type == "color_map":
        return {}
    if value_type.endswith("_array"):
        length = field_spec.get("length", 0)
        item = {"number_array": 0.0, "integer_array": 0, "string_array": "a"}[value_type]
        return [item] * length
    raise ValueError(value_type)


def example_component(name: str, primitive: dict, spec: dict) -> dict:
    """Minimal valid declaration: required fields only, placeholder values."""
    properties = {
        field: _placeholder(field, field_spec)
        for field, field_spec in primitive["properties"].items()
        if field_spec.get("required")
    }
    binding_names = [b for b, s in primitive["bindings"].items() if s.get("required")]
    if primitive.get("constraints", {}).get("at_least_one_complete_binding_group"):
        first_group = next(iter(primitive["binding_groups"].values()))
        binding_names += [b for b in first_group if b not in binding_names]
    return {
        "id": name,
        "type": name,
        "anchor": primitive["default_anchor"],
        "transform": {key: value["default"] for key, value in spec["transform"].items()},
        "properties": properties,
        "bindings": {b: f"{name}.{b}" for b in binding_names},
        "user_overridable": primitive["user_visibility_override"],
    }


def _markdown_code(text: str) -> str:
    """Docstrings use reST ``literal``; Markdown uses `literal`."""
    return re.sub(r"``(.+?)``", r"`\1`", text)


def example_json(example: dict) -> str:
    """One line per top-level key keeps the declaration readable."""
    lines = [f"  {json.dumps(key)}: {json.dumps(value, ensure_ascii=False)}" for key, value in example.items()]
    return "{\n" + ",\n".join(lines) + "\n}"


def _json(value: object) -> str:
    return json.dumps(value, ensure_ascii=False)


def field_constraints(field_spec: dict) -> str:
    parts = []
    if "minimum" in field_spec and "maximum" in field_spec:
        parts.append(f"{field_spec['minimum']} … {field_spec['maximum']}")
    elif "minimum" in field_spec:
        parts.append(f"≥ {field_spec['minimum']}")
    elif "maximum" in field_spec:
        parts.append(f"≤ {field_spec['maximum']}")
    if "length" in field_spec:
        parts.append(f"length = {field_spec['length']}")
    if "max_length" in field_spec:
        parts.append(f"length ≤ {field_spec['max_length']}")
    if "semantics" in field_spec:
        parts.append(f"semantics: {field_spec['semantics']}")
    return ", ".join(parts)


def property_rows(component: dict) -> list[tuple[str, str, str, str]]:
    rows = []
    for field, field_spec in component["primitive"]["properties"].items():
        requirement = "required" if field_spec.get("required") else f"default {_json(field_spec['default'])}"
        notes = field_constraints(field_spec)
        if field in component["allowed"]:
            allowed = "one of " + ", ".join(component["allowed"][field])
            notes = f"{notes}; {allowed}" if notes else allowed
        rows.append((field, field_spec["type"], requirement, notes))
    return rows


def binding_rows(component: dict) -> list[tuple[str, str, str, str]]:
    primitive = component["primitive"]
    groups = primitive.get("binding_groups", {})
    rows = []
    for field, field_spec in primitive["bindings"].items():
        notes = field_constraints(field_spec)
        member_of = [g for g, members in groups.items() if field in members]
        if member_of:
            group_note = "group " + ", ".join(member_of)
            notes = f"{notes}; {group_note}" if notes else group_note
        rows.append((field, field_spec["type"], "required" if field_spec.get("required") else "optional", notes))
    return rows


def meta_rows(component: dict) -> list[tuple[str, str]]:
    primitive = component["primitive"]
    return [
        ("Host", primitive["host"]),
        ("Singleton", "yes" if primitive["singleton"] else "no"),
        ("Default anchor", primitive["default_anchor"]),
        ("Allowed anchors", ", ".join(primitive["anchors"])),
        ("Headset visibility override", "yes" if primitive["user_visibility_override"] else "no"),
    ]


def constraint_notes(component: dict) -> list[str]:
    primitive = component["primitive"]
    notes = []
    for group, members in primitive.get("binding_groups", {}).items():
        notes.append(f"Binding group `{group}`: {', '.join(members)} — bind all or none.")
    if primitive.get("constraints", {}).get("at_least_one_complete_binding_group"):
        notes.append("At least one complete binding group is required.")
    return notes


def event_rows(component: dict) -> list[tuple[str, str, str]]:
    return [
        (event, spec["action_property"], spec["value_type"])
        for event, spec in component["primitive"].get("events", {}).items()
    ]


# --------------------------------------------------------------------------- markdown


def _md_table(headers: tuple[str, ...], rows: list[tuple[str, ...]]) -> str:
    def cell(value: str) -> str:
        return value.replace("|", "\\|")
    lines = ["| " + " | ".join(headers) + " |", "|" + "---|" * len(headers)]
    lines += ["| " + " | ".join(cell(v) for v in row) + " |" for row in rows]
    return "\n".join(lines)


def component_markdown(component: dict, digest: str) -> str:
    name = component["name"]
    parts = [
        f"# `{name}`",
        "",
        f"<!-- Generated from {SPEC_REL} (sha256 {digest}) and "
        "python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->",
        "",
        component["doc"],
        "",
        _md_table(("Attribute", "Value"), meta_rows(component)),
        "",
        "## Python builder",
        "",
        "```python",
        component["signature"],
        "```",
        "",
        "## Properties",
        "",
    ]
    rows = property_rows(component)
    parts.append(_md_table(("Name", "Type", "Required / default", "Constraints"), rows) if rows else "None.")
    parts += ["", "## State bindings", ""]
    rows = binding_rows(component)
    parts.append(_md_table(("Name", "Type", "Required", "Constraints"), rows) if rows else "None.")
    notes = constraint_notes(component)
    if notes:
        parts += [""] + [f"- {note}" for note in notes]
    events = event_rows(component)
    if events:
        parts += ["", "## Events", "",
                  "A `BlueprintEvent` carries the value of the named property as its action.", "",
                  _md_table(("Event", "Action property", "Value type"), events)]
    parts += [
        "",
        "## Minimal declaration",
        "",
        "Required fields only; values are placeholders.",
        "",
        "```json",
        example_json(component["example"]),
        "```",
        "",
    ]
    return "\n".join(parts)


def overview_markdown(data: dict) -> str:
    spec = data["spec"]
    wire = spec["wire"]
    lines = [
        f"# {TITLE}",
        "",
        f"Blueprint spec version {spec['version']} (`{wire['capability']}`), "
        f"sha256 `{data['digest']}`.",
        "",
        "A host publishes a `Blueprint` (a list of components), latest-wins "
        "`BlueprintState` snapshots whose keys feed component bindings, and "
        "receives ordered `BlueprintEvent`s. The headset owns rendering and "
        "interaction; hosts never send code, scenes, or shaders.",
        "",
        "## Wire",
        "",
        _md_table(("Field", "Value"), [
            ("Blueprint schema", wire["blueprint_schema"]),
            ("State schema", wire["state_schema"]),
            ("Event schema", wire["event_schema"]),
            ("Commands", ", ".join(wire["commands"].values())),
            ("Max components", str(spec["limits"]["components"])),
            ("Max state values", str(spec["limits"]["state_values"])),
        ]),
        "",
        "## Anchors",
        "",
        _md_table(("Anchor", "Tracking"), [
            (name, f"{a['tracking']} — {ANCHOR_NOTES[a['tracking']]}") for name, a in spec["anchors"].items()
        ]),
        "",
        "## Transform",
        "",
        "Every component has a `transform` relative to its anchor (metres, XR Y-up).",
        "",
        _md_table(("Field", "Type", "Default"), [
            (name, t["type"], _json(t["default"])) for name, t in spec["transform"].items()
        ]),
        "",
        "## Value types",
        "",
        _md_table(("Type", "Valid examples", "Invalid examples"), [
            (name, " ".join(f"`{_json(v)}`" for v in cases["valid"]),
             " ".join(f"`{_json(v)}`" for v in cases["invalid"]))
            for name, cases in spec["value_type_conformance"].items()
        ]),
        "",
    ]
    return "\n".join(lines)


def llms_full(data: dict) -> str:
    return "\n\n".join(
        [overview_markdown(data)]
        + [component_markdown(c, data["digest"]) for c in data["components"]]
    )


def llms_txt(data: dict) -> str:
    spec = data["spec"]
    lines = [
        f"# {TITLE}",
        "",
        f"> Reference for the {len(data['components'])} declarative XR UI components "
        f"(Blueprint spec v{spec['version']}, `{spec['wire']['capability']}`) that an "
        "Operator host can publish to the headset. A host sends a Blueprint (component "
        "list), latest-wins state snapshots bound to component bindings, and receives "
        "interaction events. Python hosts build components with "
        "`operator_xr.BlueprintComponent.<type>(...)`.",
        "",
        "Every component declaration has `id`, `type`, `anchor`, `transform` "
        "(position/rotation/scale), `properties`, `bindings` (binding name -> state key), "
        "and `user_overridable`. All components accept the `visible` and "
        "`settings_label` properties and a `visible` binding. "
        f"Anchors: {', '.join(spec['anchors'])}. "
        f"Spec sha256: {data['digest']}.",
        "",
    ]
    for host, heading, _ in HOST_SECTIONS:
        members = [c for c in data["components"] if c["primitive"]["host"] == host]
        if not members:
            continue
        lines += [f"## {heading}", ""]
        lines += [f"- [{c['name']}](components/{c['name']}.md): {c['summary']}" for c in members]
        lines.append("")
    lines += [
        "## Reference",
        "",
        "- [Full reference](llms-full.txt): overview, anchors, value types and every component in one file",
        "- [Normalized spec](spec.json): machine-readable component spec (common fields merged in)",
        "",
        "## Optional",
        "",
        "- [HTML reference](index.html): the same content as a browsable page",
        "",
    ]
    return "\n".join(lines)


# --------------------------------------------------------------------------- html


def _inline(text: str) -> str:
    escaped = html.escape(text)
    return re.sub(r"`(.+?)`", r"<code>\1</code>", escaped)


def _html_table(headers: tuple[str, ...], rows: list[tuple[str, ...]], code_cols: int = 1) -> str:
    head = "".join(f"<th>{html.escape(h)}</th>" for h in headers)
    body = []
    for row in rows:
        cells = []
        for index, value in enumerate(row):
            content = f"<code>{html.escape(value)}</code>" if index < code_cols else _inline(value)
            cells.append(f"<td>{content}</td>")
        body.append("<tr>" + "".join(cells) + "</tr>")
    return f'<table><thead><tr>{head}</tr></thead><tbody>{"".join(body)}</tbody></table>'


def component_html(component: dict) -> str:
    name = component["name"]
    doc = "".join(f"<p>{_inline(p.replace(chr(10), ' '))}</p>" for p in component["doc"].split("\n\n"))
    meta = "".join(
        f'<span class="chip"><b>{html.escape(k)}</b> {html.escape(v)}</span>' for k, v in meta_rows(component)
    )
    parts = [
        f'<section class="component" id="{name}" data-name="{name}" '
        f'data-search="{html.escape(name + " " + component["summary"].lower())}">',
        f'<h2><a href="#{name}">{name}</a> <a class="md" href="components/{name}.md">.md</a></h2>',
        doc,
        f'<div class="chips">{meta}</div>',
        "<h3>Python builder</h3>",
        f'<pre><code>{html.escape(component["signature"])}</code></pre>',
        "<h3>Properties</h3>",
    ]
    rows = property_rows(component)
    parts.append(_html_table(("Name", "Type", "Required / default", "Constraints"), rows, 2)
                 if rows else "<p>None.</p>")
    parts.append("<h3>State bindings</h3>")
    rows = binding_rows(component)
    parts.append(_html_table(("Name", "Type", "Required", "Constraints"), rows, 2)
                 if rows else "<p>None.</p>")
    notes = constraint_notes(component)
    if notes:
        parts.append("<ul>" + "".join(f"<li>{_inline(n)}</li>" for n in notes) + "</ul>")
    events = event_rows(component)
    if events:
        parts.append("<h3>Events</h3>")
        parts.append(_html_table(("Event", "Action property", "Value type"), events, 3))
    parts += [
        "<details><summary>Minimal declaration (required fields, placeholder values)</summary>",
        f'<pre><code>{html.escape(example_json(component["example"]))}</code></pre>',
        "</details>",
        "</section>",
    ]
    return "\n".join(parts)


CSS = """
:root{--bg:#fff;--fg:#1d2330;--muted:#5d6678;--line:#e3e6ec;--card:#f6f7f9;--accent:#2861d8}
@media (prefers-color-scheme:dark){:root{--bg:#12151b;--fg:#e4e7ee;--muted:#9aa3b5;--line:#2a2f3a;--card:#1a1e26;--accent:#7aa2ff}}
*{box-sizing:border-box}body{margin:0;font:15px/1.55 system-ui,-apple-system,"Segoe UI",sans-serif;color:var(--fg);background:var(--bg)}
nav{position:fixed;top:0;bottom:0;left:0;width:260px;overflow:auto;padding:20px 16px;border-right:1px solid var(--line);background:var(--card)}
nav h1{font-size:17px;margin:0 0 4px}nav .ver{color:var(--muted);font-size:12px;margin-bottom:12px}
nav input{width:100%;padding:6px 8px;border:1px solid var(--line);border-radius:6px;background:var(--bg);color:var(--fg)}
nav h4{margin:16px 0 4px;font-size:12px;text-transform:uppercase;letter-spacing:.05em;color:var(--muted)}
nav a{display:block;padding:2px 6px;border-radius:4px;color:var(--fg);text-decoration:none;font-family:ui-monospace,monospace;font-size:13px}
nav a:hover{background:var(--line)}
main{margin-left:260px;padding:24px 40px 80px;max-width:1080px}
a{color:var(--accent)}h2{margin:0 0 8px;font-size:22px}h2 a{color:inherit;text-decoration:none;font-family:ui-monospace,monospace}
h2 a.md{font-size:12px;color:var(--muted);font-family:inherit;margin-left:6px}h3{font-size:15px;margin:18px 0 6px}
section{padding:24px 0;border-bottom:1px solid var(--line)}.lead{color:var(--muted)}
code{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:.9em}
pre{background:var(--card);border:1px solid var(--line);border-radius:6px;padding:10px 12px;overflow:auto;white-space:pre-wrap}
table{border-collapse:collapse;width:100%;font-size:14px}th,td{text-align:left;border-bottom:1px solid var(--line);padding:5px 8px;vertical-align:top}
th{color:var(--muted);font-weight:600}.chips{display:flex;flex-wrap:wrap;gap:6px;margin:8px 0}
.chip{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:1px 10px;font-size:13px}.chip b{color:var(--muted);font-weight:500}
details{margin-top:12px}summary{cursor:pointer;color:var(--muted)}.hidden{display:none}
@media (max-width:800px){nav{position:static;width:auto;border-right:0}main{margin-left:0;padding:16px}}
"""

SCRIPT = """
document.getElementById('q').addEventListener('input',function(e){
  var q=e.target.value.trim().toLowerCase();
  document.querySelectorAll('[data-search]').forEach(function(el){
    var hit=!q||el.getAttribute('data-search').indexOf(q)>=0;
    el.classList.toggle('hidden',!hit);
    var link=document.querySelector('nav a[href="#'+el.id+'"]');if(link)link.classList.toggle('hidden',!hit);
  });
});
"""


def index_html(data: dict) -> str:
    spec = data["spec"]
    wire = spec["wire"]
    nav = []
    body = []
    for host, heading, description in HOST_SECTIONS:
        members = [c for c in data["components"] if c["primitive"]["host"] == host]
        if not members:
            continue
        nav.append(f"<h4>{html.escape(heading)}</h4>")
        nav += [f'<a href="#{c["name"]}">{c["name"]}</a>' for c in members]
        body.append(f'<h1 class="group" id="host-{host}">{html.escape(heading)}</h1>'
                    f'<p class="lead">{html.escape(description)}</p>')
        body += [component_html(c) for c in members]
    overview = "\n".join([
        f'<section id="overview"><h1>{TITLE}</h1>',
        f'<p class="lead">Blueprint spec v{spec["version"]} (<code>{html.escape(wire["capability"])}</code>) · '
        f'sha256 <code>{data["digest"]}</code> · {len(data["components"])} components · '
        '<a href="llms.txt">llms.txt</a> · <a href="llms-full.txt">llms-full.txt</a> · '
        '<a href="spec.json">spec.json</a></p>',
        "<p>A host publishes a <code>Blueprint</code> (a list of components), latest-wins "
        "<code>BlueprintState</code> snapshots whose keys feed component bindings, and receives "
        "ordered <code>BlueprintEvent</code>s. The headset owns rendering and interaction; hosts "
        "never send code, scenes, or shaders. Every component accepts the <code>visible</code> and "
        "<code>settings_label</code> properties and a <code>visible</code> binding.</p>",
        "<h3>Wire</h3>",
        _html_table(("Field", "Value"), [
            ("Blueprint schema", wire["blueprint_schema"]),
            ("State schema", wire["state_schema"]),
            ("Event schema", wire["event_schema"]),
            ("Commands", ", ".join(wire["commands"].values())),
            ("Max components", str(spec["limits"]["components"])),
            ("Max state values", str(spec["limits"]["state_values"])),
        ], 0),
        '<h3 id="anchors">Anchors</h3>',
        _html_table(("Anchor", "Tracking"), [
            (n, f"{a['tracking']} — {ANCHOR_NOTES[a['tracking']]}") for n, a in spec["anchors"].items()
        ]),
        "<h3>Transform</h3><p>Relative to the anchor; metres, XR Y-up.</p>",
        _html_table(("Field", "Type", "Default"), [
            (n, t["type"], _json(t["default"])) for n, t in spec["transform"].items()
        ], 2),
        '<h3 id="value-types">Value types</h3>',
        _html_table(("Type", "Valid examples", "Invalid examples"), [
            (n, " ".join(f"`{_json(v)}`" for v in c["valid"]), " ".join(f"`{_json(v)}`" for v in c["invalid"]))
            for n, c in spec["value_type_conformance"].items()
        ]),
        "</section>",
    ])
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="generator" content="scripts/generate_blueprint_docs.py">
<title>{TITLE}</title>
<link rel="alternate" type="text/plain" href="llms.txt" title="llms.txt">
<style>{CSS}</style>
</head>
<body>
<!-- Generated from {SPEC_REL} and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->
<nav>
<h1>Blueprint</h1>
<div class="ver">spec v{spec["version"]} · {len(data["components"])} components</div>
<input id="q" type="search" placeholder="Filter components…" aria-label="Filter components">
<h4>Overview</h4>
<a href="#overview">introduction</a>
<a href="#anchors">anchors</a>
<a href="#value-types">value types</a>
{chr(10).join(nav)}
</nav>
<main>
{overview}
{chr(10).join(body)}
</main>
<script>{SCRIPT}</script>
</body>
</html>
"""


# --------------------------------------------------------------------------- main


def rendered_files(data: dict | None = None) -> dict[Path, str]:
    data = data or collect()
    files = {
        OUT_DIR / "index.html": index_html(data),
        OUT_DIR / "llms.txt": llms_txt(data),
        OUT_DIR / "llms-full.txt": llms_full(data),
        OUT_DIR / "spec.json": json.dumps(data["spec"], indent=2, ensure_ascii=False) + "\n",
    }
    for component in data["components"]:
        files[OUT_DIR / "components" / f"{component['name']}.md"] = component_markdown(
            component, data["digest"]
        )
    return files


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="fail if generated docs are stale")
    args = parser.parse_args()
    try:
        files = rendered_files()
    except ValueError as error:
        print(f"Blueprint docs: {error}", file=sys.stderr)
        return 1
    stale = [path for path, content in files.items()
             if not path.exists() or path.read_text(encoding="utf-8") != content]
    expected = set(files)
    extra = sorted(p for p in (OUT_DIR / "components").glob("*.md") if p not in expected) \
        if (OUT_DIR / "components").is_dir() else []
    if args.check:
        for path in stale + extra:
            print(f"stale Blueprint docs: {path.relative_to(ROOT)}", file=sys.stderr)
        if stale or extra:
            print("run: python3 scripts/generate_blueprint_docs.py", file=sys.stderr)
            return 1
        return 0
    for path in extra:
        path.unlink()
    for path, content in files.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
