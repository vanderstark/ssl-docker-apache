# 🔐 CCC SSL Docker Apache

**Panduan Lengkap Setup SSL HTTPS Gratis via Let's Encrypt (Certbot) untuk CCC Laravel Docker menggunakan Apache + mod_ssl sebagai Reverse Proxy di Ubuntu 24.04.**

---

## 📦 Isi Repo

| File | Tujuan |
|------|--------|
| `TUTORIAL_SSL.md` | Panduan lengkap step-by-step (dokumen utama) |
| `scripts/setup-ssl.sh` | Script otomatis interaktif instalasi SSL |

---

## 🏗️ Arsitektur SSL

```
┌──────────────┐     ┌──────────────────────────────────────────┐
│              │     │              Docker Network               │
│   Internet   │────▶│                                          │
│              │     │  ┌─────────────┐    ┌──────────────────┐ │
│  Port 80/443 │     │  │   Apache     │    │    Certbot       │ │
│              │◀────│  │   SSL Proxy  │◀──▶│  (webroot)       │ │
│              │     │  │  80/443      │    │  renew 12h       │ │
│              │     │  └──────┬───────┘    └──────────────────┘ │
│              │     │         │ (mod_proxy_fcgi :9000)           │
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

---

## 🚀 Quick Install

```bash
# 1. Pastikan CCC Laravel Docker sudah jalan
git clone https://github.com/vanderstark/ccc-laravel-docker.git
cd ccc-laravel-docker
cp .env.example .env
docker-compose up -d --build

# 2. Install dependencies & seed database
docker-compose exec app composer install
docker-compose exec app php artisan migrate --force
docker-compose exec app php artisan db:seed --force

# 3. Stop nginx (karena Apache akan menggantikannya)
docker-compose stop nginx

# 4. Jalankan script SSL
curl -sSL https://raw.githubusercontent.com/vanderstark/ccc-ssl-docker-apache/main/scripts/setup-ssl.sh -o setup-ssl.sh
sudo chmod +x setup-ssl.sh
sudo ./setup-ssl.sh
```

Script interaktif akan menanyakan:
- Domain name (misal: `ccc.polri.go.id`)
- Email untuk Let's Encrypt
- Konfirmasi DNS sudah terresolve

---

## 📋 Ringkasan Teknis

| Komponen | Detail |
|----------|--------|
| Web Server (SSL) | Apache 2.4 + mod_ssl + mod_proxy_fcgi |
| Base Image | `debian:bookworm-slim` + apache2 |
| SSL Certificate | Let's Encrypt (gratis, 90 hari) |
| Certbot Method | Webroot (HTTP-01) |
| Auto-Renewal | Container certbot, sleep loop 12 jam |
| PHP Backend | PHP 8.3-FPM (app container) |
| PHP Proxy | `mod_proxy_fcgi` → `app:9000` |
| Database | MySQL 8.0 |
| DB Manager | Adminer 4.8.1 (port 8081) |

---

## 🔧 Perbandingan Metode SSL

| Fitur | Apache Docker | Nginx Docker | Monolith Nginx | Monolith Apache |
|-------|:---:|:---:|:---:|:---:|
| Container | ✅ | ✅ | ❌ | ❌ |
| SSL Method | webroot | nginx-proxy-companion | certbot plugin | certbot plugin |
| Auto-Renewal | Docker container | Docker container | systemd timer | systemd timer |
| Modularity | High | High | Low | Low |
| Kompleksitas | Medium | Low | Low | Medium |
| Cocok untuk | Server Docker | Server Docker | Server bare-metal | Server bare-metal |

---

## 📁 Struktur Repo

```
ssl-docker-apache/
├── README.md                 # Dokumentasi ini
├── TUTORIAL_SSL.md           # Panduan lengkap step-by-step
├── scripts/
│   └── setup-ssl.sh          # Script instalasi otomatis
└── docker/
    └── apache/
        ├── Dockerfile        # Custom Apache image
        └── vhost.conf        # VirtualHost template
```

---

## ⚠️ Persyaratan

- Ubuntu 24.04 LTS (server bare-metal atau VPS)
- Domain pointing ke IP server (A Record DNS)
- Docker & Docker Compose terinstall
- Port 80 dan 443 kosong
- CCC Laravel Docker sudah berjalan (minimal `docker-compose up -d`)

---

## 🔗 Repo Terkait

| Repo | Link | Status |
|------|------|--------|
| **CCC Laravel Docker** | https://github.com/vanderstark/ccc-laravel-docker | ✅ Public |
| **CCC Laravel Monolith** | https://github.com/vanderstark/ccc-laravel-monolith | 🔒 Private |
| **SSL Docker+Nginx** | https://github.com/vanderstark/ccc-ssl-docker-nginx | ✅ Public |
| **SSL Docker+Apache** | https://github.com/vanderstark/ccc-ssl-docker-apache | ✅ Public |
| **SSL Monolith+Nginx** | https://github.com/vanderstark/ccc-ssl-monolith-nginx | ✅ Public |
| **SSL Monolith+Apache** | https://github.com/vanderstark/ccc-ssl-monolith-apache | ✅ Public |

---

## 📜 Lisensi

CC BY 4.0 — bebas pakai untuk keperluan pemerintahan & edukasi.

---

© 2026 CCC SSL Tutorial — Akademi Kepolisian
