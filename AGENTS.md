# AGENTS.md

## What This Repo Is

Operator is a unified toolkit for teleoperation and egocentric data
collection.

- `rust/` - Rust crates for `teleop-protocol`, `xr-bridge`, and
  `robot-adapter`.
- `python/` - Python-first `operator_xr` package, examples, and tests.
- `xr/` - Godot 4.5 Android XR client APK. It runs in-headset.
- `web/` - local ingest and review app for egocentric recordings.
- `claw/` - current architecture documentation.
- Examples (LightNav, Live Feed, Light-O1, SO-101 sim and real arms, BrainCo
  Revo2, whole-body control) are separate projects outside this repository that
  depend on `operator-xr` 1.x; `python/examples/` keeps the SDK's own samples.

## XR Side

Run from `xr/`. First Android export can take more than 10 minutes, so run
long builds in the background when useful. The build invokes
`godot --headless` for export only; do not use desktop headless mode to run or
test the XR project.

Required host state:

- `godot` on `PATH`, version 4.5.1 stable.
- matching Android export templates.
- Android platform tools on `PATH`.
- `ninja` on `PATH`. The upstream `mujoco-android` / `pinocchio-android`
  wrapper scripts hardcode `cmake -G Ninja`, and nothing in the repo installs
  it. Comes bundled with the SDK CMake package
  (`sdkmanager "cmake;3.22.1"`) or from `apt install ninja-build`.
- `cmake` 3.26 or newer on `PATH`. **Do not use the SDK's own cmake 3.22.1**:
  it cannot read NDK 28's version, so CMake applies an NDK<22 workaround that
  forces `-fuse-ld=gold` onto MuJoCo's IPO link, and the host x86_64 `ld.gold`
  dies on aarch64 (`unsupported ELF machine number 183`).
- a real Android XR device for runtime tests.

`make build-*` runs `verify-host-tools` first, which checks all of the above
and points at the SDK's bundled ninja without letting its cmake shadow yours.

Godot can still write an APK while reporting a GDScript parse failure. The
Android export targets therefore reject logs containing `SCRIPT ERROR`,
`Parse Error`, or `Could not resolve class`. After adding or rewiring any XR
script, run the relevant `make build-*` target; the presence of an APK alone is
not validation. Across dynamic GDScript boundaries (`call`, `get`, dynamically
loaded scripts, untyped dictionaries, or nullable ternaries), explicitly
declare `Variant` or the intended concrete type instead of relying on `:=`.
See `claw/lessons/008-gdscript-strict-typing-and-export-validation.md`.

```bash
make deps
make build-pico
make build-quest
make build-glassxr
make install
make install-pico
make ship-pico
make ship-quest
make log
make crash
```

The APK ships its native libraries uncompressed (`extractNativeLibs=false`) so
they mmap straight from the APK. Always install with `adb install
--no-incremental` (the `make install-*` targets already do): the default
incremental install can leave a Stored `.so` at a stale offset on reinstall,
and the loader then reads a ZIP header instead of ELF (`bad ELF magic:
504b0304`). MuJoCo fails to load and every simulated robot breaks. A stale
device can be repaired with `--no-incremental` without wiping app data, or with
`make uninstall && make install-quest`.

## Rust Side

Run from `rust/`.

```bash
cargo build --release
cargo test
```

## Architecture

### Inside Robot / Outside Robot asset boundary

- `scripts/make-robot/` (`make_robot`) is **Inside Robot only**. It generates
  headset-local robot bundles for the in-headset simulator and robot picker.
- Outside Robot, including `operator_xr` examples and Blueprint `robot_model`,
  must obtain robot assets from the connected robot/host. Do not require
  `make_robot`, `xr/assets/robots/`, APK-bundled joint tables, hardcoded model
  allowlists, or rebuilding the APK to add/change an Outside robot.
- The robot/host owns mesh and articulation descriptions and publishes a
  content-addressed model asset. Blueprint describes the asset and state
  bindings; the headset downloads, validates, caches, and renders it. Static
  assets are separate from high-rate joint/base-pose updates. Remote assets
  must be data-only, never executable Godot scenes, scripts, or shaders.
- `CLAUDE.md` links to this file; keep this boundary shared by both entry points.

### Blueprint component docs must be updated with every Blueprint change

`docs/blueprint/` is the published Blueprint component reference (HTML page,
per-component Markdown, `llms.txt`). **Any change to Blueprint must update this
documentation in the same change.** This covers adding, removing or renaming a
primitive, property, binding, event or anchor in `specs/blueprint/v1.json`;
changing a `BlueprintComponent` builder or its docstring in
`python/operator_xr/blueprint.py`; and changing a primitive's runtime behaviour.

- New primitive: add `scripts/blueprint_docs/examples/<type>.py` and a
  `draw_<type>()` illustration in `scripts/blueprint_docs/illustrations.py`,
  and give its builder a docstring.
- Changed behaviour: update the builder docstring, and the example and
  illustration when what they show is no longer accurate.
- Then run `python3 scripts/generate_blueprint_docs.py` and commit
  `docs/blueprint/` together with the generated
  `rust/crates/operator/tests/blueprint_docs_examples.rs` and
  `cpp/liboperator/tests/blueprint_docs_examples_test.cpp`.
- Verify with `python3 scripts/generate_blueprint_docs.py --check` (also run
  by `cicd/validate_xr_features.py`), `python/tests/test_blueprint_docs.py`,
  `cargo test -p operator-xr`, and the liboperator CMake tests.

See `claw/architecture/overview.md`. Historical RFC, issue, lesson, and v2
planning documents have been removed from the repo; keep architecture docs
current instead of adding new history logs.

Whenever adding a TODO document, also use the Conductor CLI to create an Issue
card in the current project's Issue board with the document path and a brief summary.

## Tests

Run device tests only on target devices. Do not create local fixtures to
replace device coverage.

```bash
bash cicd/01_rtsp_test.sh
bash cicd/02_ego_record.sh
bash cicd/03_godot_mujoco_device.sh
bash cicd/04_live_feed_e2e.sh
cd python && .venv/bin/python -m pytest -m xr_device --no-cov \
  --run-device --require-device --adb-serial SERIAL

# Teleop robot-configuration page (Inside/Outside switching, robot picker).
bash cicd/xr_module_harness.sh --suite teleop.settings
# The harness builds the "Meta Quest Test" preset by default; pass
# --platform pico to run the same suite on the "Pico Test" preset, which is
# what exercises Pico-only branches such as XRoboToolkit compatibility.
bash cicd/xr_module_harness.sh --platform pico --suite teleop.settings

# Every robot this build ships must start and render on the headset. One app
# launch per robot: instantiating several in one frame kills the renderer.
bash cicd/08_inside_robot_display.sh --screenshots /tmp/robot_shots

# Inside Robot remote retargeting, on-device against a live host service.
# Start the service and forward it to the headset first:
#   cd python && .venv/bin/python -m operator_xr serve --service retargeting --port 8000
#   adb reverse tcp:8000 tcp:8000
bash cicd/xr_module_harness.sh --suite teleop.remote
```

Inside Robot profiles come from `xr/assets/robot_profiles/*.json` and are only
offered when their assets exist. Generate a robot with
`scripts/make-robot/make_<robot>.sh` before expecting it in the picker — robot
bundles under `xr/assets/robots/` are per-checkout, not committed.

Static checks that do not run the XR runtime:

```bash
python3 scripts/version.py check
python3 cicd/validate_xr_features.py
python3 cicd/validate_xr_test_manifests.py
bash cicd/03_godot_mujoco_static.sh
```
