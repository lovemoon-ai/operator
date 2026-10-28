// Boundary fault injection only. Real ABI/wire behavior is covered by the
// separately linked surface and loopback tests. No device is simulated here.
#include <operator/operator.hpp>
#include <cassert>
#include <string>
static bool fail_creation = true;
static int released = 0;
extern "C" operator_blueprint_publisher_t* operator_blueprint_publisher_new() {
  return fail_creation ? nullptr : reinterpret_cast<operator_blueprint_publisher_t*>(1);
}
extern "C" void operator_blueprint_publisher_free(operator_blueprint_publisher_t* p) {
  if (p) ++released;
}
extern "C" void operator_bytes_free(operator_bytes_t b) { assert(b.len == 0); }
extern "C" bool operator_blueprint_clear(operator_blueprint_publisher_t*, operator_bytes_t* error) {
  *error = {}; return false; // ABI failed without an allocated diagnostic
}
int main() {
  bool caught = false;
  try { operator_sdk::BlueprintPublisher p; }
  catch (const operator_sdk::Error& e) { caught = std::string(e.what()).find("creating") != std::string::npos; }
  assert(caught);
  fail_creation = false;
  {
    operator_sdk::BlueprintPublisher p;
    caught = false;
    try { p.clear(); }
    catch (const operator_sdk::Error& e) { caught = std::string(e.what()) == "unknown liboperator error"; }
    assert(caught);
  }
  assert(released == 1);
}
