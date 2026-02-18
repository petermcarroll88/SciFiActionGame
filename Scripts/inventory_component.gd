extends Node
class_name InventoryComponent

signal changed

@export var item_defs: Array[ItemDef] = []
@export var bag_size: int = 20
@export var equip_slot_names: PackedStringArray = PackedStringArray(["Head", "Chest", "Weapon", "Trinket"])
@export var starter_item_ids: PackedStringArray = PackedStringArray()

var _stats: StatsComponent
var _bag_slots: PackedStringArray = PackedStringArray()
var _equip_slots: Dictionary = {} # slot_name -> item_id
var _item_lookup: Dictionary = {} # item_id -> ItemDef

func _ready() -> void:
 _stats = _resolve_stats()
 _rebuild_lookup()
 _ensure_shapes()
 if starter_item_ids.size() > 0 and _is_empty_inventory():
  for item_id in starter_item_ids:
   add_item(String(item_id), 1)
 _reapply_all_mods()
 changed.emit()

func add_item(item_id: String, count: int = 1) -> bool:
 if item_id == "" or count <= 0:
  return false
 var def = _get_def(item_id)
 if def == null:
  return false
 var placed = false
 var i = 0
 while i < count:
  var idx = _first_empty_bag_slot()
  if idx < 0:
   break
  _bag_slots[idx] = item_id
  placed = true
  i += 1
 if placed:
  _after_inventory_changed()
 return placed

func remove_item(item_id: String, count: int = 1) -> bool:
 if item_id == "" or count <= 0:
  return false
 var removed = 0
 var i = 0
 while i < _bag_slots.size() and removed < count:
  if _bag_slots[i] == item_id:
   _bag_slots[i] = ""
   removed += 1
  i += 1
 if removed < count:
  for slot_name in equip_slot_names:
   if removed >= count:
    break
   if String(_equip_slots.get(slot_name, "")) == item_id:
    _equip_slots[slot_name] = ""
    removed += 1
 if removed > 0:
  _after_inventory_changed()
 return removed > 0

func get_count(item_id: String) -> int:
 var out = 0
 for bag_item in _bag_slots:
  if bag_item == item_id:
   out += 1
 for slot_name in equip_slot_names:
  if String(_equip_slots.get(slot_name, "")) == item_id:
   out += 1
 return out

func get_items() -> Dictionary:
 var out: Dictionary = {}
 for bag_item in _bag_slots:
  if bag_item == "":
   continue
  out[bag_item] = int(out.get(bag_item, 0)) + 1
 for slot_name in equip_slot_names:
  var item_id = String(_equip_slots.get(slot_name, ""))
  if item_id == "":
   continue
  out[item_id] = int(out.get(item_id, 0)) + 1
 return out

func get_bag_slots() -> PackedStringArray:
 return _bag_slots.duplicate()

func get_equipment_slots() -> Dictionary:
 return _equip_slots.duplicate(true)

func get_item_def(item_id: String) -> ItemDef:
 return _get_def(item_id)

func clear_equipment() -> void:
 for slot_name in equip_slot_names:
  _equip_slots[String(slot_name)] = ""
 _after_inventory_changed()

func move_slot(from_container: String, from_index: int, to_container: String, to_index: int) -> bool:
 var from_item = _get_slot_item(from_container, from_index)
 if from_item == "":
  return false
 if not _can_place_item(from_item, to_container, to_index):
  return false

 var to_item = _get_slot_item(to_container, to_index)
 if to_item != "" and not _can_place_item(to_item, from_container, from_index):
  return false

 _set_slot_item(from_container, from_index, to_item)
 _set_slot_item(to_container, to_index, from_item)
 _after_inventory_changed()
 return true

@rpc("any_peer", "reliable")
func server_move_slot(from_container: String, from_index: int, to_container: String, to_index: int) -> void:
 if not multiplayer.is_server():
  return
 var owner_id: int = 0
 var pawn = get_parent()
 if pawn and pawn.has_meta("owner_peer_id"):
  owner_id = int(pawn.get_meta("owner_peer_id"))
 var sender_id: int = multiplayer.get_remote_sender_id()
 if owner_id != 0 and sender_id != owner_id:
  return
 move_slot(from_container, from_index, to_container, to_index)

func to_dict() -> Dictionary:
 return {
  "bag_slots": _bag_slots.duplicate(),
  "equip_slots": _equip_slots.duplicate(true),
  "bag_size": bag_size,
  "equip_slot_names": equip_slot_names,
  "items": get_items()
 }

func from_dict(data: Dictionary) -> void:
 _rebuild_lookup()
 _bag_slots.clear()
 _equip_slots.clear()

 if data.has("bag_size"):
  bag_size = int(data["bag_size"])
 if data.has("equip_slot_names"):
  equip_slot_names = PackedStringArray(data["equip_slot_names"])

 if data.has("bag_slots"):
  _bag_slots = PackedStringArray(data["bag_slots"])
 if data.has("equip_slots"):
  _equip_slots = data["equip_slots"].duplicate(true)

 # Backwards compatibility for old save schema.
 if _bag_slots.size() == 0 and _equip_slots.size() == 0 and data.has("items"):
  var items: Dictionary = data["items"]
  for item_id in items.keys():
   var c = int(items[item_id])
   var i = 0
   while i < c:
    add_item(String(item_id), 1)
    i += 1

 _ensure_shapes()
 _after_inventory_changed()

func _after_inventory_changed() -> void:
 _reapply_all_mods()
 changed.emit()

func _reapply_all_mods() -> void:
 if _stats == null:
  return
 for slot_name in equip_slot_names:
  _stats.remove_modifier("equip:" + String(slot_name))
 for slot_name in equip_slot_names:
  var item_id = String(_equip_slots.get(slot_name, ""))
  if item_id == "":
   continue
  var def = _get_def(item_id)
  if def == null:
   continue
  _stats.apply_modifier("equip:" + String(slot_name), def.stat_add, def.stat_mul)

func _rebuild_lookup() -> void:
 _item_lookup.clear()
 for def in item_defs:
  if def and def.id != "":
   _item_lookup[def.id] = def

func _get_def(item_id: String) -> ItemDef:
 var d = _item_lookup.get(item_id)
 if d is ItemDef:
  return d
 return null

func _first_empty_bag_slot() -> int:
 var i = 0
 while i < _bag_slots.size():
  if String(_bag_slots[i]) == "":
   return i
  i += 1
 return -1

func _is_empty_inventory() -> bool:
 for item in _bag_slots:
  if String(item) != "":
   return false
 for slot_name in equip_slot_names:
  if String(_equip_slots.get(slot_name, "")) != "":
   return false
 return true

func _ensure_shapes() -> void:
 if bag_size < 1:
  bag_size = 1
 if _bag_slots.size() < bag_size:
  while _bag_slots.size() < bag_size:
   _bag_slots.append("")
 elif _bag_slots.size() > bag_size:
  _bag_slots.resize(bag_size)

 var rebuilt: Dictionary = {}
 for slot_name in equip_slot_names:
  rebuilt[slot_name] = String(_equip_slots.get(slot_name, ""))
 _equip_slots = rebuilt

func _slot_name_from_index(index: int) -> String:
 if index < 0 or index >= equip_slot_names.size():
  return ""
 return String(equip_slot_names[index])

func _container_exists(container: String, index: int) -> bool:
 if container == "bag":
  return index >= 0 and index < _bag_slots.size()
 if container == "equipment":
  return _slot_name_from_index(index) != ""
 return false

func _get_slot_item(container: String, index: int) -> String:
 if not _container_exists(container, index):
  return ""
 if container == "bag":
  return String(_bag_slots[index])
 var slot_name = _slot_name_from_index(index)
 return String(_equip_slots.get(slot_name, ""))

func _set_slot_item(container: String, index: int, item_id: String) -> void:
 if not _container_exists(container, index):
  return
 if container == "bag":
  _bag_slots[index] = item_id
  return
 var slot_name = _slot_name_from_index(index)
 _equip_slots[slot_name] = item_id

func _can_place_item(item_id: String, container: String, index: int) -> bool:
 if not _container_exists(container, index):
  return false
 if item_id == "":
  return true
 var def = _get_def(item_id)
 if def == null:
  return false
 if container == "bag":
  return true
 var slot_name = _slot_name_from_index(index)
 if slot_name == "":
  return false
 return def.equip_slot != "" and def.equip_slot == slot_name

func _resolve_stats() -> StatsComponent:
 var cur = get_parent()
 while cur:
  var s = cur.get_node_or_null(^"Stats")
  if s is StatsComponent:
   return s
  cur = cur.get_parent()
 return null
