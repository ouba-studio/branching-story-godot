class_name OubaStoryState
extends Resource

## Deterministic narrative state container for Ouba Branching Story (Godot 4).
##
## Tracks current scene cursor, arbitrary flags and relationship counters,
## visited scene history, and a timestamped (by turn) factual memory log that
## serialises cleanly to and from JSON compatible with `@ouba-studio/branching-story-kit`.

@export var story_id: String = "untitled"
@export var scene_id: String = ""
@export var variables: Dictionary = {}
@export var history: Array[String] = []
@export var memory: Array[Dictionary] = []


func reset(p_story_id: String, start_scene: String, initial_state: Dictionary = {}) -> void:
	story_id = p_story_id if not p_story_id.is_empty() else "untitled"
	scene_id = start_scene
	variables = initial_state.duplicate(true)
	history.clear()
	if not start_scene.is_empty():
		history.append(start_scene)
	memory.clear()


func get_turn() -> int:
	return history.size()


func set_var(key: String, value: Variant) -> void:
	variables[key] = value


func get_var(key: String, default_value: Variant = null) -> Variant:
	return variables.get(key, default_value)


func set_flag(flag_name: String, enabled: bool = true) -> void:
	variables[flag_name] = enabled


func get_flag(flag_name: String) -> bool:
	return bool(variables.get(flag_name, false))


func get_number(key: String, default_value: float = 0.0) -> float:
	var raw: Variant = variables.get(key, default_value)
	if raw is int or raw is float:
		return float(raw)
	if raw is bool:
		return 1.0 if raw else 0.0
	if raw is String and raw.is_valid_float():
		return raw.to_float()
	return default_value


func add_relationship(character_key: String, delta: float, min_value: float = -100.0, max_value: float = 100.0) -> float:
	var updated := clampf(get_number(character_key, 0.0) + delta, min_value, max_value)
	variables[character_key] = updated
	return updated


## Applies choice effects following `@ouba-studio/branching-story-kit` semantics:
## numeric values are added to the existing counter; strings and booleans replace it.
func apply_effects(effects: Dictionary) -> void:
	for key in effects.keys():
		var delta: Variant = effects[key]
		if delta is int or delta is float:
			var current := get_number(str(key), 0.0)
			var total := current + float(delta)
			if is_equal_approx(total, roundf(total)):
				variables[str(key)] = int(roundf(total))
			else:
				variables[str(key)] = total
		else:
			variables[str(key)] = delta


## Evaluates a choice `requires` dictionary against the current state.
## Supports numeric minimum thresholds (branching-story-kit standard), exact
## boolean/string flag matching, and optional `{ "min", "max", "eq", "neq" }`
## operator tables for complex RPG conditions.
func check_requires(requires: Dictionary) -> bool:
	if requires.is_empty():
		return true
	for raw_key in requires.keys():
		var key := str(raw_key)
		var expected: Variant = requires[raw_key]
		if expected is int or expected is float:
			if get_number(key, 0.0) < float(expected):
				return false
		elif expected is bool:
			if get_flag(key) != expected:
				return false
		elif expected is String:
			if str(variables.get(key, "")) != expected:
				return false
		elif expected is Dictionary:
			if not _check_operator_dict(key, expected):
				return false
	return true


func _check_operator_dict(key: String, rule: Dictionary) -> bool:
	var actual_num := get_number(key, 0.0)
	if rule.has("min") and actual_num < float(rule["min"]):
		return false
	if rule.has("max") and actual_num > float(rule["max"]):
		return false
	if rule.has("gt") and not (actual_num > float(rule["gt"])):
		return false
	if rule.has("lt") and not (actual_num < float(rule["lt"])):
		return false
	if rule.has("eq") and variables.get(key, null) != rule["eq"]:
		return false
	if rule.has("neq") and variables.get(key, null) == rule["neq"]:
		return false
	return true


func remember(fact: String, tags: Array[String] = []) -> Dictionary:
	var clean := fact.strip_edges()
	if clean.is_empty():
		return {}
	var entry: Dictionary = {
		"turn": get_turn(),
		"fact": clean,
	}
	if not tags.is_empty():
		entry["tags"] = tags.duplicate()
	memory.append(entry)
	return entry


func recall_facts(query: String = "") -> Array[Dictionary]:
	if query.is_empty():
		return memory.duplicate(true)
	var needle := query.to_lower()
	var matches: Array[Dictionary] = []
	for entry in memory:
		var fact_text := str(entry.get("fact", "")).to_lower()
		var tags: Array = entry.get("tags", [])
		var matched := fact_text.contains(needle)
		if not matched:
			for tag in tags:
				if str(tag).to_lower() == needle:
					matched = true
					break
		if matched:
			matches.append(entry.duplicate(true))
	return matches


func has_memory(query: String) -> bool:
	return not recall_facts(query).is_empty()


func to_dict() -> Dictionary:
	return {
		"storyId": story_id,
		"sceneId": scene_id,
		"state": variables.duplicate(true),
		"history": history.duplicate(),
		"memory": memory.duplicate(true),
	}


func to_json() -> String:
	return JSON.stringify(to_dict())


static func from_dict(data: Dictionary) -> OubaStoryState:
	var instance := OubaStoryState.new()
	instance.story_id = str(data.get("storyId", "untitled"))
	instance.scene_id = str(data.get("sceneId", ""))
	var raw_state: Variant = data.get("state", {})
	if raw_state is Dictionary:
		instance.variables = raw_state.duplicate(true)
	var raw_history: Variant = data.get("history", [])
	if raw_history is Array:
		for item in raw_history:
			instance.history.append(str(item))
	var raw_memory: Variant = data.get("memory", [])
	if raw_memory is Array:
		for item in raw_memory:
			if item is Dictionary:
				instance.memory.append(item.duplicate(true))
	return instance


static func from_json(json_text: String) -> OubaStoryState:
	var parsed: Variant = JSON.parse_string(json_text)
	if not (parsed is Dictionary):
		return null
	return OubaStoryState.from_dict(parsed)
