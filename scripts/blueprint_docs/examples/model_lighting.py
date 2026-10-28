from operator_xr import BlueprintComponent

component = BlueprintComponent.model_lighting(
    "lighting",
    key_energy_binding="light.key",
    properties={
        "key_energy": 1.6, "key_color": "#fff4e8",  # warm key light
        "fill_energy": 0.6, "fill_color": "#d7e7ff",  # cool fill light
    },
)

state = {"light.key": 2.0}
