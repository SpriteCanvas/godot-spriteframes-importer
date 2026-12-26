# SpriteCanvas SpriteFrames Importer for Godot 4

This Godot 4.3+ editor plugin converts a PNG sprite sheet and its JSON atlas into a native `.tres` `SpriteFrames` resource in one click. It runs locally inside the Godot editor with zero accounts, zero API keys, and zero external dependencies.

It reads three JSON schemas: Phaser 3 JSON Hash, TexturePacker / Aseprite JSON Array, and SpriteCanvas `export.json` (`spritecanvas-standard-v1`).

## Features

- **One-click `.tres` export**: Generates `[gd_resource type="SpriteFrames" format=3]` with `AtlasTexture` sub-resources.
- **Exact millisecond timing**: Sets animation `speed = 1000.0` so each frame's `duration` equals its duration in milliseconds (within 1 ms accuracy for uneven frame timings).
- **Foot-pivot alignment**: Computes a shared anchor `(px, py)` across all frames, sets `AtlasTexture.margin` for trimmed or varying-pivot frames, and writes `offset = Vector2(-px, -py)` for `AnimatedSprite2D` with `centered = false`.
- **Pixel-art preset**: Applies `TEXTURE_FILTER_NEAREST` (`texture_filter = 1`) on the generated companion `.tscn` scene.
- **Clear error handling**: Rejects malformed JSON, missing PNG files, negative or zero-size rects, and rotated atlas frames with specific messages.

## Requirements

- Godot 4.3 or newer (GDScript 2.0 typed APIs).
- Unrotated sprite sheet frames (Godot's `AtlasTexture` does not support rotated atlas regions).

## Installation

1. Copy `addons/spritecanvas_importer/` into your Godot project's `res://addons/` folder.
2. Open your project in Godot 4.3+.
3. Go to **Project > Project Settings > Plugins**.
4. Enable **SpriteCanvas SpriteFrames Importer**.
5. The **SpriteFrames Importer** dock appears in the upper-left dock slot.

## How to Use

1. In the **SpriteFrames Importer** dock, select your `.json` atlas file.
2. Leave **PNG Sheet** blank to auto-detect the image from `meta.image` or `atlas.file`, or pick a `.png` file manually.
3. Confirm the output `.tres` path (defaults to the JSON basename with `.tres`).
4. Keep **Pixel-art preset (`TEXTURE_FILTER_NEAREST`)** checked for crisp pixel art.
5. Keep **Also write AnimatedSprite2D `.tscn`** checked if you want a ready-to-instance scene with `centered = false` and `offset = Vector2(-px, -py)`.
6. Existing `.tres` and `.tscn` files are protected by default; check **Overwrite existing .tres / .tscn files** only when you intend to replace prior output.
7. Click **Import to SpriteFrames (.tres)**.

## Supported JSON Formats

| Format | Detection Rule | Timing Source | Pivot / Anchor Source |
|---|---|---|---|
| Phaser 3 JSON Hash | `frames` is a JSON object | `frame.duration` (ms) or `1000 / meta.fps` | `frame.pivot` or `meta.pivot_px` |
| TexturePacker / Aseprite Array | `frames` is a JSON array | `frame.duration` (ms) or `1000 / meta.fps` | `frame.pivot` or `meta.pivot_px` |
| SpriteCanvas `export.json` | `format == "spritecanvas-standard-v1"` | `frame.duration_ms` | `frame.pivot` + `source_size` + `trim_offset` |

## GDScript Usage

You can call the parser and writer directly from `@tool` scripts or editor utilities:

```gdscript
const AtlasParser := preload("res://addons/spritecanvas_importer/atlas_parser.gd")
const TresWriter := preload("res://addons/spritecanvas_importer/tres_writer.gd")

func import_sheet(json_path: String, out_tres: String) -> void:
	var parsed: Dictionary = AtlasParser.parse_file(json_path)
	if not parsed.get("ok", false):
		push_error(parsed.get("error", "Import failed"))
		return

	var tres_text: String = TresWriter.build_sprite_frames_tres(parsed, parsed["png_path"])
	var write_res: Dictionary = TresWriter.write_text_file(out_tres, tres_text, false) # pass true to overwrite
	if not write_res.get("ok", false):
		push_error(write_res.get("error", "Write failed"))
```

## Demo Project

Open `demo/project.godot` in Godot 4.3+ and press Play (`F5`). The demo loads a CC0 `pixel-knight-idle` sprite sheet (`2048x256`, 8 frames at 125 ms each) with `TEXTURE_FILTER_NEAREST` and `offset = Vector2(-128.0, -224.0)`.

## Links

- Generate Godot-ready sprite sheets: [SpriteCanvas Godot Sprite Sheet Generator](https://spritecanvas.com/godot-sprite-sheet-generator/?utm_source=github&utm_medium=godot_plugin&utm_campaign=w02-godot-importer)
- Download CC0 sample sprite sheets: [Free Sprite Sheets](https://spritecanvas.com/free-sprite-sheets/?utm_source=github&utm_medium=godot_plugin&utm_campaign=w02-godot-importer)
- Community and support: [SpriteCanvas Discord](https://discord.gg/SvbKDXsw4T)

## License

Released under the MIT License (Copyright 2026 SpriteCanvas); see [LICENSE](LICENSE) for full terms.
