# Ouba Branching Story — Godot 4 Add-On

[![License: MIT](https://img.shields.io/badge/license-MIT-22c55e?style=flat-square)](./LICENSE)
[![Godot 4.x](https://img.shields.io/badge/Godot-4.2%2B-478cbf?style=flat-square&logo=godotengine&logoColor=white)](https://godotengine.org/)
[![Schema: branching-story-kit](https://img.shields.io/badge/schema-branching--story--kit-c084fc?style=flat-square)](https://github.com/ouba-studio/branching-story-kit)
[![GitHub Pages](https://img.shields.io/badge/docs-GitHub%20Pages-181717?style=flat-square&logo=github)](https://ouba-studio.github.io/branching-story-godot/)

A lightweight, zero-dependency **Godot 4** add-on for deterministic branching narratives, visual novels, interactive fiction, and romance RPGs.

It loads plain JSON story manifests compatible with [`@ouba-studio/branching-story-kit`](https://github.com/ouba-studio/branching-story-kit), so the same story file runs in Godot 4, Node.js, web builds, and MCP tooling without vendor lock-in.

## Features

- **Deterministic state machine (`OubaStoryGraph`)**: Scene cursor, gated choice filtering (`requires`), additive numeric effects, boolean/string flag assignment, and `{{stateKey}}` placeholder interpolation.
- **Persistent state resource (`OubaStoryState`)**: Relationship counters with clamping, boolean flags, visited scene history, and a turn-stamped factual memory log (`remember()` / `recall_facts()` / `has_memory()`).
- **Static manifest validator**: Catch dangling scene IDs, missing fields, or invalid choices from the Godot Editor (**Project -> Tools -> Ouba Story: Validate Demo Manifest**) or at runtime via `OubaStoryGraph.validate_manifest()`.
- **JSON save / restore**: `export_save()` and `import_save()` produce portable JSON compatible with `@ouba-studio/branching-story-kit`.
- **Voice-prototyping export**: Call `export_playthrough_transcript()` to dump clean prose/dialogue ready for free, 100%-local Kokoro-82M multi-voice audio prototyping in [Ouba Story-to-Audiobook Studio](https://www.ouba.art/tools/story-to-audiobook).

## Installation

### Option A — Godot Asset Library
1. Open the **AssetLib** tab in Godot 4.2+.
2. Search for **Ouba Branching Story** and click **Download -> Install**.
3. Enable the plugin under **Project -> Project Settings -> Plugins -> Ouba Branching Story**.

### Option B — Manual / GitHub Release
1. Download `branching-story-godot-v1.0.0.zip` from [Releases](https://github.com/ouba-studio/branching-story-godot/releases).
2. Copy the `addons/ouba_branching_story/` folder into your Godot project's `res://addons/` directory.
3. Enable **Ouba Branching Story** in **Project -> Project Settings -> Plugins**.

## Quick Start (GDScript)

```gdscript
extends Node

var story := OubaStoryGraph.new()

func _ready() -> void:
	story.scene_changed.connect(_on_scene_changed)
	story.story_ended.connect(_on_story_ended)

	var err := story.load_from_file("res://addons/ouba_branching_story/demo_story.json")
	if err != OK:
		push_error("Could not load story manifest: %d" % err)
		return

	# Record a player memory fact stamped with the current turn number
	story.remember("Met Julian Vance during the midnight thunderstorm", ["intro", "julian"])

	# Pick the first visible choice
	story.choose(0)

	# Save and restore full session state as portable JSON
	var save_payload := story.export_save()
	story.import_save(save_payload)

func _on_scene_changed(scene: Dictionary) -> void:
	print("[%s] %s" % [scene["tag"], scene["title"]])
	print(scene["body"])
	for i in range(scene["choices"].size()):
		print("  %d) %s" % [i, scene["choices"][i]["label"]])

func _on_story_ended(scene: Dictionary) -> void:
	print("Reached ending: ", scene["title"])
```

## Story JSON Schema Compatibility

`demo_story.json` follows the [`story.schema.json`](https://github.com/ouba-studio/branching-story-kit/blob/main/story.schema.json) specification from `@ouba-studio/branching-story-kit`:

| Field | Type | Description |
| :--- | :--- | :--- |
| `id` | `string` | Stable story identifier stored in save files. |
| `title` | `string` | Human-readable story title. |
| `start` | `string` | Scene ID of the opening scene. |
| `initialState` | `object` | Default numeric meters, strings, and boolean flags. |
| `scenes` | `object` | Map of `sceneId -> { title, body, tag?, ending?, choices? }`. |
| `choices[].requires` | `object` | Numeric minimum thresholds (`{"trust": 4}`), exact flags, or `{min, max, eq, neq}` rules. |
| `choices[].effects` | `object` | Numbers are added to state; strings and booleans overwrite state. |

## Planning & Prototyping Tools (Ouba Labs)

- **[Ouba Labs Open Tools](https://www.ouba.art/labs)** — Free browser-local tools for narrative designers and indie authors.
- **[Branching Story Complexity Calculator](https://www.ouba.art/tools/branching-story-complexity-calculator)** — Estimate scene counts, word budgets, and state-branch blowup before writing Act 2.
- **[Story-to-Audiobook Studio](https://www.ouba.art/tools/story-to-audiobook)** — Cast multi-voice dialogue locally in your browser (Kokoro-82M WebGPU, zero uploads) to hear how your Godot script plays aloud.

## Verification

Run the included schema, manifest, and GDScript 4 static validation suite:

```bash
python tests/verify_addon.py
```

## License

MIT License — Copyright (c) 2026 [Ouba Studio](https://www.ouba.art/).
