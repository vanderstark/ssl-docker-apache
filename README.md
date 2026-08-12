# 🔐 SSL Let's Encrypt via Certbot — Docker + Apache

**Panduan lengkap setup HTTPS gratis (Let's Encrypt) untuk aplikasi Laravel berbasis Docker + Apache di Ubuntu 24.04.**

> 💡 *Nama aplikasi di tutorial bersifat contoh (contoh aplikasi) — ganti dengan aplikasi Anda sendiri.*

---

## 📦 Isi Repo

| File | Tujuan |
|------|--------|
| `TUTORIAL_SSL.md` | Panduan lengkap 2 versi: **otomatis (script)** + **manual step-by-step** |
| `scripts/setup-ssl.sh` | Script otomatis — 1 command langsung jadi |

---

## 🚀 Dua Cara Setup

| Metode | Kecepatan | Cocok untuk |
|--------|-----------|-------------|
| 🅰️ **Otomatis (Script)** | ⚡ 5 menit | Server produksi, deployment cepat |
| 🅱️ **Manual (Step-by-Step)** | 🐢 20-30 menit | Belajar konsep, kontrol penuh, troubleshooting |

---

## 🅰️ Cara Cepat — Otomatis (Script)

```bash
# 1. Masuk ke folder aplikasi (contoh: ccc-laravel-docker)
cd /path/ke/aplikasi-laravel

# 2. Download script SSL
curl -sSL https://raw.githubusercontent.com/vanderstark/ssl-docker-apache/main/scripts/setup-ssl.sh -o setup-ssl.sh
chmod +x setup-ssl.sh

# 3. Jalankan
sudo ./setup-ssl.sh
```

Script akan otomatis:
1. ✅ Cek prasyarat (root, DNS, Docker)
2. ✅ Tanya domain + email
3. ✅ Update `.env` (APP_URL, FORCE_HTTPS)
4. ✅ Generate `docker/apache.Dockerfile` + `docker/apache-ssl.conf` + `docker-compose.ssl.yml`
5. ✅ Terbitkan sertifikat pertama (webroot)
6. ✅ Deploy stack SSL
7. ✅ Verifikasi HTTPS

---

## 🅱️ Cara Manual — Step-by-Step

> 📖 Buka **`TUTORIAL_SSL.md`** untuk panduan manual lengkap 11 langkah:
> 1. Verifikasi prasyarat (Docker, DNS, port)
> 2. Buat folder sertifikat
> 3. Buat `docker/apache.Dockerfile`
> 4. Buat `docker/apache-ssl.conf` (VirtualHost SSL)
> 5. Buat `docker-compose.ssl.yml`
> 6. Update `.env`
> 7. Generate sertifikat pertama (webroot)
> 8. Deploy stack penuh
> 9. Verifikasi
> 10. Auto-renewal
> 11. Rollback (opsional)

---

## 🏗️ Arsitektur

```
Internet → Apache container (:80/:443 SSL termination)
                ├→ PHP-FPM (app container :9000) via mod_proxy_fcgi
                └→ certbot sidecar (renewal 12 jam)
```

---

## ✨ Fitur

- ✅ HTTPS gratis otomatis (Let's Encrypt)
- ✅ Apache mod_ssl + mod_proxy_fcgi
- ✅ Auto-renewal (certbot sidecar loop)
- ✅ DNS check + validasi input
- ✅ Rollback mudah (kembali ke HTTP)
- ✅ Troubleshooting lengkap

---

## 📁 Struktur

```
docker/
├── certs/               # Sertifikat (auto-generated, jangan commit)
├── html/.well-known/    # ACME challenge folder
├── apache.Dockerfile    # Custom Apache image (SSL modules)
└── apache-ssl.conf      # VirtualHost config SSL
docker-compose.ssl.yml   # Override SSL (dibuat script)
```

---

## 🔗 Repo Terkait

| Repo | Deskripsi |
|------|-----------|
| `ssl-docker-nginx` | Docker + Nginx |
| `ssl-docker-apache` | 💠 **Ini** — Docker + Apache |
| `ssl-monolith-nginx` | Monolith (tanpa Docker) + Nginx |
| `ssl-monolith-apache` | Monolith (tanpa Docker) + Apache |

---

## 🔗 Referensi

- [anthropics/claude-plugins-official](https://github.com/anthropics/claude-plugins-official) — Kumpulan plugin & skill resmi Anthropic (referensi pengembangan skill/plugin)
- [Let's Encrypt](https://letsencrypt.org/) — Sertifikat HTTPS gratis
- [Certbot](https://certbot.eff.org/) — Tool otomatis Let's Encrypt

---

## 📜 Lisensi

CC BY 4.0 — bebas pakai untuk keperluan pemerintahan / edukasi.

© 2026 Tutorial SSL