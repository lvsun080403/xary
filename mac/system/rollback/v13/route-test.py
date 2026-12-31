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
  m.core_pid=lambda:999
  m.stop_core=M.Mock();m.start_core=M.Mock(return_value=(True,'ok'))
  m._wait_listener=lambda:True
  m.probe_targets=M.Mock(return_value=(0,None,'no'))
  m._preflight=M.Mock(return_value=None)
  snap=m._route_snapshot()
  assert m.BASE==str(tmp) and m.AUTO_INTERVAL==15 and m.AUTO_FAIL_N==3
  assert m.healthy_enough(2,4) and m.healthy_enough(1,2.5) and not m.healthy_enough(1,2.6)
  m._AUTO.update(last_check=100,fail=2)
  with M.patch.object(m.time,'time',side_effect=[101,117]):
   m.auto_route_tick()
  assert m._AUTO['fail']==0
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
