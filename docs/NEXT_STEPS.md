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

## 2. Make it feel good to play ✅ done

Blood sprays and pools, zombies flinch when shot, dust and sparks on walls,
a real muzzle flash, screen shake, aim down sights (right-click), gun
animations (recoil, sway, reload, switching, shotgun pump), smooth movement
online, and field of view and graphics quality settings. See "How it feels" in the README.

Ideas to build on it later: changing the controls in Settings, a hit
direction arrow when something hits you from behind, and proper animated
magazines (the gun models are one piece right now).

## 3. More to do in a run ✅ done

Doors to two new areas, guns on pedestals, four perk machines, power-ups
(Max Ammo, Double Points, Insta-Kill, Nuke), grenades, a knife, and watching
a teammate when you're out. See "Spending points in a run" in the README.

Ideas to build on it later: a gun upgrade station (spend lots of points to
power up a gun), barricades zombies break through, and more perks.

## Single player ✅ done

A **Play Solo** button (no hosting), a real pause, self-revives, 0 to 3 AI
teammates, and solo balance (fewer zombies, cheaper doors and perks, more
points). See "Playing solo" in the README.

Ideas to build on it later: let AI teammates pick up better guns and buy
perks, give each one a personality (one rushes in, one hangs back), and add
simple commands like "hold here" / "follow me".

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
2. New zombie types, then story chapter 4
3. Easier joining and a lobby screen
