#!/usr/bin/env python3
"""Vendor fixed WebXR assets: --source <checkout>; --check verifies offline hashes."""
import argparse
import hashlib
import json
import shutil
import struct
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / "xr/assets/blueprint_input"
REVISION = "f4992299601614adbfefd398dc8e281556bb7444"
REPOSITORY = "https://github.com/immersive-web/webxr-input-profiles"
MODELS = {
    "pico_4": "pico-4", "pico_4_ultra": "pico-4u",
    "quest_2": "oculus-touch-v3", "quest_3": "meta-quest-touch-plus",
    "quest_3s": "meta-quest-touch-plus-v2", "quest_pro": "meta-quest-touch-pro",
    "generic": "generic-trigger", "hand": "generic-hand",
}
PROFILES = {
    "/interaction_profiles/bytedance/pico4_controller": "pico_4",
    "/interaction_profiles/bytedance/pico4s_controller": "pico_4_ultra",
    "/interaction_profiles/oculus/touch_controller": "quest_2",
    "/interaction_profiles/meta/touch_controller_plus": "quest_3",
    "/interaction_profiles/facebook/touch_controller_pro": "quest_pro",
}

def digest(data):
    return hashlib.sha256(data).hexdigest()

def check():
    manifest = json.loads((DEST / "manifest.json").read_text())
    assert manifest["revision"] == REVISION and manifest["profiles"] == PROFILES
    assert set(manifest["models"]) == set(MODELS)
    for model, sides in manifest["models"].items():
        assert set(sides) == {"left", "right"}
        for entry in sides.values():
            data = (DEST / entry["file"]).read_bytes()
            assert digest(data) == entry["sha256"], entry["file"]
            assert data[:4] == b"glTF"
            size = struct.unpack_from("<I", data, 12)[0]
            doc = json.loads(data[20:20 + size])
            assert all(not b.get("uri") for b in doc.get("buffers", []))
            assert all(not i.get("uri") for i in doc.get("images", []))
            assert not doc.get("extensionsRequired"), entry["file"]
            if model == "hand":
                assert len(doc["skins"][0]["joints"]) == 25
    assert digest((DEST / "LICENSE.txt").read_bytes()) == manifest["license_sha256"]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.check:
        check()
        print("Blueprint input models: 16 offline assets and license verified")
        return
    if not args.source:
        parser.error("--source required")
    actual = subprocess.check_output(
        ["git", "-C", str(args.source), "rev-parse", "HEAD"], text=True).strip()
    if actual != REVISION:
        parser.error(f"source revision must be {REVISION}, got {actual}")
    DEST.mkdir(parents=True, exist_ok=True)
    package = args.source / "packages/assets"
    license_bytes = (package / "LICENSE.md").read_bytes()
    (DEST / "LICENSE.txt").write_bytes(license_bytes)
    manifest = {
        "repository": REPOSITORY, "revision": REVISION, "license": "MIT",
        "license_sha256": digest(license_bytes), "profiles": PROFILES,
        "coordinate_adaptation": (
            "Original glTF metre/Y-up/right-handed transforms and textures retained. "
            "Controller scene origin is WebXR grip space; no host offsets. "
            "Hand spatial joint axes follow WebXR/OpenXR; imported inverse binds retained; "
            "APK converts absolute joint targets to skeleton parent-local poses."),
        "registration_status": "Device visual registration NOT YET VERIFIED",
        "profile_ambiguity": (
            "oculus/touch_controller does not uniquely identify Quest 2; "
            "meta/touch_controller_plus does not distinguish Quest 3/3S. "
            "auto chooses quest_2/quest_3; use explicit model for known hardware."),
        "models": {},
    }
    for model, profile in MODELS.items():
        manifest["models"][model] = {}
        for side in ("left", "right"):
            source = package / "profiles" / profile / f"{side}.glb"
            filename = f"{model}_{side}.glb"
            shutil.copyfile(source, DEST / filename)
            manifest["models"][model][side] = {
                "file": filename, "sha256": digest(source.read_bytes()),
                "source": f"{REPOSITORY}/blob/{REVISION}/packages/assets/profiles/{profile}/{side}.glb",
            }
    (DEST / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    check()

if __name__ == "__main__":
    main()
