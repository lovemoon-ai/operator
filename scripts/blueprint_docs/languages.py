"""Python, Rust and C++ views of each Blueprint component for the docs site.

Python examples in ``examples/<type>.py`` are the hand-written source. They
run against ``python/operator_xr/blueprint.py`` loaded on its own (standard
library only, no native extension). Their wire JSON drives generated Rust and
C++ examples. The generator also writes those exact snippets into a Rust
integration test and a C++ test, so the code shown on the site compiles and
passes the SDK's validation in every language.
"""

from __future__ import annotations

import html
import importlib.util
import json
from pathlib import Path
import re
import sys
import types

ROOT = Path(__file__).resolve().parents[2]
SDK_DIR = ROOT / "python/operator_xr"
SRC = Path(__file__).resolve().parent
EXAMPLES_DIR = SRC / "examples"
LANGUAGES = (("python", "Python"), ("rust", "Rust"), ("cpp", "C++"))
BLUEPRINT_ID = "demo"
RUST_TEST = ROOT / "rust/crates/operator/tests/blueprint_docs_examples.rs"
CPP_TEST = ROOT / "cpp/liboperator/tests/blueprint_docs_examples_test.cpp"
GENERATED_NOTE = ("Generated from scripts/blueprint_docs by scripts/generate_blueprint_docs.py. "
                  "Do not edit.")
QUICKSTART_EVENT = (
    '{"type":"BlueprintEvent","event":{"schema":"operator.blueprint_event.v1",'
    '"blueprint_id":"demo","blueprint_revision":1,"sequence":1,"timestamp_ns":1,'
    '"component_id":"gripper","action":"gripper.toggle","value":true}}'
)


# --------------------------------------------------------------------------- python examples


def load_python_sdk() -> types.ModuleType:
    """Import operator_xr.blueprint without running operator_xr/__init__."""
    package_name = "_operator_xr_docs"
    if f"{package_name}.blueprint" in sys.modules:
        return sys.modules[f"{package_name}.blueprint"]
    package = types.ModuleType(package_name)
    package.__path__ = [str(SDK_DIR)]
    sys.modules[package_name] = package
    for name in ("_blueprint_spec", "blueprint"):
        spec = importlib.util.spec_from_file_location(f"{package_name}.{name}", SDK_DIR / f"{name}.py")
        module = importlib.util.module_from_spec(spec)
        sys.modules[spec.name] = module
        assert spec.loader is not None
        spec.loader.exec_module(module)
    return sys.modules[f"{package_name}.blueprint"]


def run_python_example(path: Path) -> dict:
    """Execute an example with ``operator_xr`` resolved to the standalone SDK."""
    sdk = load_python_sdk()
    stub = types.ModuleType("operator_xr")
    for name in ("Blueprint", "BlueprintComponent", "BlueprintTransform"):
        setattr(stub, name, getattr(sdk, name))
    saved = sys.modules.get("operator_xr")
    sys.modules["operator_xr"] = stub
    try:
        namespace: dict = {"__name__": f"blueprint_docs_example_{path.stem}"}
        exec(compile(path.read_text(encoding="utf-8"), str(path), "exec"), namespace)
    finally:
        if saved is None:
            sys.modules.pop("operator_xr", None)
        else:
            sys.modules["operator_xr"] = saved
    component = namespace["component"]
    state = namespace["state"]
    blueprint = sdk.Blueprint(blueprint_id=BLUEPRINT_ID, components=(component,))
    blueprint.validate_state_values(state)
    return {"component": component.to_dict(), "state": state}


def _same(a: object, b: object) -> bool:
    """Value equality where 3 == 3.0 but True != 1."""
    return isinstance(a, bool) == isinstance(b, bool) and a == b


def _mentioned(source: str, key: str) -> bool:
    """True when the Python example sets ``key`` explicitly (keyword or dict key)."""
    return re.search(rf'(?<![\w.]){re.escape(key)}\s*=(?!=)|"{re.escape(key)}"\s*:', source) is not None


def minimal_wire(component: dict, spec: dict, source: str = "") -> dict:
    """Drop defaulted fields the example does not set; the wire format fills them in."""
    primitive = spec["primitives"][component["type"]]
    out: dict = {"id": component["id"], "type": component["type"]}
    if component["anchor"] != primitive["default_anchor"] or _mentioned(source, "anchor"):
        out["anchor"] = component["anchor"]
    transform = {key: value for key, value in component["transform"].items()
                 if not _same(value, spec["transform"][key]["default"])}
    if transform:
        out["transform"] = transform
    properties = {key: value for key, value in component["properties"].items()
                  if _mentioned(source, key) or not ("default" in primitive["properties"][key]
                          and _same(value, primitive["properties"][key]["default"]))}
    if properties:
        out["properties"] = properties
    if component["bindings"]:
        out["bindings"] = dict(component["bindings"])
    if component["user_overridable"] != primitive["user_visibility_override"]:
        out["user_overridable"] = component["user_overridable"]
    return out


# --------------------------------------------------------------------------- rendering


def _json(value: object) -> str:
    return json.dumps(value, ensure_ascii=False)


def pretty_json(value: dict, indent: str) -> str:
    """One line per top-level key; nested maps one line per key when long."""
    lines = []
    for key, item in value.items():
        rendered = _json(item)
        if isinstance(item, dict) and len(rendered) > 60 and item:
            inner = [f'{indent}    {_json(k)}: {_json(v)}' for k, v in item.items()]
            rendered = "{\n" + ",\n".join(inner) + f"\n{indent}}}"
        lines.append(f"{indent}{_json(key)}: {rendered}")
    return "{\n" + ",\n".join(lines) + "\n" + indent[:-4] + "}"


def _raw_cpp(text: str) -> str:
    delimiter = "" if ')"' not in text else "json"
    return f'R"{delimiter}({text}){delimiter}"'


def _raw_rust(text: str) -> str:
    # A long pose array must not expand serde_json::json! recursively.
    hashes = "#"
    while '"' + hashes in text:
        hashes += "#"
    return "r" + hashes + '"' + text + '"' + hashes


def rust_example(wire: dict, state: dict) -> str:
    lines = [
        "use operator_xr::BlueprintPublisher;",
        "use serde_json::json;",
        *(["use std::time::{SystemTime, UNIX_EPOCH};"] if state else []),
        "",
        "fn main() -> Result<(), Box<dyn std::error::Error>> {",
        f"    let component = json!({pretty_json(wire, ' ' * 8)});",
        "",
        "    let publisher = BlueprintPublisher::new();",
        "    publisher.set_blueprint_json(&json!({",
        '        "schema": "operator.blueprint.v1",',
        f'        "blueprint_id": {_json(BLUEPRINT_ID)},',
        '        "revision": 1,',
        '        "components": [component]',
        "    }).to_string())?;",
    ]
    if state:
        lines += [
            "",
            "    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;",
            f"    publisher.update_values_json({_raw_rust(pretty_json(state, ' ' * 8))}, now_ns)?;",
        ]
    lines += [
        "",
        "    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.",
        "    Ok(())",
        "}",
    ]
    return "\n".join(lines) + "\n"


def cpp_example(wire: dict, state: dict) -> str:
    blueprint = {"schema": "operator.blueprint.v1", "blueprint_id": BLUEPRINT_ID, "revision": 1}
    head = ",\n".join(f"    {_json(k)}: {_json(v)}" for k, v in blueprint.items())
    component = pretty_json(wire, " " * 8)
    lines = [
        "#include <chrono>",
        "#include <cstdint>",
        "",
        "#include <operator/operator.hpp>",
        "",
        "int main() {",
        "  operator_sdk::BlueprintPublisher publisher;",
        "  publisher.set_blueprint_json(" + _raw_cpp("{\n" + head + ',\n    "components": [' + component + "]\n  }") + ");",
    ]
    if state:
        lines += [
            "",
            "  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(",
            "      std::chrono::system_clock::now().time_since_epoch()).count();",
            "  publisher.update_values_json(" + _raw_cpp(pretty_json(state, " " * 6)) + ", now_ns);",
        ]
    lines += [
        "",
        "  // Forward publisher.definition_message_json() / state_message_json() to the bridge.",
        "  return 0;",
        "}",
    ]
    return "\n".join(lines) + "\n"


def rust_interface(name: str, primitive: dict, anchors: list[str]) -> str:
    props = ", ".join(primitive["properties"]) or "none"
    bindings = ", ".join(primitive["bindings"]) or "none"
    anchor_list = " | ".join(primitive["anchors"])
    return "\n".join([
        "// operator_xr::BlueprintPublisher",
        "pub fn set_blueprint_json(&self, blueprint: &str) -> Result<(), OperatorError>;",
        "pub fn update_values_json(&self, values: &str, timestamp_ns: u64) -> Result<u64, OperatorError>;",
        "",
        "// Each \"components\" entry deserializes into operator_xr::BlueprintComponent:",
        "pub struct BlueprintComponent {",
        "    pub id: String,",
        f'    pub component_type: String,             // JSON "type": {_json(name)}',
        f'    pub anchor: String,                     // default {_json(primitive["default_anchor"])}: {anchor_list}',
        "    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]",
        "    pub properties: HashMap<String, Value>, // see Properties",
        "    pub bindings: HashMap<String, String>,  // binding name -> state key",
        f"    pub user_overridable: bool,             // default {str(primitive['user_visibility_override']).lower()}",
        "}",
        f"// {name} properties: {props}",
        f"// {name} bindings:   {bindings}",
    ]) + "\n"


def _placeholder(field_spec: dict) -> str:
    return f"<{field_spec['type']}>"


def cpp_interface(name: str, primitive: dict) -> str:
    def entries(fields: dict, binding: bool) -> list[str]:
        rows = []
        for key, field_spec in fields.items():
            if binding:
                value = '"<state key>"'
                note = "required" if field_spec.get("required") else "optional"
                note += f", {field_spec['type']}"
            elif "default" in field_spec:
                value, note = _json(field_spec["default"]), field_spec["type"]
            else:
                value, note = f'"{_placeholder(field_spec)}"', f"required {field_spec['type']}"
            rows.append((f"    {_json(key)}: {value}", note))
        width = max((len(text) for text, _ in rows), default=0) + 1
        last = len(rows) - 1
        return [(f"{text}," if i < last else text).ljust(width + 2) + f"// {note}"
                for i, (text, note) in enumerate(rows)]

    lines = [
        "// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)",
        "void set_blueprint_json(std::string_view blueprint_json);",
        "uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);",
        "",
        f"// One \"components\" entry of type {_json(name)} (defaults shown):",
        "{",
        '  "id": "<unique id>",',
        f'  "type": {_json(name)},',
        f'  "anchor": {_json(primitive["default_anchor"])},  // {" | ".join(primitive["anchors"])}',
        '  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},',
        '  "properties": {',
        *entries(primitive["properties"], binding=False),
        "  },",
        '  "bindings": {',
        *entries(primitive["bindings"], binding=True),
        "  },",
        f'  "user_overridable": {str(primitive["user_visibility_override"]).lower()}',
        "}",
    ]
    return "\n".join(lines) + "\n"


# --------------------------------------------------------------------------- generated tests


def _strip_includes(code: str) -> str:
    return "\n".join(line for line in code.splitlines() if not line.startswith("#include")).strip("\n")


def rust_test(examples: dict[str, str], quickstart: str) -> str:
    parts = [f"//! {GENERATED_NOTE}", "//! Every Rust snippet on the Blueprint docs site, compiled and run.", ""]
    parts += ["mod quickstart {", quickstart.rstrip("\n"), "",
              "    #[test]", "    fn runs() {",
              f"        run(|_message| {{}}, {_json(QUICKSTART_EVENT)}).unwrap();",
              "    }", "}", ""]
    for name, code in examples.items():
        parts += [f"mod {name} {{", code.rstrip("\n"), "",
                  "    #[test]", "    fn runs() {", "        main().unwrap();", "    }", "}", ""]
    return "\n".join(parts)


def cpp_test(examples: dict[str, str], quickstart: str) -> str:
    parts = [f"// {GENERATED_NOTE}", "// Every C++ snippet on the Blueprint docs site, compiled and run.", "",
             "#include <chrono>", "#include <cstdint>", "#include <cstdio>", "#include <functional>",
             "#include <string>", "", "#include <operator/operator.hpp>", "",
             "namespace quickstart {", _strip_includes(quickstart), "}  // namespace quickstart", ""]
    for name, code in examples.items():
        parts += [f"namespace {name} {{", _strip_includes(code), f"}}  // namespace {name}", ""]
    calls = [f"  if ({name}::main() != 0) return 1;" for name in examples]
    parts += ["int main() {",
              f"  quickstart::run([](const std::string&) {{}}, {_raw_cpp(QUICKSTART_EVENT)});",
              *calls,
              '  std::puts("blueprint docs examples ok");',
              "  return 0;", "}", ""]
    return "\n".join(parts)


# --------------------------------------------------------------------------- highlighting

RUST_KEYWORDS = {"as", "break", "const", "continue", "crate", "else", "enum", "fn", "for", "if", "impl",
                 "in", "let", "loop", "match", "mod", "move", "mut", "pub", "ref", "return", "self",
                 "Self", "static", "struct", "super", "trait", "true", "false", "type", "unsafe", "use",
                 "where", "while", "dyn"}
CPP_KEYWORDS = {"auto", "bool", "break", "case", "catch", "class", "const", "continue", "else", "false",
                "for", "if", "int", "namespace", "return", "static", "static_cast", "struct", "throw",
                "true", "try", "using", "void", "while", "uint64_t", "uint32_t"}
_TOKEN = re.compile(
    r'(?P<c>//[^\n]*)'
    r'|(?P<raw>R"(?P<d>\w*)\((?:.|\n)*?\)(?P=d)")'
    r'|(?P<s>"(?:\\.|[^"\\\n])*")'
    r'|(?P<pp>^#\w+[^\n]*)'
    r'|(?P<n>\b\d[\d_]*(?:\.\d+)?(?:e-?\d+)?\b)'
    r'|(?P<m>\b[a-z_]\w*!)'
    r'|(?P<id>\b[A-Za-z_]\w*\b)',
    re.M,
)


def highlight_c_like(source: str, language: str) -> str:
    keywords = RUST_KEYWORDS if language == "rust" else CPP_KEYWORDS
    out, position = [], 0
    for match in _TOKEN.finditer(source):
        out.append(html.escape(source[position:match.start()]))
        value = html.escape(match.group(0))
        css = None
        if match.group("c"):
            css = "c"
        elif match.group("raw") or match.group("s"):
            css = "s"
        elif match.group("pp"):
            css = "k"
        elif match.group("n"):
            css = "n"
        elif match.group("m"):
            css = "f"
        elif match.group("id"):
            word = match.group("id")
            following = source[match.end():match.end() + 1]
            if word in keywords:
                css = "k"
            elif word[:1].isupper():
                css = "t"
            elif following == "(":
                css = "f"
        out.append(f'<span class="{css}">{value}</span>' if css else value)
        position = match.end()
    out.append(html.escape(source[position:]))
    return "".join(out)
