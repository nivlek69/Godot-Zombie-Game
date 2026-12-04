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

## How the game plays

- Waves start after a short break. Each wave has more zombies, and they're faster and tougher.
- **Walkers** are the basic zombie. **Runners** (from wave 2) are fast but weak.
  **Brutes** (from wave 4, lots of them every 5th wave) are slow and very tough.
- Headshots do double damage. Hits and kills earn points, and headshot kills earn more.
- Spend points at the **Mystery Crate** in the middle of the map for a random gun.
- At 0 health you're **down**, not dead. A friend can hold **E** next to you for 3 seconds
  to revive you. After 30 seconds you bleed out and sit out until the next wave.
- If everyone is down, the game is over and a new one starts. Your best wave is saved.

## How the code is organised

Everything is in `scripts/`; the only scene is `scenes/main.tscn`.

| File | What it does |
| --- | --- |
| `main.gd` | Starts everything, the menu buttons, the HUD updates |
| `network.gd` | Hosting/joining, and the controls (key bindings) |
| `director.gd` | The host's game rules: waves, points, health, reviving, crate, shots |
| `player.gd` | A survivor: movement, camera, guns, ammo |
| `zombie.gd` | A zombie: chasing, attacking, the zombie types |
| `weapons.gd` | Stats for every gun (edit to rebalance) |
| `world_builder.gd` | Builds the map |
| `hud.gd` | Menus and on-screen info |
| `fx.gd` | Simple shapes, bullet tracers and impacts |

The host's computer is in charge of zombies, health and points. Each player's
own computer moves their survivor and sends shots to the host, which works out
what they hit.

For testing there are command-line options, e.g.
`Godot_v4.7.2-stable_win64_console.exe --path . -- --host --bot --quit-after=30`
(see the top of `main.gd`).
