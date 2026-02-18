extends CanvasLayer
class_name GameUI

@export var inventory_visible: bool = false
@export var character_visible: bool = false
@export var menu_visible: bool = false

@onready var _inventory_panel: Control = %InventoryPanel
@onready var _character_panel: Control = %CharacterPanel
@onready var _menu_panel: Control = %MenuPanel
@onready var _inventory_grid: GridContainer = %InventoryGrid
@onready var _character_grid: GridContainer = %CharacterGrid
@onready var _inventory_desc: RichTextLabel = %InventoryDescription
@onready var _character_desc: RichTextLabel = %CharacterDescription
@onready var _stats_label: RichTextLabel = %CharacterStats
@onready var _ability_buttons: Array = [
 get_node_or_null(^"Root/HUD/PlayerUI/ActionBar/HBoxContainer/Ability1"),
 get_node_or_null(^"Root/HUD/PlayerUI/ActionBar/HBoxContainer/Ability2"),
 get_node_or_null(^"Root/HUD/PlayerUI/ActionBar/HBoxContainer/Ability3"),
 get_node_or_null(^"Root/HUD/PlayerUI/ActionBar/HBoxContainer/Ability4"),
 get_node_or_null(^"Root/HUD/PlayerUI/ActionBar/HBoxContainer/Ability5")
]
@onready var _scene_manager: SceneManager = get_node_or_null("/root/Main")
@onready var _save_manager: SaveManager = get_node_or_null("/root/Main/SaveManager")

const PRIMARY_SLOT_INDEX: int = 4
const PRIMARY_EQUIP_SLOT: String = "Weapon"
const DEFAULT_PRIMARY_LABEL: String = "Primary"
const NO_PRIMARY_LABEL: String = "No Primary"

var _bound_pawn: Node
var _bound_inventory: InventoryComponent
var _bound_stats: StatsComponent
var _bound_attributes: AttributeHandler

var _bag_slots: Array[InventorySlotButton] = []
var _equip_slots: Array[InventorySlotButton] = []

var _selected_inventory_index: int = -1
var _selected_character_index: int = -1
var _refresh_accum: float = 0.0

func _ready() -> void:
 _apply_visibility()
 _initialize_actionbar()
 _try_bind_local_pawn()
 _refresh_all()

func _initialize_actionbar() -> void:
 var i := 0
 while i < _ability_buttons.size():
  var btn := _ability_buttons[i]
  if btn == null:
   i += 1
   continue
  btn.text = str(i + 1)
  btn.disabled = true
  i += 1

func _process(dt: float) -> void:
 _refresh_accum += dt
 if _refresh_accum < 0.2:
  return
 _refresh_accum = 0.0
 if not is_instance_valid(_bound_pawn):
  _try_bind_local_pawn()
 _refresh_stats_text()

func _unhandled_input(event: InputEvent) -> void:
 if event.is_action_pressed("ToggleInventory"):
  _toggle_inventory()
  get_viewport().set_input_as_handled()
 elif event.is_action_pressed("ToggleCharacter"):
  _toggle_character()
  get_viewport().set_input_as_handled()
 elif event.is_action_pressed("ToggleGameMenu"):
  _toggle_menu()
  get_viewport().set_input_as_handled()

func _toggle_inventory() -> void:
 inventory_visible = not inventory_visible
 if inventory_visible:
  character_visible = false
  menu_visible = false
 _apply_visibility()

func _toggle_character() -> void:
 character_visible = not character_visible
 if character_visible:
  inventory_visible = false
  menu_visible = false
 _apply_visibility()

func _toggle_menu() -> void:
 menu_visible = not menu_visible
 if menu_visible:
  inventory_visible = false
  character_visible = false
 _apply_visibility()

func _apply_visibility() -> void:
 if _inventory_panel:
  _inventory_panel.visible = inventory_visible
 if _character_panel:
  _character_panel.visible = character_visible
 if _menu_panel:
  _menu_panel.visible = menu_visible
 var any_open := inventory_visible or character_visible or menu_visible
 if any_open:
  Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
 else:
  Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _try_bind_local_pawn() -> void:
 var pawn := _find_local_pawn()
 if pawn == null:
  return
 if pawn == _bound_pawn and is_instance_valid(_bound_inventory):
  return

 _bound_pawn = pawn
 _bound_inventory = _find_inventory(pawn)
 _bound_stats = _find_stats(pawn)
 _bound_attributes = _find_attributes(pawn)

 if _bound_inventory:
  if not _bound_inventory.changed.is_connected(_on_inventory_changed):
   _bound_inventory.changed.connect(_on_inventory_changed)
  _rebuild_slot_grids()
 if _bound_stats:
  if not _bound_stats.stats_changed.is_connected(_on_stats_changed):
   _bound_stats.stats_changed.connect(_on_stats_changed)
 if _bound_attributes:
  if not _bound_attributes.health_changed.is_connected(_on_health_changed):
   _bound_attributes.health_changed.connect(_on_health_changed)

 _refresh_all()

func _rebuild_slot_grids() -> void:
 if _bound_inventory == null:
  return
 _clear_children(_inventory_grid)
 _clear_children(_character_grid)
 _bag_slots.clear()
 _equip_slots.clear()

 _inventory_grid.columns = 5
 _character_grid.columns = 2

 var i := 0
 while i < _bound_inventory.bag_size:
  var slot := _create_slot("bag", i, "Bag %d" % (i + 1))
  _inventory_grid.add_child(slot)
  _bag_slots.append(slot)
  i += 1

 i = 0
 while i < _bound_inventory.equip_slot_names.size():
  var slot_name := String(_bound_inventory.equip_slot_names[i])
  var slot := _create_slot("equipment", i, slot_name)
  _character_grid.add_child(slot)
  _equip_slots.append(slot)
  i += 1

func _create_slot(container: String, index: int, slot_name: String) -> InventorySlotButton:
 var slot := InventorySlotButton.new()
 slot.custom_minimum_size = Vector2(100, 48)
 slot.configure(container, index, slot_name)
 slot.slot_selected.connect(_on_slot_selected)
 slot.move_requested.connect(_on_move_requested)
 return slot

func _refresh_all() -> void:
 _refresh_inventory_grid()
 _refresh_equipment_grid()
 _refresh_stats_text()
 _refresh_descriptions()
 _refresh_primary_hotbar_slot()

func _refresh_primary_hotbar_slot() -> void:
 if PRIMARY_SLOT_INDEX < 0 or PRIMARY_SLOT_INDEX >= _ability_buttons.size():
  return
 var btn := _ability_buttons[PRIMARY_SLOT_INDEX]
 if btn == null:
  return
 var primary := _current_primary_from_weapon()
 if primary.is_empty():
  btn.text = NO_PRIMARY_LABEL
  btn.tooltip_text = "Equip a weapon to assign a primary fire ability."
  btn.disabled = true
  return
 var ability_label := String(primary.get("label", DEFAULT_PRIMARY_LABEL))
 var ability_id := String(primary.get("ability_id", ""))
 btn.text = ability_label
 btn.tooltip_text = "Ability: %s\nInput: Left Mouse / Ability1" % ability_id
 btn.disabled = false

func _current_primary_from_weapon() -> Dictionary:
 if _bound_inventory == null:
  return {}
 var equipped: Dictionary = _bound_inventory.get_equipment_slots()
 var weapon_id := String(equipped.get(PRIMARY_EQUIP_SLOT, ""))
 if weapon_id == "":
  return {}
 var def := _bound_inventory.get_item_def(weapon_id)
 if def == null:
  return {}
 var ability_id := String(def.primary_ability_id)
 if ability_id == "":
  return {}
 var ability_label := String(def.primary_ability_label)
 if ability_label == "":
  ability_label = DEFAULT_PRIMARY_LABEL
 return {
  "ability_id": ability_id,
  "label": ability_label
 }

func _refresh_inventory_grid() -> void:
 if _bound_inventory == null:
  return
 var bag := _bound_inventory.get_bag_slots()
 var i := 0
 while i < _bag_slots.size():
  var item_id := ""
  if i < bag.size():
   item_id = String(bag[i])
  var item_name := _item_display_name(item_id)
  _bag_slots[i].set_item(item_id, item_name)
  i += 1

func _refresh_equipment_grid() -> void:
 if _bound_inventory == null:
  return
 var eq := _bound_inventory.get_equipment_slots()
 var i := 0
 while i < _equip_slots.size():
  var slot_name := ""
  if i < _bound_inventory.equip_slot_names.size():
   slot_name = String(_bound_inventory.equip_slot_names[i])
  var item_id := String(eq.get(slot_name, ""))
  var item_name := _item_display_name(item_id)
  _equip_slots[i].set_item(item_id, item_name)
  i += 1

func _refresh_stats_text() -> void:
 if _stats_label == null:
  return
 var lines: PackedStringArray = []
 if _bound_attributes:
  lines.append("Health: %.0f / %.0f" % [_bound_attributes.health, _bound_attributes._max_health_total()])
 if _bound_stats:
  lines.append("Damage: %.1f" % _bound_stats.get_stat("damage", 0.0))
  lines.append("Max Resource: %.1f" % _bound_stats.get_stat("max_resource", 0.0))
 if _bound_attributes:
  lines.append("Armor: %.2f" % (_bound_attributes.base_armor + _bound_attributes._armor_bonus))
 _stats_label.text = "\n".join(lines)

func _refresh_descriptions() -> void:
 if _inventory_desc:
  _inventory_desc.text = _description_for("bag", _selected_inventory_index)
 if _character_desc:
  _character_desc.text = _description_for("equipment", _selected_character_index)

func _description_for(container: String, index: int) -> String:
 if _bound_inventory == null:
  return "No local inventory bound yet."
 if index < 0:
  return "Select an item slot for details."
 var item_id := ""
 if container == "bag":
  var bag := _bound_inventory.get_bag_slots()
  if index < bag.size():
   item_id = String(bag[index])
 elif container == "equipment":
  if index < _bound_inventory.equip_slot_names.size():
   var slot_name := String(_bound_inventory.equip_slot_names[index])
   item_id = String(_bound_inventory.get_equipment_slots().get(slot_name, ""))
 if item_id == "":
  return "Empty slot."
 var def := _bound_inventory.get_item_def(item_id)
 if def == null:
  return item_id
 var lines := PackedStringArray()
 lines.append(def.display_name)
 lines.append(def.description)
 if def.equip_slot != "":
  lines.append("Equip Slot: " + def.equip_slot)
 if def.stat_add.size() > 0:
  lines.append("Flat: " + str(def.stat_add))
 if def.stat_mul.size() > 0:
  lines.append("Multiplier: " + str(def.stat_mul))
 return "\n".join(lines)

func _item_display_name(item_id: String) -> String:
 if item_id == "":
  return ""
 if _bound_inventory == null:
  return item_id
 var def := _bound_inventory.get_item_def(item_id)
 if def == null:
  return item_id
 if def.display_name == "":
  return def.id
 return def.display_name

func _on_slot_selected(container_type: String, slot_index: int) -> void:
 if container_type == "bag":
  _selected_inventory_index = slot_index
 elif container_type == "equipment":
  _selected_character_index = slot_index
 _refresh_descriptions()

func _on_move_requested(from_container: String, from_index: int, to_container: String, to_index: int) -> void:
 if _bound_inventory == null:
  return
 if _bound_inventory.move_slot(from_container, from_index, to_container, to_index):
  if from_container == "bag":
   _selected_inventory_index = from_index
  elif from_container == "equipment":
   _selected_character_index = from_index
  if to_container == "bag":
   _selected_inventory_index = to_index
  elif to_container == "equipment":
   _selected_character_index = to_index
  _refresh_all()

func _on_inventory_changed() -> void:
 _refresh_all()

func _on_stats_changed() -> void:
 _refresh_stats_text()

func _on_health_changed(_cur: float, _maxv: float) -> void:
 _refresh_stats_text()

func _on_resume_pressed() -> void:
 menu_visible = false
 _apply_visibility()

func _on_options_pressed() -> void:
 # Placeholder for options panel content.
 pass

func _on_leave_session_pressed() -> void:
 if multiplayer.multiplayer_peer:
  multiplayer.multiplayer_peer.close()
 if _scene_manager:
  _scene_manager.load_menu_scene.rpc()

func _on_load_save_pressed() -> void:
 var pawn := _find_local_pawn()
 if pawn == null:
  return
 var peer_id := multiplayer.get_unique_id()
 var stats := _find_stats(pawn)
 var inv := _find_inventory(pawn)
 var attrs := _find_attributes(pawn)
 if multiplayer.is_server():
  if _save_manager:
   _save_manager.load_player(peer_id, stats, inv, attrs)
 else:
  if _save_manager:
   _save_manager.request_load.rpc_id(1, peer_id, pawn.get_path())

func _on_exit_game_pressed() -> void:
 get_tree().quit()

func _find_local_pawn() -> Node:
 for n in get_tree().get_nodes_in_group("players"):
  if n.has_meta("owner_peer_id"):
   if int(n.get_meta("owner_peer_id")) == multiplayer.get_unique_id():
    return n
  if n is PlayerCharacter:
   if n.owner_peer_id == multiplayer.get_unique_id():
    return n
 return null

func _clear_children(n: Node) -> void:
 if n == null:
  return
 for c in n.get_children():
  c.queue_free()

func _find_stats(pawn: Node) -> StatsComponent:
 if pawn == null:
  return null
 var s := pawn.get_node_or_null(^"Stats")
 if s is StatsComponent:
  return s
 return null

func _find_inventory(pawn: Node) -> InventoryComponent:
 if pawn == null:
  return null
 var i := pawn.get_node_or_null(^"Inventory")
 if i is InventoryComponent:
  return i
 return null

func _find_attributes(pawn: Node) -> AttributeHandler:
 if pawn == null:
  return null
 var a := pawn.get_node_or_null(^"AttributeHandler")
 if a is AttributeHandler:
  return a
 return null
