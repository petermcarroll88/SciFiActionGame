extends Node

class_name NetworkManager

signal OnConnectedToServer
signal OnServerDisconnected

@export var debug_network: bool = false

var player_scene = preload("res://Scenes/player.tscn")
@onready var spawned_nodes = $MultiplayerSpawner
#@onready var local_controller = PlayerController
var local_username : String
var current_players : Array = []
@onready var my_player_id : int 
# start a server


func _start_host (port : int):
 var peer = ENetMultiplayerPeer.new()
 peer.create_server(port, 8)
 multiplayer.multiplayer_peer = peer
 current_players = []
 multiplayer.peer_connected.connect(_on_player_connected)
 multiplayer.peer_disconnected.connect(_on_player_disconnected)
 _on_player_connected(multiplayer.get_unique_id())
 _connected_to_server()



# join a server
func _start_client (ip : String, port : int):
 var peer = ENetMultiplayerPeer.new()
 peer.create_client(ip, port)
 multiplayer.multiplayer_peer = peer 
 current_players = []
 multiplayer.connected_to_server.connect(_connected_to_server)
 multiplayer.connection_failed.connect(_connection_failed)
 multiplayer.server_disconnected.connect(_server_disconnected)



# kick a player from the game
@rpc("any_peer", "call_local", "reliable")
func _disconnect_player (player_id : int):
 multiplayer.multiplayer_peer.disconnect_peer(player_id)


# called on SERVER when a new player joins
func _on_player_connected (id : int):
 if debug_network:
  print("New player has joined!")
 var player = player_scene.instantiate()
 player.peer_id = id
 player.name = str(id)
 spawned_nodes.add_child(player, true)


# called on SERVER when a player leaves
func _on_player_disconnected (id : int):
 var node = spawned_nodes.get_node(str(id))
 if current_players.has(node):
  _remove_player_from_list(node)
 if node:
  node.queue_free()


# called on CLIENT when you connect to server
func _connected_to_server ():
 OnConnectedToServer.emit()


# called on CLIENT when you fail to join a server
func _connection_failed ():
 pass


# called on CLIENT when the server disconnects
func _server_disconnected ():
 OnServerDisconnected.emit()


func _add_player_to_list (player : PlayerClass):
 current_players.append(player)


func _remove_player_from_list (player : PlayerClass):
 current_players.erase(player)
