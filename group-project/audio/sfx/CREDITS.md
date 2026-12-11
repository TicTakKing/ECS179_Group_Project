# Sound effects

One file per sound, played by `AudioManager.play_sfx` on the `Sfx` bus. Which game event plays
which sound is decided in `SfxDirector` (`common/scripts/autoloads/sfx_director.gd`).

Every file is 16-bit mono WAV at 44.1 kHz with its leading silence trimmed, so it sounds on the
frame it is played. Levels are baked into the files. Each one plays at the level the 8-bit sound
it replaced had, or quieter where the recording peaks first.

## Which sound plays when

| File | Plays when | Source |
|---|---|---|
| `swing.wav`, `swing_2.wav` | a melee attack starts its swing | RPG Sound Pack: `battle/swing2`, `swing3` |
| `slash.wav` | a blade hit lands (Sword, Cleave, Whirlwind, Savage Attack) | 50 RPG sound effects: `knifeSlice2` |
| `bash.wav` | a blunt hit lands (Charge, enemy Bash) | 50 RPG sound effects: `chop` |
| `clang.wav` | Shield Bash lands | 80 CC0 RPG SFX: `metal_01` |
| `shoot.wav` | a bow attack is loosed | Battle Sound Effects: `Bow` |
| `arrow_hit.wav` | an arrow lands | 80 CC0 RPG SFX: `wood_03` |
| `cast.wav` | a spell starts | 80 CC0 RPG SFX: `spell_01` |
| `magic.wav` | Hex lands, and any new damage spell without its own sound | RPG Sound Pack: `battle/magic1` |
| `holy.wav` | Smite and Radiance land | Magic Spell SFX: `magical_3` |
| `explosion.wav` | Fireball lands | 80 CC0 RPG SFX: `spell_fire_07` |
| `frost.wav` | Ray of Frost and Frost Nova land | Ice spells: `ice` |
| `zap.wav` | Zap and Lightning Lance land | Tinysized SFX: `paralyzer-discharge-01` |
| `gust.wav` | Gust of Wind lands | Battle Sound Effects: `swish_3` |
| `spit.wav` | a Spitter spits | RPG Sound Pack: `NPC/slime/slime5` |
| `poison.wav` | Spit and Poison Spray land | RPG Sound Pack: `inventory/bubble2` |
| `debuff.wav` | Hold Person and Hunter's Mark land | Magic Spell SFX: `magical_4` |
| `heal.wav` | a heal lands, or Regen ticks | Magic Spell SFX: `magical_1` |
| `potion.wav` | a Health Potion is drunk | RPG Sound Pack: `inventory/bubble` |
| `buff.wav` | Bless, Brace, Shield of Faith and other buffs land | Magic Spell SFX: `magical_5` |
| `teleport.wav` | Misty Step | 80 CC0 RPG SFX: `spell_02` |
| `hurt.wav` | Poison or Bleed ticks | 50 RPG sound effects: `chop` |
| `stunned.wav` | a stunned fighter loses its turn | RPG Sound Pack: `inventory/metal-ringing` |
| `death_enemy.wav` | an enemy is knocked out | 80 CC0 RPG SFX: `creature_hurt_01`, then 50 RPG sound effects: `dropLeather` 0.28 s later |
| `death_ally.wav` | a party member is knocked out | 50 RPG sound effects: `dropLeather` |
| `step.wav` to `step_4.wav` | each cell walked, exploring or in a fight | 50 RPG sound effects: `footstep00` to `footstep03` |
| `stairs.wav` | the party goes down to a new floor | 50 RPG sound effects: `footstep00` to `footstep03`, 0.2 s apart |
| `dice_land.wav` to `dice_land_3.wav` | each die hits the table | Casino Audio: `die-throw-1`, `2`, `4` |
| `encounter.wav` | a fight starts | RPG Sound Pack: `battle/sword-unsheathe2` |
| `xp.wav` | XP is shared out after a win | 80 CC0 RPG SFX: `item_coins_01` |
| `level_up.wav` | a party member levels up | 512 Sound Effects: `General Sounds/Fanfares/sfx_sounds_fanfare1` |
| `pause_in.wav` / `pause_out.wav` | pausing / resuming | 50 RPG sound effects: `bookOpen` / `bookClose` |
| `ui_click.wav` | a menu button is pressed. The fight's own buttons stay silent | RPG Sound Pack: `interface/interface1` |
| `ui_move.wav` | moving focus with keys or pad, dragging the effects slider | Casino Audio: `chip-lay-1` |
| `ui_error.wav` | a walk is refused ("No clear route") | RPG Sound Pack: `interface/interface6` |

## Credits text

All CC0 (public domain). Credit isn't required; it's given anyway.

- "RPG Sound Pack" by artisticdude - https://opengameart.org/content/rpg-sound-pack
- "80 CC0 RPG SFX" by rubberduck - https://opengameart.org/content/80-cc0-rpg-sfx
- "50 RPG sound effects" (RPG Audio) by Kenney - https://opengameart.org/content/50-rpg-sound-effects
- "Casino Audio" by Kenney - https://kenney.nl/assets/casino-audio
- "Battle Sound Effects" by ogrebane - https://opengameart.org/content/battle-sound-effects
  (offered under CC0 among several licenses; used under CC0)
- "Fantasy Sound Effects (Tinysized SFX)" by Vehicle - https://opengameart.org/content/fantasy-sound-effects-tinysized-sfx
- "Magic Spell SFX" by JaggedStone - https://opengameart.org/content/magic-spell-sfx
- "Ice spells" by bart - https://opengameart.org/content/ice-spells
- "The Essential Retro Video Game Sound Effects Collection [512 sounds]" by Juhani Junkala -
  https://opengameart.org/content/512-sound-effects-8-bit-style
