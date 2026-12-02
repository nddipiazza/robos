extends RefCounted

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var sim: Node

const Frontier = preload("res://scripts/engine/RTSFrontierMissions.gd")
var index: int
var game_second := 0
var hub: Dictionary
var scout_tag := 0
var mission_phase := ""
var work_orders := {}
var ranked_links := [1, 0, 2]
var flight_ordered := false
var advance_ready := false
var objective_anchor := Vector2.INF
var fight := {}
var forward_hall_tag := 0
var forward_site := Vector2.INF
var unreachable := {}
var _shelters := {}


func _init(engine: Node, selected: int) -> void:
	sim = engine
	index = selected
	if index in [Campaign.REDSTONE, Campaign.SHRINE, Campaign.SANCTUARY]:
		hub = _named({Campaign.REDSTONE: "map_312", Campaign.SHRINE: "map_27", Campaign.SANCTUARY: "map_14"}[index])
	else:
		var bases: Array = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type in ["colony_hub", "heartstone"])
		hub = bases[0] if not bases.is_empty() else {}

func play(second: int) -> void:
	game_second = second
	if second % 3 != 0:
		return
	var own := _own()
	var view: Dictionary = sim.campaign.snapshot(sim, 1)
	match index:
		Campaign.REDSTONE: _redstone(own, view)
		Campaign.SHRINE: _shrine(own, view)
		Campaign.SANCTUARY: _sanctuary(own, view)
	_macro(own)

func _order_units(group: Array, kind: String, position := Vector2.ZERO, target := 0) -> bool:
	var tags := group.filter(func(unit): return sim.units.has(unit.tag) and unit.owner == 1).map(func(unit): return unit.tag)
	return not tags.is_empty() and sim.issue_command(tags, kind, position, target).ok

func _named(id: String) -> Dictionary:
	return sim.campaign._named(sim,id)


func _own() -> Array:
	return sim.units.values().filter(func(u): return u.owner == 1 and not u.get("campaign_scripted", false) and not u.has("embarked_in"))


func _kind(list: Array, type: String) -> Array:
	return list.filter(func(u): return u.unit_type == type)


func _ground(list: Array) -> Array:
	return list.filter(func(u): return not u.is_structure and not u.is_worker and u.flight_height <= 0.0)


func _near(list: Array, point: Vector2) -> Array:
	var ordered := list.duplicate()
	ordered.sort_custom(func(a,b): return a.pos.distance_squared_to(point) < b.pos.distance_squared_to(point))
	return ordered


func _fight_near(point: Vector2, radius: float) -> Array:
	var found: Array = sim.query_units_in_radius(point,radius).filter(func(u):
		return u.owner > 1 and sim.can_see_unit(1,u))
	return _near(found,point)


func _go(group: Array, pos: Vector2, type := "attack_move", target := 0) -> void:
	var need := group.filter(func(unit):
		var order: Dictionary = unit.orders.front() if not unit.orders.is_empty() else {}
		if target != 0:
			return order.get("type") != type or order.get("target_tag",0) != target
		if order.is_empty():
			return unit.pos.distance_to(pos) > 4.2
		return order.get("type") != type or order.target_pos.distance_to(pos) > 3.0)
	_order_units(need, type,pos,target)


func _macro(own: Array) -> void:
	if index == Campaign.REDSTONE:
		_redstone_macro(own)
		return
	var halls := _kind(own,"muster_hall")
	var hubs := _kind(own,"colony_hub")
	if hubs.is_empty():
		return
	if not sim.units.has(hub.get("tag",0)):
		hub = hubs[0]
	var workers := _kind(own,"pioneer")
	var player: Dictionary = sim.players[1]
	var budget: int = player.crystal
	var red := index == Campaign.REDSTONE
	var late_red := red and game_second > 260
	var force_goal := 26 if index == Campaign.SHRINE else 52
	if red:
		force_goal = 13
	var tap := _kind(own,"aether_tap")
	var mineral_jobs := {}
	var safe: bool = not red or (not sim.campaign.frontier.lava_active and (sim.campaign.frontier._lava_at - sim.tick) > 35 * sim.TICK_RATE)
	for worker in workers:
		if worker.orders.any(func(order): return order.type == "build"):
			continue
		if red and not safe:
			var closest: Dictionary = _near(hubs,worker.pos)[0]
			_redstone_worker_shelter(worker, closest, tap)
		elif worker.orders.is_empty():
			sim.issue_SmartHarvest(worker.tag)
	if hubs.any(func(u): return u.build_progress >= 1 and u.production_queue.is_empty()) and workers.size() < (32 if red else (25 if index == Campaign.SANCTUARY else 20)) and budget >= (75 if red else 50) and (not red or safe):
		for base in hubs:
			if base.build_progress >= 1.0 and base.production_queue.is_empty():
				_order_units([base],"train_pioneer")
	if (tap.is_empty() or (index==Campaign.SHRINE and tap.size()<3)) and game_second < 500:
		var gas: Array = sim.resources.values().filter(func(r):
			return r.resource_type == "aether_vent" and sim.can_see_position(1,r.pos) and r.pos.distance_to(hub.pos) < 35.0 and not tap.any(func(t):return t.pos.distance_to(r.pos)<3.0))
		if not gas.is_empty():
			_build(workers,"aether_tap",[gas[0].pos])
	if game_second % 12 == 0 and not tap.is_empty() and workers.size() >= 6 and (not late_red or player.aether < 100):
		var active := tap.filter(func(u):return u.build_progress >= 1.0)
		for extractor in active:
			_order_units(workers,"fill_gas",extractor.pos,extractor.tag)
	if index == Campaign.SANCTUARY and tap.size() == 1 and game_second > 15 and budget > 100:
		var other: Array = sim.resources.values().filter(func(r):return r.resource_type == "aether_vent" and r.pos.distance_to(hub.pos) <= 26 and r.pos.distance_to(tap[0].pos) > 2.0)
		for vent in other:
			if _build(workers,"aether_tap",[vent.pos]):
				break
	if player.supply_cap - player.supply_used < 10 and budget >= 105:
		_build(workers,"silo",_build_sites("silo"))
	var wanted_halls := 6 if index == Campaign.SANCTUARY else (5 if index == Campaign.SHRINE else 2)
	if halls.size() < wanted_halls and budget > 155:
		_build(workers,"muster_hall",_build_sites("muster_hall"))
	if index == Campaign.SANCTUARY:
		var hangars := _kind(own,"airframe_hangar")
		if hangars.size() < 3 and budget >= 245 and player.aether >= 75 and game_second > 55:
			_build(workers,"airframe_hangar",_build_sites("airframe_hangar"))
		for hangar in hangars:
			if hangar.build_progress >= 1 and hangar.production_queue.is_empty() and player.aether >= 75:
				_order_units([hangar],"train_kestrel_interceptor")
	var army_count := _ground(own).size()
	if index == Campaign.REDSTONE and (army_count >= force_goal or (game_second >= 135 and _named("map_407").is_empty())):
		return
	for hall in halls:
		if hall.build_progress < 1.0 or hall.flight_height>0 or not hall.production_queue.is_empty():
			continue
		var train := "rifleman"
		if player.aether >= 50 and ((red and _kind(own,"ridge_scout").size() < 9 and not late_red) or (index==Campaign.SHRINE and _kind(own,"ridge_scout").size()<9)):
			train = "ridge_scout"
		elif index != Campaign.REDSTONE and (index!=Campaign.SHRINE or game_second>500):
			var module: Dictionary = sim.production_attachment(hall, false)
			if module.is_empty() and player.aether >= (100 if index == Campaign.SANCTUARY else 50) and budget > 210:
				if index != Campaign.SHRINE and _order_units([hall],"attach_research_module"):
					continue
			if not module.is_empty() and module.build_progress >= 1.0 and player.aether >= (125 if index == Campaign.SANCTUARY else 25):
				train = "triage_specialist" if _kind(own,"triage_specialist").size() * 7 < army_count else "breacher"
		if not _order_units([hall],"train_" + train) and train != "rifleman":
			_order_units([hall],"train_rifleman")


func _build_sites(type: String) -> Array:
	var candidates: Array = []
	var layouts := {
		Campaign.REDSTONE: [Vector2(68,129),Vector2(64,135),Vector2(74,127),Vector2(69,135)],
		Campaign.SHRINE: [Vector2(116,146),Vector2(116,142),Vector2(107,142),Vector2(99,149),Vector2(101,152)],
		Campaign.SANCTUARY: [Vector2(108,75),Vector2(98,81),Vector2(102,86),Vector2(88,85),Vector2(78,82),Vector2(74,76)]}
	candidates.assign(layouts[index])
	for radius in [10.0,14.0,18.0,22.0,26.0,30.0]:
		for spoke in 16:
			candidates.append((hub.pos + Vector2.from_angle(TAU * spoke / 16.0) * radius).snapped(Vector2(0.5,0.5)))
	return candidates


func _build(workers: Array, type: String, points: Array) -> bool:
	var task: Dictionary = work_orders.get(type,{})
	if not task.is_empty() and game_second < task.until and sim.units.has(task.tag):
		var u: Dictionary = sim.units[task.tag]
		if u.orders.any(func(order):return order.type == "build" and order.structure_type == type):
			return false
	var candidates := workers.filter(func(u):
		return u.orders.is_empty() or u.orders.front().type == "harvest")
	if candidates.is_empty():
		return false
	for point in points:
		if not sim.can_see_position(1,point) or not sim.can_place_structure(type,point):
			continue
		for u in _near(candidates,point).slice(0,4):
			if not sim._can_build(u, type, point):
				continue
			var reach := 5.6 if type=="aether_tap" else 2.0
			var path: Array[Vector2] = sim.compute_smooth_path(u.pos,point,u.radius,false,reach)
			if path.is_empty() or path.back().distance_to(point) > reach:
				continue
			if _order_units([u],"build_" + type,point):
				work_orders[type] = {"until":game_second + 100,"tag":u.tag}
				return true
	return false


func _rescue_scout(scouts: Array, outpost: Dictionary) -> void:
	if scouts.is_empty():
		return
	var frontier = sim.campaign.frontier
	var candidates := scouts.filter(func(u): return u.hp > 25)
	if candidates.is_empty():
		return
	var scout: Dictionary = _near(candidates,outpost.pos)[0]
	var best := Vector2.INF
	var distance := INF
	for angle in 24:
		var point: Vector2 = outpost.pos + Vector2.from_angle(TAU*angle/24.0) * 5.52
		if sim._is_point_blocked_by_static(point,scout.radius,true):
			continue
		var path: Array[Vector2] = sim.compute_smooth_path(scout.pos,point,scout.radius,true)
		if not path.is_empty() and path.back().distance_to(outpost.pos) <= 5.0 + scout.radius and scout.pos.distance_to(point) < distance:
			best=point
			distance=scout.pos.distance_to(point)
	if not best.is_finite():
		best=outpost.pos
	_order_units([scout],"move",best)
	scout_tag=scout.tag
	objective_anchor=outpost.pos


func _redstone(own: Array, view: Dictionary) -> void:
	var scouts := _kind(own,"ridge_scout")
	var army := _ground(own)
	var reserve := _named("map_1")
	var beast := _named("map_407")
	var lava = sim.campaign.frontier
	if lava.lava_active or lava._lava_at - sim.tick < 35 * sim.TICK_RATE:
		var bases := _kind(own, "colony_hub")
		if not bases.is_empty():
			for unit in army:
				_go([unit], _redstone_shelter(unit, _near(bases, unit.pos)[0]), "move")
	elif reserve.owner == 0:
		mission_phase = "missing miners"
		_rescue_scout(scouts,reserve)
	elif not beast.is_empty() and (scouts.size() >= 4 or army.size() >= 9):
		mission_phase = "behemoth"
		objective_anchor=beast.pos
		var hunters := scouts if scouts.size() >= 4 else army
		if sim.can_see_unit(1,beast):
			_go(hunters,beast.pos,"attack_target",beast.tag)
		else:
			_go(hunters,beast.pos)
	else:
		mission_phase="mine crystal"
		var danger := _fight_near(hub.pos,36)
		if lava.lava_active or (lava._lava_at-sim.tick)<20*sim.TICK_RATE:
			_go(army,hub.pos+Vector2(3,7),"move")
		elif not danger.is_empty():
			_go(army,danger[0].pos)
		elif not army.is_empty() and not sim.campaign.frontier.lava_active:
			var sites := [Vector2(95,133),Vector2(118,148),Vector2(132,150),Vector2(155,145.2154),Vector2(140,161)]
			var checkpoint: Vector2 = sites[mini(sites.size()-1,maxi(0,(game_second-120)/48))]
			_go(army,checkpoint)
	var terrain = sim.terrain_grid
	var workers := _kind(own,"pioneer")
	if game_second > 145 and (sim.campaign.frontier._lava_at-sim.tick)>130*sim.TICK_RATE and _kind(own,"colony_hub").size() < 4 and sim.players[1].crystal >= 480:
		var sites := [Vector2(155,145.2154),Vector2(60,139.6795)]
		for p in [Vector2(96,140),Vector2(50,157),Vector2(110,89),Vector2(130,62),Vector2(143,166),Vector2(77,205)]:
			for dir in 12:
				var candidate: Vector2 = p + Vector2.from_angle(TAU*dir/12.0)*11.0
				if sim.get_elevation_at(candidate) >= sim.campaign.frontier.lava_level:
					sites.append(candidate)
		_build(workers,"colony_hub",sites)
	if reserve.owner == 1 and (beast.is_empty() or game_second > 160):
		var frontier = sim.campaign.frontier
		var safe:bool = not frontier.lava_active and (frontier._lava_at - sim.tick) > 35*sim.TICK_RATE
		if safe and game_second % 6 == 0:
			_redistribute_redstone_workers(workers)
		if game_second%9==0 and safe and game_second>120:
			for i in range(mini(scouts.size(),3)):
				var scout:Dictionary=scouts[i]
				var plot := [Vector2(102.7,60.2),Vector2(89,50),Vector2(134,105),Vector2(152,87),Vector2(175,60),Vector2(191,74),Vector2(149,116),Vector2(155,125),Vector2(174,163),Vector2(184,183),Vector2(198,150)]
				var pt:Vector2=plot[(i+int(game_second/52))%plot.size()]
				_go([scout],pt,"move")


func _shrine(own: Array, view: Dictionary) -> void:
	var m = sim.campaign.frontier
	var force := _ground(own)
	var danger := _fight_near(hub.pos,32)
	if game_second >= 180:
		_shrine_forward_base(own)

	var post:=_named("map_1975")
	if not post.is_empty() and sim.players[1].crystal > 400:
		_order_units([post],"call_roadwardens")
	if game_second%30==0:
		print("shrine scout count ",_kind(own,"ridge_scout").size(), " gas ",_kind(own,"aether_tap").size())
	if game_second < 150 or (_kind(own,"ridge_scout").size()<4 and game_second<205):
		mission_phase = "raise army"
		if not danger.is_empty():
			_go(force,danger[0].pos)
		return
	var order := [1,0,3,2]
	var next_index := -1
	for i in order:
		if not m._recovered.has(i):
			next_index=i
			break
	var scouts := _kind(own,"ridge_scout")
	var infantry := force.filter(func(u):return u.unit_type!="ridge_scout")
	if next_index != -1:
		var row: Array = m._relics[next_index]
		var relic := Vector2(row[0],row[1])
		mission_phase = "relic %d scouts=%d" % [next_index+1,scouts.size()]
		objective_anchor=relic
		var waypoints := {
			0: [Vector2(111,125), relic],
			1: [Vector2(101,145),relic],
			3: [Vector2(149,113),Vector2(157,117),Vector2(183,123),Vector2(183,139),Vector2(167,147),relic],
			2: [Vector2(185,123),Vector2(206,135),Vector2(257,135),relic]
		}
		var party := _near(scouts,relic).slice(0,4)
		if next_index==0 and party.is_empty():
			party=infantry
		if next_index >= 2 and force.filter(func(u):return u.pos.x>175).size()<5 and game_second<420:
			_go(party,Vector2(140,124))
			party=[]
		if not party.is_empty():
			var leader: Dictionary = party[0]
			var plan: Array = waypoints[next_index]
			var cursor: int = unreachable.get(next_index,0)
			if cursor+1 < plan.size() and (leader.pos.distance_to(plan[cursor]) < 5.0 or game_second%27==0):
				cursor+=1
			unreachable[next_index]=cursor
			if game_second%30==0:
				print("shrine party ",leader.pos, " waypoint ", plan[cursor], " orders ",leader.orders.size())
			if cursor == plan.size()-1:
				var nearest: Vector2 = plan[cursor]
				var path: Array = sim.compute_smooth_path(leader.pos,relic,leader.radius,true,2.8)
				if not path.is_empty() and path.back().distance_to(relic) <= 3.0:
					nearest=path.back()
				_order_units([leader],"move",nearest)
			else:
				for unit in party:
					_go([unit],plan[cursor], "move" if next_index==1 else "attack_move")
		if next_index>=2:
			var near_bank := infantry.filter(func(u):return u.pos.x < 149)
			var bridge := infantry.filter(func(u):return u.pos.x >= 149 and u.pos.x <= 180)
			var landed := infantry.filter(func(u):return u.pos.x > 180)
			_go(near_bank,Vector2(151,122),"move")
			_go(bridge,Vector2(184,122),"move")
			_go(landed,Vector2(194,125))
		elif not danger.is_empty():
			_go(infantry,danger[0].pos)
		elif next_index!=0 or not scouts.is_empty():
			_go(infantry,Vector2(140,123))
		return
	mission_phase="fight guardians"
	objective_anchor=m._artifact
	var near_bank := infantry.filter(func(u):return u.pos.x < 149)
	var bridge := infantry.filter(func(u):return u.pos.x >= 149 and u.pos.x <= 180)
	var assault := infantry.filter(func(u):return u.pos.x > 180)
	_go(near_bank,Vector2(151,122))
	_go(bridge,Vector2(184,122),"move")
	var visible := _fight_near(m._artifact,37).filter(func(unit):return unit.id in Frontier.SHRINE_GUARDIANS and unit.owner==2)
	if visible.is_empty():
		_go(assault+scouts,m._artifact)
	else:
		_go(assault+scouts,visible[0].pos,"attack_target",visible[0].tag)


func _sanctuary(own: Array, view: Dictionary) -> void:
	var mission = sim.campaign.frontier
	var boss := _named("map_765")
	var ground := _ground(own).filter(func(u):return u.unit_type!="kestrel_assault")
	var outpost := _named("map_3266")
	if not outpost.is_empty() and sim.players[1].crystal > 200:
		_order_units([outpost],"call_roadwardens")
	var aircraft := _kind(own,"kestrel_interceptor")
	var landed := _kind(own,"kestrel_assault")
	if mission._purifier_exposed:
		mission_phase="intercept Purifier"
		objective_anchor=boss.pos
		_order_units(landed,"fighter_intercept")
		if sim.can_see_unit(1,boss):
			_go(aircraft,boss.pos,"attack_target",boss.tag)
		else:
			_go(aircraft,boss.pos,"move")
		if not boss.is_empty():
			_go(ground,boss.pos)
		return
	var site := -1
	for option in ranked_links:
		if not _named(Frontier.SHIELD_LINKS[option]).is_empty():
			site=option
			break
	if site == -1:
		return
	var link := _named(Frontier.SHIELD_LINKS[site])
	mission_phase="shield link %d" % site
	objective_anchor=link.pos
	var defenders := _fight_near(hub.pos,24)
	if not advance_ready and (ground.size() >= (19 if site==1 else 17) or aircraft.size()>=8):
		advance_ready = true
	if advance_ready and ground.size() <= 6 and aircraft.size() < 6 and game_second < 235:
		advance_ready = false
	if not advance_ready:
		var rally: Vector2 = hub.pos + Vector2(-2,20)
		if not defenders.is_empty():
			rally = defenders[0].pos
		_go(ground, rally)
		var home: Vector2 = hub.pos + Vector2(-6,16)
		var inbound := _fight_near(home,36).filter(func(u): return u.flight_height > 0.0 and not u.get("campaign_shielded",false))
		if not inbound.is_empty():
			_go(aircraft,inbound[0].pos,"attack_target",inbound[0].tag)
		else:
			_go(aircraft,home,"move")
		return
	var reserve: Array = []
	for b in _kind(own,"field_bunker"):
		if b.build_progress >= 1 and b.get("passengers",[]).size()<4:
			var nearby := _near(ground.filter(func(u): return u.unit_type=="rifleman" and u.pos.distance_to(b.pos)<13),b.pos).slice(0,4)
			if _order_units(nearby,"enter_bunker",b.pos,b.tag):
				reserve.append_array(nearby)
	if game_second > 200:
		reserve.append_array(ground.filter(func(unit):return unit.id in ["map_40","map_44","map_45","map_117"] and unit.pos.distance_to(hub.pos)<35.0))
	if not reserve.is_empty():
		_go(reserve.filter(func(unit):return not unit.orders.any(func(o):return o.type=="enter_bunker")),defenders[0].pos if not defenders.is_empty() else Vector2(107,86))
	ground=ground.filter(func(unit):return not reserve.has(unit))
	if site==0:
		var south := ground.filter(func(u):return u.pos.y>=208)
		var gather := Vector2(95,214)
		var shell := ground.filter(func(u):return u.pos.distance_to(gather)<15)
		if shell.size()>=11 or game_second>425:
			flight_ordered=true
		var approach := ground.filter(func(u):return u.pos.y<208 or u.pos.x>82)
		var lead := ground.filter(func(u):return not approach.has(u))
		if flight_ordered:
			var defenses:=_fight_near(link.pos,31).filter(func(u):return u.unit_type=="shrine_cannon")
			if not defenses.is_empty():
				var near:=_near(defenses,gather)
				_go(ground,near[0].pos,"attack_target",near[0].tag)
			else:
				_go(ground,link.pos)
		else:
			_go(approach,gather)
			_go(lead,gather)
	elif ground.size() >= 3:
		_go(ground,link.pos)
	elif not defenders.is_empty():
		_go(ground,defenders[0].pos)
	var visible_air := _fight_near(link.pos,22).filter(func(u): return u.flight_height > 0.0 and u.id!="map_765")
	if not visible_air.is_empty() and aircraft.size()>=8 and not (site==0 and flight_ordered):
		_go(aircraft,visible_air[0].pos,"attack_target",visible_air[0].tag)
	elif (site!=0 or flight_ordered) and (aircraft.size() >= (4 if site==0 else 6) or not landed.is_empty()):
		var direction := Vector2(-0.94,0.33) if site == 0 else Vector2.UP
		for i in aircraft.size():
			var plane: Dictionary = aircraft[i]
			var position: Vector2 = link.pos + direction * 8.4 + Vector2((i%6-2.5)*3.1, float(i/6)*3.4)
			if landed.size() < 18 and plane.pos.distance_to(link.pos) < 12.0 and sim.can_see_unit(1,link) 					and sim.fighter_mode_block_reason(plane,"fighter_assault").is_empty():
				_order_units([plane],"fighter_assault")
			elif not plane.has("fighter_mode_until"):
				_go([plane],position,"move")
	if site==0 and not flight_ordered:
		_go(aircraft,Vector2(113,212),"move")
	for u in landed:
		if u.pos.distance_to(link.pos) > 24:
			_order_units([u],"fighter_intercept")
		elif sim.can_see_unit(1,link):
			var defenses := _fight_near(u.pos,18).filter(func(v):return v.flight_height<=0 and not v.get("weapon",{}).is_empty())
			if not defenses.is_empty():
				_go([u],defenses[0].pos,"attack_target",defenses[0].tag)
			else:
				_go([u],link.pos,"attack_target",link.tag)


func _shrine_forward_base(own: Array) -> void:
	var halls:=_kind(own,"muster_hall").filter(func(h): return h.build_progress>=1.0 and h.id!="map_100")
	if forward_hall_tag==0 or not sim.units.has(forward_hall_tag):
		if halls.size()<2 or game_second<210:
			return
		var available:=_near(halls,Vector2(143,125)).filter(func(h):return h.production_queue.is_empty() and h.pos.x<149)
		if available.is_empty():
			return
		var hall:Dictionary=available[0]
		if _order_units([hall],"lift"):
			forward_hall_tag=hall.tag
			forward_site=Vector2.INF
		return
	var hall:Dictionary=sim.units[forward_hall_tag]
	if hall.flight_height<=0 or hall.has("flight_transition"):
		return
	if hall.pos.x<185 and not forward_site.is_finite():
		_go([hall],Vector2(187,123),"move")
		return
	var options := [Vector2(189,122),Vector2(191,125),Vector2(196,121),Vector2(195,126),Vector2(200,123),Vector2(184,122)]
	for point in options:
		if sim.can_see_position(1,point) and sim.can_place_structure("muster_hall",point) and _order_units([hall],"land",point):
			forward_site=point
			break
	if not forward_site.is_finite():
		_go([hall],Vector2(196,124),"move")

func _redstone_macro(own: Array) -> void:
	var halls := _kind(own,"muster_hall")
	var hubs := _kind(own,"colony_hub")
	if hubs.is_empty():
		return
	if not sim.units.has(hub.get("tag",0)):
		hub = hubs[0]
	var workers := _kind(own,"pioneer")
	var player: Dictionary = sim.players[1]
	var budget: int = player.crystal
	var red := index == Campaign.REDSTONE
	var late_red := red and game_second > 260
	var force_goal := 26 if index == Campaign.SHRINE else 52
	if red:
		force_goal = 13
	var tap := _kind(own,"aether_tap")
	var mineral_jobs := {}
	var safe: bool = not red or (not sim.campaign.frontier.lava_active and (sim.campaign.frontier._lava_at - sim.tick) > 35 * sim.TICK_RATE)
	for worker in workers:
		if worker.orders.any(func(order): return order.type == "build"):
			continue
		if red and not safe:
			var closest: Dictionary = _near(hubs,worker.pos)[0]
			_redstone_worker_shelter(worker, closest, tap)
		elif worker.orders.is_empty():
			sim.issue_SmartHarvest(worker.tag)
	if hubs.any(func(u): return u.build_progress >= 1 and u.production_queue.is_empty()) and workers.size() < (25 if red else (25 if index == Campaign.SANCTUARY else 20)) and budget >= (75 if red else 50) and (not red or safe):
		for base in hubs:
			if base.build_progress >= 1.0 and base.production_queue.is_empty():
				_order_units([base],"train_pioneer")
	if tap.is_empty() and game_second < 140:
		var gas: Array = sim.resources.values().filter(func(r):
			return r.resource_type == "aether_vent" and sim.can_see_position(1,r.pos) and r.pos.distance_to(hub.pos) < 27.0)
		if not gas.is_empty():
			_build(workers,"aether_tap",[gas[0].pos])
	elif game_second % 12 == 0 and not tap.is_empty() and workers.size() >= 6 and (not late_red or player.aether < 100):
		var active := tap.filter(func(u):return u.build_progress >= 1.0)
		for extractor in active:
			_order_units(workers,"fill_gas",extractor.pos,extractor.tag)
	if index == Campaign.SANCTUARY and tap.size() == 1 and game_second > 15 and budget > 100:
		var other: Array = sim.resources.values().filter(func(r):return r.resource_type == "aether_vent" and r.pos.distance_to(hub.pos) <= 26 and r.pos.distance_to(tap[0].pos) > 2.0)
		for vent in other:
			if _build(workers,"aether_tap",[vent.pos]):
				break
	if player.supply_cap - player.supply_used < 10 and budget >= 105:
		_build(workers,"silo",_build_sites("silo"))
	var wanted_halls := 6 if index == Campaign.SANCTUARY else (3 if index == Campaign.SHRINE else 2)
	if halls.size() < wanted_halls and budget > 155:
		_build(workers,"muster_hall",_build_sites("muster_hall"))
	if index == Campaign.SANCTUARY:
		var hangars := _kind(own,"airframe_hangar")
		if hangars.size() < 3 and budget >= 245 and player.aether >= 75 and game_second > 55:
			_build(workers,"airframe_hangar",_build_sites("airframe_hangar"))
		for hangar in hangars:
			if hangar.build_progress >= 1 and hangar.production_queue.is_empty() and player.aether >= 75:
				_order_units([hangar],"train_kestrel_interceptor")
	var army_count := _ground(own).size()
	if index == Campaign.REDSTONE and (army_count >= force_goal or (game_second >= 135 and _named("map_407").is_empty() and army_count>=6)):
		return
	for hall in halls:
		if hall.build_progress < 1.0 or not hall.production_queue.is_empty():
			continue
		var train := "rifleman"
		if player.aether >= 50 and ((red and _kind(own,"ridge_scout").size() < 9 and not late_red) or (index==Campaign.SHRINE and _kind(own,"ridge_scout").size()<3)):
			train = "ridge_scout"
		elif index != Campaign.REDSTONE:
			var module: Dictionary = sim.production_attachment(hall, false)
			if module.is_empty() and player.aether >= (100 if index == Campaign.SANCTUARY else 50) and budget > 210:
				if _order_units([hall],"attach_research_module"):
					continue
			if not module.is_empty() and module.build_progress >= 1.0 and player.aether >= (125 if index == Campaign.SANCTUARY else 25):
				train = "triage_specialist" if _kind(own,"triage_specialist").size() * 7 < army_count else "breacher"
		if not _order_units([hall],"train_" + train) and train != "rifleman":
			_order_units([hall],"train_rifleman")


func _redstone_worker_shelter(worker: Dictionary, base: Dictionary, taps: Array) -> void:
	var shelters := taps.filter(func(tap): return tap.build_progress >= 1 and sim.get_elevation_at(tap.pos) >= sim.campaign.frontier.lava_level)
	if not shelters.is_empty():
		var tap: Dictionary = _near(shelters, worker.pos)[0]
		if worker.orders.is_empty() or worker.orders[0].get("target_tag", 0) != tap.tag:
			_order_units([worker], "harvest", tap.pos, tap.tag)
	else:
		_go([worker], _redstone_shelter(worker, base), "move")

func _redstone_shelter(worker: Dictionary, base: Dictionary) -> Vector2:
	var saved: Dictionary = _shelters.get(worker.tag, {})
	if saved.get("base", 0) == base.tag:
		return saved.point
	for radius in [6.0, 8.0, 10.0, 12.0]:
		for spoke in 24:
			var point: Vector2 = base.pos + Vector2.from_angle(TAU * (spoke + worker.tag % 24) / 24) * radius
			if sim.get_elevation_at(point) < sim.campaign.frontier.lava_level or sim._is_point_blocked_by_static(point, worker.radius):
				continue
			var path: Array = sim.compute_smooth_path(worker.pos, point, worker.radius)
			if not path.is_empty() and path.back().distance_to(point) < 2:
				_shelters[worker.tag] = {"base": base.tag, "point": point}
				return point
	return base.pos

func _redistribute_redstone_workers(workers: Array) -> void:
	var bases := _kind(_own(), "colony_hub").filter(func(base): return base.build_progress >= 1)
	var deposits: Array = sim.resources.values().filter(func(resource):
		return resource.resource_type == "crystal_field" and resource.amount > 0 and sim.vision.state_at(1, resource.pos) != 0 and bases.any(func(base): return base.pos.distance_to(resource.pos) < 40))
	for worker in workers:
		if worker.cargo_amount > 0 or worker.orders.any(func(order): return order.type == "build"):
			continue
		var current: Dictionary = worker.orders.front() if not worker.orders.is_empty() else {}
		var patch: Dictionary = sim.resources.get(current.get("target_tag", 0), {})
		if current.get("type") == "harvest" and not patch.is_empty() and patch.resource_type == "crystal_field" and patch.amount > 0:
			var reach: float = worker.radius + patch.radius + sim.HARVEST_REACH
			if worker.pos.distance_to(patch.pos) <= reach or (not worker.path.is_empty() and worker.path.back().distance_to(patch.pos) <= reach):
				continue
		var ranked := _near(deposits, worker.pos)
		for resource in ranked.slice(0, 12):
			var reach: float = worker.radius + resource.radius + sim.HARVEST_REACH
			var path: Array = sim.compute_smooth_path(worker.pos, resource.pos, worker.radius, false, reach)
			if path.is_empty() or path.back().distance_to(resource.pos) > reach:
				continue
			_order_units([worker], "harvest", resource.pos, resource.tag)
			break
