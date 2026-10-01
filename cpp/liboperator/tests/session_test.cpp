#include <operator/operator.hpp>
#include <cassert>
#include <future>
int main() {
  operator_sdk::BridgeConfig config;
  config.pose_port = config.pose_udp_port = config.telemetry_port = config.discovery_port = 0;
  operator_sdk::XrSession session(config);
  assert(!session.latest());
  try { session.wait_next(0,-2); assert(false); }
  catch (const operator_sdk::SessionError& error) { assert(error.code() == OPERATOR_INVALID); }
  session.start(); session.start();
  auto wait = std::async(std::launch::async, [&] { return session.wait_next(); });
  session.close(); session.close();
  assert(wait.wait_for(std::chrono::seconds(2)) == std::future_status::ready);
  assert(!wait.get());
  session.start();
  operator_sdk::XrSession moved(std::move(session));
  // moved owns shutdown on destruction.
}
