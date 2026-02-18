extends Node
class_name StatusComponent

signal debuff_changed(id: String, stacks: int)

var _debuffs: Dictionary = {} # id -> {"stacks": int, "expires": float, "max": int}

func apply_debuff(id: String, stacks: int, duration: float, max_stacks: int) -> void:
 if id == "":
  return
 var now = Time.get_ticks_usec() / 1_000_000.0
 var cur: Dictionary = _debuffs.get(id, {"stacks": 0, "expires": now, "max": max_stacks})
 var new_stacks: int = clamp(int(cur.get("stacks", 0)) + stacks, 1, max_stacks)
 cur["stacks"] = new_stacks
 cur["expires"] = now + duration
 cur["max"] = max_stacks
 _debuffs[id] = cur
 debuff_changed.emit(id, new_stacks)

func get_debuff_stacks(id: String) -> int:
 if not _debuffs.has(id):
  return 0
 return int(_debuffs[id].get("stacks", 0))

func _process(_dt: float) -> void:
 var now = Time.get_ticks_usec() / 1_000_000.0
 var to_remove: Array[String] = []
 for id in _debuffs.keys():
  var d: Dictionary = _debuffs[id]
  if now >= float(d.get("expires", 0.0)):
   to_remove.append(id)
 for id in to_remove:
  _debuffs.erase(id)
  debuff_changed.emit(id, 0)
