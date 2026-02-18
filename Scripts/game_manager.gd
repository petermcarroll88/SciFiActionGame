extends Node3D
class_name GameManager
@export var debug_spawns: bool = false
@export var debug_peer_map: bool = false
@export var debug_move_requests: bool = false
@onready var scene_manager : SceneManager = get_node("/root/Main")
@onready var network : NetworkManager = get_node("/root/Main/NetworkManager")
@onready var save_manager : SaveManager = get_node_or_null("/root/Main/SaveManager")
@onready var spawner = $character_spawner
@onready var local_controller = $PlayerController
@onready var p_spawner: MultiplayerSpawner = $Projectile_spawner

var _spawn_markers: Array[Marker3D] = []
var current_characters : Array = []
var players_in_game : int = 0

@export_node_path var spawn_markers_parent: NodePath = NodePath("SpawnPoints")
@export var player_char_scene: PackedScene = preload("res://Scenes/PlayerCharacter.tscn")
@export var owner_peer_id: int = 0 # synced to clients via MultiplayerSynchronizer


const PROJECTILE_SCENE = preload("res://Scenes/projectile.tscn")


func _ready() -> void:
 add_to_group("pawns")
 _cache_spawn_markers()
 if multiplayer.is_server():
  _configure_spawner()
 im_in_game.rpc()

func _configure_spawner() -> void:
 if spawner == null:
  push_error("GameManager: PlayerSpawner not found.")
  return

 # Optional: assert the scene is set on clients too
 assert(player_char_scene != null)
 
 #This is where I'm setting up the projectile spawns
 p_spawner.spawn_function = _spawn_projectile
 
 # The spawn_function runs on ALL peers when the server calls spawner.spawn(data).
 spawner.spawn_function = func(data: Dictionary) -> Node:
  var inst: Node3D = player_char_scene.instantiate() as Node3D
  if inst == null:
   push_error("spawn_function: instantiate returned null; check player_char_scene.")
   # Return a dummy Node to satisfy the return type (won't be added if spawner validates)
   return Node.new()

  # Server is the authority (peer 1) so server-driven movement replicates to everyone
  inst.set_multiplayer_authority(1)

  # Keep track of who this pawn logically belongs to (used for camera binding, routing, etc.)
  if data.has("peer_id"):
   var pid: int = int(data["peer_id"])
   inst.set_meta("owner_peer_id", pid)
   if inst is PlayerCharacter:
    inst.owner_peer_id = pid
   # Debug
   if debug_spawns:
    print("Spawned pawn with owner_peer_id=", pid)

# Optional name
  if data.has("name"):
   inst.name = String(data["name"])
  else:
   var owner_id: int = int(inst.get_meta("owner_peer_id", 0))
   if owner_id != 0:
    inst.name = str(owner_id)
   else:
    inst.name = "Player"

  # Optional spawn position
  if data.has("spawn_pos"):
   inst.set_deferred("global_position", data["spawn_pos"])
  inst.set_meta("owner_peer_id", int(data["peer_id"]))

  # Group for discovery
  inst.add_to_group("players")

  # IMPORTANT: return is inside the lambda
  return inst


# ------------------------------------------------------------
# Lobby -> Start flow
# ------------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func im_in_game() -> void:
 _configure_spawner()
 # Called by each client when they are ready; server waits for all, then spawns
 if multiplayer.is_server():
  players_in_game += 1
  if network == null:
   push_error("GameManager: network reference is null.")
   return
  if players_in_game == network.current_players.size():
   _spawn_players()


func _cache_spawn_markers() -> void:
 _spawn_markers.clear()
    # 1) If a parent path is provided, gather its Marker3D children
 if spawn_markers_parent != NodePath() and has_node(spawn_markers_parent):
  var parent = get_node(spawn_markers_parent)
  for c in parent.get_children():
   if c is Marker3D:
    _spawn_markers.append(c)
    # Sort deterministically so player index → stable position
 _spawn_markers.sort_custom(func(a, b):
  return String(a.name).nocasecmp_to(String(b.name)) < 0
 )


#------------------------------
# Cast Ability (spawn projectile for now)
#------------------------------

#  Projectile's spawn function
func _spawn_projectile(data: Dictionary) -> Node:
 var p: Projectile = PROJECTILE_SCENE.instantiate()

 # Required fields
 var dir: Vector3 = data["dir"]
 var owner_id: int = data["owner_id"]
 var muzzle_xform: Transform3D = data["muzzle_xform"]
 # Optional fields (mirror your Projectile.gd exports)
 var speed: float = data.get("speed", 30.0)
 var gravity: float = data.get("gravity", 0.0)
 var hit_mask: int = data.get("hit_mask", (1<<0) | (1<<1))
 var radius: float = data.get("radius", 0.0)
 var lifetime: float = data.get("lifetime", 3.0)
 var damage: float = data.get("damage", 20.0)
 var damage_type: String = String(data.get("damage_type", "projectile"))
 var visual_scale: float = data.get("visual_scale", 1.0)
 var orb_ring_radius: float = data.get("orb_ring_radius", 0.0)
 var orb_ring_color: Color = Color(0.4, 0.7, 1.0, 0.45)
 var debuff_id: String = String(data.get("debuff_id", ""))
 var debuff_duration: float = data.get("debuff_duration", 0.0)
 var debuff_stacks: int = data.get("debuff_stacks", 1)
 if data.has("orb_ring_color") and typeof(data["orb_ring_color"]) == TYPE_COLOR:
  orb_ring_color = data["orb_ring_color"]

 # Apply to projectile
 p.visual_scale = visual_scale
 p.orb_ring_radius = orb_ring_radius
 p.orb_ring_color = orb_ring_color
 p.debuff_id = debuff_id
 p.debuff_duration = debuff_duration
 p.debuff_stacks = debuff_stacks
 p.setup(muzzle_xform, dir, owner_id, speed)
 p.gravity = gravity
 p.hit_mask = hit_mask
 p.lifetime = lifetime
 p.damage = damage
 p.damage_type = damage_type
 if p.has_method("set_radius"):
  p.set("radius", radius)  # or expose a setter if you prefer

 # Don’t hit the shooter immediately (if you can resolve them here)
 var shooter_path: NodePath = data.get("shooter_path", NodePath())
 var shooter = get_node_or_null(shooter_path)
 if shooter and shooter is CollisionObject3D:
  p.set_exclude(shooter)

 return p

# This is where the server receives and builds the data to fire projectile and sends it to character for anim and p_spawner

# CLIENT → SERVER request
@rpc("any_peer", "call_local", "reliable")
func request_fire(data: Dictionary) -> void:
 if not multiplayer.is_server():
  return

 var sender_id = multiplayer.get_remote_sender_id()
 var shooter = get_node_or_null(data["shooter_path"])
 if shooter == null:
  return

 # NOTE: make this path RELATIVE to the shooter if possible.
 var muzzle_path = NodePath("Visual/Node3D/SpaceManWHelmet/Spaceman/Skeleton3D/BoneAttachment3D/rifle/LazerRifle/Muzzle")
 if not shooter.has_node(muzzle_path):
  return
 #var muzzle: Marker3D = shooter.get_node(muzzle_path)
 var delay_s: float = data.get("muzzle_delay", 0)  # seconds
 # --- VALIDATION (cooldown, LOS, sanitize) ---
 var dir: Vector3 = Vector3(data["dir"].x, 0.0, data["dir"].z).normalized()  # yaw-only for facing
 #var dir: Vector3 = data["dir"]
 if dir.length() < 0.5:
  return
 dir = dir.normalized()
 # TODO: cooldown per sender, optional line-of-sight check

 # --- Build authoritative seed ---
 var opts: Dictionary = data.get("opts", {})
 var dmg: float = 20.0
 var stats = shooter.get_node_or_null(^"Stats")
 if stats and stats.has_method("get_stat"):
  dmg = float(stats.call("get_stat", "damage", dmg))

 var d = {
  "shooter_path": data["shooter_path"],
  "muzzle_path":  String(muzzle_path),  # <--- send the path, not the transform yet
  "dir": dir,
  "owner_id": sender_id,

  # optional gameplay params with defaults (NO ternary)
  "speed":        opts.get("speed", 60.0),
  "gravity":      opts.get("gravity", 0.0),
  "hit_mask":     opts.get("hit_mask", ((1 << 0) | (1 << 1))), # ground|characters
  "radius":       opts.get("radius", 0.0),
  "lifetime":     opts.get("lifetime", 3.0),
  "damage":       opts.get("damage", dmg),
  "damage_type":  opts.get("damage_type", "projectile"),
  "anim":         opts.get("anim", "shoot"),
  "visual_scale": opts.get("visual_scale", 1.0),
  "orb_ring_radius": opts.get("orb_ring_radius", 0.0),
  "orb_ring_color": opts.get("orb_ring_color", Color(0.4, 0.7, 1.0, 0.45)),
  "debuff_id": opts.get("debuff_id", ""),
  "debuff_duration": opts.get("debuff_duration", 0.0),
  "debuff_stacks": opts.get("debuff_stacks", 1),

  # optional sync helpers
  "server_fire_ms":  Time.get_ticks_msec(),
  "muzzle_delay_ms": int(delay_s * 1000.0),
 }

 # 1) Tell everyone to play the animation (authoritative)
 shooter._play_fire_anim.rpc(d)

# 2) Delay the authoritative spawn by 0.18s (replicates to clients)
# 2) After delay, snapshot the *current* muzzle transform and spawn
 var t = get_tree().create_timer(delay_s)
 t.timeout.connect(func ():
  var shooter_now = get_node_or_null(d["shooter_path"])
  if shooter_now == null:
   return
  var muzzle_now = shooter_now.get_node_or_null(NodePath(d["muzzle_path"]))
  if muzzle_now == null:
   return
  var muzzle_xform: Transform3D = muzzle_now.global_transform

        # Create a copy with the *fresh* transform and dir
  var d_spawn = d.duplicate()
  d_spawn["muzzle_xform"] = muzzle_xform
  
  # Spawn (replicates to all peers)
  p_spawner.spawn(d_spawn)
 )


#Server despawn helper function
func despawn_projectile(p: Node) -> void:
 if multiplayer.is_server() and is_instance_valid(p):
  p_spawner.despawn(p)  # authoritative removal -> replicated to clients



@rpc("authority", "call_local", "reliable")
func _play_fire_anim(d: Dictionary) -> void:
 var shooter_path: NodePath = d["shooter_path"]
 var shooter = get_node_or_null(shooter_path)
 if shooter == null:
  return

 var anim_name: String = d.get("anim", "shoot")

 if shooter.has_node("AnimationPlayer"):
  var ap: AnimationPlayer = shooter.get_node("AnimationPlayer")
  ap.play(anim_name)

 if shooter.has_node("AudioStreamPlayer3D"):
  var sfx: AudioStreamPlayer3D = shooter.get_node("AudioStreamPlayer3D")
  sfx.play()







func _spawn_players() -> void:
 if debug_spawns:
  print("Server spawning players…")
 if network == null:
  push_error("GameManager: network reference is null.")
  return

 var total: int = network.current_players.size()
 var index: int = 0
 for player in network.current_players:
  _spawn_player_character(player, index, total)
  index += 1

@rpc("call_local", "reliable")
func _client_bind_camera(owner_id: int, pawn_path: NodePath) -> void:
 if multiplayer.get_unique_id() != owner_id:
  return
 await _bind_camera_when_ready(pawn_path)
  
func _bind_camera_when_ready(pawn_path: NodePath) -> void:
 var tries = 0
 while tries < 60:
  var cam = get_node_or_null("PlayerController")
  if cam:
   cam.set_follow_target(pawn_path)
   cam.set_locked(true, true)
   return
  tries += 1
  await get_tree().process_frame
 push_warning("Camera not found to bind after spawn for peer %d" % multiplayer.get_unique_id())
  
  
func _spawn_player_character(player: PlayerClass, index: int, total: int) -> void:
 # Compute spawn and spawn the pawn
 var spawn_pos: Vector3 = _get_spawn_pos(index, total)

 var spawn_data: Dictionary = {
  "peer_id": player.peer_id,
  "name": String(player.name),
  "spawn_pos": spawn_pos
 }

 var node: Node = spawner.spawn(spawn_data)  # server-local instance
 if node is Node3D:
  var n3d = node as Node3D
  current_characters.append(n3d)

  # Record mapping immediately (don’t wait for a signal)
  var owner_id: int = int(n3d.get_meta("owner_peer_id", 0))
  if owner_id != 0:
   var path = n3d.get_path()
   peer_to_char[owner_id] = path

   # Tell the correct peer (and also the server, via call_local) to bind & lock
   _client_bind_camera.rpc_id(owner_id, owner_id, path)
  
  if multiplayer.is_server() and save_manager:
   var pid = owner_id
   if pid == 0:
    pid = player.peer_id
   save_manager.bind_player(pid, n3d)
  
# Pick a spawn position (editor-assigned point or radial fallback)
func _get_spawn_pos(index: int, total: int) -> Vector3:
 var pos = Vector3.ZERO
 if _spawn_markers.size() > 0:
  var m = _spawn_markers[index % _spawn_markers.size()]
  if is_instance_valid(m):
   pos = m.global_position
 else:
  var radius: float = 10.0
  var angle: float = TAU * float(index) / max(1, total)
  pos = Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)

    # NEW: on server, snap the chosen point to the navmesh *before* broadcasting
 if multiplayer.is_server():
  var map_rid: RID = get_world_3d().navigation_map
  if map_rid.is_valid():
   pos = NavigationServer3D.map_get_closest_point(map_rid, pos)

 return pos
 # Map a peer_id to the spawned character's NodePath
var peer_to_char: Dictionary = {}   # int -> NodePath


func _rebuild_peer_map() -> void:
 peer_to_char.clear()
 for n in get_tree().get_nodes_in_group("players"):
  if n is Node3D:
   var owner_id: int = int(n.get_meta("owner_peer_id", 0))
   if debug_peer_map:
    print("Found pawn ", n.name, " owner_peer_id=", owner_id)
   if owner_id != 0:
    peer_to_char[owner_id] = n.get_path()
 # Debug:
 if debug_peer_map:
  print("Rebuilt map keys (owners): ", peer_to_char.keys())




# -----------------------------
# Movement request (SERVER)
# -----------------------------

@rpc("any_peer", "reliable", "call_local")
func request_move(target: Vector3) -> void:
 if not multiplayer.is_server():
  return

 var sender_id: int = multiplayer.get_remote_sender_id()
 if sender_id == 0:
  sender_id = multiplayer.get_unique_id()

 if debug_move_requests:
  print("SERVER received request_move from ", sender_id, " target=", target)

 # 1) Map lookup by owner id
 var path: NodePath = peer_to_char.get(sender_id, NodePath())
 if path == NodePath():
  # 2) Rebuild once
  _rebuild_peer_map()
  path = peer_to_char.get(sender_id, NodePath())

 if path == NodePath():
  # 3) On-the-fly authority scan (last resort)
  for n in get_tree().get_nodes_in_group("players"):
   if n is Node3D and int((n as Node3D).get_meta("owner_peer_id", 0)) == sender_id:
    path = n.get_path()
    peer_to_char[sender_id] = path
    break

 if path == NodePath():
  push_warning("request_move: no character path for peer %d (keys=%s)" % [sender_id, str(peer_to_char.keys())])
  return

 var ch: Node = get_node_or_null(path)
 if ch == null:
  push_warning("request_move: character node missing for peer %d (path=%s)" % [sender_id, str(path)])
  return
  
 # Hand off to the character (server-authoritative)
 if ch.has_method("_update_nav"):
  ch.call("_update_nav", target)

 # Option B: set the NavigationAgent3D target directly here if you prefer:
 # var agent = ch.get_node("Agent") as NavigationAgent3D
 # if agent: agent.target_position = target
