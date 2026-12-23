-- =====================================================================
-- MESINBOOK — Skema Supabase (Fase 1 migrasi dari Firestore)
-- Cara pakai: buat project di https://supabase.com, lalu tempel SELURUH
-- isi file ini di SQL Editor project tersebut, lalu klik Run.
-- Skema ini mencerminkan 7 koleksi Firestore saat ini:
--   projectors, rooms, loans, room_loans, users, usernames, notifications
-- ID dokumen lama (text) dipertahankan apa adanya.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) TABEL
-- ---------------------------------------------------------------------
create table if not exists public.users (
  id          uuid primary key references auth.users (id) on delete cascade,
  nama        text not null default '',
  username    text not null unique,
  email       text not null unique,
  tipe        text not null default 'mahasiswa' check (tipe in ('mahasiswa','pegawai')),
  nim         text not null default '',
  kelas       text not null default '',
  nip         text not null default '',
  role        text not null default 'user' check (role in ('admin','user')),
  is_locked   boolean not null default false,
  auto_locked boolean not null default false,
  created_at  text not null default ''
);

create table if not exists public.usernames (
  username text primary key,
  uid      uuid not null references public.users (id) on delete cascade,
  email    text not null
);

create table if not exists public.projectors (
  id         text primary key,
  kode       text not null default '',
  nama       text not null default '',
  status     text not null default 'tersedia',
  created_at text not null default ''
);

create table if not exists public.rooms (
  id         text primary key,
  kode       text not null default '',
  nama       text not null default '',
  kapasitas  integer,
  status     text not null default 'tersedia',
  created_at text not null default ''
);

create table if not exists public.loans (
  id             text primary key,
  projector_id   text references public.projectors (id),
  user_id        uuid references public.users (id),
  borrower_nama  text not null default '',
  borrower_tipe  text not null default 'mahasiswa',
  borrower_nim   text not null default '',
  borrower_nip   text not null default '',
  borrower_kelas text not null default '',
  mata_kuliah    text not null default '',
  tgl_pinjam     text not null default '',
  tgl_kembali    text,
  status         text not null default 'dipinjam'
);

create table if not exists public.room_loans (
  id             text primary key,
  room_id        text references public.rooms (id),
  user_id        uuid references public.users (id),
  borrower_nama  text not null default '',
  borrower_tipe  text not null default 'mahasiswa',
  borrower_nim   text not null default '',
  borrower_nip   text not null default '',
  borrower_kelas text not null default '',
  mata_kuliah    text not null default '',
  tgl_pinjam     text not null default '',
  tgl_kembali    text,
  status         text not null default 'dipinjam'
);

create table if not exists public.notifications (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid references public.users (id) on delete cascade,
  borrower_nama  text not null default '',
  borrower_nim   text not null default '',
  borrower_kelas text not null default '',
  mata_kuliah    text not null default '',
  paket_key      text not null default '',
  title          text not null default '',
  type           text not null default 'pengingat_kembali',
  items          text not null default '',
  message        text not null default '',
  created_at     text not null default '',
  "read"         boolean not null default false,
  created_by     uuid,
  sender_name    text not null default '',
  sender_username text not null default ''
);

create index if not exists loans_user_status_idx       on public.loans (user_id, status);
create index if not exists loans_projector_idx         on public.loans (projector_id);
create index if not exists room_loans_user_status_idx  on public.room_loans (user_id, status);
create index if not exists room_loans_room_idx         on public.room_loans (room_id);
create index if not exists notifications_user_read_idx on public.notifications (user_id, "read");

-- ---------------------------------------------------------------------
-- 2) HELPER is_admin() — dipakai semua policy & trigger
-- ---------------------------------------------------------------------
create or replace function public.is_admin()
returns boolean
language sql
security definer
set search_path = public
as $$ select exists (select 1 from public.users u where u.id = auth.uid() and u.role = 'admin') $$;

-- ---------------------------------------------------------------------
-- 3) RLS (pengganti firestore.rules)
-- ---------------------------------------------------------------------
alter table public.users        enable row level security;
alter table public.usernames    enable row level security;
alter table public.projectors   enable row level security;
alter table public.rooms        enable row level security;
alter table public.loans        enable row level security;
alter table public.room_loans   enable row level security;
alter table public.notifications enable row level security;

-- users: admin semua; diri sendiri baca & update profilnya
drop policy if exists users_select on public.users;
create policy users_select on public.users for select to authenticated
  using (public.is_admin() or id = auth.uid());
drop policy if exists users_insert on public.users;
create policy users_insert on public.users for insert to authenticated
  with check (public.is_admin());
drop policy if exists users_update on public.users;
create policy users_update on public.users for update to authenticated
  using (public.is_admin() or id = auth.uid())
  with check (public.is_admin() or id = auth.uid());
drop policy if exists users_delete on public.users;
create policy users_delete on public.users for delete to authenticated
  using (public.is_admin());

-- usernames: lookup login bersifat publik (anon boleh baca), tulis hanya admin
drop policy if exists usernames_select on public.usernames;
create policy usernames_select on public.usernames for select to anon, authenticated
  using (true);
drop policy if exists usernames_write on public.usernames;
create policy usernames_write on public.usernames for insert to authenticated
  with check (public.is_admin());
drop policy if exists usernames_update on public.usernames;
create policy usernames_update on public.usernames for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists usernames_delete on public.usernames;
create policy usernames_delete on public.usernames for delete to authenticated
  using (public.is_admin());

-- projectors & rooms: baca untuk yang login; tulis admin (non-admin dibatasi trigger hanya kolom status)
drop policy if exists projectors_select on public.projectors;
create policy projectors_select on public.projectors for select to authenticated using (true);
drop policy if exists projectors_insert on public.projectors;
create policy projectors_insert on public.projectors for insert to authenticated with check (public.is_admin());
drop policy if exists projectors_update on public.projectors;
create policy projectors_update on public.projectors for update to authenticated using (true) with check (true);
drop policy if exists projectors_delete on public.projectors;
create policy projectors_delete on public.projectors for delete to authenticated using (public.is_admin());

drop policy if exists rooms_select on public.rooms;
create policy rooms_select on public.rooms for select to authenticated using (true);
drop policy if exists rooms_insert on public.rooms;
create policy rooms_insert on public.rooms for insert to authenticated with check (public.is_admin());
drop policy if exists rooms_update on public.rooms;
create policy rooms_update on public.rooms for update to authenticated using (true) with check (true);
drop policy if exists rooms_delete on public.rooms;
create policy rooms_delete on public.rooms for delete to authenticated using (public.is_admin());

-- loans & room_loans: buat hanya milik sendiri & status dipinjam; verifikasi/hapus hanya admin
drop policy if exists loans_select on public.loans;
create policy loans_select on public.loans for select to authenticated using (true);
drop policy if exists loans_insert on public.loans;
create policy loans_insert on public.loans for insert to authenticated
  with check (user_id = auth.uid() and status = 'dipinjam');
drop policy if exists loans_update on public.loans;
create policy loans_update on public.loans for update to authenticated
  using (public.is_admin() or user_id = auth.uid())
  with check (public.is_admin() or user_id = auth.uid());
drop policy if exists loans_delete on public.loans;
create policy loans_delete on public.loans for delete to authenticated using (public.is_admin());

drop policy if exists room_loans_select on public.room_loans;
create policy room_loans_select on public.room_loans for select to authenticated using (true);
drop policy if exists room_loans_insert on public.room_loans;
create policy room_loans_insert on public.room_loans for insert to authenticated
  with check (user_id = auth.uid() and status = 'dipinjam');
drop policy if exists room_loans_update on public.room_loans;
create policy room_loans_update on public.room_loans for update to authenticated
  using (public.is_admin() or user_id = auth.uid())
  with check (public.is_admin() or user_id = auth.uid());
drop policy if exists room_loans_delete on public.room_loans;
create policy room_loans_delete on public.room_loans for delete to authenticated using (public.is_admin());

-- notifications: baca admin/pemilik; buat khusus admin; pemilik hanya tandai dibaca (trigger)
drop policy if exists notifications_select on public.notifications;
create policy notifications_select on public.notifications for select to authenticated
  using (public.is_admin() or user_id = auth.uid());
drop policy if exists notifications_insert on public.notifications;
create policy notifications_insert on public.notifications for insert to authenticated
  with check (public.is_admin());
drop policy if exists notifications_update on public.notifications;
create policy notifications_update on public.notifications for update to authenticated
  using (public.is_admin() or user_id = auth.uid())
  with check (public.is_admin() or user_id = auth.uid());
drop policy if exists notifications_delete on public.notifications;
create policy notifications_delete on public.notifications for delete to authenticated
  using (public.is_admin());

-- ---------------------------------------------------------------------
-- 4) TRIGGER penjaga (BEFORE UPDATE)
-- ---------------------------------------------------------------------
-- 4a. Hanya admin boleh mengubah is_locked / auto_locked
create or replace function public.guard_user_lock_columns()
returns trigger language plpgsql as $$
begin
  if public.is_admin() then return new; end if;
  if new.is_locked is distinct from old.is_locked
     or new.auto_locked is distinct from old.auto_locked then
    raise exception 'Hanya admin yang bisa mengubah kunci akun';
  end if;
  return new;
end $$;
drop trigger if exists users_guard_lock on public.users;
create trigger users_guard_lock before update on public.users
  for each row execute function public.guard_user_lock_columns();

-- 4b. Non-admin hanya boleh mengubah kolom status pada projectors/rooms
create or replace function public.guard_item_status_only()
returns trigger language plpgsql as $$
begin
  if public.is_admin() then return new; end if;
  if (to_jsonb(new) - 'status') is distinct from (to_jsonb(old) - 'status') then
    raise exception 'Hanya admin yang bisa mengubah data item';
  end if;
  return new;
end $$;
drop trigger if exists projectors_guard on public.projectors;
create trigger projectors_guard before update on public.projectors
  for each row execute function public.guard_item_status_only();
drop trigger if exists rooms_guard on public.rooms;
create trigger rooms_guard before update on public.rooms
  for each row execute function public.guard_item_status_only();

-- 4c. Non-admin hanya boleh transisi dipinjam -> menunggu_verifikasi (+ tgl_kembali)
create or replace function public.guard_loan_transition()
returns trigger language plpgsql as $$
begin
  if public.is_admin() then return new; end if;
  if (to_jsonb(new) - 'status' - 'tgl_kembali') is distinct from (to_jsonb(old) - 'status' - 'tgl_kembali') then
    raise exception 'Perubahan pinjaman tidak diizinkan';
  end if;
  if not (old.status = 'dipinjam' and new.status = 'menunggu_verifikasi') then
    raise exception 'Transisi status pinjaman tidak diizinkan';
  end if;
  return new;
end $$;
drop trigger if exists loans_guard on public.loans;
create trigger loans_guard before update on public.loans
  for each row execute function public.guard_loan_transition();
drop trigger if exists room_loans_guard on public.room_loans;
create trigger room_loans_guard before update on public.room_loans
  for each row execute function public.guard_loan_transition();

-- 4d. Non-admin pada notifications hanya boleh mengubah "read"
create or replace function public.guard_notification_read_only()
returns trigger language plpgsql as $$
begin
  if public.is_admin() then return new; end if;
  if (to_jsonb(new) - 'read') is distinct from (to_jsonb(old) - 'read') then
    raise exception 'Hanya admin yang bisa mengubah notifikasi';
  end if;
  return new;
end $$;
drop trigger if exists notifications_guard on public.notifications;
create trigger notifications_guard before update on public.notifications
  for each row execute function public.guard_notification_read_only();

-- 4e. Sinkronkan tabel usernames dari users (lookup login)
create or replace function public.sync_usernames()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if TG_OP = 'DELETE' then
    delete from public.usernames where uid = old.id;
    return old;
  end if;
  if TG_OP = 'UPDATE' and old.username is distinct from new.username then
    delete from public.usernames where username = old.username and uid = old.id;
  end if;
  insert into public.usernames (username, uid, email)
  values (new.username, new.id, new.email)
  on conflict (username) do update set uid = excluded.uid, email = excluded.email;
  return new;
end $$;
drop trigger if exists users_sync_usernames on public.users;
create trigger users_sync_usernames after insert or update of username, email on public.users
  for each row execute function public.sync_usernames();

-- ---------------------------------------------------------------------
-- 5) Realtime (pengganti 6 subscription onSnapshot)
-- ---------------------------------------------------------------------
alter publication supabase_realtime add table public.projectors;
alter publication supabase_realtime add table public.rooms;
alter publication supabase_realtime add table public.loans;
alter publication supabase_realtime add table public.room_loans;
alter publication supabase_realtime add table public.users;
alter publication supabase_realtime add table public.notifications;

-- ---------------------------------------------------------------------
-- 6) RPC TRANSAKSI (pengganti runTransaction + writeBatch)
--    Semua fungsi mengunci baris (FOR UPDATE) agar atomik.
-- ---------------------------------------------------------------------

-- 6.1 Pinjam multi-item (pengganti handlePaketSubmit)
-- p_items: [{"jenis":"lcd"|"ruang","itemId":"..."}, ...]
-- p_borrower: {"borrowerNama":..,"borrowerTipe":..,"borrowerNim":..,
--              "borrowerNip":..,"borrowerKelas":..,"mataKuliah":..}
create or replace function public.borrow_items(p_items jsonb, p_borrower jsonb, p_tgl_pinjam text)
returns integer language plpgsql as $$
declare
  it jsonb;
  v_count integer := 0;
begin
  for it in select * from jsonb_array_elements(p_items) loop
    if it->>'jenis' = 'lcd' then
      perform 1 from public.projectors where id = it->>'itemId' for update;
      if not found then raise exception 'UNIT_GONE'; end if;
      update public.projectors set status = 'dipinjam'
        where id = it->>'itemId' and status = 'tersedia';
      if not found then raise exception 'UNIT_TAKEN'; end if;
      insert into public.loans (id, projector_id, user_id, borrower_nama, borrower_tipe,
        borrower_nim, borrower_nip, borrower_kelas, mata_kuliah, tgl_pinjam, tgl_kembali, status)
      values (gen_random_uuid()::text, it->>'itemId', auth.uid(),
        p_borrower->>'borrowerNama', coalesce(p_borrower->>'borrowerTipe','mahasiswa'),
        coalesce(p_borrower->>'borrowerNim',''), coalesce(p_borrower->>'borrowerNip',''),
        coalesce(p_borrower->>'borrowerKelas',''), coalesce(p_borrower->>'mataKuliah',''),
        p_tgl_pinjam, null, 'dipinjam');
    else
      perform 1 from public.rooms where id = it->>'itemId' for update;
      if not found then raise exception 'UNIT_GONE'; end if;
      update public.rooms set status = 'dipinjam'
        where id = it->>'itemId' and status = 'tersedia';
      if not found then raise exception 'UNIT_TAKEN'; end if;
      insert into public.room_loans (id, room_id, user_id, borrower_nama, borrower_tipe,
        borrower_nim, borrower_nip, borrower_kelas, mata_kuliah, tgl_pinjam, tgl_kembali, status)
      values (gen_random_uuid()::text, it->>'itemId', auth.uid(),
        p_borrower->>'borrowerNama', coalesce(p_borrower->>'borrowerTipe','mahasiswa'),
        coalesce(p_borrower->>'borrowerNim',''), coalesce(p_borrower->>'borrowerNip',''),
        coalesce(p_borrower->>'borrowerKelas',''), coalesce(p_borrower->>'mataKuliah',''),
        p_tgl_pinjam, null, 'dipinjam');
    end if;
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;

-- helper internal: kunci & ambil satu baris pinjaman berdasarkan jenis
create or replace function public.lock_loan(p_jenis text, p_id text)
returns void language plpgsql as $$
begin
  if p_jenis = 'ruang' then
    perform 1 from public.room_loans where id = p_id for update;
    if not found then raise exception 'LOAN_GONE'; end if;
  else
    perform 1 from public.loans where id = p_id for update;
    if not found then raise exception 'LOAN_GONE'; end if;
  end if;
end $$;

-- 6.2 Submit pengembalian oleh peminjam (dipinjam -> menunggu_verifikasi)
create or replace function public.submit_return(p_members jsonb, p_tgl_kembali text)
returns void language plpgsql as $$
declare m jsonb; v_status text;
begin
  for m in select * from jsonb_array_elements(p_members) loop
    perform public.lock_loan(m->>'jenis', m->>'id');
    if (m->>'jenis') = 'ruang' then
      select status into v_status from public.room_loans where id = m->>'id';
      if v_status <> 'dipinjam' then raise exception 'NOT_ACTIVE'; end if;
      update public.room_loans set status = 'menunggu_verifikasi', tgl_kembali = p_tgl_kembali where id = m->>'id';
    else
      select status into v_status from public.loans where id = m->>'id';
      if v_status <> 'dipinjam' then raise exception 'NOT_ACTIVE'; end if;
      update public.loans set status = 'menunggu_verifikasi', tgl_kembali = p_tgl_kembali where id = m->>'id';
    end if;
  end loop;
end $$;

-- 6.3 Verifikasi admin (menunggu_verifikasi -> dikembalikan, item -> tersedia)
create or replace function public.verify_return(p_members jsonb)
returns void language plpgsql as $$
declare m jsonb; v_status text; v_item text;
begin
  if not public.is_admin() then raise exception 'Hanya admin yang bisa verifikasi.'; end if;
  for m in select * from jsonb_array_elements(p_members) loop
    perform public.lock_loan(m->>'jenis', m->>'id');
    if (m->>'jenis') = 'ruang' then
      select status, room_id into v_status, v_item from public.room_loans where id = m->>'id';
      if v_status <> 'menunggu_verifikasi' then raise exception 'NOT_ACTIVE'; end if;
      update public.room_loans set status = 'dikembalikan' where id = m->>'id';
      if v_item is not null then update public.rooms set status = 'tersedia' where id = v_item; end if;
    else
      select status, projector_id into v_status, v_item from public.loans where id = m->>'id';
      if v_status <> 'menunggu_verifikasi' then raise exception 'NOT_ACTIVE'; end if;
      update public.loans set status = 'dikembalikan' where id = m->>'id';
      if v_item is not null then update public.projectors set status = 'tersedia' where id = v_item; end if;
    end if;
  end loop;
end $$;

-- 6.4 Tolak pengembalian (menunggu_verifikasi -> dipinjam)
create or replace function public.reject_return(p_members jsonb)
returns void language plpgsql as $$
declare m jsonb; v_status text;
begin
  if not public.is_admin() then raise exception 'Hanya admin yang bisa menolak.'; end if;
  for m in select * from jsonb_array_elements(p_members) loop
    perform public.lock_loan(m->>'jenis', m->>'id');
    if (m->>'jenis') = 'ruang' then
      select status into v_status from public.room_loans where id = m->>'id';
      if v_status <> 'menunggu_verifikasi' then raise exception 'NOT_ACTIVE'; end if;
      update public.room_loans set status = 'dipinjam', tgl_kembali = null where id = m->>'id';
    else
      select status into v_status from public.loans where id = m->>'id';
      if v_status <> 'menunggu_verifikasi' then raise exception 'NOT_ACTIVE'; end if;
      update public.loans set status = 'dipinjam', tgl_kembali = null where id = m->>'id';
    end if;
  end loop;
end $$;

-- 6.5 Kembalikan langsung oleh admin (dipinjam -> dikembalikan, item -> tersedia)
create or replace function public.return_package_admin(p_members jsonb, p_tgl_kembali text)
returns void language plpgsql as $$
declare m jsonb; v_status text; v_item text;
begin
  if not public.is_admin() then raise exception 'Hanya admin yang bisa mengembalikan.'; end if;
  for m in select * from jsonb_array_elements(p_members) loop
    perform public.lock_loan(m->>'jenis', m->>'id');
    if (m->>'jenis') = 'ruang' then
      select status, room_id into v_status, v_item from public.room_loans where id = m->>'id';
      if v_status <> 'dipinjam' then raise exception 'NOT_ACTIVE'; end if;
      update public.room_loans set status = 'dikembalikan', tgl_kembali = p_tgl_kembali where id = m->>'id';
      if v_item is not null then update public.rooms set status = 'tersedia' where id = v_item; end if;
    else
      select status, projector_id into v_status, v_item from public.loans where id = m->>'id';
      if v_status <> 'dipinjam' then raise exception 'NOT_ACTIVE'; end if;
      update public.loans set status = 'dikembalikan', tgl_kembali = p_tgl_kembali where id = m->>'id';
      if v_item is not null then update public.projectors set status = 'tersedia' where id = v_item; end if;
    end if;
  end loop;
end $$;

-- 6.6 Edit mata kuliah/kegiatan satu paket (admin)
create or replace function public.edit_mata_kuliah(p_members jsonb, p_mata_kuliah text)
returns void language plpgsql as $$
declare m jsonb;
begin
  if not public.is_admin() then raise exception 'Hanya admin yang bisa mengedit.'; end if;
  for m in select * from jsonb_array_elements(p_members) loop
    perform public.lock_loan(m->>'jenis', m->>'id');
    if (m->>'jenis') = 'ruang' then
      update public.room_loans set mata_kuliah = p_mata_kuliah where id = m->>'id';
    else
      update public.loans set mata_kuliah = p_mata_kuliah where id = m->>'id';
    end if;
  end loop;
end $$;

-- 6.7 Edit aset peminjaman: ganti item / tambah item (admin)
-- p_items elemen: {"jenis","itemId","loanId","oldItemId","isNew","changed","loanStatus"}
create or replace function public.save_item_edit(p_items jsonb, p_borrower jsonb, p_tgl_pinjam text)
returns void language plpgsql as $$
declare
  it jsonb;
  v_loan_status text;
begin
  if not public.is_admin() then raise exception 'Hanya admin yang bisa mengedit aset.'; end if;
  for it in select * from jsonb_array_elements(p_items) loop
    if (it->>'isNew')::boolean then
      if (it->>'jenis') = 'lcd' then
        perform 1 from public.projectors where id = it->>'itemId' for update;
        if not found then raise exception 'UNIT_GONE'; end if;
        update public.projectors set status = 'dipinjam' where id = it->>'itemId' and lower(trim(status)) = 'tersedia';
        if not found then raise exception 'UNIT_TAKEN'; end if;
        insert into public.loans (id, projector_id, user_id, borrower_nama, borrower_tipe,
          borrower_nim, borrower_nip, borrower_kelas, mata_kuliah, tgl_pinjam, tgl_kembali, status)
        values (gen_random_uuid()::text, it->>'itemId', (p_borrower->>'userId')::uuid,
          p_borrower->>'borrowerNama', coalesce(p_borrower->>'borrowerTipe','mahasiswa'),
          coalesce(p_borrower->>'borrowerNim',''), coalesce(p_borrower->>'borrowerNip',''),
          coalesce(p_borrower->>'borrowerKelas',''), coalesce(p_borrower->>'mataKuliah',''),
          p_tgl_pinjam, null, 'dipinjam');
      else
        perform 1 from public.rooms where id = it->>'itemId' for update;
        if not found then raise exception 'UNIT_GONE'; end if;
        update public.rooms set status = 'dipinjam' where id = it->>'itemId' and lower(trim(status)) = 'tersedia';
        if not found then raise exception 'UNIT_TAKEN'; end if;
        insert into public.room_loans (id, room_id, user_id, borrower_nama, borrower_tipe,
          borrower_nim, borrower_nip, borrower_kelas, mata_kuliah, tgl_pinjam, tgl_kembali, status)
        values (gen_random_uuid()::text, it->>'itemId', (p_borrower->>'userId')::uuid,
          p_borrower->>'borrowerNama', coalesce(p_borrower->>'borrowerTipe','mahasiswa'),
          coalesce(p_borrower->>'borrowerNim',''), coalesce(p_borrower->>'borrowerNip',''),
          coalesce(p_borrower->>'borrowerKelas',''), coalesce(p_borrower->>'mataKuliah',''),
          p_tgl_pinjam, null, 'dipinjam');
      end if;
    elsif (it->>'changed')::boolean then
      perform public.lock_loan(it->>'jenis', it->>'loanId');
      if (it->>'jenis') = 'lcd' then
        select status into v_loan_status from public.loans where id = it->>'loanId';
        perform 1 from public.projectors where id = it->>'itemId' for update;
        if not found then raise exception 'UNIT_GONE'; end if;
        if v_loan_status <> 'dikembalikan' then
          update public.projectors set status = 'dipinjam' where id = it->>'itemId' and lower(trim(status)) = 'tersedia';
          if not found then raise exception 'UNIT_TAKEN'; end if;
          update public.projectors set status = 'tersedia' where id = it->>'oldItemId';
        end if;
        update public.loans set projector_id = it->>'itemId' where id = it->>'loanId';
      else
        select status into v_loan_status from public.room_loans where id = it->>'loanId';
        perform 1 from public.rooms where id = it->>'itemId' for update;
        if not found then raise exception 'UNIT_GONE'; end if;
        if v_loan_status <> 'dikembalikan' then
          update public.rooms set status = 'dipinjam' where id = it->>'itemId' and lower(trim(status)) = 'tersedia';
          if not found then raise exception 'UNIT_TAKEN'; end if;
          update public.rooms set status = 'tersedia' where id = it->>'oldItemId';
        end if;
        update public.room_loans set room_id = it->>'itemId' where id = it->>'loanId';
      end if;
    end if;
  end loop;
end $$;

-- 6.8 Hapus transaksi (admin): hapus pinjaman, item -> tersedia
create or replace function public.delete_transactions(p_members jsonb)
returns void language plpgsql as $$
declare m jsonb; v_item text; v_status text;
begin
  if not public.is_admin() then raise exception 'Hanya admin yang bisa menghapus data.'; end if;
  for m in select * from jsonb_array_elements(p_members) loop
    perform public.lock_loan(m->>'jenis', m->>'id');
    if (m->>'jenis') = 'ruang' then
      select status, room_id into v_status, v_item from public.room_loans where id = m->>'id';
      delete from public.room_loans where id = m->>'id';
      if v_status = 'dipinjam' and v_item is not null then update public.rooms set status = 'tersedia' where id = v_item; end if;
    else
      select status, projector_id into v_status, v_item from public.loans where id = m->>'id';
      delete from public.loans where id = m->>'id';
      if v_status = 'dipinjam' and v_item is not null then update public.projectors set status = 'tersedia' where id = v_item; end if;
    end if;
  end loop;
end $$;

-- 6.9 Perbaiki status item yatim (admin): dipinjam tanpa pinjaman aktif -> tersedia
create or replace function public.repair_statuses(p_jenis text)
returns integer language plpgsql as $$
declare v_count integer;
begin
  if not public.is_admin() then raise exception 'Hanya admin yang bisa memperbaiki status.'; end if;
  if p_jenis = 'lcd' then
    update public.projectors p set status = 'tersedia'
      where p.status = 'dipinjam'
        and not exists (select 1 from public.loans l where l.projector_id = p.id and l.status = 'dipinjam');
  else
    update public.rooms r set status = 'tersedia'
      where r.status = 'dipinjam'
        and not exists (select 1 from public.room_loans l where l.room_id = r.id and l.status = 'dipinjam');
  end if;
  get diagnostics v_count = row_count;
  return v_count;
end $$;

-- ---------------------------------------------------------------------
-- 7) GRANT akses tabel (wajib: tabel dibuat via SQL Editor tidak
--    otomatis memberi hak ke role PostgREST)
-- ---------------------------------------------------------------------
grant usage on schema public to service_role, authenticated, anon;
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on public.usernames to anon;
alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant select, insert, update, delete on tables to authenticated;

-- View daftar admin (untuk user memilih penerima pesan ke admin)
create or replace view public.admins_public as select id, nama from public.users where role = 'admin';
grant select on public.admins_public to authenticated;

-- ---------------------------------------------------------------------
-- 8) PUSH SUBSCRIPTIONS (PWA Web Push / VAPID)
-- ---------------------------------------------------------------------
create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  user_agent text not null default '',
  created_at timestamptz not null default now()
);
alter table public.push_subscriptions enable row level security;
drop policy if exists push_select on public.push_subscriptions;
create policy push_select on public.push_subscriptions for select to authenticated using (user_id = auth.uid());
drop policy if exists push_insert on public.push_subscriptions;
create policy push_insert on public.push_subscriptions for insert to authenticated with check (user_id = auth.uid());
drop policy if exists push_update on public.push_subscriptions;
create policy push_update on public.push_subscriptions for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists push_delete on public.push_subscriptions;
create policy push_delete on public.push_subscriptions for delete to authenticated using (user_id = auth.uid());
grant select, insert, update, delete on public.push_subscriptions to authenticated;
grant all on public.push_subscriptions to service_role;
