class_name AbilityContext
extends RefCounted
## One target of one ability use, handed to every feat hook

var actor: Character
var target: Character
var ability: AbilityData
var roll: Roll
## The command's dice, for feats that roll extra
var rng: RandomNumberGenerator
## Everyone in the fight, for feats that splash onto a neighbour
var fighters: Array[Character] = []
## Ids of the target's statuses before this ability touched it
var statuses_before: Array[StringName] = []
var hp_before := 0
## Added to this target's amount, on top of the shared roll
var bonus := 0
## What actually landed
var amount := 0
## HP a feat changed on anyone, for AbilityCommand to hand the animator with the ability itself
var side_impacts: Array[Dictionary] = []


## A feat's own hit on fighter, through armor. Use this rather than take_hit, so the number shows
## when the ability lands instead of before it. Returns what got through
func hit(fighter: Character, raw: int) -> int:
	if not is_instance_valid(fighter) or fighter.is_knocked_out():
		return 0
	EventBus.ability_resolving.emit(actor, fighter)
	var dealt := fighter.take_hit(raw)
	side_impacts.append({"target": fighter, "amount": dealt})
	return dealt


## A feat's own heal on fighter, capped at max HP like any heal. Returns what came back
func heal(fighter: Character, raw: int) -> int:
	if not is_instance_valid(fighter) or fighter.is_knocked_out() or raw <= 0:
		return 0
	EventBus.ability_resolving.emit(actor, fighter)
	var before := fighter.data.hp
	fighter.heal(raw)
	side_impacts.append({"target": fighter, "amount": fighter.data.hp - before})
	return fighter.data.hp - before
