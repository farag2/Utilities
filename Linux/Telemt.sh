# Check telemt journal
sudo journalctl -u telemt -f

# Config
sudo nano /etc/telemt/telemt.toml

# Check telemt status
# Do not run "sudo telemt /etc/telemt/telemt.toml" while the service is running: port 443 is busy. Use the API instead
telemt --version
curl -s http://127.0.0.1:9091/v1/health
curl -s http://127.0.0.1:9091/v1/stats/summary

# Telemt service
sudo systemctl start telemt
sudo systemctl restart telemt
sudo systemctl enable telemt
sudo systemctl status telemt

# MEKO fix (zapret2 nfqws2 + nftables table "MTProto")
# https://github.com/Mekotofeuka/MTPROTO_FIX_By_MEKO
sudo systemctl status mtpr-zapret2
sudo journalctl -u mtpr-zapret2 -n 50
sudo nft list table ip MTProto
cat /etc/zapret2/mtproto.conf

# Optional systemd hardening for telemt
sudo systemctl edit telemt
###
[Service]
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
ReadWritePaths=/opt/telemt
###
sudo systemctl restart telemt && sudo systemctl status telemt
