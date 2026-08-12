#!/usr/bin/env bash
###############################################################################
# CCC SSL Docker — Apache + Certbot Setup Script
# Interactive installer for CCC Laravel Docker with SSL
# Target: Ubuntu 24.04 LTS
###############################################################################

set -euo pipefail

# --- Color codes ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# --- Helper functions ---
info()    { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[OK]${NC} $1"; }
warn()    { echo -e "${YELLOW}[WARN]${NC} $1"; }
error()   { echo -e "${RED}[ERROR]${NC} $1"; }
step()    { echo -e "\n${CYAN}=== STEP $1 ===${NC} $2"; }

# --- Check root ---
if [[ $EUID -ne 0 ]]; then
  error "Script ini harus dijalankan sebagai root (sudo ./setup-ssl.sh)"
  exit 1
fi

# --- Banner ---
echo -e "${GREEN}"
cat << 'BANNER'
=====================================================================
  CCC SSL Docker — Apache + Certbot Setup
  Crisis Command Center (CCC) — Laravel 11 + PHP 8.3-FPM + MySQL 8
  Reverse Proxy: Apache 2.4 (mod_ssl + mod_proxy_fcgi)
  Certificate: Let's Encrypt (90 days) — Webroot method
=====================================================================
BANNER
echo -e "${NC}"

# --- Defaults ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CCC_DIR="${CCC_DIR:-/opt/data/ccc-laravel-docker}"
DOMAIN=""
EMAIL=""
ADMINER_SUBDOMAIN=""

# --- Step 1: System check ---
step "1" "System Check"

# Check Docker
if ! command -v docker &> /dev/null; then
  warn "Docker tidak ditemukan. Installing..."
  apt-get update
  apt-get install -y docker.io docker-compose-plugin
  systemctl enable --now docker
  success "Docker installed"
else
  DOCKER_VERSION=$(docker --version | awk '{print $3}' | tr -d ',')
  success "Docker $DOCKER_VERSION"
fi

# Check Docker Compose
if ! command -v docker compose &> /dev/null; then
  warn "docker compose tidak ditemukan. Installing..."
  apt-get install -y docker-compose-plugin
  success "docker compose installed"
else
  success "docker compose $(docker compose version 2>/dev/null | awk '{print $3}')"
fi

# Check if port 80/443 are free
if ss -tlnp | grep -qE ':80 |:443 '; then
  warn "Port 80/443 sudah terpakai!"
  ss -tlnp | grep -E ':80 |:443 ' || true
  echo -e "${YELLOW}Mungkin perlu menghentikan service lain (nginx/apache) di host${NC}"
  read -rp "Lanjutkan? [y/N]: " CONT
  [[ "${CONT,,}" == "y" ]] || exit 1
fi

# --- Step 2: Input domain ---
step "2" "Domain Configuration"

echo -e "${BLUE}Domain harus sudah terresolve ke IP server ini.${NC}"
echo -e "${BLUE}Contoh: ccc.polri.go.id${NC}"
echo ""

read -rp "Domain name (contoh: ccc.polri.go.id): " DOMAIN
if [[ -z "$DOMAIN" ]]; then
  error "Domain tidak boleh kosong!"
  exit 1
fi

# Validate domain format
if ! echo "$DOMAIN" | grep -qE '^[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$'; then
  error "Format domain tidak valid: $DOMAIN"
  exit 1
fi

read -rp "Email untuk Let's Encrypt (contoh: admin@polri.go.id): " EMAIL
if [[ -z "$EMAIL" ]]; then
  error "Email tidak boleh kosong!"
  exit 1
fi

# Validate email format
if ! echo "$EMAIL" | grep -qE '^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$'; then
  error "Format email tidak valid: $EMAIL"
  exit 1
fi

read -rp "Subdomain Adminer (contoh: adminer.ccc.polri.go.id, atau kosong): " ADMINER_SUBDOMAIN

success "Domain: $DOMAIN"
success "Email: $EMAIL"
[[ -n "$ADMINER_SUBDOMAIN" ]] && success "Adminer: $ADMINER_SUBDOMAIN"

# --- Step 3: Check DNS ---
step "3" "DNS Validation"

echo "Checking A record for $DOMAIN..."
if host "$DOMAIN" > /dev/null 2>&1; then
  DOMAIN_IP=$(dig +short "$DOMAIN" | head -1)
  success "Domain resolves to: $DOMAIN_IP"
  
  # Check if it matches local IP
  LOCAL_IP=$(curl -s https://ifconfig.me 2>/dev/null || echo "")
  if [[ -n "$LOCAL_IP" && "$DOMAIN_IP" != "$LOCAL_IP" ]]; then
    warn "IP server ($LOCAL_IP) !== domain IP ($DOMAIN_IP)"
    echo -e "${YELLOW}Pastikan DNS sudah terpropagasi. Lanjutkan? [y/N]:${NC}"
    read -rp "" CONT
    [[ "${CONT,,}" == "y" ]] || exit 1
  fi
else
  warn "DNS belum terresolve. Lanjutkan? [y/N]:"
  read -rp "" CONT
  [[ "${CONT,,}" == "y" ]] || exit 1
fi

# --- Step 4: Install certbot ---
step "4" "Install Certbot"

if ! command -v certbot &> /dev/null; then
  info "Installing certbot..."
  apt-get update
  apt-get install -y certbot python3-certbot-apache
  success "Certbot installed"
else
  CERTBOT_VERSION=$(certbot --version 2>&1 | awk '{print $2}')
  success "Certbot $CERTBOT_VERSION (sudah terinstall)"
fi

# --- Step 5: Generate directories ---
step "5" "Generate Directory Structure"

mkdir -p "$SCRIPT_DIR/docker/apache/certs"
mkdir -p "$SCRIPT_DIR/docker/apache/webroot"
mkdir -p "$SCRIPT_DIR/docker/apache/vhost"
mkdir -p "$SCRIPT_DIR/docker/apache/renew"

success "Directories created"

# --- Step 6: Generate Apache VirtualHost Config ---
step "6" "Generate Apache VirtualHost Config"

VHOST_SSL="$SCRIPT_DIR/docker/apache/vhost/ssl.conf"
cat > "$VHOST_SSL" << VHOST_EOF
###############################################################################
# CCC Laravel Docker — Apache SSL VirtualHost
# Domain: $DOMAIN
# Auto-generated by setup-ssl.sh
# Date: $(date -u +"%Y-%m-%d %H:%M UTC")
###############################################################################

# HTTP → HTTPS redirect
<VirtualHost *:80>
    ServerName $DOMAIN
    
    # Redirect all HTTP to HTTPS
    RewriteEngine On
    RewriteCond %{HTTPS} off
    RewriteRule ^(.*)$ https://%{HTTP_HOST}%{REQUEST_URI} [R=301,L]
    
    DocumentRoot /var/www/html/public
    
    # Serve .well-known for certbot HTTP-01 challenge
    Alias /.well-known/acme-challenge/ /var/www/certbot/.well-known/acme-challenge/
    <Directory /var/www/certbot/.well-known/acme-challenge/>
        Options -Indexes +MultiViews
        AllowOverride None
        Require all granted
    </Directory>
    
    <Directory /var/www/html/public>
        Require all granted
    </Directory>
</VirtualHost>

# HTTPS with SSL termination
<VirtualHost *:443>
    ServerName $DOMAIN
    DocumentRoot /var/www/html/public
    
    # --- SSL Engine ---
    SSLEngine on
    SSLCertificateFile    /etc/letsencrypt/live/$DOMAIN/fullchain.pem
    SSLCertificateKeyFile /etc/letsencrypt/live/$DOMAIN/privkey.pem
    SSLCertificateChainFile /etc/letsencrypt/live/$DOMAIN/chain.pem
    
    # --- SSL Protocol & Cipher ---
    SSLProtocol all -SSLv3 -TLSv1 -TLSv1.1
    SSLCipherSuite HIGH:!aNULL:!MD5:!3DES:!RC4:!DES:!SEED:!IDEA
    SSLHonorCipherOrder on
    
    # --- Security Headers ---
    Header always set Strict-Transport-Security "max-age=63072000; includeSubDomains; preload"
    Header always set X-Content-Type-Options "nosniff"
    Header always set X-Frame-Options "SAMEORIGIN"
    Header always set X-XSS-Protection "1; mode=block"
    Header always set Referrer-Policy "strict-origin-when-cross-origin"
    
    # --- .well-known (Certbot) ---
    Alias /.well-known/acme-challenge/ /var/www/certbot/.well-known/acme-challenge/
    <Directory /var/www/certbot/.well-known/acme-challenge/>
        Options -Indexes +MultiViews
        AllowOverride None
        Require all granted
    </Directory>
    
    # --- Static Assets (with cache) ---
    <Directory /var/www/html/public>
        Require all granted
        
        RewriteEngine On
        
        # Cache static files
        RewriteRule \\.(js|css|png|jpg|webp|ico|woff2?|svg)$ - [L,E=Cache-Control:max-age=604800]
        RewriteRule ^/leaflet/tiles/ - [L,E=Cache-Control:max-age=2592000]
        
        # Laravel URL rewriting
        RewriteCond %{REQUEST_FILENAME} !-f
        RewriteCond %{REQUEST_FILENAME} !-d
        RewriteRule ^(.*)$ index.php/$1 [L]
    </Directory>
    
    # --- ProxyPassMatch to PHP-FPM (mod_proxy_fcgi) ---
    ProxyPreserveHost on
    ProxyPassMatch ^/(.+\\.php)$ fcgi://app:9000/var/www/html/public/\$1
    ProxyPassMatch ^/(.+\\.php\\?+.*)$ fcgi://app:9000/var/www/html/public/\$1
    
    # --- Proxy other requests ---
    ProxyPassMatch ^/storage/ http://app:9000/storage/
    ProxyPassReverse ^/storage/ http://app:9000/storage/
    
    # --- Logging ---
    ErrorLog  /var/log/apache2/ccc_error.log
    CustomLog /var/log/apache2/ccc_access.log combined
</VirtualHost>

# --- Adminer (if subdomain provided) ---
$(if [[ -n "$ADMINER_SUBDOMAIN" ]]; then
cat << ADMINER_EOF

# Adminer VirtualHost
<VirtualHost *:80>
    ServerName $ADMINER_SUBDOMAIN
    RewriteEngine On
    RewriteCond %{HTTPS} off
    RewriteRule ^(.*)$ https://%{HTTP_HOST}%{REQUEST_URI} [R=301,L]
</VirtualHost>

<VirtualHost *:443>
    ServerName $ADMINER_SUBDOMAIN
    SSLEngine on
    SSLCertificateFile    /etc/letsencrypt/live/$ADMINER_SUBDOMAIN/fullchain.pem
    SSLCertificateKeyFile /etc/letsencrypt/live/$ADMINER_SUBDOMAIN/privkey.pem
    SSLCertificateChainFile /etc/letsencrypt/live/$ADMINER_SUBDOMAIN/chain.pem
    
    Header always set Strict-Transport-Security "max-age=63072000; includeSubDomains; preload"
    Header always set X-Content-Type-Options "nosniff"
    Header always set X-Frame-Options "SAMEORIGIN"
    
    ProxyPreserveHost on
    ProxyPass / http://adminer:8080/
    ProxyPassReverse / http://adminer:8080/
</VirtualHost>
ADMINER_EOF
fi)
VHOST_EOF

success "VirtualHost config created: $VHOST_SSL"

# --- Step 7: Generate docker-compose.ssl.yml ---
step "7" "Generate docker-compose.ssl.yml"

cat > "$SCRIPT_DIR/docker-compose.ssl.yml" << 'COMPOSE_EOF'
###############################################################################
# CCC SSL Docker — Apache + Certbot (Docker Compose)
# Auto-generated by setup-ssl.sh
###############################################################################

version: "3.8"

services:
  # --- App: PHP-FPM 8.3 (backend) ---
  app:
    build:
      context: .
      dockerfile: Dockerfile
    container_name: ccc-app
    restart: unless-stopped
    volumes:
      - .:/var/www/html
      - storage:/var/www/html/storage
    environment:
      - DB_CONNECTION=mysql
      - DB_HOST=db
      - DB_PORT=3306
      - DB_DATABASE=ccc_database
      - DB_USERNAME=ccc_user
      - DB_PASSWORD=${DB_PASSWORD:-secret}
      - FORCE_HTTPS=true
      - SESSION_SECURE_COOKIE=true
      - ASSET_URL=${APP_URL:-https://www.ccc.polri.go.id}
      - APP_URL=${APP_URL:-https://www.ccc.polri.go.id}
      - SESSION_LIFETIME=120
      - CACHE_STORE=database
      - QUEUE_CONNECTION=database
      - LOG_CHANNEL=stack
      - LOG_LEVEL=error
      - APP_DEBUG=false
      - APP_TIMEZONE=Asia/Jakarta
    depends_on:
      db:
        condition: service_healthy
    expose:
      - "9000"
    networks:
      - ccc-net

  # --- Apache SSL Proxy ---
  apache:
    build:
      context: .
      dockerfile: docker/apache/Dockerfile
    container_name: ccc-apache
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./docker/apache/certs:/etc/letsencrypt:ro
      - ./docker/apache/vhost:/etc/apache2/sites-enabled:ro
      - ./docker/apache/webroot:/var/www/certbot:rw
    environment:
      - SERVER_NAME=${DOMAIN:-www.ccc.polri.go.id}
    depends_on:
      - app
    networks:
      - ccc-net

  # --- Certbot (auto-renewal sidecar) ---
  certbot:
    image: certbot/certbot:latest
    container_name: ccc-certbot
    restart: unless-stopped
    volumes:
      - ./docker/apache/certs:/etc/letsencrypt:ro
      - ./docker/apache/webroot:/var/www/certbot:rw
      - ./docker/apache/renew:/etc/letsencrypt/renew:ro
    entrypoint: ["/bin/sh", "-c", "trap '' TERM; while true; do sleep 12h & wait $$!; certbot renew --webroot -w /var/www/certbot --deploy-hook 'apachectl graceful' && echo \"Certbot renewed at $(date)\"; done"]
    depends_on:
      - apache
    networks:
      - ccc-net

  # --- Database ---
  db:
    image: mysql:8.0
    container_name: ccc-db
    restart: unless-stopped
    environment:
      MYSQL_ROOT_PASSWORD: ${DB_ROOT_PASSWORD:-rootpass}
      MYSQL_DATABASE: ccc_database
      MYSQL_USER: ccc_user
      MYSQL_PASSWORD: ${DB_PASSWORD:-secret}
    volumes:
      - dbdata:/var/lib/mysql
      - ./database.sql:/docker-entrypoint-initdb.d/01-seed.sql:ro
    healthcheck:
      test: ["CMD", "mysqladmin", "ping", "-h", "localhost"]
      interval: 5s
      timeout: 5s
      retries: 10
    networks:
      - ccc-net

  # --- Adminer (DB Manager) ---
  adminer:
    image: adminer:4.8.1
    container_name: ccc-adminer
    restart: unless-stopped
    ports:
      - "8081:8080"
    environment:
      ADMINER_DESIGN: "price"
      ADMINER_DEFAULT_SERVER: "db"
    depends_on:
      db:
        condition: service_healthy
    networks:
      - ccc-net

volumes:
  dbdata:
  storage:

networks:
  ccc-net:
    driver: bridge
COMPOSE_EOF

# Update APP_URL and DOMAIN
sed -i "s|www.ccc.polri.go.id|${DOMAIN}|g" "$SCRIPT_DIR/docker-compose.ssl.yml"

success "docker-compose.ssl.yml created"

# --- Step 8: Generate Apache Dockerfile ---
step "8" "Generate Custom Apache Dockerfile"

cat > "$SCRIPT_DIR/docker/apache/Dockerfile" << 'DOCKERFILE_EOF'
###############################################################################
# CCC SSL Docker — Custom Apache Reverse Proxy
# Basis: debian:bookworm-slim
# Modules: mod_ssl, mod_proxy, mod_proxy_fcgi, mod_rewrite, mod_headers
###############################################################################
FROM debian:bookworm-slim

# --- System dependencies ---
RUN apt-get update && apt-get install -y --no-install-recommends \
    apache2 \
    libapache2-mod-ssl \
    libapache2-mod-proxy-html \
    libapache2-mod-proxy-fcgi \
    libapache2-mod-rewrite \
    libapache2-mod-headers \
    libpng-dev \
    libjpeg-dev \
    libfreetype6-dev \
    libonig-dev \
    curl \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# --- Enable required modules ---
RUN a2enmod ssl proxy proxy_http proxy_fcgi rewrite headers

# --- Create Apache config directory ---
RUN mkdir -p /etc/apache2/sites-enabled

# --- Create certbot webroot directory ---
RUN mkdir -p /var/www/certbot/.well-known/acme-challenge && \
    chown -R www-data:www-data /var/www/certbot

# --- Document root ---
RUN mkdir -p /var/www/html/public && chown -R www-data:www-data /var/www/html

# --- Default Apache config (will be overridden by vhost volume) ---
RUN cat > /etc/apache2/sites-available/000-default.conf << 'DEFAULTCONF'
<VirtualHost *:80>
    ServerName localhost
    DocumentRoot /var/www/html/public
    <Directory /var/www/html/public>
        Require all granted
    </Directory>
    
    ErrorLog ${APACHE_LOG_DIR}/error.log
    CustomLog ${APACHE_LOG_DIR}/access.log combined
</VirtualHost>
DEFAULTCONF

EXPOSE 80 443

# --- Entrypoint ---
# Use apache2-foreground to keep container running
CMD ["apache2ctl", "-D", "FOREGROUND"]
DOCKERFILE_EOF

success "Custom Apache Dockerfile created"

# --- Step 9: Initial Certbot Request ---
step "9" "Initial Certbot Certificate Request"

echo -e "${YELLOW}Meminta sertifikat Let's Encrypt untuk: $DOMAIN${NC}"
echo ""

# Create temporary HTTP vhost for initial cert request
cat > "$SCRIPT_DIR/docker/apache/vhost/temp-http.conf" << TEMP_CONF
<VirtualHost *:80>
    ServerName $DOMAIN
    DocumentRoot /var/www/certbot
    <Directory /var/www/certbot>
        Require all granted
    </Directory>
    
    Alias /.well-known/acme-challenge/ /var/www/certbot/.well-known/acme-challenge/
    <Directory /var/www/certbot/.well-known/acme-challenge/>
        Options -Indexes +MultiViews
        AllowOverride None
        Require all granted
    </Directory>
    
    ErrorLog /var/log/apache2/temp_error.log
    CustomLog /var/log/apache2/temp_access.log combined
</VirtualHost>
TEMP_CONF

# Temporarily disable SSL config (certs not yet available)
[[ -f "$SCRIPT_DIR/docker/apache/vhost/ssl.conf" ]] && \
  mv "$SCRIPT_DIR/docker/apache/vhost/ssl.conf" "$SCRIPT_DIR/docker/apache/vhost/ssl.conf.bak"

# Build and start only Apache for initial cert
info "Building Apache container..."
docker compose -f "$SCRIPT_DIR/docker-compose.ssl.yml" build apache

info "Starting Apache..."
docker compose -f "$SCRIPT_DIR/docker-compose.ssl.yml" up -d apache

# Wait for Apache to be ready
info "Waiting for Apache to start..."
for i in {1..30}; do
  if docker compose -f "$SCRIPT_DIR/docker-compose.ssl.yml" exec apache curl -s -o /dev/null -w "%{http_code}" http://localhost/ 2>/dev/null | grep -qE '200|403|404'; then
    success "Apache ready!"
    break
  fi
  sleep 1
done

# Request certificate using certbot in Apache container
info "Requesting SSL certificate from Let's Encrypt..."
docker compose -f "$SCRIPT_DIR/docker-compose.ssl.yml" run --rm certbot \
  certbot certonly \
    --webroot \
    -w /var/www/certbot \
    --email "$EMAIL" \
    --agree-tos \
    --no-eff-email \
    -d "$DOMAIN" \
    --non-interactive

# Restore SSL config
[[ -f "$SCRIPT_DIR/docker/apache/vhost/ssl.conf.bak" ]] && \
  mv "$SCRIPT_DIR/docker/apache/vhost/ssl.conf.bak" "$SCRIPT_DIR/docker/apache/vhost/ssl.conf"

# Remove temp config
rm -f "$SCRIPT_DIR/docker/apache/vhost/temp-http.conf"

# Check if cert was created
if [[ -f "$SCRIPT_DIR/docker/apache/certs/live/$DOMAIN/fullchain.pem" ]]; then
  success "SSL certificate successfully created!"
else
  warn "Certificate may not have been created yet. Check certbot logs:"
  docker compose -f "$SCRIPT_DIR/docker-compose.ssl.yml" logs certbot
fi

# --- Step 10: Full Stack Startup ---
step "10" "Full Stack Startup"

# Stop temp Apache
docker compose -f "$SCRIPT_DIR/docker-compose.ssl.yml" stop apache

info "Starting full CCC stack with SSL..."
docker compose -f "$SCRIPT_DIR/docker-compose.ssl.yml" up -d

# Wait for all services
info "Waiting for all services..."
sleep 5

info "Checking services..."
docker compose -f "$SCRIPT_DIR/docker-compose.ssl.yml" ps

# --- Step 11: Verification ---
step "11" "Verification"

echo ""
echo -e "${GREEN}============================================${NC}"
echo -e "${GREEN}  CCC SSL Docker — Setup Complete!${NC}"
echo -e "${GREEN}============================================${NC}"
echo ""

# Check HTTPS
echo -e "${BLUE}Testing HTTPS connection...${NC}"
if curl -k -s -o /dev/null -w "%{http_code}" "https://$DOMAIN/" 2>/dev/null | grep -q '200\|301\|302'; then
  success "HTTPS: https://$DOMAIN/ — Accessible"
else
  warn "HTTPS test failed — check domain, DNS, or SSL config"
fi

# Check HTTP redirect
echo -e "${BLUE}Testing HTTP redirect...${NC}"
if curl -s -I "http://$DOMAIN/" 2>/dev/null | head -1 | grep -q '301\|302'; then
  success "HTTP redirect: http://$DOMAIN/ — 301 (HTTPS)"
else
  warn "HTTP redirect not working — check Apache config"
fi

# Check SSL certificate
echo -e "${BLUE}Checking SSL certificate expiry...${NC}"
if echo | openssl s_client -connect "$DOMAIN:443" -servername "$DOMAIN" 2>/dev/null | openssl x509 -noout -dates 2>/dev/null; then
  success "SSL certificate valid"
else
  warn "SSL certificate check failed"
fi

# Check Adminer
echo -e "${BLUE}Testing Adminer...${NC}"
if curl -k -s -o /dev/null -w "%{http_code}" "http://localhost:8081/" 2>/dev/null | grep -q '200'; then
  success "Adminer: http://localhost:8081/ — Accessible"
else
  warn "Adminer not accessible — check container status"
fi

# Auto-renewal info
echo ""
info "Auto-renewal:"
echo "  Certbot sidecar container berjalan setiap 12 jam"
echo "  Command: docker compose -f docker-compose.ssl.yml logs certbot"
echo ""

# UFW reminder
echo -e "${YELLOW}Jangan lupa mengaktifkan firewall:${NC}"
echo "  sudo ufw allow 80/tcp"
echo "  sudo ufw allow 443/tcp"
echo "  sudo ufw allow 22/tcp"
echo "  sudo ufw enable"
echo ""

# Summary
echo -e "${GREEN}============================================${NC}"
echo -e "${GREEN}  RINGKASAN SETUP:${NC}"
echo -e "${GREEN}  Domain:    https://$DOMAIN/${NC}"
echo -e "${GREEN}  Adminer:   http://localhost:8081${NC}"
echo -e "${GREEN}  Apache:    80 → 443 (HTTPS + SSL termination)${NC}"
echo -e "${GREEN}  Certbot:   webroot, auto-renew 12 jam${NC}"
echo -e "${GREEN}  PHP-FPM:   127.0.0.1:9000 → mod_proxy_fcgi${NC}"
echo -e "${GREEN}============================================${NC}"
echo ""

# Save domain for reference
cat > "$SCRIPT_DIR/.domain-config" << DOMAINCONF
DOMAIN=$DOMAIN
EMAIL=$EMAIL
ADMINER_SUBDOMAIN=$ADMINER_SUBDOMAIN
CREATED=$(date -u +"%Y-%m-%d %H:%M UTC")
DOMAINCONF

success "Configuration saved: $SCRIPT_DIR/.domain-config"
echo ""
echo -e "${GREEN}Setup selesai!${NC}"
