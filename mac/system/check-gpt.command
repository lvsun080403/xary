#!/bin/zsh
cd "${0:A:h}" || exit 1
echo '一、原版 ChatGPT 下次启动时的代理环境'
syncbin="$HOME/Library/Application Support/XaryProxySync/XaryProxySync"
if [[ -x "$syncbin" ]]; then
    "$syncbin" --check
else
    echo "尚未安装或已撤销自动同步。"
fi
echo
echo '二、ChatGPT 启动环境与最近重试（只读）'
/usr/bin/python3 - <<'PY'
import datetime as dt, pathlib,subprocess,re,sqlite3,time
def cmd(*args):
 return subprocess.run(args,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True).stdout
pids=[p.split()[0] for p in cmd('/bin/ps','-axo','pid=,comm=').splitlines() if p.strip().endswith('/Applications/ChatGPT.app/Contents/MacOS/ChatGPT')]
if not pids:
 print("尚未运行 ChatGPT。请从原来的 ChatGPT 图标打开后再检查。")
 raise SystemExit
pid=pids[0]
env=cmd('/bin/ps','eww','-p',pid,'-o','command=')
for k,v in [('HTTPS_PROXY','http://127.0.0.1:10810'),('NODE_USE_ENV_PROXY','1')]:
 print(k, '已载入' if (k+'='+v) in env.split() else '未检测到。若上方为 OK，请在任务完成后用 ⌘Q 退出并从原图标重新打开')
del env
home=pathlib.Path.home()
age=cmd('/bin/ps','-p',pid,'-o','etime=').strip()
ds,_,hms=age.rpartition('-')
seconds=int(ds or 0)*86400+sum(int(x)*60**i for i,x in enumerate(reversed(hms.split(':'))))
since=int(time.time())-min(600,seconds)
print("统计窗口从",dt.datetime.fromtimestamp(since).strftime('%H:%M:%S'),"开始，最多 10 分钟。")
try:
 with sqlite3.connect((home/'.codex/logs_2.sqlite').as_uri()+'?mode=ro',uri=True,timeout=2) as db:
  for title,target,term in [('模型 WebSocket 连接尝试','codex_api::endpoint::responses_websocket','connecting to Responses WebSocket'),('模型输出重试','codex_core::responses_retry','retrying response stream'),('回退到 HTTP','codex_core::client','falling back to HTTP')]:
   count=db.execute('select count(*) from logs where ts>=? and target=? and instr(feedback_log_body,?)>0',(since,target,term)).fetchone()[0]
   print(title,count,'次')
except sqlite3.Error:
 print('未能读取重试计数，日志可能已换版或暂时被占用。')
logdir=home/'Library/Logs/com.openai.codex'
stamp=dt.datetime.fromtimestamp(since,dt.timezone.utc).strftime('%Y-%m-%dT%H:%M:%S')
seen=errors=ready=0
for f in logdir.glob('*/*/*/codex-desktop-*.log'):
 if f.stat().st_mtime<since: continue
 with f.open(errors='ignore') as stream:
  for line in stream:
   if line[:19]<stamp or 'hostId=durable' not in line or 'app_server_connection.state_changed' not in line:continue
   seen+=1
   errors+=int('next=error' in line)
   ready+=int('initialized=true' in line and 'next=error' not in line)
print('云端长连接进入错误状态',errors,'次，', '检测到初始化成功记录' if ready else '此窗口未见初始化成功记录')
print('这些计数涵盖本机同时进行的任务。没有新请求时，零重试不能证明已经修复。')
print('请在新对话发一条消息，观察首字等待时间和重连提示，再复查计数。')
PY
