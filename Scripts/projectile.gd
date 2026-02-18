extends Node3D
class_name Projectile

signal impacted(target: Object, position: Vector3, normal: Vector3)

@export var speed: float = 60.0
@export var gravity: float = 0.0
@export var lifetime: float = 3.0
@export_flags_3d_physics var hit_mask = 0
@export var radius: float = 0.0
@export var damage: float = 20.0
@export var damage_type: String = "projectile"

@export var face_on_spawn: bool = true
@export var face_velocity_during_flight: bool = true
@export var visual_scale: float = 1.0
@export var orb_ring_scene: PackedScene = preload("res://Scenes/abilities/vfx/ability_ring.tscn")
@export var orb_ring_radius: float = 0.0
@export var orb_ring_color: Color = Color(0.4, 0.7, 1.0, 0.45)
@export var debuff_id: String = ""
@export var debuff_duration: float = 0.0
@export var debuff_stacks: int = 1
@export var debuff_max_stacks: int = 4

# Optional: have it track a specific node for facing
@export var track_target_path: NodePath

# Tip marker path (child at the visual front of the projectile)
@export var tip_marker_path: NodePath = NodePath("Tip")

var _target_node: Node3D
var _tip: Marker3D

var _vel: Vector3
var _prev: Vector3              # previous projectile origin
var _prev_tip: Vector3          # previous tip world position
var _alive = false
var owner_peer_id = 0
var _exclude: Array = []
var _pending_setup: Dictionary
var _orb_ring: Node3D
var _orb_mesh: MeshInstance3D

func _basis_from_dir(dir: Vector3) -> Basis:
 var f = dir.normalized()
 if f.length_squared() < 1e-8:
  f = -Vector3.FORWARD
 var r = f.cross(Vector3.UP)
 if r.length_squared() < 1e-8:
  r = Vector3.RIGHT
 r = r.normalized()
 var u = r.cross(f).normalized()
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
 scale = Vector3.ONE * max(0.01, visual_scale)

 var v_speed: float = speed
 if p_speed > 0.0:
  v_speed = p_speed

 _vel = dir.normalized() * v_speed
 _prev = muzzle_transform.origin
 _prev_tip = _get_tip_world(global_transform)
 _alive = true
 owner_peer_id = owner_id
 $GPUParticles3D.emitting = true
 _apply_orb_ring()
 _apply_orb_mesh()

func _ready() -> void:
 if track_target_path != NodePath():
  _target_node = get_node_or_null(track_target_path) as Node3D
 if tip_marker_path != NodePath():
  _tip = get_node_or_null(tip_marker_path) as Marker3D

 if _pending_setup:
  var s = _pending_setup
  _pending_setup = {}
  _do_setup(s["m"], s["d"], s["o"], s["s"])

 var is_auth = multiplayer.is_server()
 set_physics_process(is_auth)
 if is_auth and lifetime > 0.0:
  get_tree().create_timer(lifetime).timeout.connect(_server_timeout_despawn)

func set_exclude(body: CollisionObject3D) -> void:
 if body:
  _exclude = [body.get_rid()]

func _apply_orb_ring() -> void:
 if orb_ring_radius <= 0.0:
  return
 if orb_ring_scene == null:
  return
 if _orb_ring == null:
  var inst = orb_ring_scene.instantiate()
  if inst is Node3D:
   _orb_ring = inst as Node3D
   add_child(_orb_ring)
 if _orb_ring == null:
  return
 _orb_ring.position = Vector3.ZERO
 _orb_ring.scale = Vector3(orb_ring_radius, 1.0, orb_ring_radius)
 if _orb_ring is MeshInstance3D:
  var mi = _orb_ring as MeshInstance3D
  var mat := StandardMaterial3D.new()
  mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  mat.albedo_color = orb_ring_color
  mi.material_override = mat

func _apply_orb_mesh() -> void:
 if orb_ring_radius <= 0.0:
  return
 var trail = get_node_or_null("MeshInstance3D")
 if trail:
  trail.visible = false
 if $GPUParticles3D:
  $GPUParticles3D.visible = false
 if _orb_mesh == null:
  _orb_mesh = MeshInstance3D.new()
  var mesh := SphereMesh.new()
  mesh.radius = 0.35
  mesh.height = 0.7
  _orb_mesh.mesh = mesh
  var mat := StandardMaterial3D.new()
  mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  mat.albedo_color = Color(0.6, 0.8, 1.0, 0.8)
  mat.emission = Color(0.3, 0.6, 1.0, 1.0)
  mat.emission_energy_multiplier = 1.2
  _orb_mesh.material_override = mat
  add_child(_orb_mesh)

func _physics_process(delta: float) -> void:
 if not _alive:
  return

 # Integrate velocity
 _vel.y += gravity * delta

 # Optional: face during flight before computing next tip transform
 if face_velocity_during_flight:
  var face_dir = _vel
  if _target_node:
   face_dir = _target_node.global_position - global_position
  var xf_face = global_transform
  xf_face.basis = _basis_from_dir(face_dir)
  global_transform = xf_face

 # Predict next position and next tip position
 var from_tip = _prev_tip
 var to_pos = global_position + _vel * delta
 var xf_next = Transform3D(global_transform.basis, to_pos)
 var to_tip = _get_tip_world(xf_next)

 # Sweep the ray from tip → next tip
 var space = get_world_3d().direct_space_state
 var params = PhysicsRayQueryParameters3D.create(from_tip, to_tip)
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
  var ah = _resolve_attribute_handler(collider)
  if ah != null:
   var tag = {
    "amount": damage,
    "type": damage_type,
    "source_owner": owner_peer_id
   }
   ah.request_damage(tag)
  if debuff_id != "":
   var status = _resolve_status(collider)
   if status:
    status.apply_debuff(debuff_id, max(1, debuff_stacks), max(0.1, debuff_duration), max(1, debuff_max_stacks))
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
 var n = o
 while n and n is Node:
  var h = n.get_node_or_null(^"AttributeHandler")
  if h is AttributeHandler:
   return h
  n = n.get_parent()
 return null

func _resolve_status(o: Object) -> StatusComponent:
 if o == null:
  return null
 var n = o
 while n and n is Node:
  var s = n.get_node_or_null(^"Status")
  if s is StatusComponent:
   return s
  n = n.get_parent()
 return null
func _server_despawn(_hit: Dictionary) -> void:
 if !_alive:
  return
 _alive = false
 $GPUParticles3D.emitting = false
 var gm = get_node_or_null("/root/Main")
 if gm and gm.has_method("despawn_projectile"):
  gm.call("despawn_projectile", self)
 elif multiplayer.is_server():
  queue_free()
