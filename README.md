# Godot Zombie Game

A co-op online first-person zombie shooter made with Godot 4.7.
You and up to 7 friends hold out in an abandoned town at night against
endless waves of zombies that keep getting harder. How far can you get?

See [docs/ROADMAP.md](docs/ROADMAP.md) for what's built and what's planned.

## How to run it

1. Open Godot (`C:\Godot\Godot_v4.7.2-stable_win64.exe`).
2. Click **Import**, pick this folder's `project.godot`, then **Import & Edit**.
3. Press **F5** (or the ▶ button at the top right) to play.

## Playing with friends

Everyone needs a copy of the game (this project, or an exported `.exe` later).

- **Host:** type your name and click **Host a game**. The screen shows your
  address for friends to use.
- **Join:** type the host's address in **Friend's address** and click **Join game**.

Which address to use:

- **Same house / same Wi-Fi:** use the host's local address (like `192.168.1.20`).
  Works straight away.
- **Over the internet:** the easiest way is for everyone to install
  [Tailscale](https://tailscale.com) (free). It puts you all on one private
  network; then join with the host's Tailscale address (`100.x.x.x`).
  The other way is to set up *port forwarding* on the host's router for
  **UDP port 24565** and join with the host's public IP address.
  (Joining without any of this is planned for later; see the roadmap.)
- **Testing alone:** in Godot, go to **Debug → Customize Run Instances**, turn on
  **Enable Multiple Instances**, set it to 2, and press F5. Host in one window
  and join `127.0.0.1` in the other.

## Controls

| Key | Action |
| --- | --- |
| WASD | Move |
| Shift | Sprint |
| Space | Jump |
| Mouse | Aim, left click to shoot |
| R | Reload |
| 1–6 / mouse wheel | Switch gun |
| E | Use the Mystery Crate (950 points) / hold near a downed friend to revive |
| Tab | Scoreboard |
| Esc | Menu (frees the mouse) |

## Game modes

The host picks the mode on the **Play** tab before hosting. Friends who join play whatever the host picked.

- **Story: Hollow Creek.** 3 chapters to play through together. A ranger on the
  radio guides you through objectives: find things, collect items, hold an area,
  survive, and fight two bosses. If everyone goes down, you restart from the
  current objective. Finishing a chapter unlocks the next one. The whole story is
  written in `scripts/story.gd`, so it's easy to change or extend.
- **Endless Waves.** Waves keep coming and keep getting harder. Each one has more
  zombies, and they're faster and tougher. **Runners** show up from wave 2 and
  **Brutes** from wave 4, with lots of them every 5th wave. Your best wave is saved.

In both modes:

- Headshots do double damage. Hits and kills earn points, and headshot kills earn more.
- Spend points at the **Mystery Crate** in the middle of the map for a random gun.
- At 0 health you're **down**, not dead. A friend can hold **E** next to you to revive you.
  After 30 seconds you bleed out and sit out until the next wave or objective.

## Levels, upgrades and customization

Your progress is saved on your own PC and comes with you into anyone's game.

- **XP and levels:** earn XP for kills (more for headshots), surviving waves,
  reviving friends, finishing objectives, killing bosses and finishing chapters.
  Every level gives you **1 skill point**.
- **Upgrades tab:** spend skill points on Vitality (health), Swift Feet (speed),
  Quick Hands (reload), Thick Skin (less damage), Field Medic (faster revives)
  and Deep Pockets (more starting points). You can reset them at any time.
- **Gun levels:** every gun levels up as you get kills with it (up to level 10):
  more damage, a bigger magazine and a faster reload. Higher levels unlock gun colours.
- **Character tab:** choose your shirt, pants and skin colour, a hat, face gear
  and a backpack. More gear unlocks as you level up. Other players see your look.

## Sound and music

Every sound effect and both music tracks are made from scratch by
`tools/make_sounds.gd` (no recordings), and saved as `.wav` files in `audio/`.

- The music has a calm, eerie layer and a drums-and-bass action layer that fades in
  when zombies are attacking (and goes all-out for bosses).
- To **change** a sound, edit `tools/make_sounds.gd` and run:
  `C:\Godot\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/make_sounds.gd`
- To **replace** a sound with your own, put a `.wav` with the same name in `audio/`.
- Volume and mouse sensitivity are on the **Settings** tab.

## 3D models

The zombies and guns are 3D models in `assets/models/` (`.glb` files, a
standard 3D format). They're built by `tools/make_models.gd` out of simple
shapes, so nothing was downloaded.

- Zombies: two kinds of Walker, a skinny Runner, a big Brute, The Butcher (apron
  and cleaver) and Patient Zero (hospital gown, glowing veins). They walk with a
  limp, sway, reach for you when they attack, and fall over when they die.
- Guns: each of the 6 guns has its own model, held in your hands in first person.
  Other players see the gun you're holding. Gun colours still apply.
- Survivors: built in `scripts/character_model.gd` (so your colours and gear can
  change them). Other players walk, look up and down, and hold their gun with both hands.
- To **change** a zombie or gun model, edit `tools/make_models.gd` and run:
  `C:\Godot\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/make_models.gd`
- To **replace** a model with one you made in Blender, save it as a `.glb` with the
  same name. Zombies need joints with the same names (Hips, Spine, Head, ArmL,
  ForearmL, ArmR, ForearmR, LegL, ShinL, LegR, ShinR) for the animation to work;
  guns need `Muzzle` and `Foregrip` points.

## How the code is organised

Everything is in `scripts/`; the only scene is `scenes/main.tscn`.

| File | What it does |
| --- | --- |
| `main.gd` | Starts everything and connects the menu, HUD and network |
| `menu.gd` | Main menu: Play, Character, Upgrades and Settings tabs |
| `profile.gd` | Your saved progress: level, XP, upgrades, gun levels, look |
| `story.gd` | The story: chapters, objectives and radio lines |
| `character_model.gd` | Builds a survivor from their chosen look (add new hats here) |
| `network.gd` | Hosting/joining, and the controls (key bindings) |
| `director.gd` | The host's game rules: story and endless modes, points, XP, health, reviving, crate, shots |
| `player.gd` | A survivor: movement, camera, guns, ammo |
| `zombie.gd` | A zombie: chasing, attacking, the zombie types |
| `weapons.gd` | Stats for every gun (edit to rebalance) |
| `world_builder.gd` | Builds the map |
| `hud.gd` | On-screen info while playing, radio messages, in-game menu |
| `fx.gd` | Simple shapes, bullet tracers and impacts |
| `sound.gd` | Plays sound effects and the layered music |
| `tools/make_sounds.gd` | Generates every sound and music track into `audio/` |
| `tools/make_models.gd` | Builds the zombie and gun 3D models into `assets/models/` |

The host's computer is in charge of zombies, health and points. Each player's
own computer moves their survivor and sends shots to the host, which works out
what they hit.

For testing there are command-line options, e.g.
`Godot_v4.7.2-stable_win64_console.exe --path . -- --host --bot --quit-after=30`
(see the top of `main.gd`). Add `--profile=test` so tests don't touch your real save.
