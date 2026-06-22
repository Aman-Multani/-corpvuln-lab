#!/bin/bash
set -e
if [ "$EUID" -ne 0 ]; then echo "Run with sudo."; exit 1; fi

echo "[*] Updating package lists..."
apt-get update -y

echo "[*] Installing services..."
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    vsftpd openssh-server apache2 mysql-server php php-mysqli \
    libapache2-mod-php git wget unzip

echo "[*] [1/6] Configuring anonymous FTP..."
mkdir -p /srv/ftp/share
cat > /srv/ftp/share/internal_config.txt <<'EOF'
# INTERNAL CONFIG - DO NOT DISTRIBUTE
db_host=10.0.0.5
db_user=appsvc
db_pass=Spr1ng2024!
api_key=AKIA-FAKE-CORPVULN-DEMO
EOF
chmod -R a+r /srv/ftp/share
cat > /etc/vsftpd.conf <<'EOF'
listen=YES
anonymous_enable=YES
anon_root=/srv/ftp
no_anon_password=YES
write_enable=NO
dirmessage_enable=YES
use_localtime=YES
EOF
systemctl restart vsftpd
systemctl enable vsftpd

echo "[*] [2/6] Creating weak SSH account..."
useradd -m -s /bin/bash devuser || true
echo "devuser:password123" | chpasswd
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config
systemctl restart ssh
systemctl enable ssh

echo "[*] [3/6] Installing DVWA..."
cd /var/www/html
rm -f index.html
git clone https://github.com/digininja/DVWA.git dvwa || true
cp dvwa/config/config.inc.php.dist dvwa/config/config.inc.php
sed -i "s/\$_DVWA\[ 'db_user' \].*/\$_DVWA[ 'db_user' ] = 'dvwa';/" dvwa/config/config.inc.php
sed -i "s/\$_DVWA\[ 'db_password' \].*/\$_DVWA[ 'db_password' ] = 'dvwapass';/" dvwa/config/config.inc.php
chmod -R 777 dvwa/hackable/uploads/ 2>/dev/null || true

mysql <<'SQL'
CREATE DATABASE IF NOT EXISTS dvwa;
CREATE USER IF NOT EXISTS 'dvwa'@'localhost' IDENTIFIED BY 'dvwapass';
GRANT ALL PRIVILEGES ON dvwa.* TO 'dvwa'@'localhost';
FLUSH PRIVILEGES;
SQL

PHPINI=$(php -i 2>/dev/null | grep "Loaded Configuration File" | awk '{print $NF}')
sed -i 's/^allow_url_include = .*/allow_url_include = On/' "$PHPINI" 2>/dev/null || true
systemctl restart apache2
systemctl enable apache2

echo "[*] [4/6] Adding sudo NOPASSWD misconfiguration..."
echo "devuser ALL=(ALL) NOPASSWD: /usr/bin/vim" > /etc/sudoers.d/devuser
chmod 440 /etc/sudoers.d/devuser

echo "[*] [5/6] Deploying app with exposed .git directory..."
mkdir -p /var/www/html/portal
cd /var/www/html/portal
cat > index.php <<'EOF'
<?php
$admin_user = "portaladmin";
$admin_pass = "P0rtal!Secret2024";
echo "<h1>CorpVuln Internal Portal</h1>";
?>
EOF
git init -q
git config user.email "dev@corpvuln.local"
git config user.name "dev"
git add index.php
git commit -q -m "initial portal with admin creds"
sed -i 's/\$admin_pass.*/\$admin_pass = getenv("PORTAL_PASS");/' index.php
git add index.php
git commit -q -m "move creds to env var"

echo "[*] [6/6] Finalizing..."
chown -R www-data:www-data /var/www/html
chmod -R a+rX /var/www/html/portal/.git

echo "==============================================================="
echo " CorpVuln build complete!"
echo " Next: visit http://<ip>/dvwa/setup.php"
echo "==============================================================="
