class_name CharacterDefinition
extends Resource
## One file per character: who they are, what they look like, and what they can do.
## Every character in the game (the hero, recruitable NPCs, enemies, the boss) is one of these,
## saved as entities/characters/<id>.tres.
##
## To add a character: right-click entities/characters/ > New Resource > CharacterDefinition,
## fill these in, and save it as <id>.tres. Then:
##   - an NPC with that id can be talked to and recruited: DialogueRunner.request_talk(&"<id>")
##   - an encounter can use it: {"character": preload("res://entities/characters/<id>.tres")}
##
## `stats` is the class sheet (entities/stats/*.tres): HP, STR/DEX/INT, armor, move range,
## abilities and their uses per dungeon. Several characters can share one class.

const FOLDER := "res://entities/characters/%s.tres"

## Unique id, also the file name: "rook" -> entities/characters/rook.tres
@export var id: StringName = &""
## Name shown in the pause menu, dialogue box and combat log.
@export var display_name: String = ""
## Face for the pause menu and dialogue box. Leave empty until the art exists; the frame stays blank.
@export var portrait: Texture2D
## All animations for the character- an inherited scene of entities/visuals/character_visual.tscn
@export var visual: PackedScene
## Class sheet: stats, abilities and their uses.
@export var stats: CharacterStats
## The class sheet this character uses in endless mode (entities/stats/endless/), where the party
## starts with only +1 in its damage stat. Empty for characters that only appear in story mode
@export var endless_stats: CharacterStats


## Loads entities/characters/<id>.tres, or null if there isn't one.
static func find(character_id: StringName) -> CharacterDefinition:
	var path := FOLDER % String(character_id)
	if not ResourceLoader.exists(path):
		return null
	return load(path) as CharacterDefinition


## A fresh unit of this character, at full HP with all uses, ready to join the party or fight.
## endless picks the endless sheet, when the character has one
func create_member(endless := false) -> PartyMemberData:
	var sheet := endless_stats if endless and endless_stats != null else stats
	var member := PartyMemberData.new(id, display_name, sheet)
	member.portrait = portrait
	member.visual = visual
	return member
