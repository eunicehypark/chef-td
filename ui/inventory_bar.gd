class_name InventoryBar
extends Control

const SLOT_SCENE := preload("res://ui/inventory_slot.tscn")

@export var hbox_path: NodePath = ^"InventoryHBox"
@export var count_label_path: NodePath = ^"../../TopBar/TowerLabel"
@export var max_slots: int = 5

@onready var _hbox: HBoxContainer = get_node_or_null(hbox_path) as HBoxContainer
@onready var _count_label: Label = get_node_or_null(count_label_path) as Label

func sync(inventory: Array[TowerData]) -> void:
	if _count_label != null:
		_count_label.text = "Towers: %d/%d" % [inventory.size(), max_slots]

	if _hbox == null:
		return

	for child in _hbox.get_children():
		_hbox.remove_child(child)
		child.queue_free()

	for i in range(max_slots):
		var slot := SLOT_SCENE.instantiate() as InventorySlot
		_hbox.add_child(slot)
		var tower: TowerData = inventory[i] if i < inventory.size() else null
		slot.setup(tower, i)
