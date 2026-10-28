// Generated from scripts/blueprint_docs by scripts/generate_blueprint_docs.py. Do not edit.
// Every C++ snippet on the Blueprint docs site, compiled and run.

#include <chrono>
#include <cstdint>
#include <cstdio>
#include <functional>
#include <string>

#include <operator/operator.hpp>

namespace quickstart {
// `send` writes one adapter message to the xr-bridge link; `incoming` is one line it received.
void run(const std::function<void(const std::string&)>& send, const std::string& incoming) {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [
      {"id": "status", "type": "status_lamp", "anchor": "right_controller",
       "bindings": {"state": "robot.status"}},
      {"id": "gripper", "type": "menu_item",
       "properties": {"title": "Gripper", "action": "gripper.toggle"},
       "bindings": {"value": "gripper.enabled"}}
    ]
  })");                                                  // structure: send rarely
  send(publisher.definition_message_json());
  publisher.update_values_json(R"({"robot.status": "active", "gripper.enabled": false})", 0);
  send(publisher.state_message_json());                  // state: latest wins

  // Validated event JSON; parse it with your JSON library of choice.
  const std::string event = publisher.parse_event_message_json(incoming);
  if (event.find(R"("action":"gripper.toggle")") != std::string::npos) {
    const bool enabled = event.find(R"("value":true)") != std::string::npos;
    publisher.update_values_json(enabled ? R"({"gripper.enabled": true})"
                                         : R"({"gripper.enabled": false})", 1);
    send(publisher.state_message_json());
  }
}
}  // namespace quickstart

namespace ground_grid {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "floor",
        "type": "ground_grid",
        "properties": {
            "size": 6.0,
            "spacing": 0.5,
            "major_every": 4,
            "placement_target": "robot"
        }
    }]
  })");

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace ground_grid

namespace model_lighting {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "lighting",
        "type": "model_lighting",
        "properties": {
            "key_energy": 1.6,
            "key_color": "#fff4e8",
            "fill_energy": 0.6,
            "fill_color": "#d7e7ff"
        },
        "bindings": {"key_energy": "light.key"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "light.key": 2.0
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace model_lighting

namespace audio_cue {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "align.sound",
        "type": "audio_cue",
        "bindings": {
            "pulse": "align.pulse",
            "notes": "align.notes",
            "enabled": "align.enabled",
            "volume": "align.volume"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "align.pulse": 0,
      "align.notes": [],
      "align.enabled": true,
      "align.volume": 0.7
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace audio_cue

namespace text_input {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "prompt",
        "type": "text_input",
        "properties": {
            "title": "Prompt",
            "action": "prompt.submit",
            "placeholder": "Type a prompt",
            "max_length": 200
        },
        "bindings": {"value": "prompt.text", "available": "prompt.ready"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "prompt.ready": true,
      "prompt.text": "walk forward two steps"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace text_input

namespace choice_dialog {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "result",
        "type": "choice_dialog",
        "properties": {
            "action": "episode.resolve",
            "title": "Recording stopped",
            "choices": ["success", "failure", "discarded"],
            "button_labels": ["Success + save", "Failure + save", "Discard + delete"]
        },
        "bindings": {
            "visible": "result.visible",
            "available": "result.available",
            "request_id": "result.id",
            "text": "result.text",
            "acknowledged_request": "result.ack",
            "message": "result.message"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "result.id": "episode-42",
      "result.visible": true,
      "result.available": true,
      "result.text": "Choose the result",
      "result.ack": "",
      "result.message": ""
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace choice_dialog

namespace controller_haptic {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "align.left.haptic",
        "type": "controller_haptic",
        "properties": {"side": "left"},
        "bindings": {
            "pulse": "align.left.pulse",
            "amplitude": "align.amplitude",
            "duration_ms": "align.duration_ms",
            "enabled": "align.enabled"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "align.left.pulse": 0,
      "align.amplitude": 0.6,
      "align.duration_ms": 60,
      "align.enabled": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace controller_haptic

namespace controller_model {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "pause.left.controller",
        "type": "controller_model",
        "properties": {"side": "left", "model": "auto"},
        "bindings": {
            "pose": "pause.left.pose",
            "profile": "pause.left.profile",
            "color": "pause.color",
            "visible": "pause.visible"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "pause.left.pose": [-0.25, 1.2, -0.4, 0, 0, 0, 1],
      "pause.left.profile": "/interaction_profiles/bytedance/pico4_controller",
      "pause.color": "#99ccff",
      "pause.visible": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace controller_model

namespace hand_model {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "pause.left.hand",
        "type": "hand_model",
        "properties": {"side": "left"},
        "bindings": {
            "joints": "pause.left.joints",
            "color": "pause.color",
            "visible": "pause.visible"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "pause.left.joints": [-0.25, 1.2, -0.4, 0, 0, 0, 1, -0.25, 1.16, -0.4, 0, 0, 0, 1, -0.29, 1.19, -0.4, 0, 0, 0, 1, -0.29, 1.2049999999999998, -0.4, 0, 0, 0, 1, -0.29, 1.22, -0.4, 0, 0, 0, 1, -0.29, 1.2349999999999999, -0.4, 0, 0, 0, 1, -0.28, 1.2, -0.4, 0, 0, 0, 1, -0.28, 1.22, -0.4, 0, 0, 0, 1, -0.28, 1.24, -0.4, 0, 0, 0, 1, -0.28, 1.26, -0.4, 0, 0, 0, 1, -0.28, 1.28, -0.4, 0, 0, 0, 1, -0.26, 1.2, -0.4, 0, 0, 0, 1, -0.26, 1.22, -0.4, 0, 0, 0, 1, -0.26, 1.24, -0.4, 0, 0, 0, 1, -0.26, 1.26, -0.4, 0, 0, 0, 1, -0.26, 1.28, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.2, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.22, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.24, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.26, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.28, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.2, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.22, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.24, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.26, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.28, -0.4, 0, 0, 0, 1],
      "pause.color": "#99ccff",
      "pause.visible": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace hand_model

namespace robot_model {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "robot",
        "type": "robot_model",
        "properties": {
            "asset_sha256": "9f2c4e7a1b3d5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8",
            "asset_size": 1482112,
            "asset_port": 8765,
            "joint_names": ["hip", "knee", "ankle"]
        },
        "bindings": {
            "joint_positions": "robot.q",
            "base_pose": "robot.base",
            "sample": "robot.sample"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "robot.q": [0.35, -0.7, 0.35],
      "robot.base": [0.0, 0.8, -2.0, 0.0, 0.0, 0.0, 1.0],
      "robot.sample": 1024
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace robot_model

namespace label {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "battery",
        "type": "label",
        "anchor": "world",
        "transform": {"position": [0.0, 1.6, -2.0]},
        "properties": {"font_size": 40, "color": "#ffffff"},
        "bindings": {"text": "robot.battery_text"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "robot.battery_text": "Battery 87%"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace label

namespace status_lamp {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "robot_status",
        "type": "status_lamp",
        "anchor": "right_controller",
        "properties": {
            "colors": {"connecting": "#3b82f6"},
            "pulse_states": ["connecting", "warning"],
            "text": "Robot"
        },
        "bindings": {"state": "robot.status", "text": "robot.status_text"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "robot.status": "active",
      "robot.status_text": "Ready"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace status_lamp

namespace path {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "route",
        "type": "path",
        "properties": {"width": 0.08, "color": "#33ccff"},
        "bindings": {"points": "nav.route"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "nav.route": [0.0, 0.02, 0.0, 0.8, 0.02, -1.5, 2.4, 0.02, -2.6, 3.0, 0.02, -4.5]
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace path

namespace marker {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "goal",
        "type": "marker",
        "properties": {
            "size": 0.3,
            "pulse": true,
            "shape": "pin",
            "text": "Goal A"
        },
        "bindings": {"position": "nav.goal"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "nav.goal": [3.0, 0.0, -4.5]
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace marker

namespace menu_item {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "gripper_toggle",
        "type": "menu_item",
        "properties": {
            "title": "Gripper",
            "action": "gripper.toggle",
            "locked_text": "Enable",
            "unlocked_text": "Disable"
        },
        "bindings": {"value": "gripper.enabled", "available": "gripper.ready"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "gripper.enabled": false,
      "gripper.ready": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace menu_item

namespace menu_action {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "rec.toggle",
        "type": "menu_action",
        "properties": {
            "action": "rec.toggle",
            "text": "Start recording",
            "style": "primary",
            "order": 10
        },
        "bindings": {
            "text": "rec.text",
            "highlight": "rec.active",
            "intent": "rec.intent",
            "ack_sequence": "ui.ack.sequence",
            "ack_result": "ui.ack.result",
            "ack_text": "ui.ack.text"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "rec.text": "Start recording",
      "rec.intent": "start",
      "rec.active": false
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace menu_action

namespace menu_select {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "task",
        "type": "menu_select",
        "properties": {
            "title": "Task",
            "action": "task.select",
            "dialog_title": "Choose a task"
        },
        "bindings": {
            "options": "task.options",
            "value": "task.current",
            "available": "task.ready"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "task.options": ["Pick cup", "Open drawer", "Wipe table"],
      "task.current": "",
      "task.ready": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace menu_select

namespace controller_menu {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "arm_menu",
        "type": "controller_menu",
        "properties": {
            "title": "Arm power",
            "action": "arm.power",
            "secondary_action": "arm.reset",
            "secondary_text": "Reset"
        },
        "bindings": {"value": "arm.powered", "detail": "arm.detail"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"json({
      "arm.powered": true,
      "arm.detail": "Joint 3 warm (61 °C)"
  })json", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace controller_menu

namespace input_binding {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "reset_hold",
        "type": "input_binding",
        "properties": {
            "action": "robot.reset",
            "hold_seconds": 1.0,
            "target_component": "robot"
        },
        "bindings": {
            "available": "reset.available",
            "required": "reset.required",
            "acknowledged_request": "reset.ack",
            "success": "reset.ok"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "reset.available": true,
      "reset.required": false,
      "reset.ack": "req-7f3a",
      "reset.ok": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace input_binding

namespace palm_menu {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "teleop_lock",
        "type": "palm_menu",
        "anchor": "left_palm",
        "properties": {"title": "Teleop", "action": "teleop.lock"},
        "bindings": {"value": "teleop.unlocked"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "teleop.unlocked": false
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace palm_menu

namespace countdown {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "rec.countdown",
        "type": "countdown",
        "bindings": {
            "active": "cd.active",
            "remaining_ms": "cd.remaining_ms",
            "sample": "cd.sample",
            "total_ms": "cd.total_ms",
            "text": "cd.text",
            "cancel_hint": "cd.hint",
            "outcome": "cd.outcome",
            "outcome_text": "cd.outcome_text"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "cd.active": true,
      "cd.remaining_ms": 1800,
      "cd.total_ms": 3000,
      "cd.sample": 17,
      "cd.text": "Start recording",
      "cd.hint": "Press again to cancel"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace countdown

namespace hand_joystick {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "walk",
        "type": "hand_joystick",
        "properties": {"side": "left"},
        "bindings": {
            "active": "walk.active",
            "origin": "walk.origin",
            "frame": "walk.frame",
            "axes": "walk.axes",
            "sample": "walk.sample",
            "displacement": "walk.displacement",
            "text": "walk.text"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "walk.active": true,
      "walk.origin": [0.12, 1.05, -0.32],
      "walk.frame": [0.0, 0.0, 0.0, 1.0],
      "walk.displacement": [0.02, 0.0, -0.05],
      "walk.axes": [0.0, 0.42],
      "walk.sample": 31,
      "walk.text": "0.42 m/s"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace hand_joystick

namespace fingertip_tactile {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "touch",
        "type": "fingertip_tactile",
        "bindings": {
            "left_normal": "tactile.left.normal",
            "left_tangential": "tactile.left.tangential",
            "left_direction": "tactile.left.direction",
            "left_proximity": "tactile.left.proximity",
            "left_status": "tactile.left.status",
            "sample": "tactile.seq"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "tactile.left.normal": [65535, 4000, 100, 0, 0],
      "tactile.left.tangential": [1200, 200, 0, 0, 0],
      "tactile.left.direction": [0.0, 90.0, 0.0, 0.0, 0.0],
      "tactile.left.proximity": [0.0, 0.0, 0.2, 0.5, 0.8],
      "tactile.left.status": [0, 0, 0, 0, 0],
      "tactile.seq": 5812
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace fingertip_tactile

namespace video_panel {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "video_panel",
        "type": "video_panel",
        "properties": {"distance": 2.5, "follow_camera": true},
        "bindings": {
            "visible": "video.visible",
            "system_performance_text": "perf.text",
            "status_state": "rec.state",
            "status_text": "rec.text"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "video.visible": false,
      "rec.state": "recording",
      "rec.text": "REC 00:42",
      "perf.text": "Control loop 72 Hz · 18 ms"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace video_panel

namespace controller_help {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "controller_help",
        "type": "controller_help",
        "properties": {"settings_label": "Controller help"},
        "bindings": {"visible": "ui.show_help"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "ui.show_help": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace controller_help

namespace control_frame {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "control_frame",
        "type": "control_frame",
        "properties": {"settings_label": "Control frame"}
    }]
  })");

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace control_frame

namespace operation_trajectory {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "operation_trajectory",
        "type": "operation_trajectory",
        "properties": {"settings_label": "Operation trajectory"},
        "bindings": {"visible": "ui.show_trail"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "ui.show_trail": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace operation_trajectory

namespace dense_map {
int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "dense_map",
        "type": "dense_map",
        "properties": {
            "scale": 0.2,
            "distance": 1.0,
            "height_below_head": 0.3,
            "display": "minimap"
        },
        "bindings": {"display": "map.display"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "map.display": "minimap"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
}  // namespace dense_map

int main() {
  quickstart::run([](const std::string&) {}, R"({"type":"BlueprintEvent","event":{"schema":"operator.blueprint_event.v1","blueprint_id":"demo","blueprint_revision":1,"sequence":1,"timestamp_ns":1,"component_id":"gripper","action":"gripper.toggle","value":true}})");
  if (ground_grid::main() != 0) return 1;
  if (model_lighting::main() != 0) return 1;
  if (audio_cue::main() != 0) return 1;
  if (text_input::main() != 0) return 1;
  if (choice_dialog::main() != 0) return 1;
  if (controller_haptic::main() != 0) return 1;
  if (controller_model::main() != 0) return 1;
  if (hand_model::main() != 0) return 1;
  if (robot_model::main() != 0) return 1;
  if (label::main() != 0) return 1;
  if (status_lamp::main() != 0) return 1;
  if (path::main() != 0) return 1;
  if (marker::main() != 0) return 1;
  if (menu_item::main() != 0) return 1;
  if (menu_action::main() != 0) return 1;
  if (menu_select::main() != 0) return 1;
  if (controller_menu::main() != 0) return 1;
  if (input_binding::main() != 0) return 1;
  if (palm_menu::main() != 0) return 1;
  if (countdown::main() != 0) return 1;
  if (hand_joystick::main() != 0) return 1;
  if (fingertip_tactile::main() != 0) return 1;
  if (video_panel::main() != 0) return 1;
  if (controller_help::main() != 0) return 1;
  if (control_frame::main() != 0) return 1;
  if (operation_trajectory::main() != 0) return 1;
  if (dense_map::main() != 0) return 1;
  std::puts("blueprint docs examples ok");
  return 0;
}
