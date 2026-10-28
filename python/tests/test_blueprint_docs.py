"""The static Blueprint docs site must match the Blueprint source of truth."""

from __future__ import annotations

import importlib.util
from pathlib import Path
import re
import subprocess
import sys
import unittest

from operator_xr.blueprint import Blueprint, BlueprintComponent, SUPPORTED_PRIMITIVES
from operator_xr._blueprint_spec import PRIMITIVES, SPEC_SHA256

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/generate_blueprint_docs.py"
SITE = ROOT / "docs/blueprint"
DOCS_SRC = ROOT / "scripts/blueprint_docs"


def _load_generator():
    spec = importlib.util.spec_from_file_location("generate_blueprint_docs", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


class BlueprintDocsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.generator = _load_generator()
        cls.data = cls.generator.collect()

    def test_fstring_highlighting_is_stable_across_python_versions(self) -> None:
        import html
        for source in ['f"hello {name}"', 'f"outer {f\'inner {name}\'}"', 'f"{{escaped}} {value!r:>10}"']:
            with self.subTest(source=source):
                self.assertEqual(self.generator.highlight_python(source),
                                 '<span class="s">' + html.escape(source) + '</span>')

    def test_generated_site_is_current(self) -> None:
        result = subprocess.run(
            [sys.executable, str(SCRIPT), "--check"],
            cwd=ROOT, capture_output=True, text=True, check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_component_list_matches_runtime_spec(self) -> None:
        documented = [c["name"] for c in self.data["components"]]
        self.assertEqual(documented, list(PRIMITIVES))
        self.assertEqual(set(documented), set(SUPPORTED_PRIMITIVES))
        self.assertEqual(self.data["digest"], SPEC_SHA256)

    def test_site_files_list_every_component(self) -> None:
        expected = set(PRIMITIVES)
        pages = {path.stem for path in (SITE / "components").glob("*.md")}
        self.assertEqual(pages, expected)
        llms = (SITE / "llms.txt").read_text(encoding="utf-8")
        self.assertTrue(llms.startswith("# "))
        self.assertEqual(set(re.findall(r"\]\(components/([a-z0-9_]+)\.md\)", llms)), expected)
        index = (SITE / "index.html").read_text(encoding="utf-8")
        self.assertEqual(set(re.findall(r'<section class="component" id="([a-z0-9_]+)"', index)), expected)
        pictures = {path.stem for path in (SITE / "illustrations").glob("*.svg")}
        self.assertEqual(pictures, expected)
        self.assertEqual(set(re.findall(r'<img src="illustrations/([a-z0-9_]+)\.svg"', index)), expected)
        full = (SITE / "llms-full.txt").read_text(encoding="utf-8")
        self.assertEqual(set(re.findall(r"^# `([a-z0-9_]+)`$", full, re.M)), expected)

    def test_documented_fields_match_spec(self) -> None:
        for component in self.data["components"]:
            primitive = PRIMITIVES[component["name"]]
            with self.subTest(component=component["name"]):
                self.assertEqual(
                    [row[0] for row in self.generator.property_rows(component)],
                    list(primitive["properties"]),
                )
                self.assertEqual(
                    [row[0] for row in self.generator.binding_rows(component)],
                    list(primitive["bindings"]),
                )

    def test_every_component_has_a_documented_builder(self) -> None:
        for name in PRIMITIVES:
            with self.subTest(component=name):
                builder = getattr(BlueprintComponent, name)
                self.assertTrue((builder.__doc__ or "").strip())

    def test_minimal_declarations_are_valid(self) -> None:
        for component in self.data["components"]:
            example = component["example"]
            with self.subTest(component=component["name"]):
                BlueprintComponent(
                    id=example["id"],
                    type=example["type"],
                    anchor=example["anchor"],
                    properties=example["properties"],
                    bindings=example["bindings"],
                    user_overridable=example["user_overridable"],
                )

    def test_examples_build_valid_components_and_state(self) -> None:
        for name in PRIMITIVES:
            path = DOCS_SRC / "examples" / f"{name}.py"
            with self.subTest(component=name):
                namespace: dict = {}
                exec(compile(path.read_text(encoding="utf-8"), str(path), "exec"), namespace)
                component = namespace["component"]
                self.assertIsInstance(component, BlueprintComponent)
                self.assertEqual(component.type, name)
                blueprint = Blueprint(blueprint_id=f"docs.{name}", components=(component,))
                blueprint.validate_state_values(namespace["state"])

    def test_every_component_has_three_languages(self) -> None:
        rust = (ROOT / "rust/crates/operator/tests/blueprint_docs_examples.rs").read_text(encoding="utf-8")
        cpp = (ROOT / "cpp/liboperator/tests/blueprint_docs_examples_test.cpp").read_text(encoding="utf-8")
        index = (SITE / "index.html").read_text(encoding="utf-8")
        for component in self.data["components"]:
            name = component["name"]
            with self.subTest(component=name):
                for field in ("code", "interface"):
                    self.assertEqual(set(component[field]), {"python", "rust", "cpp"})
                self.assertIn(f'"type": "{name}"', component["code"]["rust"])
                self.assertIn(f'"type": "{name}"', component["code"]["cpp"])
                self.assertIn(component["code"]["rust"].rstrip("\n"), rust)
                self.assertIn(f"mod {name} {{", rust)
                self.assertIn(f"namespace {name} {{", cpp)
        # Python is the default tab everywhere.
        self.assertNotIn('class="tab active" data-lang="rust"', index)
        self.assertNotIn('class="tab active" data-lang="cpp"', index)
        self.assertEqual(index.count('class="tab active" data-lang="python"'),
                         index.count('class="code-tabs"'))

    def test_quickstart_compiles(self) -> None:
        path = DOCS_SRC / "quickstart.py"
        compile(path.read_text(encoding="utf-8"), str(path), "exec")

    def test_illustrations_are_standalone_svg(self) -> None:
        for component in self.data["components"]:
            with self.subTest(component=component["name"]):
                svg = component["svg"]
                self.assertTrue(svg.startswith("<svg xmlns=\"http://www.w3.org/2000/svg\""))
                self.assertNotIn("<script", svg)
                self.assertNotIn("href=\"http", svg)


if __name__ == "__main__":
    unittest.main()
