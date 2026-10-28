from operator_xr import BlueprintComponent

# Points arrive on the host's media_down stream, not in Blueprint state.
component = BlueprintComponent.dense_map(
    display="minimap",  # "world" = 1:1 around you, "minimap" = tabletop preview
    display_binding="map.display",
    properties={"scale": 0.2, "distance": 1.0, "height_below_head": 0.3},
)

state = {"map.display": "minimap"}
