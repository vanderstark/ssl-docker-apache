# 🔐 SSL Let's Encrypt via Certbot — Docker + Apache

**Panduan lengkap setup HTTPS gratis otomatis untuk aplikasi Laravel (contoh: Crisis Command Center) berbasis Docker + Apache di Ubuntu 24.04.**

> 💡 **Nama di dokumen ini hanya contoh** — ganti dengan nama domain & path aplikasi Anda sendiri.

---

## 📦 Isi Repo

| File | Tujuan |
|------|--------|
| `TUTORIAL_SSL.md` | Panduan lengkap (2 versi: **otomatis script** + **manual step-by-step**) |
| `scripts/setup-ssl.sh` | Script otomatis (1 command langsung jadi) |

---

## 🚀 Quick Start (2 Versi)

### 🅰️ VERSI OTOMATIS — Pakai Script (Cepat)

```bash
# 1. Masuk folder aplikasi (contoh: ccc-laravel-docker)
cd /path/ke/aplikasi

# 2. Download script SSL dari repo ini
curl -sSL https://raw.githubusercontent.com/vanderstark/ssl-docker-apache/main/scripts/setup-ssl.sh -o setup-ssl.sh
chmod +x setup-ssl.sh

# 3. Jalankan (akan tanya domain & email)
sudo ./setup-ssl.sh
```

### 🅱️ VERSI MANUAL — Step-by-Step (Tanpa Script)

> Ikuti panduan lengkap di bawah ini. Setiap perintah dijalankan satu per satu.

---

## 📖 VERSI MANUAL — Step-by-Step (Tanpa Script)

### Prasyarat

| Item | Detail |
|------|--------|
| OS | Ubuntu 24.04 LTS |
| Domain | Sudah mengarah ke IP server (A record) |
| Port | 80 & 443 terbuka (firewall/cloud) |
| Docker | v24+ & Docker Compose v2+ |
| Aplikasi | Laravel (contoh: `ccc-laravel-docker`) sudah clone |

---

### Langkah 1 — Verifikasi Prasyarat

```bash
# Cek Docker
docker --version                    # harus v24+
docker compose version              # harus v2+

# Cek domain resolve ke IP server
dig +short ccc.yourdomain.com       # harus keluar IP public server

# Cek port 80/443 tidak dipakai
sudo ss -tlnp | grep -E ":80|:443"

# Cek firewall
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
```

---

### Langkah 2 — Buat Folder Sertifikat

```bash
# Di dalam folder repo aplikasi
mkdir -p docker/certs docker/html/.well-known
```

---

### Langkah 3 — Buat Dockerfile Apache (Custom)

Buat file `docker/apache.Dockerfile`:

```bash
nano docker/apache.Dockerfile
```

Isi dengan:

```dockerfile
# docker/apache.Dockerfile
# Apache + mod_ssl + mod_proxy_fcgi + certbot untuk SSL
FROM debian:bookworm-slim

# Install Apache & dependensi
RUN apt-get update && apt-get install -y --no-install-recommends \
    apache2 \
    certbot \
    openssl \
    curl \
    && rm -rf /var/lib/apt/lists/*

# Aktifkan modul Apache yang dibutuhkan
RUN a2enmod ssl proxy proxy_fcgi rewrite headers deflate

# Copy config virtualhost
COPY docker/apache-ssl.conf /etc/apache2/sites-available/000-default.conf

# Port
EXPOSE 80 443

# Jalankan Apache
CMD ["apache2ctl", "-D", "FOREGROUND"]
```

---

### Langkah 4 — Buat VirtualHost Apache Config

Buat file `docker/apache-ssl.conf`:

```bash
nano docker/apache-ssl.conf
```

Isi dengan (**ganti `ccc.yourdomain.com` dengan domain Anda**):

```apache
# docker/apache-ssl.conf
# Apache VirtualHost — SSL Termination + Reverse Proxy ke PHP-FPM

Listen 80
Listen 443

# ─── HTTP (port 80) — redirect ke HTTPS + ACME challenge ───
<VirtualHost *:80>
    ServerName ccc.yourdomain.com
    ServerAdmin admin@yourdomain.com
    DocumentRoot /var/www/html/public

    # ACME challenge (untuk certbot webroot)
    Alias /.well-known/acme-challenge/ /var/www/html/.well-known/acme-challenge/
    <Directory /var/www/html/.well-known/acme-challenge/>
        Options None
        AllowOverride None
        Require all granted
    </Directory>

    # Redirect semua HTTP ke HTTPS
    RewriteEngine On
    RewriteCond %{HTTPS} off
    RewriteRule ^ https://%{HTTP_HOST}%{REQUEST_URI} [L,R=301]
</VirtualHost>

# ─── HTTPS (port 443) — SSL Termination ───
<VirtualHost *:443>
    ServerName ccc.yourdomain.com
    ServerAdmin admin@yourdomain.com
    DocumentRoot /var/www/html/public

    # SSL (path cert Let's Encrypt)
    SSLEngine on
    SSLCertificateFile    /etc/letsencrypt/live/ccc.yourdomain.com/fullchain.pem
    SSLCertificateKeyFile /etc/letsencrypt/live/ccc.yourdomain.com/privkey.pem

    # Laravel melalui PHP-FPM (app container port 9000)
    <FilesMatch \.php$>
        SetHandler "proxy:fcgi://app:9000"
    </FilesMatch>

    # Laravel public directory
    <Directory /var/www/html/public>
        Options -Indexes +FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>

    # Security Headers
    Header always set X-Frame-Options "SAMEORIGIN"
    Header always set X-Content-Type-Options "nosniff"
    Header always set X-XSS-Protection "1; mode=block"
    Header always set Strict-Transport-Security "max-age=31536000; includeSubDomains" env=HTTPS

    # Gzip compression
    AddOutputFilterByType DEFLATE text/html text/plain text/css application/json application/javascript text/xml application/xml

    # Cache static
    <LocationMatch "\.(js|css|png|jpg|jpeg|gif|ico|svg|woff2?)$">
        Header set Cache-Control "public, immutable"
        ExpiresActive On
        ExpiresDefault "access plus 30 days"
    </LocationMatch>

    ServerTokens Prod
    ServerSignature Off
</VirtualHost>
```

---

### Langkah 5 — Buat `docker-compose.ssl.yml`

```bash
nano docker-compose.ssl.yml
```

Isi dengan (**sesuaikan service app/db dengan compose Anda**):

```yaml
# docker-compose.ssl.yml
version: '3.8'

services:
  # ─── APACHE (SSL TERMINATION) ───
  apache:
    build:
      context: .
      dockerfile: docker/apache.Dockerfile
    container_name: apache-ssl
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./app:/var/www/html
      - ./docker/certs:/etc/letsencrypt:rw
      - ./docker/html/.well-known:/var/www/html/.well-known:rw
    networks:
      - app-network
    depends_on:
      - app

  # ─── APP (LARAVEL PHP-FPM) ───
  app:
    build:
      context: .
      dockerfile: Dockerfile
    container_name: laravel-app
    restart: unless-stopped
    environment:
      - APP_URL=https://ccc.yourdomain.com
      - FORCE_HTTPS=true
    volumes:
      - ./app:/var/www/html
    networks:
      - app-network
    depends_on:
      - db

  # ─── DATABASE ───
  db:
    image: mysql:8.0
    container_name: app-db
    restart: unless-stopped
    environment:
      - MYSQL_DATABASE=app_database
      - MYSQL_USER=app_user
      - MYSQL_PASSWORD=${DB_PASSWORD:-secret}
      - MYSQL_ROOT_PASSWORD=${DB_ROOT_PASSWORD:-rootpass}
    volumes:
      - app-db-data:/var/lib/mysql
    networks:
      - app-network

  # ─── CERTBOT SIDECAR (untuk renewal) ───
  certbot:
    image: certbot/certbot
    container_name: certbot
    restart: unless-stopped
    command: >
      sh -c "while true; do
        certbot renew --webroot -w /var/www/html --quiet;
        sleep 43200;
      done"
    volumes:
      - ./docker/certs:/etc/letsencrypt
      - ./app:/var/www/html
    depends_on:
      - apache

volumes:
  app-db-data:

networks:
  app-network:
    driver: bridge
```

---

### Langkah 6 — Update `.env`

```bash
nano .env
```

```
APP_DOMAIN=ccc.yourdomain.com
SSL_EMAIL=admin@yourdomain.com
APP_URL=https://ccc.yourdomain.com
FORCE_HTTPS=true
SESSION_SECURE_COOKIE=true
DB_PASSWORD=secret123
DB_ROOT_PASSWORD=rootpass123
```

Jika ada `.env` terpisah (contoh: `app/.env`):

```env
APP_URL=https://ccc.yourdomain.com
FORCE_HTTPS=true
SESSION_SECURE_COOKIE=true
```

---

### Langkah 7 — Generate Sertifikat Pertama (Webroot)

Sebelum stack full jalan, terbitkan sertifikat dulu:

```bash
# Jalankan Apache container saja (port 80)
docker compose -f docker-compose.ssl.yml up -d apache

# Jalankan certbot webroot di host
docker compose -f docker-compose.ssl.yml exec apache certbot certonly \
  --webroot -w /var/www/html \
  -d ccc.yourdomain.com \
  --email admin@yourdomain.com \
  --agree-tos --no-eff-email --non-interactive

# Restart Apache (load sertifikat)
docker compose -f docker-compose.ssl.yml restart apache
```

---

### Langkah 8 — Deploy Stack Penuh

```bash
docker compose -f docker-compose.ssl.yml up -d --build
```

---

### Langkah 9 — Verifikasi

```bash
# 1. Test HTTPS
curl -I https://ccc.yourdomain.com
# Harus: HTTP/2 200

# 2. Cek sertifikat
openssl s_client -connect ccc.yourdomain.com:443 -servername ccc.yourdomain.com </dev/null 2>/dev/null | openssl x509 -noout -dates -subject -issuer

# 3. Cek container
docker compose ps

# 4. Test renewal (dry-run)
docker compose exec certbot certbot renew --dry-run
```

---

### Langkah 10 — Auto-Renewal

Sidecar certbot loop renewal setiap 12 jam (43200 detik).

```bash
# Cek log renewal
docker compose logs certbot

# Renewal manual
docker compose exec certbot certbot renew --webroot -w /var/www/html
```

---

### Langkah 11 — Rollback (Opsional)

```bash
# Hentikan SSL stack
docker compose -f docker-compose.ssl.yml down

# Jalankan stack normal
docker compose up -d

# Update .env kembali ke HTTP
sed -i 's|^APP_URL=.*|APP_URL=http://ccc.yourdomain.com|' .env
sed -i 's|^FORCE_HTTPS=.*|FORCE_HTTPS=false|' .env
```

---

## 🔧 Troubleshooting (Manual)

| Masalah | Solusi |
|---------|--------|
| **"Challenge failed for domain"** | DNS belum ke IP server / port 80 tertutup / proxy Cloudflare aktif |
| **SSL cert tidak muncul** | Jalankan ulang Langkah 7, cek: `docker compose logs apache` |
| **502 Bad Gateway** | App container belum jalan / port php-fpm salah: cek `docker compose ps` |
| **PHP di-download (bukan dieksekusi)** | `proxy:fcgi://app:9000` salah — pastikan app container name & port benar |
| **Redirect loop** | Hapus force-https ganda (jangan di Apache DAN .htaccess sekaligus) |
| **Rate limited** | Tunggu 1 jam / gunakan `--staging` |
| **Port 80/443 conflict** | `sudo ss -tlnp` — matikan service lain (nginx/apache host) |
| **Sertifikat tidak auto-renew** | Restart certbot: `docker compose restart certbot` |

---

## 🔗 Referensi

- [Apache mod_ssl](https://httpd.apache.org/docs/2.4/mod/mod_ssl.html)
- [Apache mod_proxy_fcgi](https://httpd.apache.org/docs/2.4/mod/mod_proxy_fcgi.html)
- [Certbot Apache Documentation](https://certbot.eff.org/instructions?ws=apache)
- [Let's Encrypt](https://letsencrypt.org/)

---

**Selamat! Aplikasi Docker + Apache Anda sekarang aman dengan HTTPS gratis otomatis!** 🎉

© 2026 — Tutorial SSL (nama aplikasi hanya contoh, ganti sesuai kebutuhan)