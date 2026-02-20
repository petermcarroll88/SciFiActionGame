extends CanvasLayer
class_name GameUI

@export var inventory_visible: bool = false
@export var character_visible: bool = false
@export var menu_visible: bool = false
@export var capture_mouse_when_no_ui: bool = false

@onready var _root: Control = $Root
@onready var _inventory_panel: Control = %InventoryPanel
@onready var _character_panel: Control = %CharacterPanel
@onready var _menu_panel: Control = %MenuPanel
@onready var _inventory_margin: MarginContainer = get_node_or_null("Root/InventoryPanel/InventoryMargin")
@onready var _character_margin: MarginContainer = get_node_or_null("Root/CharacterPanel/CharacterMargin")
@onready var _inventory_grid: GridContainer = %InventoryGrid
@onready var _character_grid: GridContainer = %CharacterGrid
@onready var _inventory_desc: RichTextLabel = %InventoryDescription
@onready var _character_desc: RichTextLabel = %CharacterDescription
@onready var _stats_label: RichTextLabel = %CharacterStats
@onready var _hud_health_bar: ProgressBar = get_node_or_null("Root/HUD/PlayerUI/Panel/VBoxContainer/HealthBar")
@onready var _hud_mana_bar: ProgressBar = get_node_or_null("Root/HUD/PlayerUI/Panel/VBoxContainer/ManaBar")
@onready var _hud_action_bar: Control = get_node_or_null("Root/HUD/PlayerUI/ActionBar/HBoxContainer")
@onready var _ability_library: AbilityLibrary = preload("res://Resources/Abilities/ability_library.tres")
@onready var _scene_manager: SceneManager = get_node_or_null("/root/Main")
@onready var _save_manager: SaveManager = get_node_or_null("/root/Main/SaveManager")

var _bound_pawn: Node
var _bound_inventory: InventoryComponent
var _bound_stats: StatsComponent
var _bound_attributes: AttributeHandler

var _bag_slots: Array[InventorySlotButton] = []
var _equip_slots: Array[InventorySlotButton] = []

var _selected_inventory_index: int = -1
var _selected_character_index: int = -1
var _refresh_accum: float = 0.0
var _action_bar_slots: Array[ActionBarSlotButton] = []
var _action_bar_items: PackedStringArray = PackedStringArray(["", "", "", "", ""])

const LARGE_TALL_TOP_PADDING_RATIO: float = 0.2
const LARGE_TALL_SIDE_MARGIN: int = 10
const LARGE_TALL_BOTTOM_MARGIN: int = 10

func _ready() -> void:
 _apply_visibility()
 _apply_large_tall_padding()
 if _inventory_panel:
  _inventory_panel.resized.connect(_apply_large_tall_padding)
 if _character_panel:
  _character_panel.resized.connect(_apply_large_tall_padding)
 _bind_action_bar()
 _try_bind_local_pawn()
 _refresh_all()

func _process(dt: float) -> void:
 _refresh_accum += dt
 _refresh_action_bar_cooldowns()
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
  menu_visible = false
 _apply_visibility()

func _toggle_character() -> void:
 character_visible = not character_visible
 if character_visible:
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
 var any_open = inventory_visible or character_visible or menu_visible
 if _root:
  _root.mouse_filter = Control.MOUSE_FILTER_STOP if any_open else Control.MOUSE_FILTER_IGNORE
 if any_open or not capture_mouse_when_no_ui:
  Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
 else:
  Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _apply_large_tall_padding() -> void:
 _apply_panel_padding(_inventory_panel, _inventory_margin)
 _apply_panel_padding(_character_panel, _character_margin)

func _apply_panel_padding(panel: Control, margin: MarginContainer) -> void:
 if panel == null or margin == null:
  return
 var top_padding = int(round(panel.size.y * LARGE_TALL_TOP_PADDING_RATIO))
 margin.add_theme_constant_override("margin_left", LARGE_TALL_SIDE_MARGIN)
 margin.add_theme_constant_override("margin_top", top_padding)
 margin.add_theme_constant_override("margin_right", LARGE_TALL_SIDE_MARGIN)
 margin.add_theme_constant_override("margin_bottom", LARGE_TALL_BOTTOM_MARGIN)

func _try_bind_local_pawn() -> void:
 var pawn = _find_local_pawn()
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
  if not _bound_attributes.resource_changed.is_connected(_on_resource_changed):
   _bound_attributes.resource_changed.connect(_on_resource_changed)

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

 var i = 0
 while i < _bound_inventory.bag_size:
  var slot = _create_slot("bag", i, "Bag %d" % (i + 1))
  _inventory_grid.add_child(slot)
  _bag_slots.append(slot)
  i += 1

 i = 0
 while i < _bound_inventory.equip_slot_names.size():
  var slot_name = String(_bound_inventory.equip_slot_names[i])
  var slot = _create_slot("equipment", i, slot_name)
  _character_grid.add_child(slot)
  _equip_slots.append(slot)
  i += 1

func _create_slot(container: String, index: int, slot_name: String) -> InventorySlotButton:
 var slot = InventorySlotButton.new()
 if container == "equipment":
  slot.custom_minimum_size = Vector2(64, 80)
 else:
  slot.custom_minimum_size = Vector2(64, 64)
 slot.configure(container, index, slot_name)
 slot.slot_selected.connect(_on_slot_selected)
 slot.move_requested.connect(_on_move_requested)
 return slot

func _refresh_all() -> void:
 _refresh_inventory_grid()
 _refresh_equipment_grid()
 _refresh_stats_text()
 _refresh_health_bar()
 _refresh_mana_bar()
 _refresh_action_bar()
 _refresh_descriptions()

func _refresh_inventory_grid() -> void:
 if _bound_inventory == null:
  return
 var bag = _bound_inventory.get_bag_slots()
 var i = 0
 while i < _bag_slots.size():
  var item_id = ""
  if i < bag.size():
   item_id = String(bag[i])
  var item_name = _item_display_name(item_id)
  _bag_slots[i].set_item(item_id, item_name)
  _bag_slots[i].set_overlay_name(item_name)
  _bag_slots[i].set_slot_label("", false)
  _bag_slots[i].tooltip_text = _item_tooltip(item_id, _bag_slots[i].slot_name)
  var icon: Texture2D = null
  if item_id != "":
   var def = _bound_inventory.get_item_def(item_id)
   if def:
    icon = def.icon
  _bag_slots[i].set_icon_texture(icon)
  i += 1

func _refresh_equipment_grid() -> void:
 if _bound_inventory == null:
  return
 var eq = _bound_inventory.get_equipment_slots()
 var i = 0
 while i < _equip_slots.size():
  var slot_name = ""
  if i < _bound_inventory.equip_slot_names.size():
   slot_name = String(_bound_inventory.equip_slot_names[i])
  var item_id = String(eq.get(slot_name, ""))
  var item_name = _item_display_name(item_id)
  _equip_slots[i].set_item(item_id, item_name)
  _equip_slots[i].set_overlay_name(item_name)
  _equip_slots[i].set_slot_label(slot_name, true)
  _equip_slots[i].tooltip_text = _item_tooltip(item_id, slot_name)
  var icon: Texture2D = null
  if item_id != "":
   var def = _bound_inventory.get_item_def(item_id)
   if def:
    icon = def.icon
  _equip_slots[i].set_icon_texture(icon)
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
 var item_id = ""
 if container == "bag":
  var bag = _bound_inventory.get_bag_slots()
  if index < bag.size():
   item_id = String(bag[index])
 elif container == "equipment":
  if index < _bound_inventory.equip_slot_names.size():
   var slot_name = String(_bound_inventory.equip_slot_names[index])
   item_id = String(_bound_inventory.get_equipment_slots().get(slot_name, ""))
 if item_id == "":
  return "Empty slot."
 var def = _bound_inventory.get_item_def(item_id)
 if def == null:
  return item_id
 var lines = PackedStringArray()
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
 var def = _bound_inventory.get_item_def(item_id)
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
 if multiplayer.is_server():
  if not _bound_inventory.move_slot(from_container, from_index, to_container, to_index):
   return
 else:
  if not _bound_inventory.move_slot(from_container, from_index, to_container, to_index):
   return
  _bound_inventory.server_move_slot.rpc_id(1, from_container, from_index, to_container, to_index)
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
 _validate_action_bar_items()
 _refresh_all()

func _on_stats_changed() -> void:
 _refresh_stats_text()

func _on_health_changed(_cur: float, _maxv: float) -> void:
 _refresh_stats_text()
 _refresh_health_bar()

func _on_resource_changed(_cur: float, _maxv: float) -> void:
 _refresh_mana_bar()

func _refresh_health_bar() -> void:
 if _hud_health_bar == null or _bound_attributes == null:
  return
 var maxv: float = _bound_attributes._max_health_total()
 if maxv <= 0.0:
  _hud_health_bar.value = 0.0
  return
 _hud_health_bar.max_value = maxv
 _hud_health_bar.value = _bound_attributes.health

func _refresh_mana_bar() -> void:
 if _hud_mana_bar == null or _bound_attributes == null:
  return
 var maxv: float = _bound_attributes._max_resource_total()
 if maxv <= 0.0:
  _hud_mana_bar.value = 0.0
  return
 _hud_mana_bar.max_value = maxv
 _hud_mana_bar.value = _bound_attributes.resource

func _bind_action_bar() -> void:
 _action_bar_slots.clear()
 if _hud_action_bar == null:
  push_warning("Action bar container not found on PlayerUI.")
  return
 var i = 0
 while i < _hud_action_bar.get_child_count():
  var node = _hud_action_bar.get_child(i)
  if node is ActionBarSlotButton:
   var slot = node as ActionBarSlotButton
   slot.configure(i)
   slot.set_hotkey_text(_slot_hotkey_label(i))
   if not slot.ability_assigned.is_connected(_on_action_bar_assigned):
    slot.ability_assigned.connect(_on_action_bar_assigned)
   _action_bar_slots.append(slot)
  i += 1
 _refresh_action_bar()

func _on_action_bar_assigned(slot_index: int, item_id: String) -> void:
 if slot_index < 0 or slot_index >= _action_bar_items.size():
  return
 if slot_index == 4:
  return
 if _bound_inventory == null:
  return
 if _bound_inventory.get_count(item_id) <= 0:
  return
 var item_def = _bound_inventory.get_item_def(item_id)
 if item_def == null or item_def.ability_id == "":
  return
 _action_bar_items[slot_index] = item_id
 _refresh_action_bar()

func _validate_action_bar_items() -> void:
 if _bound_inventory == null:
  return
 var i = 0
 while i < _action_bar_items.size():
  var item_id = String(_action_bar_items[i])
  if item_id != "" and _bound_inventory.get_count(item_id) <= 0:
   _action_bar_items[i] = ""
  i += 1

func _refresh_action_bar() -> void:
 if _action_bar_slots.size() == 0:
  return
 var ability_component = _get_ability_component()
 var i = 0
 while i < _action_bar_slots.size():
  var item_id = ""
  if i < _action_bar_items.size():
   item_id = String(_action_bar_items[i])
  var label = ""
  var icon: Texture2D = null
  var ability_id = ""
  if item_id != "" and _bound_inventory != null:
   var def = _bound_inventory.get_item_def(item_id)
   if def:
    icon = def.icon
    ability_id = def.ability_id
    label = def.display_name
  if item_id == "" and i == 4 and ability_component != null:
   ability_id = ability_component.get_slot(4)
   var ad = _ability_library_get(ability_id)
   if ad:
    icon = ad.icon
    label = ad.display_name
  _action_bar_slots[i].set_item(item_id, label)
  _action_bar_slots[i].set_icon_texture(icon)
  _action_bar_slots[i].set_hotkey_text(_slot_hotkey_label(i))
  _action_bar_slots[i].tooltip_text = _ability_tooltip(ability_id)
  if ability_component != null:
   if ability_id != "":
    ability_component.set_slot(i, ability_id)
  i += 1
 if ability_component != null and _bound_inventory != null:
  ability_component.refresh_weapon_primary_from_inventory(_bound_inventory)

func _refresh_action_bar_cooldowns() -> void:
 if _action_bar_slots.size() == 0:
  return
 var ability_component = _get_ability_component()
 if ability_component == null:
  var j = 0
  while j < _action_bar_slots.size():
   _action_bar_slots[j].set_cooldown_ratio(0.0)
   j += 1
  return
 var i = 0
 while i < _action_bar_slots.size():
  var item_id = ""
  if i < _action_bar_items.size():
   item_id = String(_action_bar_items[i])
  var ability_id = ""
  if item_id != "" and _bound_inventory != null:
   var def = _bound_inventory.get_item_def(item_id)
   if def:
    ability_id = def.ability_id
  if item_id == "" and i == 4:
   ability_id = ability_component.get_slot(4)
  var ratio: float = 0.0
  if ability_id != "":
   ratio = ability_component.get_cooldown_ratio(ability_id)
  _action_bar_slots[i].set_cooldown_ratio(ratio)
  i += 1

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
 var pawn = _find_local_pawn()
 if pawn == null:
  return
 var peer_id = multiplayer.get_unique_id()
 var stats = _find_stats(pawn)
 var inv = _find_inventory(pawn)
 var attrs: AttributeHandler = _find_attributes(pawn)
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

func _get_ability_component() -> AbilityComponent:
 if _bound_pawn == null:
  return null
 var n = _bound_pawn.get_node_or_null(^"AbilityComponent")
 if n is AbilityComponent:
  return n
 return null

func _slot_hotkey_label(slot_index: int) -> String:
 if slot_index == 0:
  return "Q"
 if slot_index == 1:
  return "W"
 if slot_index == 2:
  return "E"
 if slot_index == 3:
  return "R"
 if slot_index == 4:
  return "LMB"
 return ""

func _ability_tooltip(ability_id: String) -> String:
 if ability_id == "":
  return ""
 var def = _ability_library_get(ability_id)
 if def == null:
  return ability_id
 var dmg = _ability_damage_summary(def)
 var parts: PackedStringArray = []
 parts.append(def.display_name)
 if def.element != "":
  parts.append("Element: " + def.element)
 if dmg != "":
  parts.append(dmg)
 if def.mana_cost > 0.0:
  parts.append("Mana: %.0f" % def.mana_cost)
 if def.cooldown > 0.0:
  parts.append("Cooldown: %.1fs" % def.cooldown)
 if def.description != "":
  parts.append(def.description)
 return "\n".join(parts)

func _item_tooltip(item_id: String, slot_fallback: String) -> String:
 if item_id == "":
  return slot_fallback
 if _bound_inventory == null:
  return item_id
 var def: ItemDef = _bound_inventory.get_item_def(item_id)
 if def == null:
  return item_id
 var parts: PackedStringArray = []
 var name = def.display_name
 if name == "":
  name = item_id
 parts.append(name)

 var is_ability: bool = def.item_kind == "ability" or def.ability_id != ""
 var is_equipment: bool = def.equip_slot != "" or def.item_kind == "weapon" or def.item_kind == "armor"
 if is_ability:
  parts.append("Type: Ability")
  var ad = _ability_library_get(def.ability_id)
  if ad and ad.element != "":
   parts.append("Element: " + ad.element)
 elif is_equipment:
  parts.append("Type: Equipment")
  if def.equip_slot != "":
   parts.append("Slot: " + def.equip_slot)
  var bonus = _format_stat_bonuses(def)
  if bonus != "":
   parts.append("Bonuses: " + bonus)
 else:
  parts.append("Type: Item")

 var desc = def.description
 if desc == "" and is_ability:
  var ad2 = _ability_library_get(def.ability_id)
  if ad2 and ad2.description != "":
   desc = ad2.description
 if desc != "":
  parts.append(desc)
 return "\n".join(parts)

func _format_stat_bonuses(def: ItemDef) -> String:
 if def == null:
  return ""
 var parts: PackedStringArray = []
 for k in def.stat_add.keys():
  var v = float(def.stat_add[k])
  if v != 0.0:
   parts.append("%s%.0f %s" % ["+" if v > 0.0 else "", v, String(k)])
 for k in def.stat_mul.keys():
  var v = float(def.stat_mul[k])
  if v != 0.0:
   parts.append("%s%.0f%% %s" % ["+" if v > 0.0 else "", v * 100.0, String(k)])
 return ", ".join(parts)

func _ability_library_get(ability_id: String) -> AbilityDef:
 if _ability_library == null:
  return null
 for d in _ability_library.abilities:
  if d and d.id == ability_id:
   return d
 return null

func _ability_damage_summary(def: AbilityDef) -> String:
 if def == null:
  return ""
 for e in def.effects:
  if e and e.effect_type == "damage":
   return "Damage: %.0f" % e.magnitude
  if e and e.effect_type == "heal":
   return "Heal: %.0f" % e.magnitude
 return ""

func _clear_children(n: Node) -> void:
 if n == null:
  return
 for c in n.get_children():
  c.queue_free()

func _find_stats(pawn: Node) -> StatsComponent:
 if pawn == null:
  return null
 var s = pawn.get_node_or_null(^"Stats")
 if s is StatsComponent:
  return s
 return null

func _find_inventory(pawn: Node) -> InventoryComponent:
 if pawn == null:
  return null
 var i = pawn.get_node_or_null(^"Inventory")
 if i is InventoryComponent:
  return i
 return null

func _find_attributes(pawn: Node) -> AttributeHandler:
 if pawn == null:
  return null
 var a = pawn.get_node_or_null(^"AttributeHandler")
 if a is AttributeHandler:
  return a
 return null
