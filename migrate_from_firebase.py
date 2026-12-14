import io, json, glob, os, re, sys, csv, secrets, string, uuid, urllib.request, urllib.error

BASE = os.path.dirname(os.path.abspath(__file__))
CONFIG = os.path.join(BASE, "supabase", "..", "supabase-config.js")
CONFIG = os.path.normpath(CONFIG)

def load_config():
    txt = io.open(CONFIG, encoding="utf-8").read()
    url = re.search(r"url:\s*'([^']+)'", txt).group(1)
    return url

def load_service_key():
    env = os.environ.get("SUPABASE_SERVICE_ROLE_KEY")
    if env:
        return env.strip()
    kf = os.path.join(BASE, "service-key.txt")
    if os.path.exists(kf):
        return io.open(kf, encoding="utf-8").read().strip()
    return None

def http_json(method, url, key, body=None, extra_headers=None):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("apikey", key)
    req.add_header("Authorization", "Bearer " + key)
    req.add_header("Content-Type", "application/json")
    if extra_headers:
        for k, v in extra_headers.items():
            req.add_header(k, v)
    try:
        with urllib.request.urlopen(req) as resp:
            raw = resp.read().decode("utf-8")
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8", "replace")
        try:
            parsed = json.loads(raw)
        except Exception:
            parsed = {"message": raw}
        raise RuntimeError(f"{method} {url} -> HTTP {e.code}: {parsed}") from None

def gen_password():
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(12))

def norm_status(v):
    return str(v or "").strip().lower()

def main():
    dry = "--dry-run" in sys.argv
    export_path = None
    for a in sys.argv[1:]:
        if a.startswith("--export="):
            export_path = a.split("=", 1)[1]
    if not export_path:
        cands = sorted(glob.glob(os.path.expanduser(r"~\Downloads\mesinbook-export*.json")), key=os.path.getmtime, reverse=True)
        if not cands:
            print("File export tidak ditemukan di Downloads. Pakai --export=<path>.")
            return 1
        export_path = cands[0]
    print("Export:", export_path)
    d = json.load(io.open(export_path, encoding="utf-8"))
    users = d.get("users") or []
    projectors = d.get("projectors") or []
    rooms = d.get("rooms") or []
    loans = d.get("loans") or []
    room_loans = d.get("room_loans") or []
    notifs = d.get("notifications") or []

    url = load_config().rstrip("/")
    print("Supabase URL:", url)
    service_key = None if dry else load_service_key()
    if not dry and not service_key:
        print("service_role key tidak ditemukan. Isi env SUPABASE_SERVICE_ROLE_KEY atau file service-key.txt di folder ini.")
        return 1

    # --- Fase A: buat / cari user Auth, bangun mapping uid lama -> baru ---
    existing = {}
    if not dry:
        resp = http_json("GET", f"{url}/auth/v1/admin/users?per_page=1000", service_key)
        for u in resp.get("users", []):
            if u.get("email"):
                existing[u["email"].lower()] = u["id"]
        print(f"Auth user yang sudah ada di Supabase: {len(existing)}")

    mapping = {}
    creds = []
    for u in users:
        email = (u.get("email") or "").strip().lower()
        old_id = u.get("id")
        if dry:
            mapping[old_id] = f"<baru:{u.get('username')}>"
            creds.append((u.get("username"), email, "(dibuat saat run)", u.get("role")))
            continue
        if email in existing:
            new_id = existing[email]
            # reset password agar kredensial hasil migrasi selalu diketahui & tersimpan di CSV
            pwd = gen_password()
            http_json("PUT", f"{url}/auth/v1/admin/users/{new_id}", service_key, {"password": pwd, "email_confirm": True})
        else:
            pwd = gen_password()
            created = http_json("POST", f"{url}/auth/v1/admin/users", service_key, {
                "email": email,
                "password": pwd,
                "email_confirm": True,
                "user_metadata": {"username": u.get("username") or "", "nama": u.get("nama") or ""}
            })
            new_id = created["id"]
            existing[email] = new_id
        mapping[old_id] = new_id
        creds.append((u.get("username"), email, pwd, u.get("role")))
        print(f"user @{u.get('username')}: {old_id} -> {new_id}")

    # --- Fase B: siapkan baris-baris tabel ---
    profile_rows = [{
        "id": mapping[u["id"]],
        "nama": u.get("nama") or "",
        "username": u.get("username") or "",
        "email": (u.get("email") or "").strip().lower(),
        "tipe": u.get("tipe") or "mahasiswa",
        "nim": u.get("nim") or "",
        "kelas": u.get("kelas") or "",
        "nip": u.get("nip") or "",
        "role": u.get("role") or "user",
        "is_locked": u.get("isLocked") is True,
        "auto_locked": u.get("autoLocked") is True,
        "created_at": u.get("createdAt") or ""
    } for u in users]

    projector_rows = [{
        "id": p["id"], "kode": p.get("kode") or "", "nama": p.get("nama") or "",
        "status": norm_status(p.get("status")) or "tersedia", "created_at": p.get("createdAt") or ""
    } for p in projectors]

    room_rows = [{
        "id": r["id"], "kode": r.get("kode") or "", "nama": r.get("nama") or "",
        "kapasitas": r.get("kapasitas") if isinstance(r.get("kapasitas"), int) else None,
        "status": norm_status(r.get("status")) or "tersedia", "created_at": r.get("createdAt") or ""
    } for r in rooms]

    def loan_row(x, item_field, fk_col):
        return {
            "id": x["id"], fk_col: x.get(item_field),
            "user_id": mapping.get(x.get("userId")),
            "borrower_nama": x.get("borrowerNama") or "",
            "borrower_tipe": x.get("borrowerTipe") or "mahasiswa",
            "borrower_nim": x.get("borrowerNim") or "",
            "borrower_nip": x.get("borrowerNip") or "",
            "borrower_kelas": x.get("borrowerKelas") or "",
            "mata_kuliah": x.get("mataKuliah") or "",
            "tgl_pinjam": x.get("tglPinjam") or "",
            "tgl_kembali": x.get("tglKembali"),
            "status": x.get("status") or "dipinjam"
        }

    loan_rows = [loan_row(x, "projectorId", "projector_id") for x in loans]
    room_loan_rows = [loan_row(x, "roomId", "room_id") for x in room_loans]

    notif_rows = [{
        "id": str(uuid.uuid4()),
        "user_id": mapping.get(x.get("userId")),
        "borrower_nama": x.get("borrowerNama") or "",
        "borrower_nim": x.get("borrowerNim") or "",
        "borrower_kelas": x.get("borrowerKelas") or "",
        "mata_kuliah": x.get("mataKuliah") or "",
        "paket_key": x.get("paketKey") or "",
        "items": x.get("items") or "",
        "message": x.get("message") or "",
        "created_at": x.get("createdAt") or "",
        "read": x.get("read") is True,
        "created_by": mapping.get(x.get("createdBy"))
    } for x in notifs]

    print("\nRencana insert:")
    for name, rows in [("users", profile_rows), ("projectors", projector_rows), ("rooms", room_rows),
                       ("loans", loan_rows), ("room_loans", room_loan_rows), ("notifications", notif_rows)]:
        print(f"  {name}: {len(rows)} baris")
    orphans = sum(1 for r in loan_rows + room_loan_rows if not r["user_id"])
    print("pinjaman tanpa pemetaan user:", orphans)

    if dry:
        print("\nDRY-RUN selesai — tidak ada panggilan API tulis.")
        return 0

    # --- Fase C: insert via PostgREST (service_role bypass RLS) ---
    def insert_all(table, rows):
        if not rows:
            return
        for i in range(0, len(rows), 200):
            chunk = rows[i:i+200]
            http_json("POST", f"{url}/rest/v1/{table}?on_conflict=id", service_key, chunk,
                      {"Prefer": "return=minimal,resolution=merge-duplicates"})
            print(f"  {table}: {min(i+200, len(rows))}/{len(rows)}")

    print("\nInsert users (trigger usernames akan terisi otomatis)...")
    insert_all("users", profile_rows)
    print("Insert projectors..."); insert_all("projectors", projector_rows)
    print("Insert rooms..."); insert_all("rooms", room_rows)
    print("Insert loans..."); insert_all("loans", loan_rows)
    print("Insert room_loans..."); insert_all("room_loans", room_loan_rows)
    print("Insert notifications...")
    try:
        http_json("DELETE", f"{url}/rest/v1/notifications?id=not.is.null", service_key)
    except Exception as e:
        print("  (bersihkan notifikasi lama dilewati:", e, ")")
    insert_all("notifications", notif_rows)

    # --- Fase D: keluaran lokal (PRIVATE) ---
    cred_path = os.path.join(BASE, "akun-supabase-baru.csv")
    with io.open(cred_path, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.writer(f)
        w.writerow(["username", "email", "password_baru", "peran"])
        w.writerows(creds)
    map_path = os.path.join(BASE, "uid-mapping.json")
    io.open(map_path, "w", encoding="utf-8").write(json.dumps(mapping, indent=2))
    print(f"\nSELESAI. Kredensial baru: {cred_path}")
    print(f"Mapping UID: {map_path}")
    print("Peringatan: kedua file di atas berisi data sensitif. Jangan di-upload/di-zip.")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
