#include <operator/operator.hpp>
#include <cassert>
#include <functional>
#include <string>
using namespace operator_sdk;
static void rejects(const std::function<void()>& f) {
  bool failed = false;
  try { f(); } catch (const Error& e) { failed = true; assert(*e.what()); }
  assert(failed);
}
int main() {
  BridgeConfig config;
  config.pose_port = config.pose_udp_port = config.telemetry_port = config.discovery_port = 0;
  config.name = "quote\"slash\\control\n\t\x01";
  config.discovery_unicast_targets = {"127.0.0.1", "::1"};
  XrSession a(config), b(config);
  assert(!a.host_clock()); assert(!a.latest_snapshot());
  rejects([&]{a.frame_age_ns("{}");});
  assert(!a.is_running()); a.start(); assert(a.is_running());
  b.start(); b = std::move(a); // assignment must close b's previous runtime
  b = std::move(b); // self-move retains ownership
  assert(b.is_running());
  rejects([&]{a.start();});
  b.close(); assert(!b.is_running());
  assert(!b.wait_snapshot(0,0)); assert(!b.poll_input_event(0));
  assert(!b.poll_blueprint_event(0)); assert(!b.poll_blueprint_event_envelope(0));
  assert(!b.streams_status_json()); assert(!b.poll_media_frame(0));
  rejects([&]{b.poll_media_frame(-2);});
  rejects([&]{b.poll_blueprint_event_envelope(-2);});
  rejects([&]{b.wait_snapshot(0,-2);});
  rejects([&]{b.set_blueprint_json("{");});
  rejects([&]{b.publish_blueprint_state_json("{");});
  rejects([&]{b.update_blueprint_values_json("{",0);});
  rejects([&]{b.streams_control_json("{");});
  rejects([&]{b.send_media_down_frame(MediaFrame{});});
  rejects([&]{XrSession bad("{");});
  for (bool rtsp : {false,true}) {
    VideoFeedConfig f; f.name="video\n\"\\"; f.udp_port=12346;
    f.stereo=true; f.codec="hevc"; f.transport="auto";
    if (rtsp) f.rtsp_url="rtsp://localhost/camera"; else f.command={"ffmpeg","-i","x"};
    auto second = f; second.name="second"; second.tcp_port=12347; second.udp_port=12348;
    config.video_feeds={f, second};
    XrSession validated(config); // validates generated configuration JSON
    assert(!validated.is_running());
  }
  BlueprintPublisher p;
  rejects([&]{p.state_message_json();});
  rejects([&]{p.set_blueprint_json("{");});
  rejects([&]{p.descriptor_message_json("{");});
  rejects([&]{p.parse_event_message_json("{");});
  BlueprintPublisher moved(std::move(p)), assigned;
  assigned = std::move(moved); assigned = std::move(assigned);
  assigned.clear();
  rejects([&]{moved.clear();});
}
