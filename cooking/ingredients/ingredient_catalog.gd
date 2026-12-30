class_name IngredientCatalog
extends Resource

@export var ingredients: Array[IngredientData] = []

func get_by_id(ingredient_id: StringName) -> IngredientData:
	if ingredient_id == &"":
		return null
	for item in ingredients:
		if item != null and item.id == ingredient_id:
			return item
	return null

func get_by_rarity(rarity: IngredientData.Rarity) -> Array[IngredientData]:
	var out: Array[IngredientData] = []
	for item in ingredients:
		if item != null and item.rarity == rarity:
			out.append(item)
	return out
