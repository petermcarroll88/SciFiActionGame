extends Control
@onready var network : NetworkManager = get_node("/root/Main/NetworkManager")
@onready var main_screen: Control = $CanvasLayer/Panel/MainMenu
@onready var lobby_screen: Control = $CanvasLayer/Panel/LobbyMenu
@onready var _menu_panel: Control = $CanvasLayer/Panel

const LARGE_TALL_TOP_PADDING_RATIO: float = 0.2

var _main_offsets: Vector2
var _lobby_offsets: Vector2

func _ready():
 _main_offsets = Vector2(main_screen.offset_top, main_screen.offset_bottom)
 _lobby_offsets = Vector2(lobby_screen.offset_top, lobby_screen.offset_bottom)
 _apply_large_tall_padding()
 if _menu_panel:
  _menu_panel.resized.connect(_apply_large_tall_padding)
 network.OnConnectedToServer.connect(_open_lobby)
 network.OnServerDisconnected.connect(_open_main_menu)
func _open_main_menu():
 main_screen.visible = true
 lobby_screen.visible = false
func _open_lobby():
 main_screen.visible = false
 lobby_screen.visible = true

func _apply_large_tall_padding() -> void:
 if _menu_panel == null:
  return
 var top_padding = int(round(_menu_panel.size.y * LARGE_TALL_TOP_PADDING_RATIO))
 _apply_screen_padding(main_screen, _main_offsets, top_padding)
 _apply_screen_padding(lobby_screen, _lobby_offsets, top_padding)

func _apply_screen_padding(screen: Control, base_offsets: Vector2, top_padding: int) -> void:
 if screen == null:
  return
 screen.offset_top = base_offsets.x + top_padding
 screen.offset_bottom = base_offsets.y + top_padding
