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
