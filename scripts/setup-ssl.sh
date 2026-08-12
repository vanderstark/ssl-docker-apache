#!/usr/bin/env bash
# ============================================================
# setup-ssl.sh — SSL Let's Encrypt untuk CCC Laravel Docker + Apache
# Ubuntu 24.04 | Apache + mod_ssl + certbot (webroot)
# ============================================================
set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; NC='\033[0m'
info()  { echo -e "${BLUE}[INFO]${NC} $1"; }
ok()    { echo -e "${GREEN}[OK]${NC} $1"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $1"; }
err()   { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }

[[ $EUID -ne 0 ]] && err "Jalankan dengan sudo: sudo ./setup-ssl.sh"

echo ""
echo "=============================================="
echo "   SETUP SSL LET'S ENCRYPT — CCC DOCKER       "
echo "   (Apache + Certbot)                         "
echo "=============================================="
echo ""
read -rp "   Domain utama (mis: ccc.domain.com): " APP_DOMAIN
read -rp "   Email admin (untuk notifikasi): " SSL_EMAIL

APP_DOMAIN="${APP_DOMAIN:-}"
SSL_EMAIL="${SSL_EMAIL:-}"
[[ -z "$APP_DOMAIN" ]] && err "Domain wajib diisi!"
[[ -z "$SSL_EMAIL" ]] && SSL_EMAIL="admin@$APP_DOMAIN"

# ── Cek DNS ──
SERVER_IP=$(curl -4 -s ifconfig.me || echo "")
DOMAIN_IP=$(dig +short "$APP_DOMAIN" | head -1)
if [[ -n "$SERVER_IP" && -n "$DOMAIN_IP" && "$SERVER_IP" != "$DOMAIN_IP" ]]; then
    warn "⚠️ DNS: $APP_DOMAIN (${DOMAIN_IP}) ≠ IP server (${SERVER_IP})"
    read -rp "   Lanjut? [y/N]: " CONFIRM; [[ "${CONFIRM:-N}" != "y" ]] && err "Dibatalkan."
fi

# ── Cek Docker ──
command -v docker >/dev/null 2>&1 || err "Docker belum terinstall!"
docker compose version >/dev/null 2>&1 || err "Docker Compose v2 belum terinstall!"

# ── Update .env ──
if [[ -f .env ]]; then
    sed -i "s|^APP_DOMAIN=.*|APP_DOMAIN=$APP_DOMAIN|" .env 2>/dev/null || echo "APP_DOMAIN=$APP_DOMAIN" >> .env
    sed -i "s|^SSL_EMAIL=.*|SSL_EMAIL=$SSL_EMAIL|" .env 2>/dev/null || echo "SSL_EMAIL=$SSL_EMAIL" >> .env
    sed -i "s|^APP_URL=.*|APP_URL=https://$APP_DOMAIN|" .env 2>/dev/null || echo "APP_URL=https://$APP_DOMAIN" >> .env
    ok ".env diupdate"
fi
if [[ -f app/.env ]]; then
    sed -i "s|^APP_URL=.*|APP_URL=https://$APP_DOMAIN|" app/.env 2>/dev/null || echo "APP_URL=https://$APP_DOMAIN" >> app/.env
    sed -i "s|^FORCE_HTTPS=.*|FORCE_HTTPS=true|" app/.env 2>/dev/null || echo "FORCE_HTTPS=true" >> app/.env
    sed -i "s|^SESSION_SECURE_COOKIE=.*|SESSION_SECURE_COOKIE=true|" app/.env 2>/dev/null || echo "SESSION_SECURE_COOKIE=true" >> app/.env
    ok "app/.env diupdate"
fi

mkdir -p docker/certs docker/vhost.d docker/html

# ── Generate Apache VHost config ──
info "Generate Apache virtualhost config ..."
cat > docker/apache-ssl.conf <<APACHE
Listen 80
Listen 443

<VirtualHost *:80>
    ServerName $APP_DOMAIN
    ServerAdmin $SSL_EMAIL
    DocumentRoot /var/www/html/public

    # ACME challenge (untuk webroot)
    Alias /.well-known/acme-challenge/ /var/www/html/.well-known/acme-challenge/

    RewriteEngine On
    RewriteCond %{HTTPS} off
    RewriteRule ^ https://%{HTTP_HOST}%{REQUEST_URI} [L,R=301]
</VirtualHost>

<VirtualHost *:443>
    ServerName $APP_DOMAIN
    ServerAdmin $SSL_EMAIL
    DocumentRoot /var/www/html/public

    # SSL Template (Certbot akan isi)
    SSLEngine on
    SSLCertificateFile    /etc/letsencrypt/live/$APP_DOMAIN/fullchain.pem
    SSLCertificateKeyFile /etc/letsencrypt/live/$APP_DOMAIN/privkey.pem

    # ACME challenge
    Alias /.well-known/acme-challenge/ /var/www/html/.well-known/acme-challenge/
    <Directory /var/www/html/.well-known/acme-challenge/>
        Options None
        AllowOverride None
        Require all granted
    </Directory>

    # Laravel
    <Directory /var/www/html/public>
        Options -Indexes +FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>

    # Security
    Header always set X-Frame-Options "SAMEORIGIN"
    Header always set X-Content-Type-Options "nosniff"
    Header always set Strict-Transport-Security "max-age=31536000" env=HTTPS

    ServerTokens Prod
    ServerSignature Off
</VirtualHost>
APACHE
ok "docker/apache-ssl.conf dibuat"

# ── Generate docker-compose.ssl.yml ──
info "Generate docker-compose.ssl.yml ..."
cat > docker-compose.ssl.yml <<YAML
version: '3.8'

services:
  apache:
    image: debian:bookworm-slim
    container_name: ccc-apache
    restart: unless-stopped
    command: >
      bash -c "
        apt-get update -qq &&
        apt-get install -y -qq apache2 certbot openssl &&
        a2enmod ssl rewrite proxy proxy_fcgi headers deflate &&
        echo 'ServerTokens Prod' >> /etc/apache2/apache2.conf &&
        echo 'ServerSignature Off' >> /etc/apache2/apache2.conf &&
        echo '<VirtualHost *:80>' > /etc/apache2/sites-enabled/000-default.conf &&
        echo '    ServerName $APP_DOMAIN' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    DocumentRoot /var/www/html/public' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    <Directory /var/www/html/public>' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '        Options -Indexes +FollowSymLinks' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '        AllowOverride All' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '        Require all granted' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    </Directory>' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    <FilesMatch \\.php\$>' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '        SetHandler proxy:fcgi://app:9000' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    </FilesMatch>' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '</VirtualHost>' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '<VirtualHost *:443>' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    ServerName $APP_DOMAIN' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    DocumentRoot /var/www/html/public' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    SSLEngine on' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    SSLCertificateFile /etc/letsencrypt/live/$APP_DOMAIN/fullchain.pem' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    SSLCertificateKeyFile /etc/letsencrypt/live/$APP_DOMAIN/privkey.pem' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    <Directory /var/www/html/public>' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '        Options -Indexes +FollowSymLinks' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '        AllowOverride All' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '        Require all granted' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    </Directory>' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    <FilesMatch \\.php\$>' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '        SetHandler proxy:fcgi://app:9000' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    </FilesMatch>' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    Header always set X-Frame-Options SAMEORIGIN' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '    Header always set X-Content-Type-Options nosniff' >> /etc/apache2/sites-enabled/000-default.conf &&
        echo '</VirtualHost>' >> /etc/apache2/sites-enabled/000-default.conf &&
        apache2ctl start &&
        certbot certonly --webroot -w /var/www/html/public -d $APP_DOMAIN --email $SSL_EMAIL --agree-tos --no-eff-email --non-interactive &&
        apachectl stop &&
        apachectl -D FOREGROUND
      "
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./app:/var/www/html
      - ./docker/certs:/etc/letsencrypt:ro
      - ./docker/html/.well-known:/var/www/html/.well-known
    networks:
      - ccc-network
    depends_on:
      - app

  app:
    build:
      context: .
      dockerfile: Dockerfile
    container_name: ccc-app
    restart: unless-stopped
    volumes:
      - ./app:/var/www/html
    networks:
      - ccc-network
    depends_on:
      - db

  db:
    image: mysql:8.0
    container_name: ccc-db
    restart: unless-stopped
    environment:
      - MYSQL_DATABASE=ccc_database
      - MYSQL_USER=ccc_user
      - MYSQL_PASSWORD=\${DB_PASSWORD:-secret}
      - MYSQL_ROOT_PASSWORD=\${DB_ROOT_PASSWORD:-rootpass}
    volumes:
      - ccc-db-data:/var/lib/mysql
    networks:
      - ccc-network

volumes:
  ccc-db-data:

networks:
  ccc-network:
    driver: bridge
YAML
ok "docker-compose.ssl.yml dibuat"

# ── Build & deploy ──
info "Deploy dengan docker-compose override ..."
docker compose -f docker-compose.yml -f docker-compose.ssl.yml up -d --build 2>&1 | tail -5

# ── Verifikasi ──
info "Menunggu Apache + Certbot (1-2 menit) ..."
sleep 30
curl -sI "https://$APP_DOMAIN" | head -3 || warn "Cek manual: https://$APP_DOMAIN"

echo ""
echo "=============================================="
echo -e "  ✅ SSL BERHASIL DIKONFIGURASI!"
echo "=============================================="
echo "  URL:        https://$APP_DOMAIN"
echo "  Email:      $SSL_EMAIL"
echo "  Renewal:    certbot --webroot (cron manual)"
echo "  Cek status: docker compose logs apache"
echo "  Test SSL:   https://www.ssllabs.com/ssltest/"
echo "=============================================="