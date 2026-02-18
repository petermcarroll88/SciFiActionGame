extends Node
class_name SaveManager

@export var save_slot: String = "slot1"
@export var autosave: bool = true
@export var autosave_delay_sec: float = 0.5
@export var force_test_stats: bool = true

var _pending: Dictionary = {} # peer_id -> bool

func bind_player(peer_id: int, pawn: Node) -> void:
 if not multiplayer.is_server():
  return
 if pawn == null:
  return
 var stats: StatsComponent = _find_stats(pawn)
 var inv: InventoryComponent = _find_inventory(pawn)
 var attrs: AttributeHandler = _find_attributes(pawn)
 load_player(peer_id, stats, inv, attrs)

 if autosave:
  if stats:
   stats.stats_changed.connect(func():
    request_save(peer_id, stats, inv, attrs)
   )
  if inv:
   inv.changed.connect(func():
    request_save(peer_id, stats, inv, attrs)
   )

func request_save(peer_id: int, stats: StatsComponent, inv: InventoryComponent, attrs: AttributeHandler) -> void:
 if not multiplayer.is_server():
  return
 if _pending.get(peer_id, false):
  return
 _pending[peer_id] = true
 get_tree().create_timer(autosave_delay_sec).timeout.connect(func():
  _pending.erase(peer_id)
  save_player(peer_id, stats, inv, attrs)
 )

func save_player(peer_id: int, stats: StatsComponent, inv: InventoryComponent, attrs: AttributeHandler) -> void:
 if not multiplayer.is_server():
  return
 var data: Dictionary = {
  "peer_id": peer_id,
  "stats": stats.to_dict() if stats else {},
  "inventory": inv.to_dict() if inv else {},
  "attributes": attrs.to_dict() if attrs else {}
 }
 var dir_path: String = _slot_dir()
 DirAccess.make_dir_recursive_absolute(dir_path)
 var file_path: String = _player_file(peer_id)
 var f: FileAccess = FileAccess.open(file_path, FileAccess.WRITE)
 if f:
  f.store_string(JSON.stringify(data))
  f.close()

func load_player(peer_id: int, stats: StatsComponent, inv: InventoryComponent, attrs: AttributeHandler) -> void:
 if not multiplayer.is_server():
  return
 var file_path: String = _player_file(peer_id)
 if not FileAccess.file_exists(file_path):
  return
 var f: FileAccess = FileAccess.open(file_path, FileAccess.READ)
 if f == null:
  return
 var text: String = f.get_as_text()
 f.close()
 var parsed: Variant = JSON.parse_string(text)
 if typeof(parsed) != TYPE_DICTIONARY:
  return
 var data: Dictionary = parsed as Dictionary
 if stats and data.has("stats"):
  stats.from_dict(data["stats"])
 if stats and force_test_stats:
  stats.set_base_stats({
   "max_health": 100.0,
   "max_resource": 1000.0,
   "damage": 10.0
  })
 if inv and data.has("inventory"):
  inv.from_dict(data["inventory"])
  if inv.get_count("ability_cryo_drone_orb") <= 0:
   inv.add_item("ability_cryo_drone_orb", 1)
 if attrs and data.has("attributes"):
  attrs.from_dict(data["attributes"])
 if peer_id == multiplayer.get_unique_id():
  if inv:
   inv.clear_equipment()
   if inv.get_count("plasma_rifle") <= 0:
    inv.add_item("plasma_rifle", 1)
  if attrs:
   attrs.restore_full()

@rpc("any_peer", "call_local", "reliable")
func request_load(peer_id: int, pawn_path: NodePath) -> void:
 if not multiplayer.is_server():
  return
 var pawn: Node = get_node_or_null(pawn_path)
 if pawn == null:
  return
 load_player(peer_id, _find_stats(pawn), _find_inventory(pawn), _find_attributes(pawn))

func _slot_dir() -> String:
 return "user://saves/%s" % save_slot

func _player_file(peer_id: int) -> String:
 return "%s/player_%d.json" % [_slot_dir(), peer_id]

func _find_stats(pawn: Node) -> StatsComponent:
 if pawn == null:
  return null
 var s: Node = pawn.get_node_or_null(^"Stats")
 if s is StatsComponent:
  return s
 return null

func _find_inventory(pawn: Node) -> InventoryComponent:
 if pawn == null:
  return null
 var i: Node = pawn.get_node_or_null(^"Inventory")
 if i is InventoryComponent:
  return i
 return null

func _find_attributes(pawn: Node) -> AttributeHandler:
 if pawn == null:
  return null
 var a: Node = pawn.get_node_or_null(^"AttributeHandler")
 if a is AttributeHandler:
  return a
 return null
