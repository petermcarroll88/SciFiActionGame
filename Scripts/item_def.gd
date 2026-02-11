extends Resource
class_name ItemDef

@export var id: String = ""
@export var display_name: String = ""
@export var description: String = ""
@export var stackable: bool = true
@export var equip_slot: String = ""
@export var icon: Texture2D

# Flat and multiplicative modifiers applied to StatsComponent
@export var stat_add: Dictionary = {}
@export var stat_mul: Dictionary = {}
