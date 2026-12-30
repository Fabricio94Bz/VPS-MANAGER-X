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
access_domain=
access_secret=
finish_install(){
 local rc=$? bold='' accent='' reset=''
 trap - EXIT
 rm -rf -- "$tmp" || echo 'Não foi possível limpar a pasta temporária.' >&2
 if [[ -n $access_domain ]]; then
  if [[ -t 1 && ${TERM:-} != dumb && -z ${NO_COLOR+x} ]]; then
   bold=$'\033[1m'; accent=$'\033[1;36m'; reset=$'\033[0m'
  fi
  printf '\n%s==================================================\n' "$accent"
  printf '  VPS MANAGER X  |  ACESSO AO PAINEL WEB\n'
  printf '==================================================%s\n' "$reset"
  if (( rc != 0 )); then
   printf '%sInstalação incompleta. Confira o erro acima.%s\n' "$bold" "$reset"
   printf 'O painel pode ainda não estar disponível.\n'
  fi
  printf '\n%sLINK DO PAINEL%s\n%shttps://%s/%s\n' "$bold" "$reset" "$accent" "$access_domain" "$reset"
  if [[ -n $access_secret ]]; then
   printf '\n%sSENHA INICIAL DO PAINEL%s\n%s%s%s\n' "$bold" "$reset" "$bold" "$access_secret" "$reset"
   printf '\nGuarde a senha agora. Ela não será exibida novamente.\n'
  else
   printf '\nSenha mantida. Use a senha atual do painel.\n'
  fi
  printf 'Menu do terminal: sudo menu\n==================================================\n\n'
 fi
 exit "$rc"
}
trap finish_install EXIT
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
def speedtest():
 import http.client,statistics
 conn=http.client.HTTPSConnection('speed.cloudflare.com',timeout=20)
 def measure(n,upload=False):
  body=bytes(n) if upload else None
  start=time.monotonic()
  conn.request('POST' if upload else 'GET','/__up' if upload else '/__down?bytes='+str(n),body,{'Cache-Control':'no-cache'})
  resp=conn.getresponse()
  data=resp.read(n+1024)
  elapsed=max(time.monotonic()-start,0.000001)
  if not 200<=resp.status<300 or (not upload and len(data)!=n):raise ValueError('Medição incompleta HTTP '+str(resp.status))
  return elapsed
 try:
  measure(0)
  latency=statistics.median(measure(0) for _ in range(3))
  print('Cloudflare • Latência HTTP: %.1f ms'%(latency*1000))
  for upload,n in [(False,10000000),(True,4000000)]:
   print(('Upload' if upload else 'Download')+': %.2f Mbit/s'%(8*n/1e6/measure(n,upload)))
 except http.client.HTTPException:raise ValueError('Falha no teste HTTP') from None
 finally:conn.close()

def tg_api(token,method,**data):
 import http.client
 c=http.client.HTTPSConnection('api.telegram.org',timeout=35 if method=='getUpdates' else 6)
 try:
  c.request('POST','/bot'+token+'/'+method,json.dumps(data).encode(),{'Content-Type':'application/json'})
  res=json.loads(c.getresponse().read())
  if not res.get('ok'):raise ValueError('Telegram recusou a solicitação')
  return res['result']
 finally:c.close()

def tg_reply(role,owner,msg):
 if msg.get('chat',{}).get('type')!='private' or msg['chat'].get('id')!=owner or msg.get('from',{}).get('id')!=owner:return
 cmd=msg.get('text','').strip()
 if role=='status':
  if cmd not in ('/status','/online'):return 'VPS Manager X • /status ou /online'
  s=json.loads(run('sudo','-n','/usr/local/sbin/menu','status'))
  online=[r for r in s['contas'] if r[3]]
  if cmd=='/online':return ('\n'.join(f'{u}: {n} SSH' for u,_,_,n in online) or 'Ninguém online.')[:3900]
  return 'RAM {}% • Disco {}% • {} contas • {} online'.format(s['ram'],s['disco'],len(s['contas']),len(online))
 if role=='teste':
  if cmd!='/teste':return 'Use /teste para gerar um acesso de 15 minutos com 1 sessão SSH.'
  return run('sudo','-n','/usr/local/sbin/menu','telegram-test')

def tg_poll(role):
 config=Path(os.environ['CREDENTIALS_DIRECTORY'])/'bot'
 token,owner=config.read_text().split()
 offset=0
 while True:
  try:
   for item in tg_api(token,'getUpdates',offset=offset,timeout=22,allowed_updates=['message']):
    offset=item['update_id']+1
    msg=item.get('message',{})
    if abs(time.time()-msg.get('date',0))>90:continue
    try:reply=tg_reply(role,int(owner),msg)
    except sp.CalledProcessError:reply='Operação indisponível. Para testes, aguarde 60 segundos e confira o limite de contas.'
    if reply:tg_api(token,'sendMessage',chat_id=int(owner),text=reply,protect_content=True)
  except Exception:
   print('Falha de comunicação. Confira a rede e a configuração do bot.',file=sys.stderr)
   time.sleep(10)

def telegram_test():
 stamp=root/'telegram-last'
 if stamp.exists() and time.time()-stamp.stat().st_mtime<60:sys.exit(2)
 if sum(u.startswith('vx_tg_') for u in accounts())>=30:sys.exit(2)
 stamp.touch()
 change('teste','vx_tg_'+secrets.token_hex(5),'15','1')
 print('Validade: 15 minutos. Limite: 1 sessão SSH.')

def configure_bot(role,web=None):
 import getpass
 if role not in ('status','teste'):raise ValueError('Bot inválido')
 user='vxtg'+role
 unit='vx-telegram-'+role+'.service'
 conf=Path('/etc/vpsmx-telegram')/role
 if web is not None:
  owner,token=web
 else:
  print('Bot '+role+' • '+('configurado' if conf.exists() else 'sem configuração'))
  action=input('1 Configurar e ligar   2 Desligar   3 Estado   Enter Voltar > ').strip()
  if action=='3':
   sp.run(['systemctl','is-active',unit]);return
  if action=='2':
   if conf.exists():run('systemctl','disable','--now',unit)
   return
  if action!='1':return
  if not sys.stdin.isatty():raise ValueError('Use um terminal interativo.')
  owner=input('Seu ID numérico do Telegram > ').strip()
  token=getpass.getpass('Token do BotFather (oculto) > ').strip()
 if not re.fullmatch('[1-9][0-9]{0,15}',owner) or not re.fullmatch('[0-9]{5,15}:[A-Za-z0-9_-]{25,80}',token):raise ValueError('Confira o ID e o token.')
 try:
  bot=tg_api(token,'getMe')
  if tg_api(token,'getWebhookInfo').get('url'):raise ValueError()
 except Exception:raise ValueError('Verifique a rede, o token e se o bot está sem webhook.') from None
 other=conf.with_name('teste' if role=='status' else 'status')
 if other.exists() and other.read_text().split()[0]==token:raise ValueError('Use um token diferente para cada bot.')
 if web is None and input('Ativar @'+bot['username']+' para o ID '+owner+'? Digite SIM > ')!='SIM':return
 conf.parent.mkdir(mode=0o700,exist_ok=True)
 if sp.run(['id','-u',user],stdout=sp.DEVNULL,stderr=sp.DEVNULL).returncode:
  run('useradd','--system','--no-create-home','-s','/usr/sbin/nologin',user)
 elif not conf.exists():raise ValueError('Usuário de serviço já existe. Verifique antes de configurar.')
 def put(p,data,mode):
  tmp=p.with_name('.'+p.name+'.new')
  tmp.write_text(data)
  tmp.chmod(mode)
  tmp.replace(p)
 put(conf,token+' '+owner+'\n',0o600)
 cmd='status' if role=='status' else 'telegram-test'
 rule=conf.parent/('sudo-'+role)
 put(rule,user+' ALL=(root) NOPASSWD: /usr/local/sbin/menu '+cmd+'\n',0o440)
 run('visudo','-cf',str(rule))
 put(Path('/etc/sudoers.d')/user,rule.read_text(),0o440)
 put(Path('/etc/systemd/system')/unit,f"""[Unit]
Description=VPS Manager X - Telegram {role}
After=network-online.target
[Service]
User={user}
LoadCredential=bot:{conf}
ExecStart=/usr/local/sbin/menu telegram-poll {role}
Restart=on-failure
RestartSec=10
PrivateTmp=yes
ProtectHome=yes
UMask=0077
[Install]
WantedBy=multi-user.target
""",0o644)
 run('systemctl','daemon-reload')
 run('systemctl','enable',unit)
 run('systemctl','restart',unit)
 if web is not None:return bot['username']
 print('Bot ativo. Envie /start na conversa privada.')

def main():
 if len(sys.argv)==3 and sys.argv[1]=='telegram-poll' and sys.argv[2] in ('status','teste'):
  tg_poll(sys.argv[2]);return
 lock=open(root/'lock','a')
 fcntl.flock(lock,fcntl.LOCK_EX)
 if len(sys.argv)>1:
  op=sys.argv[1]
  if op=='status':print(json.dumps(status(),ensure_ascii=False))
  elif op=='telegram-test':telegram_test()
  elif op=='expirar':
   for u in accounts():
    if 0<=expiry(u)<=today() and sessions(u):stop(u)
  elif op=='pagina':
   s=status()
   rows=''.join('<tr>'+''.join('<td>'+html.escape(str(c))+'</td>' for c in row)+'</tr>' for row in s['contas'])
   print("""<!doctype html><html lang=pt-BR><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><title>VPS MANAGER X</title><style>body{background:#0c1622;color:#ecf4ff;font:16px system-ui;margin:7% auto;width:92%;max-width:950px}b,small{color:#56e1be}h1{letter-spacing:-1px}section{display:flex;gap:12px;margin:32px 0}article{flex:1;background:#192b40;padding:18px;border-radius:12px}strong{display:block;font-size:26px}table{width:100%;text-align:left;border-collapse:collapse}td,th{padding:14px 5px;border-bottom:1px solid #284056}th,p{color:#aac1d9}div{overflow:auto}</style><small>ORACLE CLOUD / UBUNTU 24.04</small><h1>VPS MANAGER <b>X</b></h1><p>__IP__ · SSH 22 · Atualização manual</p><section>"""+''.join(f'<article>{k}<strong>{v}</strong></article>' for k,v in [('Carga 1 min',s['carga']),('RAM',str(s['ram'])+'%'),('Disco',str(s['disco'])+'%')])+'</section><div><table><tr><th>Conta<th>Estado<th>Validade UTC<th>Sessões SSH</tr>'+rows+'</table></div><p>'+time.strftime('%d/%m/%Y %H:%M UTC',time.gmtime())+'</p></html>')
  else:change(*sys.argv[1:])
  return
 interactive(lock)

def paint(text,color='96'):
 return '\033['+color+'m'+text+'\033[0m' if sys.stdout.isatty() and 'NO_COLOR' not in os.environ and os.getenv('TERM')!='dumb' else text

def panel():
 f=Path('/etc/vpsmx-domain')
 return f.read_text().strip() if f.exists() else ''

def dashboard(s,width):
 rows=s['contas']
 print(paint('\nVPS MANAGER X  /  Ubuntu 24.04','1;96'))
 print('Servidor __IP__   •   SSH 22')
 if panel():print('https://'+panel()+'/')
 print('RAM {}%   Disco {}%   Carga {}'.format(s['ram'],s['disco'],s['carga']))
 print('{} contas   {} online   {} vencidas'.format(len(rows),sum(r[3]>0 for r in rows),sum(r[1]=='Vencido' for r in rows)))
 groups=[('USUÁRIOS',['Criar usuário','Teste por minutos','Remover usuário','Monitor online','Alterar limite','Renovar validade','Trocar senha SSH','Bloquear / liberar','Relatório de contas','Modos de conexão']),
         ('FERRAMENTAS',['Serviços e portas','Eventos recentes','Tráfego de rede','Detalhes da VPS','Contas vencidas','Endereço do painel','Reiniciar serviço','Exportar relatório','Diagnóstico HTTPS','Atualizar tela'])]
 def entry(g,i):
  return paint('[%02d]'%(10*g+i+1))+' '+groups[g][1][i]
 if width>=60:
  print(paint('\n%-30s%s'%(groups[0][0],groups[1][0]),'1;93'))
  for i in range(10):print(entry(0,i)+' '*(25-len(groups[0][1][i]))+entry(1,i))
 else:
  for g,(title,items) in enumerate(groups):
   print(paint('\n'+title,'1;93'))
   for i in range(len(items)):print(entry(g,i))
 print(paint('\nREDE E TELEGRAM','1;93'))
 for n,label in enumerate(('Speedtest','Bot de monitoramento','Bot de testes SSH','Consultar DNS','Chave pública SSH','Histórico dos serviços'),21):
  print(paint('[%02d]'%n)+' '+label)
 print(paint('[00]')+' Sair')

def report(s,k):
 count=0
 for u,state,date,n in s['contas']:
  if (k==4 and not n) or (k==15 and state!='Vencido'):continue
  limit=s['policies'].get(u,{}).get('limit',0)
  print(paint(u)+'  '+state+'  SSH: '+str(n)+'/'+str(limit or 'sem limite'))
  print('  Validade UTC: '+date)
  count+=1
 if not count:print('Nenhuma conta nesta lista.')

def traffic():
 def sample():
  return {p.name:tuple(int((p/'statistics'/f).read_text()) for f in ('rx_bytes','tx_bytes')) for p in Path('/sys/class/net').iterdir() if p.name!='lo'}
 before=sample()
 start=time.monotonic()
 time.sleep(1)
 after=sample()
 elapsed=time.monotonic()-start
 for dev,(rx,tx) in after.items():
  if dev not in before:continue
  a,b=before[dev]
  print(dev,' • Recebido / enviado')
  print('  Total: %.2f / %.2f GiB'%(rx/2**30,tx/2**30))
  print('  Agora: %.2f / %.2f Mbit/s'%((rx-a)*8/elapsed/1e6,(tx-b)*8/elapsed/1e6))

def tools(k,s):
 services=['vpsmx-web','caddy','vx-guard','vpsmx-firewall','vx-sshd','vx-relay@8080','vx-relay@8443','vx-relay@9443']
 if k in (4,9,15):report(s,k)
 elif k==10:
  print('SSH direto  __IP__:22')
  for port,label in [(8080,'HTTP CONNECT'),(8443,'TLS com SNI'),(9443,'CONNECT após TLS')]:
   active=sp.run(['systemctl','is-active','--quiet','vx-relay@'+str(port)]).returncode==0
   print(label,port,paint('Ativo','92') if active else 'Inativo ou ausente')
  print('Domínio:',panel() or 'indisponível')
  print('Gerencie os modos pelo painel web.')
 elif k==11:
  for unit in services:
   p=sp.run(['systemctl','show','-p','LoadState','-p','ActiveState','--value',unit],capture_output=True,text=True)
   print('%-18s'%unit,' '.join(p.stdout.split()) or 'indisponível')
  print(run('ss','-Hlnt'))
 elif k==12:
  from collections import deque
  with (root/'eventos').open() as f:print(''.join(deque(f,20)) or 'Sem eventos.')
 elif k==13:traffic()
 elif k==14:
  print(run('uname','-srmo'))
  print(run('uptime','-p'))
  print('CPUs:',os.cpu_count())
  print(run('free','-h'))
  print(run('df','-h','/'))
 elif k==16:
  if panel():print('https://'+panel()+'/')
  print('A senha do painel não é armazenada em texto simples.')
 elif k==17:
  options={'1':'vpsmx-web','2':'caddy'}
  unit=options.get(input('1 Painel web   2 Caddy   Enter Voltar > ').strip())
  if unit and input('Pode interromper o acesso web. Digite '+unit+' para confirmar > ')==unit:
   run('systemctl','restart',unit)
   print(unit,run('systemctl','is-active',unit))
 elif k==18:
  import csv,tempfile
  with tempfile.NamedTemporaryFile(mode='w',encoding='utf-8',dir=root,prefix='contas-',suffix='.csv',delete=False) as f:
   w=csv.writer(f)
   w.writerow(['Conta','Estado','Validade UTC','Sessões SSH','Limite (0 = sem limite)'])
   for row in s['contas']:w.writerow(row+[s['policies'].get(row[0],{}).get('limit',0)])
  print('Relatório sem senhas:',f.name)
 elif k==19:
  host=panel()
  if not re.fullmatch('[a-zA-Z0-9.-]+',host):raise ValueError('Domínio indisponível')
  print(run('curl','-fsS','--max-time','10','-o','/dev/null','-w','HTTPS: %{http_code} em %{time_total}s','https://'+host+'/'))
 elif k==21:
  if input('Teste Cloudflare • cerca de 14 MB. Iniciar? [s/N] > ').lower()=='s':speedtest()
 elif k in (22,23):configure_bot('status' if k==22 else 'teste')
 elif k==24:
  import socket
  host=input('Domínio [painel] > ').strip() or panel()
  if not re.fullmatch('[a-zA-Z0-9.-]{1,253}',host):raise ValueError('Domínio inválido')
  print(*sorted({a[4][0] for a in socket.getaddrinfo(host,None)}),sep='\n')
 elif k==25:print(run('ssh-keygen','-lf','/etc/ssh/ssh_host_ed25519_key.pub'))
 elif k==26:
  print(run('journalctl','--no-pager','-n','20','-u','vpsmx-web','-u','vx-guard','-u','vx-telegram-status','-u','vx-telegram-teste'))
 else:print('Opção inválida.')

def interactive(lock):
 while True:
  fcntl.flock(lock,fcntl.LOCK_EX)
  try:s=status()
  finally:fcntl.flock(lock,fcntl.LOCK_UN)
  dashboard(s,shutil.get_terminal_size().columns)
  choice=input('Escolha > ').strip()
  if not re.fullmatch('[0-9]{1,2}',choice):continue
  k=int(choice)
  if k==0:return
  if k==20:continue
  try:
   ops={1:'criar',2:'teste',3:'remover',5:'limite',6:'renovar',7:'senha',8:'bloquear'}
   if k in ops:
    op=ops[k]
    u=input('Conta (vx_nome, Enter para voltar) > ').strip()
    if not u:continue
    if k==8:
     op={'1':'bloquear','2':'liberar'}.get(input('1 Bloquear   2 Liberar > ').strip())
     if not op:continue
    days='30'
    if k in (1,6):days=input('Dias [30] > ').strip() or '30'
    if k==2:days=input('Minutos de 1 a 1440 [15] > ').strip() or '15'
    limit='0'
    if k in (1,2,5):
     limit=input('Limite SSH de 0 a 100 (0 sem limite) ['+('1' if k==2 else '0')+'] > ').strip() or ('1' if k==2 else '0')
    if k in (3,7,8) and input('Para '+op+', repita a conta > ')!=u:continue
    fcntl.flock(lock,fcntl.LOCK_EX)
    try:change(op,u,days,limit)
    finally:fcntl.flock(lock,fcntl.LOCK_UN)
    print(paint('Operação concluída.','92'))
   else:tools(k,s)
  except (OSError,ValueError,sp.CalledProcessError) as e:print('Falha:',e)
  input('\nEnter para voltar ao menu > ')


def webtool(d):
 import socket,contextlib,io,signal
 name=d.get('tool')
 def deadline(*args):raise TimeoutError()
 signal.signal(signal.SIGALRM,deadline)
 signal.alarm(18)
 if name=='speed':
  lock=open(root/'speed.lock','a+')
  try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
  except BlockingIOError:raise ValueError('Teste já em andamento.') from None
  lock.seek(0)
  if time.time()-float(lock.read() or 0)<30:raise ValueError('Aguarde 30 segundos entre testes.')
  lock.seek(0);lock.truncate();lock.write(str(time.time()));lock.flush()
  output=io.StringIO()
  with contextlib.redirect_stdout(output):speedtest()
  return dict(text=output.getvalue().strip())
 if name=='dns':
  host=d.get('host') or panel()
  if not isinstance(host,str) or not re.fullmatch(r'(?=.{1,253}$)(?:[a-zA-Z0-9-]{1,63}\.)+[a-zA-Z]{2,63}',host):raise ValueError('Informe um domínio, sem https:// ou porta.')
  try:ips=sorted({a[4][0] for a in socket.getaddrinfo(host,None)})
  except socket.gaierror:raise ValueError('Domínio não encontrado.') from None
  return dict(text=host+'\n'+'\n'.join(ips))
 if name=='ssh':return dict(text=run('ssh-keygen','-lf','/etc/ssh/ssh_host_ed25519_key.pub'))
 if name=='logs':
  units=['vpsmx-web','vx-guard','vx-telegram-status','vx-telegram-teste','caddy']
  events=run('journalctl','--no-pager','-n','180','-o','json','--output-fields=MESSAGE,_SYSTEMD_UNIT,UNIT',*[x for u in units for x in ('-u',u)])
  lines=[]
  for event in events.splitlines():
   row=json.loads(event)
   stamp=time.strftime('%d/%m %H:%M',time.gmtime(int(row['__REALTIME_TIMESTAMP'])/1000000))
   unit=row.get('UNIT',row.get('_SYSTEMD_UNIT','')).removesuffix('.service')
   msg=str(row.get('MESSAGE',''))
   label=next((title for key,title in [('failed','Falha'),('error','Erro'),('falha','Falha'),('stopped','Parado'),('starting','Iniciando'),('started','Iniciado'),('reload','Recarga'),('listening','Aguardando conexões'),('stopping','Parando')] if key in msg.lower()),'Evento do serviço')
   if label=='Evento do serviço':continue
   line=f'{stamp}  {unit} • {label}'
   if not lines or lines[-1]!=line:lines.append(line)
  return dict(text='\n'.join(reversed(lines[-25:])) or 'Nenhuma mudança de estado ou falha recente.')
 if name=='bot':
  role=d.get('role')
  if role not in ('status','teste'):raise ValueError('Bot inválido.')
  action=d.get('action','state')
  unit='vx-telegram-'+role+'.service'
  configured=(Path('/etc/vpsmx-telegram')/role).exists()
  lock=open(root/'bot.lock','a')
  fcntl.flock(lock,fcntl.LOCK_EX)
  if action=='configure':
   if not isinstance(d.get('owner'),str) or not isinstance(d.get('token'),str):raise ValueError('Preencha os dois campos.')
   user=configure_bot(role,(d['owner'],d['token']))
   return dict(text='@'+user+' configurado. Envie /start no Telegram.')
  if action in ('enable','disable'):
   if not configured:raise ValueError('Configure o bot primeiro.')
   run('systemctl',action,'--now',unit)
  elif action!='state':raise ValueError('Ação inválida.')
  active=configured and sp.run(['systemctl','is-active','--quiet',unit]).returncode==0
  return dict(configured=configured,active=active,text='Ativo' if active else 'Desligado' if configured else 'Não configurado')
 raise ValueError('Ferramenta desconhecida.')

if __name__=='__main__':
 try:main()
 except (KeyboardInterrupt,EOFError):pass
VPSMX_FILE_END
cat > helper <<'VPSMX_FILE_END'
#!/usr/bin/python3 -I
import sys,json,re,subprocess,collections
data=json.load(sys.stdin)
op=data['op']
# VXTOOLS-BEGIN
if op=='tool':
 import runpy
 try:
  response=runpy.run_path('/usr/local/sbin/menu')['webtool'](data)
 except ValueError as err:
  response={'error':str(err) if type(err)==ValueError else 'Dados inválidos.'}
 except Exception:
  response={'error':'Serviço indisponível. Verifique a configuração e tente novamente.'}
 print(json.dumps(response))
 sys.exit(0)
# VXTOOLS-END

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
 const r=await fetch('/api',{method:'POST',signal:AbortSignal.timeout(op==='tool'?25000:12000),headers:{'Content-Type':'application/json'},body:JSON.stringify({op,...extra})});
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

// VXTOOLS-BEGIN
;(()=>{
 const tools=$('tools');
 function reset(){
  tools.open=false;
  tools.querySelectorAll('input').forEach(el=>el.value='');
  tools.querySelectorAll('output').forEach(el=>el.textContent='');
 }
 new MutationObserver(()=>{if($('panel').hidden)reset()}).observe($('panel'),{attributes:true,attributeFilter:['hidden']});
 async function call(card,payload){
  const out=card.querySelector('output');
  const controls=card.querySelectorAll('input,button');
  controls.forEach(b=>b.disabled=true);
  out.removeAttribute('data-error');out.textContent=payload.tool==='speed'?'Medindo a conexão…':'Consultando…';
  try{
   const d=await api('tool',payload);
   if(d.error)throw Error(d.error);
   if(!$('panel').hidden)out.textContent=d.text;
   return d;
  }catch(e){
   if(!$('panel').hidden){out.textContent=e.name==='Error'?e.message:'Sem resposta. Tente novamente.';out.setAttribute('data-error','')}
  }finally{controls.forEach(b=>b.disabled=false)}
 }
 for(const tool of ['speed','ssh','logs'])$(tool).onclick=()=>call($(tool).parentElement,{tool});
 $('dnsForm').onsubmit=e=>{e.preventDefault();call(e.target.parentElement,{tool:'dns',host:$('dnsHost').value.trim()})};
 for(const role of ['status','teste']){
  const card=$(role+'Bot'),monitor=role==='status';
  card.innerHTML='<small>'+(monitor?'03':'04')+' / TELEGRAM</small><h2>'+(monitor?'Bot de monitoramento':'Bot de testes SSH')+'</h2><p>'+(monitor?'/status e /online mostram o uso da VPS.':'/teste gera acesso por 15 minutos com uma sessão.')+'</p><button>Ver estado</button><button hidden></button><output aria-live="polite"></output><details><summary>Configurar bot</summary><form autocomplete="off"><label>Seu ID numérico do Telegram<input name="owner" required inputmode="numeric" pattern="[1-9][0-9]{0,15}"></label><label>Token do BotFather<input type="password" autocomplete="new-password" name="key" required maxlength="100"></label><p>Use um bot exclusivo e seu próprio ID. Só esse usuário terá acesso.</p><button class="primary">Salvar e ativar</button></form></details>';
  const [check,toggle]=card.querySelectorAll('button'),form=card.querySelector('form');
  async function bot(action,extra={}){
   const d=await call(card,{tool:'bot',role,action,...extra});
   if(!d)return;
   if(action==='configure'){form.reset();card.querySelector('details').open=false;toggle.hidden=true;return}
   toggle.hidden=!d.configured;toggle.textContent=d.active?'Desligar':'Ligar';
   toggle.onclick=()=>{if(confirm(toggle.textContent+' este bot?'))bot(d.active?'disable':'enable')};
  }
  check.onclick=()=>bot('state');
  form.onsubmit=e=>{
   e.preventDefault();
   const owner=form.elements.owner.value,key=form.elements.key;
   if(!confirm('Permitir acesso somente ao ID '+owner+' e substituir a configuração deste bot?'))return;
   const token=key.value.trim();key.value='';bot('configure',{owner,token});
  };
  tools.addEventListener('toggle',()=>{if(!tools.open)form.reset()});
 }
})();
// VXTOOLS-END
VPSMX_FILE_END
cat > index.html <<'VPSMX_FILE_END'
<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>VPS Manager X</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f3f6fa;color:#152744;font:15px/1.5 system-ui,sans-serif}button,input,select{font:inherit;border-radius:10px;padding:11px 15px;border:1px solid #d9e1eb;color:inherit;background:white;max-width:100%}button{cursor:pointer;font-weight:600}button:hover{filter:brightness(.94)}button:disabled{opacity:.5}.primary{background:#2056d8;color:white;border:none}header{background:#102342;color:white}nav,main{max-width:1120px;margin:auto;padding:20px 5%}nav,aside,.line,section,footer{display:flex;align-items:center;gap:12px;flex-wrap:wrap;justify-content:space-between}nav b{letter-spacing:1px}i{font-style:normal;background:#65f0d2;color:#102342;border-radius:9px;padding:5px 10px;margin-right:8px;font-size:20px;font-weight:900}#exit{background:none;border-color:#607293;color:white}main{padding-top:40px}h1,h2,p{margin:0 0 8px}h1{font-size:30px;letter-spacing:-1px}small,p{color:#60718a}article,dialog,#login,.box{background:white;border:1px solid #dfe6ef;border-radius:18px;padding:22px;box-shadow:0 4px 16px #16305406}article{flex:1}strong{display:block;font-size:27px}section{margin:24px 0}.box{padding:0;overflow:hidden}aside,.line,footer,details{padding:16px 20px}.line,footer{border-top:1px solid #e6ebf2}.line>div{overflow-wrap:anywhere;flex:1;min-width:115px}.line small,label{display:block}.pill{color:#08765c;background:#e0f8f0;padding:4px 10px;border-radius:50px;font-size:13px}.off{color:#9d431b;background:#fff0db}#login,dialog{width:min(420px,92%);margin:10vh auto;padding:30px;color:inherit}dialog{max-height:83vh;margin:auto}dialog::backdrop{background:#091f42a6}label{margin:16px 0}label input,#login button{display:block;width:100%;margin-top:6px}summary{cursor:pointer;font-weight:bold}pre{white-space:pre-wrap;overflow-wrap:anywhere;font-size:13px}#msg,#error,#bad{color:#ad331f;overflow-wrap:anywhere}.danger{color:#b32238}#ops{display:grid;gap:9px}#key{padding:14px;background:#edf4ff;overflow-wrap:anywhere;user-select:all}#login small{letter-spacing:2px;color:#2056d8;font-weight:bold}[hidden]{display:none!important}
@media(max-width:660px){input,select{font-size:16px}dialog label{margin:10px 0}dialog{max-height:88dvh}main{padding:24px 4%}article{padding:12px;flex:1 0 42%}.line>div{flex:1 0 40%}.line button,aside input{width:100%}aside,.line{padding:15px}h1{font-size:25px}aside select{flex:1}dialog{padding:20px}}
/* VXTOOLS-BEGIN */
#tools{margin:0 0 18px;padding:0}
#tools>summary{padding:18px 20px;font-size:17px;font-weight:700;cursor:pointer}
#tools summary span{display:block;font-size:13px;color:#546986;margin:4px 0 0 18px;font-weight:400}
.toolgrid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,325px),1fr));background:#e2eaf4;gap:1px;border-top:1px solid #e2eaf4}
.toolcard{padding:18px;background:white;min-width:0}
.toolcard h2{font-size:19px;margin:5px 0}
.toolcard small{color:#2056d8;font-weight:700;letter-spacing:1px}
.toolcard input{display:block;width:100%;margin:4px 0 10px}
.toolcard button{margin:5px 4px 0 0;min-height:46px}
.toolcard output:not(:empty){display:block;margin-top:10px;white-space:pre-wrap;overflow-wrap:anywhere;background:#edf5ff;border-radius:12px;padding:12px;max-height:260px;overflow:auto;font-size:14px;font-variant-numeric:tabular-nums}
.toolcard output[data-error]{background:#fff1ea;color:#962d15}
.toolcard details{padding:10px 0 0}
.toolcard summary{cursor:pointer;font-weight:600;padding:8px 0}
@media(max-width:500px){.toolcard button{width:100%}}
/* VXTOOLS-END */
</style>
<header><nav><b><i>X</i> VPS MANAGER</b><button id="exit" hidden>Sair</button></nav></header>
<form id="login" hidden><small>ACESSO ADMINISTRATIVO</small><h1>Entrar no painel</h1><p>Gerencie as contas do SecondVPN.</p><input hidden autocomplete="username" value="admin"><label>Senha de administrador<input id="pw" type="password" autocomplete="current-password" required></label><p id="bad" role="alert"></p><button class="primary">Entrar</button></form>
<main hidden id="panel"><aside style="padding:0"><div><h1>Contas VPN</h1><p>__IP__ · Ubuntu 24.04</p></div><button id="trial">Teste por minutos</button><button class="primary" id="add">＋ Criar conta</button></aside>
<section id="cards"></section>
<!-- VXTOOLS-BEGIN -->
<details class="box" id="tools">
<summary>Ferramentas da VPS <span>Rede · Telegram · Histórico</span></summary>
<div class="toolgrid">
<div class="toolcard"><small>01 / REDE</small><h2>Speedtest</h2><p>Conexão da VPS à Cloudflare. Cada teste usa cerca de 14 MB.</p>
<button class="primary" id="speed">Medir velocidade</button><output id="speedOut"></output></div>
<div class="toolcard"><small>02 / REDE</small><h2>Consulta DNS</h2>
<form id="dnsForm"><label>Domínio<input id="dnsHost" placeholder="Domínio do painel" autocapitalize="none" maxlength="253"></label><button>Consultar DNS</button></form><output id="dnsOut"></output></div>
<div id="statusBot" class="toolcard"></div><div id="testeBot" class="toolcard"></div>
<div class="toolcard"><small>05 / SEGURANÇA</small><h2>Identidade SSH</h2><p>Compare a impressão digital Ed25519 com a exibida no aplicativo.</p><button id="ssh">Ver impressão digital</button><output id="sshOut"></output></div>
<div class="toolcard"><small>06 / SISTEMA</small><h2>Histórico de serviços</h2><p>Últimos 25 eventos resumidos, em UTC.</p><button id="logs">Consultar eventos</button><output id="logsOut"></output></div>
</div></details>
<!-- VXTOOLS-END -->
<div class="box"><aside><input type="search" placeholder="Buscar conta" aria-label="Buscar conta" id="search"><select id="filter" aria-label="Estado"><option value="">Todos os estados</option><option>Ativo</option><option>Bloqueado</option><option>Vencido</option></select><button id="refresh">Atualizar</button></aside><div id="rows"></div><footer><small id="stamp"></small><small>Vencimento à meia-noite UTC</small></footer></div>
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
cat > udpgw.sh <<'VPSMX_FILE_END'
set -eu
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export DEBIAN_FRONTEND=noninteractive
# badvpn-udpgw em 127.0.0.1:7300, o padrão de UDP do aplicativo.
rev=07268f02706e78e282e19641b5d1d41e8e89bf31
fw=/opt/vpsmx/firewall
test -x "$fw"
if ! grep -q 'VXUDPGW' "$fw";then
 cp -p "$fw" /opt/vpsmx/firewall.antes-udpgw
 cat >>"$fw" <<'EOF'
# VXUDPGW: contas vpsmx alcançam apenas o udpgw local.
args=(-p tcp -m owner --gid-owner vpsmx -d 127.0.0.1/32 --dport 7300 -j ACCEPT)
iptables -w -C OUTPUT "${args[@]}" 2>/dev/null || iptables -w -I OUTPUT 1 "${args[@]}"
EOF
fi
if ss -Hlnt '( sport = :7300 )' | grep -q .;then
 if ! ss -Hlntp '( sport = :7300 )' | grep -q badvpn-udpgw;then echo 'Porta 7300 ocupada por outro serviço.' >&2;exit 1;fi
 echo 'badvpn-udpgw já ativo na porta 7300. Mantido.'
else
 if [ ! -x /usr/local/bin/badvpn-udpgw ];then
  apt-get install -y --no-install-recommends cmake build-essential git ca-certificates
  src=$(mktemp -d)
  git -C "$src" init -q
  git -C "$src" fetch -q --depth 1 https://github.com/ambrop72/badvpn.git "$rev"
  git -C "$src" checkout -q FETCH_HEAD
  [ "$(git -C "$src" rev-parse HEAD)" = "$rev" ]
  cmake -S "$src" -B "$src/build" -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1 -DCMAKE_INSTALL_PREFIX=/usr/local >/dev/null
  make -s -C "$src/build" -j"$(nproc)" install >/dev/null
  rm -rf -- "$src"
 fi
 cat >/etc/systemd/system/vx-udpgw.service <<'EOF'
[Unit]
Description=VPS Manager X UDP gateway
After=network.target
[Service]
ExecStart=/usr/local/bin/badvpn-udpgw --listen-addr 127.0.0.1:7300 --max-clients 500 --max-connections-for-client 20 --loglevel warning
Restart=always
DynamicUser=yes
NoNewPrivileges=yes
MemoryMax=128M
[Install]
WantedBy=multi-user.target
EOF
 systemctl daemon-reload
 systemctl enable --now vx-udpgw.service
fi
systemctl restart vpsmx-firewall.service
iptables -w -C OUTPUT -p tcp -m owner --gid-owner vpsmx -d 127.0.0.1/32 --dport 7300 -j ACCEPT
echo 'UDP via udpgw liberado em 127.0.0.1:7300.'
VPSMX_FILE_END
cat > transportes.sh <<'VPSMX_FILE_END'
#!/bin/bash
set -euo pipefail
[[ $EUID == 0 ]] || exit 1
test -s /etc/vpsmx-domain
test -f /opt/vpsmx-web/index.html
test -x /usr/local/sbin/vx-action
test -d /opt/vpsmx/backup-limits
test -e /etc/ssh/ssh_host_ed25519_key
if test -e /etc/systemd/system/vx-sshd.service;then
 if grep -q "result\['ports'\]" /usr/local/sbin/vx-action && grep -q 'function services(d)' /opt/vpsmx-web/x.js;then
  echo "Extensão já instalada. Configurações mantidas."
  exit 0
 fi
 echo "Instalação parcial detectada. Verifique vx-sshd e vx-relay antes de prosseguir." >&2
 exit 1
fi
if ss -Hlnt | grep -Eq ':(8080|8443|9443|2222) ';then echo "Porta em uso";exit 1;fi
host=$(cat /etc/vpsmx-domain)
test -n "$(find /var/lib/caddy -name "$host.crt" -print -quit)"
set -e
cd /opt/vpsmx
cat > relay.py <<'PY'
import asyncio as a,ssl,sys,os
from pathlib import Path
host=Path('/etc/vpsmx-domain').read_text().strip()
port=int(sys.argv[1])
req=('CONNECT '+host+':22 HTTP/1.1\r\nHost: '+host+':22\r\n\r\n').encode()
async def pipe(r,w):
 while chunk:=await r.read(65536):
  w.write(chunk)
  await w.drain()
async def handle(r,w):
 s=None
 tasks=[]
 try:
  if port!=8443:
   if await a.wait_for(r.readuntil(b'\r\n\r\n'),8)!=req:
    w.write(b'HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n')
    await w.drain()
    return
  t,s=await a.open_connection('127.0.0.1',2222)
  if port!=8443:w.write(b'HTTP/1.1 200 Connection Established\r\n\r\n')
  tasks=[a.create_task(pipe(r,s)),a.create_task(pipe(t,w))]
  await a.wait(tasks,return_when=a.FIRST_COMPLETED)
 except (OSError,ValueError,EOFError,a.LimitOverrunError):pass
 finally:
  for task in tasks:task.cancel()
  if tasks:await a.gather(*tasks,return_exceptions=True)
  if s:s.close()
  w.close()
def check(s,name,ctx):
 if name!=host:return ssl.ALERT_DESCRIPTION_UNRECOGNIZED_NAME
async def main():
 opts={}
 if port!=8080:
  ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
  ctx.minimum_version=ssl.TLSVersion.TLSv1_2
  d=Path(os.environ['CREDENTIALS_DIRECTORY'])
  ctx.load_cert_chain(d/'cert',d/'key')
  ctx.sni_callback=check
  opts=dict(ssl=ctx,ssl_handshake_timeout=8)
 server=await a.start_server(handle,'0.0.0.0',port,limit=8192,**opts)
 await server.serve_forever()
a.run(main())
PY
chmod 755 /opt/vpsmx-web
install -m644 relay.py /usr/local/lib/vx-relay.py
cat > /opt/vpsmx/ssh-vpn.conf <<'EOF'
ListenAddress 127.0.0.1:2222
PidFile /run/vx-sshd.pid
HostKey /etc/ssh/ssh_host_ed25519_key
AllowGroups vpsmx
PermitRootLogin no
UsePAM yes
PasswordAuthentication yes
AuthenticationMethods password
KbdInteractiveAuthentication no
MaxAuthTries 3
LoginGraceTime 20
MaxSessions 0
AllowTcpForwarding local
AllowStreamLocalForwarding no
PermitTTY no
PermitTunnel no
X11Forwarding no
AllowAgentForwarding no
PermitUserRC no
EOF
/usr/sbin/sshd -t -f /opt/vpsmx/ssh-vpn.conf
cat >/etc/systemd/system/vx-sshd.service <<'EOF'
[Unit]
After=ssh.service vpsmx-firewall.service
Requires=vpsmx-firewall.service
[Service]
ExecStart=/usr/sbin/sshd -D -f /opt/vpsmx/ssh-vpn.conf
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOF
cat >/etc/systemd/system/vx-relay@.service <<'EOF'
[Unit]
Requires=vx-sshd.service
After=vx-sshd.service
[Service]
DynamicUser=yes
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
LimitNOFILE=1024
MemoryMax=192M
ExecStart=/usr/bin/python3 -I /usr/local/lib/vx-relay.py %i
Restart=on-failure
RestartSec=4
[Install]
WantedBy=multi-user.target
EOF
host=$(cat /etc/vpsmx-domain)
cert=$(find /var/lib/caddy -name "$host.crt" -print -quit)
test -s "$cert";test -s "${cert%.crt}.key"
for p in 8443 9443;do
 mkdir -p /etc/systemd/system/vx-relay@$p.service.d
 printf '[Service]\nLoadCredential=cert:%s\nLoadCredential=key:%s\n' "$cert" "${cert%.crt}.key" > /etc/systemd/system/vx-relay@$p.service.d/cert.conf
done
printf '[Path]\nPathChanged=%s\nPathChanged=%s\n[Install]\nWantedBy=multi-user.target\n' "$cert" "${cert%.crt}.key" >/etc/systemd/system/vx-cert.path
printf '[Service]\nType=oneshot\nExecStart=/usr/bin/systemctl try-restart vx-relay@8443 vx-relay@9443\n' >/etc/systemd/system/vx-cert.service
systemctl daemon-reload
systemctl enable --now vx-sshd vx-cert.path vx-relay@8080 vx-relay@8443 vx-relay@9443
sleep 1
ss -Hlnt |grep -E '2222|8080|8443|9443'
timeout 15 openssl s_client -connect 127.0.0.1:8443 -servername "$host" -verify_hostname "$host" -verify_return_error </dev/null 2>/dev/null|grep 'Verify return code: 0'
set -eu
cd /opt/vpsmx-web
mkdir -p /opt/vpsmx/before-transports
cp -n index.html x.js /usr/local/sbin/vx-action /opt/vpsmx/before-transports/
python3 - <<'PY'
from pathlib import Path
p=Path('/usr/local/sbin/vx-action')
s=Path('/opt/vpsmx/before-transports/vx-action').read_text()
s=s.replace("if op=='status':", """ports=[8080,8443,9443]
if op=='transport':
 port=data.get('port')
 if port not in ports or type(port)!=int or type(data.get('enable'))!=bool:sys.exit(2)
 subprocess.run(['systemctl','enable' if data['enable'] else 'disable','--now','vx-relay@'+str(port)+'.service'],check=True)
 print(json.dumps({'ok':True}))
elif op=='status':""").replace(' print(json.dumps(result))',""" result['ports']={p:subprocess.run(['systemctl','is-active','--quiet','vx-relay@'+str(p)]).returncode==0 for p in ports}
 result['domain']=open('/etc/vpsmx-domain').read().strip()
 print(json.dumps(result))""")
compile(s,'helper','exec')
p.write_text(s)
p=Path('index.html')
s=Path('/opt/vpsmx/before-transports/index.html').read_text().replace('<section id="cards"></section>','''<section id="cards"></section>
<details class="box" style="margin-bottom:18px"><summary style="padding:18px">Protocolos e configuração do app</summary>
<div style="padding:0 18px 14px"><p>Use o endereço SSH no SecondVPN. Para os modos adicionais, use também o domínio abaixo. A porta 22 continua disponível para administração.</p>
<strong style="font-size:18px;overflow-wrap:anywhere" id="sshaddr"></strong><p id="sni"></p><button id="copyserver">Copiar dados do servidor</button></div><div id="services"></div></details>''')
p.write_text(s)
p=Path('x.js')
s=Path('/opt/vpsmx/before-transports/x.js').read_text().replace('policies=d.policies;', 'policies=d.policies;services(d);')
p.write_text(s+"""
function services(d){
 const addr=d.domain+':22';
 txt('sshaddr',addr);txt('sni','Domínio TLS / SNI · '+d.domain);
 txt('services','');
 const labels={8080:'HTTP CONNECT',8443:'TLS com SNI',9443:'CONNECT após TLS'};
 let info=['SSH '+addr,'Domínio '+d.domain];
 for(const key of Object.keys(labels)){
 const port=Number(key),on=d.ports[key],label=labels[key];
 if(on)info.push(label+' · '+port);
 let row=document.createElement('div');row.className='line';
 const text=document.createElement('div');text.textContent=label+' · '+port+' · '+(on?'Ativo':'Desativado');
 const ctl=document.createElement('button');ctl.textContent=on?'Desativar':'Ativar';
 ctl.onclick=async()=>{
 if(on&&!confirm('Desativar '+label+' encerra as sessões nesta porta. Continuar?'))return;
 ctl.disabled=true;
 try{await api('transport',{port,enable:!on});await refresh()}catch(e){alert(e.message)}finally{ctl.disabled=false}};
 row.append(text,ctl);$('services').append(row)
 }
 $('copyserver').onclick=async()=>{await navigator.clipboard.writeText(info.join(String.fromCharCode(10)));txt('copyserver','Dados copiados')};
}
""")
PY
printf '{"op":"status"}'|sudo -u vxweb sudo -n /usr/local/sbin/vx-action >/dev/null
VPSMX_FILE_END
check(){
 python3 -I -m py_compile manager helper guard web.py
 for f in base.sh limits.sh site.sh transportes.sh udpgw.sh; do bash -n "$f"; done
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
wait_cert(){
 local domain=$1 cert
 echo "Aguardando certificado HTTPS de $domain (até 3 minutos)..." >&2
 for ((i=0;i<60;i++)); do
  cert=$(find /var/lib/caddy -name "$domain.crt" -print -quit)
  if [[ -s $cert && -s ${cert%.crt}.key ]]; then printf '%s\n' "$cert"; return 0; fi
  sleep 3
 done
 return 1
}
complete_install(){
 [[ $1 == --completo ]] || return 0
 wait_cert "$(cat /etc/vpsmx-domain)" >/dev/null || die 'Painel instalado, mas o certificado ainda não está disponível. Confira DNS, TCP 80/443 e Caddy. Se o Caddy registrar rateLimited, troque o domínio com --dominio. Repita o comando com --completo.'
 bash "$tmp/transportes.sh"
 echo "Extensão de transportes instalada. Confira os serviços no painel."
}
installed_ip(){
 python3 -I - /usr/local/sbin/menu <<'PY'
import ipaddress,re,sys
from pathlib import Path
m=re.search(r'Servidor ([0-9.]+):22',Path(sys.argv[1]).read_text())
if not m:sys.exit('IP do menu anterior não identificado.')
print(ipaddress.IPv4Address(m[1]))
PY
}
change_domain(){
 local new=${1,,} old ip cert p
 [[ -s /etc/vpsmx-domain && -f /opt/vpsmx-web/web.py && -f /etc/caddy/Caddyfile ]] || die 'Requer VPS Manager X com painel instalado.'
 old=$(cat /etc/vpsmx-domain)
 [[ $new != "$old" ]] || die "O painel já usa $old."
 ip=$(installed_ip)
 python3 -I - "$ip" "$new" <<'PY'
import sys,re,socket
ip,host=sys.argv[1:]
if len(host)>253 or not re.fullmatch(r'[a-z0-9][a-z0-9.-]*[a-z0-9]',host) or '..' in host:sys.exit('Domínio inválido.')
if ip not in socket.gethostbyname_ex(host)[2]:sys.exit("O domínio precisa apontar para o IPv4 da VPS.")
PY
 install -d -m700 /opt/vpsmx/dominio-anterior
 cp -p /etc/vpsmx-domain /opt/vpsmx-web/web.py /etc/caddy/Caddyfile /opt/vpsmx/dominio-anterior/
 python3 -I - "$old" "$new" <<'PY'
import sys
from pathlib import Path
old,new=sys.argv[1:]
for path,a,b in [('/opt/vpsmx-web/web.py',"host='%s'"%old,"host='%s'"%new),('/etc/caddy/Caddyfile',old+' {',new+' {')]:
 f=Path(path);s=f.read_text()
 if s.count(a)!=1:sys.exit('Configuração inesperada em '+path+'. Nada foi alterado.')
 Path(path+'.vx-new').write_text(s.replace(a,b))
PY
 caddy validate --config /etc/caddy/Caddyfile.vx-new --adapter caddyfile >/dev/null
 chmod --reference=/etc/caddy/Caddyfile /etc/caddy/Caddyfile.vx-new
 chmod --reference=/opt/vpsmx-web/web.py /opt/vpsmx-web/web.py.vx-new
 mv -f /opt/vpsmx-web/web.py.vx-new /opt/vpsmx-web/web.py
 mv -f /etc/caddy/Caddyfile.vx-new /etc/caddy/Caddyfile
 printf '%s\n' "$new" >/etc/vpsmx-domain
 access_domain=$new
 systemctl restart vpsmx-web
 systemctl reload caddy
 echo "Domínio alterado de $old para $new. Cópias em /opt/vpsmx/dominio-anterior."
 cert=$(wait_cert "$new") || die 'Domínio alterado, mas o certificado ainda não está disponível. Confira DNS, TCP 80/443 e os logs do Caddy.'
 if [[ -e /etc/systemd/system/vx-cert.path ]]; then
  for p in 8443 9443; do
   printf '[Service]\nLoadCredential=cert:%s\nLoadCredential=key:%s\n' "$cert" "${cert%.crt}.key" > /etc/systemd/system/vx-relay@$p.service.d/cert.conf
  done
  printf '[Path]\nPathChanged=%s\nPathChanged=%s\n[Install]\nWantedBy=multi-user.target\n' "$cert" "${cert%.crt}.key" >/etc/systemd/system/vx-cert.path
  systemctl daemon-reload
  systemctl restart vx-cert.path
  systemctl try-restart vx-relay@8080 vx-relay@8443 vx-relay@9443
  echo 'Transportes atualizados para o novo certificado.'
 else
  echo 'Para instalar os transportes 8080, 8443 e 9443, repita o comando com --completo.'
 fi
}
mode=${1:-base}
if [[ $mode == --dominio ]]; then
 [[ -n ${2:-} ]] || die 'Use --dominio novo.dominio.com'
 change_domain "$2"
 exit 0
fi
if [[ $mode == --udpgw ]]; then
 [[ -s /etc/vpsmx-domain && -x /opt/vpsmx/firewall ]] || die 'Requer VPS Manager X com painel instalado.'
 bash udpgw.sh
 exit 0
fi
if [[ $mode == --atualizar-menu || $mode == --atualizar-painel ]]; then
 target=/usr/local/sbin/menu
 [[ -s /etc/vpsmx-domain && -x $target && -d /opt/vpsmx/limits && -d /var/lib/vpsmx ]] || die 'Requer VPS Manager X com painel e limites instalado.'
 ip=$(installed_ip)
 sed -i "s/__IP__/$ip/g" manager
 python3 -I -m py_compile manager
 if [[ $mode == --atualizar-painel ]]; then
  python3 -I - <<'PATCH'
from pathlib import Path
import re,shutil,tempfile
base=Path('/opt/vpsmx-web')
backup=Path(tempfile.mkdtemp(prefix='painel-anterior-',dir='/opt/vpsmx'))
files=[(base/'index.html','index.html',[('<!--','-->'),('/*','*/')]),(base/'x.js','x.js',[('//','')]),(Path('/usr/local/sbin/vx-action'),'helper',[('#','')])]
staged=[]
for dest,source,markers in files:
 old=dest.read_text()
 new=Path(source).read_text()
 for start,end in markers:
  a=(start+' VXTOOLS-BEGIN '+end).rstrip()
  b=(start+' VXTOOLS-END '+end).rstrip()
  block=a+new.split(a,1)[1].split(b,1)[0]+b
  if a in old:
   old=old.split(a,1)[0]+block+old.split(b,1)[1]
  else:
   marker={'<!--':'<section id="cards"></section>','/*':'</style>','#':"op=data['op']"}.get(start)
   if not marker:old+='\n'+block+'\n'
   else:
    if old.count(marker)!=1:raise SystemExit('Painel incompatível.')
    old=old.replace(marker,block+'\n'+marker if start=='/*' else marker+'\n'+block)
 if source=='helper':compile(old,'helper','exec')
 if source=='x.js':old=old.replace('timeout(12000)',"timeout(op==='tool'?25000:12000)")
 shutil.copy2(dest,backup/dest.name)
 temp=dest.with_name(dest.name+'.vx-new')
 temp.write_text(old)
 temp.chmod(0o755 if source=='helper' else 0o644)
 staged.append((temp,dest))
shutil.copy2('/usr/local/sbin/menu',backup/'menu')
print('Backup:',backup)
for temp,dest in reversed(staged):temp.replace(dest)
PATCH
 fi
 install -m600 "$target" /opt/vpsmx/menu.anterior
 install -m755 manager "$target.novo"
 mv -f "$target.novo" "$target"
 if [[ $mode == --atualizar-painel ]]; then echo 'Ferramentas instaladas. Recarregue o painel.';fi
 echo 'Menu atualizado. Abra uma nova sessão com sudo menu.'
 exit 0
fi
[[ $mode == base || $mode == --completo ]] || die 'Use --check, --atualizar-menu, --atualizar-painel, --completo, --udpgw ou --dominio novo.dominio.com.'
if [[ -s /etc/vpsmx-domain ]]; then
 oracle_web
 access_domain=$(cat /etc/vpsmx-domain)
 echo "Instalação existente detectada."
 systemctl is-active vpsmx-web vx-guard vpsmx-firewall caddy
 complete_install "$mode"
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
bash udpgw.sh
password=$(python3 -I -c 'import secrets;print(secrets.token_urlsafe(24))')
(umask 077; printf %s "$password" | python3 -I -c 'import sys;from werkzeug.security import generate_password_hash as h;print(h(sys.stdin.read()))' >/etc/vpsmx-web.hash)
access_secret=$password
access_domain=$host
unset password
bash site.sh
bash limits.sh
oracle_web
install -m644 Caddyfile /etc/caddy/Caddyfile
systemctl enable --now caddy
systemctl reload caddy
systemctl is-active vx-guard vpsmx-firewall vpsmx-web caddy
printf '%s\n' "$host" >/etc/vpsmx-domain
echo 'O certificado HTTPS pode levar alguns minutos. Libere TCP 80 e 443 no provedor.'
complete_install "$mode"
}
main "$@"
