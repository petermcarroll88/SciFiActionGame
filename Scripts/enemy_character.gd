extends CharacterBody3D
class_name EnemyCharacter

@export var max_speed: float = 4.0
@export var stop_radius: float = 0.06
@export var visual_top_level_owned_only: bool = false

# Interpolation buffer (same idea as PlayerCharacter)
@export var interp_delay_sec: float = 0.14
@export var snap_distance: float = 6.0
const MAX_SNAPSHOTS := 64

# Scene refs
@onready var navigation_agent: NavigationAgent3D = $NavigationAgent3D
@onready var visual: Node3D = $Visual
@onready var attributes: AttributeHandler = $AttributeHandler

# Runtime
var _render_clock: float = 0.0
var _effective_interp_delay: float = 0.14
var _snapshots: Array = []
var _last_visual_pos_xz: Vector2 = Vector2.ZERO

signal died

func _ready() -> void:
 add_to_group("enemies")
 add_to_group("combatants")
 motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
 floor_snap_length = 2.0
 if navigation_agent:
  navigation_agent.navigation_layers = 1
  navigation_agent.path_desired_distance = max(0.03, stop_radius)
  navigation_agent.target_desired_distance = max(0.03, stop_radius)
  navigation_agent.avoidance_enabled = true
  navigation_agent.max_speed = max_speed
 _effective_interp_delay = interp_delay_sec
 if attributes:
  attributes.died.connect(_on_died)
 _capture_snapshot() # seed
 _last_visual_pos_xz = Vector2(visual.global_position.x, visual.global_position.z)

# ---- Public combatant contract (for projectiles, nameplates)
func get_attribute_handler() -> AttributeHandler:
 return attributes

func is_alive() -> bool:
 if attributes == null:
  return true
 return attributes.is_alive

func get_head_world() -> Vector3:
 return global_position + Vector3(0, 1.7, 0)

# ---- Minimal server tick (no brain yet; you can set targets externally)
func _physics_process(_dt: float) -> void:
 if not multiplayer.is_server():
  return
 # No AI yet. If you want a quick move demo, uncomment:
 # if navigation_agent and navigation_agent.is_navigation_finished() == false:
 #  var next := navigation_agent.get_next_path_position()
 #  var v := (next - global_position)
 #  v.y = 0.0
 #  var len := v.length()
 #  if len > 0.0001:
 #   velocity.x = v.x / len * max_speed
 #   velocity.z = v.z / len * max_speed
 #   move_and_slide()
 # else:
 #  velocity = Vector3.ZERO

# ---- Client visual smoothing (similar to your PlayerCharacter branch) 
func _process(_dt: float) -> void:
 _render_clock = Time.get_ticks_usec() / 1_000_000.0
 if multiplayer.is_server():
  if visual:
   visual.global_transform = global_transform
   _capture_snapshot()
  return

 # client side: gather snapshots as replicated transforms arrive
 _capture_snapshot()

 var target_time := _render_clock - _effective_interp_delay
 var T := _sample_transform(target_time)
 if visual:
  visual.global_transform = T

 # optional: future animation speed calc like you do on players
 var vis_pos_xz := Vector2(visual.global_position.x, visual.global_position.z)
 var _delta_xz := vis_pos_xz - _last_visual_pos_xz
 _last_visual_pos_xz = vis_pos_xz
 # you can feed delta_xz.length()/dt into anim blend if you wire an AnimationTree

# ---- Snapshots come from whatever the replicated root transform is right now
func _capture_snapshot() -> void:
 var s := {
  "t": _render_clock,
  "p": global_position,
  "q": global_transform.basis.get_rotation_quaternion()
 }
 _snapshots.append(s)
 if _snapshots.size() > MAX_SNAPSHOTS:
  _snapshots.pop_front()

# ---- Time-sampled transform (linear on time, slerp on rot; simple & robust)
func _sample_transform(t_query: float) -> Transform3D:
 if _snapshots.size() == 0:
  return global_transform
 var newest = _snapshots[_snapshots.size() - 1]
 if t_query >= newest["t"]:
  return Transform3D(newest["q"], newest["p"])

 # find bracketing samples
 var i := _snapshots.size() - 2
 while i >= 0 and _snapshots[i]["t"] > t_query:
  i -= 1
 if i < 0:
  var oldest = _snapshots[0]
  return Transform3D(oldest["q"], oldest["p"])
 var A = _snapshots[i]
 var B = _snapshots[i + 1]
 var dt = B["t"] - A["t"]
 var u := 0.0
 if dt > 0.000001:
  u = clamp((t_query - A["t"]) / dt, 0.0, 1.0)
 var q := (A["q"] as Quaternion).slerp(B["q"], u)
 var p := (A["p"] as Vector3).lerp(B["p"], u)
 return Transform3D(q, p)

func _on_died() -> void:
 died.emit()
 # Optional: ragdoll or FX here, then queue_free() server-side and let replication clean up.
