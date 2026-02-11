extends Control
class_name HealthBar

@export var show_name: bool = true
@export var name_text: String = ""
@export var show_percentage: bool = false

@onready var _name_label: Label = %NameLabel
@onready var _bar: Range = %Bar

func _ready() -> void:
 _apply_name()
 # TextureProgressBar does not support show_percentage; keep for future swaps.

func set_show_name(v: bool) -> void:
 show_name = v
 _apply_name()

func set_name_text(t: String) -> void:
 name_text = t
 _apply_name()

func set_health(cur: float, maxv: float) -> void:
 if _bar == null:
  return
 var safe_max: float = max(0.0001, maxv)
 _bar.max_value = safe_max
 _bar.value = clamp(cur, 0.0, safe_max)

func _apply_name() -> void:
 if _name_label == null:
  return
 _name_label.text = name_text
 _name_label.visible = show_name
