# Godot Zombie Game

A co-op online first-person zombie shooter made with Godot 4.7.
Play solo (with up to 3 AI teammates if you like), or with up to 7 friends, and hold out in an abandoned town at night against
endless waves of zombies that keep getting harder. How far can you get?

See [docs/ROADMAP.md](docs/ROADMAP.md) for what's built and what's planned.

## How to run it

1. Open Godot (`C:\Godot\Godot_v4.7.2-stable_win64.exe`).
2. Click **Import**, pick this folder's `project.godot`, then **Import & Edit**.
3. Press **F5** (or the ▶ button at the top right) to play.

## Playing solo

Click **Play Solo** on the Play tab. Pick the game mode, and how many
**AI teammates** (0 to 3) should come along. Nothing goes online.

- **Esc really pauses** the game when you play solo.
- **Self-revive:** if nobody can help you, you get back up on your own after
  6 seconds. You can do this 3 times per game (3 more each story chapter).
  The count is shown above your ammo.
- **AI teammates** (Rosa, Dex and Mags) follow you and fight like a decent
  player: they shoot the zombies closest to you first, spread their fire
  instead of all shooting the same zombie, aim for the head, reload when it's
  quiet, knife zombies that get too close and throw grenades into big crowds
  (never near you). If you go down they clear the zombies around you first,
  then revive you (straight away if you're about to bleed out). When only a
  few zombies are left and nobody can see them, they go and find them.
  They don't buy things or level up.
- **Better guns as waves go up:** AI teammates find better guns as the game
  gets harder, and hit a little harder each wave (from 60% of your damage on
  wave 1 up to 90%, so you still matter). In story mode the chapter counts.

  | Wave | Rosa | Dex | Mags |
  | --- | --- | --- | --- |
  | 1 | Assault Rifle | Shotgun | SMG |
  | 4 | | | Assault Rifle |
  | 6 | | Hand Cannon | |
  | 8 | LMG | | |
  | 12 | | | LMG |
  | 14 | | LMG | |

  Change `BOT_GUN_LADDER` at the top of `scripts/director.gd` to give them
  other guns.
- **Solo balance:** doors and perks cost 25% less and you earn 25% more points.
  Alone, waves have 20% fewer zombies. Each AI teammate adds a few more.

To make the AI teammates better or worse, change the numbers at the top of
scripts/bot_brain.gd (reaction time, aim, how fast they shoot).

## Playing with friends

Everyone needs a copy of the game (this project, or an exported `.exe` later).

- **Host:** type your name and click **Host online game**. The screen shows your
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
| Mouse | Look around, left click to shoot |
| Right click (hold) | Aim down the sights: zoom in, steadier shots, slower walking |
| R | Reload |
| 1–6 / mouse wheel | Switch gun |
| E | Buy (crate, doors, guns on pedestals, perk machines) / hold near a downed friend to revive |
| G | Throw a grenade |
| V | Knife attack |
| F | Flashlight on / off |
| Left click (while out) | Switch which teammate you're watching |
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

## How it feels

- **Hits**: blood sprays from zombies, they jerk back when shot, and kills
  leave a pool of blood. Missed shots kick up dust and sparks.
- **Guns**: a muzzle flash and recoil kick, the gun sways as you turn, lowers
  when you sprint, and dips when you land. Reloads tilt the gun and slap the
  magazine in, the shotgun loads shells one by one and pumps after each shot,
  and switching guns brings the new one up from below.
- **Screen shake** from explosions, big guns and getting hit.
- **Online**: other players and zombies glide smoothly between network updates,
  so they don't stutter over the internet and use less data.
- **Settings tab**: field of view (60 to 100) and graphics quality (Low, Medium,
  High). Use Low if the game is slow on your PC.

## Spending points in a run

You earn points by hitting and killing zombies. Spend them on:

- **Mystery Crate** (middle of town, 950): a random gun.
- **Doors** in the north and south walls open new areas, each with
  its own zombies, a gun and a perk machine:
  - **Chapel Yard**, 1000
  - **Clinic Lot**, 1250
- **Guns on pedestals**: SMG (1000, in town), Assault Rifle (1500, Chapel Yard),
  Shotgun (1200, Clinic Lot). Use one again to buy ammo for that gun at half price.
- **Perk machines**: you keep a perk until you go down.

  | Perk | Price | What it does | Where |
  |---|---|---|---|
  | Quick Hands | 2000 | Reload twice as fast | In town |
  | Fast Feet | 1500 | Run 15% faster | In town |
  | Rapid Fire | 2000 | Shoot 33% faster | Chapel Yard |
  | Iron Hide | 2500 | +60% health | Clinic Lot |

Also in a run:

- **Power-ups** sometimes drop from zombies. Walk over one to grab it for
  the whole team:
  - **Max Ammo** fills every gun and gives grenades.
  - **Double Points** and **Insta-Kill** last 30 seconds.
  - **Nuke** kills every zombie (not bosses) and gives everyone 400 points.
- **Grenades** (G): you get 2 at the start of each wave or objective, and can carry up to 4.
- **Knife** (V): a strong close-up hit for when zombies get too near.
- **Watching your team**: if you bleed out, you watch a teammate until you're
  back. Click to switch who you're watching.

Prices, places and power-up chances are in `scripts/shop.gd`.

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

## Graphics

The town is meant to look like a real place at night, all made in code
(no downloaded textures):

- **Realistic surfaces**: wet asphalt with puddles that reflect the lamps,
  rough concrete, plaster, stone, wood grain and car paint. The textures are
  generated from noise when the game starts (see `scripts/surfaces.gd`).
- **Volumetric fog**: street lamps and flashlights glow through the mist.
- **Flashlights**: everyone carries one (F turns yours off). Only yours casts
  shadows, to keep games with 8 players smooth.
- **Soft shadows, bounce light and reflections**, a night sky with a moon,
  and film-like colour.
- **Rain and thunder**: rain falls around you and shows up in the lamp light
  and your flashlight, splashes on the ground (High and Ultra), soaks every
  surface and thickens the fog. Lightning lights up the town now and then,
  followed by thunder (sooner and louder when it's close). It stops at roofs
  from Medium up. Turn it off in **Settings → Rain and thunder**. The code is
  in `scripts/weather.gd`; the sounds are made by `tools/make_sounds.gd`.
Pick **Settings → Graphics quality** to match your PC:

| Quality | What you get |
| --- | --- |
| Low | No lamp shadows or fog beams, lower resolution, lighter rain |
| Medium | Moon shadows, fog light beams, soft corner shadows |
| High (default) | All soft shadows, puddle reflections, nearby light bounce, smooth edges |
| Ultra | Plus light bouncing around the whole town (needs a strong PC) |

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
| `bot_brain.gd` | Drives an AI teammate in solo games: following, shooting, reviving |
| `director.gd` | The host's game rules: solo and online, story and endless modes, points, XP, health, reviving, crate, shop, power-ups, grenades, knife, shots |
| `player.gd` | A survivor: movement, camera, guns, ammo |
| `zombie.gd` | A zombie: chasing, attacking, the zombie types |
| `weapons.gd` | Stats for every gun (edit to rebalance) |
| `weather.gd` | Rain, splashes, lightning and thunder |
| `surfaces.gd` | Realistic surfaces (asphalt, concrete, wood...) generated from noise |
| `shop.gd` | Doors, guns on pedestals, perk machines and power-ups: prices and places |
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
(see the top of `main.gd`). `--solo=2` starts a solo game with 2 AI teammates, `--start-wave=10` skips ahead, `--quality=3` tries a graphics level. Add `--profile=test` so tests don't touch your real save.
