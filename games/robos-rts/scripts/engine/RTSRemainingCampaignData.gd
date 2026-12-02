extends RefCounted

# Indices are append-only so existing campaign saves and replays remain valid.
const FIRST := 14
const MISSIONS := [
	{"id": "campaign-cinder-haven", "title": "Cinder Haven", "brief": "Contain the spreading infestation and save the uninfected settlements."},
	{"id": "campaign-colossus-run", "title": "Colossus Run", "brief": "Escort the stolen Goliath through five Directorate bases."},
	{"id": "campaign-airwave-coup", "title": "Airwave Coup", "brief": "Use the surprise assault, then seize three broadcast towers."},
	{"id": "campaign-beneath-glass", "title": "Beneath the Glass", "brief": "Breach the secret laboratory and escape its awakened experiment."},
	{"id": "campaign-echoes-stone", "title": "Echoes in Stone", "brief": "Guide Seer Neral to three shrines and escape the pursuing Brood."},
	{"id": "campaign-false-sanctuary", "title": "False Sanctuary", "brief": "Free three imprisoned keepers before the revenant drains your base."},
	{"id": "campaign-swarm-memory", "title": "Memory of the Swarm", "brief": "Reclaim the Concord base and let Neral read four ancient tendrils."},
	{"id": "campaign-last-light", "title": "Last Light", "brief": "Preserve the archive and make a final stand against the endless swarm."},
	{"id": "campaign-broken-archive", "title": "Broken Archive", "brief": "Destroy three data cores before the Brood Matriarch reaches them."},
	{"id": "campaign-fireline", "title": "Fireline", "brief": "Move your base ahead of the firestorm and recover the sealed relic."},
	{"id": "campaign-rift-silence", "title": "Rift of Silence", "brief": "Break the distortion fields and take the relic with your capital ships."},
	{"id": "campaign-cinderfall", "title": "Cinderfall Landing", "brief": "Rescue scattered landing parties and break the siege of Marshal Arden."},
	{"id": "campaign-into-deep", "title": "Into the Deep", "brief": "Lead four specialists through the tunnels and arm three seismic charges."},
	{"id": "campaign-skybreaker", "title": "Skybreaker", "brief": "Destroy four cooling towers and evacuate each collapsing platform."},
	{"id": "campaign-last-charge", "title": "The Last Charge", "brief": "Defend the relic as it charges, and repel the Matriarch's assaults."},
]
const CREDITS := [125000, 120000, 120000, 125000, 0, 0, 0, 0, 150000, 120000, 125000, 0, 0, 0, 0]
const PREREQUISITES := [4, 8, 15, 16, 10, 18, 19, 20, 10, 22, 23, 24, 25, 25, 25]
const BRANCHES := ["Colonies", "Directorate", "Directorate", "Directorate", "Prophecy", "Prophecy", "Prophecy", "Prophecy", "Relics", "Relics", "Relics", "Finale", "Finale", "Finale", "Finale"]
const INTEL := [
	"Optional: Stop the infection carriers before they reach the remaining settlements.",
	"Optional: Destroy the experimental skyship and collect three tissue samples. Keep repair crews with the Goliath.",
	"Optional: Destroy the isolated science facility and recover its secret documents.",
	"Optional: Collect the experimental specimens. Keep Vale alive and reach the extraction ship.",
	"Optional: Destroy three Brood nests. Neral must survive and read all three shrines.",
	"Optional: Activate two forgotten sanctuaries. The revenant returns until all keepers are free.",
	"Optional: Power both dormant gates. Neral must reach each tendril.",
	"Optional: Protect the archive for 25 minutes. Meet the enemy kill quota before the final overrun.",
	"Optional: Rescue stranded crews and kill the behemoth. Aircraft can cross the flooded city.",
	"Optional: Recover four relics ahead of the moving fire front. Lift structures to relocate.",
	"Optional: Free four captive Concord squads. Heavy hulls survive the distortion fields longest.",
	"Optional: Rescue the landing parties before their distress beacons expire.",
	"Optional: Rescue the trapped soldiers. All four specialists must survive.",
	"Optional: Destroy the Brood sky leviathan. Leave each platform before its cooling system fails.",
	"The tunnel or sky operation you last completed determines the remaining enemy threat. Use the relic's Nova carefully.",
]
const UNLOCKS := [
	{"units": [], "structures": [], "research": []},
	{"units": ["atlas_walker"], "structures": ["vehicle_armory"], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": ["rampart_transport"], "structures": [], "research": []},
	{"units": ["night_harrier"], "structures": [], "research": []},
	{"units": ["dreadnought"], "structures": ["ignition_core"], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
]

static func lock_reason(index: int, completed: Array[String], missions: Array, secret: bool) -> String:
	var local := index - FIRST
	var prerequisite: Dictionary = missions[PREREQUISITES[local]]
	if prerequisite.id not in completed:
		return "Complete " + prerequisite.title
	if index == 17 and not secret:
		return "Recover the secret documents in Airwave Coup"
	if index == 28 and not (missions[26].id in completed or missions[27].id in completed):
		return "Complete Into the Deep or Skybreaker"
	if index in [15, 22, 23, 25]:
		var minimum := {15: 8, 22: 11, 23: 14, 25: 18}
		if completed.size() < minimum[index]:
			return "Complete %d more operations" % (minimum[index] - completed.size())
	return ""
