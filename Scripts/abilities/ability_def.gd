extends Resource
class_name AbilityDef

@export var id: String = ""
@export var display_name: String = ""
@export var description: String = ""
@export var role: String = ""
@export var element: String = ""
@export var damage_type: String = ""
@export var debuff_id: String = ""
@export var cooldown: float = 0.0
@export var cast_time: float = 0.0
@export var mana_cost: float = 10.0
@export var target_mode: String = ""
@export var cone_angle_deg: float = 60.0
@export var line_width_m: float = 2.0
@export var range_m: float = 0.0
@export var area_radius_m: float = 0.0
@export var icon: Texture2D
@export var vfx_scene: PackedScene
@export var effects: Array[AbilityEffect] = []
@export var tags: Array[String] = []
