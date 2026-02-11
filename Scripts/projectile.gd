extends Node3D
class_name Projectile

signal impacted(target: Object, position: Vector3, normal: Vector3)

@export var speed: float = 60.0
@export var gravity: float = 0.0
@export var lifetime: float = 3.0
@export_flags_3d_physics var hit_mask := 0
@export var radius: float = 0.0
@export var damage: float = 20.0
@export var damage_type: String = "projectile"

@export var face_on_spawn: bool = true
@export var face_velocity_during_flight: bool = true

# Optional: have it track a specific node for facing
@export var track_target_path: NodePath

# Tip marker path (child at the visual front of the projectile)
@export var tip_marker_path: NodePath = NodePath("Tip")

var _target_node: Node3D
var _tip: Marker3D

var _vel: Vector3
var _prev: Vector3              # previous projectile origin
var _prev_tip: Vector3          # previous tip world position
var _alive := false
var owner_peer_id := 0
var _exclude: Array = []
var _pending_setup: Dictionary

func _basis_from_dir(dir: Vector3) -> Basis:
 var f := dir.normalized()
 if f.length_squared() < 1e-8:
  f = -Vector3.FORWARD
 var r := f.cross(Vector3.UP)
 if r.length_squared() < 1e-8:
  r = Vector3.RIGHT
 r = r.normalized()
 var u := r.cross(f).normalized()
 return Basis(r, u, -f) # -Z forward, Y up

func _compose_transform(origin: Vector3, dir: Vector3) -> Transform3D:
 return Transform3D(_basis_from_dir(dir), origin)

func setup(muzzle_transform: Transform3D, dir: Vector3, owner_id: int, p_speed: float = -1.0) -> void:
 if !is_inside_tree():
  _pending_setup = {"m": muzzle_transform, "d": dir, "o": owner_id, "s": p_speed}
  return
 _do_setup(muzzle_transform, dir, owner_id, p_speed)

func _do_setup(muzzle_transform: Transform3D, dir: Vector3, owner_id: int, p_speed: float) -> void:
 var xf: Transform3D
 if face_on_spawn:
  xf = _compose_transform(muzzle_transform.origin, dir)
 else:
  xf = Transform3D(muzzle_transform.basis, muzzle_transform.origin)
 global_transform = xf

 var v_speed: float = speed
 if p_speed > 0.0:
  v_speed = p_speed

 _vel = dir.normalized() * v_speed
 _prev = muzzle_transform.origin
 _prev_tip = _get_tip_world(global_transform)
 _alive = true
 owner_peer_id = owner_id
 $GPUParticles3D.emitting = true

func _ready() -> void:
 if track_target_path != NodePath():
  _target_node = get_node_or_null(track_target_path) as Node3D
 if tip_marker_path != NodePath():
  _tip = get_node_or_null(tip_marker_path) as Marker3D

 if _pending_setup:
  var s := _pending_setup
  _pending_setup = {}
  _do_setup(s["m"], s["d"], s["o"], s["s"])

 var is_auth := multiplayer.is_server()
 set_physics_process(is_auth)
 if is_auth and lifetime > 0.0:
  get_tree().create_timer(lifetime).timeout.connect(_server_timeout_despawn)

func set_exclude(body: CollisionObject3D) -> void:
 if body:
  _exclude = [body.get_rid()]

func _physics_process(delta: float) -> void:
 if not _alive:
  return

 # Integrate velocity
 _vel.y += gravity * delta

 # Optional: face during flight before computing next tip transform
 if face_velocity_during_flight:
  var face_dir := _vel
  if _target_node:
   face_dir = _target_node.global_position - global_position
  var xf_face := global_transform
  xf_face.basis = _basis_from_dir(face_dir)
  global_transform = xf_face

 # Predict next position and next tip position
 var from_tip := _prev_tip
 var to_pos := global_position + _vel * delta
 var xf_next := Transform3D(global_transform.basis, to_pos)
 var to_tip := _get_tip_world(xf_next)

 # Sweep the ray from tip → next tip
 var space := get_world_3d().direct_space_state
 var params := PhysicsRayQueryParameters3D.create(from_tip, to_tip)
 params.collision_mask = hit_mask
 params.exclude = _exclude

 var hit: Dictionary = space.intersect_ray(params)
 if hit.is_empty():
  global_position = to_pos
  _prev = to_pos
  _prev_tip = to_tip
 else:
  _server_on_hit(hit)

func _get_tip_world(xf: Transform3D) -> Vector3:
 if _tip:
  return xf * _tip.transform.origin
 # Fallback if marker missing: use a small forward offset (0.5 m)
 return xf.origin + (-xf.basis.z) * 0.5

func _server_timeout_despawn() -> void:
 if multiplayer.is_server():
  _server_despawn({})

func _server_on_hit(hit: Dictionary) -> void:
 if not multiplayer.is_server():
  return
 var collider = hit.get("collider")
 if collider != null:
  var ah := _resolve_attribute_handler(collider)
  if ah != null:
   var tag := {
    "amount": damage,
    "type": damage_type,
    "source_owner": owner_peer_id
   }
   ah.request_damage(tag)
 emit_signal("impacted",
  hit.get("collider"),
  hit.get("position", global_position),
  hit.get("normal", Vector3.UP))
 _server_despawn(hit)
 
func _resolve_attribute_handler(o: Object) -> AttributeHandler:
 if o == null:
  return null
 # Direct
 if o.has_method("get_attribute_handler"):
  var a = o.call("get_attribute_handler")
  if a is AttributeHandler:
   return a
 # Find on parents
 var n := o
 while n and n is Node:
  var h = n.get_node_or_null(^"AttributeHandler")
  if h is AttributeHandler:
   return h
  n = n.get_parent()
 return null
func _server_despawn(_hit: Dictionary) -> void:
 if !_alive:
  return
 _alive = false
 $GPUParticles3D.emitting = false
 var gm := get_node_or_null("/root/Main")
 if gm and gm.has_method("despawn_projectile"):
  gm.call("despawn_projectile", self)
 elif multiplayer.is_server():
  queue_free()
