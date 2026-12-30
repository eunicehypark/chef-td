class_name ApparatusCatalog
extends Resource

@export var apparatuses: Array[CookingApparatusData] = []

func get_by_id(apparatus_id: StringName) -> CookingApparatusData:
	if apparatus_id == &"":
		return null
	for item in apparatuses:
		if item != null and item.id == apparatus_id:
			return item
	return null

func get_all() -> Array[CookingApparatusData]:
	var out: Array[CookingApparatusData] = []
	for item in apparatuses:
		if item != null:
			out.append(item)
	return out
