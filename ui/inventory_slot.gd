## Single inventory slot displaying a [TowerData] icon and label with drag-and-drop support.
class_name InventorySlot
extends PanelContainer

## Tower data currently assigned to this slot, or `null` when empty.
var tower_data: TowerData
## Index of this slot within the owning inventory list.
var inventory_index: int = -1

@onready var icon_rect: TextureRect = $VBoxContainer/IconRect
@onready var name_label: Label = $VBoxContainer/NameLabel

## Populates the slot visuals from [param data], safely clearing display fields when `null`.
func setup(data: TowerData, index: int) -> void:
	tower_data = data
	inventory_index = index

	if data == null:
		if name_label != null:
			name_label.text = ""
		if icon_rect != null:
			icon_rect.texture = null
			icon_rect.visible = false
		return

	if name_label != null:
		var label_text := data.display_name
		if label_text.strip_edges() == "" and data.resource_path != "":
			label_text = data.resource_path.get_file().get_basename()
		name_label.text = label_text

	if icon_rect != null:
		if "icon" in data and data.icon != null:
			icon_rect.texture = data.icon
			icon_rect.visible = true
		else:
			icon_rect.texture = null
			icon_rect.visible = false

## Starts a tower drag payload and dims the slot while dragging.
func _get_drag_data(_at_position: Vector2) -> Variant:
	if tower_data == null:
		return null

	# Dim the original slot while dragging.
	modulate = Color(1, 1, 1, 0.35)

	var preview := Control.new()
	var tex := TextureRect.new()
	tex.texture = icon_rect.texture if (icon_rect != null and icon_rect.texture != null) else null
	tex.custom_minimum_size = Vector2(56, 56)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.modulate = Color(1, 1, 1, 0.85)
	tex.position = -tex.custom_minimum_size * 0.5
	tex.pivot_offset = tex.custom_minimum_size * 0.5
	tex.scale = Vector2(0.8, 0.8)
	preview.add_child(tex)

	# Pop the preview up slightly as you grab it.
	var tween := tex.create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tween.tween_property(tex, "scale", Vector2(1.15, 1.15), 0.12)

	set_drag_preview(preview)

	return {
		"type": "tower",
		"data": tower_data,
		"index": inventory_index
	}

## Restores slot opacity when a drag finishes or is canceled.
func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		modulate = Color.WHITE
