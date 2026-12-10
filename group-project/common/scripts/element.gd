class_name Element
extends RefCounted
## An ability's damage type, so builds can key off it later ("Fire spells deal more to a Freezing target").
## Fire, Ice, Lightning and Poison are the mage's. Bleed, Radiant and Nature are for the other classes.
## Plain weapon hits, heals and buffs stay NONE. A status can carry one too (Burning is Fire), but most
## elemental abilities apply no status at all
##
## An ability with an element only applies a status of that element or NONE, which test_rules checks

## Last entries only, since .tres files store these as numbers
enum Type { NONE, FIRE, ICE, LIGHTNING, POISON, BLEED, RADIANT, NATURE }

const NAMES := {
	Type.NONE: "",
	Type.FIRE: "Fire",
	Type.ICE: "Ice",
	Type.LIGHTNING: "Lightning",
	Type.POISON: "Poison",
	Type.BLEED: "Bleed",
	Type.RADIANT: "Radiant",
	Type.NATURE: "Nature",
}

## Also the pop-up colour for a status of this element that has no colour of its own
const COLORS := {
	Type.NONE: Color(1, 1, 1, 1),
	Type.FIRE: Color(1.0, 0.55, 0.2, 1),
	Type.ICE: Color(0.663, 0.847, 1, 1),
	Type.LIGHTNING: Color(1.0, 0.92, 0.35, 1),
	Type.POISON: Color(0.612, 0.8, 0.173, 1),
	Type.BLEED: Color(0.851, 0.255, 0.255, 1),
	Type.RADIANT: Color(1.0, 0.85, 0.45, 1),
	Type.NATURE: Color(0.55, 0.72, 0.35, 1),
}


static func label(type: Type) -> String:
	return NAMES.get(type, "")


static func color(type: Type) -> Color:
	return COLORS.get(type, Color.WHITE)
