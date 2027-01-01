import json, time, uuid, urllib.request, urllib.error, sys

base = sys.argv[1]
rollback = sys.argv[2]
assert base.startswith('http://127.0.0.1:') and rollback.startswith('http://127.0.0.1:')
metrics = []
def call(path, body=None, token=None, features='', endpoint=base, method='POST'):
    data = None if method == 'GET' else json.dumps(body or {}, separators=(',', ':')).encode()
    headers = {'Content-Type':'application/json','X-Live-Sync-Features':features}
    if token: headers['Authorization']='Bearer '+token
    start=time.perf_counter()
    try:
        response=urllib.request.urlopen(urllib.request.Request(endpoint+'/api/live/v3/'+path,data=data,headers=headers,method=method),timeout=30)
    except urllib.error.HTTPError as error:
        response=error
    raw=response.read(); value=json.loads(raw)
    metrics.append({'endpoint':'new' if endpoint==base else 'old','path':path,'status':response.status,'error':value.get('error'),'sent':len(data or b''),'received':len(raw),'ms':round((time.perf_counter()-start)*1000,3)})
    return response.status,value

identity={'email':'probe-'+uuid.uuid4().hex+'@example.com','password':'synthetic-protocol-only-password'}
registered=call('register',identity)
assert registered[0] in (200,201,202), registered
_,session=call('login',dict(identity,device_name='probe'))
token=session['access_token']
try:
    _,info=call('info',method='GET')
    assert {'field_delta_v1','snapshot_kinds_v1','e2ee_state_known_v1'} <= set(info['capabilities'])
    _,oldinfo=call('info',endpoint=rollback,method='GET')
    assert 'snapshot_kinds_v1' not in oldinfo['capabilities']
    _,initial=call('snapshot',token=token)
    seq=int(initial['sequence']); cursor=initial['cursor']; epoch=initial['library_epoch']
    def push(entity, changes, features=''):
        global seq,cursor
        seq+=1
        body={'id':uuid.uuid4().hex,'sequence':str(seq),'cursor':cursor,'library_epoch':epoch,'groups':[{'entity':entity,'generation':'1','work_generation':'1','changes':[dict(id=uuid.uuid4().hex,field=field,base_revision=revision,operation='set',value=value) for field,value,revision in changes]}]}
        code,result=call('push',body,token,features)
        assert code==200,(code,result)
        assert all(a['status']=='accepted' for a in result['acks']),result['acks']
        cursor=result.get('next_cursor',cursor)
        return body,result
    work={'kind':'work','source_key':'synthetic','url':'/work/1'}
    push(work,[('favorite',True,'0'),('metadata',{'name':'Synthetic','item_type':'manga'},'0')])
    chapter={'kind':'chapter','source_key':'synthetic','work_url':'/work/1','url':'/chapter/1'}
    _,seed=push(chapter,[('bookmark',False,'0'),('progress',{'kind':'page','position':1,'total':30},'0')])
    baseline=cursor
    state=seed['states'][0]
    body,delta=push(chapter,[('bookmark',True,state['fields']['bookmark']['revision'])],'field_delta_v1,compact_receipt_v1')
    assert delta['states'][0]['delta'] is True
    assert list(delta['states'][0]['fields'])==['bookmark']
    _,again=call('push',body,token,'field_delta_v1,compact_receipt_v1')
    assert 'delta' not in again['states'][0]
    assert again['acks']==delta['acks']
    _,full=call('pull',{'cursor':baseline,'library_epoch':epoch},token)
    full_bytes=metrics[-1]['received']
    _,short=call('pull',{'cursor':baseline,'library_epoch':epoch},token,'field_delta_v1')
    short_bytes=metrics[-1]['received']
    assert short['changes'][0]['delta'] is True
    assert short['changes'][0]['fields']=={'bookmark':full['changes'][0]['fields']['bookmark']}
    push({'kind':'settings','url':'reader'},[('preference.reader_mode',{'value':0},'0')])
    for first in range(0,200,50):
        push({'kind':'settings','url':'glitch'}, [('preference.client.synthetic_'+str(i),{'value':'x'*12000},'0') for i in range(first,first+50)])
    _,page=call('snapshot',{'kinds':['settings']},token)
    assert page['cursor']=='' and page['next_page']
    first_items=page['items']
    next_body={'page':page['next_page']}
    _,last=call('snapshot',next_body,token)
    assert last['cursor']=='' and last['next_page']==''
    assert len(first_items)+len(last['items'])==2
    code,error=call('snapshot',next_body,token,endpoint=rollback)
    assert code==400 and error['error']=='invalid_page',(code,error)
    code,error=call('snapshot',{'kinds':['settings']},token,endpoint=rollback)
    assert code==400 and error['error']=='invalid_request'
    _,legacy=call('snapshot',{},token,endpoint=rollback)
    assert len(legacy['items'])>0
    code,error=call('e2ee-fresh/state',{'known':{'generation':1,'version':1,'hash':'A'*43}},token,endpoint=rollback)
    assert code==400 and error['error']=='invalid_e2ee'
    print(json.dumps({'field_delta_bytes':{'full':full_bytes,'delta':short_bytes},'settings_pages':2,'filtered_cursor_empty':True,'rollback_errors':['invalid_page','invalid_request','invalid_e2ee'],'requests':metrics},indent=2))
finally:
    call('account',{'password':identity['password']},token,method='DELETE')
