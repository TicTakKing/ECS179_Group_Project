## Checks the tooltip contract (board item #25): every figure a tooltip shows is read from
## the same data the command layer checks, the figures are composed per hover rather than
## cached, and the tooltip never claims an ability is available when `use_ability()` would
## refuse it.
##
## Run it from the project root:
##     godot --headless --path . ui/tests/tooltip_contract.tscn
##
## Headless is fine: the composition is pure string work and the layout checks only need a
## viewport, not a window. What this catches is the failure that matters -- a tooltip that
## has gone stale or been written against a stat the ability does not actually roll, which
## reads as the game lying about its own numbers.
extends Node

const BOW: AbilityData = preload("res://combat/abilities/bow.tres")
const POTION: AbilityData = preload("res://combat/abilities/health_potion.tres")
const FIREBALL: AbilityData = preload("res://combat/abilities/fireball.tres")
const ARCHER: CharacterStats = preload("res://entities/stats/archer.tres")
const MAGE: CharacterStats = preload("res://entities/stats/mage.tres")
const SHIELD_BASH: AbilityData = preload("res://combat/abilities/shield_bash.tres")
const LIGHTNING_LANCE: AbilityData = preload("res://combat/abilities/lightning_lance.tres")
const MASS_HEALING: AbilityData = preload("res://combat/abilities/mass_healing.tres")
const FROST_NOVA: AbilityData = preload("res://combat/abilities/frost_nova.tres")
const BLESS: AbilityData = preload("res://combat/abilities/bless.tres")
const BRACE: AbilityData = preload("res://combat/abilities/brace.tres")
const CLEANSE: AbilityData = preload("res://combat/abilities/cleanse.tres")
const HUNTERS_MARK: AbilityData = preload("res://combat/abilities/hunters_mark.tres")
const REVIVE: AbilityData = preload("res://combat/abilities/revive.tres")

var _failures: int = 0


func _ready() -> void:
	_check_figures()
	_check_uses()
	_check_statuses_shapes_and_areas()
	_check_learned_uses()
	_check_payable()
	_check_no_actor()
	_check_refusals()
	_check_freed_instances()
	await _check_layout()
	await _check_button_live_tooltip()
	if _failures == 0:
		print("tooltip contract: all checks passed")
	else:
		printerr("tooltip contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


## A fresh combatant on its own turn, which is the state a tooltip is read in.
func _actor(stats: CharacterStats) -> Character:
	var character := Character.new()
	add_child(character)
	character.setup(PartyMemberData.new(StringName(stats.display_name), stats.display_name, stats))
	character.start_turn()
	return character


func _figures_of(ability: AbilityData, actor: Character) -> String:
	return TooltipText.for_ability(ability, actor).figures_text()


func _check_figures() -> void:
	print("-- figures come from the ability and the actor holding it")
	var archer := _actor(ARCHER)
	var lines := TooltipText.for_ability(BOW, archer)
	_expect(lines.name == "Bow", "name is the ability's display name")
	var figures := lines.figures_text()
	# Bow is 2d4 and rolls DEX; the archer's DEX is 3, so the span is 5-11. If the stat or
	# the dice are read from the wrong place this is the line that moves.
	var span_low := BOW.dice_count + ARCHER.modifier(BOW.stat)
	var span_high := BOW.dice_count * BOW.dice_sides + ARCHER.modifier(BOW.stat)
	_expect(
		figures.contains("%dd%d" % [BOW.dice_count, BOW.dice_sides]),
		"the dice are spelled out"
	)
	_expect(
		figures.contains("(%d-%d)" % [span_low, span_high]),
		"the damage span is the dice plus the actor's own modifier (%d-%d)" % [span_low, span_high]
	)
	_expect(
		figures.contains("%d-%d cells" % [BOW.min_range, BOW.max_range]),
		"range is the ability's own min..max in cells"
	)
	_expect(figures.contains("Needs a clear line"), "a line-of-sight requirement is stated")
	_expect(figures.contains("Cost  Action"), "cost is named, not numbered")
	_expect(lines.description != "", "there is prose as well as figures")

	# The same ability in different hands must not produce the same span, or the tooltip is
	# reporting the resource rather than the situation.
	var mage := _actor(MAGE)
	_expect(
		_figures_of(BOW, mage) != figures,
		"the same ability reads differently for a different actor"
	)

	# A roll that can total below zero deals nothing; it must not read as negative damage.
	var weak: AbilityData = BOW.duplicate()
	weak.dice_count = 1
	weak.dice_sides = 6
	weak.stat = CharacterStats.Stat.STRENGTH
	var weakling := _actor(MAGE)
	_expect(
		weakling.data.stats.modifier(weak.stat) < 0,
		"the mage's STR modifier is negative, which is what makes this case reachable"
	)
	_expect(
		not TooltipText.for_ability(weak, weakling).figures_text().contains("(-"),
		"a span that would go below zero is floored instead of showing negative damage"
	)

	var fireball := TooltipText.for_ability(FIREBALL, mage).figures_text()
	_expect(fireball.contains("Element  Fire") and fireball.contains("Applies  Burning: -2 HP/turn, 2 turns, 50% chance"),
			"an elemental ability names its element and its status's odds (%s)" % fireball)
	_expect(not TooltipText.for_ability(BOW, _actor(ARCHER)).figures_text().contains("Element"), "a weapon hit has no element line")
	var boosted := _actor(MAGE)
	boosted.data.feats.append(load("res://combat/feats/plus_intelligence.tres"))
	var base_span := TooltipText.for_ability(FIREBALL, mage).figures_text()
	var boosted_span := TooltipText.for_ability(FIREBALL, boosted).figures_text()
	_expect(boosted_span != base_span and boosted_span.contains("+%d INT" % boosted.data.intelligence),
			"a +1 INT feat shows in the damage span (%s)" % boosted_span)
	_expect(
		fireball.contains("Area  square, %d cell, enemies" % FIREBALL.area_radius),
		"an area ability says its shape, how far the splash reaches and who it catches"
	)
	_expect(fireball.contains("Cost  Action + bonus action"), "an ability that takes the whole turn says so")
	var potion := TooltipText.for_ability(POTION, _actor(ARCHER)).figures_text()
	_expect(potion.contains("Cost  Bonus action"), "a bonus-action ability says so")


func _check_uses() -> void:
	print("-- uses remaining, not a cooldown")
	var archer := _actor(ARCHER)
	var maximum := int(ARCHER.uses.get(POTION, 0))
	_expect(maximum > 0, "the archer's potion is a limited ability in the preset")
	_expect(
		_figures_of(POTION, archer).contains("Uses  %d of %d left" % [maximum, maximum]),
		"a limited ability reports uses left over its maximum"
	)
	_expect(
		not _figures_of(BOW, archer).contains("Uses"),
		"an unlimited ability carries no uses line at all"
	)
	# Spending a use has to move the tooltip, because the text is built per hover and never
	# cached. A cached string is exactly how a tooltip starts lying.
	archer.data.spend_use(POTION)
	_expect(
		_figures_of(POTION, archer).contains("Uses  %d of %d left" % [maximum - 1, maximum]),
		"spending a use changes the next tooltip"
	)


func _check_statuses_shapes_and_areas() -> void:
	print("-- shapes, who an area catches, and statuses")
	var mage := _actor(MAGE)
	var lance := _figures_of(LIGHTNING_LANCE, mage)
	_expect(lance.contains("Area  cross, 2 cells, enemies"), "a cross area names its shape, reach and who it catches (%s)" % lance)
	var heal := _figures_of(MASS_HEALING, mage)
	_expect(heal.contains("Area  diamond, 2 cells, allies") and heal.contains("Heals"),
		"an ally heal says diamond, allies, and heals rather than damages (%s)" % heal)
	var nova := _figures_of(FROST_NOVA, mage)
	_expect(nova.contains("Range  self") and nova.contains("Area  diamond, 2 cells, enemies"),
		"a self-centred area reads as range self")

	var bash := _figures_of(SHIELD_BASH, _actor(load("res://entities/stats/fighter.tres")))
	_expect(bash.contains("Applies  Stun: loses a turn, 1 turn, %d%% chance" % SHIELD_BASH.status_chance),
		"a chancy status says what it does, for how long, and the odds (%s)" % bash)
	var bless := _figures_of(BLESS, mage)
	_expect(bless.contains("Applies  Bless: +1 damage, 3 turns") and not bless.contains("chance"),
		"a sure status carries no chance")
	_expect(not bless.contains("Damage") and not bless.contains("Heals"), "a status-only ability shows no dice line")
	var brace := _figures_of(BRACE, mage)
	_expect(brace.contains("Applies  Braced: +3 armor, 2 turns") and brace.contains("Range  self"), "a self buff reads as range self")
	_expect(_figures_of(CLEANSE, mage).contains("Removes harmful effects"), "Cleanse says what it removes")
	var revive := _figures_of(REVIVE, mage)
	_expect(revive.contains("Revives a downed ally") and revive.contains("Heals") and revive.contains("Range  1-4 cells"),
			"Revive says it revives, and what it heals (%s)" % revive)
	_expect(TooltipText.for_ability(REVIVE, mage).description == "Brings a downed ally back to their feet.", "and describes itself")
	_expect(not _figures_of(BOW, mage).contains("Applies"), "an ability with no status has no Applies line")

	var bless_text := TooltipText.for_ability(BLESS, mage).description
	_expect(bless_text == "Applies Bless to everyone it catches around a cell.", "an area status describes who gets it (%s)" % bless_text)
	_expect(TooltipText.for_ability(HUNTERS_MARK, mage).description == "Applies Marked to an enemy.", "a single-target status describes who gets it")
	_expect(TooltipText.for_ability(CLEANSE, mage).description == "Removes harmful effects from an ally.", "Cleanse describes itself")
	_expect(TooltipText.for_ability(BRACE, mage).description == "Applies Braced to yourself.", "a self buff describes itself")
	mage.free()


## A learned limited ability counts its uses off the member's learned uses, since the class sheet knows nothing of it
func _check_learned_uses() -> void:
	print("-- uses for a learned ability")
	var fighter := _actor(load("res://entities/stats/fighter.tres"))
	_expect(not _figures_of(SHIELD_BASH, fighter).contains("Uses"), "a learned ability with no limit has no uses line")
	var whirlwind: AbilityData = load("res://combat/abilities/whirlwind.tres")
	fighter.data.learned_abilities.append(whirlwind)
	fighter.data.learned_uses[whirlwind] = 1
	fighter.data.refill_uses()
	_expect(_figures_of(whirlwind, fighter).contains("Uses  1 of 1 left"), "a learned limited ability reports its uses (%s)" % _figures_of(whirlwind, fighter))
	fighter.data.spend_use(whirlwind)
	_expect(_figures_of(whirlwind, fighter).contains("Uses  0 of 1 left"), "and counts them down")
	fighter.free()


func _check_payable() -> void:
	print("-- the tooltip agrees with the command layer")
	var archer := _actor(ARCHER)
	_expect(
		TooltipText.is_payable(BOW, archer) == (archer.can_pay(BOW.cost) and archer.data.can_use(BOW)),
		"payability is the command layer's own two checks, not a copy of the rules"
	)
	_expect(TooltipText.is_payable(BOW, archer), "a fresh turn can pay for its action")
	archer.pay(BOW.cost)
	_expect(not TooltipText.is_payable(BOW, archer), "a spent action is not payable")
	var fresh := _actor(ARCHER)
	while fresh.data.can_use(POTION):
		fresh.data.spend_use(POTION)
	_expect(
		not TooltipText.is_payable(POTION, fresh),
		"an ability out of uses is not payable even with the action in hand"
	)
	_expect(not TooltipText.is_payable(BOW, null), "no actor means nothing is payable")


func _check_no_actor() -> void:
	print("-- no current actor")
	var figures := _figures_of(BOW, null)
	_expect(
		not figures.contains("Uses"),
		"with no actor the uses are left out rather than guessed at"
	)
	_expect(
		figures.contains("%dd%d" % [BOW.dice_count, BOW.dice_sides]) and not figures.contains("("),
		"with no actor the dice are shown without a span, since the modifier is unknown"
	)
	var empty := TooltipText.for_ability(null, null)
	_expect(empty.figures.is_empty(), "a null ability composes to nothing rather than erroring")


## A greyed-out button that does not say why is a button that is lying, so every refusal
## the command layer can produce has to come back with words on it.
func _check_refusals() -> void:
	print("-- a refusal says why")
	var archer := _actor(ARCHER)
	_expect(
		TooltipText.refusal(BOW, archer) == "",
		"an ability that can be used carries no refusal"
	)
	_expect(
		TooltipText.for_ability(BOW, archer).unavailable == "",
		"and the tooltip's danger register is empty for it"
	)
	archer.pay(BOW.cost)
	_expect(
		TooltipText.refusal(BOW, archer) != "",
		"a spent action produces a refusal rather than silence"
	)
	_expect(
		TooltipText.for_ability(BOW, archer).unavailable == TooltipText.refusal(BOW, archer),
		"the tooltip shows that same refusal"
	)
	var out_of_uses := _actor(ARCHER)
	while out_of_uses.data.can_use(POTION):
		out_of_uses.data.spend_use(POTION)
	_expect(
		TooltipText.refusal(POTION, out_of_uses) == "No uses left",
		"running out of uses is told apart from running out of actions"
	)
	# Every cost the rules define has to have a sentence, or some refusal renders blank.
	for cost in [
		AbilityData.Cost.ACTION,
		AbilityData.Cost.BONUS_ACTION,
		AbilityData.Cost.ACTION_AND_BONUS,
	]:
		var ability: AbilityData = BOW.duplicate()
		ability.cost = cost
		var spent := _actor(ARCHER)
		spent.has_action = false
		spent.has_bonus_action = false
		_expect(
			TooltipText.refusal(ability, spent) != "",
			"cost %d has a refusal sentence" % cost
		)

	var combat_stub := CombatStub.new()
	combat_stub.current_actor = archer
	combat_stub.reason = "No target in range"
	add_child(combat_stub)
	_expect(
		TooltipText.refusal(BOW, archer, combat_stub) == "No target in range"
		and TooltipText.for_ability(BOW, archer, combat_stub).unavailable == "No target in range",
		"when combat is provided for its current_actor, refusal uses why_not()"
	)
	var bystander := _actor(MAGE)
	_expect(
		TooltipText.refusal(BOW, bystander, combat_stub) == "",
		"when actor is not combat.current_actor, refusal falls back to standalone checks"
	)
	combat_stub.queue_free()


class CombatStub extends Node:
	var current_actor: Character = null
	var reason: String = ""

	func why_not(_ability: AbilityData) -> String:
		return reason


func _check_freed_instances() -> void:
	print("-- freed actor or combat never crashes")
	var live_archer := _actor(ARCHER)
	var freed_actor := _actor(ARCHER)
	var freed_combat := CombatStub.new()
	freed_combat.current_actor = freed_actor
	freed_combat.reason = "Should not be read"
	add_child(freed_combat)
	freed_actor.free()
	freed_combat.free()
	_expect(
		not TooltipText.is_payable(BOW, freed_actor),
		"is_payable() returns false for a freed actor"
	)
	_expect(
		TooltipText.refusal(BOW, freed_actor) == "",
		"refusal() returns empty for a freed actor"
	)
	_expect(
		TooltipText.refusal(BOW, freed_actor, freed_combat) == "",
		"refusal() returns empty for freed actor and freed combat"
	)
	_expect(
		TooltipText.refusal(BOW, live_archer, freed_combat) == "",
		"refusal() ignores a freed combat node and falls back to standalone checks"
	)
	var lines := TooltipText.for_ability(BOW, freed_actor, freed_combat)
	_expect(
		lines.name == "Bow" and lines.unavailable == "",
		"for_ability() composes safely with freed actor and freed combat"
	)


func _check_layout() -> void:
	print("-- layout")
	# The engine parents whatever `_make_custom_tooltip()` returns into a PopupPanel of its
	# own and styles that from the theme's TooltipPanel entry. A panel here would draw a
	# second frame inside the engine's, which is the one layout bug a screenshot would
	# catch and no assertion about sizes would.
	var probe := GameTooltip.new()
	_expect(
		not probe.is_class("Panel") and not probe.is_class("PanelContainer"),
		"the tooltip is contents only, so the engine's popup draws the single frame"
	)
	probe.free()
	var tooltip := GameTooltip.build(TooltipText.for_ability(BOW, _actor(ARCHER)))
	# Before it is in the tree, nothing has been written to the labels -- so the scene's
	# placeholder text can never be measured or drawn.
	_expect(
		(tooltip.get_node("Name") as Label).text == "Ability",
		"the scene still holds its placeholder text until the tooltip is in the tree"
	)
	add_child(tooltip)
	await get_tree().process_frame
	_expect(
		(tooltip.get_node("Name") as Label).text == "Bow",
		"entering the tree applies the lines, with no frame of placeholder text in between"
	)
	_expect(
		tooltip.size.x <= UiDesign.DESIGN_SIZE.x / 3,
		"a tooltip is at most a third of the 640px viewport wide, so it fits beside any edge"
	)
	_expect(
		int(tooltip.custom_minimum_size.x) == GameTooltip.MAX_WIDTH,
		"the scene's width is the one declared in GameTooltip.MAX_WIDTH"
	)
	_expect(
		tooltip.theme == null,
		"the tooltip carries no theme of its own; it inherits the project theme"
	)
	var prose_only := GameTooltip.build_text("Just prose.")
	add_child(prose_only)
	await get_tree().process_frame
	_expect(
		not (prose_only.get_node("Rule") as HSeparator).visible,
		"the register rule is hidden when there is only one register"
	)
	_expect(
		not (prose_only.get_node("Figures") as Label).visible,
		"an empty figures block takes no vertical space"
	)
	_expect(
		not (prose_only.get_node("Unavailable") as Label).visible,
		"so does an empty refusal"
	)

	# A figure can move while the tooltip is still on screen. Godot has no way to dismiss
	# one, so the tooltip re-composes itself instead of going stale.
	var archer := _actor(ARCHER)
	var live := GameTooltip.build(TooltipText.for_ability(POTION, archer))
	live.refresh = func() -> TooltipText.Lines:
		return TooltipText.for_ability(POTION, archer)
	add_child(live)
	await get_tree().process_frame
	var before := (live.get_node("Figures") as Label).text
	archer.data.spend_use(POTION)
	await get_tree().create_timer(GameTooltip.REFRESH_SEC * 2.0).timeout
	_expect(
		(live.get_node("Figures") as Label).text != before,
		"an open tooltip follows a figure that moves under it"
	)
	_expect(
		(live.get_node("Figures") as Label).text.contains("0 of 1 left"),
		"and shows the new value, not the one it was built with"
	)
	live.free()
	prose_only.free()
	tooltip.free()

	# Very long prose and a long refusal line must wrap inside MAX_WIDTH instead of
	# widening the popup across the viewport.
	var long_lines := TooltipText.Lines.new()
	long_lines.name = "Long Ability"
	long_lines.figures = PackedStringArray(["Damage  1d8  (1-8)", "Cost  Action"])
	long_lines.unavailable = (
		"Cannot use this ability right now because the actor has already spent both "
		+ "their action and bonus action and has no remaining targets inside range."
	)
	long_lines.description = (
		"Strikes an enemy from afar with a very long description that ought to wrap cleanly "
		+ "across several lines inside the 180-pixel tooltip column rather than stretching it."
	)
	var long_tooltip := GameTooltip.build(long_lines)
	add_child(long_tooltip)
	await get_tree().process_frame
	var desc_label := long_tooltip.get_node("Description") as Label
	var unavail_label := long_tooltip.get_node("Unavailable") as Label
	_expect(
		desc_label.get_line_count() > 1,
		"long prose wraps onto multiple lines instead of forcing a wide tooltip"
	)
	_expect(
		unavail_label.get_line_count() > 1,
		"long unavailable refusal wraps onto multiple lines instead of forcing a wide tooltip"
	)
	_expect(
		long_tooltip.size.x <= GameTooltip.MAX_WIDTH + 1.0,
		"tooltip width stays within GameTooltip.MAX_WIDTH (got %.1f)" % long_tooltip.size.x
	)
	long_tooltip.free()


func _check_button_live_tooltip() -> void:
	print("-- AbilityButton._make_custom_tooltip() live refresh and freed references")
	var actor := _actor(ARCHER)
	var combat_stub := CombatStub.new()
	combat_stub.current_actor = actor
	combat_stub.reason = ""
	add_child(combat_stub)

	var button := AbilityButton.new()
	add_child(button)
	button.setup(POTION, actor)

	var custom: Object = button._make_custom_tooltip(" ")
	_expect(custom is GameTooltip, "_make_custom_tooltip(\" \") returns a GameTooltip")
	var tooltip := custom as GameTooltip
	_expect(tooltip.refresh.is_valid(), "button tooltip carries a valid refresh callable")
	add_child(tooltip)
	await get_tree().process_frame

	var figures_before := (tooltip.get_node("Figures") as Label).text
	var unavail_before := (tooltip.get_node("Unavailable") as Label).text
	_expect(
		figures_before.contains("1 of 1 left") and unavail_before == "",
		"button tooltip starts with live uses and no refusal"
	)

	# Pay the cost first, then spend the use; the open tooltip must follow both changes.
	actor.pay(POTION.cost)
	await get_tree().create_timer(GameTooltip.REFRESH_SEC * 2.0).timeout
	_expect(
		(tooltip.get_node("Unavailable") as Label).text == "Bonus action already spent",
		"open button tooltip reflects spent cost after GameTooltip.REFRESH_SEC"
	)

	actor.data.spend_use(POTION)
	await get_tree().create_timer(GameTooltip.REFRESH_SEC * 2.0).timeout
	var figures_after := (tooltip.get_node("Figures") as Label).text
	var unavail_after := (tooltip.get_node("Unavailable") as Label).text
	_expect(
		figures_after.contains("0 of 1 left"),
		"open button tooltip reflects spent uses after GameTooltip.REFRESH_SEC"
	)
	_expect(
		unavail_after == "No uses left",
		"open button tooltip updates refusal to 'No uses left' after GameTooltip.REFRESH_SEC (got '%s')" % unavail_after
	)

	# Wire combat_stub and verify live delegation to why_not(), then free both mid-hover.
	button.combat = combat_stub
	combat_stub.reason = "No target in range"
	await get_tree().create_timer(GameTooltip.REFRESH_SEC * 2.0).timeout
	_expect(
		(tooltip.get_node("Unavailable") as Label).text == "No target in range",
		"open button tooltip reflects live CombatStub.why_not() after GameTooltip.REFRESH_SEC"
	)

	# Freeing actor and combat while the tooltip is still open (and refreshing) must not crash.
	actor.free()
	combat_stub.free()
	await get_tree().create_timer(GameTooltip.REFRESH_SEC * 2.0).timeout
	var refreshed := tooltip.refresh.call() as TooltipText.Lines
	_expect(
		refreshed != null and refreshed.name == POTION.display_name and refreshed.unavailable == "",
		"button tooltip refresh handles freed actor and combat without crashing"
	)

	tooltip.free()
	button.free()
