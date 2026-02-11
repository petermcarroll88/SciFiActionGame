class_name PlayerClass
extends Node
@onready var network : NetworkManager = get_node("/root/Main/NetworkManager")
@export var username : String
@export var peer_id : int

func _enter_tree():
 set_multiplayer_authority(name.to_int())
func _ready():
 username = network.local_username
 peer_id = name.to_int()
 network._add_player_to_list(self)
 
# remove from player list when this node is destroyed
func _notification(what):
 if what == NOTIFICATION_PREDELETE:
  network._remove_player_from_list(self)
#func _assign_conroller(player_controller : PlayerController):
 #local_controller = player_controller
 
