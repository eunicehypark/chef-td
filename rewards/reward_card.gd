class_name RewardCard
extends PanelContainer

signal chosen(tower_data: TowerData)

@export var hover_scale: Vector2 = Vector2(1.04, 1.04)

@onready var name_label: Label = $MarginContainer/VBoxContainer/NameLabel
@onready var icon_rect: TextureRect = $MarginContainer/VBoxContainer/IconRect
@onready var stats_label: Label = $MarginContainer/VBoxContainer/StatsLabel
@onready var desc_label: Label = $MarginContainer/VBoxContainer/DescLabel
@onready var select_button: Button = $MarginContainer/VBoxContainer/SelectButton

var _tower_data: TowerData
var _base_scale: Vector2 = Vector2.ONE

func _ready() -> void:
	_base_scale = scale
	pivot_offset = size * 0.5
	select_button.pressed.connect(func(): chosen.emit(_tower_data))
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))

func setup(data: TowerData) -> void:
	_tower_data = data
	name_label.text = data.tower_name if "tower_name" in data else data.resource_path.get_file().get_basename()

	if "icon" in data and data.icon != null:
		icon_rect.texture = data.icon
		icon_rect.visible = true
	else:
		icon_rect.visible = false

	if "stats" in data and data.stats != null:
		var s: UnitStats = data.stats
		var dmg := s.get_default_damage() if s.has_method("get_default_damage") else s.attack_damage
		stats_label.text = "HP: %d  |  DMG: %d  |  RNG: %d" % [s.max_hp, dmg, int(s.attack_range)]
	else:
		stats_label.text = ""

	if "description" in data:
		desc_label.text = data.description
	else:
		desc_label.text = ""

func _on_hover(hovered: bool) -> void:
	pivot_offset = size * 0.5
	var tween := create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(self, "scale", hover_scale if hovered else _base_scale, 0.1)
