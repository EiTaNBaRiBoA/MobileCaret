# The visual part of the floating toolbar: a rounded bar of text buttons.
# It only draws and lays out; clicks are hit-tested by the toolbar (see caret_toolbar), because a
# GUI press on a non-text control would make the text control lose focus and its selection.
class_name caret_toolbar_panel extends Control

# Entries: { "id": StringName, "text": String, "rect": Rect2 } with rects in this control's space.
# Custom entries may also have "font" (a Font for the label) and "icon"
# Texture2D drawn before the text, or alone when the text is empty).
var items: Array[Dictionary] = []
# Index of the item currently held down, or -1.
var pressed_index: int = -1:
	set(value):
		if pressed_index != value:
			pressed_index = value
			queue_redraw()

var background_color: Color = Color(0.13, 0.14, 0.17, 0.97):
	set(value):
		if background_color != value:
			background_color = value
			queue_redraw()
var text_color: Color = Color(1.0, 1.0, 1.0):
	set(value):
		if text_color != value:
			text_color = value
			queue_redraw()
var pressed_color: Color = Color(1.0, 1.0, 1.0, 0.18):
	set(value):
		if pressed_color != value:
			pressed_color = value
			queue_redraw()
var separator_color: Color = Color(1.0, 1.0, 1.0, 0.18)
# Height of the bar (of one row) and font size, in logical pixels.
var bar_height: float = 40.0
var font_size: int = 16
# The widest the bar may be (0: no limit). Buttons that do not fit in one row go into a grid: rows
# of cells of one width, at full size. Shrinking the bar instead made a long submenu (Insert,
# Symbols) too small to tap on a phone.
var max_width: float = 0.0
# Rows the buttons take (1: one row).
var rows: int = 1


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE


# Replaces the buttons and lays them out left to right.
func set_items(entries: Array[Dictionary]) -> void:
	items = entries
	pressed_index = -1
	relayout()

func relayout() -> void:
	var widths: Array[float] = []
	var total: float = 0.0
	for item: Dictionary in items:
		var width: float = button_width(item)
		widths.append(width)
		total += width
	var bar_size: Vector2 = Vector2(total, bar_height)
	rows = 1
	if max_width > 0.0 and total > max_width and items.size() > 1:
		# A grid (see grid()).
		var layout: Dictionary = grid(items, max_width)
		var cell: float = layout["cell"]
		var spans: Array[int] = layout["spans"]
		var places: Array[Vector2i] = layout["places"]
		rows = layout["rows"]
		for i: int in items.size():
			items[i]["rect"] = Rect2(places[i].x * cell, places[i].y * bar_height, spans[i] * cell, bar_height)
		bar_size = Vector2(int(layout["columns"]) * cell, rows * bar_height)
	else:
		var x: float = 0.0
		for i: int in items.size():
			items[i]["rect"] = Rect2(x, 0.0, widths[i], bar_height)
			x += widths[i]
	# The minimum size goes first: a Control's size can't be set below its current minimum.
	custom_minimum_size = bar_size
	size = bar_size
	queue_redraw()

# How these buttons lie in a grid at most `width` wide: cells of one width, as many across as fit,
# a button wider than a cell spanning as many cells as it needs, the rows filled evenly (24 buttons
# in 5 columns would leave 4 in the last row; 5 rows of 5 and 4 keep them even). The cell is as
# wide as most buttons need (the widest of the narrower half): when it was as wide as the widest
# button, one long word ("Functions" among √ and log) made every cell that wide, and a menu of
# ten took three rows. Returns cell (width), columns, rows, spans (cells per button) and places
# (column and row of each button).
func grid(entries: Array[Dictionary], width: float) -> Dictionary:
	var widths: Array[float] = []
	for entry: Dictionary in entries:
		widths.append(cell_width(entry))
	var sorted: Array[float] = widths.duplicate()
	sorted.sort()
	var cell: float = sorted[floori((sorted.size() - 1) * 0.5)] if not sorted.is_empty() else 1.0
	cell = maxf(cell, 1.0)
	var most: int = maxi(1, int(width / cell))
	var spans: Array[int] = []
	for w: float in widths:
		spans.append(clampi(ceili(w / cell - 0.001), 1, most))
	var best: Dictionary = _place_cells(spans, most)
	# Fewer columns while the rows stay as many: the rows come out even.
	for columns: int in range(most - 1, 0, -1):
		var fewer: Dictionary = _place_cells(spans, columns)
		if fewer.is_empty() or int(fewer["rows"]) > int(best["rows"]):
			break
		best = fewer
	best["cell"] = cell
	best["spans"] = spans
	return best

# Places cells of these spans left to right in rows of `columns`; empty when one does not fit.
func _place_cells(spans: Array[int], columns: int) -> Dictionary:
	var places: Array[Vector2i] = []
	var column: int = 0
	var row: int = 0
	for span: int in spans:
		if span > columns:
			return {}
		if column + span > columns:
			column = 0
			row += 1
		places.append(Vector2i(column, row))
		column += span
	return {"columns": columns, "rows": row + 1, "places": places}

# The width a button takes in one row: its text (and icon) and its padding.
func button_width(item: Dictionary) -> float:
	return _content_width(item) + bar_height * 0.9

# The width of a cell of a grid holding this button: less padding than in a row (the cells are as
# wide as the widest button, so the narrow ones have room around them anyway).
func cell_width(item: Dictionary) -> float:
	return _content_width(item) + bar_height * 0.3

func _content_width(item: Dictionary) -> float:
	var text_width: float = _font_of(item).get_string_size(item["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, TextServer.JUSTIFICATION_NONE, label_direction(item["text"])).x
	var icon: Texture2D = item.get("icon") as Texture2D
	if icon != null:
		text_width += _icon_size(icon).x + (font_size * 0.3 if item["text"] != "" else 0.0)
	return text_width

# The direction a label is drawn in: left to right when it has no Hebrew or Arabic letter. Godot's
# automatic direction falls back to the app's (right to left in a Hebrew app) for a label with no
# letter, and mirrored "›" into "‹".
func label_direction(text: String) -> TextServer.Direction:
	for i: int in text.length():
		var c: int = text.unicode_at(i)
		if (c >= 0x0590 and c <= 0x08FF) or (c >= 0xFB1D and c <= 0xFDFF) or (c >= 0xFE70 and c <= 0xFEFF):
			return TextServer.DIRECTION_AUTO
	return TextServer.DIRECTION_LTR

func _font_of(item: Dictionary) -> Font:
	var custom: Font = item.get("font") as Font
	return custom if custom != null else get_theme_default_font()

# An icon is drawn at the height of the text (scaled, keeping its aspect).
func _icon_size(icon: Texture2D) -> Vector2:
	var height: float = font_size * 1.2
	return Vector2(height * icon.get_width() / maxf(1.0, float(icon.get_height())), height)

# Index of the item at a point in this control's space, or -1.
func item_at(local_point: Vector2) -> int:
	for i: int in items.size():
		if (items[i]["rect"] as Rect2).has_point(local_point):
			return i
	return -1


func _draw() -> void:
	if items.is_empty():
		return
	var radius: int = int(bar_height * 0.32)
	var background: StyleBoxFlat = StyleBoxFlat.new()
	background.bg_color = background_color
	background.set_corner_radius_all(radius)
	background.shadow_color = Color(0.0, 0.0, 0.0, 0.3)
	background.shadow_size = int(bar_height * 0.12)
	draw_style_box(background, Rect2(Vector2.ZERO, size))

	for i: int in items.size():
		var font: Font = _font_of(items[i])
		var rect: Rect2 = items[i]["rect"]
		if i == pressed_index:
			var highlight: StyleBoxFlat = StyleBoxFlat.new()
			highlight.bg_color = pressed_color
			highlight.set_corner_radius_all(radius)
			draw_style_box(highlight, rect.grow(-1.0))
		elif rect.position.x > 0.0:
			draw_line(Vector2(rect.position.x, rect.position.y + rect.size.y * 0.25), Vector2(rect.position.x, rect.position.y + rect.size.y * 0.75), separator_color, 1.0)
		if rect.position.y > 0.0 and i != pressed_index:
			# a line between the rows of a grid
			draw_line(Vector2(rect.position.x + rect.size.x * 0.12, rect.position.y), Vector2(rect.end.x - rect.size.x * 0.12, rect.position.y), separator_color, 1.0)
		var text: String = items[i]["text"]
		var direction: TextServer.Direction = label_direction(text)
		var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, TextServer.JUSTIFICATION_NONE, direction)
		var icon: Texture2D = items[i].get("icon") as Texture2D
		var content_width: float = text_size.x
		if icon != null:
			content_width += _icon_size(icon).x + (font_size * 0.3 if text != "" else 0.0)
		var left: float = rect.position.x + (rect.size.x - content_width) * 0.5
		if icon != null:
			var icon_size: Vector2 = _icon_size(icon)
			draw_texture_rect(icon, Rect2(Vector2(left, rect.position.y + (rect.size.y - icon_size.y) * 0.5), icon_size), false, text_color)
			left += icon_size.x + (font_size * 0.3 if text != "" else 0.0)
		var baseline: float = rect.position.y + (rect.size.y + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
		draw_string(font, Vector2(left, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color, TextServer.JUSTIFICATION_NONE, direction)
