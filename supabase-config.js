/* ============================================================================
   KONFIGURASI SUPABASE — isi dari project Supabase bro.
   Cara mendapatkan (±3 menit):
   1. Buka https://supabase.com → New project (nama mis. "mesinbook").
   2. Tunggu project selesai dibuat, lalu buka SQL Editor → tempel isi
      supabase/schema.sql → Run.
   3. Authentication → Providers → Email: aktifkan. Matikan "Confirm email"
      (akun kelas memakai email dummy, tidak bisa menerima email konfirmasi).
   4. Authentication → URL Configuration: Site URL = URL aplikasi Vercel bro.
   5. Project Settings → API: salin "Project URL" dan "anon public key"
      ke bawah ini. Anon key memang boleh publik — keamanan ditegakkan RLS.
   6. Buat akun admin pertama: Authentication → Users → Add user
      (email + password, centang "Auto Confirm User"), lalu di Table Editor
      buka tabel `users`, insert baris dengan id = UID user tadi,
      role = 'admin', username = 'admin', tipe = 'pegawai'.
   ========================================================================== */

export const supabaseConfig = {
  url: 'https://cguvrptdjwfbitsictok.supabase.co',
  anonKey: 'sb_publishable_wSPb9g1NfWy4YocFqYqwZg_IY0APooT',
  vapidPublicKey: 'BDuWfhaEkh6v7k--3z8tME7OdEK52e02wBZwlMuyqFSrJFvTS-2rQW-uJ7H-OzeJ4j-2sV7M3TKEkzgAzVkV7-k'
};
