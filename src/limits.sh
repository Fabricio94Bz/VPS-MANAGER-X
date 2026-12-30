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
