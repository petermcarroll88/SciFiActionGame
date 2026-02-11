extends Node3D
class_name Nameplate3D

@export var width_px: int = 256
@export var height_px: int = 64
@export var y_offset: float = 2.0
@export var show_when_full: bool = true
@export var always_face_camera: bool = true
@export var use_y_billboard_only: bool = true
@export var show_name: bool = true
@export var name_override: String = ""
@export var ui_scene: PackedScene = preload("res://Scenes/ui/HealthBar.tscn")

# Godot 4.x transparency enum: 0=DISABLED, 1=ALPHA, 2=ALPHA_SCISSOR, 3=ALPHA_DEPTH_PRE_PASS, 4=ALPHA_HASH, 5=ALPHA_HASH_2X2
const TRANSPARENCY_ALPHA := 1

var _vp: SubViewport
var _root: Control
var _ui: Node
var _sprite: Sprite3D
var _target: Node3D
var _attributes: AttributeHandler

func _ready() -> void:
 _target = get_parent() as Node3D
 if _target == null:
  push_warning("Nameplate3D has no parent target.")
  return

 # Build a tiny UI in a SubViewport
 _vp = SubViewport.new()
 _vp.disable_3d = true
 _vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
 _vp.transparent_bg = true
 _vp.size = Vector2i(width_px, height_px)
 add_child(_vp)

 _root = Control.new()
 _root.set_anchors_preset(Control.PRESET_FULL_RECT)
 _root.set_deferred("size", Vector2(width_px, height_px))
 _vp.add_child(_root)

 if ui_scene:
  _ui = ui_scene.instantiate()
  if _ui is Control:
   var c := _ui as Control
   c.set_anchors_preset(Control.PRESET_FULL_RECT)
   c.set_deferred("size", Vector2(width_px, height_px))
  _root.add_child(_ui)
  var n := name_override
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

 var mat: StandardMaterial3D = StandardMaterial3D.new()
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
 else:
  push_warning("Nameplate3D could not find AttributeHandler on target.")

 # Start hidden if full health and show_when_full is false
 if not show_when_full:
  visible = false

func _process(_dt: float) -> void:
 if always_face_camera:
  var vp := get_viewport()
  if vp:
   var cam := vp.get_camera_3d()
   if cam:
    look_at(cam.global_position, Vector3.UP)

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

func _resolve_attribute_handler(n: Node) -> AttributeHandler:
 var cur := n
 while cur:
  var a := cur.get_node_or_null(^"AttributeHandler")
  if a is AttributeHandler:
   return a
  cur = cur.get_parent()
 return null
