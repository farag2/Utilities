# Allow the SSH port BEFORE enabling ufw, or you will lose access
sudo ufw allow <ssh_port>/tcp comment 'SSH'
sudo ufw allow 21114:21119/tcp
sudo ufw allow 8000/tcp
sudo ufw allow 21116/udp
sudo ufw enable

wget https://raw.githubusercontent.com/techahold/rustdeskinstall/master/install.sh
chmod +x install.sh
./install.sh

# https://gitlab.com/sciter-engine/sciter-js-sdk/-/tree/main/bin/windows/x64
