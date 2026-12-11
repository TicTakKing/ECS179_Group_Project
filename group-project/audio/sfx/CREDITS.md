# Sound effects

One file per sound, played by `AudioManager.play_sfx` on the `Sfx` bus. Which game event plays
which sound is decided in `SfxDirector` (`common/scripts/autoloads/sfx_director.gd`).

Every sound is from **The Essential Retro Video Game Sound Effects Collection [512 sounds]** by
Juhani Junkala, chosen to match the 8-bit chiptune music. Each was converted to 16-bit mono WAV
at 44.1 kHz with its leading silence trimmed, so it lands on the frame it is played. Levels are
set per sound in `SfxDirector.VOLUME_DB`, not baked into the files.

| File | Plays when | Source file in the pack |
|---|---|---|
| `swing.wav` | a melee attack starts its swing | `Weapons/Melee/sfx_wpn_sword1` |
| `slash.wav` | a melee hit lands (Sword, Cleave, Whirlwind, Savage Attack) | `General Sounds/Simple Damage Sounds/sfx_damage_hit3` |
| `bash.wav` | a blunt hit lands (Shield Bash, Charge, slime Bash) | `Weapons/Melee/sfx_wpn_punch4` |
| `shoot.wav` | a bow attack is loosed | `Weapons/Melee/sfx_wpn_sword2` (a high whoosh reads as an arrow; the gunshots don't) |
| `arrow_hit.wav` | an arrow lands | `General Sounds/Impacts/sfx_sounds_impact7` |
| `cast.wav` | a spell starts | `General Sounds/High Pitched Sounds/sfx_sounds_high2` |
| `explosion.wav` | Fireball lands | `Explosions/Short/sfx_exp_short_hard4` |
| `burst.wav` | Frost Nova, Radiance, Smite, Gust of Wind land | `Explosions/Short/sfx_exp_short_soft1` |
| `zap.wav` | Zap, Lightning Lance, Ray of Frost, Hex and other spells land | `Weapons/Lasers/sfx_wpn_laser1` |
| `poison.wav` | Spit and Poison Spray land | `General Sounds/Interactions/sfx_sounds_interaction22` |
| `debuff.wav` | Hold Person and Hunter's Mark land | `General Sounds/Negative Sounds/sfx_sounds_negative2` |
| `heal.wav` | a heal lands, or Regen ticks | `General Sounds/Positive Sounds/sfx_sounds_powerup3` |
| `buff.wav` | Bless, Brace, Shield of Faith and other buffs land | `General Sounds/Positive Sounds/sfx_sounds_powerup10` |
| `teleport.wav` | Misty Step | `Movement/Portals and Transitions/sfx_movement_portal5` |
| `hurt.wav` | Poison or Bleed ticks | `General Sounds/Simple Damage Sounds/sfx_damage_hit8` |
| `death_enemy.wav` | an enemy is knocked out | `Death Screams/Alien/sfx_deathscream_alien2` |
| `death_ally.wav` | a party member is knocked out | `Death Screams/Human/sfx_deathscream_human9` |
| `stunned.wav` | a stunned fighter loses its turn | `General Sounds/Negative Sounds/sfx_sounds_error1` |
| `turn.wav` | a party member's turn starts | `General Sounds/Simple Bleeps/sfx_sounds_Blip9` |
| `step.wav` | each cell walked, exploring or in a fight | `Movement/Footsteps/sfx_movement_footsteps1a` |
| `dice_land.wav` | each die hits the table | `General Sounds/Impacts/sfx_sounds_impact3` |
| `dice_total.wav` | the roll's total shows | `General Sounds/Interactions/sfx_sounds_interaction1` |
| `encounter.wav` | a fight starts | `General Sounds/Alarms/Alarms/sfx_alarm_loop6` |
| `xp.wav` | XP is shared out after a win | `General Sounds/Coins/sfx_coin_cluster3` |
| `level_up.wav` | a party member levels up | `General Sounds/Fanfares/sfx_sounds_fanfare1` |
| `stairs.wav` | the party goes down to a new floor | `Movement/Climbing Stairs/sfx_movement_stairs4a`, `6a`, `1a`, `1b` joined 0.12 s apart, +6 dB |
| `dialogue.wav` | each dialogue line | `General Sounds/Simple Bleeps/sfx_sounds_Blip7` |
| `pause_in.wav` / `pause_out.wav` | pausing / resuming | `General Sounds/Pause Sounds/sfx_sounds_pause4_in` / `_out` |
| `ui_click.wav` | any button is pressed | `General Sounds/Menu Sounds/sfx_menu_select1` |
| `ui_move.wav` | moving focus with keys or pad, dragging the effects slider | `General Sounds/Menu Sounds/sfx_menu_move2` |
| `ui_error.wav` | a walk is refused ("No clear route") | `General Sounds/Negative Sounds/sfx_sounds_error4` |

## Credits text

- Sound effects from "The Essential Retro Video Game Sound Effects Collection [512 sounds]" by
  Juhani Junkala (CC0) - https://opengameart.org/content/512-sound-effects-8-bit-style

## License

CC0 (public domain), as stated on the OpenGameArt page and in the pack's `INFO.txt`: "You can do
anything you want with these sounds." Credit isn't required; it's given anyway.
