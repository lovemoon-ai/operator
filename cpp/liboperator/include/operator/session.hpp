#pragma once
#include "operator.hpp"
#include <optional>
#include <vector>

namespace operator_sdk {
namespace detail {
inline std::string quote(std::string_view value) {
  static constexpr char hex[] = "0123456789abcdef";
  std::string out = "\"";
  for (unsigned char c : value) {
    if (c == '"' || c == '\\') { out += '\\'; out += char(c); }
    else if (c < 32) { out += "\\u00"; out += hex[c >> 4]; out += hex[c & 15]; }
    else out += char(c);
  }
  return out + '"';
}
inline std::string strings(const std::vector<std::string>& values) {
  std::string out = "[";
  for (const auto& v : values) { if (out.size() > 1) out += ','; out += quote(v); }
  return out + ']';
}
struct Bytes {
  operator_bytes_t value{};
  ~Bytes() { operator_bytes_free(value); }
  Bytes() = default;
  Bytes(const Bytes&) = delete;
  Bytes& operator=(const Bytes&) = delete;
  std::string str() const { return value.len ? std::string(reinterpret_cast<const char*>(value.data), value.len) : std::string(); }
};
inline const uint8_t* bytes(std::string_view s) { return reinterpret_cast<const uint8_t*>(s.data()); }
}
class SessionError : public Error {
 public:
  SessionError(int code, std::string message) : Error(std::move(message)), code_(code) {}
  int code() const noexcept { return code_; }
 private: int code_;
};
struct VideoFeedConfig {
  std::string name;
  uint16_t tcp_port = 12345;
  std::optional<std::string> rtsp_url;
  std::vector<std::string> command;
  std::optional<uint16_t> udp_port;
  uint32_t width = 1280, height = 720, fps = 30;
  std::string transport = "tcp", codec = "h264";
  bool stereo = false;
  std::string json() const {
    return "{\"name\":" + detail::quote(name) + ",\"tcp_port\":" + std::to_string(tcp_port) +
      ",\"rtsp_url\":" + (rtsp_url ? detail::quote(*rtsp_url) : "null") +
      ",\"command\":" + detail::strings(command) + ",\"udp_port\":" + (udp_port ? std::to_string(*udp_port) : "null") +
      ",\"width\":" + std::to_string(width) + ",\"height\":" + std::to_string(height) +
      ",\"fps\":" + std::to_string(fps) + ",\"transport\":" + detail::quote(transport) +
      ",\"codec\":" + detail::quote(codec) + ",\"stereo\":" + (stereo ? "true}" : "false}");
  }
};
struct BridgeConfig {
  std::string name = "pyoperator";
  uint16_t pose_port = 63901, discovery_port = 63900, pose_udp_port = 63902, telemetry_port = 63903;
  uint16_t media_up_port = 63905, media_down_port = 63906;
  std::vector<std::string> discovery_unicast_targets;
  std::vector<std::string> streams{"head", "controllers", "hands"};
  std::vector<VideoFeedConfig> video_feeds;
  // Validated CaptureStreamsConfig schema; avoids a mandatory C++ JSON dependency.
  std::string capture_streams_json = "null";
  std::string json() const {
    std::string feeds = "[";
    for (const auto& feed : video_feeds) { if (feeds.size() > 1) feeds += ','; feeds += feed.json(); }
    return "{\"name\":" + detail::quote(name) + ",\"pose_port\":" + std::to_string(pose_port) +
      ",\"discovery_port\":" + std::to_string(discovery_port) + ",\"pose_udp_port\":" + std::to_string(pose_udp_port) +
      ",\"telemetry_port\":" + std::to_string(telemetry_port) + ",\"media_up_port\":" + std::to_string(media_up_port) +
      ",\"media_down_port\":" + std::to_string(media_down_port) + ",\"discovery_unicast_targets\":" + detail::strings(discovery_unicast_targets) +
      ",\"streams\":" + detail::strings(streams) + ",\"video_feeds\":" + feeds + ']' + ",\"capture_streams\":" + capture_streams_json + '}';
  }
};
struct MediaFrame {
  uint8_t frame_type = 0; uint16_t flags = 0; uint64_t pts_ns = 0, duration_ns = 0;
  std::vector<uint8_t> payload;
};
// A complete owned JSON snapshot. Values follow the public XrStateFrame schema;
// callers may parse with their preferred JSON library without borrowed storage.
struct XrFrame { std::string json; };
class XrSession {
 public:
  explicit XrSession(const BridgeConfig& config = {}) : XrSession(config.json()) {}
  explicit XrSession(std::string_view config_json) {
    detail::Bytes error;
    check(operator_session_new(detail::bytes(config_json), config_json.size(), &handle_, &error.value), error);
  }
  ~XrSession() { operator_session_free(handle_); }
  XrSession(const XrSession&) = delete;
  XrSession& operator=(const XrSession&) = delete;
  XrSession(XrSession&& other) noexcept : handle_(std::exchange(other.handle_, nullptr)) {}
  XrSession& operator=(XrSession&& other) noexcept {
    if (this != &other) { operator_session_free(handle_); handle_ = std::exchange(other.handle_, nullptr); }
    return *this;
  }
  bool is_running() const { detail::Bytes error; bool running = false; check(operator_session_is_running(handle_, &running, &error.value), error); return running; }
  void start() const { action(operator_session_start); }
  void close() const { action(operator_session_close); }
  std::optional<XrFrame> latest() const { auto v = read(operator_session_latest_json); return v ? std::optional<XrFrame>{{std::move(*v)}} : std::nullopt; }
  std::optional<XrFrame> wait_next(uint64_t after = 0, int64_t timeout_ms = -1) const {
    auto v = wait(operator_session_wait_next_json, after, timeout_ms); return v ? std::optional<XrFrame>{{std::move(*v)}} : std::nullopt;
  }
  std::optional<std::string> wait_snapshot(uint64_t after = 0, int64_t timeout_ms = -1) const { return wait(operator_session_wait_snapshot_json, after, timeout_ms); }
  std::optional<std::string> latest_snapshot() const { return read(operator_session_latest_snapshot_json); }
  std::optional<std::string> host_clock() const { return read(operator_session_host_clock_json); }
  // Token fields may be taken from an owned snapshot JSON; no frame copy needed.
  uint64_t frame_age_ns(std::string_view token_json) const {
    detail::Bytes error; uint64_t age = 0;
    check(operator_session_frame_age_ns_json(handle_, detail::bytes(token_json), token_json.size(), &age, &error.value), error);
    return age;
  }
  std::string stats_json() const { return *read(operator_session_stats_json); }
  std::optional<std::string> streams_status_json() const { return read(operator_session_streams_status_json); }
  void set_blueprint_json(std::string_view json) const { write(operator_session_set_blueprint_json, json); }
  void clear_blueprint() const { action(operator_session_clear_blueprint); }
  void publish_blueprint_state_json(std::string_view json) const { write(operator_session_publish_blueprint_state_json, json); }
  uint64_t update_blueprint_values_json(std::string_view json, uint64_t timestamp_ns) const {
    detail::Bytes error; uint64_t seq = 0;
    check(operator_session_update_blueprint_values_json(handle_, detail::bytes(json), json.size(), timestamp_ns, &seq, &error.value), error); return seq;
  }
  void streams_control_json(std::string_view json) const { write(operator_session_streams_control_json, json); }
  std::optional<std::string> poll_blueprint_event(int64_t timeout_ms = -1) const { return poll(operator_session_poll_blueprint_event_json, timeout_ms); }
  std::optional<std::string> poll_blueprint_event_envelope(int64_t timeout_ms = -1) const { return poll(operator_session_poll_blueprint_event_envelope_json, timeout_ms); }
  std::optional<std::string> poll_input_event(int64_t timeout_ms = -1) const { return poll(operator_session_poll_input_event_json, timeout_ms); }
  std::optional<MediaFrame> poll_media_frame(int64_t timeout_ms = -1) const {
    operator_media_frame_t frame{}; detail::Bytes error, payload;
    auto status = operator_session_poll_media(handle_, timeout_ms, &frame, &error.value);
    payload.value = frame.payload; check(status, error);
    if (status == OPERATOR_EMPTY) return std::nullopt;
    MediaFrame out{frame.frame_type, frame.flags, frame.pts_ns, frame.duration_ns, {}};
    if (frame.payload.len) out.payload.assign(frame.payload.data, frame.payload.data + frame.payload.len);
    return out;
  }
  void send_media_down_frame(const MediaFrame& frame) const {
    detail::Bytes error;
    check(operator_session_send_media(handle_, frame.frame_type, frame.flags, frame.pts_ns, frame.duration_ns, frame.payload.data(), frame.payload.size(), &error.value), error);
  }
 private:
  static void check(int status, const detail::Bytes& error) { if (status < 0) throw SessionError(status, error.str()); }
  void action(int32_t (*fn)(const operator_session_t*, operator_bytes_t*)) const { detail::Bytes error; check(fn(handle_, &error.value), error); }
  void write(int32_t (*fn)(const operator_session_t*, const uint8_t*, size_t, operator_bytes_t*), std::string_view json) const {
    detail::Bytes error; check(fn(handle_, detail::bytes(json), json.size(), &error.value), error);
  }
  std::optional<std::string> read(int32_t (*fn)(const operator_session_t*, operator_bytes_t*, operator_bytes_t*)) const {
    detail::Bytes out, error; auto status = fn(handle_, &out.value, &error.value); check(status, error); return status == OPERATOR_EMPTY ? std::nullopt : std::optional<std::string>(out.str());
  }
  std::optional<std::string> wait(int32_t (*fn)(const operator_session_t*, uint64_t, int64_t, operator_bytes_t*, operator_bytes_t*), uint64_t after, int64_t ms) const {
    detail::Bytes out, error; auto status = fn(handle_, after, ms, &out.value, &error.value); check(status, error); return status == OPERATOR_EMPTY ? std::nullopt : std::optional<std::string>(out.str());
  }
  std::optional<std::string> poll(int32_t (*fn)(const operator_session_t*, int64_t, operator_bytes_t*, operator_bytes_t*), int64_t ms) const {
    detail::Bytes out, error; auto status = fn(handle_, ms, &out.value, &error.value); check(status, error); return status == OPERATOR_EMPTY ? std::nullopt : std::optional<std::string>(out.str());
  }
  operator_session_t* handle_ = nullptr;
};
}
