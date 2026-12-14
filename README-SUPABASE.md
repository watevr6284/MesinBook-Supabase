# MESINBOOK — Versi Supabase (sedang dimigrasi)

Folder ini berisi hasil migrasi dari Firebase ke Supabase.
Aplikasi Firebase yang lama **tetap di folder `MesinBook - Web` dan tetap live** —
folder ini baru dipakai setelah semua checklist di `MIGRASI-SUPABASE.md` hijau.

## Isi folder

| Berkas | Isi |
|---|---|
| `supabase/schema.sql` | Skema lengkap: 7 tabel, RLS (pengganti `firestore.rules`), 5 trigger penjaga, realtime, dan 8 fungsi RPC transaksi |
| `supabase-config.js` | Template konfigurasi (URL + anon key) — isi dari project Supabase bro |
| `MIGRASI-SUPABASE.md` | Rencana lengkap: inventaris 83 titik panggilan Firebase, pemetaan, estimasi, checklist QA |

## Langkah bro untuk memulai Fase 2–3

1. Buat project di <https://supabase.com> (nama mis. `mesinbook`, region terdekat: Singapore).
2. **SQL Editor** → tempel seluruh `supabase/schema.sql` → **Run**.
3. **Authentication → Providers → Email**: aktifkan, matikan **Confirm email**.
4. **Authentication → URL Configuration**: Site URL = URL Vercel aplikasi bro.
5. **Project Settings → API**: salin Project URL + anon key ke `supabase-config.js`.
6. Kirimkan kedua nilai itu ke saya — saya lanjutkan mengganti lapisan data di `index.html`
   (auth, 6 subscription realtime, CRUD, dan 7 transaksi ke RPC) di folder ini.

Catatan: project gratis Supabase akan pause setelah ±1 minggu tidak dipakai.
Untuk pemakaian sekolah harian biasanya tidak terpicu; bila perlu, tambahkan ping berkala.
