extends Node
class_name AttributeHandler

signal health_changed(current: float, max: float)
signal resource_changed(current: float, max: float)
signal died
signal shield_changed(current: float)

@export var max_health: float = 100.0
@export var max_resource: float = 100.0
@export var regen_health_per_sec: float = 0.0
@export var regen_resource_per_sec: float = 0.0

@export var base_armor: float = 0.0        # generic reduction
@export var resist: Dictionary = {}         # e.g. { "fire": 0.10, "ice": 0.25 }
@export var dmg_mult: Dictionary = {}       # e.g. { "projectile": 1.00, "melee": 1.10 }

var health: float
var resource: float
var is_alive: bool = true
var shield: float = 0.0
var _stats: StatsComponent
var _net_ready: bool = false

# Optional: item/auras can push modifiers here; call refresh_modifiers() after changes
var _flat_health_bonus: float = 0.0
var _flat_resource_bonus: float = 0.0
var _armor_bonus: float = 0.0
var _resist_bonus: Dictionary = {}
var _dmg_mult_bonus: Dictionary = {}

func _ready() -> void:
 health = clamp(max_health, 1.0, 1e9)
 resource = clamp(max_resource, 0.0, 1e9)
 _stats = _resolve_stats_component(self)
 if _stats:
  _stats.stats_changed.connect(_on_stats_changed)
  _on_stats_changed()
 if multiplayer.is_server():
  health = _max_health_total()
  resource = _max_resource_total()
  is_alive = true
 set_process(multiplayer.is_server())
 if multiplayer.is_server():
  get_tree().create_timer(0.1).timeout.connect(func():
   _net_ready = true
   _broadcast_health()
   _broadcast_resource()
  )

func _process(dt: float) -> void:
 if not multiplayer.is_server():
  return
 if not is_alive:
  return
 if regen_health_per_sec != 0.0:
  _server_add_health(regen_health_per_sec * dt)
 if regen_resource_per_sec != 0.0:
  _server_add_resource(regen_resource_per_sec * dt)

# ---------------------------
# Public API (server-authoritative)
# ---------------------------

# damage_tag: { "amount": float, "type": String, "source_owner": int, "crit": bool, "ability_id": int }
func request_damage(damage_tag: Dictionary) -> bool:
 if not multiplayer.is_server():
  return false
 if not is_alive:
  return false
 var amt: float = float(damage_tag.get("amount", 0.0))
 if amt <= 0.0:
  return false
 var dtype: String = String(damage_tag.get("type", "generic"))
 var final_amt: float = _compute_final_damage(amt, dtype)
 _server_apply_damage(final_amt)
 return true

# Heals and resource spend/gain; expand as needed
func request_heal(amount: float) -> bool:
 if not multiplayer.is_server():
  return false
 if not is_alive:
  return false
 if amount <= 0.0:
  return false
 _server_add_health(amount)
 return true

func request_resource_spend(amount: float) -> bool:
 if not multiplayer.is_server():
  return false
 if amount <= 0.0:
  return false
 if resource < amount:
  return false
 resource -= amount
 _broadcast_resource()
 return true

func client_spend_resource(amount: float) -> void:
 if amount <= 0.0:
  return
 resource = max(resource - amount, 0.0)
 resource_changed.emit(resource, _max_resource_total())

func client_refund_resource(amount: float) -> void:
 if amount <= 0.0:
  return
 resource = min(resource + amount, _max_resource_total())
 resource_changed.emit(resource, _max_resource_total())

func restore_full() -> void:
 if not multiplayer.is_server():
  return
 health = _max_health_total()
 resource = _max_resource_total()
 is_alive = true
 _broadcast_health()
 _broadcast_resource()

func request_resource_gain(amount: float) -> bool:
 if not multiplayer.is_server():
  return false
 if amount <= 0.0:
  return false
 resource = min(resource + amount, _max_resource_total())
 _broadcast_resource()
 return true

# Items/auras can update these, then call refresh_modifiers()
func refresh_modifiers() -> void:
 if not multiplayer.is_server():
  return
 _on_stats_changed()

# ---------------------------
# Helpers (server side)
# ---------------------------

func _compute_final_damage(amt: float, dtype: String) -> float:
 var m: float = 1.0
 var base_m = float(dmg_mult.get(dtype, 1.0))
 var bonus_m = float(_dmg_mult_bonus.get(dtype, 0.0))
 m = base_m + bonus_m
 var a: float = max(base_armor + _armor_bonus, 0.0)
 var r: float = float(resist.get(dtype, 0.0)) + float(_resist_bonus.get(dtype, 0.0))
 r = clamp(r, -0.9, 0.9)
 # Simple reduction model: armor as flat reduction fraction, then type resist
 var after_armor : float = max(amt * (1.0 - a), 0.0)
 var after_resist : float = max(after_armor * (1.0 - r), 0.0)
 var out : float = max(after_resist * m, 0.0)
 return out

func _server_apply_damage(amount: float) -> void:
 if amount <= 0.0:
  return
 if shield > 0.0:
  var absorbed = min(shield, amount)
  shield -= absorbed
  amount -= absorbed
  shield_changed.emit(shield)
 if amount > 0.0:
  health = max(health - amount, 0.0)
 _broadcast_health()
 if health <= 0.0 and is_alive:
  is_alive = false
  died.emit()
  _rpc_died.rpc()

func add_shield(amount: float, duration: float) -> void:
 if amount <= 0.0:
  return
 shield += amount
 shield_changed.emit(shield)
 if duration > 0.0:
  get_tree().create_timer(duration).timeout.connect(func():
   shield = max(shield - amount, 0.0)
   shield_changed.emit(shield)
  )

func _server_add_health(amount: float) -> void:
 if amount <= 0.0:
  return
 var cap = _max_health_total()
 var newv : float = min(health + amount, cap)
 if newv != health:
  health = newv
  _broadcast_health()

func _server_add_resource(amount: float) -> void:
 if amount <= 0.0:
  return
 var cap = _max_resource_total()
 var newv : float = min(resource + amount, cap)
 if newv != resource:
  resource = newv
  _broadcast_resource()

func _max_health_total() -> float:
 var base = max_health
 if _stats and _stats.has_stat("max_health"):
  base = _stats.get_stat("max_health", base)
 return base + _flat_health_bonus

func _max_resource_total() -> float:
 var base = max_resource
 if _stats and _stats.has_stat("max_resource"):
  base = _stats.get_stat("max_resource", base)
 return base + _flat_resource_bonus

func _broadcast_health() -> void:
 health_changed.emit(health, _max_health_total())
 if _net_ready:
  _rpc_health.rpc(health, _max_health_total())

func _broadcast_resource() -> void:
 resource_changed.emit(resource, _max_resource_total())
 if _net_ready:
  _rpc_res.rpc(resource, _max_resource_total())

# ---------------------------
# Client updates (authoritative fire-and-forget)
# ---------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_health(cur: float, maxv: float) -> void:
 health = cur
 max_health = maxv
 health_changed.emit(cur, maxv)

@rpc("authority", "call_local", "reliable")
func _rpc_res(cur: float, maxv: float) -> void:
 resource = cur
 max_resource = maxv
 resource_changed.emit(cur, maxv)

@rpc("authority", "call_local", "reliable")
func _rpc_died() -> void:
 is_alive = false
 died.emit()

func to_dict() -> Dictionary:
 return {
  "health": health,
  "resource": resource,
  "is_alive": is_alive
 }

func from_dict(data: Dictionary) -> void:
 if not multiplayer.is_server():
  return
 var max_h = _max_health_total()
 var max_r = _max_resource_total()
 if data.has("health"):
  health = clamp(float(data["health"]), 0.0, max_h)
 if data.has("resource"):
  resource = clamp(float(data["resource"]), 0.0, max_r)
 if data.has("is_alive"):
  is_alive = bool(data["is_alive"])
 _broadcast_health()
 _broadcast_resource()
 if not is_alive:
  _rpc_died.rpc()

func _on_stats_changed() -> void:
 if not multiplayer.is_server():
  return
 var new_max_health = _max_health_total()
 var new_max_resource = _max_resource_total()
 health = min(health, new_max_health)
 resource = min(resource, new_max_resource)
 _broadcast_health()
 _broadcast_resource()

func _resolve_stats_component(n: Node) -> StatsComponent:
 var cur = n
 while cur:
  var s = cur.get_node_or_null(^"Stats")
  if s is StatsComponent:
   return s
  cur = cur.get_parent()
 return null
