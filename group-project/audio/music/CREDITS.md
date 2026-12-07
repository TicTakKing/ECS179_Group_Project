# Music

One file per game state, played by `AudioManager` (`common/scripts/autoloads/audio_manager.gd`).
Each track is a 60-100 s section of the original, cut so it loops seamlessly, levelled to
-18 LUFS and encoded as Ogg Vorbis (q6, 44.1 kHz).

| File | Plays during | Track | Artist | Section used | License |
|---|---|---|---|---|---|
| `menu.ogg` | title screen | Just a Bit of Skyrim | AdhesiveWombat | 0:53.5 - 2:05.5 | free for non-commercial games, credit required |
| `exploration.ogg` | exploring, and quieter under dialogue | Perception (its slow intro, before the drop) | AdhesiveWombat | 0:53.8 - 1:43.3, with the intro's build-up evened out so the volume stays level | free for non-commercial games, credit required |
| `combat.ogg` | regular fights | Underclocked | Eric Skiff (album *Resistor Anthems*) | 0:44.5 - 2:21.1 | CC BY 3.0 |
| `boss.ogg` | boss fights | A Night Of Dizzy Spells | Eric Skiff (album *Resistor Anthems*) | 0:37.5 - 1:39.3 | CC BY 3.0 |
| `victory.ogg` | after beating the boss | Kelp | AdhesiveWombat | 1:05.5 - 2:12.7 | free for non-commercial games, credit required |
| `game_over.ogg` | after losing a fight (plays once) | Game Over - Diamond Dust | NBJDLukasAbsolute | whole track, 2 s fade added at the end | CC0 (public domain) |

## Credits text

- Music by AdhesiveWombat - https://soundcloud.com/adhesivewombat
- "Underclocked" and "A Night Of Dizzy Spells" by Eric Skiff, from *Resistor Anthems*,
  licensed CC BY 3.0 - https://ericskiff.com/music/
- "Game Over - Diamond Dust" by NBJDLukasAbsolute (CC0, credit not required but given) -
  https://opengameart.org/content/game-over-diamond-dust

## Sources and licenses

- **AdhesiveWombat:** his SoundCloud page allows use in non-commercial games with credit;
  commercial games need permission from him. This is a class project, so non-commercial.
- **Eric Skiff, Resistor Anthems:** released under Creative Commons Attribution 3.0, which
  allows any use with credit (https://www.nycresistor.com/?p=1919).

- **Diamond Dust:** CC0 on OpenGameArt. Fetched online because nothing in the local library is
  a short, dark ending piece. It was made as a loop but its seam clicks, so it plays once.

Local tracks came from Vijit's music library; online tracks only fill slots nothing local fit.
