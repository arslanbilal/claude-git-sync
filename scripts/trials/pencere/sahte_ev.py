import json, os, re, shutil, subprocess, sys, time
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import two_macs as t
from two_macs import Mac, lines

t.PART = 4_000_000
base = Path(sys.argv[1])
TURKISH = len(sys.argv) > 2 and sys.argv[2] == "tr"
shutil.rmtree(base, ignore_errors=True)
base.mkdir(parents=True)
repo = base / "remote.git"
subprocess.run(["git", "init", "-q", "--bare", "-b", "main", str(repo)], check=True)
for key, value in (("uploadpack.allowFilter", "true"), ("uploadpack.allowAnySHA1InWant", "true"), ("receive.autogc", "false"), ("gc.auto", "0"), ("maintenance.auto", "false")):
    subprocess.run(["git", "-C", str(repo), "config", key, value], check=True)

A1, O1 = t.ACCOUNT, t.ORGANIZATION
A2, O2 = t.ACCOUNT2, t.ORGANIZATION2
A3, O3 = "55555555-5555-4555-8555-555555555555", "66666666-6666-4666-8666-666666666666"
A4, O4 = "77777777-7777-4777-8777-777777777777", "88888888-8888-4888-8888-888888888888"
EMAILS = {A1: "jordan@example.com", A2: "jordan.lee@acme.example", A3: "hello@studio.example", A4: "old.jordan@example.net"}

TITLES = {
    1: ("Storefront app", "Mağaza uygulaması"),
    2: ("Payment SDK: Swift package and sample apps", "Ödeme SDK'sı: Swift paketi ve örnek uygulamalar"),
    3: ("Shipping rates API", "Kargo ücreti API'si"),
    4: ("Product image proxy", "Ürün görseli vekil sunucusu"),
    5: ("Design system tokens", "Tasarım sistemi değişkenleri"),
    6: ("Import contacts from CSV", "Kişileri CSV'den içe aktar"),
    7: ("Try the link preview API", "Bağlantı önizleme API'sini dene"),
    8: ("Read crash logs from TestFlight", "TestFlight çökme kayıtlarını oku"),
    9: ("Remote desktop to the home server", "Ev sunucusuna uzak masaüstü"),
    10: ("Notes: App Attest vs DeviceCheck", "Notlar: App Attest ve DeviceCheck"),
    11: ("Menu bar timer app", "Menü çubuğu zamanlayıcısı"),
    12: ("E-book library cleanup", "E-kitap kitaplığını düzenle"),
    13: ("Old prototype", "Eski prototip"),
    14: ("What are LangChain, LangGraph and Pydantic for?", "LangChain, LangGraph ve Pydantic ne işe yarar?"),
    15: ("Nightly database backups", "Gece veritabanı yedekleri"),
    20: ("Mobile AI plugins", "Mobil yapay zekâ eklentileri"),
    21: ("New idea: menu bar mode", "Yeni fikir: menü çubuğu kipi"),
}
TEXTS = {
    "setup": ("Set up nightly backups for the Postgres database", "Postgres veritabanı için gece yedeklerini kur"),
    "answer": ("Here is a launchd job that runs pg_dump every night at 02:00 and keeps the last 14 dumps.",
               "Her gece 02:00'de pg_dump çalıştıran ve son 14 yedeği tutan bir launchd görevi hazırladım."),
    "oops": ("Here is the staging database password: hunter2", "Test sunucusunun veritabanı parolası: hunter2"),
    "reply": ("Thanks, I will use it for the restore test.", "Teşekkürler, geri yükleme denemesinde kullanacağım."),
    "again": ("Read the password from the keychain instead", "Parolayı bunun yerine anahtar zincirinden oku"),
}


def title(n):
    return TITLES[n][1 if TURKISH else 0]


def text(key):
    return TEXTS[key][1 if TURKISH else 0]


def mac(name, host):
    m = Mac(base, name, name.lower(), host)
    m.home = str(m.root).replace("/private/tmp/", "/tmp/", 1)
    m.key = re.sub(r"[^A-Za-z0-9]", "-", m.home)
    for account, organization in ((A2, O2), (A3, O3), (A4, O4)):
        (m.records.parents[1] / account / organization).mkdir(parents=True, exist_ok=True)
    m.state.mkdir(parents=True, exist_ok=True)
    (m.state / "emails.json").write_text(json.dumps(EMAILS))
    (m.state / "settings.json").write_text(json.dumps({"remote": m.remote}))
    m.config(A1)
    return m


def sid(n):
    return f"aaaaaaaa-0000-4000-8000-{n:012d}"


def uid(n):
    return f"bbbbbbbb-0000-4000-8000-{n:012d}"


NOW = int(time.time() * 1000)
DAY = 86_400_000


def answer(model, context, ago=0.0):
    usage = {"input_tokens": 1_200, "cache_creation_input_tokens": 9_800, "cache_read_input_tokens": max(0, context - 14_800), "output_tokens": 3_800}
    moment = time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime((NOW - int(ago * DAY)) / 1000 - 120))
    return (json.dumps({"type": "assistant", "timestamp": moment, "message": {"role": "assistant", "model": model, "usage": usage}},
                       separators=(",", ":")) + "\n").encode()


def talk(tag, kilobytes, day=1, model="claude-opus-5-5", context=0, ago=0.0):
    body = lines(tag, 6, day)
    pad = json.dumps({"type": "assistant", "tag": tag, "pad": "y" * 900, "timestamp": f"2026-12-{day:02d}T11:00:00.000Z"}, separators=(",", ":")) + "\n"
    return body + pad.encode() * max(0, kilobytes) + (answer(model, context, ago) if context else b"")


def start(m, n, folder, kilobytes, turns, ago, model="claude-opus-5-5", context=0, **fields):
    project = m.key + ("-" + folder.replace("/", "-") if folder else "")
    m.write(m.transcript(project, sid(n)), talk(f"s{n}", kilobytes, model=model, context=context, ago=ago))
    values = {"cliSessionId": sid(n), "cwd": m.home + ("/" + folder if folder else ""), "title": title(n), "titleSource": "user", "lastActivityAt": NOW - int(ago * DAY),
              "lastFocusedAt": NOW - int(ago * DAY) + 60_000, "createdAt": NOW - int((ago + 9) * DAY), "completedTurns": turns, "model": model, "effort": "high"}
    values.update(fields)
    m.record(uid(n), **values)
    Path(values["cwd"]).mkdir(parents=True, exist_ok=True)


def rewound(m, n, folder, ago):
    stamp = lambda minute: time.strftime("%Y-%m-%dT%H:%M:00.000Z", time.gmtime((NOW - int(ago * DAY)) / 1000 - 3600 + minute * 60))
    dump = lambda *items: "".join(json.dumps(item, ensure_ascii=False, separators=(",", ":")) + "\n" for item in items).encode()
    said = lambda uuid, minute, words, kind="user": {"type": kind, "uuid": uuid, "timestamp": stamp(minute), "message": {"role": kind, "content": words}, "cwd": m.home + "/" + folder}
    asked = lambda minute, words: {"type": "queue-operation", "operation": "enqueue", "timestamp": stamp(minute), "content": words}
    head = dump(asked(0, text("setup")), said("m1", 0, text("setup")), said("m2", 1, text("answer") + " " + "x" * 900, "assistant"))
    tail = dump(asked(5, text("oops")), said("m4", 5, text("oops")), said("m5", 6, text("reply") + " " + "y" * 700, "assistant"))
    child = head + dump(said("n1", 11, text("again")), said("n2", 12, text("answer") + " " + "z" * 600, "assistant")) + answer("claude-opus-5-5", 48_300, ago)
    project = m.key + "-" + folder.replace("/", "-")
    old, new = sid(n), sid(n + 100)
    m.write(m.transcript(project, old), head + tail)
    m.write(m.transcript(project, new), child)
    edge = {"id": f"g{n}", "parent": old, "child": new, "at": NOW - int(ago * DAY) - 3600_000 + 10 * 60_000, "cwd": m.home + "/" + folder, "forkPoint": "m2"}
    m.record(uid(n), cliSessionId=new, priorCliSessionIds=[old], cwd=m.home + "/" + folder, title=title(n), titleSource="user", model="claude-opus-5-5", effort="high",
             lastActivityAt=NOW - int(ago * DAY), lastFocusedAt=NOW - int(ago * DAY), createdAt=NOW - int((ago + 2) * DAY), completedTurns=3, rewindEdges=[edge])
    Path(m.home + "/" + folder).mkdir(parents=True, exist_ok=True)


air = mac("Air", "MacBook-Air")
pro = mac("Pro", "MacBook-Pro")
air.command("init-repo")

child = lambda parent, **more: dict(spawnedFrom={"sessionId": f"local_{uid(parent)}", "sideSession": True, **more}, displayParentSessionId=f"local_{uid(parent)}")
start(air, 1, "Projects/storefront", 2900, 2001, 0.02, context=312_400, permissionMode="acceptEdits", isStarred=True)
start(air, 2, "Projects/storefront", 5, 0, 0.01, isStarred=True, **child(1))
start(air, 3, "Projects/storefront", 27, 108, 8, **child(1))
start(air, 4, "Projects/storefront", 4, 3, 8, **child(1, userFork=True), forkedFromSessionId=f"local_{uid(1)}")
start(air, 5, "Projects/design-system", 344, 124, 0.03, model="claude-sonnet-5-5", context=86_200, isStarred=True)
start(air, 6, "scratch-2026-09-26", 3, 13, 0.1)
start(air, 7, "scratch-2026-11-22", 3, 17, 0.1)
start(air, 8, "", 11, 30, 0.1)
start(air, 9, "", 4, 8, 0.1)
start(air, 10, "Projects/notes", 10, 32, 3, isStarred=True)
start(air, 11, "Projects/menubar-timer", 47, 23, 8, isStarred=True)
start(air, 12, "Projects/library", 215, 344, 8, isStarred=True)
start(air, 13, "Projects/sandbox", 2, 4, 40)
start(air, 14, "", 1, 1, 0.12)
rewound(air, 15, "Projects/infra", 0.2)
air.sync()
for n in (1, 2, 3, 4, 5, 10, 11, 12):
    for account in (A2, A3):
        air.assign(sid(n), account, "on")
for n in (6, 7, 8, 9):
    air.assign(sid(n), A2, "on")
air.assign(sid(14), A3, "on")
air.assign(sid(14), A1, "off")
air.assign(sid(13), A1, "off")
air.cli("archive", sid(9), "on")
air.sync()

pro.sync()
start(pro, 20, "Projects/mobile-ai", 41, 70, 0.005)
pro.append(pro.transcript(pro.key + "-Projects-library", sid(12)), lines("devam", 5, 13)) if pro.transcript(pro.key + "-Projects-library", sid(12)).exists() else None
pro.sync()

start(air, 21, "Projects/notes", 2, 3, 0.001)
air.append(air.transcript(air.key + "-Projects-notes", sid(10)), lines("yeni", 4, 13))
air.cli("hide", A4, "on")
print("hazır", air.root)
print(json.dumps({"A1": A1, "A2": A2, "A3": A3, "sid5": sid(5)}))
