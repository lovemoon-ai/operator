"""The static Blueprint docs site must match the Blueprint source of truth."""

from __future__ import annotations

import importlib.util
from pathlib import Path
import re
import subprocess
import sys
import unittest

from operator_xr.blueprint import BlueprintComponent, SUPPORTED_PRIMITIVES
from operator_xr._blueprint_spec import PRIMITIVES, SPEC_SHA256

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/generate_blueprint_docs.py"
SITE = ROOT / "docs/blueprint"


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


if __name__ == "__main__":
    unittest.main()
