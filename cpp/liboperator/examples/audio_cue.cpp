// SDK host example, no robot control or APK installation.
// This reader accepts ONLY the SDK's own canonical stats_json(), not arbitrary
// input JSON. Applications can replace it with their preferred JSON library.
#include <operator/session.hpp>
#include <chrono>
#include <iostream>
#include <regex>
#include <thread>

struct Peer {
  bool supported = false, haptics = false;
  std::string generation;
};
Peer current_peer(const operator_sdk::XrSession& session) {
  const std::string json = session.stats_json();
  const auto flag = [&](const char* key) {
    return json.find(std::string("\"") + key + "\":true") != std::string::npos;
  };
  const auto first = json.find("\"peer_capabilities\":[");
  const auto last = first == std::string::npos ? first : json.find(']', first);
  const std::string caps = last == std::string::npos ? "" : json.substr(first, last-first);
  const auto has = [&](const char* capability) {
    return caps.find(std::string("\"") + capability + "\"") != std::string::npos;
  };
  const auto number = [&](const char* key) -> std::string {
    std::smatch m;
    return std::regex_search(json, m, std::regex(std::string("\"") + key + "\":([0-9]+)[,}]"))
      ? m[1].str() : "";
  };
  const auto generation = number("generation"), connection = number("connection_generation");
  return {flag("connected") && flag("blueprint_supported") && !generation.empty() &&
          !connection.empty() && has("blueprint_audio_cue_v1"),
          has("blueprint_controller_haptic_v1"), generation + ":" + connection};
}
std::string definition(bool haptics) {
  std::string components = R"({"id":"sound","type":"audio_cue","bindings":{"pulse":"p","notes":"notes","enabled":"enabled","volume":"volume"}})";
  if (haptics) for (const auto* side : {"left", "right"}) {
    components += ",{\"id\":\"" + std::string(side) + "\",\"type\":\"controller_haptic\","
      "\"properties\":{\"side\":\"" + side + "\",\"amplitude\":0.6,\"duration_ms\":60},"
      "\"bindings\":{\"pulse\":\"" + side + ".pulse\"}}";
  }
  return R"({"schema":"operator.blueprint.v1","blueprint_id":"audio.demo","revision":1,"components":[)" + components + "]}";
}
int main(int argc, char** argv) {
  const bool check = argc > 1 && std::string(argv[1]) == "--check";
  const bool once = argc > 1 && std::string(argv[1]) == "--once";
  operator_sdk::XrSession session;
  if (check) {
    // Actual offline stats must never establish capability support.
    if (current_peer(session).supported) return 1;
    operator_sdk::BlueprintPublisher publisher;
    publisher.set_blueprint_json(definition(true));
    publisher.update_values_json(R"({"p":0,"notes":[],"enabled":true,"volume":0.7,"left.pulse":0,"right.pulse":0})", 0);
    publisher.update_values_json(R"({"p":1,"notes":["do","re","mi","fa"]})", 1);
    publisher.update_values_json(R"({"p":2,"notes":[]})", 2);
    publisher.update_values_json(R"({"p":3,"notes":["low"],"enabled":false})", 3);
    std::cout << "Host contract checks passed; no headset coverage\n";
    return 0;
  }
  session.start();
  std::string completed;
  for (;;) {
    const auto peer = current_peer(session);
    if (!peer.supported || peer.generation == completed) {
      std::this_thread::sleep_for(std::chrono::milliseconds(100)); continue;
    }
    session.set_blueprint_json(definition(peer.haptics));
    const auto update = [&](int pulse, const std::string& notes, bool enabled, double volume) {
      std::string values = "{\"p\":" + std::to_string(pulse) + ",\"notes\":" + notes +
        ",\"enabled\":" + (enabled ? "true" : "false") + ",\"volume\":" + std::to_string(volume);
      if (peer.haptics) values += ",\"left.pulse\":" + std::to_string(pulse) +
                                 ",\"right.pulse\":" + std::to_string(pulse);
      const auto now = std::chrono::system_clock::now().time_since_epoch();
      session.update_blueprint_values_json(values + "}",
        std::chrono::duration_cast<std::chrono::nanoseconds>(now).count());
    };
    update(0, "[]", true, .7); // SILENT baseline for each new generation.
    const char* batches[] = {R"(["do"])", R"(["do","re","mi","fa"])", "[]",
                            R"(["low"])", R"(["fa"])", R"(["mi"])", R"(["re"])"};
    bool interrupted = false;
    for (int i = 0; i < 7; ++i) {
      for (int tick = 0; tick < 50; ++tick) {
        const auto latest = current_peer(session);
        if (!latest.supported || latest.generation != peer.generation) {
          interrupted = true; break;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(20));
      }
      if (interrupted) break;
      update(i+1, batches[i], i != 4, i == 5 ? 0. : .7);
      std::cout << "Requested " << batches[i] << "; local mute wins\n";
    }
    if (interrupted) continue; // Re-evaluate real Hello and start a fresh baseline.
    std::this_thread::sleep_for(std::chrono::milliseconds(500));
    session.clear_blueprint();
    completed = peer.generation;
    if (once) break;
  }
  session.close();
}
