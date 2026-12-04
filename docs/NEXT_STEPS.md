# Improvements and next steps

What the game has now: online co-op for up to 8 players, story mode (3 chapters,
2 bosses), endless waves, 6 guns, XP and levels, upgrades, gun levels and
colours, character customization, sound and music, and 3D models for zombies,
guns and survivors.

This list is in order: the things nearer the top make the biggest difference
for the least work. The bigger long-term plan is in [ROADMAP.md](ROADMAP.md).

## 1. Get it to your friends (do this first)

The game is built to be played with friends, but right now they'd need Godot
installed and a copy of the code.

- **Make a Windows build** (a normal `.exe` your friends can double-click).
  There's no export setup yet (`export_presets.cfg` doesn't exist). In Godot:
  *Project → Export → Add → Windows Desktop*, install the export templates
  when asked, then *Export Project*. Zip the folder and send it.
- **Easier joining.** Joining by IP needs port forwarding or Tailscale (see the
  README). A relay service or Steam lobbies would make joining as simple as
  clicking a friend's name. This is a bigger job, so do it once people are
  actually playing.
- **A lobby screen**: see who's joined, a ready button, and the host picks the
  mode once everyone is in.

## 2. Make it feel good to play

These are the things players notice in the first minute.

- **Hit feedback**: blood puffs when you hit a zombie, a small screen shake when
  you fire big guns or get hit, and a brighter muzzle flash.
- **Aim down sights** with right-click: the gun moves to the middle of the screen,
  the view zooms in a little, and spread gets tighter.
- **Gun animations**: a proper reload (magazine out and in, shotgun shells one by
  one), a pull-out when switching guns, and the shotgun pump after each shot.
  Right now reloading just tilts the gun.
- **Smoother movement online**: other players and zombies are sent every
  frame with no smoothing. Over the internet (not on the same Wi-Fi) they can
  stutter and use a lot of data when there are many zombies. Sending them less
  often and blending between updates would fix both.
- **Settings**: field of view, graphics quality (shadows, fog), and changing
  the controls.

## 3. More to do in a run

These make each game play out differently, which is what keeps people coming back.

- **Power-ups dropped by zombies**: double points, max ammo, instant kill, nuke.
- **Wall-buy guns and doors that cost points**, so the map opens up as you
  play and the team has choices to argue about.
- **Grenades and a melee attack** for when you're out of ammo.
- **Perk machines** you buy during a game, alongside the permanent upgrades.
- **A spectator camera** when you're dead, to watch your friends until the
  next wave or checkpoint.

## 4. More enemies and story

- **New zombie types**: Crawler (low, hard to hit), Spitter (ranged acid),
  Exploder (blows up near you), Screamer (calls more zombies).
- **Endless mode bosses** every 10 waves, using The Butcher and Patient Zero.
- **Story chapter 4 and beyond** on a new map. Chapter 3 ends at the east gate,
  so there's an obvious place to go next.
- **Random events** in endless mode: the lights go out, thick fog, a sudden horde.

## 5. Replay value

- **Difficulty levels** (easy, normal, hard, nightmare) with more XP on harder ones.
- **Challenges** ("reach wave 15 without the crate", "finish chapter 2 with only
  pistols") that unlock gear.
- **More character gear and gun colours** to unlock at higher levels (gear
  currently stops at level 20).
- **More maps**, or a map that's built randomly each game.

## Smaller clean-ups (for whenever)

- `weapons.gd` still has a `size` value for each gun. Nothing uses it now that
  guns have real models, so it can be deleted.
- The host checks that you own the gun you fire, but it trusts your computer for
  ammo and fire rate. That's fine with friends, but a modified game could
  shoot faster. Worth fixing only if you ever open games to strangers.
- Progress (level, XP, upgrades) is saved on each player's own PC, so it can be
  edited by hand. That's also fine among friends.
- Each survivor model is made of many small pieces. If games with 8 players
  start to feel slow, they can be merged the same way the zombie models are.

## Suggested order

1. Windows build, and play a real game with friends
2. Hit feedback, aim down sights, gun animations
3. Power-ups and grenades
4. Smoother online movement (sooner if friends play from far away)
5. New zombie types, then story chapter 4
