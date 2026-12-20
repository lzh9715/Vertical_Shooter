extends Node2D

## 法术测试场：自动射击木桩，可打开背包自由改装配装。
## B 打开背包 / R 重置木桩 / Q 切换法杖

@onready var stats_label: Label = $HUD/Stats
@onready var backpack: CanvasLayer = $BackpackView
@onready var btn_backpack: Button = $HUD/BtnBackpack
@onready var btn_reset: Button = $HUD/BtnReset

var _player: Node2D
var _dummy: Node2D
var _peak_damage := 0
var _debug_layer: CanvasLayer
var _search_edit: LineEdit
var _result_list: ItemList
var _debug_status: Label
var _debug_cards: Array[ItemDefinition] = []
var _filtered_cards: Array[ItemDefinition] = []
var _toolbox_panel: PanelContainer
var _toolbox_toggle: Button
var _toolbox_collapsed := true

## 测试背包的默认内容保持固定；新增模块只通过调试工具箱搜索添加。
const DEFAULT_CARD_IDS: Array[StringName] = [
	&"card_single",
	&"projectile_arrow", &"projectile_dirt", &"projectile_fireball",
	&"projectile_fireball_double", &"projectile_magic_bolt_1",
	&"projectile_magic_bolt_delayed", &"projectile_magic_bolt_trigger",
	&"projectile_scatter_double", &"projectile_scatter_triple", &"projectile_stone",
	&"module_accelerate", &"module_bounce", &"module_damage", &"module_decelerate",
	&"module_discount", &"module_explosion", &"module_homing", &"module_inject",
	&"module_lifetime_down", &"module_lifetime_up",
	&"module_multicast_double", &"module_multicast_quad", &"module_multicast_triple",
	&"module_pierce_1", &"module_pierce_2", &"module_pierce_3",
	&"module_refract", &"module_return",
]

func _ready() -> void:
	GameFlow.start_run(load("res://data/Level_01.tres"))

	# 测试背包：旧有卡牌每种给 3 张，方便反复装配；新模块不自动塞入。
	var inventory := GameFlow.get_inventory()
	for card in ItemCatalog.cards():
		if DEFAULT_CARD_IDS.has(card.id):
			inventory.add_card(card, 3)

	_player = load("res://scenes/player/player.tscn").instantiate()
	add_child(_player)
	_player.global_position = Vector2(300, 1080)

	_dummy = load("res://scenes/enemies/elite.tscn").instantiate()
	_dummy.max_hp = 1_000_000
	_dummy.start_position = Vector2(2842, 1080)
	_dummy.hover_height = 1920.0
	_dummy.hover_x_jitter = 0.0
	_dummy.speed = 600.0
	_dummy.scale = Vector2(3.0, 3.0)
	_dummy.attack = null
	_dummy.elite_movement = load("res://data/elite_movement/EliteMove_Hover_Gunner.tres").duplicate()
	if _dummy.elite_movement != null:
		_dummy.elite_movement.phase = 0.0
	add_child(_dummy)
	_peak_damage = 0

	btn_backpack.pressed.connect(_toggle_backpack)
	btn_reset.pressed.connect(_reset_dummy)
	stats_label.text = _stats_text()
	_build_debug_toolbox()

func _process(_delta: float) -> void:
	stats_label.text = _stats_text()
	if _debug_layer != null:
		_debug_layer.visible = backpack.visible

func _build_debug_toolbox() -> void:
	_debug_cards = ItemCatalog.cards()
	_debug_layer = CanvasLayer.new()
	_debug_layer.layer = 90
	_debug_layer.visible = false
	add_child(_debug_layer)

	_toolbox_toggle = Button.new()
	_toolbox_toggle.position = Vector2(20, 20)
	_toolbox_toggle.custom_minimum_size = Vector2(280, 56)
	_toolbox_toggle.add_theme_font_size_override("font_size", 22)
	_toolbox_toggle.text = "展开测试工具箱"
	_toolbox_toggle.pressed.connect(_on_toolbox_toggle)
	_debug_layer.add_child(_toolbox_toggle)

	var panel := PanelContainer.new()
	panel.position = Vector2(20, 86)
	panel.custom_minimum_size = Vector2(560, 600)
	panel.visible = false
	_toolbox_panel = panel
	_debug_layer.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)
	var title := Label.new()
	title.text = "测试工具箱：搜索添加 / 删除"
	title.add_theme_font_size_override("font_size", 22)
	vbox.add_child(title)
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "搜索模块或射弹名称 / ID"
	_search_edit.clear_button_enabled = true
	_search_edit.text_changed.connect(_on_search_changed)
	vbox.add_child(_search_edit)
	_result_list = ItemList.new()
	_result_list.custom_minimum_size = Vector2(520, 360)
	_result_list.add_theme_font_size_override("font_size", 20)
	vbox.add_child(_result_list)
	var buttons := HBoxContainer.new()
	vbox.add_child(buttons)
	var add_btn := Button.new()
	add_btn.text = "添加1张"
	add_btn.pressed.connect(_on_add_selected)
	buttons.add_child(add_btn)
	var del_btn := Button.new()
	del_btn.text = "删除1张"
	del_btn.pressed.connect(_on_delete_selected)
	buttons.add_child(del_btn)
	_debug_status = Label.new()
	_debug_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_debug_status.text = "选择结果后点击按钮"
	vbox.add_child(_debug_status)
	_on_search_changed("")
	_set_toolbox_collapsed(true)

func _set_toolbox_collapsed(collapsed: bool) -> void:
	_toolbox_collapsed = collapsed
	if _toolbox_panel != null:
		_toolbox_panel.visible = not collapsed
	if _toolbox_toggle != null:
		_toolbox_toggle.text = "展开测试工具箱" if collapsed else "收起测试工具箱"

func _on_toolbox_toggle() -> void:
	_set_toolbox_collapsed(not _toolbox_collapsed)

func _refresh_backpack() -> void:
	if backpack != null and backpack.has_method("_refresh"):
		backpack.call("_refresh")

func _on_search_changed(query: String) -> void:
	_filtered_cards.clear()
	_result_list.clear()
	var q := query.strip_edges().to_lower()
	for card in _debug_cards:
		if card == null:
			continue
		var hay := (String(card.display_name) + " " + String(card.id)).to_lower()
		if q == "" or hay.contains(q):
			_filtered_cards.append(card)
			var kind := "模块" if card.is_module() else ("攻击" if card.is_attack() else "卡牌")
			var owned: int = GameFlow.get_inventory().count_definition(card)
			var index := _result_list.add_item("%s  [%s]  持有 %d" % [card.display_name, kind, owned])
			_result_list.set_item_metadata(index, card)

func _selected_debug_card() -> ItemDefinition:
	var selected := _result_list.get_selected_items()
	if selected.is_empty():
		return null
	return _result_list.get_item_metadata(selected[0]) as ItemDefinition

func _on_add_selected() -> void:
	var card := _selected_debug_card()
	if card == null:
		_debug_status.text = "请先选择搜索结果"
		return
	var inventory := GameFlow.get_inventory()
	inventory.add_card(card, 1)
	_debug_status.text = "已添加：%s（持有 %d）" % [card.display_name, inventory.count_definition(card)]
	_refresh_backpack()
	_on_search_changed(_search_edit.text)

func _on_delete_selected() -> void:
	var card := _selected_debug_card()
	if card == null:
		_debug_status.text = "请先选择搜索结果"
		return
	var inventory := GameFlow.get_inventory()
	var removed: int = inventory.remove_definition(card, 1)
	if removed <= 0:
		_debug_status.text = "背包里没有：%s" % card.display_name
	else:
		_debug_status.text = "已删除：%s（剩余 %d）" % [card.display_name, inventory.count_definition(card)]
	_refresh_backpack()
	_on_search_changed(_search_edit.text)

func _stats_text() -> String:
	if _dummy == null:
		return ""
	var damage: int = maxi(_dummy.max_hp - _dummy.hp, 0)
	_peak_damage = maxi(_peak_damage, damage)
	var wand_index: int = GameFlow.get_equipment().active_wand_index
	return "HP：%d/%d    法力：%d/%d    法杖：%d/2    木桩总伤害：%d    最高：%d" % [
		ceili(GameFlow.hp), ceili(GameFlow.max_hp),
		ceili(GameFlow.mana), ceili(GameFlow.max_mana),
		wand_index + 1, damage, _peak_damage,
	]

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return

	match event.keycode:
		KEY_B:
			_toggle_backpack()
			get_viewport().set_input_as_handled()
		KEY_R:
			_reset_dummy()
			get_viewport().set_input_as_handled()

func _toggle_backpack() -> void:
	if backpack.visible:
		backpack.close()
	else:
		backpack.open()
		_set_toolbox_collapsed(true)

func _reset_dummy() -> void:
	if _dummy == null:
		return
	_dummy.hp = _dummy.max_hp
	_peak_damage = 0
	stats_label.text = _stats_text()
