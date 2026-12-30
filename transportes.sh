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
