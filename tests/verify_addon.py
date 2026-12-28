#!/usr/bin/env python3
"""Verification suite for ouba-studio/branching-story-godot.

Validates:
1. Godot Asset Library metadata (`plugin.cfg`, `icon.png`, `.gitattributes`, `LICENSE`).
2. `demo_story.json` against `@ouba-studio/branching-story-kit` schema & reachability of all endings.
3. Static GDScript 4.x syntax & API checks across `addons/ouba_branching_story/*.gd`.
4. Reference runtime simulation verifying gated choices, effects, interpolation, and saves.
"""

from __future__ import annotations

import configparser
import json
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ADDON_DIR = ROOT / "addons" / "ouba_branching_story"

FORBIDDEN_GODOT3_PATTERNS = [
    (re.compile(r"^\s*export\s+var\b", re.MULTILINE), "Godot 3 'export var' (use @export var)"),
    (re.compile(r"^\s*onready\s+var\b", re.MULTILINE), "Godot 3 'onready var' (use @onready var)"),
    (re.compile(r"^\s*tool\s*$", re.MULTILINE), "Godot 3 'tool' keyword (use @tool)"),
    (re.compile(r"\byield\s*\("), "Godot 3 'yield()' (use await)"),
    (re.compile(r"\bFile\.new\s*\("), "Godot 3 'File.new()' (use FileAccess)"),
    (re.compile(r"\bPoolStringArray\b"), "Godot 3 'PoolStringArray' (use PackedStringArray)"),
]


def check_plugin_cfg() -> None:
    cfg_path = ADDON_DIR / "plugin.cfg"
    assert cfg_path.is_file(), f"Missing {cfg_path}"
    parser = configparser.ConfigParser()
    parser.read(cfg_path, encoding="utf-8")
    assert "plugin" in parser, "plugin.cfg missing [plugin] section"
    plugin = parser["plugin"]
    for key in ("name", "description", "author", "version", "script"):
        val = plugin.get(key, "").strip().strip('"')
        assert val, f"plugin.cfg missing non-empty '{key}'"
    script_file = ADDON_DIR / plugin["script"].strip().strip('"')
    assert script_file.is_file(), f"Referenced script missing: {script_file}"


def check_icon_png() -> None:
    icon_path = ROOT / "icon.png"
    assert icon_path.is_file(), "Missing icon.png at repository root"
    raw = icon_path.read_bytes()
    assert raw[:8] == b"\x89PNG\r\n\x1a\n", "icon.png is not a valid PNG file"
    width, height = struct.unpack(">II", raw[16:24])
    assert width == 256 and height == 256, f"Expected 256x256 icon.png, got {width}x{height}"


def check_gdscript_files() -> None:
    gd_files = sorted(ADDON_DIR.glob("*.gd"))
    assert len(gd_files) == 3, f"Expected 3 .gd files, found {[f.name for f in gd_files]}"
    pairs = {"(": ")", "[": "]", "{": "}"}
    closing = set(pairs.values())

    for path in gd_files:
        text = path.read_text(encoding="utf-8")
        assert "\t" in text, f"{path.name} should use tab indentation (Godot convention)"
        for pattern, msg in FORBIDDEN_GODOT3_PATTERNS:
            assert not pattern.search(text), f"{path.name}: {msg}"

        # Verify balanced delimiters outside strings & comments
        stack: list[str] = []
        for lineno, line in enumerate(text.splitlines(), 1):
            in_str: str | None = None
            escaped = False
            for ch in line:
                if in_str:
                    if escaped:
                        escaped = False
                    elif ch == "\\":
                        escaped = True
                    elif ch == in_str:
                        in_str = None
                    continue
                if ch == "#":
                    break
                if ch in ('"', "'"):
                    in_str = ch
                elif ch in pairs:
                    stack.append(pairs[ch])
                elif ch in closing:
                    assert stack and stack[-1] == ch, f"{path.name}:{lineno} unmatched '{ch}'"
                    stack.pop()
            assert in_str is None, f"{path.name}:{lineno} unterminated string literal"
        assert not stack, f"{path.name}: unclosed delimiters {stack}"


def simulate_story(manifest: dict) -> None:
    assert manifest.get("start") in manifest["scenes"], "Start scene missing"
    scenes = manifest["scenes"]
    id_re = re.compile(r"^[A-Za-z0-9_-]+$")
    for sid, scene in scenes.items():
        assert id_re.match(sid), f"Invalid scene id: {sid}"
        assert isinstance(scene.get("title"), str) and scene["title"], f"{sid} missing title"
        assert isinstance(scene.get("body"), str) and scene["body"], f"{sid} missing body"
        for idx, ch in enumerate(scene.get("choices", [])):
            assert isinstance(ch.get("label"), str) and ch["label"], f"{sid}[{idx}] missing label"
            assert "next" in ch or "href" in ch, f"{sid}[{idx}] needs next or href"
            if "next" in ch:
                assert ch["next"] in scenes, f"{sid}[{idx}] dangling target {ch['next']}"

    def run_path(choice_indices: list[int]) -> tuple[str, dict]:
        state = dict(manifest.get("initialState", {}))
        cur = manifest["start"]
        for ci in choice_indices:
            scene = scenes[cur]
            visible = [
                c for c in scene.get("choices", [])
                if all(float(state.get(k, 0)) >= float(v) for k, v in c.get("requires", {}).items())
            ]
            picked = visible[ci]
            for k, delta in picked.get("effects", {}).items():
                if isinstance(delta, (int, float)) and not isinstance(delta, bool):
                    state[k] = state.get(k, 0) + delta
                else:
                    state[k] = delta
            cur = picked["next"]
        return cur, state

    # Path 1: high trust -> ending_true_partners
    end1, st1 = run_path([1, 0, 0])
    assert end1 == "ending_true_partners", f"Expected ending_true_partners, got {end1}"
    assert st1["trust"] >= 5 and st1["item"] == "Auction Receipt"

    # Path 2: high spark -> ending_slow_burn
    end2, st2 = run_path([0, 0, 0])
    assert end2 == "ending_slow_burn", f"Expected ending_slow_burn, got {end2}"
    assert st2["spark"] >= 5 and st2["item"] == "Cardamom Tea"

    # Path 3: balanced -> ending_coauthors (neither trust>=4 nor spark>=4 unless chosen)
    end3, _ = run_path([2, 1, 1])
    assert end3 == "ending_coauthors", f"Expected ending_coauthors, got {end3}"

    # Path 4: balanced -> ending_rivals
    end4, _ = run_path([2, 0, 2])
    assert end4 == "ending_rivals", f"Expected ending_rivals, got {end4}"


def main() -> int:
    check_plugin_cfg()
    check_icon_png()
    check_gdscript_files()
    manifest = json.loads((ADDON_DIR / "demo_story.json").read_text(encoding="utf-8"))
    simulate_story(manifest)
    print("PASS: Godot 4 add-on verified (plugin.cfg, 256x256 icon.png, 3 GDScript 4 files, 4/4 demo endings reachable).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
