#include <operator/operator.hpp>
#include <iostream>
#include <mutex>
#include <sstream>
#include <thread>
using namespace operator_sdk;
int main(int argc, char** argv) {
  if (argc != 2) return 2;
  std::optional<XrSession> owner;
  try { owner.emplace(std::string_view(argv[1])); }
  catch (const SessionError& e) { std::cout << "ERROR\t" << e.code() << '\t' << e.what() << std::endl; return 1; }
  auto& session = *owner;
  std::mutex output;
  std::vector<std::thread> workers;
  std::cout << "READY" << std::endl;
  for (std::string line; std::getline(std::cin, line);) {
    workers.emplace_back([&, line] {
      std::istringstream stream(line); std::string id, method, av, tv, body;
      std::getline(stream,id,'\t'); std::getline(stream,method,'\t'); std::getline(stream,av,'\t'); std::getline(stream,tv,'\t'); std::getline(stream,body);
      uint64_t a = std::stoull(av); int64_t ms = std::stoll(tv); int status = 0;
      std::optional<std::string> value = "";
      try {
        if (method == "start") session.start();
        else if (method == "close") session.close();
        else if (method == "is_running") value = session.is_running() ? "true" : "false";
        else if (method == "spec_hash") value = std::string(BlueprintPublisher::spec_sha256());
        else if (method == "spec_version") value = std::to_string(BlueprintPublisher::spec_version());
        else if (method == "poll_blueprint_event_envelope_json") value = session.poll_blueprint_event_envelope(ms);
        else if (method == "latest_json") { auto f = session.latest(); value = f ? std::optional<std::string>(f->json) : std::nullopt; }
        else if (method == "wait_next_json") { auto f = session.wait_next(a,ms); value = f ? std::optional<std::string>(f->json) : std::nullopt; }
        else if (method == "wait_snapshot_json") value = session.wait_snapshot(a,ms);
        else if (method == "latest_snapshot_json") value = session.latest_snapshot();
        else if (method == "host_clock_json") value = session.host_clock();
        else if (method == "frame_age_ns_json") value = std::to_string(session.frame_age_ns(body));
        else if (method == "stats_json") value = session.stats_json();
        else if (method == "poll_input_event_json") value = session.poll_input_event(ms);
        else if (method == "poll_blueprint_event_json") value = session.poll_blueprint_event(ms);
        else if (method == "set_blueprint_json") session.set_blueprint_json(body);
        else if (method == "clear_blueprint") session.clear_blueprint();
        else if (method == "publish_blueprint_state_json") session.publish_blueprint_state_json(body);
        else if (method == "update_blueprint_values_json") value = std::to_string(session.update_blueprint_values_json(body,a));
        else if (method == "streams_status_json") value = session.streams_status_json();
        else if (method == "send_streams_control_json") session.streams_control_json(body);
        else if (method == "poll_media_frame") {
          auto f = session.poll_media_frame(ms);
          if (!f) value = std::nullopt;
          else {
            value = "[" + std::to_string(f->frame_type) + ',' + std::to_string(f->flags) + ',' + std::to_string(f->pts_ns) + ',' + std::to_string(f->duration_ns) + ",[";
            for (size_t i = 0; i < f->payload.size(); ++i) { if (i) *value += ','; *value += std::to_string(f->payload[i]); }
            *value += "]]";
          }
        } else if (method == "send_media_down_frame") {
          // Test RPC carries only an array of unsigned integers plus byte array.
          // Production APIs take a typed MediaFrame, not this test encoding.
          for (char& c : body) if (c == '[' || c == ']' || c == ',') c = ' ';
          std::istringstream numbers(body); unsigned type, flags, byte; MediaFrame f;
          numbers >> type >> flags >> f.pts_ns >> f.duration_ns; f.frame_type = type; f.flags = flags;
          while (numbers >> byte) f.payload.push_back(static_cast<uint8_t>(byte));
          session.send_media_down_frame(f);
        } else throw SessionError(-3,"unknown method");
        if (!value) status = 1;
      } catch (const SessionError& e) { status = e.code(); value = e.what(); }
        catch (const std::exception& e) { status = -2; value = e.what(); }
      std::lock_guard<std::mutex> guard(output);
      std::cout << id << '\t' << status << '\t' << value.value_or("") << std::endl;
    });
  }
  session.close();
  for (auto& worker : workers) worker.join();
}
