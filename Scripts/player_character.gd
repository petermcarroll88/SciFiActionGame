class_name PlayerCharacter
extends CharacterBody3D

# Ownership and core movement tuning
@export var owner_peer_id: int = 0
@export var max_speed: float = 6.0
@export var stop_radius: float = 0.04
@export var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
@export var visual_top_level_owned_only: bool = true
@export var apply_owner_root_from_net: bool = true


# Facing behavior
@export var face_instant: bool = false
@export var dir_smooth: float = 35.0

# Animation gating and speed smoothing
@export var idle_threshold: float = 0.15
@export var run_speed: float = 6.0
@export var smooth_factor: float = 0.22
@export var idle_enter_speed: float = 0.14
@export var idle_exit_speed: float = 0.36
@export var idle_debounce_sec: float = 0.17
@export var min_move_blend: float = 0.12
@export var blend_half_life_sec: float = 0.08


# Interpolation buffer (non-owned pawns)
@export var interp_delay_sec: float = 0.14
@export var extrapolate_cap_sec: float = 0.02
@export var snap_distance: float = 6.0
@export var snap_angle_deg: float = 120.0
const MAX_SNAPSHOTS = 64

# Adaptive interpolation and clock sync
@export var interp_auto_tune: bool = true
@export var interp_delay_min: float = 0.08
@export var interp_delay_max: float = 0.18
@export var interp_target_buffer_sec: float = 0.12
@export var interp_adjust_rate_ms: float = 2.0
@export var clock_alpha: float = 0.2

# Prediction reconciliation tuning
@export var reconcile_half_life_pos: float = 1.45
@export var reconcile_half_life_rot: float = 0.95
@export var reconcile_max_speed: float = 1.0
@export var reconcile_max_angular_speed_deg: float = 360.0
@export var predict_snap_warp: float = 5.0
@export var predict_enabled: bool = true
@export var net_send_hz: float = 30.0
@export var debug_movement: bool = false

# Scene references
@onready var navigation_agent: NavigationAgent3D = $NavigationAgent3D
@onready var visual: Node3D = $Visual
@onready var anim_tree: AnimationTree = $Visual/AnimationTree
@onready var attributes: AttributeHandler = $AttributeHandler

# AnimationTree parameter paths
const P_MOVE2D_POS = "parameters/Move2D/blend_position"
const P_FIRE_REQUEST = "parameters/FireOneShot/request"
const P_FIRE_ACTIVE = "parameters/FireOneShot/active"
const P_UPPER_BLEND_AMOUNT = "parameters/UpperBodyMix/blend_amount"

# Runtime animation state
var _visual_top_level_applied: bool = false
var _vis_speed: float = 0.0
var _upper_blend: float = 0.0
var _aim_lock = 0.0
var _fire_cd = 0.0
signal first_state
var _first_state_sent = false
var _first_state_got = false
var _is_vis_idle: bool = true
var _idle_gate_timer: float = 0.0
var _last_blend_dir: Vector2 = Vector2.ZERO
var _net_accum: float = 0.0
var _blend_smoothed: Vector2 = Vector2.ZERO

# Snapshot buffer and render clock
var _snaps: Array[Dictionary] = []
var _render_clock = 0.0
var _visual_pos: Vector3
var _visual_q: Quaternion = Quaternion.IDENTITY
var _last_visual_pos_xz = Vector2.ZERO

# Client prediction state (owned pawn)
var _pred_active: bool = false
var _pred_path: PackedVector3Array = PackedVector3Array()
var _pred_index: int = 0
var _pred_pos: Vector3
var _pred_rot: Quaternion = Quaternion.IDENTITY
var _pred_goal: Vector3
var _pred_have_goal: bool = false

# Clock sync/adaptive delay state
var _clock_offset_sec: float = 0.0
var _clock_offset_ready: bool = false
var _effective_interp_delay: float = 0.12
var _suppress_notif_push: bool = false

# Debug counter
var _dbg_frames: int = 0
var _diag_timer: float = 0.0

# Setup: mode, references, agent, initial visual state
func _ready() -> void:
 motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
 floor_snap_length = 2.0
 add_to_group("combatants")
 if visual and visual_top_level_owned_only and owner_peer_id == multiplayer.get_unique_id():
  visual.set_as_top_level(true)
 _visual_pos = global_position
 _last_visual_pos_xz = Vector2(_visual_pos.x, _visual_pos.z)
 _visual_q = global_transform.basis.get_rotation_quaternion()
 if anim_tree:
  anim_tree.active = true
  anim_tree.process_callback = AnimationTree.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
 if navigation_agent:
  navigation_agent.navigation_layers = 1
  navigation_agent.path_desired_distance = max(0.03, stop_radius)
  navigation_agent.target_desired_distance = max(0.03, stop_radius)
  navigation_agent.avoidance_enabled = true
  navigation_agent.radius = 0.45
  navigation_agent.max_speed = max_speed
  navigation_agent.neighbor_distance = 3.0
  navigation_agent.path_max_distance = 3.0
 _pred_pos = visual.global_position
 _pred_rot = visual.global_transform.basis.get_rotation_quaternion()
 _effective_interp_delay = interp_delay_sec

# Utility: is this pawn owned by the local peer?
func _is_local_owner() -> bool:
 return owner_peer_id == multiplayer.get_unique_id()

# Per-frame: drive visual (prediction for self, interpolation for others) and animations
func _process(dt: float) -> void:
 _render_clock = Time.get_ticks_usec() / 1_000_000.0
 # Ensure Visual is decoupled once we know we own this pawn (owner_peer_id may be assigned after _ready)
 if visual and visual_top_level_owned_only and not _visual_top_level_applied:
  if owner_peer_id == multiplayer.get_unique_id():
   visual.set_as_top_level(true)
   _visual_top_level_applied = true
   print("[CHAR] Visual set_as_top_level for owner id=", owner_peer_id)
 if _is_local_owner() and predict_enabled:
  _tick_prediction(dt)
  visual.global_transform = Transform3D(_pred_rot, _pred_pos)
  
  # owned-pawn diagnostic print every ~0.33s
 if debug_movement:
  _diag_timer += dt
  if _diag_timer >= 0.33:
   _diag_timer = 0.0
   var diff = (visual.global_position - global_position).length()
   print("owned vis-root diff=", String.num(diff, 4))
  
  
  
  
 else:
  var target_time: float = _render_clock - _effective_interp_delay
  var T: Transform3D = _sample_transform(target_time)
  if not multiplayer.is_server():
   visual.global_transform = T
  else:
   visual.global_transform = global_transform
 var vis_pos_xz: Vector2 = Vector2(visual.global_position.x, visual.global_position.z)
 var delta_xz: Vector2 = vis_pos_xz - _last_visual_pos_xz
 var raw_speed: float = 0.0
 if dt > 0.0:
  raw_speed = delta_xz.length() / dt
 var alpha: float = 1.0 - pow(1.0 - clamp(smooth_factor, 0.0, 1.0), dt * 60.0)
 var vis_speed: float = lerp(_vis_speed, raw_speed, alpha)
 _vis_speed = vis_speed
 var force_move: bool = false
 if _is_local_owner() and predict_enabled:
  if _pred_active or _pred_have_goal:
   force_move = true

 if force_move:
  _is_vis_idle = false
  _idle_gate_timer = 0.0
 if _is_vis_idle:
  if _vis_speed > idle_exit_speed:
   _idle_gate_timer += dt
   if _idle_gate_timer >= idle_debounce_sec:
    _is_vis_idle = false
    _idle_gate_timer = 0.0
  else:
   _idle_gate_timer = 0.0
 else:
  if _vis_speed < idle_enter_speed:
   _idle_gate_timer += dt
   if _idle_gate_timer >= idle_debounce_sec:
    _is_vis_idle = true
    _idle_gate_timer = 0.0
  else:
   _idle_gate_timer = 0.0
 var t_basis: Basis = visual.global_transform.basis
 var vel_world: Vector3 = Vector3.ZERO
 if dt > 0.0:
  vel_world = Vector3(delta_xz.x / dt, 0.0, delta_xz.y / dt)
 var vel_local3: Vector3 = t_basis.inverse() * vel_world
 var blend_vec: Vector2 = Vector2(vel_local3.x, vel_local3.z)
 if _is_vis_idle:
  blend_vec = Vector2.ZERO
 else:
  var denom: float = run_speed
  if denom < 0.0001:
   denom = 0.0001
  blend_vec.x = clamp(blend_vec.x / denom, -1.0, 1.0)
  blend_vec.y = clamp(blend_vec.y / denom, -1.0, 1.0)
  var mag: float = blend_vec.length()
  if mag > 0.001:
   _last_blend_dir = blend_vec.normalized()
  else:
   if _last_blend_dir != Vector2.ZERO:
    blend_vec = _last_blend_dir * min_move_blend
    mag = min_move_blend
  if mag < min_move_blend and mag > 0.0:
   blend_vec = blend_vec.normalized() * min_move_blend
   
 if anim_tree:
  var hl: float = max(0.0001, blend_half_life_sec)
  var k: float = 1.0 - pow(0.5, dt / hl)
  _blend_smoothed = _blend_smoothed.lerp(blend_vec, k)
  if _blend_smoothed.length() > 1.0:
   _blend_smoothed = _blend_smoothed.normalized()
  anim_tree[P_MOVE2D_POS] = _blend_smoothed
  var fire_active: bool = bool(anim_tree.get(P_FIRE_ACTIVE))
  var want: float = 1.0
  if fire_active:
   want = 0.1
  _upper_blend = lerp(_upper_blend, want, clamp(dt * 20.0, 0.0, 1.0))
  anim_tree[P_UPPER_BLEND_AMOUNT] = _upper_blend
  if _fire_cd > 0.0:
   _fire_cd -= dt
 _last_visual_pos_xz = vis_pos_xz

# Prediction tick: reconcile to server, then walk predicted path at constant speed
func _tick_prediction(dt: float) -> void:
 var server_pos: Vector3 = global_position
 var err: Vector3 = server_pos - _pred_pos
 var err_len: float = err.length()
 if err_len > predict_snap_warp:
  _pred_pos = server_pos
 else:
  var hl_pos: float = max(0.0001, reconcile_half_life_pos)
  var factor_pos: float = pow(0.5, dt / hl_pos)
  var delta_pos: Vector3 = err * (1.0 - factor_pos)
  var max_step_pos: float = max(0.0, reconcile_max_speed) * dt
  var delta_len: float = delta_pos.length()
  if delta_len > max_step_pos and delta_len > 0.0:
   delta_pos = delta_pos * (max_step_pos / delta_len)
  _pred_pos += delta_pos
 var serv_q: Quaternion = global_transform.basis.get_rotation_quaternion()
 var angle_err_deg: float = _quat_delta_degrees(_pred_rot, serv_q)
 var hl_rot: float = max(0.0001, reconcile_half_life_rot)
 var factor_rot: float = pow(0.5, dt / hl_rot)
 var slerp_w: float = 1.0 - factor_rot
 var max_step_deg: float = max(0.0, reconcile_max_angular_speed_deg) * dt
 var max_fraction: float = 1.0
 if angle_err_deg > 0.001:
  max_fraction = min(1.0, max_step_deg / angle_err_deg)
 if slerp_w > max_fraction:
  slerp_w = max_fraction
 _pred_rot = _pred_rot.slerp(serv_q, slerp_w)
 if _pred_active and _pred_have_goal and _pred_path.size() >= 2:
  var remain: float = max_speed * dt
  while remain > 0.0 and _pred_have_goal:
   if _pred_index >= _pred_path.size():
    _pred_have_goal = false
    break
   var target: Vector3 = _pred_path[_pred_index]
   var to_target: Vector3 = target - _pred_pos
   to_target.y = 0.0
   var dist: float = to_target.length()
   if dist <= stop_radius:
    if _pred_index + 1 < _pred_path.size():
     _pred_index += 1
     continue
    else:
     _pred_have_goal = false
     break
   var step: float = remain
   if step > dist:
    step = dist
   var dir: Vector3 = Vector3.ZERO
   if dist > 0.000001:
    dir = to_target / dist
   _pred_pos += dir * step
   remain -= step
   if face_instant and dir.length() > 0.0001:
    var yaw: float = atan2(dir.x, dir.z)
    _pred_rot = _yaw_to_quat(yaw)
 if not _pred_have_goal:
  _pred_active = false

# One-shot upper-body firing animation RPC
@rpc("authority", "call_local", "reliable")
func _play_fire_anim(data: Dictionary) -> void:
 if _fire_cd > 0.0:
  return
 if data.has("dir"):
  var dir: Vector3 = data["dir"]
  var yaw_dir: Vector3 = Vector3(dir.x, 0.0, dir.z)
  if yaw_dir.length() > 0.001:
   look_at(global_position + yaw_dir.normalized(), Vector3.UP, true)
   _aim_lock = 0.25
 anim_tree.set(P_FIRE_REQUEST, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
 _fire_cd = 0.08

# Physics tick (server): constant-speed step toward nav target and stream snapshots
func _physics_process(delta: float) -> void:
 if not multiplayer.is_server() or navigation_agent == null:
  return
 var agent_goal: Vector3 = navigation_agent.get_target_position()
 var have_goal: bool = agent_goal != Vector3.ZERO
 if have_goal:
  var to_goal: Vector3 = agent_goal - global_position
  to_goal.y = 0.0
  var dist: float = to_goal.length()
  var dir: Vector3 = Vector3.ZERO
  if dist > 0.000001:
   dir = to_goal / dist
  var desired_step: float = max_speed * delta
  var clamped_step: float = desired_step
  if desired_step > dist:
   clamped_step = dist
  var applied_speed: float = 0.0
  if delta > 0.0:
   applied_speed = clamped_step / delta
  velocity.x = dir.x * applied_speed
  velocity.z = dir.z * applied_speed
  if _aim_lock > 0.0:
   _aim_lock -= delta
  else:
   if face_instant:
    if dir.length() > 0.0001:
     look_at(global_position + Vector3(dir.x, 0.0, dir.z), Vector3.UP, true)
   else:
    var cur = global_transform.basis.z
    cur.y = 0.0
    if cur.length() > 0.0001:
     cur = cur.normalized()
    var newf = cur.lerp(Vector3(dir.x, 0.0, dir.z).normalized(), clamp(delta * dir_smooth, 0.0, 1.0)).normalized()
    look_at(global_position + newf, Vector3.UP, true)
 else:
  var xz = Vector2(velocity.x, velocity.z)
  if xz.length() > 0.0:
   xz = xz.move_toward(Vector2.ZERO, max_speed * 10.0 * delta)
  velocity.x = xz.x
  velocity.z = xz.y
 if not is_on_floor():
  velocity.y -= gravity * delta
 else:
  if velocity.y > 0.0:
   velocity.y = 0.0
 move_and_slide()
 navigation_agent.set_velocity(Vector3(velocity.x, 0.0, velocity.z))
 _net_accum += delta
 var step: float = 1.0 / max(1.0, net_send_hz)
 if _net_accum >= step:
  _net_accum -= step
  _net_set_state.rpc(global_position, global_transform.basis, Time.get_ticks_usec() / 1_000_000.0)
  if not _first_state_sent:
   _first_state_sent = true
   _net_set_state.rpc(global_position, global_transform.basis, Time.get_ticks_usec() / 1_000_000.0)
 if debug_movement:
  _dbg_frames += 1
  if _dbg_frames % 15 == 0:
   var d: float = -1.0
   var g: Vector3 = navigation_agent.get_target_position()
   if g != Vector3.ZERO:
    d = (g - global_position).length()
   var spd: float = Vector2(velocity.x, velocity.z).length()
   print("[%s] server dist_to_goal=%.3f speed=%.3f" % [str(name), d, spd])

# Snapshot RPC (client): apply, clock-sync, push to buffer, auto-tune delay
@rpc("unreliable")
func _net_set_state(pos: Vector3, p_basis: Basis, server_time_sec: float = -1.0) -> void:
 if multiplayer.is_server():
  return
 var i_own: bool = owner_peer_id == multiplayer.get_unique_id()
 if not i_own or apply_owner_root_from_net:
  global_transform = Transform3D(p_basis, pos)
 if not _first_state_got:
  _first_state_got = true
  first_state.emit()
 var now_local: float = Time.get_ticks_usec() / 1_000_000.0
 if server_time_sec < 0.0:
  server_time_sec = now_local
 var sample_offset: float = now_local - server_time_sec
 if not _clock_offset_ready:
  _clock_offset_sec = sample_offset
  _clock_offset_ready = true
 else:
  _clock_offset_sec = lerp(_clock_offset_sec, sample_offset, clock_alpha)
 var local_snap_time: float = server_time_sec + _clock_offset_sec
 _suppress_notif_push = true
 push_net_state(pos, p_basis, local_snap_time)
 if interp_auto_tune and _snaps.size() > 0:
  var newest_t: float = float(_snaps[_snaps.size() - 1]["t"])
  var ahead: float = newest_t - (_render_clock - _effective_interp_delay)
  var target: float = interp_target_buffer_sec
  var adjust: float = 0.0
  if ahead < target * 0.8:
   adjust = interp_adjust_rate_ms / 1000.0
  elif ahead > target * 1.2:
   adjust = -interp_adjust_rate_ms / 1000.0
  _effective_interp_delay = clamp(_effective_interp_delay + adjust, interp_delay_min, interp_delay_max)

# Notification hook: push snapshots on client transform changes (avoids double-push)
func _notification(what):
 if what == NOTIFICATION_TRANSFORM_CHANGED:
  if not multiplayer.is_server():
   if _suppress_notif_push:
    _suppress_notif_push = false
   else:
    push_net_state(global_position, global_transform.basis)

# Snapshot ingestion: add to buffer with teleport checks and velocity estimation
func push_net_state(pos: Vector3, basis_or_quat, server_time_sec: float = -1.0) -> void:
 var q: Quaternion
 if basis_or_quat is Quaternion:
  q = basis_or_quat
 elif basis_or_quat is Basis:
  q = (basis_or_quat as Basis).get_rotation_quaternion()
 else:
  push_warning("push_net_state: basis_or_quat must be Basis or Quaternion")
  return
 var t: float = Time.get_ticks_usec() / 1_000_000.0
 if server_time_sec >= 0.0:
  t = server_time_sec
 if _snaps.size() > 0:
  var last: Dictionary = _snaps[_snaps.size() - 1]
  var pos_jump: bool = pos.distance_to(last["p"]) > snap_distance
  var ang_jump: bool = _quat_delta_degrees(q, last["q"]) > snap_angle_deg
  if pos_jump or ang_jump:
   _snaps.clear()
   _visual_pos = pos
   _visual_q = q
 var v_new: Vector3 = Vector3.ZERO
 if _snaps.size() > 0:
  var last2: Dictionary = _snaps[_snaps.size() - 1]
  var dt2: float = t - float(last2["t"])
  if dt2 > 0.0001:
   v_new = (pos - (last2["p"] as Vector3)) / dt2
 _snaps.append({ "t": t, "p": pos, "v": v_new, "q": q })
 if _snaps.size() >= 3:
  var i: int = _snaps.size() - 2
  var prev: Dictionary = _snaps[i - 1]
  var mid: Dictionary = _snaps[i]
  var nxt: Dictionary = _snaps[i + 1]
  var dtp: float = float(nxt["t"]) - float(prev["t"])
  if dtp > 0.0001:
   var v_mid: Vector3 = ((nxt["p"] as Vector3) - (prev["p"] as Vector3)) / dtp
   mid["v"] = v_mid
   _snaps[i] = mid
 if _snaps.size() > MAX_SNAPSHOTS:
  _snaps.pop_front()

# Quaternion angular difference in degrees
func _quat_delta_degrees(a: Quaternion, b: Quaternion) -> float:
 var d = abs(a.x*b.x + a.y*b.y + a.z*b.z + a.w*b.w)
 d = clamp(d, -1.0, 1.0)
 return rad_to_deg(2.0 * acos(d))

# Interpolated transform sampling at a given render time
func _sample_transform(render_time: float) -> Transform3D:
 if _snaps.size() == 0:
  return Transform3D(_visual_q, _visual_pos)
 while _snaps.size() >= 2 and float(_snaps[1]["t"]) <= render_time - 2.0:
  _snaps.pop_front()
 if render_time <= float(_snaps[0]["t"]):
  return Transform3D(_snaps[0]["q"], _snaps[0]["p"])
 var a: Dictionary = _snaps[0]
 for i in range(1, _snaps.size()):
  var b: Dictionary = _snaps[i]
  var tb: float = float(b["t"])
  if render_time <= tb:
   var ta: float = float(a["t"])
   var span: float = max(0.0001, tb - ta)
   var u: float = clamp((render_time - ta) / span, 0.0, 1.0)
   var pa: Vector3 = a["p"]
   var pb: Vector3 = b["p"]
   var va: Vector3 = a["v"]
   var vb: Vector3 = b["v"]
   var p: Vector3 = _hermite_pos(pa, pb, va * span, vb * span, u)
   var qa: Quaternion = a["q"]
   var qb: Quaternion = b["q"]
   var q: Quaternion = qa.slerp(qb, u)
   return Transform3D(q, p)
  a = b
 var newest: Dictionary = _snaps[_snaps.size() - 1]
 var prev: Dictionary = _snaps[max(0, _snaps.size() - 2)]
 var dtb: float = max(0.0001, float(newest["t"]) - float(prev["t"]))
 var v_last: Vector3 = ((newest["p"] as Vector3) - (prev["p"] as Vector3)) / dtb
 var extra: float = render_time - float(newest["t"])
 if extra > extrapolate_cap_sec:
  extra = extrapolate_cap_sec
 if extra < 0.0:
  extra = 0.0
 return Transform3D(newest["q"], (newest["p"] as Vector3) + v_last * extra)

# Hermite position interpolation (cubic, with endpoint tangents)
func _hermite_pos(p0: Vector3, p1: Vector3, m0: Vector3, m1: Vector3, u: float) -> Vector3:
 var u2: float = u * u
 var u3: float = u2 * u
 var h00: float = 2.0 * u3 - 3.0 * u2 + 1.0
 var h10: float = u3 - 2.0 * u2 + u
 var h01: float = -2.0 * u3 + 3.0 * u2
 var h11: float = u3 - u2
 return p0 * h00 + m0 * h10 + p1 * h01 + m1 * h11

# Server API: set a new navigation target snapped to the navmesh
func _update_nav(new_location: Vector3) -> void:
 if not multiplayer.is_server() or navigation_agent == null:
  return
 var map_rid: RID = get_world_3d().navigation_map
 if not map_rid.is_valid():
  push_warning("[%s] no nav map; cannot set target" % name)
  return
 var now_snapped: Vector3 = NavigationServer3D.map_get_closest_point(map_rid, new_location)
 navigation_agent.set_target_position(now_snapped)

# Client API: start a local predicted path to a clicked point
func client_predict_to(new_location: Vector3) -> void:
 if not _is_local_owner():
  return
 if not predict_enabled:
  return
 var map_rid: RID = get_world_3d().navigation_map
 if not map_rid.is_valid():
  return
 var v_snapped: Vector3 = NavigationServer3D.map_get_closest_point(map_rid, new_location)
 var start: Vector3 = visual.global_position
 var path: PackedVector3Array
 path = NavigationServer3D.map_get_path(map_rid, start, v_snapped, true)
 if path.size() < 2:
  path = PackedVector3Array()
  path.append(start)
  path.append(v_snapped)
 _pred_path = path
 _pred_index = 1
 _pred_pos = start
 _pred_goal = v_snapped
 _pred_have_goal = true
 _pred_active = true

# Helper: yaw (radians) to Quaternion around UP axis
func _yaw_to_quat(yaw: float) -> Quaternion:
 var b = Basis(Vector3.UP, yaw)
 return b.get_rotation_quaternion()

# Attribute helper functions
func get_attribute_handler() -> AttributeHandler:
 return attributes

func is_alive() -> bool:
 if attributes == null:
  return true
 return attributes.is_alive

func get_head_world() -> Vector3:
 # Adjust for your rig; this is a safe default for nameplates later
 return global_position + Vector3(0, 1.8, 0)
