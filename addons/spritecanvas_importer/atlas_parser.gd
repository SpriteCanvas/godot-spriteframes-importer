@tool
extends RefCounted

## Parses Phaser 3 JSON Hash, TexturePacker/Aseprite JSON Array, and
## SpriteCanvas export.json (spritecanvas-standard-v1) into a normalized
## animation dictionary ready for Godot 4 SpriteFrames (.tres) generation.

const DEFAULT_DURATION_MS: int = 100
const DEFAULT_PIVOT_X: float = 0.5
const DEFAULT_PIVOT_Y: float = 1.0


static func parse_file(json_path: String, png_path: String = "", default_anim_name: String = "", loop_override: int = -1) -> Dictionary:
	if json_path.strip_edges().is_empty():
		return _fail("JSON atlas path is empty.")
	if not FileAccess.file_exists(json_path):
		return _fail("JSON atlas file not found: %s" % json_path)

	var raw_text: String = FileAccess.get_file_as_string(json_path)
	if raw_text.strip_edges().is_empty():
		return _fail("JSON atlas file is empty: %s" % json_path)

	var resolved_png: String = png_path.strip_edges()
	var parsed_result: Dictionary = parse_json_string(raw_text, json_path, resolved_png, default_anim_name, loop_override)
	if not parsed_result.get("ok", false):
		return parsed_result

	var final_png: String = str(parsed_result.get("png_path", ""))
	if final_png.is_empty():
		return _fail("Could not determine PNG texture path from JSON metadata or input field.")
	if not FileAccess.file_exists(final_png):
		return _fail("Sprite sheet PNG file not found: %s" % final_png)

	return parsed_result


static func parse_json_string(raw_text: String, json_path: String = "", png_path: String = "", default_anim_name: String = "", loop_override: int = -1) -> Dictionary:
	var json := JSON.new()
	var err: Error = json.parse(raw_text)
	if err != OK:
		return _fail("Malformed JSON at line %d: %s" % [json.get_error_line(), json.get_error_message()])

	var root_variant: Variant = json.data
	if typeof(root_variant) != TYPE_DICTIONARY:
		return _fail("Atlas root must be a JSON object.")

	var root: Dictionary = root_variant
	var detected_format: String = _detect_schema(root)
	if detected_format.is_empty():
		return _fail("Unrecognized JSON atlas schema. Expected Phaser 3 JSON Hash, TexturePacker/Aseprite JSON Array, or SpriteCanvas export.json.")

	var resolved_png: String = _resolve_png_path(root, json_path, png_path)
	var fallback_name: String = _sanitize_anim_name(default_anim_name)
	if fallback_name.is_empty():
		fallback_name = _derive_anim_name(root, json_path)

	var animations: Array = []
	var parse_error: String = ""

	if detected_format == "spritecanvas":
		var res: Dictionary = _parse_spritecanvas(root, fallback_name, loop_override)
		if not res.get("ok", false):
			return res
		animations = res.get("animations", [])
	elif detected_format == "phaser_hash":
		var res: Dictionary = _parse_phaser_hash(root, fallback_name, loop_override)
		if not res.get("ok", false):
			return res
		animations = res.get("animations", [])
	elif detected_format == "array":
		var res: Dictionary = _parse_json_array(root, fallback_name, loop_override)
		if not res.get("ok", false):
			return res
		animations = res.get("animations", [])
	else:
		parse_error = "Unsupported schema: %s" % detected_format
		return _fail(parse_error)

	if animations.is_empty():
		return _fail("No valid animations or frames found in atlas.")

	var layout: Dictionary = _compute_shared_anchor_and_margins(animations)
	return {
		"ok": true,
		"schema": detected_format,
		"png_path": resolved_png,
		"anchor": layout.get("anchor", Vector2.ZERO),
		"offset": layout.get("offset", Vector2.ZERO),
		"canvas_size": layout.get("canvas_size", Vector2i.ZERO),
		"animations": layout.get("animations", [])
	}


static func _detect_schema(root: Dictionary) -> String:
	if str(root.get("format", "")) == "spritecanvas-standard-v1" and typeof(root.get("frames")) == TYPE_ARRAY:
		return "spritecanvas"
	var frames_val: Variant = root.get("frames")
	if typeof(frames_val) == TYPE_DICTIONARY:
		return "phaser_hash"
	if typeof(frames_val) == TYPE_ARRAY:
		return "array"
	return ""


static func _resolve_png_path(root: Dictionary, json_path: String, explicit_png: String) -> String:
	var trimmed: String = explicit_png.strip_edges()
	if not trimmed.is_empty():
		return trimmed

	var base_dir: String = json_path.get_base_dir()
	var meta_val: Variant = root.get("meta")
	if typeof(meta_val) == TYPE_DICTIONARY:
		var meta: Dictionary = meta_val
		var img_name: String = str(meta.get("image", "")).strip_edges()
		if not img_name.is_empty():
			return _join_path(base_dir, img_name)

	var atlas_val: Variant = root.get("atlas")
	if typeof(atlas_val) == TYPE_DICTIONARY:
		var atlas: Dictionary = atlas_val
		var file_name: String = str(atlas.get("file", "")).strip_edges()
		if not file_name.is_empty():
			return _join_path(base_dir, file_name)

	if not json_path.is_empty():
		return json_path.get_basename() + ".png"
	return ""


static func _parse_spritecanvas(root: Dictionary, fallback_name: String, loop_override: int) -> Dictionary:
	var raw_frames: Array = root.get("frames", [])
	if raw_frames.is_empty():
		return _fail("SpriteCanvas export.json contains zero frames.")

	var parsed_frames: Array = []
	for i: int in range(raw_frames.size()):
		var item_v: Variant = raw_frames[i]
		if typeof(item_v) != TYPE_DICTIONARY:
			return _fail("Frame %d is not a JSON object." % i)
		var item: Dictionary = item_v
		if bool(item.get("rotated", false)):
			return _fail("Frame %d is rotated; Godot AtlasTexture requires unrotated frames." % i)

		var rect_v: Variant = item.get("rect")
		if typeof(rect_v) != TYPE_DICTIONARY:
			return _fail("Frame %d is missing 'rect' object." % i)
		var rect_d: Dictionary = rect_v
		var rx: int = int(rect_d.get("x", -1))
		var ry: int = int(rect_d.get("y", -1))
		var rw: int = int(rect_d.get("width", 0))
		var rh: int = int(rect_d.get("height", 0))
		if rx < 0 or ry < 0 or rw <= 0 or rh <= 0:
			return _fail("Frame %d has invalid rect (%d, %d, %d, %d)." % [i, rx, ry, rw, rh])

		var src_d: Dictionary = item.get("source_size", {}) if typeof(item.get("source_size")) == TYPE_DICTIONARY else {}
		var sw: int = int(src_d.get("width", rw))
		var sh: int = int(src_d.get("height", rh))
		if sw <= 0 or sh <= 0:
			sw = rw
			sh = rh

		var trim_d: Dictionary = item.get("trim_offset", {}) if typeof(item.get("trim_offset")) == TYPE_DICTIONARY else {}
		var tx: int = maxi(0, int(trim_d.get("x", 0)))
		var ty: int = maxi(0, int(trim_d.get("y", 0)))

		var pivot_d: Dictionary = item.get("pivot", {}) if typeof(item.get("pivot")) == TYPE_DICTIONARY else {}
		var px: float = float(pivot_d.get("x", DEFAULT_PIVOT_X))
		var py: float = float(pivot_d.get("y", DEFAULT_PIVOT_Y))
		var duration_ms: int = maxi(1, int(item.get("duration_ms", DEFAULT_DURATION_MS)))

		parsed_frames.append({
			"name": str(item.get("frame_id", "frame_%d" % i)),
			"region": Rect2i(rx, ry, rw, rh),
			"source_size": Vector2i(sw, sh),
			"trim_offset": Vector2i(tx, ty),
			"pivot": Vector2(px, py),
			"duration_ms": duration_ms
		})

	var loop_flag: bool = true if loop_override < 0 else (loop_override == 1)
	return {
		"ok": true,
		"animations": [{
			"name": fallback_name,
			"loop": loop_flag,
			"frames": parsed_frames
		}]
	}


static func _parse_phaser_hash(root: Dictionary, fallback_name: String, loop_override: int) -> Dictionary:
	var frames_dict: Dictionary = root.get("frames", {})
	if frames_dict.is_empty():
		return _fail("Phaser 3 JSON Hash 'frames' dictionary is empty.")

	var meta: Dictionary = root.get("meta", {}) if typeof(root.get("meta")) == TYPE_DICTIONARY else {}
	var default_ms: int = _default_duration_from_meta(meta)
	var default_loop: bool = bool(meta.get("loop", true)) if loop_override < 0 else (loop_override == 1)
	var meta_pivot: Vector2 = _pivot_from_meta(meta)
	var meta_pivot_px: Variant = _pivot_px_fallback(meta)

	var by_key: Dictionary = {}
	var ordered_keys: Array = frames_dict.keys()
	ordered_keys.sort()

	for key_v: Variant in ordered_keys:
		var key: String = str(key_v)
		var entry_v: Variant = frames_dict[key_v]
		if typeof(entry_v) != TYPE_DICTIONARY:
			return _fail("Frame '%s' is not a JSON object." % key)
		var parsed: Dictionary = _parse_tp_frame_entry(key, entry_v, default_ms, meta_pivot, meta_pivot_px)
		if not parsed.get("ok", false):
			return parsed
		by_key[key] = parsed.get("frame")

	var animations: Array = []
	var used_names: Dictionary = {}
	var anims_v: Variant = root.get("animations")
	if typeof(anims_v) == TYPE_DICTIONARY and not (anims_v as Dictionary).is_empty():
		var anims_dict: Dictionary = anims_v
		for anim_key_v: Variant in anims_dict.keys():
			var anim_name: String = _dedupe_anim_name(str(anim_key_v), fallback_name, used_names)
			var seq_v: Variant = anims_dict[anim_key_v]
			if typeof(seq_v) != TYPE_ARRAY:
				return _fail("Animation '%s' must be an array of frame keys." % str(anim_key_v))
			var seq: Array = seq_v
			var seq_frames: Array = []
			for fk_v: Variant in seq:
				var fk: String = str(fk_v)
				if not by_key.has(fk):
					return _fail("Animation '%s' references missing frame '%s'." % [anim_name, fk])
				seq_frames.append(by_key[fk])
			if not seq_frames.is_empty():
				animations.append({
					"name": anim_name,
					"loop": default_loop,
					"frames": seq_frames
				})
	else:
		var all_frames: Array = []
		for key_v: Variant in ordered_keys:
			all_frames.append(by_key[str(key_v)])
		animations.append({
			"name": fallback_name,
			"loop": default_loop,
			"frames": all_frames
		})

	return {"ok": true, "animations": animations}


static func _parse_json_array(root: Dictionary, fallback_name: String, loop_override: int) -> Dictionary:
	var frames_arr: Array = root.get("frames", [])
	if frames_arr.is_empty():
		return _fail("JSON Array 'frames' list is empty.")

	var meta: Dictionary = root.get("meta", {}) if typeof(root.get("meta")) == TYPE_DICTIONARY else {}
	var default_ms: int = _default_duration_from_meta(meta)
	var default_loop: bool = bool(meta.get("loop", true)) if loop_override < 0 else (loop_override == 1)
	var meta_pivot: Vector2 = _pivot_from_meta(meta)
	var meta_pivot_px: Variant = _pivot_px_fallback(meta)

	var parsed_list: Array = []
	for i: int in range(frames_arr.size()):
		var entry_v: Variant = frames_arr[i]
		if typeof(entry_v) != TYPE_DICTIONARY:
			return _fail("Frame %d is not a JSON object." % i)
		var entry: Dictionary = entry_v
		var fname: String = str(entry.get("filename", entry.get("name", "frame_%d" % i)))
		var parsed: Dictionary = _parse_tp_frame_entry(fname, entry, default_ms, meta_pivot, meta_pivot_px)
		if not parsed.get("ok", false):
			return parsed
		parsed_list.append(parsed.get("frame"))

	var animations: Array = []
	var used_names: Dictionary = {}
	var tags_v: Variant = meta.get("frameTags")
	if typeof(tags_v) == TYPE_ARRAY and not (tags_v as Array).is_empty():
		var tags: Array = tags_v
		for tag_v: Variant in tags:
			if typeof(tag_v) != TYPE_DICTIONARY:
				continue
			var tag: Dictionary = tag_v
			var tag_name: String = _dedupe_anim_name(str(tag.get("name", fallback_name)), fallback_name, used_names)
			var from_idx: int = clampi(int(tag.get("from", 0)), 0, parsed_list.size() - 1)
			var to_idx: int = clampi(int(tag.get("to", parsed_list.size() - 1)), from_idx, parsed_list.size() - 1)
			var tag_frames: Array = []
			for idx: int in range(from_idx, to_idx + 1):
				tag_frames.append(parsed_list[idx])
			if not tag_frames.is_empty():
				animations.append({
					"name": tag_name,
					"loop": default_loop,
					"frames": tag_frames
				})

	if animations.is_empty():
		animations.append({
			"name": fallback_name,
			"loop": default_loop,
			"frames": parsed_list
		})

	return {"ok": true, "animations": animations}


static func _dedupe_anim_name(raw_name: String, fallback_name: String, used_names: Dictionary) -> String:
	var base_name: String = _sanitize_anim_name(raw_name)
	if base_name.is_empty():
		base_name = fallback_name
	var candidate: String = base_name
	var suffix: int = 2
	while used_names.has(candidate):
		candidate = "%s_%d" % [base_name, suffix]
		suffix += 1
	used_names[candidate] = true
	return candidate


static func _parse_tp_frame_entry(frame_name: String, entry: Dictionary, default_ms: int, meta_pivot: Vector2, meta_pivot_px: Variant = null) -> Dictionary:
	if bool(entry.get("rotated", false)):
		return _fail("Frame '%s' is rotated; Godot AtlasTexture requires unrotated frames." % frame_name)

	var frame_v: Variant = entry.get("frame")
	if typeof(frame_v) != TYPE_DICTIONARY:
		return _fail("Frame '%s' is missing 'frame' rect object." % frame_name)
	var f_rect: Dictionary = frame_v
	var rx: int = int(f_rect.get("x", -1))
	var ry: int = int(f_rect.get("y", -1))
	var rw: int = int(f_rect.get("w", f_rect.get("width", 0)))
	var rh: int = int(f_rect.get("h", f_rect.get("height", 0)))
	if rx < 0 or ry < 0 or rw <= 0 or rh <= 0:
		return _fail("Frame '%s' has invalid frame rect (%d, %d, %d, %d)." % [frame_name, rx, ry, rw, rh])

	var src_d: Dictionary = entry.get("sourceSize", {}) if typeof(entry.get("sourceSize")) == TYPE_DICTIONARY else {}
	var sw: int = int(src_d.get("w", src_d.get("width", rw)))
	var sh: int = int(src_d.get("h", src_d.get("height", rh)))
	if sw <= 0 or sh <= 0:
		sw = rw
		sh = rh

	var sss_d: Dictionary = entry.get("spriteSourceSize", {}) if typeof(entry.get("spriteSourceSize")) == TYPE_DICTIONARY else {}
	var tx: int = maxi(0, int(sss_d.get("x", 0)))
	var ty: int = maxi(0, int(sss_d.get("y", 0)))

	var px: float = meta_pivot.x
	var py: float = meta_pivot.y
	var pivot_v: Variant = entry.get("pivot")
	if typeof(pivot_v) == TYPE_DICTIONARY:
		var pivot_d: Dictionary = pivot_v
		px = float(pivot_d.get("x", px))
		py = float(pivot_d.get("y", py))
	elif typeof(meta_pivot_px) == TYPE_VECTOR2:
		var abs_p: Vector2 = meta_pivot_px
		px = abs_p.x / float(sw)
		py = abs_p.y / float(sh)

	var duration_ms: int = maxi(1, int(entry.get("duration", entry.get("duration_ms", default_ms))))
	return {
		"ok": true,
		"frame": {
			"name": frame_name,
			"region": Rect2i(rx, ry, rw, rh),
			"source_size": Vector2i(sw, sh),
			"trim_offset": Vector2i(tx, ty),
			"pivot": Vector2(px, py),
			"duration_ms": duration_ms
		}
	}


static func _compute_shared_anchor_and_margins(animations: Array) -> Dictionary:
	var max_rel_x: float = 0.0
	var max_rel_y: float = 0.0

	for anim_v: Variant in animations:
		var anim: Dictionary = anim_v
		var frames: Array = anim.get("frames", [])
		for frame_v: Variant in frames:
			var f: Dictionary = frame_v
			var pivot: Vector2 = f.get("pivot", Vector2(DEFAULT_PIVOT_X, DEFAULT_PIVOT_Y))
			var src_size: Vector2i = f.get("source_size", Vector2i.ZERO)
			var trim_off: Vector2i = f.get("trim_offset", Vector2i.ZERO)
			var rel_x: float = pivot.x * float(src_size.x) - float(trim_off.x)
			var rel_y: float = pivot.y * float(src_size.y) - float(trim_off.y)
			if rel_x > max_rel_x:
				max_rel_x = rel_x
			if rel_y > max_rel_y:
				max_rel_y = rel_y

	var anchor_x: float = float(ceili(max_rel_x))
	var anchor_y: float = float(ceili(max_rel_y))
	var canvas_w: int = 1
	var canvas_h: int = 1

	var intermediate_anims: Array = []
	for anim_v: Variant in animations:
		var anim: Dictionary = anim_v
		var frames: Array = anim.get("frames", [])
		var out_frames: Array = []
		for frame_v: Variant in frames:
			var f: Dictionary = frame_v
			var region: Rect2i = f.get("region", Rect2i())
			var pivot: Vector2 = f.get("pivot", Vector2(DEFAULT_PIVOT_X, DEFAULT_PIVOT_Y))
			var src_size: Vector2i = f.get("source_size", Vector2i(region.size.x, region.size.y))
			var trim_off: Vector2i = f.get("trim_offset", Vector2i.ZERO)
			var rel_x: float = pivot.x * float(src_size.x) - float(trim_off.x)
			var rel_y: float = pivot.y * float(src_size.y) - float(trim_off.y)
			var mx: int = roundi(anchor_x - rel_x)
			var my: int = roundi(anchor_y - rel_y)
			if mx + region.size.x > canvas_w:
				canvas_w = mx + region.size.x
			if my + region.size.y > canvas_h:
				canvas_h = my + region.size.y
			var copy_f: Dictionary = f.duplicate()
			copy_f["margin_pos"] = Vector2i(mx, my)
			out_frames.append(copy_f)
		intermediate_anims.append({
			"name": anim.get("name", "default"),
			"loop": bool(anim.get("loop", true)),
			"frames": out_frames
		})

	for anim_v: Variant in intermediate_anims:
		var anim: Dictionary = anim_v
		var frames: Array = anim.get("frames", [])
		for frame_v: Variant in frames:
			var f: Dictionary = frame_v
			var region: Rect2i = f.get("region", Rect2i())
			var mpos: Vector2i = f.get("margin_pos", Vector2i.ZERO)
			f["margin"] = Rect2i(
				mpos.x,
				mpos.y,
				maxi(0, canvas_w - region.size.x),
				maxi(0, canvas_h - region.size.y)
			)

	return {
		"anchor": Vector2(anchor_x, anchor_y),
		"offset": Vector2(-anchor_x, -anchor_y),
		"canvas_size": Vector2i(canvas_w, canvas_h),
		"animations": intermediate_anims
	}


static func _default_duration_from_meta(meta: Dictionary) -> int:
	var fps_val: float = float(meta.get("fps", 0.0))
	if fps_val > 0.0:
		return maxi(1, roundi(1000.0 / fps_val))
	return DEFAULT_DURATION_MS


static func _pivot_from_meta(meta: Dictionary) -> Vector2:
	var cell_d: Dictionary = meta.get("cell", {}) if typeof(meta.get("cell")) == TYPE_DICTIONARY else {}
	var cw: float = float(cell_d.get("w", 0))
	var ch: float = float(cell_d.get("h", 0))
	var pivot_px_v: Variant = meta.get("pivot_px")
	if typeof(pivot_px_v) == TYPE_ARRAY and (pivot_px_v as Array).size() >= 2 and cw > 0.0 and ch > 0.0:
		var arr: Array = pivot_px_v
		return Vector2(float(arr[0]) / cw, float(arr[1]) / ch)
	return Vector2(DEFAULT_PIVOT_X, DEFAULT_PIVOT_Y)


static func _pivot_px_fallback(meta: Dictionary) -> Variant:
	var cell_v: Variant = meta.get("cell")
	if typeof(cell_v) == TYPE_DICTIONARY:
		return null
	var pivot_px_v: Variant = meta.get("pivot_px")
	if typeof(pivot_px_v) == TYPE_ARRAY and (pivot_px_v as Array).size() >= 2:
		var arr: Array = pivot_px_v
		return Vector2(float(arr[0]), float(arr[1]))
	return null


static func _derive_anim_name(root: Dictionary, json_path: String) -> String:
	var source_v: Variant = root.get("source")
	if typeof(source_v) == TYPE_DICTIONARY:
		var source: Dictionary = source_v
		var action_id: String = str(source.get("action_id", "")).strip_edges()
		var direction: String = str(source.get("direction", "")).strip_edges()
		if not action_id.is_empty():
			var combined: String = action_id if direction.is_empty() else "%s_%s" % [action_id, direction.to_lower()]
			var clean: String = _sanitize_anim_name(combined)
			if not clean.is_empty():
				return clean

	if not json_path.is_empty():
		var base_name: String = _sanitize_anim_name(json_path.get_file().get_basename())
		if not base_name.is_empty() and base_name != "export":
			return base_name
	return "default"


static func _sanitize_anim_name(raw: String) -> String:
	var trimmed: String = raw.strip_edges()
	var out: String = ""
	for i: int in range(trimmed.length()):
		var ch: String = trimmed[i]
		var code: int = ch.unicode_at(0)
		var is_alnum: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122)
		if is_alnum or ch == "_" or ch == "-":
			out += ch
		elif ch == " " or ch == ".":
			out += "_"
	return out


static func _join_path(base_dir: String, file_name: String) -> String:
	if base_dir.is_empty():
		return file_name
	if base_dir.ends_with("/"):
		return base_dir + file_name
	return base_dir + "/" + file_name


static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}
