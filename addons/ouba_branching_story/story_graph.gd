class_name OubaStoryGraph
extends RefCounted

## Deterministic branching story state machine for Godot 4.
##
## Directly consumes JSON manifests defined by `@ouba-studio/branching-story-kit`
## (`https://github.com/ouba-studio/branching-story-kit`), providing:
## - Gated choice evaluation (numeric relationship thresholds & boolean/string flags)
## - Additive numeric effects and direct flag/string assignment
## - `{{stateKey}}` placeholder interpolation inside scene prose
## - Persistent turn memory log and deterministic JSON save/restore
## - Plain-text screenplay exporter for voice prototyping at Ouba Labs

signal scene_changed(scene_data: Dictionary)
signal state_changed(key: String, value: Variant)
signal memory_recorded(entry: Dictionary)
signal story_ended(scene_data: Dictionary)

var manifest: Dictionary = {}
var state: OubaStoryState = OubaStoryState.new()
var _placeholder_regex: RegEx = RegEx.new()


func _init() -> void:
	_placeholder_regex.compile("\\{\\{\\s*([A-Za-z_][A-Za-z0-9_]*)\\s*\\}\\}")


func load_from_file(path: String, initial_overrides: Dictionary = {}) -> Error:
	if not FileAccess.file_exists(path):
		push_error("[OubaStoryGraph] Story file not found: %s" % path)
		return ERR_FILE_NOT_FOUND
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return FileAccess.get_open_error()
	var content := file.get_as_text()
	file.close()
	return load_from_json(content, initial_overrides)


func load_from_json(json_text: String, initial_overrides: Dictionary = {}) -> Error:
	var parser := JSON.new()
	var parse_err := parser.parse(json_text)
	if parse_err != OK:
		push_error("[OubaStoryGraph] JSON parse error at line %d: %s" % [
			parser.get_error_line(),
			parser.get_error_message(),
		])
		return ERR_PARSE_ERROR
	if not (parser.data is Dictionary):
		push_error("[OubaStoryGraph] Root manifest must be a JSON object.")
		return ERR_INVALID_DATA
	return load_from_dict(parser.data, initial_overrides)


func load_from_dict(p_manifest: Dictionary, initial_overrides: Dictionary = {}) -> Error:
	var issues := OubaStoryGraph.validate_manifest(p_manifest)
	if not issues.is_empty():
		for issue in issues:
			push_error("[OubaStoryGraph] %s" % issue)
		return ERR_INVALID_DATA
	manifest = p_manifest.duplicate(true)
	var merged_initial: Dictionary = {}
	var base_initial: Variant = manifest.get("initialState", {})
	if base_initial is Dictionary:
		merged_initial = base_initial.duplicate(true)
	for key in initial_overrides.keys():
		merged_initial[str(key)] = initial_overrides[key]
	var story_id := str(manifest.get("id", "untitled"))
	var start_scene := str(manifest.get("start", ""))
	state.reset(story_id, start_scene, merged_initial)
	var snapshot := current_scene()
	scene_changed.emit(snapshot)
	return OK


func reset(initial_overrides: Dictionary = {}) -> Error:
	if manifest.is_empty():
		return ERR_UNCONFIGURED
	return load_from_dict(manifest, initial_overrides)


func get_story_title() -> String:
	return str(manifest.get("title", manifest.get("id", "Untitled Story")))


func get_scene_ids() -> Array[String]:
	var ids: Array[String] = []
	var scenes: Variant = manifest.get("scenes", {})
	if scenes is Dictionary:
		for key in scenes.keys():
			ids.append(str(key))
	return ids


func get_turn() -> int:
	return state.get_turn()


## Returns the current scene snapshot with interpolated prose and choices
## filtered by `requires` thresholds/flags.
func current_scene() -> Dictionary:
	var scenes: Dictionary = manifest.get("scenes", {})
	if not scenes.has(state.scene_id):
		push_error("[OubaStoryGraph] Unknown scene id: %s" % state.scene_id)
		return {}
	var scene: Dictionary = scenes[state.scene_id]
	var raw_choices: Array = scene.get("choices", [])
	var available_choices: Array[Dictionary] = []
	for item in raw_choices:
		if not (item is Dictionary):
			continue
		var req: Dictionary = item.get("requires", {})
		if state.check_requires(req):
			var choice_copy := item.duplicate(true)
			choice_copy["label"] = interpolate(str(item.get("label", "")))
			available_choices.append(choice_copy)
	return {
		"id": state.scene_id,
		"title": interpolate(str(scene.get("title", ""))),
		"tag": str(scene.get("tag", "")),
		"body": interpolate(str(scene.get("body", ""))),
		"choices": available_choices,
		"ending": bool(scene.get("ending", false)),
		"turn": state.get_turn(),
		"state": state.variables.duplicate(true),
	}


## Interpolates `{{stateKey}}` placeholders against `state.variables`.
func interpolate(text: String) -> String:
	if text.is_empty() or not text.contains("{{"):
		return text
	var result := text
	var matches := _placeholder_regex.search_all(text)
	for i in range(matches.size() - 1, -1, -1):
		var m := matches[i]
		var key := m.get_string(1)
		if state.variables.has(key) and state.variables[key] != null:
			var replacement := str(state.variables[key])
			result = result.substr(0, m.get_start()) + replacement + result.substr(m.get_end())
	return result


## Picks a visible choice by index in `current_scene()["choices"]`.
## External `href` choices are not navigated automatically; inspect `choice.has("href")`
## in UI code and call `OS.shell_open(choice["href"])` when appropriate.
func choose(choice_index: int) -> Dictionary:
	var cur := current_scene()
	var choices: Array = cur.get("choices", [])
	if choice_index < 0 or choice_index >= choices.size():
		push_error("[OubaStoryGraph] Choice index %d out of bounds (available: %d)." % [choice_index, choices.size()])
		return {}
	var choice: Dictionary = choices[choice_index]
	if choice.has("href") and not choice.has("next"):
		push_warning("[OubaStoryGraph] Choice '%s' is an external href (%s); handle via OS.shell_open." % [
			str(choice.get("label", "")),
			str(choice.get("href", "")),
		])
		return cur
	var effects: Dictionary = choice.get("effects", {})
	return jump(str(choice.get("next", "")), effects)


## Transitions directly to `target_scene_id`, applying optional state effects.
func jump(target_scene_id: String, effects: Dictionary = {}) -> Dictionary:
	var scenes: Dictionary = manifest.get("scenes", {})
	if not scenes.has(target_scene_id):
		push_error("[OubaStoryGraph] Cannot jump to unknown scene: %s" % target_scene_id)
		return {}
	if not effects.is_empty():
		state.apply_effects(effects)
		for key in effects.keys():
			state_changed.emit(str(key), state.get_var(str(key)))
	state.scene_id = target_scene_id
	state.history.append(target_scene_id)
	var snapshot := current_scene()
	scene_changed.emit(snapshot)
	if bool(snapshot.get("ending", false)):
		story_ended.emit(snapshot)
	return snapshot


func set_flag(key: String, value: Variant) -> void:
	state.set_var(key, value)
	state_changed.emit(key, value)


func adjust_relationship(character_key: String, delta: float, min_value: float = -100.0, max_value: float = 100.0) -> float:
	var updated := state.add_relationship(character_key, delta, min_value, max_value)
	state_changed.emit(character_key, updated)
	return updated


func remember(fact: String, tags: Array[String] = []) -> Dictionary:
	var entry := state.remember(fact, tags)
	if not entry.is_empty():
		memory_recorded.emit(entry)
	return entry


func export_save() -> String:
	return state.to_json()


func import_save(save_json: String) -> Error:
	var restored := OubaStoryState.from_json(save_json)
	if restored == null:
		push_error("[OubaStoryGraph] Save payload is not valid JSON.")
		return ERR_PARSE_ERROR
	var scenes: Dictionary = manifest.get("scenes", {})
	if not scenes.has(restored.scene_id):
		push_error("[OubaStoryGraph] Save references unknown scene: %s" % restored.scene_id)
		return ERR_INVALID_DATA
	state = restored
	scene_changed.emit(current_scene())
	return OK


## Exports the visited playthrough path as clean prose ready for local voice
## prototyping at https://www.ouba.art/tools/story-to-audiobook.
func export_playthrough_transcript() -> String:
	var scenes: Dictionary = manifest.get("scenes", {})
	var lines: PackedStringArray = []
	lines.append(get_story_title())
	lines.append("")
	for visited_id in state.history:
		if not scenes.has(visited_id):
			continue
		var scene: Dictionary = scenes[visited_id]
		lines.append("=== %s ===" % interpolate(str(scene.get("title", visited_id))))
		var clean_body := interpolate(str(scene.get("body", "")))
		clean_body = clean_body.replace("<em>", "").replace("</em>", "")
		lines.append(clean_body)
		lines.append("")
	return "\n".join(lines).strip_edges()


## Static schema & graph validator compatible with `@ouba-studio/branching-story-kit`.
## Returns an empty array when valid, or a list of human-readable error strings.
static func validate_manifest(p_manifest: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	if not p_manifest.has("start") or not (p_manifest["start"] is String) or str(p_manifest["start"]).is_empty():
		errors.append("Manifest missing non-empty string 'start'.")
	if not p_manifest.has("scenes") or not (p_manifest["scenes"] is Dictionary) or (p_manifest["scenes"] as Dictionary).is_empty():
		errors.append("Manifest missing non-empty object 'scenes'.")
		return errors
	var scenes: Dictionary = p_manifest["scenes"]
	var start_id := str(p_manifest.get("start", ""))
	if not start_id.is_empty() and not scenes.has(start_id):
		errors.append("Start scene '%s' does not exist in 'scenes'." % start_id)
	for raw_id in scenes.keys():
		var sid := str(raw_id)
		var scene: Variant = scenes[raw_id]
		if not (scene is Dictionary):
			errors.append("Scene '%s' must be a Dictionary." % sid)
			continue
		if not scene.has("title") or not scene.has("body"):
			errors.append("Scene '%s' requires both 'title' and 'body'." % sid)
		var choices: Variant = scene.get("choices", [])
		if choices is Array:
			for idx in range(choices.size()):
				var choice: Variant = choices[idx]
				if not (choice is Dictionary):
					errors.append("Scene '%s' choice %d must be a Dictionary." % [sid, idx])
					continue
				if not choice.has("label"):
					errors.append("Scene '%s' choice %d missing 'label'." % [sid, idx])
				if not choice.has("next") and not choice.has("href"):
					errors.append("Scene '%s' choice %d must define either 'next' or 'href'." % [sid, idx])
				if choice.has("next"):
					var target := str(choice["next"])
					if not scenes.has(target):
						errors.append("Scene '%s' choice %d points to missing scene '%s'." % [sid, idx, target])
	return errors
