extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/hub-scenes.json"))
static var RELIC_MISSIONS: Array = _catalog["RELIC_MISSIONS"]
static var PROPHECY_INDICES: Array = _catalog["PROPHECY_INDICES"]
static var ARMORY_BAY_SLOTS: Array = _catalog["ARMORY_BAY_SLOTS"]
static var ORBIT_PROFILES: Dictionary = _catalog["ORBIT_PROFILES"]
static var MISSION_ORBIT_MAP: Dictionary = _catalog["MISSION_ORBIT_MAP"]
static var EXTENDED_NEWS: Dictionary = _catalog["EXTENDED_NEWS"]

# RTSHubState.gd — 5-Layer State Machine for the Starfall Command Story-Mode Hub:
#   1. Macro Hub Location State: Stage 1 (Vesper Saloon) -> Stages 2-6 (MSV Starfall) -> Stage 7 (Cinderfall Forward Camp)
#   2. Compartment Gating & Tab Alert Badges ("!")
#   3. Exterior Viewport Planetary Skybox & Lighting Binding (Bridge observation window)
#   4. Progressive 3D Unit, Relic, Visitor & Trophy Wall Accumulation
#   5. Ephemeral Per-Mission Character Dialogue & 29-Mission FRN News Queue

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const HubData = preload("res://scripts/engine/RTSCampaignHubData.gd")


# Echoes in Stone, False Sanctuary, Memory of the Swarm, Last Light


static func _load_cfg() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(Campaign._progress_path())
	return cfg

static func _profile_compat() -> Dictionary:
	var camp_obj: Object = Campaign
	if camp_obj.has_method("profile"):
		var res: Variant = camp_obj.call("profile")
		if res is Dictionary:
			return res
	var completed: Array = Campaign.completed_missions()
	var totals: Dictionary = HubData.research_totals()
	return {
		"completed": completed,
		"credits": HubData.credits_available(),
		"brood": int(totals.get("brood", 0)),
		"concord": int(totals.get("concord", 0)),
		"upgrades": HubData.purchased_techs(),
		"mercenaries": HubData.hired_mercenaries(),
		"final_threat": "",
	}

static func snapshot(warp_override: bool = false) -> Dictionary:
	var prof: Dictionary = _profile_compat()
	var completed: Array[String] = Campaign.completed_missions()
	var cfg := _load_cfg()
	var last_id := str(cfg.get_value("hub_state", "last_completed_id", ""))
	if last_id.is_empty() and not completed.is_empty():
		last_id = str(completed.back())

	var defense_done: bool = Campaign.MISSIONS[Campaign.DEFENSE].id in completed
	var cinderfall_landed: bool = "campaign-cinderfall" in completed
	var finale_done: bool = "campaign-last-charge" in completed
	var count := completed.size()

	# 1. Macro Location & 7-Stage Progression
	var macro := "starfall_ship"
	var stage_num := 2
	var stage_title := "STAGE 2  ·  BOARDING MSV STARFALL"
	if not defense_done:
		macro = "vesper_saloon"
		stage_num = 1
		stage_title = "STAGE 1  ·  VESPER OUTPOST SALOON"
	elif cinderfall_landed and not finale_done:
		macro = "cinderfall_camp"
		stage_num = 7
		stage_title = "STAGE 7  ·  CINDERFALL FORWARD TRENCH CAMP"
	else:
		var lab_open := _lab_unlocked(prof)
		if "campaign-fireline" in completed or "campaign-rift-silence" in completed or count >= 18 or finale_done:
			stage_num = 6
			stage_title = "STAGE 6  ·  FLEET ALLIANCE & RELIC ASSEMBLY"
		elif "campaign-vaultbreaker" in completed or count >= 7:
			stage_num = 5
			stage_title = "STAGE 5  ·  BRANCHING OPERATIONS & PROPHECY"
		elif lab_open:
			stage_num = 4
			stage_title = "STAGE 4  ·  XENO-RESEARCH & CONTAINMENT"
		elif count >= 4:
			stage_num = 3
			stage_title = "STAGE 3  ·  CREW & MERCENARIES"

	# 2. Orbit / Exterior Skybox Binding
	var orbit_key: String = "warp_transit" if warp_override else str(MISSION_ORBIT_MAP.get(last_id, "vesper"))
	var orbit: Dictionary = ORBIT_PROFILES.get(orbit_key, ORBIT_PROFILES["vesper"])

	# 3. Progressive Relic Pieces (0..5) & Lab Specimens
	var relic_pieces := 0
	for r_id in RELIC_MISSIONS:
		if r_id in completed:
			relic_pieces += 1
	relic_pieces = mini(5, relic_pieces)
	if cinderfall_landed:
		relic_pieces = 5

	var brood_pts := int(prof.brood)
	var brood_stage := 1
	if "campaign-beneath-glass" in completed or brood_pts >= 6:
		brood_stage = 3
	elif brood_pts >= 3:
		brood_stage = 2

	var lira_present: bool = ("campaign-last-road" in completed) and ("campaign-sanctuary-skies" not in completed) and ("campaign-cinder-haven" not in completed)
	var neral_crystal: bool = "campaign-vaultbreaker" in completed

	var prophecy_avail := 0
	var prophecy_done := 0
	for p_v in PROPHECY_INDICES:
		var p_idx: int = int(p_v)
		if p_idx < 0 or p_idx >= Campaign.MISSIONS.size():
			continue
		var pid: String = str(Campaign.MISSIONS[p_idx].id)
		if pid in completed:
			prophecy_done += 1
		elif Campaign.mission_available(p_idx, completed):
			prophecy_avail += 1

	# 4. Armory Dynamic 3D Unit Spawns
	var armory_units: Array[Dictionary] = []
	for slot_v in ARMORY_BAY_SLOTS:
		var slot: Dictionary = slot_v
		var req := str(slot.requires)
		var unlocked: bool = req in completed
		if str(slot.unit_id) == "rampart_transport" and count >= 6:
			unlocked = true
		var entry: Dictionary = slot.duplicate()
		entry["unlocked"] = unlocked
		armory_units.append(entry)

	var covert_mode := "none"
	if "campaign-glass-knife" in completed:
		covert_mode = "voss_cloak"
	elif "campaign-blackgate" in completed:
		covert_mode = "specter_rig"

	# 5. Cantina Visitors & Trophy Wall
	var voss_in_cantina: bool = ("campaign-redstone-claim" in completed) and ("campaign-glass-knife" not in completed or "campaign-blackgate" in completed)
	var voss_knife_trophy: bool = ("campaign-glass-knife" in completed) and ("campaign-blackgate" not in completed)
	var trophies := {
		"sanctuary_banner": "campaign-sanctuary-skies" in completed,
		"cinder_plaque": "campaign-cinder-haven" in completed,
		"blackgate_sign": "campaign-blackgate" in completed,
		"voss_dagger": voss_knife_trophy,
		"frn_studio_plaque": "campaign-airwave-coup" in completed,
	}

	var arden_comm: bool = stage_num >= 6 and macro == "starfall_ship"

	# 6. Compartment Locks & Alert ("!") Badges
	var locks := {
		"armory": room_lock_reason("armory", prof),
		"bridge": room_lock_reason("bridge", prof),
		"cantina": room_lock_reason("cantina", prof),
		"laboratory": room_lock_reason("laboratory", prof),
	}
	var alerts := _compute_alerts(prof, locks, neral_crystal and prophecy_avail > 0, arden_comm, last_id, cfg)

	return {
		"macro_location": macro,
		"stage_num": stage_num,
		"stage_title": stage_title,
		"completed_count": count,
		"last_completed_id": last_id,
		"saloon_substage": 2 if "campaign-white-ridge" in completed else (1 if "campaign-cut-the-signal" in completed else 0),
		"orbit_key": orbit_key,
		"orbit": orbit,
		"relic_pieces": relic_pieces,
		"brood_stage": brood_stage,
		"lira_present": lira_present,
		"neral_crystal": neral_crystal,
		"prophecy_avail": prophecy_avail,
		"prophecy_done": prophecy_done,
		"armory_units": armory_units,
		"covert_mode": covert_mode,
		"voss_in_cantina": voss_in_cantina,
		"voss_knife_trophy": voss_knife_trophy,
		"trophies": trophies,
		"arden_comm": arden_comm,
		"locks": locks,
		"alerts": alerts,
		"final_threat": str(prof.final_threat),
	}

static func _lab_unlocked(prof: Dictionary) -> bool:
	if Campaign.MISSIONS[Campaign.DEFENSE].id not in prof.completed:
		return false
	if int(prof.brood) > 0 or int(prof.concord) > 0:
		return true
	if "campaign-shattered-shrine" in prof.completed or prof.completed.size() >= 4:
		return true
	return false

static func room_lock_reason(room_id: String, prof: Dictionary = {}) -> String:
	var p: Dictionary = _profile_compat() if prof.is_empty() else prof
	if Campaign.MISSIONS[Campaign.DEFENSE].id not in p.completed:
		if room_id in ["armory", "laboratory"]:
			return "Complete Hold for Dawn to unlock the flagship facilities."
		return ""
	if room_id == "laboratory" and not _lab_unlocked(p):
		return "Recover research samples or complete 4 operations to unlock Lab 01."
	return ""

static func _compute_alerts(prof: Dictionary, locks: Dictionary, has_prophecy: bool, arden_comm: bool, last_id: String, cfg: ConfigFile) -> Dictionary:
	var camp_obj: Object = Campaign
	var hub_obj: Object = HubData
	var has_upg_lock_fn := camp_obj.has_method("upgrade_lock_reason")
	var has_merc_lock_fn := camp_obj.has_method("mercenary_lock_reason")
	var upg_dict: Dictionary = {}
	var maybe_upgs: Variant = hub_obj.get("UPGRADES")
	if maybe_upgs is Dictionary:
		upg_dict = maybe_upgs

	var armory_alert := false
	if str(locks.armory).is_empty():
		if not upg_dict.is_empty() and has_upg_lock_fn:
			for upg_id in upg_dict:
				var u: Dictionary = upg_dict[upg_id]
				if not u.has("track") and str(camp_obj.call("upgrade_lock_reason", upg_id, prof)).is_empty():
					armory_alert = true
					break
		else:
			for cat in HubData.ARMORY_CATEGORIES:
				for unit_entry in cat.units:
					for upg in unit_entry.upgrades:
						if str(upg.id) not in prof.upgrades and int(prof.credits) >= int(upg.cost):
							armory_alert = true
							break
					if armory_alert:
						break
				if armory_alert:
					break

	var lab_alert := has_prophecy
	if str(locks.laboratory).is_empty() and not lab_alert:
		if not upg_dict.is_empty() and has_upg_lock_fn:
			for upg_id in upg_dict:
				var u: Dictionary = upg_dict[upg_id]
				if u.has("track") and str(camp_obj.call("upgrade_lock_reason", upg_id, prof)).is_empty():
					lab_alert = true
					break
		else:
			var perks := HubData.selected_lab_perks()
			for track_key in HubData.LAB_TRACKS:
				var tiers: Array = HubData.LAB_TRACKS[track_key].tiers
				for t_i in tiers.size():
					var tier: Dictionary = tiers[t_i]
					if not perks.has("%s_%d" % [track_key, t_i]) and int(prof.get(track_key, 0)) >= int(tier.points):
						lab_alert = true
						break
				if lab_alert:
					break

	var cantina_alert := false
	if str(locks.cantina).is_empty():
		for offer_v in HubData.MERCENARIES:
			var offer: Dictionary = offer_v
			var m_id := str(offer.id)
			var m_locked := str(camp_obj.call("mercenary_lock_reason", m_id, prof)) if has_merc_lock_fn else ""
			if m_id not in prof.mercenaries and m_locked.is_empty() and int(prof.credits) >= int(offer.cost):
				cantina_alert = true
				break
		if not cantina_alert and not last_id.is_empty() and str(cfg.get_value("hub_state", "last_news_seen", "")) != last_id:
			cantina_alert = true

	var bridge_alert := arden_comm and not bool(cfg.get_value("hub_state", "arden_comm_heard", false))
	return {
		"armory": armory_alert,
		"bridge": bridge_alert,
		"cantina": cantina_alert,
		"laboratory": lab_alert,
	}

static func mark_news_seen() -> void:
	var cfg := _load_cfg()
	var last_id := str(cfg.get_value("hub_state", "last_completed_id", ""))
	if last_id.is_empty():
		var c := Campaign.completed_missions()
		if not c.is_empty():
			last_id = str(c.back())
	cfg.set_value("hub_state", "last_news_seen", last_id)
	cfg.save(Campaign._progress_path())

static func mark_arden_comm_heard() -> void:
	var cfg := _load_cfg()
	cfg.set_value("hub_state", "arden_comm_heard", true)
	cfg.save(Campaign._progress_path())

static func latest_news_pair() -> Array:
	var snap := snapshot()
	var last_id := str(snap.last_completed_id)
	if EXTENDED_NEWS.has(last_id):
		return EXTENDED_NEWS[last_id]
	var idx := 0
	for m_i in Campaign.MISSIONS.size():
		if Campaign.MISSIONS[m_i].id == last_id:
			idx = mini(m_i + 1, HubData.NEWS_HEADLINES.size() - 1)
			break
	if last_id.is_empty():
		idx = 0
	return HubData.NEWS_HEADLINES[idx]

static func nav_labels_for_stage(macro_location: String) -> Dictionary:
	if macro_location == "cinderfall_camp":
		return {
			"armory": "Field Depot",
			"bridge": "Command Tent",
			"cantina": "Drop Zone",
			"laboratory": "Relic Tent",
		}
	return {
		"armory": "Armory",
		"bridge": "Bridge",
		"cantina": "Cantina",
		"laboratory": "Laboratory",
	}

static func ephemeral_line(speaker_id: String, snap: Dictionary) -> Dictionary:
	var last_id := str(snap.last_completed_id)
	var macro := str(snap.macro_location)
	match speaker_id:
		"rook_saloon":
			if int(snap.saloon_substage) >= 2:
				return {"speaker": "CORPORAL TRYCHUS  ·  ARTIFACT CRATE", "voice": "cantina_rook_1", "line": "That White Ridge relic's buzzin' right through the lead crate, Vale! Sable's haul-assin' into Dawn Reach—hold them bridges and let's blast our way off this rock!"}
			return {"speaker": "CORPORAL TRYCHUS  ·  WHITE RIDGE CONTRACT", "voice": "cantina_early_1", "line": "Directorate boys dug up a glowing Concord relic at White Ridge, Vale! Smash their dig site to pieces before they haul it off-world and we split a mountain of cash!"}
		"voss":
			return {"speaker": "SHADE AGENT VOSS  ·  COVERT BOOTH", "voice": "voss_cantina_1", "line": "Directorate intelligence keeps its darkest secrets behind Blackgate's walls and black-budget labs. Give the word when you're ready to strike from the shadows."}
		"lira":
			return {"speaker": "DR. LIRA  ·  COLONIST EVACUATION DELEGATION", "voice": "lira_lab_1", "line": "Refugee transports from Bracken and Ashfall are crowding the sector. Until we break the Sanctuary blockade or purge the Haven infestation, every colony remains at risk."}
		"arden_camp":
			var threat_note := "Brood sky leviathans are neutralized—watch the tunnels!" if str(snap.final_threat) == "tunnels" else "Underground tunnels are flooded—watch the skies!"
			if "campaign-into-deep" not in Campaign.completed_missions() and "campaign-skybreaker" not in Campaign.completed_missions():
				threat_note = "Choose Into the Deep to flood the Brood tunnels, or Skybreaker to shatter their orbital platforms before we charge the Relic!"
			return {"speaker": "MARSHAL ARDEN  ·  CINDERFALL COMMAND TENT", "voice": "cinderfall_camp_1", "line": "Starfall is holding orbital defense overhead while we dig in here. " + threat_note}
		"marshal_badge":
			return {"speaker": "CAPTAIN VALE'S MARSHAL BADGE", "voice": "", "line": "\"Frontier Marshal — Vesper Sector.\" Tarnished neosteel, kept beside a worn photograph of the outer colonies before the Directorate blackout."}
		"arcade":
			return {"speaker": "STARFALL FIGHTER  ·  ARCADE CABINET", "voice": "", "line": "HIGH SCORE: 99,400 (SABLE)  ·  2ND: 64,200 (TRYCHUS)  ·  INSERT CREDIT TO CHALLENGE KESTREL DEEP-SPACE GAUNTLET"}
		"trophy_wall":
			var earned: Array[String] = []
			var tr: Dictionary = snap.trophies
			if tr.sanctuary_banner: earned.append("Sanctuary Colonist Banner")
			if tr.cinder_plaque: earned.append("Haven Purification Plaque")
			if tr.blackgate_sign: earned.append("Blackgate Sector 04 Sign")
			if tr.voss_dagger: earned.append("Covert Combat-Knife Trophy")
			if tr.frn_studio_plaque: earned.append("FRN Studio 01 Broadcast Sign")
			var msg := "Campaign Trophies Mounted: " + (", ".join(earned) if not earned.is_empty() else "Complete major Colony, Covert, and Rebellion arcs to mount war mementos.")
			return {"speaker": "STARFALL CANTINA  ·  BULKHEAD TROPHY WALL", "voice": "", "line": msg}
	if macro == "cinderfall_camp" and speaker_id == "vale":
		return ephemeral_line("arden_camp", snap)
	if last_id == "campaign-redstone-claim" and speaker_id == "sable":
		return {"speaker": "PILOT SABLE  ·  ORBITAL TELEMETRY", "voice": "", "line": "Redstone's magma plumes are lighting up the whole forward viewport. Shade Agent Voss just docked on Deck Four asking for a private word."}
	return {}
