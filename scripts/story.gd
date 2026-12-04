extends RefCounted
## STORY MODE: "Hollow Creek"
##
## The whole story lives here as data, so you can rewrite it without
## touching any game code. Each chapter has:
##   title, difficulty (how tough zombies are, like a wave number),
##   intro  - radio lines played before the first objective
##   steps  - the objectives, in order
##   outro  - lines played when the chapter is finished
##
## A line is [speaker, text]. An empty speaker means narration.
##
## Step types:
##   "reach"   - get anyone to `pos` (within `radius`)
##   "hold"    - stay within `radius` of `pos` for `time` seconds in total
##   "collect" - walk over every position in `items`
##   "survive" - stay alive for `time` seconds
##   "boss"    - kill the boss `boss` (a zombie type) called `name`, which appears at `pos`
## Every step also has:
##   text     - what the objective says on screen
##   say      - (optional) radio lines when the step starts
##   pressure - seconds between zombie spawns (lower = more zombies)
##   max      - most zombies alive at once (more are added per extra player)

# Story locations on the map (world_builder.gd builds props at these).
const RADIO := Vector3(-12.5, 0, -13.5)
const GENERATOR := Vector3(13, 0, 12.6)
const TOWER := Vector3(29, 0, -12)
const HATCH := Vector3(-25.5, 0, 9.5)
const GATE := Vector3(32, 0, 9)

const CHAPTERS := [
	{
		"title": "Lights Out",
		"difficulty": 2,
		"intro": [
			["", "Hollow Creek. Three nights since the sirens stopped."],
			["", "Your group is all that's left in the town square."],
			["Radio", "*kssshh* ...anyone... can anyone... *kssh*"],
		],
		"steps": [
			{"type": "reach", "text": "Find the crackling radio", "pos": RADIO, "radius": 3.0,
				"pressure": 4.0, "max": 6},
			{"type": "hold", "text": "Tune the radio (stay close to it)", "pos": RADIO, "radius": 3.5, "time": 15.0,
				"pressure": 2.6, "max": 10,
				"say": [["Radio", "...is anyone out there? Keep tuning, I'm losing you..."]]},
			{"type": "collect", "text": "Find the fuel cans",
				"items": [Vector3(-24, 0, -5), Vector3(5, 0, 28), Vector3(24, 0, -6)],
				"pressure": 2.5, "max": 12,
				"say": [
					["Ranger Hale", "This is Ranger Hale, up at the old ranger station. Good to hear somebody breathing down there."],
					["Ranger Hale", "Your power's out, and those things hunt in the dark. Get the town generator running. You'll need fuel."],
				]},
			{"type": "hold", "text": "Refuel the generator", "pos": GENERATOR, "radius": 3.5, "time": 20.0,
				"pressure": 2.0, "max": 14,
				"say": [["Ranger Hale", "That's the last can. Generator's by the east houses. It's noisy work, so they'll come running."]]},
			{"type": "survive", "text": "Hold out while the lights warm up", "time": 40.0,
				"pressure": 1.2, "max": 18,
				"say": [["Ranger Hale", "Hear that hum? The lights need a minute. Don't let them through!"]]},
		],
		"outro": [
			["Ranger Hale", "Lights are on. Nice work, survivors."],
			["Ranger Hale", "Rest while you can. Tomorrow we find you a way out of this town."],
		],
	},
	{
		"title": "Static",
		"difficulty": 5,
		"intro": [
			["Ranger Hale", "Bad news. My radio can't reach the city from up here."],
			["Ranger Hale", "The relay tower on the east side could boost the signal, but it's been stripped. Scavenge the parts."],
		],
		"steps": [
			{"type": "collect", "text": "Find the antenna parts",
				"items": [Vector3(-30, 0, -28), Vector3(12, 0, -30), Vector3(-10, 0, 30), Vector3(30, 0, 28)],
				"pressure": 2.2, "max": 14},
			{"type": "reach", "text": "Bring the parts to the relay tower", "pos": TOWER, "radius": 3.5,
				"pressure": 2.0, "max": 14,
				"say": [["Ranger Hale", "That's everything. Get to the tower."]]},
			{"type": "hold", "text": "Rewire the tower", "pos": TOWER, "radius": 4.0, "time": 30.0,
				"pressure": 1.5, "max": 16},
			{"type": "boss", "text": "Kill The Butcher", "boss": "butcher", "name": "The Butcher",
				"pos": Vector3(31, 0, -31), "pressure": 3.0, "max": 10,
				"say": [
					["???", "*kssh* ...Hale, stop! Don't broadcast! Not until they've seen what's under the graveyard..."],
					["Ranger Hale", "Who was that? ...Never mind. Something BIG just came over the north wall. It's heading your way!"],
				]},
		],
		"outro": [
			["Ranger Hale", "It's down. The signal went out. A chopper is coming at dawn."],
			["Ranger Hale", "That voice on the radio... I knew her. Dr. Ines Marlow, from the county clinic."],
			["Ranger Hale", "She was the first one taken. Three nights ago."],
		],
	},
	{
		"title": "Hollow Ground",
		"difficulty": 8,
		"intro": [
			["Dr. Marlow", "I'm not dead. Not yet. I'm sealed in the old quarantine bunker under the graveyard."],
			["Dr. Marlow", "This all started down here. And the thing that started it is still down here with me."],
		],
		"steps": [
			{"type": "reach", "text": "Find the bunker hatch in the graveyard", "pos": HATCH, "radius": 3.0,
				"pressure": 2.0, "max": 14},
			{"type": "hold", "text": "Pry the hatch open", "pos": HATCH, "radius": 3.5, "time": 20.0,
				"pressure": 1.3, "max": 18,
				"say": [["Dr. Marlow", "Hurry. I can hear it moving."]]},
			{"type": "boss", "text": "Kill Patient Zero", "boss": "patient_zero", "name": "Patient Zero",
				"pos": Vector3(-24, 0, 9.5), "pressure": 2.2, "max": 12,
				"say": [["Dr. Marlow", "It's awake. It's coming up! Patient Zero. If it leaves this town, nothing will stop it!"]]},
			{"type": "reach", "text": "Run to the east gate", "pos": GATE, "radius": 4.0,
				"pressure": 1.5, "max": 16,
				"say": [["Ranger Hale", "The chopper's early! It's landing at the east gate. MOVE!"]]},
			{"type": "hold", "text": "Hold the gate until the chopper lands", "pos": GATE, "radius": 5.0, "time": 25.0,
				"pressure": 0.9, "max": 22},
		],
		"outro": [
			["", "The chopper lifts off as the sun breaks over Hollow Creek."],
			["Dr. Marlow", "We stopped it here... but the bunker's sample freezer was empty."],
			["Dr. Marlow", "Someone got out with the samples before we did."],
			["", "TO BE CONTINUED..."],
		],
	},
]


## How long a list of radio lines takes to show, in seconds.
static func lines_duration(lines: Array) -> float:
	var total := 0.0
	for line in lines:
		total += line_duration(line)
	return total


static func line_duration(line: Array) -> float:
	return 2.0 + str(line[1]).length() / 22.0
