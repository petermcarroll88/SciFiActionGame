extends Node3D
class_name Nameplate3D

@export var width_px: int = 70
@export var height_px: int = 18
@export var y_offset: float = 2.0
@export var show_when_full: bool = true
@export var always_face_camera: bool = true
@export var use_y_billboard_only: bool = true
@export var show_name: bool = true
@export var name_override: String = ""
@export var use_owner_username: bool = true
@export var lock_to_screen_size: bool = true
@export var ui_scene: PackedScene = preload("res://Scenes/ui/HealthBar.tscn")

# Godot 4.x transparency enum: 0=DISABLED, 1=ALPHA, 2=ALPHA_SCISSOR, 3=ALPHA_DEPTH_PRE_PASS, 4=ALPHA_HASH, 5=ALPHA_HASH_2X2
const TRANSPARENCY_ALPHA = 1

var _vp: SubViewport
var _root: Control
var _ui: Node
var _sprite: Sprite3D
var _target: Node3D
var _attributes: AttributeHandler
var _follow_root: Node3D

func _ready() -> void:
 _target = get_parent() as Node3D
 if _target == null:
  push_warning("Nameplate3D has no parent target.")
  return
 _follow_root = _target.get_node_or_null(^"Visual") as Node3D
 if _follow_root == null:
  _follow_root = _target
 if get_parent() != _follow_root:
  call_deferred("_reparent_to_follow_root")

 # Build a tiny UI in a SubViewport
 _vp = SubViewport.new()
 _vp.disable_3d = true
 _vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
 _vp.transparent_bg = true
 _vp.size = Vector2i(width_px, height_px)
 _vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
 add_child(_vp)

 _root = Control.new()
 _root.set_anchors_preset(Control.PRESET_TOP_LEFT)
 _root.position = Vector2.ZERO
 _root.size = Vector2(width_px, height_px)
 _root.custom_minimum_size = Vector2(width_px, height_px)
 _vp.add_child(_root)

 if ui_scene:
  _ui = ui_scene.instantiate()
  if _ui is Control:
   var c = _ui as Control
   c.set_anchors_preset(Control.PRESET_TOP_LEFT)
   c.position = Vector2.ZERO
   c.size = Vector2(width_px, height_px)
   c.custom_minimum_size = Vector2(width_px, height_px)
  _root.add_child(_ui)
  var n = name_override
  if use_owner_username and n == "":
   n = _resolve_owner_username()
  if n == "":
   n = String(_target.name)
  if _ui.has_method("set_name_text"):
   _ui.call("set_name_text", n)
  if _ui.has_method("set_show_name"):
   _ui.call("set_show_name", show_name)
 else:
  push_warning("Nameplate3D ui_scene not set; no UI will render.")

 _sprite = Sprite3D.new()
 _sprite.texture = _vp.get_texture()
 _sprite.pixel_size = 0.005
 _sprite.centered = true
 _sprite.offset = Vector2(0.0, -float(height_px) * 0.5)

 var mat: StandardMaterial3D = StandardMaterial3D.new()
 mat.albedo_texture = _vp.get_texture()
 mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
 if use_y_billboard_only:
  mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
 else:
  mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
 mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
 _sprite.material_override = mat
 add_child(_sprite)

 position = Vector3(0, y_offset, 0)

 # Hook to attributes for health updates
 _attributes = _resolve_attribute_handler(_target)
 if _attributes:
  _attributes.health_changed.connect(_on_health)
  _attributes.died.connect(_on_died)
  _on_health(_attributes.health, _attributes._max_health_total())
 else:
  push_warning("Nameplate3D could not find AttributeHandler on target.")

 # Start hidden if full health and show_when_full is false
 if not show_when_full:
  visible = false

func _process(_dt: float) -> void:
 if _follow_root and not multiplayer.is_server() and is_instance_valid(_follow_root):
  global_position = _follow_root.global_position + Vector3(0.0, y_offset, 0.0)
 if always_face_camera:
  var vp = get_viewport()
  if vp:
   var cam = vp.get_camera_3d()
   if cam:
    look_at(cam.global_position, Vector3.UP)
    if lock_to_screen_size and cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
     var vp_size = vp.get_visible_rect().size
     if vp_size.y > 1.0:
      var world_units_per_px: float = (cam.size * 2.0) / vp_size.y
      _sprite.pixel_size = world_units_per_px

func _on_health(cur: float, maxv: float) -> void:
 if maxv <= 0.0001:
  return
 var pct = clamp(cur / maxv, 0.0, 1.0)
 if _ui and _ui.has_method("set_health"):
  _ui.call("set_health", cur, maxv)
 if show_when_full:
  visible = true
 else:
  visible = pct < 0.999

func _on_died() -> void:
 visible = false

func _reparent_to_follow_root() -> void:
 if _follow_root == null:
  return
 var cur_parent = get_parent()
 if cur_parent:
  cur_parent.remove_child(self)
 _follow_root.add_child(self)
 position = Vector3(0.0, y_offset, 0.0)

func _resolve_attribute_handler(n: Node) -> AttributeHandler:
 var cur = n
 while cur:
  var a = cur.get_node_or_null(^"AttributeHandler")
  if a is AttributeHandler:
   return a
  cur = cur.get_parent()
 return null

func _resolve_owner_username() -> String:
 var owner_id = -1
 if _target:
  if _target.has_meta("owner_peer_id"):
   owner_id = str(_target.get_meta("owner_peer_id", -1)).to_int()
  elif _target.has_method("get"):
   owner_id = str(_target.get("owner_peer_id")).to_int()
 if owner_id <= 0:
  return ""
 var net = get_node_or_null("/root/Main/NetworkManager")
 if net == null:
  return ""
 var players: Array = net.current_players
 for p in players:
  if p is PlayerClass and (p as PlayerClass).peer_id == owner_id:
   return String((p as PlayerClass).username)
 return ""
