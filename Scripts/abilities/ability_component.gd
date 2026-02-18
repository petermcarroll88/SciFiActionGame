extends Node
class_name AbilityComponent

const BASE_DAMAGE_STAT: float = 10.0

@export var ability_library: AbilityLibrary = preload("res://Resources/Abilities/ability_library.tres")

var _cooldowns: Dictionary = {} # ability_id -> time remaining
var _cooldown_durations: Dictionary = {} # ability_id -> duration
var _slots: PackedStringArray = PackedStringArray(["", "", "", "", ""])

var _caster: Node3D
var _attributes: AttributeHandler
var _stats: StatsComponent
var _status: StatusComponent

func _ready() -> void:
 _caster = get_parent() as Node3D
 if _caster:
  _attributes = _caster.get_node_or_null(^"AttributeHandler") as AttributeHandler
  _stats = _caster.get_node_or_null(^"Stats") as StatsComponent
  _status = _caster.get_node_or_null(^"Status") as StatusComponent
 set_process(true)

func _process(dt: float) -> void:
 var keys: Array = _cooldowns.keys()
 for k in keys:
  var v: float = float(_cooldowns[k]) - dt
  if v <= 0.0:
   _cooldowns.erase(k)
   _cooldown_durations.erase(k)
  else:
   _cooldowns[k] = v

func set_slot(slot_index: int, ability_id: String) -> void:
 if slot_index < 0 or slot_index >= _slots.size():
  return
 _slots[slot_index] = ability_id

func get_slot(slot_index: int) -> String:
 if slot_index < 0 or slot_index >= _slots.size():
  return ""
 return String(_slots[slot_index])

func refresh_weapon_primary_from_inventory(inv: InventoryComponent) -> void:
 if inv == null:
  return
 var eq: Dictionary = inv.get_equipment_slots()
 var weapon_id: String = String(eq.get("Weapon", ""))
 if weapon_id == "":
  set_slot(4, "")
  return
 var def: ItemDef = inv.get_item_def(weapon_id)
 if def == null:
  set_slot(4, "")
  return
 if def.primary_ability_id == "":
  set_slot(4, "")
  return
 set_slot(4, def.primary_ability_id)

func can_cast(ability_id: String) -> bool:
 if ability_id == "":
  return false
 if _cooldowns.has(ability_id):
  return false
 var def: AbilityDef = _get_def(ability_id)
 if def == null:
  return false
 if _attributes and def.mana_cost > 0.0:
  return _attributes.resource >= def.mana_cost
 return true

func request_cast_slot(slot_index: int, target_pos: Vector3, target_dir: Vector3, self_target: bool) -> void:
 var ability_id: String = get_slot(slot_index)
 if ability_id == "":
  return
 _request_cast(ability_id, target_pos, target_dir, self_target)

func _request_cast(ability_id: String, target_pos: Vector3, target_dir: Vector3, self_target: bool) -> void:
 if not can_cast(ability_id):
  return
 var def: AbilityDef = _get_def(ability_id)
 if def == null:
  return
 if multiplayer.is_server():
  server_cast(ability_id, target_pos, target_dir, self_target)
  return
 _start_cooldown(ability_id, def.cooldown)
 if _attributes and def.mana_cost > 0.0:
  _attributes.client_spend_resource(def.mana_cost)
 if not _is_projectile_ability(def):
  _spawn_vfx(def, target_pos)
 server_cast.rpc_id(1, ability_id, target_pos, target_dir, self_target)

@rpc("any_peer", "reliable")
func server_cast(ability_id: String, target_pos: Vector3, target_dir: Vector3, self_target: bool) -> void:
 if not multiplayer.is_server():
  return
 if _caster == null or _attributes == null:
  return
 var sender_id: int = multiplayer.get_remote_sender_id()
 var owner_id: int = 0
 if _caster.has_meta("owner_peer_id"):
  owner_id = int(_caster.get_meta("owner_peer_id"))
 if sender_id != 0 and owner_id != 0 and sender_id != owner_id:
  return
 if not can_cast(ability_id):
  _reject_cast.rpc_id(sender_id, ability_id)
  return
 var def: AbilityDef = _get_def(ability_id)
 if def == null:
  _reject_cast.rpc_id(sender_id, ability_id)
  return
 if def.mana_cost > 0.0:
  var ok: bool = _attributes.request_resource_spend(def.mana_cost)
  if not ok:
   _reject_cast.rpc_id(sender_id, ability_id)
   return
 _start_cooldown(ability_id, def.cooldown)
 _apply_ability(def, target_pos, target_dir, self_target)
 if not _is_projectile_ability(def):
  _broadcast_vfx.rpc(ability_id, target_pos, target_dir)

@rpc("authority", "reliable", "call_local")
func _broadcast_vfx(ability_id: String, target_pos: Vector3, _target_dir: Vector3) -> void:
 var def: AbilityDef = _get_def(ability_id)
 if def == null:
  return
 _spawn_vfx(def, target_pos)

@rpc("authority", "reliable")
func _reject_cast(ability_id: String) -> void:
 var def: AbilityDef = _get_def(ability_id)
 if def == null:
  return
 _cooldowns.erase(ability_id)
 if _attributes and def.mana_cost > 0.0:
  _attributes.client_refund_resource(def.mana_cost)

func _spawn_vfx(def: AbilityDef, pos: Vector3) -> void:
 if def.vfx_scene == null:
  return
 var inst: Node = def.vfx_scene.instantiate()
 if inst is Node3D:
  var n: Node3D = inst as Node3D
  n.global_position = pos
  get_tree().current_scene.add_child(n)
  get_tree().create_timer(1.5).timeout.connect(func():
   if is_instance_valid(n):
    n.queue_free()
  )

func _apply_ability(def: AbilityDef, target_pos: Vector3, target_dir: Vector3, self_target: bool) -> void:
 if _is_projectile_ability(def):
  _fire_projectile(def, target_dir)
  return
 var mode: String = _resolve_target_mode(def, self_target)
 var origin = Vector3.ZERO
 if _caster:
  origin = _caster.global_position
 var center: Vector3 = target_pos
 if mode == "self":
  center = origin
 var radius: float = max(0.0, def.area_radius_m)
 if radius <= 0.0:
  radius = 2.0

 var targets: Array[Node] = []
 if mode == "self":
  targets = [_caster]
 else:
  var want_allies: bool = _ability_is_support(def)
  var group: String = "enemies"
  if want_allies:
   group = "players"
  for n in get_tree().get_nodes_in_group(group):
   if n is Node3D:
    var d: float = (n as Node3D).global_position.distance_to(center)
    if d <= radius:
     targets.append(n)
  if targets.size() == 0 and want_allies:
   targets.append(_caster)

 if mode == "cone":
  targets = _filter_cone_targets(targets, origin, target_dir, radius, def.cone_angle_deg)
 elif mode == "line":
  targets = _filter_line_targets(targets, origin, target_dir, radius, def.line_width_m)

 for eff in def.effects:
  _apply_effect(eff, def, targets)

func _apply_effect(eff: AbilityEffect, def: AbilityDef, targets: Array) -> void:
 if eff == null:
  return
 for t in targets:
  if t == null:
   continue
  var ah: AttributeHandler = _resolve_attribute_handler(t)
  var status: StatusComponent = _resolve_status(t)
  match eff.effect_type:
   "damage":
    if ah:
     var base: float = eff.magnitude
     var dmg_stat: float = 0.0
     if _stats:
      dmg_stat = _stats.get_stat("damage", BASE_DAMAGE_STAT)
     var scale: float = max(0.1, dmg_stat / BASE_DAMAGE_STAT)
     var amt: float = base * scale
     ah.request_damage({"amount": amt, "type": def.damage_type, "source_owner": 0})
   "heal":
    if ah:
     ah.request_heal(eff.magnitude)
   "shield":
    if ah:
     ah.add_shield(eff.magnitude, eff.duration)
   "debuff":
    if status:
     var debuff_id: String = ""
     if eff.extra.has("debuff_id"):
      debuff_id = String(eff.extra.get("debuff_id", ""))
     if debuff_id == "":
      debuff_id = def.debuff_id
     var max_stacks: int = 4
     if debuff_id == "burning":
      max_stacks = 20
     status.apply_debuff(debuff_id, max(1, eff.stacks), max(0.1, eff.duration), max_stacks)
   "buff":
    if status:
     status.apply_debuff("buff", 1, max(0.1, eff.duration), 1)
   "move":
    pass
   "pull":
    pass
   "knockback":
    pass

func _is_projectile_ability(def: AbilityDef) -> bool:
 if def == null:
  return false
 return def.id == "rifle_primary" or def.id == "cryo_drone_orb"

func _fire_projectile(def: AbilityDef, target_dir: Vector3) -> void:
 if def == null:
  return
 if def.id == "rifle_primary":
  _fire_projectile_primary(def, target_dir)
  return
 if def.id == "cryo_drone_orb":
  _fire_projectile_cryo_orb(def, target_dir)
  return

func _fire_projectile_primary(def: AbilityDef, target_dir: Vector3) -> void:
 if not multiplayer.is_server():
  return
 var gm: Node = get_node_or_null("/root/Main/Game")
 if gm == null:
  return
 if _caster == null:
  return
 var dir: Vector3 = Vector3(target_dir.x, 0.0, target_dir.z)
 if dir.length() < 0.001:
  dir = -_caster.global_transform.basis.z
 dir = dir.normalized()
 var damage: float = 20.0
 for eff in def.effects:
  if eff and eff.effect_type == "damage":
   var base: float = eff.magnitude
   var dmg_stat: float = BASE_DAMAGE_STAT
   if _stats:
    dmg_stat = _stats.get_stat("damage", BASE_DAMAGE_STAT)
   var scale: float = max(0.1, dmg_stat / BASE_DAMAGE_STAT)
   damage = base * scale
   break
 var data: Dictionary = {
  "shooter_path": _caster.get_path(),
  "dir": dir,
  "muzzle_delay": 0.12,
  "opts": {
   "damage": damage,
   "damage_type": "projectile",
   "speed": 60.0,
   "gravity": 0.0,
   "hit_mask": ((1 << 0) | (1 << 1)),
   "radius": 0.0,
   "lifetime": 3.0,
   "anim": "shoot"
  }
 }
 gm.request_fire(data)

func _fire_projectile_cryo_orb(def: AbilityDef, target_dir: Vector3) -> void:
 if not multiplayer.is_server():
  return
 var gm: Node = get_node_or_null("/root/Main/Game")
 if gm == null:
  return
 if _caster == null:
  return
 var dir: Vector3 = Vector3(target_dir.x, 0.0, target_dir.z)
 if dir.length() < 0.001:
  dir = -_caster.global_transform.basis.z
 dir = dir.normalized()
 var damage: float = 10.0
 var debuff_id: String = ""
 var debuff_duration: float = 0.0
 var debuff_stacks: int = 1
 for eff in def.effects:
  if eff and eff.effect_type == "damage":
   var base: float = eff.magnitude
   var dmg_stat: float = BASE_DAMAGE_STAT
   if _stats:
    dmg_stat = _stats.get_stat("damage", BASE_DAMAGE_STAT)
   var scale: float = max(0.1, dmg_stat / BASE_DAMAGE_STAT)
   damage = base * scale
  if eff and eff.effect_type == "debuff":
   if eff.extra.has("debuff_id"):
    debuff_id = String(eff.extra.get("debuff_id", ""))
   if debuff_id == "":
    debuff_id = def.debuff_id
   debuff_duration = eff.duration
   debuff_stacks = max(1, eff.stacks)
 var ring_radius: float = max(0.5, def.area_radius_m)
 var data: Dictionary = {
  "shooter_path": _caster.get_path(),
  "dir": dir,
  "muzzle_delay": 0.12,
  "opts": {
   "damage": damage,
   "damage_type": def.damage_type,
   "speed": 18.0,
   "gravity": 0.0,
   "hit_mask": ((1 << 0) | (1 << 1)),
   "radius": 0.5,
   "lifetime": 4.0,
   "anim": "shoot",
   "visual_scale": 1.6,
   "orb_ring_radius": ring_radius,
   "orb_ring_color": Color(0.4, 0.7, 1.0, 0.45),
   "debuff_id": debuff_id,
   "debuff_duration": debuff_duration,
   "debuff_stacks": debuff_stacks
  }
 }
 gm.request_fire(data)

func _resolve_attribute_handler(n: Node) -> AttributeHandler:
 if n == null:
  return null
 if n.has_method("get_attribute_handler"):
  var a = n.call("get_attribute_handler")
  if a is AttributeHandler:
   return a
 var cur: Node = n
 while cur and cur is Node:
  var h = cur.get_node_or_null(^"AttributeHandler")
  if h is AttributeHandler:
   return h
  cur = cur.get_parent()
 return null

func _resolve_status(n: Node) -> StatusComponent:
 if n == null:
  return null
 var cur: Node = n
 while cur and cur is Node:
  var s = cur.get_node_or_null(^"Status")
  if s is StatusComponent:
   return s
  cur = cur.get_parent()
 return null

func _resolve_target_mode(def: AbilityDef, self_target: bool) -> String:
 if self_target:
  return "self"
 if def.target_mode != "":
  return def.target_mode
 var ability_name: String = def.display_name.to_lower()
 if ability_name.find("wall") != -1 or ability_name.find("line") != -1:
  return "line"
 if ability_name.find("cone") != -1 or ability_name.find("slash") != -1 or ability_name.find("fan") != -1:
  return "cone"
 if _ability_is_support(def):
  return "self"
 return "point"

func _ability_is_support(def: AbilityDef) -> bool:
 return def.role == "Support" or def.role == "Tank"

func _filter_cone_targets(targets: Array, origin: Vector3, dir: Vector3, radius: float, angle_deg: float) -> Array:
 var out: Array = []
 var f: Vector3 = dir.normalized()
 var cos_ang: float = cos(deg_to_rad(angle_deg))
 for n in targets:
  if n is Node3D:
   var v: Vector3 = (n as Node3D).global_position - origin
   v.y = 0.0
   if v.length() <= radius and v.normalized().dot(f) >= cos_ang:
    out.append(n)
 return out

func _filter_line_targets(targets: Array, origin: Vector3, dir: Vector3, length: float, width: float) -> Array:
 var out: Array = []
 var f: Vector3 = dir.normalized()
 for n in targets:
  if n is Node3D:
   var p: Vector3 = (n as Node3D).global_position - origin
   p.y = 0.0
   var proj: float = p.dot(f)
   if proj < 0.0 or proj > length:
    continue
   var closest: Vector3 = f * proj
   var dist: float = (p - closest).length()
   if dist <= width:
    out.append(n)
 return out

func _start_cooldown(ability_id: String, cd: float) -> void:
 if cd <= 0.0:
  return
 _cooldowns[ability_id] = cd
 _cooldown_durations[ability_id] = cd

func get_cooldown_ratio(ability_id: String) -> float:
 if ability_id == "":
  return 0.0
 if not _cooldowns.has(ability_id):
  return 0.0
 var remaining: float = float(_cooldowns[ability_id])
 var duration: float = float(_cooldown_durations.get(ability_id, 0.0))
 if duration <= 0.0:
  return 0.0
 return clamp(remaining / duration, 0.0, 1.0)

func _get_def(ability_id: String) -> AbilityDef:
 if ability_library == null:
  return null
 for d in ability_library.abilities:
  if d and d.id == ability_id:
   return d
 return null
