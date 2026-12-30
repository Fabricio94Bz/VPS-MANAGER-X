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
