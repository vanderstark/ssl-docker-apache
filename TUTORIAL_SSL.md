# 🔐 TUTORIAL_SSL — CCC Laravel Docker + Apache + Certbot + Let's Encrypt

## 📦 Isi Repo

| File | Tujuan |
|------|--------|
| `TUTORIAL_SSL.md` | Panduan lengkap step-by-step (dokumen utama) |
| `scripts/setup-ssl.sh` | Script otomatis interaktif instalasi SSL |

---

## 🚀 Quick Start — Install SSL untuk CCC Laravel Docker

```bash
# 1. Clone dan buat SSL directory
cd /opt/data/ssl-docker-apache

# 2. Start CCC Laravel Docker (minimal)
docker-compose up -d --build

# 3. Install SSL
sudo ./scripts/setup-ssl.sh
```

---

## 🔗 Dependency

| Dependency | Versi | Installasi |
|-----------|-------|------------|
| Ubuntu 24.04 | 24.04 | `sudo apt update && sudo apt upgrade -y` |
| Apache | 2.4.59+ | `sudo apt install -y apache2` |
| mod_ssl | (built-in) | `sudo apt install -y libapache2-mod-ssl` |
| mod_proxy | (built-in) | `sudo apt install -y libapache2-mod-proxy-html` |
| mod_proxy_fcgi | (built-in) | `sudo apt install -y libapache2-mod-proxy-fcgi` |
| Certbot | (apt) | `sudo apt install -y certbot` |
| python3-certbot-apache | (apt) | `sudo apt install -y python3-certbot-apache` |
| UFW | (built-in) | `sudo apt install -y ufw` |
| Docker | | `sudo apt install -y docker.io` |
| Docker Compose | | `sudo apt install -y docker-compose` |

---

## 📋 Arsitektur SSL

```
┌──────────────┐     ┌──────────────────────────────────────────┐
│              │     │              Docker Network               │
│   Internet   │────▶│                                          │
│              │     │  ┌─────────────┐    ┌──────────────────┐ │
│  Port 80/443 │     │  │   Apache     │    │    Certbot       │ │
│              │◀────│  │   SSL Proxy  │◀──▶│  (webroot)       │ │
│              │     │  │  80/443      │    │  renew 12h       │ │
│              │     │  └──────┬───────┘    └──────────────────┘ │
│              │     │         │ (mod_proxy_fcgi :9000)         │
│              │     │         ▼                                  │
│              │     │  ┌─────────────┐    ┌──────────────────┐ │
│              │     │  │   App        │    │     DB           │ │
│              │     │  │  PHP-FPM     │    │  MySQL 8.0       │ │
│              │     │  │  :9000       │    │                  │ │
│              │     │  └─────────────┘    └──────────────────┘ │
│              │     │              ┌──────────────────┐         │
│              │     │              │  Adminer :8081   │         │
│              │     │              └──────────────────┘         │
│              │     └──────────────────────────────────────────┘
└──────────────┘
```

**Domain chain:**
```
www.ccc.polri.go.id
  ├── HTTP (port 80) → Apache → mod_proxy_fcgi → app:9000 (PHP-FPM)
  └── HTTPS (port 443) → Apache → mod_ssl → mod_proxy_fcgi → app:9000 (PHP-FPM)
```

---

## 🔧 Prerequisites

### 1. Checkikan Docker

```bash
docker --version
docker compose version
```

### 2. Cek DNS

Pastikan domain A Record sudah dikonfigurasi (alias: `www.ccc.polri.go.id`)

```bash
dig www.ccc.polri.go.id +short
```

Jika **belum menyala**, tunggu DNS propagasi (default: ~5-30 menit, bisa lebih lama).

### 3. Pengecekan Port

```bash
sudo ss -tlnp | grep -E '80|443|9000|8081'
```
Pastikan port 80, 443 kosong (jika sudah ada nginx, hentikan dulu).

### 4. Install certbot (jika belum)

```bash
sudo apt install -y certbot python3-certbot-apache
```

---

## 🛠️ Langkah 1: Buat Dockerfile Custom Apache

Buat file `/opt/data/ssl-docker-apache/docker/apache/Dockerfile`:

```dockerfile
###############################################################################
# CCC SSL Docker — Apache Reverse Proxy
# Basis: debian:bookworm-slim + mod_ssl + mod_proxy + mod_proxy_fcgi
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
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# --- Enable required modules ---
RUN a2enmod ssl proxy proxy_http proxy_fcgi rewrite headers

# --- Apache Configuration ---
RUN {
        cat <<'EOF'
<IfModule mod_ssl.c>
    Listen 443

    SSLProtocol all -SSLv3 -TLSv1 -TLSv1.1
    SSLCompression off
    SSLCipherSuite HIGH:!aNULL:!MD5:!3DES:!RC4:!DES:!SEED:!IDEA
    SSLOptions +FakeDebugData +StdEnvVar +MixedCharSet +StdEnvVars
    SSLHonorCipherOrder on

    # Certificate paths
    SSLCertificateFile /etc/letsencrypt/live/https://www.ccc.polri.go.id/fullchain.pem
    SSLCertificateKeyFile /etc/letsencrypt/live/https://www.ccc.polri.go.id/privkey.pem
    SSLCertificateChainFile /etc/letsencrypt/live/https://www.ccc.polri.go.id/chain.pem

    # Secure Defaults
    Header always set Strict-Transport-Security "max-age=63072000; includeSubDomains; preload"
    Header always set X-Content-Type-Options "nosniff"
    Header always set X-Frame-Options "SAMEORIGIN"
    Header always set X-XSS-Protection "1; mode=block"
    Header always set Referrer-Policy "strict-origin-when-cross-origin"

    # Redirect HTTP → HTTPS
    <VirtualHost *:80>
        ServerName www.ccc.polri.go.id
        Redirect permanent / https://www.ccc.polri.go.id/
    </VirtualHost>

    # VirtualHost untuk SSL
    <VirtualHost *:443>
        ServerName www.ccc.polri.go.id
        DocumentRoot /var/www/html/public

        SSLEngine on
        SSLCertificateFile /etc/letsencrypt/live/https://www.ccc.polri.go.id/fullchain.pem
        SSLCertificateKeyFile /etc/letsencrypt/live/https://www.ccc.polri.go.id/privkey.pem
        SSLCertificateChainFile /etc/letsencrypt/live/https://www.ccc.polri.go.id/chain.pem

        # SSL Compression off
        SSLCompression off
        # Protocol: only TLSv1.2+
        SSLProtocol all -SSLv3 -TLSv1 -TLSv1.1
        # Strong ciphers
        SSLCipherSuite HIGH:!aNULL:!MD5:!3DES:!RC4:!DES:!SEED:!IDEA

        # Proxy to PHP-FPM on internal port 9000
        ProxyPreserveHost on
        ProxyPassMatch ^/(\.well-known|assets|uploads)/(.*) proxy:php:9000/$1/$2
        ProxyPass / http://app:9000/
        ProxyPassReverse / http://app:9000/

        # URL rewriting
        RewriteEngine On
        RewriteCond %{REQUEST_FILENAME} !-f
        RewriteRule ^(.*)$ /index.php?$1 [QSA,L]

        # Logs
        ErrorLog ${APACHE_LOG_DIR}/error.log
        CustomLog ${APACHE_LOG_DIR}/access.log combined
    </VirtualHost>
</IfModule>
EOF
    } > /etc/apache2/sites-available/000-default.conf

# --- Remove default site, keep the one above ---
# (000-default.conf already contains the SSL config)

# --- Set document root ---
RUN mkdir -p /var/www/html/public && chown -R www-data:www-data /var/www/html

# --- Start Apache ---
# No default service: Apache is started from entrypoint, not via systemd.
# This ensures the container can run without a full systemd setup.
# The Apache service will be started as a non-daemon process.
# Actually, let's use a proper approach: Apache is the entrypoint.

EXPOSE 80 443

# --- Entrypoint: run Apache with the configuration above ---
ENTRYPOINT ["apache2ctl", "-k", "start"]
CMD ["-k", "start"]
```

> **Catatan:** Dockerfile di atas menggunakan `apache2ctl start` sebagai entrypoint agar Apache berjalan di background (mode foreground). Gunakan `docker-compose` dengan `command` override jika diperlukan.

---

## 🛠️ Langkah 2: Buat docker-compose.ssl.yml

Buat file `docker-compose.ssl.yml` di root `/opt/data/ssl-docker-apache/`:

```yaml
###############################################################################
# CCC SSL Docker — Apache Reverse Proxy (Docker Compose)
###############################################################################

version: "3.8"

services:
  app:
    build:
      context: .
      dockerfile: docker/apache/Dockerfile
    container_name: ccc-app
    restart: unless-stopped
    volumes:
      - .:/var/www/html:ro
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
      - APP_URL=https://www.ccc.polri.go.id
      - ASSET_URL=https://www.ccc.polri.go.id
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
    networks:
      - ccc-net
    expose:
      - "9000"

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
      - ./docker/apache/certs:/etc/letsencrypt
      - ./docker/apache/certs:/etc/letsencrypt/live
      - ./docker/apache/webroot:/var/www/certbot
      - ./docker/apache/vhost:/etc/apache2/sites-enabled
    environment:
      - APACHE_HTTP_PORT=80
      - APACHE_HTTPS_PORT=443
      - SERVER_NAME=www.ccc.polri.go.id
    depends_on:
      - app
    networks:
      - ccc-net

  certbot:
    image: certbot/certbot:latest
    container_name: ccc-certbot
    restart: unless-stopped
    volumes:
      - ./docker/apache/certs:/etc/letsencrypt:ro
      - ./docker/apache/webroot:/var/www/certbot:rw
      - ./docker/apache/renew:/etc/letsencrypt/renew:ro
    entrypoint: ["/bin/sh", "-c", "trap '' TERM; while true; do sleep 12h & wait $$!; certbot renew --webroot -w /var/www/certbot; done"]
    depends_on:
      - apache
    networks:
      - ccc-net
    command: >
      sh -c "trap '' TERM; while true; do
        sleep 12h && certbot renew --webroot -w /var/www/certbot && echo 'Certbot renewed at $(date)'
      done"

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
  dbdata:
  webroot:
  certbot-etc:

networks:
  ccc-net:
    driver: bridge
```

---

## 🛠️ Langkah 3: Konfigurasi Apache VirtualHost

Buat file `/opt/data/ssl-docker-apache/docker/apache/vhost/ssl.conf`:

```apache
###############################################################################
# SSL VirtualHost — CCC Laravel Docker
###############################################################################

<VirtualHost *:443>
    ServerName www.ccc.polri.go.id
    DocumentRoot /var/www/html/public

    # --- SSL Engine ---
    SSLEngine on
    SSLCertificateFile /etc/letsencrypt/live/www.ccc.polri.go.id/fullchain.pem
    SSLCertificateKeyFile /etc/letsencrypt/live/www.ccc.polri.go.id/privkey.pem
    SSLCertificateChainFile /etc/letsencrypt/live/www.ccc.polri.go.id/chain.pem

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

    # --- URL Rewriting ---
    RewriteEngine On

    # --- Static Assets ---
    location ~* \.(js|css|png|jpg|webp|ico|woff2?|svg)$ {
        expires 7d;
        add_header Cache-Control "public, immutable";
        try_files $uri =404;
    }

    # --- Leaflet Tiles ---
    location /leaflet/tiles/ {
        expires 30d;
        add_header Cache-Control "public";
        add_header Access-Control-Allow-Origin "*";
        try_files $uri =404;
    }

    # --- .well-known (Certbot) ---
    location /.well-known/acme-challenge/ {
        alias /var/www/certbot/.well-known/acme-challenge/;
        try_files $uri =404;
        allow all;
    }

    # --- PHP-FPM Proxy ---
    ProxyPreserveHost on
    ProxyPass / http://app:9000/
    ProxyPassReverse / http://app:9000/

    # --- Fallback for non-file requests ---
    RewriteRule ^/(.*)$ /index.php?$1 [QSA,L]

    # --- Error & Access Logs ---
    ErrorLog /var/log/apache2/ssl_error.log
    CustomLog /var/log/apache2/ssl_access.log combined
</VirtualHost>

<VirtualHost *:80>
    ServerName www.ccc.polri.go.id

    # HTTP → HTTPS Redirect
    RewriteEngine On
    RewriteCond %{HTTPS} off
    RewriteRule ^(.*)$ https://%{HTTP_HOST}%{REQUEST_URI} [R=301,L]

    # Serve from root
    DocumentRoot /var/www/html/public
    <Directory /var/www/html/public>
        Require all granted
    </Directory>
</VirtualHost>
```

---

## 🛠️ Langkah 4: Jalankan SSL Setup

```bash
# 1. Konfigurasi environment
export DB_ROOT_PASSWORD=rootpass
export DB_PASSWORD=secret
export APP_URL=https://www.ccc.polri.go.id
export DOMAIN=www.ccc.polri.go.id

# 2. Build & start services
docker compose -f docker-compose.ssl.yml up -d --build

# 3. Tunggu Certbot certificate generation (biasanya 1-2 menit)
docker compose -f docker-compose.ssl.yml ps

# 4. Cek status container
docker compose -f docker-compose.ssl.yml ps

# 5. Verification
# Cek HTTP status (should be 200)
curl -k https://www.ccc.polri.go.id/

# Cek SSL certificate
openssl s_client -connect www.ccc.polri.go.id:443 -servername www.ccc.polri.go.id </dev/null 2>/dev/null | openssl x509 -noout -dates

# Cek certbot renew
docker compose -f docker-compose.ssl.yml logs -f certbot
```

---

## 🔄 Auto-Renewal Certbot

Certbot menggunakan sidecar container (`ccc-certbot`) yang berjalan terus-menerus:

```bash
# Cek renew log
docker compose -f docker-compose.ssl.yml logs certbot

# Jalankan manual (jika perlu, biasanya tidak perlu)
docker compose -f docker-compose.ssl.yml exec certbot bash
```

**Konfigurasi auto-renewal:**
```yaml
# docker-compose.ssl.yml ( bagian certbot )
command: >
  sh -c "trap '' TERM; while true; do
    sleep 12h && certbot renew --webroot -w /var/www/certbot && echo 'Certbot renewed at $(date)'
  done"
```

Default Certbot renew interval: 12 jam (berdasarkan Let's Encrypt policy).

---

## ✅ Verifikasi

### 1. HTTPS Works
```bash
# Test HTTPS (harus 200)
curl -k https://www.ccc.polri.go.id/
```

### 2. Check SSL Certificate
```bash
# Cek expiry certificate
echo | openssl s_client -connect www.ccc.polri.go.id:443 -servername www.ccc.polri.go.id 2>/dev/null | openssl x509 -noout -dates
```

### 3. Check Apache Logs
```bash
docker compose -f docker-compose.ssl.yml logs apache
docker compose -f docker-compose.ssl.yml logs certbot
```

### 4. Test PHP-FPM Connection
```bash
# Cek koneksi PHP-FPM (port 9000)
docker compose -f docker-compose.ssl.yml exec app sh -c 'curl -s http://127.0.0.1:9000/ | head -5'
```

### 5. Cek Status Services
```bash
docker compose -f docker-compose.ssl.yml ps
```

---

## 📌 Troubleshooting

| Masalah | Solusi |
|---------|--------|
| **Certbot renew gagal** | `docker compose -f docker-compose.ssl.yml logs certbot` — cek permintaan acme. Cek domain DNS dan IP publik. |
| **SSL handshake error** | Cek SSLCertificateFile di `/etc/letsencrypt/live/www.ccc.polri.go.id/`. Pastikan certbot sudah men-generate. |
| **App: connection refused** | Cek `docker compose ps` → status `app`. Pastikan `app` berjalan (`docker compose -f docker-compose.ssl.yml ps`). |
| **Proxy pass ke PHP-FPM gagal** | Pastikan PHP-FPM mendengarkan port 9000 (`EXPOSE 9000` di Dockerfile). Pastikan `mod_proxy_fcgi` diaktifkan. |
| **Certificate timeout** | Certbot hanya berjalan setiap 12 jam. Cek `docker compose ps`. Perpanjang timeout: `certbot renew --cert-name www.ccc.polri.go.id --non-interactive --agree-tos`. |
| **HTTPS not working di browser** | Buat `http://www.ccc.polri.go.id` → redirect 301 ke `https://www.ccc.polri.go.id`. Cek `docker compose ps` → apak Apache menjalankan di 80 & 443. |
| **Docker Compose not found** | `sudo apt install -y docker-compose` |
| **Permission denied** | `docker compose -f docker-compose.ssl.yml up -d` — `docker compose` ada di `~/.local/bin/docker compose` (Python 3). |

---

## 🔐 Security Hardening

### 1. Firewall (UFW)
```bash
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw allow 22/tcp
sudo ufw enable
```

### 2. HTTPS Strict Transport Security
```apache
Header always set Strict-Transport-Security "max-age=63072000; includeSubDomains; preload"
```

### 3. SSL Only (no HTTP fallback)
```apache
# Nonaktifkan http (hanya HTTPS)
<VirtualHost *:80>
    ServerName www.ccc.polri.go.id
    RewriteEngine On
    RewriteCond %{HTTPS} off
    RewriteRule ^(.*)$ https://%{HTTP_HOST}%{REQUEST_URI} [R=301,L]
    RewriteRule ^ -f [L]
</VirtualHost>
```

### 4. Firewall atur IP Access (jika diperlukan)
```bash
sudo ufw limit 443/tcp
sudo ufw limit 80/tcp
```

---

## 📚 Dokumentasi

| Sumber | Link |
|--------|------|
| Certbot Webroot Method | https://certbot.eff.org/docs/setup.html#webroot-method |
| Apache mod_proxy_fcgi | https://httpd.apache.org/docs/2.4/mod/mod_proxy_fcgi.html |
| Let's Encrypt (EFF) | https://eff.org/dle |
| Apache SSL Configuration | https://httpd.apache.org/docs/2.4/ssl/apache-ssl.html |
| SSL/TLS Configuration | https://datatracker.ietf.org/doc/rfc2818/ |

---

## 📝 Catatan Penting

1. **Certbot webroot**: Certbot menulis challenge files di `/var/www/certbot/.well-known/acme-challenge/`. Apache mengakses path ini via `location /.well-known/acme-challenge/` dengan `alias` directive.

2. **Port 9000**: PHP-FPM (PHP 8.3-FPM) menjalankan port 9000 di dalam container app. Apache menggunakan `mod_proxy_fcgi` untuk mengarahkan permintaan ke port tersebut.

3. **Auto-renewal**: Certbot sidecar berjalan sebagai container yang independen. Container ini berjalan setiap 12 jam (default Let's Encrypt) dengan `certbot renew --webroot -w /var/www/certbot`.

4. **Certs berlokasi di**: `/opt/data/ssl-docker-apache/docker/apache/certs/` (bind-mounted ke host).

5. **Adminer** tetap berjalan di port 8081.

6. **Docker Compose** perlu di-include jika banyak container digunakan. Cek menggunakan `docker compose -f docker-compose.ssl.yml ps`.

---

## 📊 Quick Reference Commands

```bash
# Restart SSL stack
docker compose -f docker-compose.ssl.yml down && docker compose -f docker-compose.ssl.yml up -d --build

# Cek status
docker compose -f docker-compose.ssl.yml ps

# Cek container log
docker compose -f docker-compose.ssl.yml logs -f

# Cek SSL certificate expiry
docker compose -f docker-compose.ssl.yml exec apache sh -c 'openssl s_client -connect www.ccc.polri.go.id:443 -servername www.ccc.polri.go.id </dev/null 2>/dev/null | openssl x509 -noout -dates'

# Cek HTTP → HTTPS redirect (boleh 301)
curl -I https://www.ccc.polri.go.id/
```
