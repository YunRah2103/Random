extends Control
## Starter screen: proves the project boots and input works on every export target.

@onready var _counter_label: Label = %CounterLabel
@onready var _click_button: Button = %ClickButton

var _state := GameState.new()
var _clicks := 0


func _ready() -> void:
	_click_button.pressed.connect(_on_click)
	_refresh()


func _on_click() -> void:
	_clicks += 1
	_state.add_score(10)
	_refresh()


func _refresh() -> void:
	_counter_label.text = "Clicks: %d  |  Score: %d" % [_clicks, _state.score]
