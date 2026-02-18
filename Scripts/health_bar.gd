extends Control
class_name HealthBar

@export var show_name: bool = true
@export var name_text: String = ""
@export var show_percentage: bool = false
@export var color_full: Color = Color(0.2, 0.9, 0.2)
@export var color_mid: Color = Color(0.95, 0.8, 0.2)
@export var color_low: Color = Color(0.9, 0.2, 0.2)
@export var color_missing: Color = Color(0.0, 0.0, 0.0)

@onready var _name_label: Label = %NameLabel
@onready var _pct_label: Label = %PctLabel
@onready var _bar: Control = %Bar
@onready var _bg_rect: ColorRect = %Bg
@onready var _fill_rect: ColorRect = %Fill
var _last_pct: float = 1.0

func _ready() -> void:
 _apply_name()
 _apply_bar_colors(1.0)
 _apply_pct_text(1.0)
 _apply_text_style()
 if _bar:
  _bar.resized.connect(_on_bar_resized)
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
 var value: float = clamp(cur, 0.0, safe_max)
 var pct: float = clamp(value / safe_max, 0.0, 1.0)
 _apply_bar_colors(pct)
 _apply_pct_text(pct)

func _apply_bar_colors(pct: float) -> void:
 if _bar == null or _bg_rect == null or _fill_rect == null:
  return
 _last_pct = pct
 var fill: Color = color_full
 if pct < 0.3:
  fill = color_low
 elif pct < 0.5:
  fill = color_mid
 _bg_rect.color = color_missing
 _fill_rect.color = fill
 _apply_fill_size(pct)

func _apply_fill_size(pct: float) -> void:
 if _bar == null or _fill_rect == null:
  return
 var bar_size = _bar.size
 if bar_size.x <= 0.1 or bar_size.y <= 0.1:
  call_deferred("_apply_fill_size", pct)
  return
 _fill_rect.set_anchors_preset(Control.PRESET_TOP_LEFT)
 _fill_rect.position = Vector2.ZERO
 _fill_rect.size = Vector2(bar_size.x * pct, bar_size.y)

func _on_bar_resized() -> void:
 _apply_fill_size(_last_pct)
 _apply_text_style()

func _apply_text_style() -> void:
 if _bar == null:
  return
 var bar_h = _bar.size.y
 if bar_h <= 0.1:
  return
 var target_size: int = int(clamp(bar_h - 6.0, 8.0, 22.0))
 if _name_label:
  _name_label.add_theme_font_size_override("font_size", target_size)
 if _pct_label:
  _pct_label.add_theme_font_size_override("font_size", target_size)

func _apply_name() -> void:
 if _name_label == null:
  return
 _name_label.text = name_text
 _name_label.visible = show_name

func _apply_pct_text(pct: float) -> void:
 if _pct_label == null:
  return
 if show_percentage:
  var pct_int: int = int(round(pct * 100.0))
  _pct_label.text = "%d%%" % pct_int
  _pct_label.visible = true
 else:
  _pct_label.visible = false
