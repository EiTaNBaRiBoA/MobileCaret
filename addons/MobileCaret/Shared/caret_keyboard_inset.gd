# Keeps controls clear of the phone's on-screen keyboard and of the status and navigation bars.
# Godot does not resize the window when the keyboard opens, so bottom buttons and the field being
# typed in end up under it. Add this node anywhere in the scene and give it the controls to lift
# (`targets`, default: its parent): their top and bottom offsets follow the safe area and the
# keyboard, and the field being typed in is scrolled into sight when the keyboard opens or changes
# height. It does nothing on a desktop unless a test sets `simulate_keyboard_height`.
#
#   var inset: caret_keyboard_inset = caret_keyboard_inset.new()
#   inset.targets = [screens, overlay]
#   add_child(inset)
#   inset.insets_changed.connect(func(top: float, bottom: float, keyboard: float) -> void: ...)
class_name caret_keyboard_inset extends Node

## Emitted when the lift changes: the safe-area top, the safe-area bottom and the keyboard height,
## all in the targets' own units (logical pixels of their viewport).
signal insets_changed(top: float, bottom: float, keyboard: float)

## The controls kept clear of the bars and the keyboard (their offset_top and offset_bottom are set;
## anchor them to the full rect). Empty: the parent, when it is a Control.
@export var targets: Array[Control] = []
## Also keep clear of the status bar and the navigation bar (the display's safe area), for an app
## drawn edge to edge. Off: only the keyboard lifts the bottom.
@export var use_safe_area: bool = true
## Scroll the focused text control into sight (in its nearest ScrollContainer) once the keyboard
## opens or changes height.
@export var keep_focus_visible: bool = true
## Seconds to wait before that scroll, so the containers have their new height first.
@export var focus_delay: float = 0.05
## Work only on Android and iOS (the default). Off: also on a desktop with a virtual keyboard.
@export var only_on_mobile: bool = true
## How long (ms) the keyboard still counts as open after it was last seen: Android may hide it just
## before a back gesture reaches the app, which should then only close the keyboard.
@export var open_grace_ms: int = 400
## Android: Godot sets the keyboard's height back to 0 only from the closing animation, so a keyboard
## that goes away without one (the app sent to the background with it up) kept its height, and the
## targets kept ending half way up an empty screen. While Godot reports a keyboard, the inset asks
## Android whether one is shown; once Android has said "not shown" for this long (ms; the closing
## animation lowers the height on its own meanwhile), the keyboard counts as closed. Negative: trust
## Godot alone.
@export var stale_keyboard_ms: int = 500
## The safe area is read again at most this often (ms), and at once when the window's size changes:
## on Android each read is a call into Java, and the inset runs every frame.
@export var safe_area_interval_ms: int = 250
## Tests: a keyboard of this height (in the targets' units) and a safe area of these insets, instead
## of the device's. Negative: the device's.
var simulate_keyboard_height: float = -1.0
var simulate_safe_area: Vector2 = Vector2(-1.0, -1.0)
## Tests: what Android says about the keyboard: 1 shown, 0 not shown, negative: ask the device
## (a desktop, or an Android that cannot say, counts as shown, so Godot's height is used).
var simulate_ime_shown: int = -1

var _top: float = 0.0
var _bottom: float = 0.0
var _keyboard: float = 0.0
var _seen_ms: int = -100000
var _applied: bool = false
var _hidden_since_ms: int = -1
var _ime_asked_ms: int = -100000
var _ime_answer: bool = true
## Tests: how many times the safe area was read from the display.
var safe_area_reads: int = 0
var _safe: Rect2i = Rect2i()
var _safe_window: Vector2i = Vector2i(-1, -1)
var _safe_read_ms: int = -100000


func _ready() -> void:
	if targets.is_empty() and get_parent() is Control:
		targets = [get_parent() as Control]


func _process(_delta: float) -> void:
	update()


## Measures the bars and the keyboard now and lifts the targets (also run every frame).
func update() -> void:
	var simulated: bool = simulate_keyboard_height >= 0.0 or simulate_safe_area.x >= 0.0
	if not simulated and only_on_mobile and not OS.has_feature("mobile"):
		# a simulation just ended on a desktop: the targets reach the edges again
		if _applied:
			_applied = false
			_top = 0.0
			_bottom = 0.0
			_keyboard = 0.0
			for target: Control in targets:
				if is_instance_valid(target):
					target.offset_top = 0.0
					target.offset_bottom = 0.0
			insets_changed.emit(0.0, 0.0, 0.0)
		return
	var scale: float = _scale()
	if scale <= 0.0:
		return
	var top: float = 0.0
	var bottom: float = 0.0
	if simulate_safe_area.x >= 0.0:
		top = simulate_safe_area.x
		bottom = simulate_safe_area.y
	elif use_safe_area and not simulated:
		var win: Vector2i = DisplayServer.window_get_size()
		var now: int = Time.get_ticks_msec()
		if win != _safe_window or now - _safe_read_ms >= safe_area_interval_ms:
			safe_area_reads += 1
			_safe = DisplayServer.get_display_safe_area()
			_safe_window = win
			_safe_read_ms = now
		var safe: Rect2i = _safe
		if safe.size.x > 0 and safe.size.y > 0:
			top = maxf(0.0, float(safe.position.y)) / scale
			bottom = maxf(0.0, float(win.y - safe.end.y)) / scale
	var keyboard: float = 0.0
	if simulate_keyboard_height >= 0.0:
		keyboard = simulate_keyboard_height
	elif not simulated and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		keyboard = float(DisplayServer.virtual_keyboard_get_height()) / scale
	if keyboard > 0.0 and _keyboard_is_stale():
		keyboard = 0.0
	if keyboard > 0.0:
		_seen_ms = Time.get_ticks_msec()
	var keyboard_changed: bool = not is_equal_approx(keyboard, _keyboard)
	if _applied and not keyboard_changed and is_equal_approx(top, _top) and is_equal_approx(bottom, _bottom):
		return
	_top = top
	_bottom = bottom
	_keyboard = keyboard
	_applied = true
	for target: Control in targets:
		if is_instance_valid(target):
			target.offset_top = top
			target.offset_bottom = -maxf(bottom, keyboard)
	insets_changed.emit(top, bottom, keyboard)
	if keyboard_changed and keyboard > 0.0 and keep_focus_visible and is_inside_tree():
		get_tree().create_timer(focus_delay).timeout.connect(scroll_focus_into_view)


## The keyboard's height in the targets' units (0 when closed).
func get_keyboard_height() -> float:
	return _keyboard


## The safe-area insets at the top and the bottom (the status bar, the navigation bar).
func get_safe_insets() -> Vector2:
	return Vector2(_top, _bottom)


## How far the targets end above the screen's bottom edge: the navigation bar or the keyboard,
## whichever is taller.
func get_bottom_lift() -> float:
	return maxf(_bottom, _keyboard)


## The part of the navigation bar the keyboard does not cover (0 while the keyboard is open). A sheet
## that reaches the bottom edge keeps its content this far up.
func get_uncovered_bar() -> float:
	return maxf(0.0, _bottom - _keyboard)


## True while a text control has the focus and the keyboard is up (or was, a moment ago).
func is_keyboard_open() -> bool:
	var focused: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focused == null or not _is_text_control(focused):
		return false
	return _keyboard > 0.0 or Time.get_ticks_msec() - _seen_ms < open_grace_ms


## Scrolls the focused control into sight in its nearest ScrollContainer.
func scroll_focus_into_view() -> void:
	if not is_inside_tree():
		return
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused == null:
		return
	var node: Node = focused.get_parent()
	while node != null:
		if node is ScrollContainer:
			(node as ScrollContainer).ensure_control_visible(focused)
			return
		node = node.get_parent()


# True when Godot reports a keyboard that Android has not shown for stale_keyboard_ms.
func _keyboard_is_stale() -> bool:
	if stale_keyboard_ms < 0:
		return false
	var shown: bool = _ime_shown()
	var now: int = Time.get_ticks_msec()
	if shown:
		_hidden_since_ms = -1
		return false
	if _hidden_since_ms < 0:
		_hidden_since_ms = now
	return now - _hidden_since_ms >= stale_keyboard_ms


# Whether Android shows a keyboard (asked at most every 100 ms). True where it cannot say.
func _ime_shown() -> bool:
	if simulate_ime_shown >= 0:
		return simulate_ime_shown == 1
	if OS.get_name() != "Android" or not Engine.has_singleton("AndroidRuntime"):
		return true
	var now: int = Time.get_ticks_msec()
	if now - _ime_asked_ms < 100:
		return _ime_answer
	_ime_asked_ms = now
	_ime_answer = _ime_answer_from(_ask_android_ime())
	return _ime_answer


## Android's answer as the Java bridge gives it: a Java boolean arrives as 1 or 0 (an int), not as a
## bool. Anything else (null: the call failed) counts as shown, so Godot's height is used.
static func _ime_answer_from(answer: Variant) -> bool:
	if answer is bool:
		return answer
	if answer is int:
		return answer != 0
	return true


# Android's own answer (WindowInsets.isVisible(ime), Android 11 and later), or null. A call the Java
# bridge refuses ends this function early with null, which counts as "cannot say".
func _ask_android_ime() -> Variant:
	var activity: Variant = Engine.get_singleton("AndroidRuntime").getActivity()
	if activity == null:
		return null
	var insets: Variant = activity.getWindow().getDecorView().getRootWindowInsets()
	if insets == null:
		JavaClassWrapper.get_exception()
		return null
	var ime_type: int = 8   # WindowInsets.Type.ime()
	var shown: Variant = insets.isVisible(ime_type)
	if JavaClassWrapper.get_exception() != null:
		return null
	return shown


func _is_text_control(control: Control) -> bool:
	return control is LineEdit or control is TextEdit or control.has_method(&"_get_caret_delegate")


# Screen pixels per logical pixel of the targets' viewport.
func _scale() -> float:
	if not is_inside_tree():
		return 0.0
	var viewport: Viewport = get_viewport()
	if not targets.is_empty() and is_instance_valid(targets[0]) and targets[0].is_inside_tree():
		viewport = targets[0].get_viewport()
	return viewport.get_final_transform().get_scale().y
