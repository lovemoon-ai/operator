# Common SDK host acceptance

Run `run_coverage.sh` from a Linux SDK checkout. It fails on any test failure,
error or skip in the common SDK suite, and on coverage below **95%**, separately
for executable source lines, branch outcomes, and public callable entry points.
It does not run or replace headset/robot release QA.

Requirements: Rust with `llvm-tools-preview`, `cargo-llvm-cov` (validated with
0.9.1), Clang and its matching `llvm-cov`/`llvm-profdata`, GCC, CMake/CTest 3.21+,
and Python with the package's test dependencies. Populate Cargo's locked cache
first (`cd rust && cargo fetch --locked`); builds run offline. Rust branch
instrumentation currently needs `RUSTC_BOOTSTRAP=1`, scoped to this test build.
It is not used in release artifacts.

```bash
export SDK_TEST_PYTHON="$PWD/python/.venv/bin/python"
export SDK_COVERAGE_OUT="/tmp/operator-xr-sdk-coverage-$(date +%s)"
export CC=clang CXX=clang++
export CPP_LLVM_COV=llvm-cov CPP_LLVM_PROFDATA=llvm-profdata
bash tests/sdk/run_coverage.sh
```

The output directory must be new. Optional `SDK_CXX_FLAGS` supplies host-specific
Clang standard-library include/link paths. The runner builds an isolated native
extension and Python import tree; an editable install of another checkout cannot
supply the SDK. It preserves logs, JUnit XML, native profiles, per-object LLVM
JSON/LCOV, the ordinary LLVM aggregate, and `summary.json` with the exact callable
inventory and hit evidence. C++ headers are explicitly treated as project headers
so their inline implementation is instrumented. Separate consumers collect C++
coverage and Rust C ABI coverage without mixing incompatible LLVM profile formats.

## Denominators

| Group | Source scope |
|---|---|
| Python common facade | `operator_xr/{__init__,session,models,blueprint,capture}.py` |
| Rust public facade/shared session | `operator/src/{lib,session,session_config}.rs` |
| C ABI | `operator-c/src/{lib,session}.rs` |
| Python native binding | `pyoperator-native/src/lib.rs` |
| C++ facade | `include/operator/{operator,session}.hpp` |
| Socket write regression fix | `xr-bridge/src/socket_io.rs` |

Test bodies and generated fixtures are not production code. Existing inline Rust
unit tests live in `tests/unit/` to keep them out of the production denominator.
No uncovered production branch has a coverage-ignore annotation. A file with no
branches reports N/A, not a manufactured 100%.

The Rust source denominator unions executable line hits and each condition's
true/false outcome by exact source coordinates **across individual objects**.
A single `llvm-cov export` over all Rust objects can discard a test mapping for an
exported C name when the cdylib has a different function hash. For example, the
null sequence-output path of `operator_blueprint_update_values_json` is exercised
by unit tests, while the real C++ consumer uses a non-null output. Both count.
`merge_rust_coverage.py` preserves each object's raw JSON and LCOV evidence;
`rust-llvm-raw.json` preserves LLVM's unmerged summary for comparison. Source-line
union also removes duplicate lines represented by several instantiations.
Collector regression tests ensure hits cannot erase uncovered locations or inflate
the denominator into fake 100% coverage.
LLVM can warn about hash-zero placeholders for unused C++ inline methods in
individual translation units, and about an unexecuted Rust test-build variant of
an exported C name exercised in the real shared library. Raw diagnostics are
retained; the gate requires actual hit evidence and rejects missing files or
empty line/API denominators.

Public entry coverage inventories explicit public Python callables (including
context-manager/validation constructors), Rust public functions, exported C
header functions, and C++ facade methods/constructors. Data-only fields and
compiler-generated accessors/Serde implementations are exercised through model
and wire assertions but are not invented callable API entries. Entry coverage
means a body was executed; it is **not** a claim that every input combination or
concurrent schedule has been tested. The full inventory is in `summary.json`.

Python-only hosting/CLI/offline/IK/integration tools and the broader bridge/protocol
implementation are outside this common-facade gate. Their raw coverage remains
available; run the full Python host suite and Rust workspace regression separately.
Do not label this gate as 95% coverage of the entire Python distribution or repo.

## Behavioral evidence

| Contract | Shared wire/API tests and additional boundary evidence |
|---|---|
| Lifecycle, readiness, conflicts/rollback, repeat calls | inherited native lifecycle tests; `test_close_wakes_all_public_waiters_and_partial_start_rollback`; Rust `session_contract`; C++ `surface_test` |
| Atomic frames, validity, units, cursor/generations | shared lifecycle/model tests; `test_short_press_overflow_atomic_frame_and_generation`; Rust public surface |
| Timeout zero/infinite/invalid, stopped reads, async waits | shared lifecycle; `test_event_envelope_metadata_and_async_snapshot`; native surface and direct Rust/C ABI/C++ tests |
| Busy control-loop short presses, bounded drops/order | `test_short_press_overflow_atomic_frame_and_generation` |
| Blueprint identity/revision/sequence/dedup/overflow | `test_blueprint_bounded_queue_dedup_and_revision`; Blueprint schema/builder tests and generated examples |
| Event receive metadata | `test_event_envelope_metadata_and_async_snapshot` |
| Capture declaration, status/control, old peer | inherited capture tests against each public SDK driver |
| Media byte/timestamp ownership and close | `test_media_up_down_payload_and_shutdown`, including empty payload; C ABI owned-buffer tests |
| Video transport and source-process cleanup | `test_video_source_relay_and_cleanup`; direct configuration tests |
| C ABI nulls/UTF-8/JSON/output initialization/panic | `operator-c/tests/unit/{publisher,session_buffers,session_errors}.rs` |
| C++ move/self-move/destruction/error propagation | `surface_test.cpp`; isolated `abi_fault_test.cpp` tests failed allocation/empty diagnostic contracts |
| Poisoned state and teardown | `operator/tests/unit/session_faults.rs` |
| Foreign host's default SIGPIPE | independent subprocess test in `xr-bridge/tests/unit/socket_io.rs`; real C++ wire tests |
| Python result-channel welcome/connected ordering | deterministic socket-pair regression in `test_live_feed_runtime.py` (full Python suite) |

The C++ ABI fault executable uses explicitly labeled test doubles for failure
injection; other C++ tests link the actual Rust ABI. Socket peers check host wire
behavior and do not pretend to be a headset, camera decoder, or robot. Hardware,
aarch64 execution, optional external dependencies and formal release QA must be
reported separately, with skips/unavailable tests excluded from PASS counts.
