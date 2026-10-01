#!/usr/bin/env bash
# Linux host-only SDK facade/ABI coverage. Does not satisfy device/release QA.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
# Coverage is evidence for this exact immutable source pin, never a dirty draft.
git diff --quiet HEAD --
git diff --cached --quiet --
source_commit=$(git rev-parse HEAD)
: "${SDK_COVERAGE_OUT:?Set SDK_COVERAGE_OUT to a new absolute output directory}"
: "${SDK_TEST_PYTHON:?Set SDK_TEST_PYTHON to Python with pytest, pytest-cov and host test dependencies}"
: "${CXX:=clang++}"
: "${CC:=clang}"
: "${CPP_LLVM_COV:=llvm-cov}"
: "${CPP_LLVM_PROFDATA:=llvm-profdata}"
[[ "$SDK_COVERAGE_OUT" == /* ]]
mkdir "$SDK_COVERAGE_OUT" # Reject existing profiles; never mix source mappings.
export SDK_COVERAGE_OUT
out=$SDK_COVERAGE_OUT
printf '%s\n' "$source_commit" > "$out/source-commit.txt"
printf '%s\n' "$out" > "$out/artifact-directory.txt"
export CARGO_TARGET_DIR="$out/rust-plain"
(cd rust && cargo build --locked --offline --lib -p operator-xr-c) > "$out/plain-build.log" 2>&1
cmake -S cpp/liboperator -B "$out/cpp" -DOPERATOR_XR_BUILD_TESTS=ON \
  -DOPERATOR_XR_LIBRARY="$out/rust-plain/debug/liboperator_xr.so" \
  -DCMAKE_NO_SYSTEM_FROM_IMPORTED=ON -DCMAKE_BUILD_TYPE=Debug \
  -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" \
  -DCMAKE_CXX_FLAGS="-fprofile-instr-generate -fcoverage-mapping ${SDK_CXX_FLAGS:-}" > "$out/cpp-build.log" 2>&1
cmake --build "$out/cpp" -j 4 >> "$out/cpp-build.log" 2>&1
mkdir "$out/cpp-profiles"
LLVM_PROFILE_FILE="$out/cpp-profiles/%p-%m.profraw" \
  ctest --test-dir "$out/cpp" --output-on-failure --output-junit "$out/cpp-tests.xml" > "$out/cpp-tests.log" 2>&1
export CARGO_TARGET_DIR="$out/rust"
export CARGO_LLVM_COV_TARGET_DIR="$CARGO_TARGET_DIR"
# Branch instrumentation is unstable in rustc. Opt in for this test build only.
export RUSTC_BOOTSTRAP=1
(cd rust && cargo llvm-cov show-env --sh --branch) > "$out/rust-env.sh"
source "$out/rust-env.sh"
# After show-env use normal cargo commands (nesting cargo llvm-cov can recurse).
(cd rust && cargo test --locked --offline -p operator-xr -p operator-xr-c && cargo test --locked --offline -p xr-bridge --lib) > "$out/rust-tests.log" 2>&1
(cd rust && cargo build --locked --offline --lib -p pyoperator-native -p operator-xr-c && \
 cargo build --locked --offline -p operator-xr --example session_driver) > "$out/rust-build.log" 2>&1
# Isolated Python import tree prevents editable installs elsewhere from supplying the SDK.
mkdir "$out/python"
cp -a python/operator_xr "$out/python/"
cp "$out/rust/debug/lib_native.so" "$out/python/operator_xr/_native.abi3.so"
export PYTHONPATH="$out/python:$root/tests/sdk:$root/python/tests"
export OPERATOR_RUST_DRIVER="$out/rust/debug/examples/session_driver"
cat > "$out/cpp-driver" <<'WRAPPER'
#!/usr/bin/env bash
export LLVM_PROFILE_FILE="$SDK_COVERAGE_OUT/cpp-profiles/%p-%m.profraw"
exec "$SDK_COVERAGE_OUT/cpp/liboperator-session-driver" "$@"
WRAPPER
chmod +x "$out/cpp-driver"
export OPERATOR_CPP_DRIVER="$out/cpp-driver"
export COVERAGE_FILE="$out/python.coverage"
# The final check below enforces separate 95% gates; whole-package coverage is
# deliberately not replaced by this narrower common-SDK denominator.
"$SDK_TEST_PYTHON" -m pytest -c python/pyproject.toml \
  python/tests/test_sdk_surface.py python/tests/test_models.py \
  python/tests/test_blueprint.py python/tests/test_blueprint_docs.py \
  python/tests/test_capture.py python/tests/test_session_replay.py tests/sdk \
  --junitxml="$out/sdk-tests.xml" --cov=operator_xr --cov-branch \
  --cov-report="json:$out/python.json" --cov-report= --cov-fail-under=0 > "$out/sdk-tests.log" 2>&1
# Second C++ consumer links the instrumented ABI, without mixing Clang and rustc
# profile formats in one process. The same real wire suite supplies ABI success paths.
cmake -S cpp/liboperator -B "$out/abi" -DOPERATOR_XR_BUILD_TESTS=ON \
  -DCMAKE_C_COMPILER=gcc -DCMAKE_CXX_COMPILER=g++ -DCMAKE_BUILD_TYPE=Debug \
  -DOPERATOR_XR_LIBRARY="$out/rust/debug/liboperator_xr.so" > "$out/abi-build.log" 2>&1
cmake --build "$out/abi" -j 4 >> "$out/abi-build.log" 2>&1
ctest --test-dir "$out/abi" --output-on-failure --output-junit "$out/abi-tests.xml" > "$out/abi-tests.log" 2>&1
OPERATOR_CPP_DRIVER="$out/abi/liboperator-session-driver" "$SDK_TEST_PYTHON" -m pytest \
  -c python/pyproject.toml tests/sdk --no-cov --junitxml="$out/abi-wire-tests.xml" > "$out/abi-wire-tests.log" 2>&1
(cd rust && cargo llvm-cov report --json --output-path "$out/rust-llvm-raw.json") > "$out/rust-report.log" 2>&1
"$SDK_TEST_PYTHON" tests/sdk/merge_rust_coverage.py "$out"
"$CPP_LLVM_PROFDATA" merge -sparse "$out"/cpp-profiles/*.profraw -o "$out/cpp.profdata"
objects=()
for binary in liboperator-blueprint-test liboperator-blueprint-docs-examples liboperator-session-test operator-xr-surface-test operator-xr-abi-fault-test; do
  objects+=(-object "$out/cpp/$binary")
done
"$CPP_LLVM_COV" export "$out/cpp/liboperator-session-driver" "${objects[@]}" \
  -instr-profile="$out/cpp.profdata" > "$out/cpp.json"
"$SDK_TEST_PYTHON" tests/sdk/check_coverage.py "$out" | tee "$out/summary.txt"

# Attach identity only after the unchanged numerical/test gate has passed.
"$SDK_TEST_PYTHON" - "$out" "$source_commit" <<'IDENTITY'
import json, pathlib, sys
out = pathlib.Path(sys.argv[1])
p = out / "summary.json"
value = json.loads(p.read_text())
value["source_commit"] = sys.argv[2]
value["artifact_directory"] = str(out)
p.write_text(json.dumps(value, indent=2) + "\n")
IDENTITY
# A concurrent tracked edit invalidates final-pin evidence.
[[ $(git rev-parse HEAD) == "$source_commit" ]]
git diff --quiet HEAD --
