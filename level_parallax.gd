extends Node2D
# Moves the background layers by hand so they always sit where the art was designed.
# (1, 1) = moves with the world. Smaller numbers = farther away = moves less.
# First number = sideways, second number = up/down.

const TILE := 2048.0

const LAYERS := {
	"Mountains": Vector2(0.1, 0.7),
	"Hills": Vector2(0.2, 0.78),
	"Forest": Vector2(0.35, 0.85),
	"Trees": Vector2(0.55, 0.9),
	"NearTrees": Vector2(0.78, 0.95),
	"FrontCover": Vector2(1.0, 1.0),
	"FrontLeaves": Vector2(1.35, 1.1),
}

func _ready() -> void:
	process_priority = 1000  # run after the camera has moved
	# Make a small window and a maximized window show the same picture (just bigger),
	# so the frog never suddenly looks huge. A wider window shows a bit more to the sides.
	var window := get_window()
	window.content_scale_size = Vector2i(1152, 648)
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND

func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var c := cam.get_screen_center_position()
	for layer_name in LAYERS:
		var node := get_node_or_null(layer_name) as Node2D
		if node == null:
			continue
		var s: Vector2 = LAYERS[layer_name]
		var off := c * (Vector2.ONE - s)
		# jump by whole picture-widths so the picture always sits around the camera
		off.x += TILE * round((c.x - off.x) / TILE)
		node.position = off
