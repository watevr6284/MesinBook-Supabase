import io, json, glob, os, re, sys, csv, urllib.parse
import importlib.util

BASE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("mig", os.path.join(BASE, "migrate_from_firebase.py"))
mig = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mig)

def candidates_from_file(path):
    txt = io.open(path, encoding="utf-8", errors="replace").read()
    toks = [t.strip() for t in re.split(r"\s+", txt) if t.strip()]
    # kandidat: token terakhir dulu (biasanya password-nya), lalu keseluruhan teks bersih
    out = []
    if toks:
        out.append(toks[-1])
    cleaned = txt.strip()
    if cleaned and cleaned not in out:
        out.append(cleaned)
    return out

def main():
    import psycopg2
    from psycopg2.extras import execute_values

    cands = sorted(glob.glob(os.path.expanduser(r"~\Downloads\mesinbook-export*.json")), key=os.path.getmtime, reverse=True)
    if not cands:
        print("File export tidak ditemukan.")
        return 1
    d = json.load(io.open(cands[0], encoding="utf-8"))
    users = d.get("users") or []
    url = mig.load_config().rstrip("/")
    ref = urllib.parse.urlparse(url).hostname.split(".")[0]
    host = f"db.{ref}.supabase.co"
    service_key = mig.load_service_key()
    if not service_key:
        print("service_role key tidak ditemukan (service-key.txt).")
        return 1

    # --- 1) Auth: pakai user yang sudah ada, reset password agar kredensial diketahui ---
    resp = mig.http_json("GET", f"{url}/auth/v1/admin/users?per_page=1000", service_key)
    existing = {u["email"].lower(): u["id"] for u in resp.get("users", []) if u.get("email")}
    print(f"Auth user existing: {len(existing)}")

    mapping = {}
    creds = []
    for u in users:
        email = (u.get("email") or "").strip().lower()
        pwd = mig.gen_password()
        if email in existing:
            new_id = existing[email]
            mig.http_json("PUT", f"{url}/auth/v1/admin/users/{new_id}", service_key, {"password": pwd, "email_confirm": True})
            status = "password direset"
        else:
            created = mig.http_json("POST", f"{url}/auth/v1/admin/users", service_key, {
                "email": email, "password": pwd, "email_confirm": True,
                "user_metadata": {"username": u.get("username") or "", "nama": u.get("nama") or ""}
            })
            new_id = created["id"]
            existing[email] = new_id
            status = "dibuat baru"
        mapping[u["id"]] = new_id
        creds.append((u.get("username"), email, pwd, u.get("role")))
        print(f"@{u.get('username')}: {status}")

    # simpan kredensial DULU (aman bila proses berikutnya gagal)
    cred_path = os.path.join(BASE, "akun-supabase-baru.csv")
    with io.open(cred_path, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.writer(f)
        w.writerow(["username", "email", "password_baru", "peran"])
        w.writerows(creds)
    io.open(os.path.join(BASE, "uid-mapping.json"), "w", encoding="utf-8").write(json.dumps(mapping, indent=2))
    print("Kredensial tersimpan:", cred_path)

    # --- 2) Koneksi Postgres langsung ---
    pw_candidates = candidates_from_file(r"C:\Users\POLTEKBA-PC57\AppData\Local\Temp\opencode\db-password-backup.txt")
    conn = None
    conn_hosts = [("aws-0-ap-south-1.pooler.supabase.com", 6543),
                  ("aws-0-ap-southeast-1.pooler.supabase.com", 6543),
                  ("aws-1-ap-southeast-1.pooler.supabase.com", 6543),
                  (host, 5432)]
    for hh, pp in conn_hosts:
        for i, pw in enumerate(pw_candidates):
            try:
                conn = psycopg2.connect(host=hh, port=pp, dbname="postgres",
                                        user=f"postgres.{ref}", password=pw, sslmode="require",
                                        connect_timeout=20)
                print(f"Koneksi Postgres OK via {hh}:{pp} (kandidat password #{i+1})")
                break
            except Exception as e:
                print(f"{hh}:{pp} kandidat #{i+1} gagal: {type(e).__name__}: {str(e)[:140]}")
        if conn is not None:
            break
    if conn is None:
        print("Semua kandidat koneksi ditolak.")
        return 1

    cur = conn.cursor()

    def upsert(table, cols, rows):
        if not rows:
            return
        collist = ",".join(cols)
        update_part = ",".join(f"{c}=EXCLUDED.{c}" for c in cols if c != "id")
        sql = f"INSERT INTO public.{table} ({collist}) VALUES %s ON CONFLICT (id) DO UPDATE SET {update_part}"
        vals = [tuple(r[c] for c in cols) for r in rows]
        execute_values(cur, sql, vals, page_size=200)
        print(f"  {table}: {len(rows)} baris")

    profile_rows = [{
        "id": mapping[u["id"]], "nama": u.get("nama") or "", "username": u.get("username") or "",
        "email": (u.get("email") or "").strip().lower(), "tipe": u.get("tipe") or "mahasiswa",
        "nim": u.get("nim") or "", "kelas": u.get("kelas") or "", "nip": u.get("nip") or "",
        "role": u.get("role") or "user", "is_locked": u.get("isLocked") is True,
        "auto_locked": u.get("autoLocked") is True, "created_at": u.get("createdAt") or ""
    } for u in users]
    upsert("users", list(profile_rows[0].keys()), profile_rows)

    projector_rows = [{"id": p["id"], "kode": p.get("kode") or "", "nama": p.get("nama") or "",
                       "status": mig.norm_status(p.get("status")) or "tersedia", "created_at": p.get("createdAt") or ""}
                      for p in (d.get("projectors") or [])]
    upsert("projectors", list(projector_rows[0].keys()) if projector_rows else ["id"], projector_rows)

    room_rows = [{"id": r["id"], "kode": r.get("kode") or "", "nama": r.get("nama") or "",
                  "kapasitas": r.get("kapasitas") if isinstance(r.get("kapasitas"), int) else None,
                  "status": mig.norm_status(r.get("status")) or "tersedia", "created_at": r.get("createdAt") or ""}
                 for r in (d.get("rooms") or [])]
    upsert("rooms", list(room_rows[0].keys()) if room_rows else ["id"], room_rows)

    def loan_row(x, item_field, fk_col):
        return {"id": x["id"], fk_col: x.get(item_field), "user_id": mapping.get(x.get("userId")),
                "borrower_nama": x.get("borrowerNama") or "", "borrower_tipe": x.get("borrowerTipe") or "mahasiswa",
                "borrower_nim": x.get("borrowerNim") or "", "borrower_nip": x.get("borrowerNip") or "",
                "borrower_kelas": x.get("borrowerKelas") or "", "mata_kuliah": x.get("mataKuliah") or "",
                "tgl_pinjam": x.get("tglPinjam") or "", "tgl_kembali": x.get("tglKembali"),
                "status": x.get("status") or "dipinjam"}

    loan_rows = [loan_row(x, "projectorId", "projector_id") for x in (d.get("loans") or [])]
    room_loan_rows = [loan_row(x, "roomId", "room_id") for x in (d.get("room_loans") or [])]
    if loan_rows:
        upsert("loans", list(loan_rows[0].keys()), loan_rows)
    if room_loan_rows:
        upsert("room_loans", list(room_loan_rows[0].keys()), room_loan_rows)

    cur.execute("DELETE FROM public.notifications")
    notifs = d.get("notifications") or []
    if notifs:
        nrows = [{"id": str(__import__("uuid").uuid4()), "user_id": mapping.get(x.get("userId")),
                  "borrower_nama": x.get("borrowerNama") or "", "borrower_nim": x.get("borrowerNim") or "",
                  "borrower_kelas": x.get("borrowerKelas") or "", "mata_kuliah": x.get("mataKuliah") or "",
                  "paket_key": x.get("paketKey") or "", "items": x.get("items") or "",
                  "message": x.get("message") or "", "created_at": x.get("createdAt") or "",
                  "read": x.get("read") is True, "created_by": mapping.get(x.get("createdBy"))} for x in notifs]
        cols = list(nrows[0].keys())
        execute_values(cur, f"INSERT INTO public.notifications ({','.join(cols)}) VALUES %s", [tuple(r[c] for c in cols) for r in nrows], page_size=200)
        print(f"  notifications: {len(nrows)} baris")

    conn.commit()

    print("\nVerifikasi hitungan di database:")
    for t in ["users", "usernames", "projectors", "rooms", "loans", "room_loans", "notifications"]:
        cur.execute(f"SELECT count(*) FROM public.{t}")
        print(f"  {t}: {cur.fetchone()[0]}")
    cur.execute("SELECT count(*) FROM public.users WHERE role='admin'")
    print("  admin users:", cur.fetchone()[0])
    conn.close()
    print("\nMIGRASI DATABASE SELESAI.")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
