#!/usr/bin/env bash
main(){
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export DEBIAN_FRONTEND=noninteractive
umask 022
die(){ echo "$*" >&2; exit 1; }
. /etc/os-release
[[ $ID == ubuntu && $VERSION_ID == 24.04 ]] || die 'Requer Ubuntu 24.04.'
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
cat > manager <<'VPSMX_FILE_END'
#!/usr/bin/python3 -I
import os,sys,pwd,grp,subprocess as sp,datetime as dt,secrets,re,shutil,json,html,fcntl,time
from pathlib import Path
os.environ['PATH']='/usr/sbin:/usr/bin:/sbin:/bin'
os.umask(0o077)
root=Path('/var/lib/vpsmx')
def run(*args,data=None):
 return sp.run(args,input=data,text=True,stdout=sp.PIPE,check=True).stdout.strip()
def accounts():
 gid=grp.getgrnam('vpsmx').gr_gid
 return [p.pw_name for p in pwd.getpwall() if p.pw_gid==gid and p.pw_shell=='/usr/sbin/nologin' and re.fullmatch('vx_[a-z0-9_]{1,24}',p.pw_name)]
def expiry(u):
 return int(run('getent','shadow',u).split(':')[7] or -1)
def today():return int(time.time()//86400)
def sessions(u):
 return len(sp.run(['pgrep','-u',u,'-x','sshd'],stdout=sp.PIPE).stdout.splitlines())
def policy(u):
 f=root/(u+'.json')
 return json.loads(f.read_text()) if f.exists() else {}
def writepolicy(u,c):
 f=root/(u+'.tmp')
 f.write_text(json.dumps(c))
 f.replace(root/(u+'.json'))
def status():
 rows=[]
 for u in (['secondvpn'] if any(p.pw_name=='secondvpn' for p in pwd.getpwall()) else [])+sorted(accounts()):
  e=expiry(u)
  end=policy(u).get('end',0)
  state='Vencido' if (end and time.time()>=end) or 0<=e<=today() else 'Bloqueado' if run('passwd','-S',u).split()[1]!='P' else 'Ativo'
  rows.append([u,state,time.strftime("%d/%m/%Y %H:%M:%S",time.gmtime(end)) if end else str(dt.date(1970,1,1)+dt.timedelta(days=e)) if e>=0 else 'Sem prazo',sessions(u)])
 mem={a.split(':')[0]:int(a.split()[1]) for a in Path('/proc/meminfo').read_text().splitlines() if a.startswith(('MemAvailable:', 'MemTotal:'))}
 disk=shutil.disk_usage('/')
 return dict(policies={u:policy(u) for u in accounts()},carga=round(os.getloadavg()[0],2),ram=round(100*(1-mem['MemAvailable']/mem['MemTotal'])),disco=round(100*disk.used/disk.total),contas=rows)
def stop(u):
 sp.run(['pkill','-KILL','-u',u,'-x','sshd'])
def password(u):
 p=secrets.token_urlsafe(18)
 run('chpasswd',data=u+':'+p+'\n')
 print('Servidor __IP__:22\nLogin (copie agora): '+u+'@'+p)
def change(op,u,days='30',limit='0'):
 limit=int(limit)
 if not 0<=limit<=100:raise ValueError('Limite inválido')
 if op in ('criar','renovar','teste'):
  n=int(days)
  if not 1<=n<=3650:raise ValueError('Use 1 a 3650 dias')
 if op in ('criar','teste'):
  if op=='teste' and n>1440:raise ValueError('Até 1440 minutos')
  if not re.fullmatch('vx_[a-z0-9_]{1,24}',u):raise ValueError('Use vx_nome')
  run('systemctl','is-active','vpsmx-firewall')
  run('useradd','-M','-g','vpsmx','-s','/usr/sbin/nologin','-e',str(today()+n if op=='criar' else today()+2),u)
  writepolicy(u,dict(limit=limit,end=int(time.time())+60*n if op=='teste' else 0))
  password(u)
 elif u not in accounts():raise ValueError('Conta fora do grupo gerenciado')
 elif op=='limite':writepolicy(u,dict(policy(u),limit=limit))
 elif op=='renovar':
  c=policy(u)
  run('chage','-E',str((today() if c.get('end') else max(today(),expiry(u)))+n),u)
  writepolicy(u,dict(c,end=0))
 elif op=='bloquear':run('usermod','-L',u);stop(u)
 elif op=='liberar':run('usermod','-U',u)
 elif op=='senha':
  if run('passwd','-S',u).split()[1]!='P':raise ValueError('Libere antes de trocar a senha')
  password(u);stop(u)
 elif op=='remover':
  run('usermod','-L',u);stop(u)
  sp.run(['loginctl','terminate-user',u],stderr=sp.DEVNULL)
  for _ in range(60):
   if sp.run(['pgrep','-u',u],stdout=sp.DEVNULL).returncode==1:break
   time.sleep(.2)
  run('userdel',u);(root/(u+'.json')).unlink(missing_ok=True)
 else:raise ValueError('Operação desconhecida')
 with (root/'eventos').open('a') as f:print(dt.datetime.now(dt.timezone.utc).isoformat(),op,u,file=f)
def main():
 lock=open(root/'lock','a')
 fcntl.flock(lock,fcntl.LOCK_EX)
 if len(sys.argv)>1:
  op=sys.argv[1]
  if op=='status':print(json.dumps(status(),ensure_ascii=False))
  elif op=='expirar':
   for u in accounts():
    if 0<=expiry(u)<=today() and sessions(u):stop(u)
  elif op=='pagina':
   s=status()
   rows=''.join('<tr>'+''.join('<td>'+html.escape(str(c))+'</td>' for c in row)+'</tr>' for row in s['contas'])
   print("""<!doctype html><html lang=pt-BR><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><title>VPS MANAGER X</title><style>body{background:#0c1622;color:#ecf4ff;font:16px system-ui;margin:7% auto;width:92%;max-width:950px}b,small{color:#56e1be}h1{letter-spacing:-1px}section{display:flex;gap:12px;margin:32px 0}article{flex:1;background:#192b40;padding:18px;border-radius:12px}strong{display:block;font-size:26px}table{width:100%;text-align:left;border-collapse:collapse}td,th{padding:14px 5px;border-bottom:1px solid #284056}th,p{color:#aac1d9}div{overflow:auto}</style><small>ORACLE CLOUD / UBUNTU 24.04</small><h1>VPS MANAGER <b>X</b></h1><p>__IP__ · SSH 22 · Atualização manual</p><section>"""+''.join(f'<article>{k}<strong>{v}</strong></article>' for k,v in [('Carga 1 min',s['carga']),('RAM',str(s['ram'])+'%'),('Disco',str(s['disco'])+'%')])+'</section><div><table><tr><th>Conta<th>Estado<th>Validade UTC<th>Sessões SSH</tr>'+rows+'</table></div><p>'+time.strftime('%d/%m/%Y %H:%M UTC',time.gmtime())+'</p></html>')
  else:change(*sys.argv[1:])
  return
 while True:
  s=status()
  print('\n\033[96mVPS MANAGER X   /   Ubuntu 24.04\033[0m    RAM %s%%    Disco %s%%'%(s['ram'],s['disco']))
  for r in [['Conta','Estado','Validade UTC','SSH']]+s['contas']:print('%-28s %-12s %-14s %s'%tuple(r))
  print('1 Criar   2 Renovar   3 Bloquear   4 Liberar   5 Nova senha\n6 Remover   7 Eventos   8 Atualizar   0 Sair')
  fcntl.flock(lock,fcntl.LOCK_UN)
  k=input('Escolha > ').strip()
  if k=='0':break
  if k=='7':print('\n'.join((root/'eventos').read_text().splitlines()[-15:]))
  if k in list('123456'):
   op=['criar','renovar','bloquear','liberar','senha','remover'][int(k)-1]
   u=input('Conta (vx_nome) > ').strip()
   days=input('Dias [30] > ') or '30' if k in ('1','2') else '30'
   if k in ('5','6') and input('Confirme digitando a conta > ')!=u:continue
   fcntl.flock(lock,fcntl.LOCK_EX)
   try:change(op,u,days)
   except (ValueError,sp.CalledProcessError) as e:print(e)
  fcntl.flock(lock,fcntl.LOCK_EX)
if __name__=='__main__':
 try:main()
 except (KeyboardInterrupt,EOFError):pass
VPSMX_FILE_END
cat > helper <<'VPSMX_FILE_END'
#!/usr/bin/python3 -I
import sys,json,re,subprocess,collections
data=json.load(sys.stdin)
op=data['op']
if op=='status':
 result=json.loads(subprocess.check_output(['/usr/local/sbin/menu','status']))
 with open('/var/lib/vpsmx/eventos') as f:result['events']=list(collections.deque(f,30))[::-1]
 print(json.dumps(result))
elif op in ('criar','teste','limite','bloquear','liberar','senha','renovar','remover'):
 u=data['user']
 n=str(data.get('days',30))
 if not re.fullmatch('vx_[a-z0-9_]{1,24}',u) or not re.fullmatch('[0-9]{1,4}',n) or not 1<=int(n)<=3650:sys.exit(2)
 limit=str(data.get('limit',0))
 if not re.fullmatch('[0-9]{1,3}',limit) or int(limit)>100:sys.exit(2)
 out=subprocess.check_output(['/usr/local/sbin/menu',op,u,n,limit],text=True)
 print(json.dumps({'login':out.strip().split()[-1] if out else ''}))
else:sys.exit(2)
VPSMX_FILE_END
cat > guard <<'VPSMX_FILE_END'
#!/usr/bin/python3 -I
import sys,os,time,pwd,grp,json,signal,re
from pathlib import Path
base=Path('/var/lib/vpsmx')
def config(u):
 f=base/(u+'.json')
 return json.loads(f.read_text()) if f.exists() else {}
def active():
 procs={}
 for f in Path('/proc').glob('[0-9]*/comm'):
  try:
   if f.read_text().strip()=='sshd':
    procs.setdefault(int((f.parent/'status').read_text().split('Uid:')[1].split()[0]),[]).append((int((f.parent/'stat').read_text().split()[21]),int(f.parent.name)))
  except OSError:pass
 return procs
if len(sys.argv)==1:
 u=os.environ['PAM_USER']
 if not re.fullmatch('vx_[a-z0-9_]{1,24}',u):sys.exit(0)
 c=config(u)
 if c.get('end',0) and time.time()>=c['end']:sys.exit(1)
 if c.get('limit') and len(active().get(pwd.getpwnam(u).pw_uid,[]))>=c['limit']:sys.exit(1)
 sys.exit(0)
gid=grp.getgrnam('vpsmx').gr_gid
while True:
 procs=active()
 for p in pwd.getpwall():
  if p.pw_gid!=gid or not re.fullmatch('vx_[a-z0-9_]{1,24}',p.pw_name) or p.pw_uid not in procs:continue
  c=config(p.pw_name)
  keep=c.get('limit') or 100000
  if c.get('end') and time.time()>=c['end']:keep=0
  for _,pid in sorted(procs[p.pw_uid])[keep:]:
   try:
    with open('/proc/%s/comm'%pid) as f:
     if int(Path('/proc/%s/status'%pid).read_text().split('Uid:')[1].split()[0])==p.pw_uid and f.read().strip()=='sshd':os.kill(pid,signal.SIGKILL)
   except OSError:pass
 time.sleep(1)
VPSMX_FILE_END
cat > web.py <<'VPSMX_FILE_END'
from flask import Flask,request,abort,jsonify,send_file
import secrets,time,subprocess,json,collections
from werkzeug.security import check_password_hash
app=Flask(__name__)
app.config['MAX_CONTENT_LENGTH']=2048
sessions={}
fails=collections.defaultdict(list)
host='__DOMAIN__'
@app.after_request
def headers(r):
 r.headers['Cache-Control']='no-store'
 r.headers['Content-Security-Policy']="default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"
 r.headers['X-Content-Type-Options']='nosniff'
 r.headers['Referrer-Policy']='no-referrer'
 return r
@app.get('/')
def home():return send_file('index.html')
@app.get('/x.js')
def js():return send_file('x.js')
@app.post('/api')
def api():
 if request.host!=host or request.headers.get('Origin')!='https://'+host or not request.is_json:abort(403)
 d=request.get_json()
 if not isinstance(d,dict):abort(400)
 op=d.get('op')
 now=time.monotonic()
 token=request.cookies.get('__Host-vx','')
 for k in list(sessions):
  if sessions[k]<now:sessions.pop(k)
 if op=='login':
  ip=request.headers.get('X-Real-IP','')
  fails[ip]=[x for x in fails[ip] if now-x<600]
  if len(fails[ip])>=6:return jsonify(error='Aguarde 10 minutos para tentar de novo.'),429
  if not check_password_hash(open('/etc/vpsmx-web.hash').read().strip(),str(d.get('pass',''))):
   fails[ip].append(now)
   return jsonify(error='Senha incorreta.'),401
  fails.pop(ip,None)
  sessions.pop(token,None)
  token=secrets.token_urlsafe(32)
  sessions[token]=now+3600
  r=jsonify(ok=True)
  r.set_cookie('__Host-vx',token,secure=True,httponly=True,samesite='Strict',max_age=3600)
  return r
 if token not in sessions:return jsonify(error='Entre para continuar.'),401
 if op=='logout':
  sessions.pop(token,None)
  r=jsonify(ok=True);r.delete_cookie('__Host-vx',secure=True,httponly=True,samesite='Strict');return r
 try:
  return jsonify(json.loads(subprocess.check_output(['sudo','-n','/usr/local/sbin/vx-action'],input=json.dumps(d),text=True,timeout=23)))
 except (ValueError,subprocess.SubprocessError):return jsonify(error='Confira se a conta existe, está liberada e se os dados são válidos. Atualize a lista antes de repetir.'),409
VPSMX_FILE_END
cat > x.js <<'VPSMX_FILE_END'
const $=id=>document.getElementById(id),txt=(id,t)=>$(id).textContent=t,show=(id,b)=>$(id).hidden=!b;
let policies={},data=[],op,u,busy=false;
const labels={teste:'Criar teste',limite:'Alterar limite',criar:'Criar conta',renovar:'Renovar',bloquear:'Bloquear',liberar:'Desbloquear',senha:'Nova senha',remover:'Excluir'};
async function api(op,extra={}){
 const r=await fetch('/api',{method:'POST',signal:AbortSignal.timeout(12000),headers:{'Content-Type':'application/json'},body:JSON.stringify({op,...extra})});
 if(r.status===401){show('login',true);show('panel',false);show('exit',false);$('dlg').close();data=[];txt('rows','');txt('events','');if(op==='status')return}
 const d=await r.json();if(!r.ok)throw Error(d.error);return d
}
function render(){
 let s=$('search').value.toLowerCase(),f=$('filter').value;txt('rows','');
 for(const [name,state,date,count] of data){
 if(!name.includes(s)||f&&state!==f)continue;
 let row=document.createElement('div');row.className='line';
 row.innerHTML='<div><small>Usuário</small><b></b></div><div><span></span></div><div><small>Vencimento</small><b></b></div><div><small>Em uso / limite</small><b></b></div><button>Gerenciar</button>';
 row.querySelectorAll('b').forEach((b,i)=>b.textContent=[name,date,count+' / '+(policies[name]?.limit||'∞')][i]);
 let badge=row.querySelector('span');badge.textContent=state;badge.className='pill'+(state==='Ativo'?'':' off');
 let b=row.querySelector('button');if(name==='secondvpn'){b.disabled=true;b.textContent='Protegida'}else b.onclick=()=>openBox(name,state);
 $('rows').append(row)}
 if(!$('rows').children.length)txt('rows','Nenhuma conta encontrada.')
}
async function refresh(){
 try{txt('stamp','Atualizando…');let d=await api('status');if(!d)return;show('panel',true);show('exit',true);show('login',false);txt('msg','');data=d.contas;policies=d.policies;
 $('cards').innerHTML=[['Contas',data.length],['Sessões SSH',data.reduce((a,r)=>a+r[3],0)],['Memória',d.ram+'%'],['Disco',d.disco+'%']].map(([k,v])=>'<article><small>'+k+'</small><strong>'+v+'</strong></article>').join('');
 txt('events',d.events.join('')||'Nenhuma alteração.');txt('stamp','Atualizado às '+new Date().toLocaleTimeString('pt-BR'));render()
 }catch(e){txt('stamp','Dados desatualizados. Confira a internet e toque em Atualizar.');txt('msg','Não foi possível consultar o servidor.')}
}
function openBox(name,state){
 u=name;txt('title',name);txt('ops','');txt('hint','Escolha uma ação.');show('edit',false);show('secret',false);
 for(let k of ['limite','renovar',state==='Bloqueado'?'liberar':'bloquear','senha','remover']){
 let b=document.createElement('button');b.textContent=labels[k];if(k==='remover')b.className='danger';b.onclick=()=>action(k);$('ops').append(b)}
 $('dlg').showModal()
}
function action(k){
 op=k;txt('ops','');txt('error','');show('edit',true);show('secret',false);txt('title',labels[k]);txt('save',labels[k]);
 let create=k==='criar'||k==='teste',del=k==='remover',days=create||k==='renovar';
 show('dayslabel',days);$('days').disabled=!days;$('days').value=k==='teste'?5:30;$('days').max=k==='teste'?1440:3650;txt('unit',k==='teste'?'Minutos a partir da criação':'Dias de validade');show('caplabel',create||k==='limite');$('cap').disabled=!(create||k==='limite');$('cap').value=create?1:policies[u]?.limit||0;
 show('userlabel',create||del);$('user').disabled=!(create||del);$('user').value=create?'vx_':'';
 txt('hint',create?'Use vx_ seguido de letras minúsculas, números ou _.':del?'Digite '+u+' para excluir a conta definitivamente.':u+' · '+({limite:'Reduzir o limite encerra as conexões mais recentes em excesso.',renovar:policies[u]?.end?'Converte o teste em conta por dias a partir de hoje.':'Somar dias à validade atual ou a partir de hoje se vencida.',bloquear:'Encerra as sessões atuais.',liberar:'Permite o acesso se estiver no prazo.',senha:'Encerra as sessões e invalida a senha atual.'})[k]);
 if(!$('dlg').open)$('dlg').showModal()
}
$('edit').onsubmit=async e=>{
 e.preventDefault();if(busy)return;if(op==='remover'&&$('user').value!==u)return txt('error','Nome diferente.');
 busy=true;$('save').disabled=true;$('close').disabled=true;
 try{let r=await api(op,{user:(op==='criar'||op==='teste')?$('user').value:u,days:$('days').value,limit:$('cap').value});
 if(r.login){show('edit',false);show('secret',true);txt('title','Acesso SecondVPN');txt('hint','__IP__:22. Guarde o acesso agora. Ele só aparece uma vez.');txt('key',r.login);txt('copy','Copiar acesso')}else $('dlg').close();await refresh()
 }catch(e){txt('error',e.message)}finally{busy=false;$('save').disabled=false;$('close').disabled=false}
};
$('login').onsubmit=async e=>{e.preventDefault();try{await api('login',{pass:$('pw').value});txt('bad','');await refresh()}catch(e){txt('bad',e.message)}finally{$('pw').value=''}};
$('dlg').oncancel=e=>{if(busy)e.preventDefault()};$('dlg').onclose=()=>txt('key','');
$('close').onclick=()=>$('dlg').close();$('trial').onclick=()=>action('teste');$('add').onclick=()=>action('criar');
$('copy').onclick=async()=>{await navigator.clipboard.writeText($('key').textContent);txt('copy','Copiado')};
$('exit').onclick=async()=>{try{await api('logout');location.reload()}catch(e){txt('stamp','Sem conexão. Reconecte e toque em Sair novamente.')}};$('search').oninput=render;$('filter').onchange=render;$('refresh').onclick=refresh;refresh()
setInterval(()=>{if(!document.hidden&&!$('panel').hidden&&!$('dlg').open&&!busy)refresh()},20000);
VPSMX_FILE_END
cat > index.html <<'VPSMX_FILE_END'
<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>VPS Manager X</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f3f6fa;color:#152744;font:15px/1.5 system-ui,sans-serif}button,input,select{font:inherit;border-radius:10px;padding:11px 15px;border:1px solid #d9e1eb;color:inherit;background:white;max-width:100%}button{cursor:pointer;font-weight:600}button:hover{filter:brightness(.94)}button:disabled{opacity:.5}.primary{background:#2056d8;color:white;border:none}header{background:#102342;color:white}nav,main{max-width:1120px;margin:auto;padding:20px 5%}nav,aside,.line,section,footer{display:flex;align-items:center;gap:12px;flex-wrap:wrap;justify-content:space-between}nav b{letter-spacing:1px}i{font-style:normal;background:#65f0d2;color:#102342;border-radius:9px;padding:5px 10px;margin-right:8px;font-size:20px;font-weight:900}#exit{background:none;border-color:#607293;color:white}main{padding-top:40px}h1,h2,p{margin:0 0 8px}h1{font-size:30px;letter-spacing:-1px}small,p{color:#60718a}article,dialog,#login,.box{background:white;border:1px solid #dfe6ef;border-radius:18px;padding:22px;box-shadow:0 4px 16px #16305406}article{flex:1}strong{display:block;font-size:27px}section{margin:24px 0}.box{padding:0;overflow:hidden}aside,.line,footer,details{padding:16px 20px}.line,footer{border-top:1px solid #e6ebf2}.line>div{overflow-wrap:anywhere;flex:1;min-width:115px}.line small,label{display:block}.pill{color:#08765c;background:#e0f8f0;padding:4px 10px;border-radius:50px;font-size:13px}.off{color:#9d431b;background:#fff0db}#login,dialog{width:min(420px,92%);margin:10vh auto;padding:30px;color:inherit}dialog{max-height:83vh;margin:auto}dialog::backdrop{background:#091f42a6}label{margin:16px 0}label input,#login button{display:block;width:100%;margin-top:6px}summary{cursor:pointer;font-weight:bold}pre{white-space:pre-wrap;overflow-wrap:anywhere;font-size:13px}#msg,#error,#bad{color:#ad331f;overflow-wrap:anywhere}.danger{color:#b32238}#ops{display:grid;gap:9px}#key{padding:14px;background:#edf4ff;overflow-wrap:anywhere;user-select:all}#login small{letter-spacing:2px;color:#2056d8;font-weight:bold}[hidden]{display:none!important}
@media(max-width:660px){input,select{font-size:16px}dialog label{margin:10px 0}dialog{max-height:88dvh}main{padding:24px 4%}article{padding:12px;flex:1 0 42%}.line>div{flex:1 0 40%}.line button,aside input{width:100%}aside,.line{padding:15px}h1{font-size:25px}aside select{flex:1}dialog{padding:20px}}
</style>
<header><nav><b><i>X</i> VPS MANAGER</b><button id="exit" hidden>Sair</button></nav></header>
<form id="login" hidden><small>ACESSO ADMINISTRATIVO</small><h1>Entrar no painel</h1><p>Gerencie as contas do SecondVPN.</p><input hidden autocomplete="username" value="admin"><label>Senha de administrador<input id="pw" type="password" autocomplete="current-password" required></label><p id="bad" role="alert"></p><button class="primary">Entrar</button></form>
<main hidden id="panel"><aside style="padding:0"><div><h1>Contas VPN</h1><p>__IP__ · Ubuntu 24.04</p></div><button id="trial">Teste por minutos</button><button class="primary" id="add">＋ Criar conta</button></aside>
<section id="cards"></section><div class="box"><aside><input type="search" placeholder="Buscar conta" aria-label="Buscar conta" id="search"><select id="filter" aria-label="Estado"><option value="">Todos os estados</option><option>Ativo</option><option>Bloqueado</option><option>Vencido</option></select><button id="refresh">Atualizar</button></aside><div id="rows"></div><footer><small id="stamp"></small><small>Vencimento à meia-noite UTC</small></footer></div>
<details><summary>Atividade recente</summary><pre id="events"></pre></details></main><p id="msg" role="alert"></p>
<dialog id="dlg"><aside style="padding:0"><h2 id="title"></h2><button id="close" aria-label="Fechar">×</button></aside><p id="hint"></p><div id="ops"></div><form id="edit"><label id="userlabel">Nome da conta<input id="user" pattern="vx_[a-z0-9_]{1,24}" maxlength="27" required></label><label id="dayslabel"><span id="unit">Dias de validade</span><input id="days" type="number" min="1" max="3650" required></label><label id="caplabel">Dispositivos simultâneos<input type="number" id="cap" min="0" max="100" required><small>Uma sessão SSH por vaga. Use 0 para deixar sem limite.</small></label><p id="error" role="alert"></p><button id="save" class="primary">Confirmar</button></form><div id="secret" hidden><pre id="key"></pre><button id="copy">Copiar acesso</button></div></dialog><script src="/x.js"></script></html>
VPSMX_FILE_END
cat > base.sh <<'VPSMX_FILE_END'
set -eu
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
cd /opt/vpsmx
install -d -m700 /var/lib/vpsmx
touch /var/lib/vpsmx/eventos
getent group vpsmx >/dev/null || groupadd --system vpsmx
install -m755 manager /usr/local/sbin/menu
cat > firewall <<'EOF'
#!/bin/bash
set -eu
for ip in iptables ip6tables; do
 if [ "$ip" = iptables ]; then
 nets="0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 198.18.0.0/15 224.0.0.0/3 __IP__/32"
 else nets="::/0"; fi
 for net in $nets;do
 args=(-p tcp -m owner --gid-owner vpsmx -d "$net" -j REJECT)
 "$ip" -w -C OUTPUT "${args[@]}" 2>/dev/null || "$ip" -w -I OUTPUT 1 "${args[@]}"
 done
done
EOF
chmod 700 firewall
cat >/etc/systemd/system/vpsmx-firewall.service <<'EOF'
[Unit]
After=netfilter-persistent.service
Before=ssh.service
[Service]
Type=oneshot
ExecStart=/opt/vpsmx/firewall
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
cat >/etc/systemd/system/vpsmx-expire.service <<'EOF'
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/menu expirar
EOF
cat >/etc/systemd/system/vpsmx-expire.timer <<'EOF'
[Timer]
OnCalendar=*-*-* 00:00:00 UTC
Persistent=true
[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now vpsmx-firewall.service vpsmx-expire.timer
cfg=/etc/ssh/sshd_config
if ! grep -qx 'Match Group vpsmx' "$cfg";then
 cp -p "$cfg" /opt/vpsmx/sshd.original
 cat >>"$cfg" <<'EOF'

Match Group vpsmx
    PasswordAuthentication yes
    AuthenticationMethods password
    AllowTcpForwarding local
    AllowStreamLocalForwarding no
    AllowAgentForwarding no
    X11Forwarding no
    PermitTTY no
    PermitTunnel no
    PermitUserRC no
    MaxSessions 0
EOF
 if ! sshd -t || ! systemctl reload ssh;then cp -p /opt/vpsmx/sshd.original "$cfg";exit 1;fi
fi
menu status
VPSMX_FILE_END
cat > site.sh <<'VPSMX_FILE_END'
set -eu
cd /opt/vpsmx-web
id vxweb >/dev/null 2>&1 || useradd -r -M -s /usr/sbin/nologin vxweb
install -m755 helper /usr/local/sbin/vx-action
echo 'vxweb ALL=(root) NOPASSWD: /usr/local/sbin/vx-action ""' >/etc/sudoers.d/vxweb
chmod 440 /etc/sudoers.d/vxweb
visudo -cf /etc/sudoers.d/vxweb
test -s /etc/vpsmx-web.hash
chown root:vxweb /etc/vpsmx-web.hash
chmod 640 /etc/vpsmx-web.hash
cat >/etc/systemd/system/vpsmx-web.service <<'EOF'
[Unit]
Description=VPS Manager X Web
After=network.target
[Service]
User=vxweb
WorkingDirectory=/opt/vpsmx-web
ExecStart=/usr/bin/gunicorn --workers 1 --bind 127.0.0.1:8963 web:app
Restart=always
PrivateTmp=true
UMask=0077
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable vpsmx-web
systemctl restart vpsmx-web
curl --retry 8 --retry-delay 1 --retry-connrefused -fsS http://127.0.0.1:8963/ >/dev/null
VPSMX_FILE_END
cat > limits.sh <<'VPSMX_FILE_END'
set -eu
cd /opt/vpsmx/limits
python3 -m py_compile manager helper guard
b=/opt/vpsmx/backup-limits
if [ ! -d "$b" ]; then mkdir "$b";cp /etc/pam.d/sshd /usr/local/sbin/{menu,vx-action} /opt/vpsmx-web/{index.html,x.js} "$b";fi
install -m755 guard /usr/local/sbin/vx-guard
install -m755 manager /usr/local/sbin/menu
install -m755 helper /usr/local/sbin/vx-action
cp manager /opt/vpsmx/manager
install -m644 helper index.html x.js /opt/vpsmx-web/
cat >/etc/systemd/system/vx-guard.service <<'EOF'
[Unit]
Description=VPS Manager X - validade e sessoes
[Service]
ExecStart=/usr/local/sbin/vx-guard watch
Restart=always
RestartSec=1
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now vx-guard
systemctl restart vx-guard
if ! grep -q 'vx-guard' /etc/pam.d/sshd;then
cp -p /etc/pam.d/sshd /etc/pam.d/sshd.vxnew
printf '\naccount [success=1 default=ignore] pam_succeed_if.so quiet user notingroup vpsmx\naccount required pam_exec.so quiet /usr/local/sbin/vx-guard\n' >> /etc/pam.d/sshd.vxnew
mv /etc/pam.d/sshd.vxnew /etc/pam.d/sshd
fi
menu status
VPSMX_FILE_END
check(){
 python3 -I -m py_compile manager helper guard web.py
 for f in base.sh limits.sh site.sh; do bash -n "$f"; done
}
if [[ ${1:-} == --check ]]; then
 check
 echo "Arquivos validados no Ubuntu $VERSION_ID. Nenhuma instalação executada."
 exit 0
fi
[[ $EUID == 0 ]] || die 'Execute com sudo bash.'
[[ -d /run/systemd/system ]] || die 'Requer systemd ativo.'
exec 9>/run/vpsmx-install.lock
flock -n 9 || die 'Instalação já em andamento.'
oracle_web(){
 local rules=/etc/iptables/rules.v4
 [[ -f $rules && -f /etc/oracle-cloud-agent/agent.yml || -f $rules && -d /snap/oracle-cloud-agent ]] || return 0
 grep -q '^:InstanceServices ' "$rules" || return 0
 local reject='-A INPUT -j REJECT --reject-with icmp-host-prohibited'
 local args=(-p tcp -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT)
 local rule="-A INPUT ${args[*]}"
 grep -Fxq -- "$reject" "$rules" || return 0
 if ! grep -Fxq -- "$rule" "$rules"; then
  cp -p "$rules" /opt/vpsmx/rules.v4.before-web
  sed "/^$reject$/i $rule" "$rules" > "$tmp/rules.v4"
  iptables-restore --test < "$tmp/rules.v4"
  install -m600 "$tmp/rules.v4" "$rules"
 fi
 if ! iptables -w -C INPUT "${args[@]}" 2>/dev/null; then
  local pos
  pos=$(iptables -w -S INPUT | awk -v r="$reject" '/^-A INPUT /{n++} $0==r{print n;exit}')
  [[ $pos =~ ^[1-9][0-9]*$ ]] || die 'Confira as regras locais de entrada.'
  iptables -w -I INPUT "$pos" "${args[@]}"
 fi
}
if [[ -s /etc/vpsmx-domain ]]; then
 oracle_web
 echo "Instalação existente em https://$(cat /etc/vpsmx-domain)/"
 systemctl is-active vpsmx-web vx-guard vpsmx-firewall caddy
 exit 0
fi
for path in /opt/vpsmx /opt/vpsmx-web /etc/vpsmx-web.hash /etc/sudoers.d/vxweb /usr/local/sbin/{menu,vx-action,vx-guard} /var/lib/vpsmx /etc/caddy/Caddyfile;do
 [[ ! -e $path ]] || die "Instalação existente ou conflito em $path. Nada foi sobrescrito."
done
if id vxweb &>/dev/null || getent group vpsmx >/dev/null; then die 'Usuário ou grupo reservado já existe.';fi
if [[ -n $(ss -Hlnt '( sport = :80 or sport = :443 or sport = :8963 )') ]];then die 'Portas 80, 443 ou 8963 ocupadas. Use uma VPS limpa.';fi
ip=${VPS_IP:-$(curl -4fsS --max-time 15 https://checkip.amazonaws.com)}
host=${VPS_DOMAIN:-painel.${ip//./-}.sslip.io}
apt-get update
apt-get install -y --no-install-recommends python3 python3-flask gunicorn openssh-server sudo iptables procps iproute2
python3 -I - "$ip" "$host" <<'PY'
import sys,ipaddress,re,socket
ip,host=sys.argv[1:]
if not ipaddress.IPv4Address(ip).is_global:sys.exit("Use um IPv4 público.")
if len(host)>253 or not re.fullmatch(r'[a-z0-9][a-z0-9.-]*[a-z0-9]',host) or '..' in host:sys.exit('Domínio inválido.')
if ip not in socket.gethostbyname_ex(host)[2]:sys.exit("O domínio precisa apontar para o IPv4 da VPS.")
PY
sshd -t
sshd -T|grep -x 'usepam yes' >/dev/null || die 'Este servidor não usa PAM.'
sshd -T|grep -x 'port 22' >/dev/null || die 'Esta versão requer SSH na porta 22.'
sed -i "s/__IP__/$ip/g;s/__DOMAIN__/$host/g" manager index.html x.js web.py base.sh
check
apt-get install -y --no-install-recommends caddy
cat >Caddyfile <<EOF
$host {
 encode gzip
 reverse_proxy 127.0.0.1:8963 {
  header_up X-Real-IP {remote_host}
 }
}
EOF
caddy validate --config "$tmp/Caddyfile" --adapter caddyfile
install -d -m700 /opt/vpsmx /opt/vpsmx/limits
install -d -m755 /opt/vpsmx-web
install -m600 manager /opt/vpsmx/
install -m644 web.py index.html x.js helper /opt/vpsmx-web/
install -m600 manager guard helper index.html x.js /opt/vpsmx/limits/
cp -p /etc/pam.d/sshd /opt/vpsmx/pam.before
cp -p /etc/caddy/Caddyfile /opt/vpsmx/Caddyfile.before
bash base.sh
password=$(python3 -I -c 'import secrets;print(secrets.token_urlsafe(24))')
(umask 077; printf %s "$password" | python3 -I -c 'import sys;from werkzeug.security import generate_password_hash as h;print(h(sys.stdin.read()))' >/etc/vpsmx-web.hash)
printf 'Senha inicial do painel (guarde agora): %s\n' "$password"
unset password
bash site.sh
bash limits.sh
oracle_web
install -m644 Caddyfile /etc/caddy/Caddyfile
systemctl enable --now caddy
systemctl reload caddy
systemctl is-active vx-guard vpsmx-firewall vpsmx-web caddy
printf '%s\n' "$host" >/etc/vpsmx-domain
echo "Painel: https://$host/    Terminal: sudo menu"
echo 'O certificado HTTPS pode levar alguns minutos. Libere TCP 80 e 443 no provedor.'
}
main "$@"
