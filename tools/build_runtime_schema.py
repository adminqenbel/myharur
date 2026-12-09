"""Build the bounded runtime-3 JSON Schema used by PostgreSQL publication checks."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ID = {'type': 'string', 'pattern': '^[a-z][a-z0-9_]{0,39}$'}


def obj(properties, required=None):
    return {'type': 'object', 'properties': properties,
            'required': list(properties) if required is None else required, 'additionalProperties': False}


def array(items, maximum, minimum=0, unique=False):
    return {'type': 'array', 'items': items, 'minItems': minimum,
            'maxItems': maximum, **({'uniqueItems': True} if unique else {})}


def enum(*values):
    return {'enum': list(values)}


def num(low, high, integer=False):
    return {'type': 'integer' if integer else 'number', 'minimum': low, 'maximum': high}


def text(limit):
    return obj({'en': {'type': 'string', 'maxLength': limit, 'pattern': r'^[^\x00-\x08\x0B\x0C\x0E-\x1F]*$'},
                'ta': {'type': 'string', 'maxLength': limit, 'pattern': r'^[^\x00-\x08\x0B\x0C\x0E-\x1F]*$'}}, [])


def build():
    native = ['home','news','weather','reports','events','jobs','account','support','notifications','report','signin','features']
    icons = ['home','news','weather','reports','account','features','help','place','event','work','info','school','heart','phone']
    action = obj({'type': enum('native','page','external','refresh'),
                  'target': {'type': 'string', 'maxLength': 500}}, ['type'])
    action['allOf'] = [
        {'if': {'properties': {'type': {'const': 'native'}}}, 'then': {'required': ['target'], 'properties': {'target': enum(*native)}}},
        {'if': {'properties': {'type': {'const': 'page'}}}, 'then': {'required': ['target'], 'properties': {'target': ID}}},
        {'if': {'properties': {'type': {'const': 'external'}}}, 'then': {'required': ['target'], 'properties': {'target': {'type':'string','maxLength':500,'pattern':r'^https://[A-Za-z][A-Za-z0-9.-]*\.[A-Za-z]{2,}(:443)?(/[^\s]*)?(\?[^\s]*)?(#[^\s]*)?$'}}}},
    ]
    field = obj({'id': ID, 'type': enum('text','paragraph','email','phone','number','choice','check','date'),
                 'label': text(80), 'required': {'type': 'boolean'}, 'max_length': num(1,500,True),
                 'options': array(obj({'value': ID, 'label': text(80)}),12,1),
                 'min': num(-1000000,1000000), 'max': num(-1000000,1000000)}, ['id','type','label','required'])
    field['allOf'] = [
        {'not': {'properties': {'id': enum('password','otp','token','secret')}}},
        {'if': {'properties': {'type': {'const':'choice'}}}, 'then': {'required':['options']}},
    ]
    expression = {'oneOf': [obj({'field': ID}), obj({'const':num(-1000000,1000000)}),
        obj({'op': enum('add','subtract','multiply','divide','min','max','power'),
             'args': array({'$ref':'#/$defs/expression'},4,1)})]}
    node_types = ['text','image','icon','button','card','column','row','grid','divider','spacer','notice','accordion','collection','form','calculator','metric']
    node = obj({'id': ID,'type':enum(*node_types), 'text':text(1200),'subtitle':text(1200),
                'image':ID,'action':action,'children':array({'$ref':'#/$defs/node'},24),
                'items':array(obj({'title':text(120),'body':text(1200)}),12),
                'fields':array(field,8,1),'source':enum('news','reports','events','jobs'),
                'style':enum('body','title','caption','primary','success','warning'),
                'columns':num(1,3,True),'space':num(0,48),'value':{'type':'string','maxLength':40},
                'expression':{'$ref':'#/$defs/expression'}}, ['id','type'])
    node['allOf'] = []
    for name, required in {'image':['image'],'icon':['value'],'button':['action'],
                           'accordion':['items'],'collection':['source'],'form':['fields'],
                           'calculator':['fields','expression'],'metric':['value']}.items():
        node['allOf'].append({'if':{'properties':{'type':{'const':name}}},'then':{'required':required}})
    node['allOf'].append({'if':{'required':['children']},'then':{'properties':{'type':enum('column','row','grid','card')}}})
    node['allOf'].append({'if':{'properties':{'type':{'const':'row'}}},'then':{'properties':{'children':{'maxItems':3}}}})
    asset = obj({'kind':enum('image','font'), 'path':{'type':'string','pattern':r'^[a-f0-9]{64}\.(png|jpg|webp|ttf|otf)$'},
                 'sha256':{'type':'string','pattern':'^[a-f0-9]{64}$'},'bytes':num(1,2097152,True)})
    page = obj({'id':ID,'title':text(80),'icon':enum(*icons),'audience':enum('public','member','staff'),
                'enabled':{'type':'boolean'},'nodes':array({'$ref':'#/$defs/node'},24)})
    manifest = obj({'enabled':{'type':'boolean'},
        'branding':obj({'logo':{'type':['string','null']},'font':{'type':['string','null']},
                        'splash':enum('none','fade','write'),'splash_ms':num(0,2000,True)}),
        'theme':obj({'palette':enum('blue','indigo','teal'),'background':enum('grouped','white','blue_tint'),
                     'text_scale':num(.9,1.15),'motion':enum('full','reduced')}),
        'navigation':obj({'order':array(enum('home','news','weather','reports','features','account'),6,3,True),
                          'labels':{'type':'object','propertyNames':enum('home','news','weather','reports','features','account'),
                                    'additionalProperties':text(24)}}),
        'assets':{'type':'object','maxProperties':12,'propertyNames':ID,'additionalProperties':asset},
        'pages':array(page,6),
        'placements':{'type':'object','propertyNames':enum('home_top','home_bottom','login_before','login_after',
            'onboarding_before','onboarding_after','account_top','account_bottom'),
            'additionalProperties':array({'$ref':'#/$defs/node'},24)},
    })
    schema = obj({'schema':{'const':3},'density':enum('comfortable','compact'),'blocks':{'type':'array','minItems':1,'maxItems':12},
                  'screens':{'type':'object'},'runtime':manifest})
    schema['$schema'] = 'https://json-schema.org/draft/2020-12/schema'
    schema['$defs'] = {'node':node,'expression':expression}
    return schema


if __name__ == '__main__':
    destination = ROOT/'tools/runtime-v3.schema.json'
    destination.write_text(json.dumps(build(),indent=2)+'\n',encoding='utf-8')
    print(destination.name)
