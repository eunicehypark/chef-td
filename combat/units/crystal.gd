class_name Crystal
extends Unit

@onready var sprite: CanvasItem = get_node_or_null("Body") as CanvasItem

func _ready() -> void:
	target_group = &""
	hoverable = true
	if not is_in_group(&"crystal"):
		add_to_group(&"crystal")

	super._ready()

	if attack_timer != null:
		attack_timer.stop()

func set_combat_active(enabled: bool) -> void:
	super.set_combat_active(enabled)
	if attack_timer != null:
		attack_timer.stop()

func _process_regen(delta: float) -> void:
	if is_frozen or stats == null:
		return
	if stats.hp_regen > 0.0 and hp < float(stats.max_hp):
		set_hp_value(hp + stats.hp_regen * delta, false)

func _on_hp_depleted() -> void:
	super._on_hp_depleted()
	if sprite != null:
		sprite.modulate = Color(0.45, 0.45, 0.45, 0.85)

func get_hover_summary() -> String:
	var base: String = super.get_hover_summary()
	return "%s\nObjective: Protect" % base
