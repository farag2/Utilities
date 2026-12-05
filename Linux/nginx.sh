# Install nginx
sudo apt install nginx libnginx-mod-stream -y

# Hide nginx version
# Ubuntu 26.04 nginx.conf already has "server_tokens build;" in the http block,
# so a second server_tokens in conf.d/*.conf fails with "directive is duplicate". Change it in place
sudo sed -i 's/^\(\s*\)server_tokens build;.*/\1server_tokens off;/' /etc/nginx/nginx.conf
grep -n server_tokens /etc/nginx/nginx.conf
sudo nginx -t && sudo systemctl reload nginx
# Check: no version in the Server header
curl -sI http://127.0.0.1/ | grep -i '^server'

# Issue cert
# --standalone needs a free port 80, so use webroot while nginx is running
sudo apt install certbot python3-certbot-nginx -y
sudo certbot certonly --webroot -w /var/www/<domain> --agree-tos -d <domain> -m <mail>
sudo certbot renew --dry-run
# Fix if 3x-ui panel issued a cert first
/root/.acme.sh/acme.sh --issue -d <domain> -w /var/www/<domain> -k ec-256 --force
/root/.acme.sh/acme.sh --install-cert -d <domain> --ecc --key-file /root/cert/<domain>/privkey.pem --fullchain-file /root/cert/<domain>/fullchain.pem --reloadcmd "x-ui restart"
# Update cert forcibly
/root/.acme.sh/acme.sh --renew -d <domain> --force --ecc

# Get web hook name
sudo systemctl list-units --type=service | grep -iE '<service_name>'

# Update cert forcibly via certbot
sudo nano /etc/letsencrypt/renewal/<domain>.conf
[renewalparams]
renew_hook = systemctl restart <service_name>

mkdir -p /var/www/<domain>/.well-known/acme-challenge
echo test > /var/www/<domain>/.well-known/acme-challenge/probe
curl -i http://<domain>/.well-known/acme-challenge/probe

# Uninstall acme
acme.sh --uninstall
rm -r  ~/.acme.sh

# Create a temp page
sudo mkdir -p /var/www/<domain>
echo "<domain>" | sudo tee /var/www/<domain>/index.html

# Check nginx status
sudo nginx -t
sudo systemctl restart nginx

sudo systemctl start nginx
sudo systemctl restart nginx
sudo systemctl enable nginx
sudo systemctl status nginx

# Check nginx enabled sites
ls -l /etc/nginx/sites-enabled

# Enable nginx config
sudo ln -fs /etc/nginx/sites-available/<domain> /etc/nginx/sites-enabled/
sudo rm -f /etc/nginx/sites-available/default /etc/nginx/sites-enabled/default

# Or put the config into /etc/nginx/conf.d/<domain>.conf: it is included automatically (name must end with .conf)

# Uninstall nginx
sudo systemctl stop nginx
sudo service nginx stop
sudo apt-get purge nginx nginx-common nginx-full nginx-core -y
sudo apt-get autoremove
sudo rm -rf /etc/nginx /var/log/nginx /var/lib/nginx
