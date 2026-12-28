@tool
extends EditorPlugin

## Ouba Branching Story — Godot 4 Editor Plugin
##
## Registers the Ouba Branching Story runtime classes (`OubaStoryGraph` and
## `OubaStoryState`) and exposes a Project -> Tools menu shortcut to validate
## JSON story manifests compatible with `@ouba-studio/branching-story-kit`.

const MENU_VALIDATE_LABEL := "Ouba Story: Validate Demo Manifest"
const DEMO_STORY_PATH := "res://addons/ouba_branching_story/demo_story.json"


func _enter_tree() -> void:
	add_tool_menu_item(MENU_VALIDATE_LABEL, _on_validate_demo_manifest)


func _exit_tree() -> void:
	remove_tool_menu_item(MENU_VALIDATE_LABEL)


func _on_validate_demo_manifest() -> void:
	var graph := OubaStoryGraph.new()
	var err := graph.load_from_file(DEMO_STORY_PATH)
	if err != OK:
		push_error("[OubaBranchingStory] Failed to load demo manifest (%s): error %d" % [DEMO_STORY_PATH, err])
		return
	var issues := OubaStoryGraph.validate_manifest(graph.manifest)
	if issues.is_empty():
		print("[OubaBranchingStory] Demo manifest '%s' passed validation (%d scenes)." % [
			graph.get_story_title(),
			graph.get_scene_ids().size(),
		])
	else:
		for issue in issues:
			push_warning("[OubaBranchingStory] Validation issue: %s" % issue)
