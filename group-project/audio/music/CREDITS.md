# Music

One file per game state, played by `AudioManager` (`common/scripts/autoloads/audio_manager.gd`).
Every track is a seamless loop (except game over, which plays once), levelled to -18 LUFS and
encoded as Ogg Vorbis (q6, 44.1 kHz). The style is dark 8-bit chiptune.

| File | Plays during | Track | Artist | Section used | License |
|---|---|---|---|---|---|
| `menu.ogg` | title screen | Just a Bit of Skyrim | AdhesiveWombat | 0:53.5 - 2:05.5 | free for non-commercial games, credit required |
| `exploration.ogg` | exploring, and quieter under dialogue | Dark 8bit song | sauer2 | 0:19.4 - 0:57.7, cut into a seamless loop | CC0 (public domain) |
| `combat.ogg` | regular fights | Mercury (from *NES Shooter Music*) | SketchyLogic | whole track (made as a loop) | CC0 (public domain) |
| `boss.ogg` | boss fights | BossMain (from *NES Shooter Music*) | SketchyLogic | whole track (made as a loop) | CC0 (public domain) |
| `victory.ogg` | after beating the boss | Kelp | AdhesiveWombat | 1:05.5 - 2:12.7 | free for non-commercial games, credit required |
| `game_over.ogg` | after losing a fight (plays once) | Game Over - Diamond Dust | NBJDLukasAbsolute | whole track, 2 s fade added at the end | CC0 (public domain) |

## Credits text

- Music by AdhesiveWombat - https://soundcloud.com/adhesivewombat
- "Dark 8bit song" by sauer2 (CC0) - https://opengameart.org/content/dark-8bit-song
- "Mercury" and "BossMain" by SketchyLogic, from *NES Shooter Music* (CC0) -
  https://opengameart.org/content/nes-shooter-music-5-tracks-3-jingles
- "Game Over - Diamond Dust" by NBJDLukasAbsolute (CC0) -
  https://opengameart.org/content/game-over-diamond-dust

CC0 tracks don't require credit; it's given anyway.

## Sources and licenses

- **AdhesiveWombat** (Vijit's local library): his SoundCloud page allows use in non-commercial
  games with credit; commercial games need his permission. This is a class project.
- **OpenGameArt tracks:** each page lists CC0. They were fetched because nothing in the local
  library was dark, chiptune and the right energy: the exploration slot went Overdrive ->
  Perception -> 8-Bit Explorer Theme, all too upbeat or not chiptune; Eric Skiff's
  Underclocked wasn't intense enough for fights.
- **Diamond Dust** was made as a loop but its seam clicks, so it plays once.
