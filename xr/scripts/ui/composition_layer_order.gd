extends RefCounted
## OpenXR composition-layer stacking for headset UI.
##
## Composition layers are blended by the XR runtime's compositor in
## `sort_order` order, on top of the projection layer (sort 0) that carries
## every 3D mesh. Depth test, `no_depth_test`, and `render_priority` only
## order meshes inside the projection layer, so a 3D mesh can never draw
## above a positive-sort composition layer, and a composition layer is only
## above another one if its sort order is higher.
##
## Content panels (settings 2, video bar/sidecar/status 3-4, host prompts
## 6-7, ...) stay below SYSTEM_MENU. The controller / palm system menu and its
## status lamps are the user's in-hand tools and must never be covered.

## Controller menu, palm (hand) menu.
const SYSTEM_MENU := 20
## Status lamps drawn with the menus (controller lamps, wrist lamps).
const SYSTEM_INDICATOR := 21
## Blueprint `countdown`: head-locked, above even the system menu so an
## operator cannot miss that recording / teleop is about to start. Never an
## interaction target, so it cannot steal rays from the menu below it.
const COUNTDOWN := 22
## Ray-hit priority matching the visual order: when the menu overlaps any
## other panel, the ray must hit the panel the user sees on top.
const SYSTEM_MENU_INTERACTION_PRIORITY := 200
