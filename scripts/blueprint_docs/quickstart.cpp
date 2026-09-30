#include <functional>
#include <string>

#include <operator/operator.hpp>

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
