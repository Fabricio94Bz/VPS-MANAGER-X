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
