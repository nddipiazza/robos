"""Convert measurements from a locally installed campaign into Starfall scenarios.

Input is a local extraction directory, one map per folder with original-MapInfo,
original-Objects and terrain measurement files. No Blizzard artwork or scripts
are distributed. Positions use one consistent 1.75 horizontal scale to fit the
Starfall collision footprints. Re-run from the repository root.
"""
from pathlib import Path
from xml.etree import ElementTree as ET
from struct import unpack_from
from math import floor, hypot, cos, sin, tau
from base64 import b64encode
import argparse, json, re, heapq

SCALE = 1.75
MAPS = [
    ('thanson03b','cinder-haven','Cinder Haven','containment'),
    ('thorner03','colossus-run','Colossus Run','escort'),
    ('thorner04','airwave-coup','Airwave Coup','broadcast'),
    ('thorner05s','beneath-glass','Beneath the Glass','laboratory'),
    ('tzeratul01','echoes-stone','Echoes in Stone','shrines'),
    ('tzeratul02','false-sanctuary','False Sanctuary','prisons'),
    ('tzeratul03','swarm-memory','Memory of the Swarm','tendrils'),
    ('tzeratul04','last-light','Last Light','last_stand'),
    ('ttychus03','broken-archive','Broken Archive','cores'),
    ('ttychus04','fireline','Fireline','firestorm'),
    ('ttychus05','rift-silence','Rift of Silence','fields'),
    ('tvalerian01','cinderfall','Cinderfall Landing','landing'),
    ('tvalerian02a','into-deep','Into the Deep','charges'),
    ('tvalerian02b','skybreaker','Skybreaker','platforms'),
    ('tvalerian03','last-charge','The Last Charge','artifact'),
]
TYPES = dict(
    SCV='pioneer', Marine='rifleman', Firebat='torchguard', Medic='triage_specialist',
    Marauder='breacher', Reaper='ridge_scout', Diamondback='rail_skimmer',
    Vulture='rail_skimmer', Hellion='cinder_runner', Goliath='warden_walker',
    SiegeTank='howitzer', SiegeTankSieged='howitzer_emplaced', Thor='atlas_walker',
    Odin='campaign_goliath', Banshee='night_harrier', VikingFighter='kestrel_interceptor',
    VikingAssault='kestrel_assault', Battlecruiser='dreadnought', Medivac='rampart_transport',
    Ghost='shade_agent', CommandCenter='colony_hub', OrbitalCommand='colony_hub',
    PlanetaryFortress='fortified_hub', Barracks='muster_hall', Factory='workshop',
    Starport='airframe_hangar', SupplyDepot='silo', Refinery='aether_tap',
    EngineeringBay='field_armory', Armory='vehicle_armory', FusionCore='ignition_core',
    BarracksTechLab='research_module', BarracksReactor='fabrication_module',
    Bunker='field_bunker', MissileTurret='sentry_turret', MercCompound='contract_post',
    Probe='mote', Zealot='sunblade', Stalker='skirmisher', DarkTemplar='duskblade',
    HighTemplar='storm_scribe', TemplarArchive='canticle_archive', DarkShrine='veil_sanctum', Immortal='bastion_walker', Colossus='spire_walker',
    Archon='lattice_archon', Sentry='aegis_warden', Phoenix='dawn_interceptor',
    Carrier='fleet_carrier', VoidRay='prism_ray', Observer='farsight_wisp',
    Zeratul='seer_neral', PrisonZealot='sunblade', Nexus='heartstone', Pylon='resonator', Gateway='waystone',
    WarpGate='waystone', PhotonCannon='shrine_cannon', Assimilator='aether_prism',
    Forge='prism_forge', CyberneticsCore='aegis_relay', Stargate='star_assembly',
    RoboticsFacility='robotics_foundry', RoboticsBay='aegis_relay',
    Drone='forager', Zergling='skitterling', Roach='bile_crawler', Hydralisk='blight_hurler',
    Baneling='sporeburst', Mutalisk='needlewing', BroodLord='brood_siege_flyer',
    Corruptor='corrosion_flyer', Ultralisk='carapace_bulwark', Brutalisk='carapace_bulwark',
    Infestor='mireweaver', Overlord='drift_sac', Overseer='spore_seer',
    Hatchery='brood_nest', Lair='brood_lair', Hive='brood_hive',
    SpawningPool='hatchling_pool', RoachWarren='bile_warren', HydraliskDen='spine_den',
    Spire='blight_spire', GreaterSpire='greater_blight_spire', EvolutionChamber='adaptation_chamber',
    InfestationPit='infestation_pit', SpineCrawler='thorn_watch', SporeCrawler='spore_watch',
    InfestedCivilian='blighted_colonist', InfestedTerranCampaign='blighted_rifleman',
    InfestedAbomination='carapace_bulwark', InfestedCC='blighted_complex',
    Virophage='infection_carrier', InfestableBiodome='civilian_habitat',
    ScienceFacility='secret_laboratory', LogisticsHeadquarters='broadcast_tower',
    FusionReactor='experiment_core', XelNagaShrine='memory_shrine',
    PreserverPrison='keeper_prison', OvermindRemains='ancient_tendril',
    Archive='memory_archive', DataCore='data_core', ArtifactVault='relic_vault',
    XelNagaVault='relic_vault', RipFieldGenerator='distortion_generator',
    TalDarimPrison='concord_prison', TalDarimPrisonCrystal='concord_prison',
    PlatformConnector='cooling_tower', Artifact='charged_relic', Loki='experimental_skyship',
)
RADIUS = dict(campaign_bulkhead=2.2, campaign_goliath=2.5, seer_neral=1.0, colony_hub=4.2, fortified_hub=4.2, heartstone=4.2, brood_nest=4.2,
              brood_lair=4.2, brood_hive=4.2, muster_hall=2.8, workshop=3,
              airframe_hangar=3, silo=1.8, aether_tap=2.6, field_armory=2.5,
              contract_post=2.7, vehicle_armory=2.5, ignition_core=2.5,
              research_module=1.25, fabrication_module=1.5, waystone=2.8,
              resonator=1.8, shrine_cannon=1.8, field_bunker=2.2, sentry_turret=1.6,
              memory_archive=3, broadcast_tower=2.8, cooling_tower=3,
              data_core=2.5, relic_vault=3, ancient_tendril=2.4,
              keeper_prison=2.2, distortion_generator=2.3, civilian_habitat=2,
              infection_carrier=2, experiment_core=3, secret_laboratory=3,
              charged_relic=2.5, memory_shrine=2, concord_prison=2,canticle_archive=2.5,veil_sanctum=2.5)
# Use the actual engine footprints for every imported static defense and tech
# structure. Treating an unlisted crawler as a small mobile actor can seal a
# corridor when its real collision footprint is created at runtime.
definitions=(Path(__file__).resolve().parents[1]/'scripts/engine/RTSData.gd').read_text(encoding='utf-8')
for name,body in re.findall(r'^\t"([^"]+)": \{(.*?)(?=^\t"|\Z)',definitions,re.M|re.S):
    radius=re.search(r'"radius":\s*([0-9.]+)',body)
    if radius and '"is_structure": true' in body:
        RADIUS[name]=max(RADIUS.get(name,0),float(radius.group(1)))
FLY = {'dreadnought','night_harrier','kestrel_interceptor','needlewing','crownspire',
       'lumen_carrier','dawn_interceptor','fleet_carrier','prism_ray','rampart_transport','brood_siege_flyer','corrosion_flyer',
       'drift_sac','spore_seer','farsight_wisp','experimental_skyship'}
FIXED = {'laboratory','shrines','charges'}

def build(source, output, terrain_only=False):
 for number,(mid,slug,title,kind) in enumerate(MAPS):
    p = source/mid
    info=(p/'original-MapInfo').read_bytes()
    width,height=unpack_from('<II',info,16)
    xml=ET.parse(p/'original-t3Terrain.xml')
    tileset=xml.find('heightMap').get('tileSet')
    a=info.index(tileset.encode()+b'\0')+len(tileset)+1
    left,bottom,right,top=unpack_from('<4I',info,a)
    cliffs=(p/'original-t3SyncCliffLevel').read_bytes()
    flags=(p/'original-t3CellFlags').read_bytes()
    paint=(p/'original-PaintedPathingLayer').read_bytes()
    sync=(p/'original-t3SyncHeightMap').read_bytes()
    ramps=[]
    for ramp in xml.iter('ramp'):
        v=list(map(float,re.findall(r'-?\d+\.\d+e[+-]\d+',ramp.get('mid'))))
        if len(v)==8:
            fx,fy,sx,sy,cx,cy,rw,rl=v
            ramps.append((cx,height-cy,fx,-fy,sx,-sy,rw,rl))
    def cell(x,y):
        row=height-1-y
        c=unpack_from('<H',cliffs,32+2*(row*width+x))[0]
        flag=flags[32+row*width+x]
        a=16+2048*row+4*x
        patch=paint[a:a+4]+paint[a+1024:a+1028]
        if c==0 and mid!='ttosh01':return 2
        for cx,cy,fx,fy,sx,sy,rw,rl in ramps:
            dx,dy=x+.5-cx,y+.5-cy
            if abs(dx*fx+dy*fy)<=rl+1.1 and abs(dx*sx+dy*sy)<=rw+.55:return 7
        if patch.count(0)>=4:return 1
        if patch.count(1)>=4:return 4
        vertices=[unpack_from('<h',sync,64+4*((height-yy)*(width+1)+xx))[0] for xx,yy in [(x,y),(x+1,y),(x,y+1),(x+1,y+1)]]
        if max(vertices)-min(vertices)>400:return 1
        return (3 if patch.count(0x81)>=4 else 0)|(0 if flag&2 else 4)
    root=ET.parse(p/'original-Objects').getroot()
    objects=root.findall('ObjectUnit')
    orig=[[cell(x,y) for x in range(width)] for y in range(height)]
    heights=[[min(255,max(0,round((unpack_from('<h',sync,64+4*((height-y)*(width+1)+x))[0]-2048)/16)+128)) for x in range(width+1)] for y in range(height+1)]
    # Destructible doors and rocks have their own collision actors. Their baked
    # editor obstruction must not survive underneath the actor after it dies.
    gates=[]
    for o in objects:
        typ=o.get('UnitType','')
        if not ('Gate' in typ or typ.startswith('Destructible') or typ in ['Blocker4x4','SpacePlatformCliffDoor0']):continue
        x,y,_=map(float,o.get('Position').split(','));y=height-y
        radius=4 if 'Gate' in typ else 3
        for yy in range(max(0,floor(y-radius)),min(height,floor(y+radius)+1)):
            for xx in range(max(0,floor(x-radius)),min(width,floor(x+radius)+1)):
                if orig[yy][xx]!=2:orig[yy][xx]=4
        if not typ.endswith('Lowered') and typ!='SpacePlatformCliffDoor0':
            gates.append(o)
    w,h=round(width*SCALE),round(height*SCALE)
    cells=[bytearray(orig[min(height-1,floor((y+.5)/SCALE))][min(width-1,floor((x+.5)/SCALE))] for x in range(w)) for y in range(h)]
    def sample(x,y):
        ox,oy=x/SCALE,y/SCALE
        sx,sy=min(width-1,floor(ox)),min(height-1,floor(oy))
        u,v=ox-sx,oy-sy
        a,b=heights[sy][sx:sx+2];c,d=heights[sy+1][sx:sx+2]
        return max(0,min(255,round(a+(b-a)*u+(c-a)*v if u+v<=1 else d+(c-d)*(1-u)+(b-d)*(1-v))))
    bounds=[left*SCALE,(height-top)*SCALE,(right-left)*SCALE,(top-bottom)*SCALE]
    def clear(x,y,r,build=False):
        if not(bounds[0]+r<x<bounds[0]+bounds[2]-r and bounds[1]+r<y<bounds[1]+bounds[3]-r):return False
        return all(cells[yy][xx]&3 not in ((1,2,3) if build else (1,2)) for yy in range(floor(y-r),floor(y+r)+1) for xx in range(floor(x-r),floor(x+r)+1))
    occupied=[]
    def place(x,y,r,build=False,collision=True):
        for d in range(41):
            for angle in range(24 if d else 1):
                a,b=x+d*.5*cos(tau*angle/24),y+d*.5*sin(tau*angle/24)
                if clear(a,b,r,build) and (not collision or all(hypot(a-c,b-e)>=r+f+.35 for c,e,f in occupied)):
                    return round(a,3),round(b,3)
        return None
    def pos(o):
        x,y,*_=map(float,o.get('Position').split(','))
        return x*SCALE,(height-y)*SCALE
    # These script-owned actors are present as neutral/editor objects in the source.
    friendly={
      'broadcast':{'228'},'prisons':set(),
      'tendrils':{'2','88','173'},'last_stand':{'716'},
    }.get(kind,set())
    units=[];resources=[];objectives=[];bonus=[];sites=[];cache=[];recruits=[]
    hubs=[o for o in objects if o.get('UnitType') in ['CommandCenter','Nexus'] and (o.get('Player')=='1' or o.get('Id') in friendly)]
    hub=pos(hubs[0]) if hubs else None
    if kind=='prisons':
        hubs=[o for o in objects if o.get('Player')=='1' and o.get('UnitType')=='Nexus'];hub=pos(hubs[0])
    for o in hubs:occupied.append((*pos(o),4.4))
    for o in objects:
        typ=o.get('UnitType','');x,y=pos(o)
        if typ in ['MineralField','RichMineralField','VespeneGeyser','SpacePlatformGeyser','Refinery','Assimilator','Extractor']:
            gas=typ not in ['MineralField','RichMineralField'];r=2.6 if gas else 1.3
            # Preserve source radial ratios; the horizontal scaling already accounts for footprint size.
            pp=place(x,y,r)
            if not pp:continue
            resources.append(dict(type='aether_vent' if gas else 'crystal_field',x=pp[0],y=pp[1],amount=int(o.get('Resources',2250 if gas else 1500))))
            occupied.append((*pp,r))
        elif typ in ['ProtossRelic','DefilerBones','DevourerTissueSampleTube','ZergSample']:
            pp=place(x,y,.4,collision=False)
            if pp:bonus.append(dict(point=pp,kind='sample',source_id=o.get('Id'),track='concord' if typ=='ProtossRelic' else 'brood'))
        elif typ in ['NaturalGas','NaturalMinerals','PalletGas','PalletMinerals']:
            pp=place(x,y,.4,collision=False)
            if pp:cache.append(dict(point=pp,gas=typ.endswith('Gas')))
    target_types={
      'containment':['Hive'], 'escort':['CommandCenter','PlanetaryFortress'],
      'broadcast':['LogisticsHeadquarters'], 'laboratory':['FusionReactor'],
      'shrines':['XelNagaShrine'], 'prisons':['PreserverPrison'], 'tendrils':['OvermindRemains'],
      'last_stand':[], 'cores':['DataCore'],'firestorm':['ArtifactVault'],
      'fields':['XelNagaVault'],'landing':[], 'charges':[],
      'platforms':['PlatformConnector'],'artifact':[],
    }[kind]
    neutrals={'XelNagaShrine','OvermindRemains','InfestableBiodome','TalDarimPrison','TalDarimPrisonCrystal'}
    for o in sorted(objects,key=lambda o:(o not in hubs,TYPES.get(o.get('UnitType')) not in RADIUS,o.get('Player')!='1')):
        typ=o.get('UnitType','');id=o.get('Id');owner=int(o.get('Player','0'))
        underground=typ.endswith('Burrowed') and typ[:-8] in TYPES
        if underground:typ=typ[:-8]
        if o in gates:
            TYPES[typ]='campaign_bulkhead'
        if typ not in TYPES:continue
        if kind=='containment' and id in ['1043','1070']:continue # off-map script staging hives
        if kind=='charges' and typ in ['Marine','Medic','Firebat'] and owner==0:continue
        if (kind=='landing' and owner in [8,9]) or (kind=='last_stand' and owner==10):continue
        if typ=='Odin' and kind=='escort':owner=1
        if kind=='broadcast' and owner==7:owner=1
        if (kind=='last_stand' and owner==2) or (kind=='platforms' and owner==9) or (kind=='fields' and owner==6) or (kind=='laboratory' and owner==8):owner=1
        recruit=(kind=='charges' and owner==4) or (kind=='containment' and owner==6 and typ=='Marine') or (kind=='laboratory' and typ=='PrisonZealot') or (kind=='shrines' and owner==2) or (kind=='cores' and owner in [3,6] and TYPES[typ] not in RADIUS) or (kind=='fields' and owner==7) or (kind=='landing' and owner in [3,4])
        if kind=='prisons' and owner==5:owner=0
        if recruit:owner=0
        if id in friendly:owner=1
        if kind=='tendrils' and owner==10:owner=1
        if kind=='prisons' and owner==2:continue # cinematic actors
        if typ in neutrals:owner=0
        owner=1 if owner==1 else 0 if owner==0 else 2
        t=TYPES[typ];x,y=pos(o);r=RADIUS.get(t,.7)
        if typ in ['Refinery','Assimilator']:
            rr=next((v for v in resources if v['type']=='aether_vent' and hypot(v['x']-x,v['y']-y)<12),None)
            if not rr:continue
            pp=(rr['x'],rr['y'])
        elif t in ['research_module','fabrication_module'] and owner==1:
            parent=min((u for u in units if u['owner']==1 and u['type'] in ['muster_hall','workshop','airframe_hangar']),key=lambda u:hypot(u['x']-x,u['y']-y),default=None)
            pp=(parent['x']+5.5,parent['y']) if parent and hypot(parent['x']-x,parent['y']-y)<12 else place(x,y,r,True)
        elif o in hubs:pp=(x,y)
        elif t in FLY or typ in ['TalDarimPrison','TalDarimPrisonCrystal']:pp=(round(x,3),round(y,3))
        else:pp=place(x,y,r,build=t in RADIUS and owner==1,collision=t in RADIUS or owner==1)
        if not pp:continue
        u=dict(type=t,owner=owner,x=pp[0],y=pp[1],id='source_'+id)
        # The editor's unit AI properties have an Active checkbox for each
        # campaign difficulty (1..4). Missing entries default to active.
        inactive=[['casual','normal','hard','brutal'][int(flag.get('Index'))-1]
                  for flag in o.findall('AIActive')
                  if flag.get('Value')=='0' and flag.get('Index') in ['1','2','3','4']]
        if inactive:u['disabled_difficulties']=inactive
        if underground:u['burrowed']=True
        if t in ['pioneer','mote'] and owner==1:u['auto_harvest']=True
        units.append(u)
        if recruit:recruits.append(u['id'])
        if t in RADIUS and typ not in ['Refinery','Assimilator'] and o not in hubs:occupied.append((*pp,r))
        if typ in target_types and (owner!=1):
            if kind=='escort' and id=='3':continue
            objectives.append(u['id'])
        if typ in ['TalDarimPrison','TalDarimPrisonCrystal','ScienceFacility','Loki','WarpGate','Virophage']:
            sites.append(u['id'])
    def add(t,source_xy,id,owner=1):
        x,y=source_xy[0]*SCALE,(height-source_xy[1])*SCALE
        pp=place(x,y,RADIUS.get(t,.7),collision=False)
        if pp:units.append(dict(type=t,owner=owner,x=pp[0],y=pp[1],id=id))
    points={o.get('Id'):o for o in root.findall('ObjectPoint')}
    if kind=='laboratory':
        party=[('captain_vale','283')]+[('rifleman',id) for id in ['7','15','159','182','227']]+[('triage_specialist',id) for id in ['279','245']]
        for j,(t,id) in enumerate(party):
            px,py,_=map(float,points[id].get('Position').split(','));add(t,(px,py),'team_'+str(j))
    if kind=='charges':
        px,py,_=map(float,points['220'].get('Position').split(','))
        for j,t in enumerate(['captain_vale','commander_rook','engineer_holt','doctor_aster']):add(t,(px+j%2*1.5,py+j//2*1.5),'team_'+str(j))
        charges=[o for o in objects if o.get('UnitType')=='NukePack']
        for j,o in enumerate(charges):
            pp=place(*pos(o),2.1,collision=False)
            if pp:
                id='seismic_'+str(j);units.append(dict(type='seismic_charge',owner=0,x=pp[0],y=pp[1],id=id));objectives.append(id)
    if kind=='tendrils':
        add('seer_neral',(31,35),'seer_neral')
    # Script-triggered starting workers/support are represented explicitly.
    if hub and kind not in FIXED:
        worker='mote' if mid.startswith('tzeratul') else 'pioneer'
        if not any(u['owner']==1 and u['type']==worker for u in units):
            for j in range(8):
                pp=place(hub[0]+6+j%4*1.6,hub[1]+6+j//4*1.6,.6,collision=False)
                if pp:units.append(dict(type=worker,owner=1,x=pp[0],y=pp[1],id='crew_'+str(j),auto_harvest=True))
    if kind=='prisons' and hub:
        for j,t in enumerate(['resonator','waystone','sunblade','sunblade','skirmisher','skirmisher']):
            pp=place(hub[0]+8+j%3*5,hub[1]+j//3*6,RADIUS.get(t,.7),True,t in RADIUS)
            if pp:
                units.append(dict(type=t,owner=1,x=pp[0],y=pp[1],id='arrival_'+str(j)))
                if t in RADIUS:occupied.append((*pp,RADIUS[t]))
    # Base arrives after the surprise assault in broadcast mode.
    if kind=='broadcast' and hub and not any(u['owner']==1 and u['type']=='muster_hall' for u in units):
        for j,t in enumerate(['muster_hall','silo','silo']+['pioneer']*8):
            pp=place(hub[0]+9+j%3*4,hub[1]+8+j//3*3,RADIUS.get(t,.7),t in RADIUS,t in RADIUS)
            if pp:
                units.append(dict(type=t,owner=1,x=pp[0],y=pp[1],id='landing_'+str(j),auto_harvest=t=='pioneer'))
                if t in RADIUS:occupied.append((*pp,RADIUS[t]))
    if kind=='broadcast' and hub:
        units=[u for u in units if not (u.get('id','').startswith('crew_') and u['owner']==1)]
    if kind=='escort':
        owners={'source_'+o.get('Id'):int(o.get('Player','0')) for o in objects}
        objectives=sorted(objectives,key=lambda id:owners.get(id,0))[:5]
    faction='aliens' if mid.startswith('tzeratul') else 'humans'
    enemy='humans' if kind in ['escort','broadcast','laboratory'] else 'aliens' if kind in ['prisons','firestorm','fields'] else 'monsters'
    mission=dict(tileset=tileset,kind=kind,source_map=mid,source_dimensions=[width,height],horizontal_scale=SCALE,
                 objectives=objectives,bonus=bonus,sites=sites,caches=cache,recruits=recruits,
                 defend=hub or [next(u['x'] for u in units if u['owner']==1),next(u['y'] for u in units if u['owner']==1)])
    if kind=='laboratory':
        for id in ['2957','2958','2959','2960']:
            bonus.append(dict(point=pos(points[id]),kind='sample',track='concord'))
        px,py,_=map(float,points['481'].get('Position').split(','));add('carapace_bulwark',(px,py),'lab_behemoth',2)
        mission['bonus_targets']=['lab_behemoth']
        mission['exit']=[80.1098*SCALE,(height-26.46)*SCALE]
        mission['escape_start']=[105.7275*SCALE,(height-172.7775)*SCALE]
    if kind=='shrines':
        # First shrine lies west of the start, before the northern plateau.
        mission['objectives']=['source_7','source_73','source_74']
        escape=next(o for o in objects if o.get('Id')=='192')
        mission['exit']=pos(escape)
        mission['reinforcements']=[dict(point=[x*SCALE,(height-y)*SCALE],radius=6.5415*SCALE) for x,y in [(93.4306,94.926),(109.1572,75.106)]]
        regions=ET.parse(p/'original-Regions').getroot()
        def region_shapes(id):
            shapes=[]
            for shape in regions.find(f"region[@id='{id}']").findall('shape'):
                center=shape.find('center');quad=shape.find('quad')
                if center is not None:
                    x,y=map(float,center.get('value').split(','));r=float(shape.find('radius').get('value'))
                    shapes.append(dict(circle=[x*SCALE,(height-y)*SCALE,r*SCALE]))
                elif quad is not None:
                    x1,y1,x2,y2=map(float,quad.get('value').split(','));shapes.append(dict(rect=[x1*SCALE,(height-y2)*SCALE,(x2-x1)*SCALE,(y2-y1)*SCALE]))
            return shapes
        mission['vision_triggers']=[dict(enter=region_shapes(a),reveal=region_shapes(b)) for a,b in
            [(35,70),(26,2),(83,1),(17,17),(11,11),(72,72),(31,8),(13,13),(40,40),(45,43),(19,19),(56,57),(32,32),(73,73),(21,21),(53,53),(71,101),(124,124)]]
    if kind=='artifact':mission['charge_seconds']=1800
    if kind=='platforms':
        mission['platforms']={}
        mission['sky_boss']=[30.7683*SCALE,(height-27.0852)*SCALE]
        mission['sky_guard']=[106.2797*SCALE,(height-110.5598)*SCALE]
        regions=ET.parse(p/'original-Regions').getroot()
        for region in regions.findall('region'):
            if region.get('id') not in ['1','2','3','4']:continue
            tower={'1':'source_108','2':'source_90','3':'source_96','4':'source_29'}[region.get('id')]
            shapes=[]
            for shape in region.findall('shape'):
                quad=shape.find('quad');center=shape.find('center')
                if quad is not None:
                    x1,y1,x2,y2=map(float,quad.get('value').split(','))
                    shapes.append(dict(rect=[x1*SCALE,(height-y2)*SCALE,(x2-x1)*SCALE,(y2-y1)*SCALE]))
                elif center is not None:
                    x,y=map(float,center.get('value').split(','));radius=float(shape.find('radius').get('value'))
                    shapes.append(dict(circle=[x*SCALE,(height-y)*SCALE,radius*SCALE]))
            mission['platforms'][tower]=shapes
    if kind=='charges':
        mission['handoffs']=[[36.192*SCALE,(height-111.6118)*SCALE],[193.8698*SCALE,(height-46.17)*SCALE]]
        mission['boss']=[159.8918*SCALE,(height-82.098)*SCALE]
    if kind=='landing':
        for j,id in enumerate(['1189','1190','1191']):
            x,y,_=map(float,points[id].get('Position').split(','));add('brood_tunnel_worm',(x,y),'siege_tunnel_'+str(j),2)
            mission['objectives'].append('siege_tunnel_'+str(j))
        mission['marshal']=[165.0971*SCALE,(height-89.2834)*SCALE]
        regions=ET.parse(p/'original-Regions').getroot()
        def drop_region(id):
            shape=regions.find(f"region[@id='{id}']/shape")
            center=shape.find('center')
            if center is not None:x,y=map(float,center.get('value').split(','))
            else:
                x1,y1,x2,y2=map(float,shape.find('quad').get('value').split(','));x,y=(x1+x2)/2,(y1+y2)/2
            return [x*SCALE,(height-y)*SCALE]
        mission['drops']=[dict(at=0,point=pos(points['388']),units={'rifleman':5})]
        for at,region,roster in [(167,3,{'breacher':3,'rifleman':2}),(282,9,{'workshop':1,'pioneer':3}),
            (432,5,{'howitzer':2,'rifleman':4}),(552,13,{'airframe_hangar':1,'pioneer':3}),
            (702,4,{'warden_walker':4,'rifleman':4}),(822,6,{'night_harrier':3,'cinder_runner':3}),
            (822,10,{'kestrel_assault':4,'cinder_runner':2}),(972,8,{'rifleman':8,'atlas_walker':2}),
            (972,14,{'rifleman':8,'dreadnought':2})]:
            mission['drops'].append(dict(at=at,point=drop_region(region),units=roster))
    if kind=='shrines':
        mission['bonus_targets']=['source_'+o.get('Id') for o in objects if o.get('UnitType')=='Hatchery'][:3]
    if kind=='prisons':mission['power_sites']=['source_43','source_179']
    if kind=='cores':
        mission['rescue_sites']=[dict(point=pos(o),units=['rifleman','rifleman','breacher']) for o in objects if o.get('UnitType')=='HerculesLander']
        mission['matriarch_start']=[59.005*SCALE,(height-27.5693)*SCALE]
        mission['bonus_targets']=['source_'+o.get('Id') for o in objects if o.get('UnitType')=='Brutalisk']
    if kind in ['last_stand','artifact']:
        ids=['112','368','718','719'] if kind=='last_stand' else ['112','113','114','309']
        mission['raid_origins']=[pos(points[id]) for id in ids]
    if kind=='shrines':mission['exit']=[170.8583*SCALE,(height-17.7443)*SCALE]


    scenario=dict(name=title,seed=1930+number,decor=False,fog_of_war=True,
        map=dict(width=w,height=h,terrain_grid=f'res://assets/terrain/campaign-{slug}-terrain.json'),
        players={'1':dict(faction=faction,crystal=1500 if kind=='last_stand' else 400,aether=1500 if kind=='last_stand' else 150),
                 '2':dict(faction=enemy,crystal=0,aether=0)},resources=resources,units=units,mission=mission)
    if terrain_only:
        scenario=json.loads((output/f'scenarios/campaign-{slug}.json').read_text(encoding='utf-8-sig'))
    world_heights=[bytearray(sample(x,y) for x in range(w+1)) for y in range(h+1)]
    # Give each starting footprint its actual Starfall clearance. This changes
    # the height mesh too, rather than leaving invisible walkable cliff cells.
    pads=[]
    bases=[u for u in scenario['units'] if u['owner']==1 and u['type'] in ['colony_hub','heartstone']]
    for u in scenario['units']:
        if u['owner']==1 and u['type'] in RADIUS:
            pads.append((u['x'],u['y'],RADIUS[u['type']]+1.0,True))
    for resource in scenario['resources']:
        if any(hypot(resource['x']-u['x'],resource['y']-u['y'])<33 for u in bases):
            pads.append((resource['x'],resource['y'],2.7 if resource['type']=='crystal_field' else 3.7,False))
    for px,py,radius,square in pads:
        cx,cy=round(px),round(py)
        if not(0<=cx<w and 0<=cy<h):continue
        z=world_heights[cy][cx]
        for yy in range(max(0,floor(py-radius)),min(h,floor(py+radius)+1)):
            for xx in range(max(0,floor(px-radius)),min(w,floor(px+radius)+1)):
                if not square and hypot(xx+.5-px,yy+.5-py)>radius:continue
                cells[yy][xx]=0
                for vy,vx in [(yy,xx),(yy+1,xx),(yy,xx+1),(yy+1,xx+1)]:world_heights[vy][vx]=z
    # A source one-cell bend can lose its interior to integer resampling. Widen
    # the authored walking corridor, changing the mesh and pathing together.
    routes=[]
    if mid=='thanson03a':
        routes=[([68.8,222.2],[121,136]),([121,136],[66,108.3]),([66,108.3],[95.25,62.25]),
                ([155.9,158.4],[160.3,151]),([160.3,151],[110.9,106.5]),([110.9,106.5],[95.25,62.25])]
    if kind=='laboratory':routes=[(mission['escape_start'],mission['exit'])]
    if kind=='charges':
        starts=[[next(u['x'] for u in units if u['id']=='team_0'),next(u['y'] for u in units if u['id']=='team_0')]]+mission['handoffs']
        for origin,id in zip(starts,objectives):
            target=next(u for u in units if u['id']==id);routes.append((origin,[target['x'],target['y']]))
    for start,end in routes:
        a=(round(start[0]),round(start[1]));b=(round(end[0]),round(end[1]))
        frontier=[(0,a)];cost={a:0};previous={}
        while frontier:
            _,v=heapq.heappop(frontier)
            if v==b:break
            for d in [(1,0),(-1,0),(0,1),(0,-1)]:
                n=(v[0]+d[0],v[1]+d[1]);x,y=n
                if not(1<=x<w-1 and 1<=y<h-1) or cells[y][x]&3 in [1,2]:continue
                tight=sum(cells[yy][xx]&3 in [1,2] for yy in range(max(0,y-2),min(h,y+3)) for xx in range(max(0,x-2),min(w,x+3)))
                nc=cost[v]+1+tight*4
                if nc<cost.get(n,1e20):
                    cost[n]=nc;previous[n]=v;heapq.heappush(frontier,(nc+abs(x-b[0])+abs(y-b[1]),n))
        if b not in cost:continue
        path=[b]
        while path[-1]!=a:path.append(previous[path[-1]])
        for x,y in path:
            z=world_heights[y][x]
            if not any(cells[yy][xx]&3 in [1,2] for yy in range(max(0,y-2),min(h,y+3)) for xx in range(max(0,x-2),min(w,x+3))):continue
            for yy in range(max(0,y-2),min(h,y+3)):
                for xx in range(max(0,x-2),min(w,x+3)):
                    cells[yy][xx]=4
                    for vy,vx in [(yy,xx),(yy+1,xx),(yy,xx+1),(yy+1,xx+1)]:world_heights[vy][vx]=z
    terrain=dict(reference=f'{mid} measured terrain and pathing, horizontal scale {SCALE}',align_cliff_edges=True,
        playable_bounds=bounds,height_rows=[b64encode(row).decode() for row in world_heights],
        pathing_rows=[b64encode(row).decode() for row in cells])
    files=[(output/f'assets/terrain/campaign-{slug}-terrain.json',terrain)]
    if not terrain_only:files.append((output/f'scenarios/campaign-{slug}.json',scenario))
    for file,data in files:
        file.write_text(json.dumps(data,indent=2)+'\n',encoding='utf-8',newline='\n')
    print(slug,w,h,len(units),'actors',len(objectives),'objectives',flush=True)

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('source',type=Path);parser.add_argument('--game',type=Path,default=Path('games/robos-rts'))
    parser.add_argument('--refresh-frontier',action='store_true')
    args=parser.parse_args()
    if args.refresh_frontier:
        SCALE=1.5
        MAPS=[('ttosh01','redstone-claim','Redstone Claim','containment'),('ttychus01','shattered-shrine','The Shattered Shrine','containment'),('thanson03a','sanctuary-skies','Sanctuary Skies','containment')]
    build(args.source,args.game,args.refresh_frontier)
