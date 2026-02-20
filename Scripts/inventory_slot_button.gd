extends Button
class_name InventorySlotButton

signal slot_selected(container_type: String, slot_index: int)
signal move_requested(from_container: String, from_index: int, to_container: String, to_index: int)

var container_type: String = "bag"
var slot_index: int = -1
var slot_name: String = ""
var item_id: String = ""
var item_display_name: String = ""
var _bg_style: StyleBoxTexture
var _name_label: Label
var _slot_label: Label

const SLOT_BG_BAG: Texture2D = preload("res://UI BackgroundTextures/SingleActionbarButton.png")
const SLOT_BG_EQUIPMENT: Texture2D = preload("res://UI BackgroundTextures/MediumShortBox.png")

func _ready() -> void:
 pressed.connect(_on_pressed)
 _apply_bg_style()
 _ensure_labels()

func configure(container: String, index: int, p_slot_name: String) -> void:
 container_type = container
 slot_index = index
 slot_name = p_slot_name
 _apply_bg_style()
 _refresh_label()

func set_item(p_item_id: String, p_item_display_name: String) -> void:
 item_id = p_item_id
 item_display_name = p_item_display_name
 _refresh_label()

func set_overlay_name(text_value: String) -> void:
 _ensure_labels()
 _name_label.text = text_value
 _name_label.visible = text_value != ""

func set_slot_label(text_value: String, visible: bool = true) -> void:
 _ensure_labels()
 _slot_label.text = text_value
 _slot_label.visible = visible and text_value != ""

func set_icon_texture(tex: Texture2D) -> void:
 icon = tex
 icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
 expand_icon = true

func _on_pressed() -> void:
 slot_selected.emit(container_type, slot_index)

func _refresh_label() -> void:
 text = ""
 if item_id == "":
  tooltip_text = slot_name
 else:
  tooltip_text = item_display_name

func _apply_bg_style() -> void:
 if _bg_style == null:
  _bg_style = StyleBoxTexture.new()
 if container_type == "equipment":
  _bg_style.texture = SLOT_BG_EQUIPMENT
 else:
  _bg_style.texture = SLOT_BG_BAG
 add_theme_stylebox_override("normal", _bg_style)
 add_theme_stylebox_override("hover", _bg_style)
 add_theme_stylebox_override("pressed", _bg_style)

func _ensure_labels() -> void:
 if _name_label == null:
  _name_label = Label.new()
  _name_label.name = "ItemName"
  _name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _name_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
  _name_label.anchor_left = 0.0
  _name_label.anchor_top = 0.55
  _name_label.anchor_right = 1.0
  _name_label.anchor_bottom = 0.85
  _name_label.offset_left = 2.0
  _name_label.offset_right = -2.0
  _name_label.offset_top = 0.0
  _name_label.offset_bottom = -2.0
  _name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
  _name_label.add_theme_color_override("font_color", Color(1, 1, 1, 1))
  _name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
  _name_label.add_theme_constant_override("outline_size", 2)
  add_child(_name_label)
 if _slot_label == null:
  _slot_label = Label.new()
  _slot_label.name = "SlotLabel"
  _slot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _slot_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
  _slot_label.anchor_left = 0.0
  _slot_label.anchor_top = 0.85
  _slot_label.anchor_right = 1.0
  _slot_label.anchor_bottom = 1.0
  _slot_label.offset_left = 2.0
  _slot_label.offset_right = -2.0
  _slot_label.offset_top = 0.0
  _slot_label.offset_bottom = -2.0
  _slot_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
  _slot_label.add_theme_color_override("font_color", Color(1, 1, 1, 1))
  _slot_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
  _slot_label.add_theme_constant_override("outline_size", 2)
  add_child(_slot_label)

func _get_drag_data(_at_position: Vector2) -> Variant:
 if item_id == "":
  return null
 var preview = Label.new()
 preview.text = item_display_name
 set_drag_preview(preview)
 return {
  "from_container": container_type,
  "from_index": slot_index,
  "item_id": item_id
 }

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
 if typeof(data) != TYPE_DICTIONARY:
  return false
 var d: Dictionary = data
 return d.has("from_container") and d.has("from_index") and d.has("item_id")

func _drop_data(_at_position: Vector2, data: Variant) -> void:
 if typeof(data) != TYPE_DICTIONARY:
  return
 var d: Dictionary = data
 move_requested.emit(String(d["from_container"]), int(d["from_index"]), container_type, slot_index)
