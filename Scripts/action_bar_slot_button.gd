extends Button
class_name ActionBarSlotButton

signal ability_assigned(slot_index: int, item_id: String)

var slot_index: int = -1
var item_id: String = ""
var _hotkey_label: Label

func _ready() -> void:
 _ensure_hotkey_label()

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
