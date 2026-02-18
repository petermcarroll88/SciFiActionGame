extends Button
class_name ActionBarSlotButton

signal ability_assigned(slot_index: int, item_id: String)

var slot_index: int = -1
var item_id: String = ""
var _hotkey_label: Label
var _cooldown_ratio: float = 0.0
var _cooldown_color: Color = Color(0.0, 0.0, 0.0, 0.6)

func _ready() -> void:
 _ensure_hotkey_label()

func _draw() -> void:
 if _cooldown_ratio <= 0.0:
  return
 var size = get_size()
 var center = size * 0.5
 var radius: float = min(size.x, size.y) * 0.5
 var arc = TAU * _cooldown_ratio
 if arc <= 0.0:
  return
 var start = -PI * 0.5
 var steps: int = max(6, int(48.0 * _cooldown_ratio))
 var points: PackedVector2Array = PackedVector2Array()
 points.append(center)
 var i = 0
 while i <= steps:
  var t: float = float(i) / float(steps)
  var ang: float = start + arc * t
  var p = center + Vector2(cos(ang), sin(ang)) * radius
  points.append(p)
  i += 1
 draw_colored_polygon(points, _cooldown_color)

func _ensure_hotkey_label() -> void:
 if _hotkey_label != null:
  return
 _hotkey_label = Label.new()
 _hotkey_label.name = "HotkeyLabel"
 _hotkey_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
 _hotkey_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
 _hotkey_label.anchor_left = 0.0
 _hotkey_label.anchor_top = 0.7
 _hotkey_label.anchor_right = 1.0
 _hotkey_label.anchor_bottom = 1.0
 _hotkey_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
 _hotkey_label.add_theme_color_override("font_color", Color(1, 1, 1, 1))
 _hotkey_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
 _hotkey_label.add_theme_constant_override("outline_size", 2)
 add_child(_hotkey_label)

func configure(p_slot_index: int) -> void:
 slot_index = p_slot_index

func set_item(p_item_id: String, display_name: String) -> void:
 item_id = p_item_id
 if item_id == "":
  text = ""
  tooltip_text = ""
  return
 text = ""
 tooltip_text = display_name

func set_icon_texture(tex: Texture2D) -> void:
 icon = tex
 icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
 expand_icon = false

func set_hotkey_text(t: String) -> void:
 _ensure_hotkey_label()
 _hotkey_label.text = t

func set_cooldown_ratio(ratio: float) -> void:
 _cooldown_ratio = clamp(ratio, 0.0, 1.0)
 queue_redraw()

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
 if typeof(data) != TYPE_DICTIONARY:
  return false
 var d: Dictionary = data
 return d.has("item_id")

func _drop_data(_at_position: Vector2, data: Variant) -> void:
 if typeof(data) != TYPE_DICTIONARY:
  return
 var d: Dictionary = data
 var new_item_id = String(d.get("item_id", ""))
 if new_item_id == "":
  return
 ability_assigned.emit(slot_index, new_item_id)
