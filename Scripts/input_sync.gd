extends MultiplayerSynchronizer

@export var move_input: float
@export var jump_input: bool

func _ready():
 if get_multiplayer_authority() != multiplayer.get_unique_id():
  pass
 pass
