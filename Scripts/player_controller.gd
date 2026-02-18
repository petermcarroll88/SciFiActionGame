class_name PlayerController
extends Camera3D

# Game references
@onready var game: GameManager = $".."

# Fixed camera transform
@export var camera_world_y: float = 6.0
@export var pitch_deg: float = -50.0
@export var yaw_deg: float = 0.0
@export var roll_deg: float = 0.0

# Camera projection (fov is ignored in orthographic but kept for compatibility)
@export var fov_deg: float = 80.0
@export var keep_vertical_fov: bool = true
@export var z_near_m: float = 0.1
@export var z_far_m: float = 4000.0

# Ortho zoom
@export var ortho_size_min: float = 8.0
@export var ortho_size_max: float = 16.0
@export var ortho_step: float = 0.5
@export var start_ortho_size: float = 12.0

# Input / raycast
@export var max_ray_distance: float = 2000.0
@export var ground_mask: int = 1 << 0

# Follow / lock
@export var lock_to_target: bool = true
@export var hard_lock_snap_on_toggle: bool = true
@export var follow_offset: Vector3 = Vector3(0.0, 0.0, 4.5)
@export var follow_owned_visual: bool = true
@export var cam_follow_half_life: float = 0.10
@export var cam_follow_max_speed: float = 50.0
@export var cam_warp_distance: float = 3.0

# Edge scroll
@export var edge_scroll_enabled: bool = true
@export var edge_margin_px: int = 16
@export var pan_speed_units_per_sec: float = 30.0   # baseline speed at MIN zoom
@export var pan_accel: float = 8.0
@export var require_window_focus: bool = true
@export var ignore_when_mouse_captured: bool = true
@export var disable_when_rmb_down: bool = true
@export var use_camera_axes: bool = false
@export var debug_rmb_input: bool = false
@export var debug_camera: bool = false

# Bounds
@export var clamp_to_bounds: bool = false
@export var bounds_min_xz: Vector2 = Vector2(-200.0, -200.0)
@export var bounds_max_xz: Vector2 = Vector2(200.0, 200.0)

# Character anchors
@export_node_path("Node3D") var anchor_relpath: NodePath = ^"CameraAnchor"
@export_node_path("Node3D") var muzzle_relpath: NodePath = ^"Muzzle"
var _anchor: Node3D = null
var _anchor_local_pos: Vector3 = Vector3.ZERO
var _muzzle: Node3D = null

# Debug gizmo (optional)
var _gizmo: ImmediateMesh = null
var _gizmo_instance: MeshInstance3D = null

# Runtime camera state
var _pending_target_path: NodePath = NodePath()
var _pending_lock_intent = false
var _pending_snap_on_lock = false
var _target: Node3D = null
var _vel: Vector3 = Vector3.ZERO
var _awaiting_first_state: bool = false
var _printed_debug = false
var _printed_lock_debug = false
var _printed_px_debug = false
var _cam_follow_pos: Vector3 = Vector3.ZERO
var _cam_follow_initialized: bool = false

# Setup: camera, projection, pose
func _ready() -> void:
 set_as_top_level(true)
 set_multiplayer_authority(multiplayer.get_unique_id(), true)
 scale = Vector3.ONE
 current = true
 if debug_rmb_input:
  print("[RMB DEBUG] enabled on camera ", get_path())

 # --- ORTHOGRAPHIC CAMERA ---
 projection = Camera3D.PROJECTION_ORTHOGONAL
 size = clamp(start_ortho_size, ortho_size_min, ortho_size_max)
 keep_aspect = Camera3D.KEEP_HEIGHT
 near = z_near_m
 far = z_far_m
 attributes = null
 h_offset = 0.0
 v_offset = 0.0

 rotation_degrees = Vector3(pitch_deg, yaw_deg, roll_deg)
 var p = global_position
 p.y = camera_world_y
 global_position = p
 _debug_once()

 # Input: abilities, zoom, lock toggle, right-click move (RPC + prediction helper)
func _unhandled_input(event: InputEvent) -> void:
 if event.is_action_pressed("Ability1"):
  _cast_slot(0, event)
 if event.is_action_pressed("Ability2"):
  _cast_slot(1, event)
 if event.is_action_pressed("Ability3"):
  _cast_slot(2, event)
 if event.is_action_pressed("Ability4"):
  _cast_slot(3, event)
 if event.is_action_pressed("Ability5"):
  _cast_slot(4, event)

 if event.is_action_pressed("LockCamera"):
  var want_lock = not lock_to_target
  set_locked(want_lock, true)
  if want_lock:
   var auth_id = -1
   if _target != null:
    auth_id = _target.get_multiplayer_authority()
   print("[Camera ", multiplayer.get_unique_id(), "] Locked. target=", _target, " target_auth=", auth_id)
  else:
   print("[Camera ", multiplayer.get_unique_id(), "] Unlocked. Edge scroll=", edge_scroll_enabled)

 # --- Zoom actions ---
 if event.is_action_pressed("ZoomIn"):
  _zoom_in()
 if event.is_action_pressed("ZoomOut"):
  _zoom_out()

 # RMB click-to-move
 if event is InputEventMouseButton:
  var mb2 = event as InputEventMouseButton
  if mb2.button_index == MOUSE_BUTTON_RIGHT and mb2.pressed:
   if debug_rmb_input:
    var hover = get_viewport().gui_get_hovered_control()
    var hover_path = NodePath()
    if hover:
     hover_path = hover.get_path()
    print("[RMB _unhandled] pos=", mb2.position, " handled=", get_viewport().is_input_handled(),
     " hovered=", hover_path, " mouse_mode=", Input.get_mouse_mode())
   var mouse_mode: int = Input.get_mouse_mode()
   if mouse_mode == Input.MOUSE_MODE_CAPTURED:
    if debug_rmb_input:
     print("[RMB] blocked: mouse captured")
    return
   var tgt = _raycast_ground()
   if tgt == Vector3.ZERO:
    if debug_rmb_input:
     print("[RMB] blocked: raycast missed")
    return
   print("CLIENT ", multiplayer.get_unique_id(), " request_move target=", tgt)
   _send_move_request_and_predict(tgt)

# Public: set the pawn this camera should follow
func set_follow_target(pawn_path: NodePath) -> void:
 var node = get_node_or_null(pawn_path)
 if node is Node3D:
  _apply_target(node)
  return
 _pending_target_path = pawn_path
 _resolve_target_when_ready()

# Deferred resolver: wait for the pawn to exist, then bind
func _resolve_target_when_ready() -> void:
 for i in range(120):
  await get_tree().process_frame
  if _pending_target_path == NodePath():
   return
  var node = get_node_or_null(_pending_target_path)
  if node is Node3D:
   _pending_target_path = NodePath()
   _apply_target(node)
   return
 push_warning("set_follow_target: timed out waiting for %s" % [_pending_target_path])

# Apply: wire target, anchor, muzzle, and lock state
func _apply_target(node: Node3D) -> void:
 _target = node
 _anchor = null
 _muzzle = null
 _anchor_local_pos = Vector3.ZERO
 _bind_anchor_and_muzzle_async()
 _awaiting_first_state = not multiplayer.is_server()
 if _target.has_signal(&"first_state"):
  var sig: Signal = _target.first_state
  if sig.is_connected(_on_target_first_state):
   sig.disconnect(_on_target_first_state)
  sig.connect(_on_target_first_state)
 if _pending_lock_intent:
  var snap = _pending_snap_on_lock
  _pending_lock_intent = false
  _pending_snap_on_lock = false
  set_locked(true, snap)
 if debug_camera:
  print("[Cam ", multiplayer.get_unique_id(), "] anchor path=", anchor_relpath)

# First net state arrived: compute anchor and snap if locked
func _on_target_first_state() -> void:
 _awaiting_first_state = false
 _compute_anchor_local()
 await get_tree().process_frame
 if lock_to_target and is_instance_valid(_target):
  _snap_to_target()

# Lock/unlock follow and optional snap
func set_locked(locked: bool, snap: bool = false) -> void:
 if locked and _target == null:
  _pending_lock_intent = true
  _pending_snap_on_lock = _pending_snap_on_lock or snap or hard_lock_snap_on_toggle
  return
 if locked == lock_to_target:
  edge_scroll_enabled = not lock_to_target
  if locked and _target and (snap or hard_lock_snap_on_toggle) and (multiplayer.is_server() or not _awaiting_first_state):
   call_deferred("_snap_to_target")
  return
 lock_to_target = locked
 if lock_to_target:
  edge_scroll_enabled = false
  if _target and (snap or hard_lock_snap_on_toggle) and (multiplayer.is_server() or not _awaiting_first_state):
   _snap_to_target()
 else:
  edge_scroll_enabled = true

# Frame tick: follow or edge-scroll, clamp, ensure current
func _process(dt: float) -> void:
 if not is_current():
  current = true
 if lock_to_target and _target != null:
  _apply_follow(dt)
 else:
  _update_edge_scroll(dt)
 var pose = _build_pose(global_position)
 global_transform = pose
 if clamp_to_bounds:
  var p = global_position
  p.x = clamp(p.x, bounds_min_xz.x, bounds_max_xz.x)
  p.z = clamp(p.z, bounds_min_xz.y, bounds_max_xz.y)
  global_position = p
 var active = get_viewport().get_camera_3d()
 if active != self:
  current = true
  push_warning("Another camera stole current this frame: " + str(active))

# Follow: exact placement when locked
func _apply_follow(dt: float) -> void:
 if _target == null:
  return

 var a = _anchor_world()
 var desired = Vector3(a.x + follow_offset.x, camera_world_y, a.z + follow_offset.z)

 if not _cam_follow_initialized:
  _cam_follow_pos = desired
  _cam_follow_initialized = true
 else:
  var delta: Vector3 = desired - _cam_follow_pos

  if delta.length() > cam_warp_distance:
   _cam_follow_pos = desired
  else:
   var hl: float = max(0.0001, cam_follow_half_life)
   var k: float = 1.0 - pow(0.5, dt / hl)
   var step: Vector3 = delta * k

   var max_step: float = max(0.0, cam_follow_max_speed) * dt
   var step_len: float = step.length()
   if step_len > max_step and step_len > 0.0:
    step = delta.normalized() * max_step

   _cam_follow_pos += step

 global_transform = _build_pose(_cam_follow_pos)

# Snap once to the target anchor
func _snap_to_target() -> void:
 if _target == null:
  return
 var a = _anchor_world()
 var expect = Vector3(a.x + follow_offset.x, camera_world_y, a.z + follow_offset.z)
 _cam_follow_pos = expect
 _cam_follow_initialized = true
 global_transform = _build_pose(expect)
 if not _printed_lock_debug and debug_camera:
  _printed_lock_debug = true
  var dist = global_position.distance_to(Vector3(a.x, camera_world_y, a.z))
  print("[Cam ", multiplayer.get_unique_id(), "] LOCKED pose=", global_position,
        " anchor=", a, " dist_to_anchor=", dist, " (y fixed)")
  _print_pixels_per_meter(a)
 _verify_snap_next_frame(expect)

# Verify snap held through next frame
func _verify_snap_next_frame(expect: Vector3) -> void:
 await get_tree().process_frame
 if global_position.distance_to(expect) > 0.02:
  push_warning("Camera snap was overwritten this frame by another script/transform.")

# Build exact transform from current XZ and fixed angles
func _build_pose(pos: Vector3) -> Transform3D:
 var p_basis = Basis.from_euler(Vector3(deg_to_rad(pitch_deg), deg_to_rad(yaw_deg), deg_to_rad(roll_deg)))
 return Transform3D(p_basis, Vector3(pos.x, camera_world_y, pos.z))

# Edge-scroll pan with acceleration and damping (speed scales with zoom)
func _update_edge_scroll(dt: float) -> void:
 if not edge_scroll_enabled \
  or (require_window_focus and not DisplayServer.window_is_focused()) \
  or (ignore_when_mouse_captured and Input.get_mouse_mode() != Input.MOUSE_MODE_VISIBLE) \
  or (disable_when_rmb_down and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)):
  _dampen_to_stop(dt)
  return
 var vp = get_viewport()
 if vp == null:
  _dampen_to_stop(dt)
  return
 var rect = vp.get_visible_rect()
 var window_size = rect.size
 if window_size.x <= 0 or window_size.y <= 0:
  _dampen_to_stop(dt)
  return
 var mouse = vp.get_mouse_position()
 var deflect_x = 0.0
 var deflect_z = 0.0
 if mouse.x <= float(edge_margin_px):
  deflect_x = -_edge_factor(mouse.x, edge_margin_px)
 elif mouse.x >= float(window_size.x - edge_margin_px):
  deflect_x = _edge_factor(float(window_size.x) - mouse.x, edge_margin_px)
 if mouse.y <= float(edge_margin_px):
  deflect_z = -_edge_factor(mouse.y, edge_margin_px)
 elif mouse.y >= float(window_size.y - edge_margin_px):
  deflect_z = _edge_factor(float(window_size.y) - mouse.y, edge_margin_px)
 if abs(deflect_x) < 0.001 and abs(deflect_z) < 0.001:
  _dampen_to_stop(dt)
  return

 var right: Vector3
 var forward: Vector3
 if use_camera_axes:
  right = global_transform.basis.x
  forward = global_transform.basis.z
 else:
  right = Vector3.RIGHT
  forward = -Vector3.FORWARD
 right.y = 0.0
 forward.y = 0.0
 if right.length() > 0.0001:
  right = right.normalized()
 if forward.length() > 0.0001:
  forward = forward.normalized()
 var desired_dir = right * deflect_x + forward * deflect_z
 if desired_dir.length() > 0.0001:
  desired_dir = desired_dir.normalized()

 var speed = _effective_pan_speed()
 var desired_vel = desired_dir * speed

 var alpha : float = clamp(pan_accel * dt, 0.0, 1.0)
 _vel = _vel.lerp(desired_vel, alpha)
 var move = _vel * dt
 move.y = 0.0
 global_position += move

# Smoothly decelerate edge-scroll velocity
func _dampen_to_stop(dt: float) -> void:
 if _vel.length() < 0.001:
  _vel = Vector3.ZERO
  return
 var alpha : float = clamp(pan_accel * dt, 0.0, 1.0)
 _vel = _vel.lerp(Vector3.ZERO, alpha)

# Normalize proximity to window edge (0..1)
func _edge_factor(distance_px: float, margin_px: int) -> float:
 var m : float = max(1.0, float(margin_px))
 return 1.0 - clamp(distance_px / m, 0.0, 1.0)

# Zoom helpers
func _zoom_in() -> void:
 _apply_zoom(-ortho_step)

func _zoom_out() -> void:
 _apply_zoom(ortho_step)

func _apply_zoom(delta_size: float) -> void:
 size = clamp(size + delta_size, ortho_size_min, ortho_size_max)

func _effective_pan_speed() -> float:
 var denom = ortho_size_min
 if denom < 0.0001:
  denom = 0.0001
 return pan_speed_units_per_sec * (size / denom)

# Anchor local-space offset from pawn
func _compute_anchor_local() -> void:
 if _target == null:
  return
 var anchor = _target.get_node_or_null(anchor_relpath)
 if anchor and anchor is Node3D:
  _anchor_local_pos = (anchor as Node3D).transform.origin
 else:
  _anchor_local_pos = Vector3.ZERO

# Anchor world position (prefers bound anchor)
func _anchor_world() -> Vector3:
 if _target == null or not is_instance_valid(_target):
  return Vector3.ZERO

 if follow_owned_visual:
  var vis = _owned_pawn_visual_or_null()
  if vis != null:
   var pos = vis.global_position
   if _anchor != null and is_instance_valid(_anchor):
    var p_basis = vis.global_transform.basis
    pos += p_basis * _anchor_local_pos
   return pos

 if _anchor != null and is_instance_valid(_anchor):
  return _target.to_global(_anchor_local_pos)

 return _target.global_position

func _owned_pawn_visual_or_null() -> Node3D:
 if _target == null or not is_instance_valid(_target):
  return null
 var v = _target.get_node_or_null(^"Visual")
 if v is Node3D:
  return v
 return null

# Muzzle transform, falling back to anchor
func _muzzle_world() -> Transform3D:
 if _target and _muzzle and is_instance_valid(_muzzle):
  return _muzzle.global_transform
 return Transform3D(Basis(), _anchor_world())

# Bind anchor and muzzle nodes (retry for a few frames)
func _bind_anchor_and_muzzle_async() -> void:
 _anchor = null
 _muzzle = null
 _anchor_local_pos = Vector3.ZERO
 if _target == null:
  return
 _try_bind_anchor_and_muzzle()
 if _anchor != null and _muzzle != null:
  return
 for i in range(8):
  await get_tree().process_frame
  if _anchor != null and _muzzle != null:
   return
  _try_bind_anchor_and_muzzle()

# Attempt to bind anchor and muzzle once
func _try_bind_anchor_and_muzzle() -> void:
 if _target == null or not is_instance_valid(_target):
  return
 var a = _target.get_node_or_null(anchor_relpath)
 if a is Node3D:
  _anchor = a
  _compute_anchor_local()
 var m = _target.get_node_or_null(muzzle_relpath)
 if m is Node3D:
  _muzzle = m
 if debug_camera:
  if _anchor:
   print("[Cam ", multiplayer.get_unique_id(), "] anchor=", _anchor.get_path())
  if _muzzle:
   print("[Cam ", multiplayer.get_unique_id(), "] muzzle=", _muzzle.get_path())

# Raycast to ground under mouse
func _raycast_ground() -> Vector3:
 var mouse_pos = get_viewport().get_mouse_position()
 var from = project_ray_origin(mouse_pos)
 var dir = project_ray_normal(mouse_pos)
 var to = from + dir * max_ray_distance
 var query = PhysicsRayQueryParameters3D.create(from, to)
 query.collide_with_areas = false
 query.collision_mask = ground_mask
 var space_state = get_world_3d().direct_space_state
 var result = space_state.intersect_ray(query)
 if result.has("position"):
  return result.position
 return Vector3.ZERO

# One-time debug print on startup
func _debug_once() -> void:
 if _printed_debug:
  return
 _printed_debug = true
 var vp = get_viewport()
 var sz = Vector2.ZERO
 if vp:
  sz = vp.get_visible_rect().size
 if debug_camera:
  print("[Cam ", multiplayer.get_unique_id(), "] DIAG: ORTHO size=", size, " keep_aspect=", keep_aspect,
        " near=", near, " far=", z_far_m, " Y=", camera_world_y,
        " pitch/yaw/roll=", Vector3(pitch_deg, yaw_deg, roll_deg), " viewport=", sz)

# Print pixels-per-meter at a world anchor
func _print_pixels_per_meter(a_world: Vector3) -> void:
 if _printed_px_debug:
  return
 _printed_px_debug = true
 var p0 = unproject_position(a_world)
 var p1 = unproject_position(a_world + Vector3(1,0,0))
 var p2 = unproject_position(a_world + Vector3(0,0,1))
 var ppm_x = (p1 - p0).length()
 var ppm_z = (p2 - p0).length()
 if debug_camera:
  print("[Cam ", multiplayer.get_unique_id(), "] px_per_meter X=", ppm_x, " Z=", ppm_z)

# Ensure or update a simple 10m wire gizmo at anchor (optional)
func _ensure_gizmo(a_world: Vector3) -> void:
 if _gizmo_instance == null:
  _gizmo = ImmediateMesh.new()
  _gizmo_instance = MeshInstance3D.new()
  _gizmo_instance.mesh = _gizmo
  _gizmo_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
  _gizmo_instance.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  _gizmo_instance.visible = true
  add_child(_gizmo_instance)
 _gizmo.clear_surfaces()
 _gizmo.surface_begin(Mesh.PRIMITIVE_LINES)
 var half = 5.0
 var p = [
  Vector3(-half, 0.01, -half), Vector3( half, 0.01, -half),
  Vector3( half, 0.01, -half), Vector3( half, 0.01,  half),
  Vector3( half, 0.01,  half), Vector3(-half, 0.01,  half),
  Vector3(-half, 0.01,  half), Vector3(-half, 0.01, -half)
 ]
 for i in range(0, p.size(), 2):
  _gizmo.surface_add_vertex(p[i])
  _gizmo.surface_add_vertex(p[i+1])
 _gizmo.surface_end()
 var t = Transform3D(Basis(), Vector3(a_world.x, a_world.y, a_world.z))
 _gizmo_instance.global_transform = t

# Extra debug hotkeys (optional)
func _input(event: InputEvent) -> void:
 if debug_rmb_input and event is InputEventMouseButton:
  var mb = event as InputEventMouseButton
  if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
   var hover = get_viewport().gui_get_hovered_control()
   var hover_path = NodePath()
   if hover:
    hover_path = hover.get_path()
   print("[RMB _input] pos=", mb.position, " handled=", get_viewport().is_input_handled(),
    " hovered=", hover_path, " mouse_mode=", Input.get_mouse_mode())
 if event.is_action_pressed("DebugCompare"):
  var p_basis = Basis.from_euler(Vector3(deg_to_rad(pitch_deg), deg_to_rad(yaw_deg), deg_to_rad(roll_deg)))
  var pose = Transform3D(p_basis, Vector3(0.0, camera_world_y, 0.0 + 7.0))
  global_transform = pose
  current = true
  print("[Cam ", multiplayer.get_unique_id(), "] DEBUG COMPARE pose=", global_transform)
 if event.is_action_pressed("DebugProbe"):
  var mouse = get_viewport().get_mouse_position()
  var from = project_ray_origin(mouse)
  var dir = project_ray_normal(mouse)
  var to = from + dir * 5000.0
  var q = PhysicsRayQueryParameters3D.create(from, to)
  q.collide_with_areas = false
  q.collision_mask = 0xFFFFFFFF
  var hit = get_world_3d().direct_space_state.intersect_ray(q)
  if hit.has("collider"):
   var n = hit["collider"]
   var scale_str = ""
   if n is Node3D:
    scale_str = " global_scale=" + str((n as Node3D).global_scale)
   print("[Cam ", multiplayer.get_unique_id(), "] hit=", n.get_path(), scale_str, " at ", hit["position"])
  else:
   print("[Cam ", multiplayer.get_unique_id(), "] DebugProbe: no hit")

# Helper: send move RPC and trigger local prediction
func _send_move_request_and_predict(target_world: Vector3) -> void:
 var gm: Node = get_node("/root/Main/Game")
 gm.rpc_id(1, "request_move", target_world)
 var spawner_path = "/root/Main/Game/character_spawner/%s" % str(multiplayer.get_unique_id())
 var pawn = get_node_or_null(spawner_path)
 if pawn and pawn.has_method("client_predict_to"):
  pawn.client_predict_to(target_world)

func _cast_slot(slot_index: int, event: InputEvent) -> void:
 var ac = _get_ability_component()
 if ac == null:
  return
 var caster_pos = Vector3.ZERO
 if _target and is_instance_valid(_target):
  caster_pos = _target.global_position
 var alt_self = false
 if event is InputEventKey:
  alt_self = (event as InputEventKey).alt_pressed
 else:
  alt_self = Input.is_key_pressed(KEY_ALT)
 var tgt = _raycast_ground()
 if tgt == Vector3.ZERO or alt_self:
  tgt = caster_pos
 var dir = tgt - caster_pos
 if dir.length() < 0.001:
  dir = -global_transform.basis.z
 ac.request_cast_slot(slot_index, tgt, dir, alt_self)

func _get_ability_component() -> AbilityComponent:
 if _target == null or not is_instance_valid(_target):
  return null
 var n = _target.get_node_or_null(^"AbilityComponent")
 if n is AbilityComponent:
  return n
 return null
