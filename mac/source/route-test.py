import sys,os,shutil,tempfile,time,unittest.mock as M,types,json
from pathlib import Path
r=Path(__file__).resolve().parents[1]/'runtime'
panel=r/'panel/server.py'
if not __debug__: raise SystemExit('Run without -O')

def new(p):
 m=types.ModuleType('panel')
 m.__file__=str(panel)
 with M.patch.dict(os.environ,{'XARY_HOME':str(p)}):
  exec(compile(panel.read_text(),str(panel),'exec'),m.__dict__)
 return m
if __name__=='__main__':
 with tempfile.TemporaryDirectory() as t:
  tmp=Path(t);(tmp/'panel').mkdir()
  for k in new(tmp)._route_snapshot():
   if (r/k).is_file():shutil.copyfile(r/k,tmp/k)
  m=new(tmp)
  state={'pid':999}
  m.core_pid=lambda:state['pid']
  m._start_watch=M.Mock()
  m.stop_core=M.Mock(return_value=(True,"ok"));m.start_core=M.Mock(return_value=(True,'ok'))
  m.stop_core.side_effect=lambda:(state.update(pid=0) or (True,'ok'))
  m.start_core.side_effect=lambda:(state.update(pid=999) or (True,'ok'))
  m._wait_listener=lambda:True
  m.probe_targets=M.Mock(return_value=(0,None,'no'))
  m._preflight=M.Mock(return_value=None)
  snap=m._route_snapshot()
  assert m.BASE==str(tmp) and m.AUTO_INTERVAL==15 and m.AUTO_FAIL_N==3
  assert m.healthy_enough(2,4) and m.healthy_enough(1,2.5) and not m.healthy_enough(1,2.6)
  m._AUTO.update(last_check=100,fail=2)
  with M.patch.object(m.time,'time',side_effect=[101,117]):
   m.auto_route_tick()
  assert m._AUTO['fail']==0, m._AUTO["fail"]
  print('PASS slow probe discarded and health thresholds')

  for i in range(3):
   m._AUTO['last_check']=time.time()-300
   m.auto_route_tick()
   assert m._AUTO['fail']==1
  m._preflight.assert_not_called()
  m.auto_route_tick();m.auto_route_tick()
  assert m._preflight.call_count==3
  m.stop_core.assert_not_called();m.start_core.assert_not_called()
  assert snap==m._route_snapshot()
  print('PASS sleep reset, no replacement and no interruption on all failures')
  m._preflight.reset_mock()
  m.auto_route_tick()
  m._preflight.assert_not_called()
  m._AUTO['last_switch']=0
  fake={k:snap[k] for k in ('node.json','config.json','cf-edge.json','rules-active.json')}
  fake['node.json']=fake['node.json']+b'\n'
  m._preflight.return_value=fake
  m.probe_targets.side_effect=[(0,None,''),(3,1,'')]
  m.auto_route_tick()
  m.stop_core.assert_not_called()
  print('PASS cooldown and keep recovered current path')
  m.probe_targets.side_effect=None
  m._commit_route(snap,1000,fake)
  m.stop_core.assert_not_called()
  assert snap==m._route_snapshot()
  m._commit_route(snap,999,fake)
  assert m.stop_core.call_count==2 and m.start_core.call_count==2 and snap==m._route_snapshot()
  m.stop_core.reset_mock();m.start_core.reset_mock()
  m.probe_targets.return_value=(3,1,'')
  m._commit_route(snap,999,fake)
  assert m.stop_core.call_count==1 and m.start_core.call_count==1
  assert m._route_snapshot()['node.json']==fake['node.json']
  m._commit_route(snap,999,fake)
  assert m.stop_core.call_count==1
  print('PASS health rollback, promotion and stale snapshot rejection')
  m._AUTO.update(fail=3,last_switch=0)
  m.probe_targets.return_value=(0,None,'')
  m._preflight.reset_mock()
  for setting in ('off','pinned'):
   (tmp/'settings.json').write_text(json.dumps({'auto_route':setting!='off'}))
   (tmp/'node.json').write_text(json.dumps({'pinned':setting=='pinned'}))
   m.auto_route_tick()
  m._preflight.assert_not_called()
  print('PASS disabled and pinned')

  # Synthetic log only. Startup, a single burst and stale rows cannot trigger.
  m._install_files(snap)
  (tmp/'xray.pid').write_text('999')
  (tmp/'config.json').write_text(json.dumps({'outbounds':[{'tag':'proxy','streamSettings':{'network':'ws'},'settings':{'vnext':[{'address':'192.0.2.1','port':443}]}}]}))
  log=tmp/'xray.log'
  def burst(instant,addr='192.0.2.1'):
   line=time.strftime('%Y/%m/%d %T',time.localtime(instant))+'.123 [Error] websocket: failed to dial to '+addr+':443 > connection reset by peer'
   with log.open('a') as file:
    for _ in range(6): print(line,file=file)
  now=int(time.time())
  w=m.ResetWindow()
  burst(now-1)
  assert not w.poll(now)
  burst(now)
  assert not w.poll(now)
  burst(now+1,'192.0.2.2')
  assert not w.poll(now+1)
  burst(now+2)
  assert w.poll(now+2)
  assert not w.poll(now+3)
  burst(now+2)
  assert not w.poll(now+70)
  assert m._next_probe(now+3,now+10,True,now-2)
  assert not m._next_probe(now+3,now+10,False,now-2)
  print('PASS fresh reset threshold, old rows, unrelated address, wake')
  m._install_files(snap)
  m._preflight.reset_mock()
  m._AUTO.update(fail=2,last_switch=0,last_check=time.time())
  (tmp/'mode.txt').write_text('direct')
  m.auto_route_tick()
  m._preflight.assert_not_called()
  assert m._AUTO['fail']==0, m._AUTO["fail"]
  m._install_files(snap)
  m._AUTO.pop("owner",None)
  m._AUTO.update(fail=2,last_switch=0,last_check=time.time())
  m._preflight.return_value=fake
  m._preflight.reset_mock()
  m.probe_targets.side_effect=[(0,None,''),(3,1,'')]
  m.auto_route_tick()
  assert m._preflight.call_count==1 and m.is_ws(m._preflight.call_args[0][0])
  m.probe_targets.side_effect=None
  def compare(n,snap,scores):
   scores['upload']=n['duration']
   return {'choice':n['name']}
  pool=[{'name':'a','address':'a','duration':3},{'name':'b','address':'b','duration':1}]
  m._preflight=compare
  assert m._choose_backup(pool,snap)=={'choice':'b'}
  assert list(m._transport_events([b'hostKind=remote errorCode=null method=thread/items/list response_routed',b'App server request timed out',b'reason=pong_timeout']))==['history','timeout','heartbeat']
  print('PASS direct, same-profile priority, backup scoring and metadata filter')
  m._preflight=M.Mock()
  m._AUTO.update(fail=2,last_check=time.time(),last_switch=0)
  m.probe_targets.return_value=(1,4,'codex-cloud-backend.chatgpt.com=4.00s')
  m.auto_route_tick()
  assert m._AUTO['fail']==0
  m._preflight.assert_not_called()
  print('PASS slow but responsive Work prevents unnecessary failover')
