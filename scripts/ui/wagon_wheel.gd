class_name WagonWheel
extends Control
## Wagon wheel drawn with _draw(): boundary circle, pitch, shot lines.
## Angle convention: 0 = straight (up), 90 = off side (right), 270 = leg side.

var shots: Array = []  # {angle, runs}

func set_shots(s: Array) -> void:
	shots = s
	queue_redraw()

func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.46
	draw_circle(c, r, Color(0.05, 0.35, 0.16))
	draw_arc(c, r, 0, TAU, 64, Color.WHITE, 3.0)
	draw_arc(c, r * 0.55, 0, TAU, 48, Color(1, 1, 1, 0.45), 2.0)
	draw_rect(Rect2(c - Vector2(r * 0.07, r * 0.42), Vector2(r * 0.14, r * 0.84)),
		Color(0.85, 0.72, 0.47))
	var font := get_theme_default_font()
	draw_string(font, c + Vector2(-r * 0.12, -r - 6), "STRAIGHT",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
	draw_string(font, c + Vector2(r * 0.62, r + 20), "OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
	draw_string(font, c + Vector2(-r * 0.95, r + 20), "LEG", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
	for s in shots:
		var runs := int(s.runs)
		if runs == 0:
			continue
		var a := deg_to_rad(float(s.angle) - 90.0)
		var frac := clampf(0.3 + float(runs) * 0.13, 0.3, 1.0)
		var col := Color(1, 0.85, 0.2) if runs >= 4 else Color(0.6, 0.9, 1)
		var end := c + Vector2(cos(a), sin(a)) * r * frac
		draw_line(c, end, col, 3.0 if runs >= 4 else 2.0)
		draw_circle(end, 5.0, col)
	if shots.is_empty():
		draw_string(font, c + Vector2(-70, 6), "No scoring shots yet",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
