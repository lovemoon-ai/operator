#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct operator_blueprint_publisher_t operator_blueprint_publisher_t;
typedef struct operator_bytes_t { uint8_t* data; size_t len; size_t capacity; } operator_bytes_t;
typedef struct operator_string_view_t { const uint8_t* data; size_t len; } operator_string_view_t;

operator_string_view_t operator_blueprint_spec_sha256(void);
uint32_t operator_blueprint_spec_version(void);
operator_string_view_t operator_version(void);
operator_blueprint_publisher_t* operator_blueprint_publisher_new(void);
void operator_blueprint_publisher_free(operator_blueprint_publisher_t* value);
void operator_bytes_free(operator_bytes_t value);
bool operator_blueprint_set_json(operator_blueprint_publisher_t*, const uint8_t*, size_t, operator_bytes_t*);
bool operator_blueprint_clear(operator_blueprint_publisher_t*, operator_bytes_t*);
bool operator_blueprint_update_values_json(operator_blueprint_publisher_t*, const uint8_t*, size_t, uint64_t, uint64_t*, operator_bytes_t*);
bool operator_blueprint_definition_message_json(operator_blueprint_publisher_t*, operator_bytes_t*, operator_bytes_t*);
bool operator_blueprint_state_message_json(operator_blueprint_publisher_t*, operator_bytes_t*, operator_bytes_t*);
bool operator_blueprint_descriptor_message_json(operator_blueprint_publisher_t*, const uint8_t*, size_t, operator_bytes_t*, operator_bytes_t*);
bool operator_blueprint_parse_event_message_json(operator_blueprint_publisher_t*, const uint8_t*, size_t, operator_bytes_t*, operator_bytes_t*);

/* Session calls: 0=OK, 1=no value/timeout/stopped; negative errors below.
 * Handles permit concurrent reads, sends and close. start/close serialize.
 * free requires exclusive ownership and joins shutdown. No callbacks.
 * All output/error buffers must be empty, distinct, and freed exactly once
 * with operator_bytes_free. Returned bytes remain valid after close/free.
 * Scalar output slots are reset to zero/false before a fallible operation.
 * Input bytes are borrowed only until return. timeout_ms: -1=infinite, 0=poll.
 * Any other negative timeout is invalid. Config is BridgeConfig JSON.
 */
typedef struct operator_session_t operator_session_t;
typedef enum operator_status_t {
  OPERATOR_OK = 0, OPERATOR_EMPTY = 1, OPERATOR_INVALID = -1,
  OPERATOR_RUNTIME = -2, OPERATOR_UNSUPPORTED = -3, OPERATOR_QUEUE_FULL = -4
} operator_status_t;
typedef struct operator_media_frame_t {
  uint8_t frame_type; uint16_t flags; uint64_t pts_ns; uint64_t duration_ns;
  operator_bytes_t payload;
} operator_media_frame_t;
int32_t operator_session_new(const uint8_t*, size_t, operator_session_t**, operator_bytes_t*);
void operator_session_free(operator_session_t*);
int32_t operator_session_is_running(const operator_session_t*, bool*, operator_bytes_t*);
int32_t operator_session_start(const operator_session_t*, operator_bytes_t*);
int32_t operator_session_close(const operator_session_t*, operator_bytes_t*);
int32_t operator_session_clear_blueprint(const operator_session_t*, operator_bytes_t*);
int32_t operator_session_latest_json(const operator_session_t*, operator_bytes_t*, operator_bytes_t*);
/* Additive JSON fields/symbols; existing C struct layouts stay unchanged.
 * Clock/token domains survive close and disconnect, and expire on restart.
 * Age output is zero on error. Invalid/foreign/future tokens: OPERATOR_INVALID.
 */
int32_t operator_session_latest_snapshot_json(const operator_session_t*, operator_bytes_t*, operator_bytes_t*);
int32_t operator_session_host_clock_json(const operator_session_t*, operator_bytes_t*, operator_bytes_t*);
int32_t operator_session_frame_age_ns_json(const operator_session_t*, const uint8_t*, size_t, uint64_t*, operator_bytes_t*);
int32_t operator_session_stats_json(const operator_session_t*, operator_bytes_t*, operator_bytes_t*);
int32_t operator_session_streams_status_json(const operator_session_t*, operator_bytes_t*, operator_bytes_t*);
int32_t operator_session_wait_next_json(const operator_session_t*, uint64_t, int64_t, operator_bytes_t*, operator_bytes_t*);
int32_t operator_session_wait_snapshot_json(const operator_session_t*, uint64_t, int64_t, operator_bytes_t*, operator_bytes_t*);
int32_t operator_session_poll_blueprint_event_envelope_json(const operator_session_t*, int64_t, operator_bytes_t*, operator_bytes_t*);
int32_t operator_session_poll_blueprint_event_json(const operator_session_t*, int64_t, operator_bytes_t*, operator_bytes_t*);
int32_t operator_session_poll_input_event_json(const operator_session_t*, int64_t, operator_bytes_t*, operator_bytes_t*);
int32_t operator_session_set_blueprint_json(const operator_session_t*, const uint8_t*, size_t, operator_bytes_t*);
int32_t operator_session_publish_blueprint_state_json(const operator_session_t*, const uint8_t*, size_t, operator_bytes_t*);
int32_t operator_session_streams_control_json(const operator_session_t*, const uint8_t*, size_t, operator_bytes_t*);
int32_t operator_session_update_blueprint_values_json(const operator_session_t*, const uint8_t*, size_t, uint64_t, uint64_t*, operator_bytes_t*);
int32_t operator_session_poll_media(const operator_session_t*, int64_t, operator_media_frame_t*, operator_bytes_t*);
int32_t operator_session_send_media(const operator_session_t*, uint8_t, uint16_t, uint64_t, uint64_t, const uint8_t*, size_t, operator_bytes_t*);

#ifdef __cplusplus
}
#endif
