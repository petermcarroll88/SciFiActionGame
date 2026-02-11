extends Button
class_name InventorySlotButton

signal slot_selected(container_type: String, slot_index: int)
signal move_requested(from_container: String, from_index: int, to_container: String, to_index: int)

var container_type: String = "bag"
var slot_index: int = -1
var slot_name: String = ""
var item_id: String = ""
var item_display_name: String = ""

func _ready() -> void:
 pressed.connect(_on_pressed)

func configure(container: String, index: int, p_slot_name: String) -> void:
 container_type = container
 slot_index = index
 slot_name = p_slot_name
 _refresh_label()

func set_item(p_item_id: String, p_item_display_name: String) -> void:
 item_id = p_item_id
 item_display_name = p_item_display_name
 _refresh_label()

func _on_pressed() -> void:
 slot_selected.emit(container_type, slot_index)

func _refresh_label() -> void:
 if item_id == "":
  text = "[" + slot_name + "]"
 else:
  text = item_display_name
 tooltip_text = text

func _get_drag_data(_at_position: Vector2) -> Variant:
 if item_id == "":
  return null
 var preview := Label.new()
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
