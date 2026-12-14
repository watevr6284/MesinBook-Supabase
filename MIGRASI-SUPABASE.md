# Rencana Migrasi MESINBOOK: Firebase → Supabase

Dokumen ini adalah inventaris lengkap pemanggilan Firebase di `index.html` saat ini,
pemetaan ke Supabase, dan estimasi perubahannya. UI (HTML/CSS/tata letak) **tidak diubah** —
hanya lapisan data yang diganti.

Terakhir diperbarui: 17 Des 2026 · Status: **RENCANA** (belum dieksekusi)

---

## 1. Ringkasan situasi saat ini

- Frontend: satu file `index.html` (vanilla JS + Firebase v10.12.2 CDN module).
- Backend Firebase: **Firestore** (7 koleksi) + **Authentication** (email/password).
- Tidak ada Firebase Storage yang dipakai (bucket ada di config, tapi tidak ada panggilan storage).
- Notifikasi email admin memakai FormSubmit (HTTP fetch) — **di luar Firebase**, bisa dipertahankan apa adanya.
- Limit yang mendorong migrasi: kuota harian Spark (`resource-exhausted`).

---

## 2. Inventaris pemanggilan Firebase (di `index.html`)

### 2.1 Import & inisialisasi (baris ±1367–1381)

| Kode saat ini | Fungsi |
|---|---|
| `initializeApp(firebaseConfig)` | Inisialisasi app (config di `firebase-config.js`: project `pinlcd`) |
| `getAuth`, `getFirestore` | Handle auth & db |
| `secondaryAuth()` | Membuat instance auth kedua (nama acak) agar pembuatan user baru oleh admin **tidak mengganti sesi admin yang sedang login** |
| Import: `signInWithEmailAndPassword`, `createUserWithEmailAndPassword`, `signOut`, `updatePassword`, `sendEmailVerification`, `sendPasswordResetEmail`, `onAuthStateChanged` | Auth |
| Import: `collection, doc, getDoc, setDoc, addDoc, updateDoc, deleteDoc, query, where, getDocs, onSnapshot, runTransaction, writeBatch` | Firestore |

### 2.2 Langganan realtime (`onSnapshot`) — 6 subscription di `startSubscriptions()`

| # | Koleksi | Query | Dipakai untuk |
|---|---|---|---|
| 1 | `projectors` | semua | `state.projectors` → tabel Data Proyektor, dropdown pinjam |
| 2 | `loans` | semua | `state.loans` (jenis `lcd`) → Transaksi, Pengembalian, Laporan |
| 3 | `rooms` | semua | `state.rooms` → Data Ruang, dropdown pinjam |
| 4 | `room_loans` | semua | `state.roomLoans` (jenis `ruang`) |
| 5 | `notifications` | admin: semua · user: `where userId == uid` | banner pengingat + badge lonceng |
| 6 | `users` | admin saja (semua) | tabel Pengguna, sinkron `currentUser` |

Setiap event memanggil `renderAll()`. Ini sumber utama konsumsi read — di Supabase kuotanya
per bulan (bukan harian), jadi tidak ada masalah `resource-exhausted` harian.

### 2.3 Transaksi atomik (`runTransaction`) — 7 titik

| # | Fungsi | Operasi di dalam transaksi |
|---|---|---|
| 1 | `handlePaketSubmit` | Cek item `tersedia` → set item `dipinjam` → buat dokumen pinjaman per item (multi-item) |
| 2 | `submitReturn` | Pinjaman `dipinjam` → `menunggu_verifikasi` + `tglKembali` |
| 3 | `verifyReturn` | Pinjaman → `dikembalikan` + item → `tersedia` (sekarang via batch, lihat 2.4) |
| 4 | `returnPaketAdmin` | Pinjaman → `dikembalikan` + item → `tersedia` (admin, dari Transaksi) |
| 5 | `returnLoan` / `returnRoomLoan` | Satu pinjaman LCD/Ruang → `dikembalikan` + item → `tersedia` |
| 6 | `saveItemEdit` | Ganti item: lepas item lama → `tersedia`, ambil item baru → `dipinjam`, perbarui referensi pinjaman; tambah item baru |
| 7 | `editMataKuliah` | Perbarui `mataKuliah` di semua dokumen anggota paket |

### 2.4 Batch (`writeBatch`) — 5 titik

| Fungsi | Operasi |
|---|---|
| `repairProjectorStatuses` | Perbaiki item `dipinjam` yatim → `tersedia` |
| `repairRoomStatuses` | Sama untuk ruangan |
| `verifyReturn` | Banyak pinjaman → `dikembalikan`, item → `tersedia` |
| `rejectReturn` | Banyak pinjaman → `dipinjam`, `tglKembali=null` |
| `deleteTransactions` | Hapus dokumen pinjaman + item → `tersedia` |

### 2.5 Baca satu kali (`getDoc` / `getDocs`) — ±9 titik

| Lokasi | Keperluan |
|---|---|
| Login (`handleLogin`) | Resolve username → email dari koleksi `usernames` (sebelum sign-in) |
| Boot `onAuthStateChanged` | Ambil profil `users/{uid}` untuk membangun `currentUser` |
| `syncUserAutoLock` + `checkOverdueAutoLock` | Baca `autoLocked` user sebelum menulis (sudah di-throttle 10 menit) |
| Edit pengguna | Cek username sudah dipakai (`usernames`) |
| Tambah pengguna | Cek username sudah dipakai |
| Impor Excel | Cek `usernames` + `users/{uid}` lama (timpa profil) |
| Kirim reset password (`btnSendReset`) | Cari user berdasarkan `email` (`where email ==`) |

### 2.6 Tulis satu kali (`setDoc`/`addDoc`/`updateDoc`/`deleteDoc`) — kelompoknya

| Area | Operasi |
|---|---|
| Data Proyektor | tambah (`addDoc`), edit (`updateDoc`), hapus (`deleteDoc`), muat unit contoh (seed) |
| Data Ruang | tambah, edit, hapus |
| Notifikasi | kirim pengingat (`addDoc notifications`), tandai dibaca (`updateDoc read=true`) |
| Kunci akun | `updateDoc users { autoLocked: true }` (otomatis & pengecekan 24 jam) |
| Pengguna (CRUD) | buat profil (`setDoc users` + `usernames`), edit (`updateDoc` + pindah `usernames`), hapus (`deleteDoc` kedua koleksi) |
| Impor Excel | buat/timpa profil + `usernames` per baris |
| Akun Saya | `updateDoc users/{uid}` profil sendiri |

### 2.7 Authentication — semua titik

| Fungsi Firebase | Dipakai di | Padanan Supabase |
|---|---|---|
| `signInWithEmailAndPassword` | Login (email hasil resolve username) | `supabase.auth.signInWithPassword({ email, password })` |
| `createUserWithEmailAndPassword` (auth sekunder) | Tambah pengguna & impor Excel | Client Supabase kedua (`persistSession:false`) → `auth.signUp(...)` |
| `signOut` | Logout, keluar dari sesi sekunder, sesi anonim lama, akun tidak berhak | `supabase.auth.signOut()` |
| `sendPasswordResetEmail` | Form "Lupa password?" & tombol Kirim Reset di Edit Pengguna | `supabase.auth.resetPasswordForEmail(email, { redirectTo })` |
| `sendEmailVerification` | Pembuatan akun admin | (lihat catatan verifikasi di §4.3) |
| `updatePassword(auth.currentUser, …)` | Ganti password di Akun Saya | `supabase.auth.updateUser({ password })` |
| `onAuthStateChanged` (boot) | Membangun `currentUser`, memblokir anonim, mewajibkan admin terverifikasi email | `supabase.auth.onAuthStateChange(...)` + `getSession()` |
| `auth.currentUser.email` | Tampil email di modal Akun Saya | `session.user.email` |

Tidak ada: login sosial, anonymous sign-in aktif (hanya dibersihkan bila sesi lama ditemukan),
token/ID token manual, Storage upload.

### 2.8 Koleksi Firestore → calon tabel Postgres

| Koleksi | Field yang dipakai kode | Tabel Supabase yang disarankan |
|---|---|---|
| `projectors` | `kode, nama, status, createdAt?` (+ legacy `lokasi, kondisi` diabaikan UI) | `projectors (id text PK, kode, nama, status, created_at)` |
| `rooms` | `kode, nama, kapasitas, status, createdAt` | `rooms (id text PK, kode, nama, kapasitas int, status, created_at)` |
| `loans` | `projectorId, userId, borrowerNama, borrowerTipe, borrowerNim, borrowerNip, borrowerKelas, mataKuliah, tglPinjam, tglKembali, status` | `loans (id text PK, projector_id FK, user_id FK→users, ..., tgl_pinjam, tgl_kembali, status)` |
| `room_loans` | sama, `roomId` | `room_loans (..., room_id FK, ...)` |
| `users` | `nama, username, email, tipe, nim, kelas, nip, role, isLocked, autoLocked, createdAt` | `users (id uuid PK = auth uid, ...)` |
| `usernames` | doc id = username, `{ uid, email }` — penjaga unik & lookup login pra-auth | Tetap tabel kecil `usernames (username PK, uid, email)` **atau** kolom `users.username UNIQUE` + view/RPC publik khusus lookup email |
| `notifications` | `userId, borrowerNama, borrowerNim, borrowerKelas, mataKuliah, paketKey, items, message, createdAt, read, createdBy` | `notifications (id text PK / uuid, user_id FK, ..., created_at, read bool, created_by)` |

Catatan field: `tglPinjam`/`tglKembali` saat ini string lokal `"YYYY-MM-DDTHH:mm"`.
Opsi aman saat migrasi: simpan sebagai `text` dulu (tidak mengubah logika tampil/sortir),
baru konversi ke `timestamptz` (asumsi Asia/Jakarta) di fase lanjutan.

---

## 3. Pemetaan Rules → RLS + Trigger

`firestore.rules` saat ini berisi 4 helper (`signedIn`, `verified`, `isAdmin`, `onlyStatusChanges`,
`onlySubmitReturnChanges`) dan aturan per koleksi. Padanan Supabase:

| Aturan Firestore sekarang | Padanan Supabase |
|---|---|
| Hanya provider `password` yang boleh (anon ditolak) | Semua baris dilindungi RLS; role `anon` tidak diberi policy sama sekali. Login hanya via Supabase Auth email/password |
| `verified()` untuk admin (email terverifikasi) | Cek `users.role = 'admin'` dari tabel profil milik `auth.uid()` (disarankan trigger, bukan cek `email_confirmed_at` — lihat §4.3) |
| `users`: admin CRUD; diri sendiri boleh update **kecuali** `isLocked`/`autoLocked` berubah | RLS update diri sendiri + **BEFORE UPDATE trigger**: tolak perubahan `is_locked`/`auto_locked` bila bukan admin |
| `usernames`: baca publik, tulis hanya admin | Tabel lookup: `SELECT` untuk `anon` hanya kolom `username, email` (RLS per-kolom tidak ada di Postgres → pisahkan tabel `usernames` dari `users`, persis seperti sekarang) |
| `projectors`/`rooms`: baca hanya yang login; tulis admin, kecuali pinjam yang hanya mengubah `status` | RLS baca `authenticated`; tulis admin; trigger batasi perubahan non-admin hanya kolom `status` |
| `loans`/`room_loans`: buat hanya bila `userId = uid` dan `status=dipinjam`; update user hanya transisi `dipinjam→menunggu_verifikasi` (+`tglKembali`); verifikasi/tolak/hapus hanya admin | RLS `INSERT` dengan cek `user_id = auth.uid()`; transisi status dijaga **trigger BEFORE UPDATE** (lebih presisi daripada RLS saja); verifikasi/tolak/hapus = policy admin |
| `notifications`: baca admin / pemilik; buat khusus admin; pemilik hanya boleh mengubah `read`; hapus admin | RLS langsung sesuai (policy per operasi); kolom `read` dijaga trigger bila perlu |

Inti yang harus ditulis tangan: **±8 policy RLS + 4 trigger** (proteksi `is_locked`/`auto_locked`,
batasan ubah status item, transisi status pinjaman, sinkron `usernames`).

---

## 4. Keputusan desain penting

### 4.1 ID & migrasi user (titik paling rumit)

UID Firebase (28 karakter alfanumerik) **bukan UUID**, sedangkan `auth.users.id` Supabase adalah UUID.
Dua pilihan:

- **(Dipilih) Remap:** buat user auth baru di Supabase (UUID baru), bangun tabel pemetaan
  `uid_lama → uid_baru`, lalu perbarui semua `userId` di `loans`, `room_loans`, `notifications`, `users.id`, `usernames.uid`.
- Password lama **tidak bisa ikut dimigrasikan** (hash beda sistem). Semua user harus reset password.
  Akun kelas ber-email dummy `@siswa.mesinbook.app` tidak bisa menerima email reset → admin membuatkan
  password baru untuk akun-akun itu (persis seperti alur impor sekarang) dan membagikannya ulang.

### 4.2 Pembuatan user oleh admin (pengganti trik auth sekunder)

Firebase sekarang memakai app sekunder agar sesi admin tidak terganggu. Di Supabase padanannya:
instans client kedua dengan `persistSession: false`, lalu `signUp` di instans itu.
Syarat: matikan **"Confirm email"** di setting Authentication project, kalau tidak, user hasil
`signUp` tidak langsung jadi dan akun kelas (email dummy) tidak akan pernah aktif.
Trade-off: gerbang "email admin wajib terverifikasi" (`fbUser.emailVerified`) hilang —
diganti cukup `role='admin'` pada profil. Untuk lingkungan sekolah ini dapat diterima;
bila mau ketat, admin pertama dikonfirmasi manual dari dashboard Supabase.

### 4.3 Transaksi → RPC Postgres

7 titik `runTransaction` + 5 titik `writeBatch` dipetakan menjadi fungsi SQL (PL/pgSQL)
yang dipanggil via `supabase.rpc(...)`. Di dalam fungsi: `SELECT ... FOR UPDATE` pada baris item,
validasi status, update item, insert/update pinjaman — atomik seperti transaksi Firestore sekarang
(bahkan lebih kuat: tidak ada retry diam-diam).

Fungsi RPC yang dibutuhkan:

1. `borrow_items(p_items jsonb, p_borrower jsonb, p_tgl_pinjam text)` — pinjam multi-item (§2.3 #1)
2. `submit_return(p_loan_ids text[], p_jam_kembali text, p_jenis text[])` — pengajuan pengembalian (#2)
3. `verify_return(...)` / `reject_return(...)` — dari batch sekarang
4. `return_package_admin(...)` — kembalikan langsung oleh admin (#4/#5)
5. `save_item_edit(...)` — ganti/tambah item dalam paket (#6)
6. `edit_mata_kuliah(p_loan_ids text[], p_mata_kuliah text)` (#7)
7. `delete_transactions(...)` + `repair_statuses(p_jenis)` — batch lama

CRUD biasa (tambah/edit/hapus proyektor & ruangan, notifikasi, profil) cukup lewat PostgREST
(`.from().insert/update/delete`) karena sudah satu baris; yang multi-baris tetap lewat RPC.

### 4.4 Realtime

6 subscription `onSnapshot` → `supabase.channel().on('postgres_changes', …)` per tabel,
dengan filter `user_id=eq.<uid>` khusus subscription notifikasi user biasa.
Nama tabel & skema event berbeda, tapi pola `state = …; renderAll()` tetap sama.

### 4.5 Lapisan adapter (menghemat perubahan UI)

Data di dalam aplikasi memakai bentuk objek lama (`projectorId`, `borrowerNama`, `tglPinjam`, …).
Rencana: fungsi pemetaan **satu tempat** `mapLoanRow(row)`, `mapProjectorRow(row)`, dst.
yang mengubah baris Postgres (`snake_case`) menjadi objek lama. Dengan begitu ±seluruh kode
render/filter/laporan tidak disentuh. Estimasi UI yang berubah hanya import SDK + config.

### 4.6 FormSubmit & hal non-Firebase

`notifyReturnEmail` (fetch ke FormSubmit) dipertahankan apa adanya.
`firebase-config.js` diganti `supabase-config.js` berisi `url` + `anonKey` (anon key memang
publik; keamanan ditegakkan RLS — sama seperti model sekarang).

---

## 5. Peta perubahan per berkas

| Berkas | Perubahan |
|---|---|
| `index.html` | Ganti import CDN Firebase → `@supabase/supabase-js` (ESM). Ganti ±83 titik pemanggilan di §2 dengan pemetaan §2–§4.3 (atau perkenalkan data-layer tipis dulu, lihat Fase 0). HTML/CSS **tidak berubah** kecuali teks config |
| `firebase-config.js` | Diganti `supabase-config.js` (`SUPABASE_URL`, `SUPABASE_ANON_KEY`) |
| `firestore.rules` | Diganti SQL: skema tabel + RLS + trigger + fungsi RPC (§3, §4.3) |
| `README-WEB.md` | Bab setup diganti langkah Supabase |
| Folder publish | Isi sama; zip dibangun ulang seperti biasa |

Tidak ada perubahan pada: tata letak, menu, filter, laporan/csv/print, merged view,
auto-lock client logic (throttle dipertahankan), preview (sudah dihapus).

---

## 6. Fase & estimasi (1 developer, termasuk tes)

| Fase | Isi | Estimasi |
|---|---|---|
| 0 | Refactor data-layer di Firebase: kumpulkan semua panggilan §2 ke fungsi-fungsi kecil (`listX`, `createLoanItem`, …) tanpa mengubah perilaku; tes regresi | 1 hari |
| 1 | Buat project Supabase: skema 7 tabel, RLS, 4 trigger, tabel `usernames` | 1–2 hari |
| 2 | Auth: login username (lookup), sesi/boot, logout, reset password, ganti password, buat user via client kedua, kebijakan email-confirm | 1 hari |
| 3 | Realtime 6 channel + CRUD proyektor/ruangan/notifikasi/profil | 2 hari |
| 4 | RPC transaksi: pinjam multi-item, submit/verify/reject return, return admin, edit aset, edit mata kuliah, hapus transaksi, repair status | 2 hari |
| 5 | Pengguna: CRUD + kunci manual/otomatis, impor Excel, seed unit contoh | 1–2 hari |
| 6 | Migrasi data: ekspor Firestore → transform → impor Supabase + remap UID (§4.1), siapkan password reset massal | 1 hari |
| 7 | QA paritas (checklist §7), cutover Vercel, freeze data sesaat, rollback plan | 1–2 hari |
| **Total** | | **±10–13 hari kerja** |

Sebagian besar waktu ada di Fase 3–4. Fase 0 boleh dilewati bila mau cepat, tetapi
menaikkan risiko regresi karena panggilan tersebar di ±83 titik.

---

## 7. Checklist tes paritas (sebelum cutover)

- [ ] Login username/password (user & admin), salah password, reset password by email
- [ ] Pinjam 1 LCD, 1 Ruangan, dan campuran multi-item; item dipinjam orang lain ditolak
- [ ] User terkunci (manual & otomatis >24 jam) tidak bisa meminjam; admin membuka kunci di Pengguna
- [ ] Submit pengembalian → Menunggu Verifikasi; admin Verifikasi (item kembali Tersedia) & Tolak
- [ ] Return langsung oleh admin dari Transaksi (satu tombol untuk seluruh paket)
- [ ] Edit Aset: ganti item, tambah >1 LCD, tambah >1 Ruangan, hapus item
- [ ] Edit Mata Kuliah/Kegiatan pada paket (admin)
- [ ] Pengingat admin → banner muncul ke peminjam yang tepat; tandai dibaca
- [ ] Dashboard, Transaksi (filter status/tanggal/kelas/jenis), Pengembalian (filter tanggal, default hari ini), Laporan + CSV + cetak/PDF sama seperti sekarang
- [ ] Impor akun Excel (baru & timpa), hapus pengguna, akun saya ganti profil/password
- [ ] Perbaiki status (repair) proyektor & ruangan

---

## 8. Risiko & hal yang harus diputuskan bro

1. **Password semua akun harus di-reset/dibuat ulang** (§4.1) — ini konsekuensi migrasi yang
   paling terasa operasionalnya. Akun kelas akan menerima password baru dari admin.
2. **Email confirmation dimatikan** (§4.2) — konsekuensi: gerbang verifikasi email admin hilang.
3. **Project Supabase free pause setelah ±1 minggu idle** — untuk pemakaian sekolah harian
   biasanya tidak terpicu; bisa dicegah dengan ping berkala (cron sederhana) bila perlu.
4. **Data `tglPinjam` teks lokal** — dipertahankan sebagai teks pada migrasi pertama agar
   tampilan tidak bergeser; konversi timezone bisa jadi pekerjaan lanjutan terpisah.
5. Selama migrasi, **versi Firebase tetap live**; cutover hanya saat checklist §7 hijau.
   Rollback = deploy ulang zip Firebase terakhir (data Firebase tidak disentuh selama migrasi).

## 9. Alternatif bila tidak jadi migrasi

Upgrade **Blaze + budget alert** tetap jalan tanpa perubahan kode sedikit pun,
dengan throttle yang sudah dipasang hari ini. Dokumen ini tetap bisa dipakai kapan pun
bro memutuskan pindah (mis. saat kuota/kebutuhan berubah).
