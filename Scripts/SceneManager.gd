class_name SceneManager
extends Node3D

var menu_scene : PackedScene = preload("res://Scenes/Menu.tscn")
var game_scene : PackedScene = preload("res://Scenes/Game.tscn")

var menu
var game

func _ready():
 menu = menu_scene.instantiate()
 game = game_scene.instantiate()
 add_child(menu)


@rpc("authority", "call_local", "reliable")
func load_menu_scene ():
 remove_child(game)
 add_child(menu)


@rpc("authority", "call_local", "reliable")
func load_game_scene ():
 remove_child(menu)
 add_child(game)
