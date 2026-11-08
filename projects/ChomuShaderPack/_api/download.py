import json, os, urllib.request, sys
UA={'User-Agent':'ChomuShaderPack/0.1 (Godot addon)'}
def get(u):
    return urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=120).read()
def save(u,p):
    if os.path.exists(p) and os.path.getsize(p)>0: return os.path.getsize(p)
    os.makedirs(os.path.dirname(p),exist_ok=True)
    b=get(u); open(p,'wb').write(b); return len(b)
root='addons/chomu_shaders/assets'
HDRIS={'clear_day':'kloofendal_48d_partly_cloudy_puresky','sunset':'venice_sunset','overcast':'overcast_soil_puresky',
 'night':'moonlit_golf','foggy':'misty_pines','urban':'wide_street_01','city_night':'shanghai_bund'}
TEX={'road':'asphalt_02','wet_asphalt':'asphalt_04','concrete':'concrete_floor_worn_001','brick':'red_brick_03',
 'sidewalk':'pavement_02','metal':'metal_plate','grass':'leafy_grass','wood':'weathered_brown_planks','plaster':'beige_wall_001'}
MODELS=['street_lamp_01','concrete_road_barrier','fire_hydrant']
credits=[]; total=0
for role,i in HDRIS.items():
    f=json.loads(get('https://api.polyhaven.com/files/'+i)); info=json.loads(get('https://api.polyhaven.com/info/'+i))
    total+=save(f['hdri']['2k']['hdr']['url'],f'{root}/hdri/{i}_2k.hdr')
    total+=save(info['thumbnail_url'].replace('format=webp','format=png'),f'{root}/hdri/{i}_thumb.png')
    credits.append(('HDRI',role,i,info['name'],info['authors']))
MAPK={'Diffuse':'diff','nor_gl':'nor_gl','Rough':'rough','AO':'ao','Displacement':'disp','arm':'arm'}
for role,i in TEX.items():
    f=json.loads(get('https://api.polyhaven.com/files/'+i)); info=json.loads(get('https://api.polyhaven.com/info/'+i))
    for k,s in MAPK.items():
        if k in f and '1k' in f[k]:
            e=f[k]['1k'].get('jpg') or f[k]['1k'].get('png')
            total+=save(e['url'],f'{root}/textures/{i}/{i}_{s}_1k.'+e['url'].rsplit('.',1)[1])
    total+=save(info['thumbnail_url'].replace('format=webp','format=png'),f'{root}/textures/{i}/{i}_thumb.png')
    credits.append(('Texture',role,i,info['name'],info['authors']))
for i in MODELS:
    f=json.loads(get('https://api.polyhaven.com/files/'+i)); info=json.loads(get('https://api.polyhaven.com/info/'+i))
    g=f['gltf']['1k']['gltf']
    total+=save(g['url'],f'{root}/models/{i}/{i}_1k.gltf')
    for rel,e in g['include'].items(): total+=save(e['url'],f'{root}/models/{i}/{rel}')
    credits.append(('Model','prop',i,info['name'],info['authors']))
json.dump(credits,open('_api/credits.json','w'),indent=1)
print('bytes',total)
