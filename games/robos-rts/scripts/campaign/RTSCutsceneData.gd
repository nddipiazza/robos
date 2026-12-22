extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/cinematics.json"))
static var CUTSCENE_ALIASES: Dictionary = _catalog["CUTSCENE_ALIASES"]
static var ARCHIVE: Array = _catalog["ARCHIVE"]
static var MILESTONES: Array = _catalog["MILESTONES"]
static var MOVIES := ConfigGraph.load_records(preload("res://config/cutscenes.json"), "RTSCutsceneDefinition")
static var MISSION_LANDING_POINTS: Array = _catalog["MISSION_LANDING_POINTS"]
static var OPENING_CUES: Array = _catalog["OPENING_CUES"]
static var DIORAMA_SPECS: Dictionary = _catalog["DIORAMA_SPECS"]
static var DIORAMA_KEYS: Array = _catalog["DIORAMA_KEYS"]
static var SURFACE_CALLOUTS: Array = _catalog["SURFACE_CALLOUTS"]
static var FRN_SPOKEN_REPORTS: Array = _catalog["FRN_SPOKEN_REPORTS"]
static var VALE_BRIDGE_OVERRIDES: Dictionary = _catalog["VALE_BRIDGE_OVERRIDES"]
static var DECISION_BRANCHES: Array = _catalog["DECISION_BRANCHES"]
static var DIRECT_POST_MISSION_CUTSCENE: Dictionary = _catalog["DIRECT_POST_MISSION_CUTSCENE"]

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const HubData = preload("res://scripts/engine/RTSCampaignHubData.gd")
const HubState = preload("res://scripts/campaign/RTSHubState.gd")


static func _load_config() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(Campaign._progress_path())
	return cfg

static func seen_cutscenes() -> Array[String]:
	var cfg := _load_config()
	var res: Array[String] = []
	for item in cfg.get_value("hub_cutscenes", "seen", []):
		res.append(str(item))
	return res

const INTRO_SEEN_KEY := "intro_cinematic_v3"

static func has_seen(id: String) -> bool:
	var key := INTRO_SEEN_KEY if id == "intro_cinematic" else id
	return key in seen_cutscenes()

static func mark_seen(id: String) -> void:
	var key := INTRO_SEEN_KEY if id == "intro_cinematic" else id
	var seen := seen_cutscenes()
	if key in seen:
		return
	seen.append(key)
	var cfg := _load_config()
	cfg.set_value("hub_cutscenes", "seen", seen)
	cfg.save(Campaign._progress_path())

static func reset_seen() -> void:
	var cfg := _load_config()
	cfg.set_value("hub_cutscenes", "seen", [])
	if cfg.has_section("decision_tree"):
		cfg.erase_section("decision_tree")
	cfg.save(Campaign._progress_path())

static func is_opening_cue(cue_id: String) -> bool:
	return cue_id in OPENING_CUES

static func landing_point(mission_index: int) -> Vector2:
	return MISSION_LANDING_POINTS[clampi(mission_index, 0, MISSION_LANDING_POINTS.size() - 1)]


static func _portrait_for_speaker(speaker_name: String) -> String:
	var low := speaker_name.to_lower()
	if "vale" in low:
		return "vale"
	if "sable" in low:
		return "sable"
	if "aster" in low:
		return "aster"
	if "trychus" in low or "rook" in low:
		return "rook"
	return ""

static func mission_intro_movie(mission_index: int) -> Dictionary:
	var idx := clampi(mission_index, 0, Campaign.MISSIONS.size() - 1)
	var mission: Dictionary = Campaign.MISSIONS[idx]
	var meta := HubData.mission_meta(idx)
	var bay_cue_id: String = OPENING_CUES[idx] if idx < OPENING_CUES.size() else str(meta.voice_cue)
	var bay_cue_line: Array = Campaign.CUES.get(bay_cue_id, [meta.contact, mission.brief, 7.5])
	var bay_speaker := str(bay_cue_line[0])
	var bay_portrait := _portrait_for_speaker(bay_speaker)
	var bay_text := str(bay_cue_line[1])
	var diorama_key: String = DIORAMA_KEYS[idx] if idx < DIORAMA_KEYS.size() else ""
	var num_code := "%02d" % (idx + 1)
	if str(mission.id) == "campaign-last-charge":
		return hub_cutscene("finale_fire_and_fury")

	var pre_flagship := idx <= 2
	var vesper_flyover_lines := [
		"Skimming low under Directorate radar. Vesper Gate outskirts right ahead—prepare for combat drop.",
		"Approaching the White Ridge excavation zone. Pioneers and base rigs are touching down at the staging camp.",
		"Gnarl Brood signatures closing on Dawn Reach from every canyon! Hold that outpost until my Rampart can get back for extraction!",
	]
	var first_shot: Dictionary = {
		"kind": "vesper_flyover" if pre_flagship else "orbital_fleet",
		"mission_index": idx,
		"duration": 4.5 if pre_flagship else 4.2,
		"voice_cue": ("intro_vesper_%s" % num_code) if pre_flagship else ("intro_m%s_orbit" % num_code if idx < 11 else "intro_m01_orbit"),
		"telemetry": ("VESPER IV LOW APPROACH  //  %s" % str(meta.sector).to_upper()) if pre_flagship else ("MSV STARFALL  //  ORBITAL INSERTION  //  %s" % str(meta.planet_name)),
		"speaker": "PILOT SABLE" if pre_flagship else "STARFALL HELM",
		"portrait": "sable" if pre_flagship else "",
		"line": vesper_flyover_lines[idx] if pre_flagship else ("Entering %s high orbit. Strike group cleared for atmospheric descent." % str(meta.sector)),
	}

	return {
		"id": "mission_intro_%s" % num_code,
		"title": "OPERATION %s  ·  %s" % [num_code, str(mission.title).to_upper()],
		"voice_cue": str(first_shot.voice_cue),
		"planet": meta.planet,
		"portrait": str(meta.portrait),
		"shots": [
			first_shot,
			{
				"kind": "story_escape_3_bay_dock",
				"duration": 5.2,
				"voice_cue": bay_cue_id,
				"telemetry": ("VESPER DROP PAD  //  %s" % str(mission.title).to_upper()) if pre_flagship else ("LAUNCH BAY 07  //  %s" % str(mission.title).to_upper()),
				"speaker": bay_speaker.to_upper(),
				"portrait": bay_portrait,
				"line": bay_text,
			},
			{
				"kind": "diorama_3d" if not diorama_key.is_empty() else "unit_trial_3d",
				"diorama": diorama_key,
				"unit_id": str(meta.tech_unit) if not str(meta.tech_unit).is_empty() else "rifleman",
				"duration": 5.0,
				"voice_cue": ("intro_m%s_surface" % num_code) if idx < 11 else str(meta.voice_cue),
				"telemetry": "SURFACE CONTACT  //  %s" % str(meta.sector).to_upper(),
				"speaker": str(meta.contact).to_upper(),
				"portrait": str(meta.portrait),
				"line": SURFACE_CALLOUTS[idx] if idx < SURFACE_CALLOUTS.size() else str(mission.brief),
			},
		],
	}

static func hub_cutscene(id: String, ctx: Dictionary = {}) -> Dictionary:
	var completed := Campaign.completed_missions()
	var next_idx := mini(completed.size(), Campaign.MISSIONS.size() - 1)
	var meta := HubData.mission_meta(next_idx)

	var key: String = CUTSCENE_ALIASES.get(id, id)
	var definition: Dictionary = MOVIES.get(key, MOVIES.hub_prologue)
	if not MOVIES.has(key):
		key = "hub_prologue"
	var movie: Dictionary = definition.movie.duplicate(true)
	movie.planet = HubData.mission_meta(int(definition.get("planet_mission", next_idx))).planet
	match key:
		"frn_broadcast":
			var news_idx := mini(completed.size(), HubData.NEWS_HEADLINES.size() - 1)
			var headline_pair: Array = HubState.latest_news_pair()
			var feed_idx := clampi(completed.size() - 1, 0, DIORAMA_KEYS.size() - 1)
			var feed_code := "%02d" % (feed_idx + 1)
			var news_code := "%02d" % news_idx
			movie.voice_cue = movie.voice_cue % news_code
			movie.planet = HubData.mission_meta(feed_idx).planet
			movie.shots[0].diorama = DIORAMA_KEYS[feed_idx]
			movie.shots[0].voice_cue = movie.shots[0].voice_cue % news_code
			movie.shots[0].headline = str(headline_pair[0])
			movie.shots[0].ticker = str(headline_pair[1])
			movie.shots[0].line = FRN_SPOKEN_REPORTS[news_idx] if completed.size() <= 11 and news_idx < FRN_SPOKEN_REPORTS.size() else (str(headline_pair[0]) + " — " + FRN_SPOKEN_REPORTS[news_idx])
			movie.shots[1].diorama = DIORAMA_KEYS[feed_idx]
			movie.shots[1].voice_cue = movie.shots[1].voice_cue % feed_code
			movie.shots[1].telemetry = movie.shots[1].telemetry % str(HubData.mission_meta(feed_idx).sector).to_upper()
			movie.shots[1].line = movie.shots[1].line % str(HubData.mission_meta(feed_idx).sector)
		"cantina_rook":
			movie.id = id
			movie.shots[1].diorama = DIORAMA_KEYS[clampi(next_idx, 0, DIORAMA_KEYS.size() - 1)]
			movie.shots[1].voice_cue = movie.shots[1].voice_cue % ("%02d" % (clampi(next_idx, 0, 10) + 1))
			movie.shots[1].telemetry = movie.shots[1].telemetry % str(meta.sector).to_upper()
			movie.shots[1].line = movie.shots[1].line % str(meta.sector)
		"bridge_vale":
			var vale_cue: String = str(OPENING_CUES[next_idx]) if next_idx < OPENING_CUES.size() else str(meta.voice_cue)
			var vale_line: String = str(Campaign.CUES.get(vale_cue, ["Captain Vale", Campaign.MISSIONS[next_idx].brief])[1])
			if VALE_BRIDGE_OVERRIDES.has(next_idx):
				vale_cue = str(VALE_BRIDGE_OVERRIDES[next_idx][0])
				vale_line = str(VALE_BRIDGE_OVERRIDES[next_idx][1])
			movie.voice_cue = vale_cue
			movie.shots[0].voice_cue = vale_cue
			movie.shots[0].line = vale_line
			movie.shots[1].voice_cue = movie.shots[1].voice_cue % ("%02d" % (clampi(next_idx, 0, 10) + 1))
			movie.shots[1].telemetry = movie.shots[1].telemetry % str(meta.planet_name)
			movie.shots[1].line = movie.shots[1].line % str(meta.sector)
		"cantina_intro":
			var early_vesper: bool = Campaign.MISSIONS[Campaign.DEFENSE].id not in completed
			if not early_vesper:
				movie = MOVIES["cantina_intro_late"].movie.duplicate(true)
			movie.planet = meta.planet
		"tech_unlock":
			var upg_id := str(ctx.get("upg_id", "rifle_shield"))
			var u_id := str(ctx.get("unit_id", "rifleman"))
			var upg_name := str(ctx.get("title", "Ballistic Riot Shield"))
			var summary := str(ctx.get("summary", "Riflemen gain +10 permanent maximum HP."))
			movie.title = movie.title % upg_name.to_upper()
			movie.voice_cue = movie.voice_cue % upg_id
			movie.shots[0].unit_id = u_id
			movie.shots[0].voice_cue = movie.shots[0].voice_cue % upg_id
			movie.shots[0].telemetry = movie.shots[0].telemetry % upg_name.to_upper()
			movie.shots[0].line = movie.shots[0].line % [upg_name, summary]
		"merc_arrival":
			var merc_id := str(ctx.get("merc_id", "merc_ashhounds"))
			var m_unit := str(ctx.get("unit_id", "torchguard"))
			var m_name := str(ctx.get("title", "Ashfall Hellhounds"))
			movie.title = movie.title % m_name.to_upper()
			movie.voice_cue = movie.voice_cue % merc_id
			movie.shots[0].unit_id = m_unit
			movie.shots[0].voice_cue = movie.shots[0].voice_cue % merc_id
			movie.shots[0].telemetry = movie.shots[0].telemetry % m_name.to_upper()
			movie.shots[0].line = movie.shots[0].line % m_name
		"lab_breakthrough":
			var perk_id := str(ctx.get("perk_id", "brood_t1_bunker"))
			var l_unit := str(ctx.get("unit_id", "field_bunker"))
			var l_name := str(ctx.get("title", "Chitin-Lined Bunkers"))
			movie.title = movie.title % l_name.to_upper()
			movie.voice_cue = movie.voice_cue % perk_id
			movie.shots[0].unit_id = l_unit
			movie.shots[0].voice_cue = movie.shots[0].voice_cue % perk_id
			movie.shots[0].line = movie.shots[0].line % l_name
		"arc_1_vesper":
			movie.id = id
		"arc_2_dawn":
			movie.id = id
		"arc_3_sanctuary":
			movie.id = id
		"cantina_bar_fight":
			movie.id = id
		"arc_4_victory":
			movie.id = id
	return movie

static func mission_index_by_id(mission_id: String) -> int:
	for i in Campaign.MISSIONS.size():
		if str(Campaign.MISSIONS[i].id) == mission_id:
			return i
	return -1

static func decision_choice(branch_id: String) -> String:
	var cfg := _load_config()
	var saved := str(cfg.get_value("decision_tree", branch_id, ""))
	var completed := Campaign.completed_missions()
	for b_v in DECISION_BRANCHES:
		var b: Dictionary = b_v
		if str(b.id) != branch_id:
			continue
		var a_id := str(b.option_a.mission_id)
		var b_id := str(b.option_b.mission_id)
		if branch_id == "cinderfall" and (a_id in completed or b_id in completed):
			var ft := str(cfg.get_value("ashfall_signal", "final_threat", ""))
			if ft == "air" and a_id in completed:
				return "tunnels"
			if ft == "tunnels" and b_id in completed:
				return "sky"
		if not saved.is_empty():
			return saved
		if a_id in completed and b_id not in completed:
			return str(b.option_a.choice_key)
		if b_id in completed and a_id not in completed:
			return str(b.option_b.choice_key)
		if a_id in completed:
			return str(b.option_a.choice_key)
	return saved

static func set_decision_choice(branch_id: String, choice_key: String) -> void:
	var cfg := _load_config()
	cfg.set_value("decision_tree", branch_id, choice_key)
	cfg.save(Campaign._progress_path())

static func branch_for_mission_id(mission_id: String) -> Dictionary:
	for b_v in DECISION_BRANCHES:
		var b: Dictionary = b_v
		if str(b.option_a.mission_id) == mission_id or str(b.option_b.mission_id) == mission_id:
			return b
	return {}

static func dilemma_branch_for_cutscene(cutscene_id: String) -> String:
	for b_v in DECISION_BRANCHES:
		var b: Dictionary = b_v
		if str(b.dilemma_cutscene) == cutscene_id:
			return str(b.id)
	return ""

static func pending_milestone_cutscene() -> String:
	var completed := Campaign.completed_missions()
	if completed.is_empty():
		return ""
	var cfg := _load_config()
	var last_id := str(cfg.get_value("hub_state", "last_completed_id", ""))
	if last_id.is_empty():
		last_id = str(completed.back())
	if DIRECT_POST_MISSION_CUTSCENE.has(last_id):
		var direct_c := str(DIRECT_POST_MISSION_CUTSCENE[last_id])
		if not has_seen(direct_c):
			return direct_c
	for pair in MILESTONES:
		if pair[0] in completed and not has_seen(pair[1]):
			return pair[1]
	return ""

static func archive_entries() -> Array[Dictionary]:
	var completed := Campaign.completed_missions()
	var items: Array[Dictionary] = []
	for definition in ARCHIVE:
		var item: Dictionary = definition.duplicate()
		item.unlocked = not (definition.has("completed_any") or definition.has("completed_count"))
		if completed.size() >= int(item.get("completed_count", Campaign.MISSIONS.size() + 1)):
			item.unlocked = true
		for mission in definition.get("completed_any", []):
			if mission in completed:
				item.unlocked = true
				break
		item.erase("completed_any")
		item.erase("completed_count")
		items.append(item)
	for idx in Campaign.MISSIONS.size():
		var avail := Campaign.mission_available(idx, completed)
		items.append({
			"id": "mission_intro_%d" % idx,
			"mission_index": idx,
			"title": "Mission Movie: %s" % Campaign.MISSIONS[idx].title,
			"category": "Pre-Mission Movie",
			"unlocked": avail,
		})
	return items
