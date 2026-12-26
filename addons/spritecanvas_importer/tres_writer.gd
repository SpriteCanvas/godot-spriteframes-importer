@tool
extends RefCounted

## Writes Godot 4 format=3 SpriteFrames (.tres) resources and optional
## AnimatedSprite2D companion scenes (.tscn) from normalized atlas data.

const SPEED_MS_PER_SEC: float = 1000.0


static func build_sprite_frames_tres(parsed: Dictionary, texture_res_path: String) -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("[gd_resource type=\"SpriteFrames\" format=3]")
	lines.append("")
	lines.append("[ext_resource type=\"Texture2D\" path=\"%s\" id=\"1_atlas\"]" % _escape_gd_string(texture_res_path))
	lines.append("")

	var animations: Array = parsed.get("animations", [])
	var sub_blocks: PackedStringArray = PackedStringArray()
	var anim_blocks: PackedStringArray = PackedStringArray()

	for anim_idx: int in range(animations.size()):
		var anim: Dictionary = animations[anim_idx]
		var anim_name: String = str(anim.get("name", "default"))
		var loop_flag: bool = bool(anim.get("loop", true))
		var frames: Array = anim.get("frames", [])
		var frame_entries: PackedStringArray = PackedStringArray()

		for idx: int in range(frames.size()):
			var f: Dictionary = frames[idx]
			var sub_id: String = "AtlasTexture_%d_%d" % [anim_idx, idx]
			var region: Rect2i = f.get("region", Rect2i())
			var margin: Rect2i = f.get("margin", Rect2i())
			var duration_ms: float = float(f.get("duration_ms", 100))

			var sub_lines: PackedStringArray = PackedStringArray()
			sub_lines.append("[sub_resource type=\"AtlasTexture\" id=\"%s\"]" % _escape_gd_string(sub_id))
			sub_lines.append("atlas = ExtResource(\"1_atlas\")")
			sub_lines.append("region = Rect2(%d, %d, %d, %d)" % [region.position.x, region.position.y, region.size.x, region.size.y])
			if margin.position.x != 0 or margin.position.y != 0 or margin.size.x != 0 or margin.size.y != 0:
				sub_lines.append("margin = Rect2(%d, %d, %d, %d)" % [margin.position.x, margin.position.y, margin.size.x, margin.size.y])
			sub_blocks.append("\n".join(sub_lines))

			frame_entries.append("{\n\"duration\": %s,\n\"texture\": SubResource(\"%s\")\n}" % [_format_float(duration_ms), _escape_gd_string(sub_id)])

		var loop_str: String = "true" if loop_flag else "false"
		anim_blocks.append("{\n\"frames\": [%s],\n\"loop\": %s,\n\"name\": &\"%s\",\n\"speed\": %s\n}" % [
			", ".join(frame_entries),
			loop_str,
			_escape_gd_string(anim_name),
			_format_float(SPEED_MS_PER_SEC)
		])

	lines.append("\n\n".join(sub_blocks))
	lines.append("")
	lines.append("[resource]")
	lines.append("animations = [%s]" % ", ".join(anim_blocks))
	lines.append("")
	return "\n".join(lines)


static func build_animated_sprite_tscn(tres_res_path: String, parsed: Dictionary, nearest_filter: bool = true) -> String:
	var animations: Array = parsed.get("animations", [])
	var first_name: String = "default"
	if not animations.is_empty():
		var first_anim: Dictionary = animations[0]
		first_name = str(first_anim.get("name", "default"))

	var offset: Vector2 = parsed.get("offset", Vector2.ZERO)
	var filter_code: int = 1 if nearest_filter else 2

	var lines: PackedStringArray = PackedStringArray()
	lines.append("[gd_scene format=3]")
	lines.append("")
	lines.append("[ext_resource type=\"SpriteFrames\" path=\"%s\" id=\"1_frames\"]" % _escape_gd_string(tres_res_path))
	lines.append("")
	lines.append("[node name=\"AnimatedSprite2D\" type=\"AnimatedSprite2D\"]")
	lines.append("texture_filter = %d" % filter_code)
	lines.append("sprite_frames = ExtResource(\"1_frames\")")
	lines.append("animation = &\"%s\"" % _escape_gd_string(first_name))
	lines.append("autoplay = \"%s\"" % _escape_gd_string(first_name))
	lines.append("centered = false")
	lines.append("offset = Vector2(%s, %s)" % [_format_float(offset.x), _format_float(offset.y)])
	lines.append("")
	return "\n".join(lines)


static func write_text_file(target_path: String, content: String, allow_overwrite: bool = false) -> Dictionary:
	if not allow_overwrite and FileAccess.file_exists(target_path):
		return {"ok": false, "error": "File already exists (overwrite disabled): %s" % target_path}
	var file := FileAccess.open(target_path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "Failed to open file for writing: %s (err %d)" % [target_path, FileAccess.get_open_error()]}
	file.store_string(content)
	file.close()
	return {"ok": true, "path": target_path}


static func _format_float(value: float) -> String:
	if is_equal_approx(value, round(value)):
		return "%d.0" % roundi(value)
	return String.num(value)


static func _escape_gd_string(value: String) -> String:
	return value.replace("\\", "\\\\").replace("\"", "\\\"")
