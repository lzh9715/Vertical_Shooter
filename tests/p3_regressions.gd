extends SceneTree
## P3 回归：模块分类/条件、稀有度抽取、环绕轨迹、背包删除与调试添加基础。

var _passed := 0
var _failed := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for test_name in [
		"test_new_module_metadata",
		"test_slow_condition_filter",
		"test_short_life_condition_filter",
		"test_orbit_trajectory",
		"test_boomerang_trajectory",
		"test_sine_trajectory",
		"test_orbit_compatibility",
		"test_card_rarity_pick",
		"test_inventory_remove_definition",
	]:
		var before := _failed
		if await call(test_name) != true:
			_expect(false, "%s did not finish" % test_name)
		print("%s %s" % ["PASS" if _failed == before else "FAIL", test_name])
	print("P3 regressions: %d assertions passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _expect(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		push_error(message)

func _attack_with(pred: Callable) -> ItemDefinition:
	for card in ItemCatalog.cards():
		if card.is_attack() and pred.call(card):
			return card
	return null

func test_new_module_metadata() -> bool:
	var orbit := ItemCatalog.find_card(&"module_orbit")
	var slow := ItemCatalog.find_card(&"module_slow_compensation")
	var short_life := ItemCatalog.find_card(&"module_short_life_compensation")
	var boomerang := ItemCatalog.find_card(&"module_boomerang")
	var sine := ItemCatalog.find_card(&"module_sine")
	_expect(orbit != null, "orbit module exists")
	_expect(slow != null, "slow compensation module exists")
	_expect(short_life != null, "short-life compensation module exists")
	_expect(boomerang != null and boomerang.rarity == 2, "boomerang module is epic")
	_expect(sine != null and sine.rarity == 1, "sine module is rare")
	if orbit != null:
		_expect(orbit.effect_type == ItemDefinition.EffectType.ORBIT, "orbit effect type")
		_expect(orbit.rarity == 2, "orbit is epic")
		_expect(orbit.module_category == &"MOTION", "orbit category")
	if slow != null:
		_expect(slow.module_category == &"CONDITIONAL", "slow condition category")
		_expect(slow.rarity == 1, "slow module rarity")
	if short_life != null:
		_expect(short_life.condition_kind == &"BASE_LIFETIME_LT", "short life condition kind")
		_expect(short_life.rarity == 1, "short life rarity")
	return true

func test_slow_condition_filter() -> bool:
	var player = load("res://scenes/player/player.tscn").instantiate()
	var module := ItemCatalog.find_card(&"module_slow_compensation")
	var slow := _attack_with(func(c): return c.projectile_speed < 300.0)
	var fast := _attack_with(func(c): return c.projectile_speed >= 300.0)
	_expect(slow != null and fast != null, "need slow and fast attack cards")
	if slow != null and module != null:
		var mods: Dictionary = player._block_modifiers([slow, module], slow)
		_expect(is_equal_approx(float(mods.speed_bonus), 120.0), "slow attack gets +120 speed")
	if fast != null and module != null:
		var mods2: Dictionary = player._block_modifiers([fast, module], fast)
		_expect(is_equal_approx(float(mods2.speed_bonus), 0.0), "fast attack ignores slow module")
	player.free()
	return true

func test_short_life_condition_filter() -> bool:
	var player = load("res://scenes/player/player.tscn").instantiate()
	var module := ItemCatalog.find_card(&"module_short_life_compensation")
	var short_card := _attack_with(func(c): return c.lifetime < 2.0)
	var long_card := _attack_with(func(c): return c.lifetime >= 2.0)
	_expect(short_card != null and long_card != null, "need short and long lifetime cards")
	if short_card != null and module != null:
		var mods: Dictionary = player._block_modifiers([short_card, module], short_card)
		_expect(is_equal_approx(float(mods.lifetime_bonus), 1.5), "short lifetime gets +1.5")
	if long_card != null and module != null:
		var mods2: Dictionary = player._block_modifiers([long_card, module], long_card)
		_expect(is_equal_approx(float(mods2.lifetime_bonus), 0.0), "long lifetime ignores module")
	player.free()
	return true

func test_orbit_trajectory() -> bool:
	var center := Node2D.new()
	center.global_position = Vector2(500, 400)
	root.add_child(center)
	var bullet = load("res://scenes/player/bullet.tscn").instantiate()
	bullet.is_orbiting = true
	bullet.orbit_center = center
	bullet.orbit_radius = 180.0
	bullet.speed = 360.0
	bullet.max_lifetime = 10.0
	bullet.damage = 1
	root.add_child(bullet)
	await physics_frame
	await physics_frame
	var first_pos: Vector2 = bullet.global_position
	var first_dist := first_pos.distance_to(center.global_position)
	_expect(absf(first_dist - 180.0) < 1.5, "orbit stays at radius 180")
	await physics_frame
	await physics_frame
	var second_pos: Vector2 = bullet.global_position
	_expect(second_pos.distance_to(first_pos) > 0.5, "orbit changes angle/position")
	_expect(absf(second_pos.distance_to(center.global_position) - 180.0) < 1.5, "orbit remains on circle")
	bullet.queue_free()
	center.queue_free()
	await process_frame
	return true

func test_boomerang_trajectory() -> bool:
	var home := Node2D.new()
	home.global_position = Vector2.ZERO
	root.add_child(home)
	var bullet = load("res://scenes/player/bullet.tscn").instantiate()
	bullet.is_boomerang = true
	bullet.boomerang_out_time = 0.5
	bullet.boomerang_return_speed_scale = 1.2
	bullet.orbit_center = home
	bullet.speed = 400.0
	bullet.max_lifetime = 10.0
	bullet.global_position = Vector2(500, 0)
	root.add_child(bullet)
	for i in range(10):
		await physics_frame
	_expect(bullet.global_position.x > 500.0, "boomerang moves outward first")
	for i in range(50):
		await physics_frame
	_expect(is_instance_valid(bullet) and bullet.boomerang_returning, "boomerang turns back after out time")
	if is_instance_valid(bullet):
		var before: float = bullet.global_position.x
		for i in range(12):
			await physics_frame
		_expect(not is_instance_valid(bullet) or bullet.global_position.x < before, "boomerang returns toward home")
		bullet.queue_free()
	home.queue_free()
	await process_frame
	return true

func test_sine_trajectory() -> bool:
	var bullet = load("res://scenes/player/bullet.tscn").instantiate()
	bullet.is_sine = true
	bullet.sine_amplitude = 100.0
	bullet.sine_frequency = 1.5
	bullet.speed = 600.0
	bullet.max_lifetime = 10.0
	bullet._sine_base = Vector2.ZERO
	bullet._sine_forward = Vector2.RIGHT
	root.add_child(bullet)
	for i in range(12):
		await physics_frame
	_expect(bullet.global_position.x > 0.0, "sine advances forward")
	_expect(absf(bullet.global_position.y) > 0.5, "sine has lateral offset")
	_expect(absf(bullet.rotation) > 0.01, "sine bullet faces its actual movement direction")
	bullet.queue_free()
	await process_frame
	return true

func test_orbit_compatibility() -> bool:
	var wand := WandInstance.new()
	var attack := ItemCatalog.find_card(&"projectile_magic_bolt_1")
	var orbit := ItemCatalog.find_card(&"module_orbit")
	var homing := ItemCatalog.find_card(&"module_homing")
	var pierce := ItemCatalog.find_card(&"module_pierce_1")
	var bounce := ItemCatalog.find_card(&"module_bounce")
	var boomerang := ItemCatalog.find_card(&"module_boomerang")
	var sine := ItemCatalog.find_card(&"module_sine")
	var accelerate := ItemCatalog.find_card(&"module_accelerate")
	_expect(wand._candidate_valid([attack, orbit, homing]) == false, "orbit rejects homing")
	_expect(wand._candidate_valid([attack, orbit, pierce]) == true, "orbit allows pierce")
	_expect(wand._candidate_valid([attack, orbit, boomerang]) == false, "orbit rejects boomerang")
	_expect(wand._candidate_valid([attack, orbit, accelerate]) == true, "orbit allows speed modifiers")
	_expect(wand._candidate_valid([attack, boomerang, sine]) == false, "boomerang rejects sine")
	_expect(wand._candidate_valid([attack, homing, bounce]) == true, "homing still allows bounce")
	return true

func test_card_rarity_pick() -> bool:
	var pool := ItemCatalog.cards()
	var seen := {}
	for i in range(30):
		var card := ItemCatalog.pick_card_by_rarity(pool, 0.0)
		if card == null:
			_expect(false, "rarity picker returned null")
			return true
		seen[card.rarity] = true
	_expect(not seen.is_empty(), "rarity picker returns cards")
	_expect(ItemCatalog.roll_rarity(100.0) >= 0, "luck rarity roll valid")
	return true

func test_inventory_remove_definition() -> bool:
	var inv := GridInventory.new()
	var card := ItemCatalog.find_card(&"module_orbit")
	inv.add_card(card, 3)
	_expect(inv.count_definition(card) == 3, "inventory counts added cards")
	_expect(inv.remove_definition(card, 1) == 1, "inventory removes one")
	_expect(inv.count_definition(card) == 2, "inventory count after remove one")
	_expect(inv.remove_definition(card, 9) == 2, "inventory removes all remaining")
	_expect(inv.count_definition(card) == 0, "inventory count zero")
	return true
