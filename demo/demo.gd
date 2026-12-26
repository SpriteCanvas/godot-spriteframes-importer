extends Node2D

@onready var _info_label: Label = $InfoLabel


func _ready() -> void:
	var json_path := "res://assets/pixel-knight-idle.json"
	var png_path := "res://assets/pixel-knight-idle.png"

	var raw_text: String = FileAccess.get_file_as_string(json_path)
	var json := JSON.new()
	if json.parse(raw_text) != OK:
		_info_label.text = "Failed to parse %s" % json_path
		return

	var root: Dictionary = json.data
	var tex: Texture2D = load(png_path)
	if tex == null:
		_info_label.text = "Failed to load %s" % png_path
		return

	var sprite_frames := SpriteFrames.new()
	if sprite_frames.has_animation(&"default"):
		sprite_frames.remove_animation(&"default")

	var anim_name := &"pixel-knight-idle"
	sprite_frames.add_animation(anim_name)
	sprite_frames.set_animation_loop(anim_name, true)
	sprite_frames.set_animation_speed(anim_name, 1000.0)

	var frames_dict: Dictionary = root.get("frames", {})
	var anims_dict: Dictionary = root.get("animations", {})
	var frame_keys: Array = anims_dict.get("pixel-knight-idle", frames_dict.keys())
	var pivot_x: float = 0.5
	var pivot_y: float = 0.875
	var src_w: float = 256.0
	var src_h: float = 256.0

	for key_v: Variant in frame_keys:
		var entry: Dictionary = frames_dict[str(key_v)]
		var rect_d: Dictionary = entry["frame"]
		var src_d: Dictionary = entry.get("sourceSize", {"w": 256, "h": 256})
		var pivot_d: Dictionary = entry.get("pivot", {"x": 0.5, "y": 0.875})
		src_w = float(src_d.get("w", 256))
		src_h = float(src_d.get("h", 256))
		pivot_x = float(pivot_d.get("x", 0.5))
		pivot_y = float(pivot_d.get("y", 0.875))

		var atlas_tex := AtlasTexture.new()
		atlas_tex.atlas = tex
		atlas_tex.region = Rect2(float(rect_d["x"]), float(rect_d["y"]), float(rect_d["w"]), float(rect_d["h"]))
		sprite_frames.add_frame(anim_name, atlas_tex, float(entry.get("duration", 125)))

	var px: float = float(ceili(pivot_x * src_w))
	var py: float = float(ceili(pivot_y * src_h))

	var anim_sprite := AnimatedSprite2D.new()
	anim_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	anim_sprite.centered = false
	anim_sprite.offset = Vector2(-px, -py)
	anim_sprite.sprite_frames = sprite_frames
	anim_sprite.position = Vector2(320, 290)
	add_child(anim_sprite)
	anim_sprite.play(anim_name)

	_info_label.text = "Loaded %s | %d frames | speed=1000.0 (ms) | offset=(%.1f, %.1f)" % [
		String(anim_name),
		frame_keys.size(),
		anim_sprite.offset.x,
		anim_sprite.offset.y
	]
