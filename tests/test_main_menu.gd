extends RefCounted
## Headless tests for the start menu. MainMenu is a Control, so each test adds
## it to the running SceneTree root (the runner itself is a SceneTree) so
## `_ready` builds the widgets, then frees it before returning.

const CITY_NAME := "Test City"
const TEST_CITIES: Array[Dictionary] = [
	{"id": "alpha", "display_name": "Alpha City", "enabled": true, "reason": ""},
	{"id": "beta", "display_name": "Beta City", "enabled": true, "reason": ""},
	{"id": "gamma", "display_name": "Gamma City", "enabled": false, "reason": "Locked"},
]


func test_default_selections() -> String:
	var menu := _spawn_menu()
	var result := ""
	if menu.selected_mode() != GameModes.CAREER:
		result = "expected career by default, got '%s'" % menu.selected_mode()
	elif menu.selected_difficulty() != Difficulty.NORMAL:
		result = "expected normal difficulty by default, got '%s'" % menu.selected_difficulty()
	_despawn(menu)
	return result


func test_mode_switching() -> String:
	var menu := _spawn_menu()
	var result := ""
	menu.select_mode(GameModes.SANDBOX)
	var sandbox_button: Button = menu._mode_buttons[GameModes.SANDBOX]
	if menu.selected_mode() != GameModes.SANDBOX:
		result = "select_mode('sandbox') did not switch the mode"
	elif not menu._sandbox_hint.visible:
		result = "sandbox mode should show the sandbox hint"
	elif not sandbox_button.button_pressed:
		result = "the sandbox toggle should be pressed"
	menu.select_mode(GameModes.CAREER)
	var career_button: Button = menu._mode_buttons[GameModes.CAREER]
	if result.is_empty() and menu.selected_mode() != GameModes.CAREER:
		result = "select_mode('career') did not switch back"
	if result.is_empty() and menu._sandbox_hint.visible:
		result = "career mode should hide the sandbox hint"
	if result.is_empty() and not career_button.button_pressed:
		result = "the career toggle should be pressed"
	menu.select_mode("not-a-mode")
	if result.is_empty() and menu.selected_mode() != GameModes.CAREER:
		result = "an unknown mode should be ignored"
	_despawn(menu)
	return result


func test_difficulty_list_matches_presets() -> String:
	var menu := _spawn_menu()
	var option: OptionButton = menu._difficulty_option
	var expected := Difficulty.preset_ids()
	var result := ""
	if option.item_count != expected.size():
		result = "expected %d difficulty entries, got %d" % [expected.size(), option.item_count]
	else:
		for index in expected.size():
			var id := str(option.get_item_metadata(index))
			if id != expected[index]:
				result = "entry %d is '%s', expected '%s'" % [index, id, expected[index]]
				break
			var label := option.get_item_text(index)
			if label != Difficulty.preset(expected[index]).display_name:
				result = "entry %d is labelled '%s'" % [index, label]
				break
	_despawn(menu)
	return result


func test_select_difficulty() -> String:
	var menu := _spawn_menu()
	var option: OptionButton = menu._difficulty_option
	var result := ""
	menu.select_difficulty(Difficulty.HARD)
	if menu.selected_difficulty() != Difficulty.HARD:
		result = "select_difficulty('hard') did not update the selection"
	elif str(option.get_item_metadata(option.selected)) != Difficulty.HARD:
		result = "the option button should show the selected difficulty"
	menu.select_difficulty("not-a-preset")
	if result.is_empty() and menu.selected_difficulty() != Difficulty.HARD:
		result = "an unknown difficulty should be ignored"
	_despawn(menu)
	return result


func test_city_label() -> String:
	var menu := _spawn_menu()
	var result := ""
	menu.set_city_name(CITY_NAME)
	if menu._city_label.text != CITY_NAME:
		result = "city label shows '%s', expected '%s'" % [menu._city_label.text, CITY_NAME]
	# Setting the name before the widget enters the tree must still apply.
	var pending := MainMenu.new()
	pending.set_city_name("Pending City")
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(pending)
	if result.is_empty() and pending._city_label.text != "Pending City":
		result = "a name set before _ready should apply once the menu is built"
	pending.free()
	_despawn(menu)
	return result


func test_cities_before_tree() -> String:
	var menu := MainMenu.new()
	menu.set_cities(TEST_CITIES)
	var result := ""
	if menu.selected_city_id() != "alpha":
		result = "expected the first city before _ready, got '%s'" % menu.selected_city_id()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(menu)
	if result.is_empty() and menu._city_option.item_count != TEST_CITIES.size():
		result = "expected %d city options, got %d" % [TEST_CITIES.size(), menu._city_option.item_count]
	if result.is_empty() and menu._city_option.get_item_text(0) != "Alpha City":
		result = "first option is labelled '%s'" % menu._city_option.get_item_text(0)
	if result.is_empty() and str(menu._city_option.get_item_metadata(1)) != "beta":
		result = "second option metadata is '%s'" % str(menu._city_option.get_item_metadata(1))
	if result.is_empty() and not menu._city_option.is_item_disabled(2):
		result = "the locked city should be disabled"
	if result.is_empty() and menu.selected_city_id() != "alpha":
		result = "expected 'alpha' after _ready, got '%s'" % menu.selected_city_id()
	_despawn(menu)
	return result


func test_cities_after_tree_and_selection() -> String:
	var menu := _spawn_menu()
	menu.set_cities(TEST_CITIES)
	var result := ""
	if menu.selected_city_id() != "alpha":
		result = "expected the first city after set_cities, got '%s'" % menu.selected_city_id()
	menu.select_city("beta")
	if result.is_empty() and menu.selected_city_id() != "beta":
		result = "select_city('beta') did not update the selection"
	if result.is_empty() and menu._city_label.text != "Beta City":
		result = "the city label should follow the selection, got '%s'" % menu._city_label.text
	menu.select_city("gamma")
	if result.is_empty() and menu.selected_city_id() != "beta":
		result = "a locked city should not be selectable"
	menu.select_city("not-a-city")
	if result.is_empty() and menu.selected_city_id() != "beta":
		result = "an unknown city should be ignored"
	_despawn(menu)
	return result


func test_select_city_before_tree() -> String:
	var menu := MainMenu.new()
	menu.set_cities(TEST_CITIES)
	menu.select_city("beta")
	var result := ""
	if menu.selected_city_id() != "beta":
		result = "the pending selection should be reported before _ready, got '%s'" % menu.selected_city_id()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(menu)
	if result.is_empty() and menu.selected_city_id() != "beta":
		result = "the pending selection should apply after _ready, got '%s'" % menu.selected_city_id()
	_despawn(menu)
	return result


func test_city_option_selection() -> String:
	var menu := _spawn_menu()
	menu.set_cities(TEST_CITIES)
	menu._city_option.select(1)
	menu._city_option.item_selected.emit(1)
	var result := ""
	if menu.selected_city_id() != "beta":
		result = "selecting option 1 should select 'beta', got '%s'" % menu.selected_city_id()
	elif menu._city_label.text != "Beta City":
		result = "the city label should follow the option, got '%s'" % menu._city_label.text
	_despawn(menu)
	return result


func test_start_emits_selection() -> String:
	var menu := _spawn_menu()
	var captured := {}
	menu.start_requested.connect(func(mode: String, difficulty: String) -> void:
		captured["mode"] = mode
		captured["difficulty"] = difficulty
	)
	menu.select_mode(GameModes.SANDBOX)
	menu.select_difficulty(Difficulty.NIGHTMARE)
	menu._on_start_pressed()
	var result := ""
	if not captured.has("mode"):
		result = "start_requested was not emitted"
	elif str(captured["mode"]) != GameModes.SANDBOX:
		result = "expected mode '%s', got '%s'" % [GameModes.SANDBOX, str(captured["mode"])]
	elif str(captured["difficulty"]) != Difficulty.NIGHTMARE:
		result = "expected difficulty '%s', got '%s'" % [
			Difficulty.NIGHTMARE, str(captured["difficulty"])
		]
	_despawn(menu)
	return result


func test_layout_mode_for_width() -> String:
	var menu := _spawn_menu()
	var result := ""
	if menu.layout_mode_for_width(1280.0) != "wide":
		result = "1280 px should be wide"
	elif menu.layout_mode_for_width(900.0) != "medium":
		result = "900 px should be medium"
	elif menu.layout_mode_for_width(480.0) != "narrow":
		result = "480 px should be narrow"
	_despawn(menu)
	return result


func _spawn_menu() -> MainMenu:
	var menu := MainMenu.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(menu)
	return menu


func _despawn(menu: MainMenu) -> void:
	if menu.get_parent() != null:
		menu.get_parent().remove_child(menu)
	menu.free()
