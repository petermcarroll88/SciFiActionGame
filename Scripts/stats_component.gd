extends Node
class_name StatsComponent

signal stat_changed(stat: String, value: float)
signal stats_changed

@export var base_stats: Dictionary = {
 "max_health": 100.0,
 "max_resource": 100.0,
 "damage": 20.0
}

var _mods: Dictionary = {} # source_id -> {"add": {}, "mul": {}}
var _agg_add: Dictionary = {}
var _agg_mul: Dictionary = {}

func get_stat(stat: String, default_value: float = 0.0) -> float:
 var base := float(base_stats.get(stat, default_value))
 var add := float(_agg_add.get(stat, 0.0))
 var mul := float(_agg_mul.get(stat, 0.0))
 return (base + add) * (1.0 + mul)

func has_stat(stat: String) -> bool:
 return base_stats.has(stat) or _agg_add.has(stat) or _agg_mul.has(stat)

func set_base_stat(stat: String, value: float) -> void:
 base_stats[stat] = value
 _emit_stat(stat)

func set_base_stats(stats: Dictionary) -> void:
 base_stats = stats.duplicate(true)
 _emit_all()

func apply_modifier(source_id: String, add: Dictionary = {}, mul: Dictionary = {}) -> void:
 if source_id == "":
  return
 _mods[source_id] = {
  "add": add.duplicate(true),
  "mul": mul.duplicate(true)
 }
 _rebuild_cache()

func remove_modifier(source_id: String) -> void:
 if _mods.erase(source_id):
  _rebuild_cache()

func clear_modifiers() -> void:
 _mods.clear()
 _rebuild_cache()

func to_dict() -> Dictionary:
 return {
  "base_stats": base_stats.duplicate(true)
 }

func from_dict(data: Dictionary) -> void:
 if data.has("base_stats"):
  base_stats = data["base_stats"].duplicate(true)
 _emit_all()

func _rebuild_cache() -> void:
 _agg_add.clear()
 _agg_mul.clear()
 for source in _mods.values():
  var add: Dictionary = source.get("add", {})
  for k in add.keys():
   _agg_add[k] = float(_agg_add.get(k, 0.0)) + float(add[k])
  var mul: Dictionary = source.get("mul", {})
  for k in mul.keys():
   _agg_mul[k] = float(_agg_mul.get(k, 0.0)) + float(mul[k])
 _emit_all()

func _emit_stat(stat: String) -> void:
 stat_changed.emit(stat, get_stat(stat))
 stats_changed.emit()

func _emit_all() -> void:
 stats_changed.emit()
