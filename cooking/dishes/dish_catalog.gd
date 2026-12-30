class_name DishCatalog
extends Resource

@export var dishes: Array[DishData] = []

func get_dishes() -> Array[DishData]:
	var out: Array[DishData] = []
	for d in dishes:
		if d != null and not out.has(d):
			out.append(d)
	return out

func find_by_id(id: StringName) -> DishData:
	if id == &"":
		return null
	var target := String(id)
	for d in dishes:
		if d == null:
			continue
		if "uid" in d and str(d.uid) == target:
			return d
		if "id" in d and d.get("id") == id:
			return d
		if d.resource_name == target:
			return d
	return null

func get_default_unlocked_dishes() -> Array[DishData]:
	var out: Array[DishData] = []
	for d in dishes:
		if d != null and ("unlocked_by_default" in d and bool(d.unlocked_by_default)) and not out.has(d):
			out.append(d)
	return out

func has_dish(dish: DishData) -> bool:
	return dish != null and dishes.has(dish)

static func load_from_folder(folder_path: String) -> Array[DishData]:
	var out: Array[DishData] = []
	var dir := DirAccess.open(folder_path)
	if dir == null:
		return out

	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_navigable() and not dir.current_is_dir():
			var clean := file_name.trim_suffix(".remap")
			if clean.ends_with(".tres") or clean.ends_with(".res"):
				var res := load(folder_path.path_join(clean))
				if res is DishData and not out.has(res):
					out.append(res as DishData)
		file_name = dir.get_next()
	dir.list_dir_end()
	return out
