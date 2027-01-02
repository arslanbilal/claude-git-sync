import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BINARY = Path(os.environ.get("CGS_BINARY") or ROOT / "build" / "dev" / "Claude Git Sync.app" / "Contents" / "MacOS" / "ClaudeGitSync")
ACCOUNT = "11111111-1111-4111-8111-111111111111"
ORGANIZATION = "22222222-2222-4222-8222-222222222222"
ACCOUNT2 = "33333333-3333-4333-8333-333333333333"
ORGANIZATION2 = "44444444-4444-4444-8444-444444444444"
S1, S2, S3, S4, S5, S6, S7, S8 = (f"aaaaaaaa-0000-4000-8000-00000000000{n}" for n in range(1, 9))
SM = "aaaaaaaa-0000-4000-8000-000000000009"
U1, U2, U6, U8 = (f"bbbbbbbb-0000-4000-8000-00000000000{n}" for n in (1, 2, 6, 8))
PART = 1000
os.environ["CGS_LANG"] = "tr"  # the checks below look for the Turkish texts
checks = 0


def check(condition, message):
    global checks
    checks += 1
    if not condition:
        raise SystemExit(f"TUTMADI: {message}")


class Mac:
    def __init__(self, base, name, user, host):
        self.root = base / name
        self.home = f"/Users/{user}"
        self.key = f"-Users-{user}"
        self.host = host
        self.remote = f"file://{base}/remote.git"
        self.projects = self.root / ".claude" / "projects"
        self.history = self.root / ".claude" / "file-history"
        self.live = self.root / ".claude" / "sessions"
        self.records = self.root / "Library" / "Application Support" / "Claude" / "claude-code-sessions" / ACCOUNT / ORGANIZATION
        self.state = self.root / ".local" / "share" / "claude-git-sync"
        self.projects.mkdir(parents=True)

    def sync(self, *extra, claude="closed", expect=0, remote=None):
        command = [str(BINARY), "--cli", "sync", "--root", str(self.root), "--home", self.home, "--remote", remote or self.remote,
                   "--host", self.host, "--part-size", str(PART), "--batch-bytes", "6000", "--claude", claude, "--json", *extra]
        done = subprocess.run(command, capture_output=True, text=True)
        if done.returncode not in (0, 1) or not done.stdout.strip():
            raise SystemExit(f"eşitleme çalışmadı ({done.returncode}): {done.stderr}\n{done.stdout}")
        report = json.loads(done.stdout)
        if expect is not None:
            check(done.returncode == expect, f"çıkış kodu {done.returncode}, beklenen {expect}: {report['problems']}")
        return report

    def command(self, name):
        done = subprocess.run([str(BINARY), "--cli", name, "--root", str(self.root), "--home", self.home, "--remote", self.remote, "--host", self.host], capture_output=True, text=True)
        check(done.returncode == 0, f"{name} çalışmadı: {done.stderr}")

    def cli(self, *arguments, claude="closed", expect=0, remote=None):
        command = [str(BINARY), "--cli", *arguments, "--root", str(self.root), "--home", self.home, "--remote", remote or self.remote, "--host", self.host, "--claude", claude]
        done = subprocess.run(command, capture_output=True, text=True)
        if expect is not None:
            check(done.returncode == expect, f"{arguments[0]} çıkış kodu {done.returncode}, beklenen {expect}: {done.stderr}{done.stdout}")
        return done.stdout

    def assign(self, session, account, state, **options):
        return self.cli("assign", session, account, state, **options)

    def rows(self):
        return {row["id"]: row for row in json.loads(self.cli("sessions", "--json"))}

    def second(self):
        return self.records.parents[1] / ACCOUNT2 / ORGANIZATION2

    def parked(self, account=ACCOUNT, organization=ORGANIZATION):
        return self.state / "removed" / account / organization

    def config(self, account):
        target = self.records.parents[2] / "config.json"
        if account is None:
            target.unlink(missing_ok=True)
        else:
            target.write_text(json.dumps({"lastKnownAccountUuid": account}))

    def rewrite(self, uuid, drop=(), **fields):
        data = self.read_record(uuid)
        data.update(fields)
        for key in drop:
            data.pop(key, None)
        self.write(self.records / f"local_{uuid}.json", json.dumps(data).encode())

    def archived(self):
        return json.loads((self.records / "archived-sessions.idx").read_text())["archived"]

    def transcript(self, key, session):
        return self.projects / key / f"{session}.jsonl"

    def write(self, path, data):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def append(self, path, data):
        with open(path, "ab") as handle:
            handle.write(data)

    def record(self, uuid, **fields):
        data = {"sessionId": f"local_{uuid}", "isArchived": False, "permissionMode": "default", "model": "m"}
        data.update(fields)
        self.write(self.records / f"local_{uuid}.json", json.dumps(data).encode())

    def read_record(self, uuid):
        return json.loads((self.records / f"local_{uuid}.json").read_text())

    def fork_records(self, session):
        found = []
        for path in self.records.glob("local_*.json"):
            data = json.loads(path.read_text())
            if data.get("forkedFromSessionId") == f"local_{session}":
                found.append(data)
        return found


def lines(tag, count, day=1):
    return "".join(
        json.dumps({"type": "user", "n": i, "tag": tag, "pad": "x" * 60, "timestamp": f"2026-12-{day:02d}T10:00:{i:02d}.000Z", "cwd": "/w"}, separators=(",", ":")) + "\n"
        for i in range(count)).encode()


def tree(base):
    out = subprocess.run(["git", "-C", str(base / "remote.git"), "ls-tree", "-r", "--name-only", "main"], capture_output=True, text=True, check=True)
    return out.stdout.splitlines()


def blob(base, path):
    out = subprocess.run(["git", "-C", str(base / "remote.git"), "cat-file", "blob", f"main:{path}"], capture_output=True, check=True)
    return out.stdout


def parts_of(base, path):
    return sorted(name for name in tree(base) if name.startswith(path + "/"))


def content(base, path):
    return b"".join(blob(base, name) for name in parts_of(base, path))


def length(name):
    return int(name.rsplit("/", 1)[1].split("-")[1])


def main():
    base = Path(sys.argv[1]).resolve()
    if base.exists() and any(base.iterdir()):
        raise SystemExit("boş bir klasör verin")
    base.mkdir(parents=True, exist_ok=True)
    subprocess.run(["git", "init", "-q", "--bare", "-b", "main", str(base / "remote.git")], check=True)
    for key, value in (("uploadpack.allowFilter", "true"), ("uploadpack.allowAnySHA1InWant", "true"), ("receive.autogc", "false"), ("gc.auto", "0"), ("maintenance.auto", "false")):
        subprocess.run(["git", "-C", str(base / "remote.git"), "config", key, value], check=True)
    a = Mac(base, "macA", "alfa", "Mac-A")
    b = Mac(base, "macB", "beta", "Mac-B")
    demo_a, demo_b = a.key + "-Projects-demo", b.key + "-Projects-demo"

    a.command("init-repo")
    check(tree(base) == [".claude-git-sync", "README.md"] and "000000-16777216-<Mac adı>" in blob(base, "README.md").decode(), f"boş depoya düzeni anlatan README ve kimlik dosyası konmalı: {tree(base)}")
    a.command("init-repo")
    count = subprocess.run(["git", "-C", str(base / "remote.git"), "rev-list", "--count", "main"], capture_output=True, text=True).stdout.strip()
    check(count == "1", f"şablon ikinci kez konmamalı: {count} commit")
    template = blob(base, "README.md")
    print("0 depo şablonu: tamam")

    first = lines("ilk", 35)
    a.write(a.transcript(demo_a, S1), first)
    a.write(a.projects / demo_a / S1 / "subagents" / "agent-x.jsonl", lines("ajan", 3))
    a.write(a.projects / demo_a / S1 / "tool-results" / "bos.txt", b"")
    a.write(a.projects / demo_a / S1 / "custom-title.json", b'{"customTitle":"ilk ad"}')
    a.write(a.projects / demo_a / "memory" / "MEMORY.md", b"gitmemeli")
    a.write(a.transcript(a.key, S2), lines("ev", 12))
    a.write(a.transcript("-Volumes-Disk-is", S3), lines("disk", 4))
    a.write(a.history / S1 / "abc@v1", b"eski hali")
    a.record(U1, cliSessionId=S1, cwd=a.home + "/Projects/demo", originCwd=a.home + "/Projects/demo", title="Demo oturumu",
             lastActivityAt=1000, completedTurns=2, remoteMcpServersConfig=[{"uuid": "gizli"}], bridgeSessionIds=["k"],
             shellFolders=[a.home + "/Projects/demo", "/tmp/x"], isStarred=True)
    a.record(U2, cliSessionId=S2, cwd=a.home, title="Ev oturumu", lastActivityAt=500, completedTurns=1, isArchived=True)

    report = a.sync()
    names = tree(base)
    check(report["uploadedFiles"] == 7 and report["recordsSent"] == 2, f"ilk yükleme sayıları: {report['uploadedFiles']} dosya, {report['recordsSent']} kayıt")
    check(report["pushes"] >= 2, "gönderim dilimlere bölünmeliydi")
    check(not any("memory" in name for name in names), "memory klasörü gitmemeli")
    check(blob(base, "README.md") == template, "şablondaki README yerinde kalmalı")
    check(all(length(name) <= PART for name in names if "/" in name), "parça boyu sınırı aşıldı")
    check(all(name.endswith("-Mac-A") for name in names if "/" in name), "parça adında ekleyen bilgisayar yazmalı")
    main_parts = parts_of(base, f"projects/_home-Projects-demo/{S1}.jsonl")
    check(len(main_parts) == -(-len(first) // PART), f"parça sayısı: {len(main_parts)}")
    check(content(base, f"projects/_home-Projects-demo/{S1}.jsonl") == first, "parçalar uç uca eklenince dosya çıkmalı")
    check(any(name.startswith(f"projects/_home/{S2}.jsonl/") for name in names), "ev klasörü _home olarak gitmeli")
    check(any(name.startswith(f"projects/-Volumes-Disk-is/{S3}.jsonl/") for name in names), "ev dışı klasör adı aynen gitmeli")
    sent = json.loads(content(base, f"desktop/{ACCOUNT}/{ORGANIZATION}/local_{U1}.json"))
    check("remoteMcpServersConfig" not in sent and "bridgeSessionIds" not in sent and "isStarred" not in sent, "hesaba özel alanlar gitmemeli")
    check(sent["cwd"] == "${HOME}/Projects/demo" and sent["shellFolders"] == ["${HOME}/Projects/demo", "/tmp/x"], "ev klasörü yer tutucuya çevrilmeli")
    print("1 ilk yükleme: tamam")

    again = a.sync()
    check(again["uploadedFiles"] == 0 and again["downloadedFiles"] == 0 and again["recordsSent"] == 0 and again["pushes"] == 0, "ikinci eşitleme boş geçmeli")
    print("2 değişiklik yokken: tamam")

    report = b.sync()
    check(report["downloadedFiles"] == 7 and report["recordsAdded"] == 2, f"ilk indirme: {report['downloadedFiles']} dosya, {report['recordsAdded']} kayıt")
    check(b.transcript(demo_b, S1).read_bytes() == first, "öteki Mac'te döküm aynı olmalı")
    check((b.projects / demo_b / S1 / "tool-results" / "bos.txt").read_bytes() == b"", "boş dosya gelmeli")
    check(b.transcript(b.key, S2).exists() and b.transcript("-Volumes-Disk-is", S3).exists(), "klasör adları bu Mac'e çevrilmeli")
    check((b.history / S1 / "abc@v1").read_bytes() == b"eski hali", "dosya geçmişi gelmeli")
    got = b.read_record(U1)
    check(got["cwd"] == "/Users/beta/Projects/demo" and got["shellFolders"][0] == "/Users/beta/Projects/demo", "kayıttaki yollar bu Mac'in ev klasörüne çevrilmeli")
    check("remoteMcpServersConfig" not in got and got["title"] == "Demo oturumu", "yeni kayıt hesaba özel alan taşımamalı")
    index = json.loads((b.records / "archived-sessions.idx").read_text())
    check(index == {"v": 1, "archived": [f"local_{U2}"]}, f"arşiv listesi: {index}")
    check(oct(b.transcript(demo_b, S1).stat().st_mode & 0o777) == "0o600", "döküm izni 600 olmalı")
    check(report["accounts"][ACCOUNT]["added"] == 2, "hesap başına ne yapıldığı yazmalı")
    print("3 öteki Mac'e ilk indirme ve yol çevirme: tamam")

    more = lines("devam", 25)
    a.append(a.transcript(demo_a, S1), more)
    before = parts_of(base, f"projects/_home-Projects-demo/{S1}.jsonl")
    report = a.sync()
    after = parts_of(base, f"projects/_home-Projects-demo/{S1}.jsonl")
    check(report["uploadedBytes"] == len(more) and report["uploadedFiles"] == 1, f"yalnız eklenen kısım gitmeli: {report['uploadedBytes']} / {len(more)}")
    check(after[:len(before)] == before and len(after) == len(before) + -(-len(more) // PART), "eski parçalar değişmemeli, yenileri sona eklenmeli")
    report = b.sync()
    check(report["downloadedBytes"] == len(more), f"yalnız yeni parçalar inmeli: {report['downloadedBytes']} / {len(more)}")
    check(report.get("lastPusher") == "Mac-A", f"GitHub'a son gönderen yazmalı: {report.get('lastPusher')}")
    check([s.get("host") for s in report["sessions"] if s["id"] == S1] == ["Mac-A"], "konuşmada en son hangi bilgisayardan devam edildiği yazmalı")
    check(b.transcript(demo_b, S1).read_bytes() == first + more, "uzayan döküm öteki Mac'te aynı olmalı")
    print("4 uzayan konuşmada yalnız fark: tamam")

    reply = lines("beta", 9)
    b.append(b.transcript(demo_b, S1), reply)
    changed = b.read_record(U1)
    changed.update(lastActivityAt=2000, completedTurns=5, title="Demo oturumu (devam)", isArchived=True)
    b.record(U1, **{k: v for k, v in changed.items() if k != "sessionId"})
    report = b.sync()
    check(report["uploadedBytes"] == len(reply) and report["recordsSent"] == 1, "öteki Mac'ten dönüş: fark ve kayıt gitmeli")
    check(report.get("lastPusher") == "Mac-B" and [s.get("host") for s in report["sessions"] if s["id"] == S1] == ["Mac-B"], "gönderen Mac kendi adını yazmalı")
    check(parts_of(base, f"projects/_home-Projects-demo/{S1}.jsonl")[-1].endswith("-Mac-B"), "yeni parçada ekleyen bilgisayarın adı olmalı")
    report = a.sync(claude="open")
    check(report["downloadedBytes"] == len(reply) and report["recordsWaiting"] == 1, f"Claude açıkken döküm iner, kayıt bekler: {report['recordsWaiting']}")
    check(a.read_record(U1)["title"] == "Demo oturumu", "Claude açıkken kayıt değişmemeli")
    report = a.sync()
    got = a.read_record(U1)
    check(report["recordsUpdated"] == 1 and got["title"] == "Demo oturumu (devam)" and got["completedTurns"] == 5, "Claude kapalıyken kayıt güncellenmeli")
    check(got["cwd"] == "/Users/alfa/Projects/demo" and got["remoteMcpServersConfig"] == [{"uuid": "gizli"}] and got["isStarred"] is True,
          "güncellenen kayıtta bu Mac'in yolları ve hesaba özel alanları kalmalı")
    check(got["isArchived"] is True and f"local_{U1}" in a.archived(), "öteki Mac'te arşivlenen oturum burada da arşivlenmeli")
    check(a.transcript(demo_a, S1).read_bytes() == first + more + reply, "ilk Mac'te döküm uzamalı")
    check(any((a.state / "snapshots").iterdir()), "kayıt değişmeden önce anlık görüntü alınmalı")
    check(a.sync()["recordsSent"] == 0 and b.sync()["recordsSent"] == 0, "kayıtlar gidip gelmemeli")
    print("5 dönüş yolu, kayıt güncelleme, Claude açıkken bekleme: tamam")

    home_a, home_b = a.transcript(a.key, S2), b.transcript(b.key, S2)
    common = home_a.read_bytes()
    newer, older = lines("alfa-yolu", 3, day=9), lines("beta-yolu", 5, day=5)
    a.append(home_a, newer)
    b.append(home_b, older)
    a.sync()
    report = b.sync()
    check(len(report["forks"]) == 1 and report["conflicts"] == [] and report["forks"][0]["keptLocal"] is False, f"çatallanma kendiliğinden çözülmeli: {report['forks']} {report['conflicts']}")
    check(home_b.read_bytes() == common + newer, "en güncel sürüm (uzaktaki) konuşmanın kendisi olmalı")
    fork = report["forks"][0]["fork"]
    check(b.transcript(b.key, fork).read_bytes() == common + older, "buradaki devam ayrı oturum olarak kalmalı")
    check(report["forks"][0]["name"] == "Ev oturumu (Mac-B çatalı)", f"çatalın adı: {report['forks'][0]['name']}")
    forked = b.fork_records(U2)
    check(len(forked) == 1 and forked[0]["cliSessionId"] == fork and forked[0]["title"] == "Ev oturumu (Mac-B çatalı)", "çatalın kaydı yazılmalı")
    check(report["uploadedBytes"] == len(older), f"çatalda yalnız farklı kısım gitmeli: {report['uploadedBytes']} / {len(older)}")
    check(content(base, f"projects/_home/{fork}.jsonl") == common + older and content(base, f"projects/_home/{S2}.jsonl") == common + newer, "GitHub'da iki sürüm de durmalı")
    report = a.sync()
    check(a.transcript(a.key, fork).read_bytes() == common + older and home_a.read_bytes() == common + newer, "öteki Mac'te de iki sürüm olmalı")
    check(len(a.fork_records(U2)) == 1 and report["forks"] == [], "çatalın kaydı öteki Mac'e de gelmeli")
    check(b.sync()["uploadedFiles"] == 0 and a.sync()["downloadedFiles"] == 0, "çatallanmadan sonra durulmalı")
    print("6 çatallanma, uzaktaki daha güncel: tamam")

    a.write(a.transcript(demo_a, S8), lines("ortak", 14))
    a.record(U8, cliSessionId=S8, cwd=a.home + "/Projects/demo", title="Plan", lastActivityAt=100, completedTurns=1)
    a.sync()
    b.sync()
    shared = a.transcript(demo_a, S8).read_bytes()
    stale, fresh = lines("alfa-eski", 4, day=3), lines("beta-yeni", 6, day=8)
    a.append(a.transcript(demo_a, S8), stale)
    b.append(b.transcript(demo_b, S8), fresh)
    a.sync()
    report = b.sync()
    check(len(report["forks"]) == 1 and report["forks"][0]["keptLocal"] is True and report["conflicts"] == [], f"buradaki daha güncelse o kalmalı: {report['forks']}")
    check(report["forks"][0]["name"] == "Plan (Mac-A çatalı)", f"çatalın adı geldiği bilgisayarı söylemeli: {report['forks'][0]['name']}")
    fork = report["forks"][0]["fork"]
    check(b.transcript(demo_b, S8).read_bytes() == shared + fresh and b.transcript(demo_b, fork).read_bytes() == shared + stale, "iki sürüm de burada olmalı")
    check(report["uploadedBytes"] == len(fresh), f"yalnız buradaki fark gitmeli: {report['uploadedBytes']} / {len(fresh)}")
    check(content(base, f"projects/_home-Projects-demo/{S8}.jsonl") == shared + fresh and content(base, f"projects/_home-Projects-demo/{fork}.jsonl") == shared + stale, "GitHub'da asıl buradaki, çatal öteki sürüm olmalı")
    report = a.sync()
    check(a.transcript(demo_a, S8).read_bytes() == shared + fresh and a.transcript(demo_a, fork).read_bytes() == shared + stale, "öteki Mac de aynı sonuca varmalı")
    trashed = list((a.state / "trash").rglob(f"{S8}.jsonl"))
    check(len(trashed) == 1 and trashed[0].read_bytes() == shared + stale, "yerine konan eski sürüm çöp klasöründe de durmalı")
    check(a.sync()["downloadedFiles"] == 0 and b.sync()["uploadedFiles"] == 0, "ikinci çatallanmadan sonra durulmalı")
    print("7 çatallanma, buradaki daha güncel: tamam")

    (a.projects / demo_a / S1 / "custom-title.json").write_bytes(b'{"customTitle":"yeni ad, daha uzun"}')
    report = a.sync()
    check(report["uploadedFiles"] == 1 and report["conflicts"] == [], "yeniden yazılan küçük dosya gitmeli")
    b.sync()
    check((b.projects / demo_b / S1 / "custom-title.json").read_bytes() == b'{"customTitle":"yeni ad, daha uzun"}', "yeniden yazılan dosya öteki Mac'te değişmeli")
    (a.projects / demo_a / S1 / "custom-title.json").write_bytes(b'{"customTitle":"alfa adi"}')
    (b.projects / demo_b / S1 / "custom-title.json").write_bytes(b'{"customTitle":"beta adi koydu"}')
    a.sync()
    report = b.sync()
    check((b.projects / demo_b / S1 / "custom-title.json").read_bytes() == b'{"customTitle":"alfa adi"}' and report["conflicts"] == [], "iki yerde değişen küçük dosyada ilk giden kalmalı")
    check(any(p.read_bytes() == b'{"customTitle":"beta adi koydu"}' for p in (b.state / "trash").rglob("custom-title.json")), "yerine konan çöp klasöründe durmalı")
    print("8 yeniden yazılan dosya: tamam")

    a.transcript("-Volumes-Disk-is", S3).unlink()
    report = a.sync()
    check(report["downloadedFiles"] == 0 and not a.transcript("-Volumes-Disk-is", S3).exists(), "burada silinen geri inmemeli")
    check(any(name.startswith(f"projects/-Volumes-Disk-is/{S3}.jsonl/") for name in tree(base)), "silme GitHub'a yansımamalı")
    b.sync()
    check(b.transcript("-Volumes-Disk-is", S3).exists(), "silme öteki Mac'e yansımamalı")
    print("9 silme eşitlenmez: tamam")

    b.live.mkdir(parents=True, exist_ok=True)
    (b.live / f"{os.getpid()}.json").write_text(json.dumps({"pid": os.getpid(), "sessionId": S1, "status": "busy"}))
    tail = lines("canli", 4)
    a.append(a.transcript(demo_a, S1), tail)
    a.sync()
    size = b.transcript(demo_b, S1).stat().st_size
    report = b.sync()
    check(report["live"] == [f"projects/_home-Projects-demo/{S1}.jsonl"] and b.transcript(demo_b, S1).stat().st_size == size, "açık oturumun dökümüne yazılmamalı")
    a.live.mkdir(parents=True, exist_ok=True)
    (a.live / f"{os.getpid()}.json").write_text(json.dumps({"pid": os.getpid(), "sessionId": S4}))
    whole, half = lines("tam", 6), b'{"type":"assistant","yarim":'
    a.write(a.transcript(demo_a, S4), whole + half)
    report = a.sync()
    check(report["uploadedBytes"] == len(whole), f"açık oturumda yarım satır gitmemeli: {report['uploadedBytes']} / {len(whole)}")
    (a.live / f"{os.getpid()}.json").unlink()
    (b.live / f"{os.getpid()}.json").unlink()
    report = a.sync()
    check(report["uploadedBytes"] == len(half), "oturum kapanınca kalan kısım gitmeli")
    report = b.sync()
    check(b.transcript(demo_b, S1).read_bytes() == a.transcript(demo_a, S1).read_bytes(), "oturum kapanınca fark inmeli")
    check(b.transcript(demo_b, S4).read_bytes() == whole + half, "yeni oturum öteki Mac'e gelmeli")
    print("10 açık oturum: tamam")

    c = Mac(base, "macC", "gama", "Mac-C")
    demo_c = c.key + "-Projects-demo"
    current = a.transcript(demo_a, S1).read_bytes()
    surplus = lines("gama-fazlasi", 21)
    c.write(c.transcript(demo_c, S1), current + surplus)
    c.write(c.transcript(c.key, S2), a.transcript(a.key, S2).read_bytes()[:1337])
    c.write(c.transcript(demo_c, S4), whole + half)
    a.write(a.transcript(demo_a, S5), lines("alfa-bes", 8, day=2))
    a.write(a.transcript(demo_a, SM), lines("alfa-dokuz", 40))
    a.sync()
    c.write(c.transcript(demo_c, SM), a.transcript(demo_a, SM).read_bytes()[:1337])
    c.write(c.transcript(demo_c, S5), lines("gama-bes", 8, day=6))
    c.write(c.transcript(demo_c, S7), lines("yalniz-gama", 2))
    c.records.mkdir(parents=True)
    (c.records / f"deleted_{U2}").write_text("1786476315070")
    (c.records / f"deleted_{S8}").write_text("50")
    before = parts_of(base, f"projects/_home-Projects-demo/{S1}.jsonl")
    report = c.sync()
    after = parts_of(base, f"projects/_home-Projects-demo/{S1}.jsonl")
    check(after[:len(before)] == before and len(after) == len(before) + -(-len(surplus) // PART), "daha yeni sürümün yalnız fazlası yeni parça olmalı")
    check(all(name.endswith("-Mac-C") for name in after[len(before):]), "fazlalığı ekleyen bilgisayar yazmalı")
    check(c.transcript(demo_c, SM).read_bytes() == a.transcript(demo_a, SM).read_bytes(), "daha eski sürüm parça ortasından tamamlanmalı")
    check(c.transcript(c.key, S2).read_bytes() == a.transcript(a.key, S2).read_bytes()[:1337], "bu Mac'te Claude'da silinmiş oturumun dökümü güncellenmemeli")
    check(len(report["forks"]) == 1 and report["conflicts"] == [] and report["forks"][0]["keptLocal"] is True, f"baştan farklı içerik de çatallanmalı: {report['forks']}")
    fork = report["forks"][0]["fork"]
    check(c.transcript(demo_c, S5).read_bytes() == lines("gama-bes", 8, day=6) and c.transcript(demo_c, fork).read_bytes() == lines("alfa-bes", 8, day=2), "güncel olan kalmalı, öteki çatal olmalı")
    check(report["matchedFiles"] >= 1 and c.transcript(demo_c, S4).read_bytes() == whole + half, "aynı dosya indirilmeden sayılmalı")
    check(report["recordsDeletedHere"] == 2 and not (c.records / f"local_{U2}.json").exists() and not (c.records / f"local_{U8}.json").exists(), "burada silinmiş oturumların kaydı geri gelmemeli")
    old_marker = f"desktop/{ACCOUNT}/{ORGANIZATION}/removed_{U2}.json"
    check(report["removalsSent"] == 1 and parts_of(base, old_marker) != [] and parts_of(base, f"desktop/{ACCOUNT}/{ORGANIZATION}/local_{U2}.json") != [], "uygulamadan önce silinmiş oturum da o hesapta çıkarıldı diye işaretlenmeli, kaydı GitHub'da kalmalı")
    check(parts_of(base, f"desktop/{ACCOUNT}/{ORGANIZATION}/removed_{U8}.json") == [], "silindikten sonra başka Mac'te kullanılmış oturum çıkarılmamalı")
    check(ACCOUNT in c.rows()[S2]["parked"], "eskiden silinmiş oturum tabloda geri getirilebilir görünmeli")
    check(c.read_record(U1)["cwd"] == "/Users/gama/Projects/demo", "üçüncü Mac'te kayıt yolu çevrilmeli")
    report = a.sync()
    check(report["recordsRemoved"] == 1 and not (a.records / f"local_{U2}.json").exists() and (a.records / f"local_{U8}.json").exists(), "eski silme o hesabı kullanan öteki Mac'te de geçerli olmalı")
    check(a.transcript(a.key, S2).exists(), "eski silme konuşmanın kendisini silmemeli")
    a.assign(S2, ACCOUNT, "on")
    check(a.sync()["removalsCleared"] == 1 and c.sync()["recordsRestored"] == 1 and (c.records / f"local_{U2}.json").exists() and not (c.records / f"deleted_{U2}").exists(), "geri getirilince eskiden silen Mac'te de geri gelmeli")
    check(a.transcript(demo_a, S1).read_bytes() == current + surplus and report["downloadedBytes"] >= len(surplus), "fazlalık ilk Mac'e inmeli")
    check(a.transcript(demo_a, S5).read_bytes() == lines("gama-bes", 8, day=6), "ilk Mac de güncel sürümü almalı")
    print("11 uygulama sonradan kurulan Mac'te daha yeni, daha eski, aynı ve farklı sürümler: tamam")

    b.record(U6, cliSessionId=S6, cwd=b.home, title="Dökümü olmayan", lastActivityAt=1, completedTurns=0)
    b.sync()
    report = a.sync()
    check(report["recordsAdded"] == 1 and report["recordsPending"] == 0 and report["recordsWaiting"] == 0 and a.read_record(U6)["title"] == "Dökümü olmayan" and a.read_record(U6)["cwd"] == a.home,
          f"dökümü hiçbir yerde olmayan oturumun kaydı öteki Mac'e de eklenmeli, Claude'u yeniden başlatma uyarısı vermemeli: {report['recordsAdded']} {report['recordsPending']}")
    print("12 dökümsüz kayıt: tamam")

    record_path = f"desktop/{ACCOUNT}/{ORGANIZATION}/local_{U1}.json"
    marker_path = f"desktop/{ACCOUNT}/{ORGANIZATION}/removed_{U1}.json"
    for mac in (a, b, c):
        mac.sync()
    a.second().mkdir(parents=True)
    check(set(a.rows()[S1]["on"]) == {ACCOUNT} and a.rows()[S1]["host"] == "Mac-C", f"tabloda oturum, hesabı ve son devam edilen Mac yazmalı: {a.rows()[S1]}")
    a.assign(S1, ACCOUNT2, "on")
    copied = json.loads((a.second() / f"local_{U1}.json").read_text())
    check(copied["cliSessionId"] == S1 and copied["title"] == a.read_record(U1)["title"] and copied["cwd"] == "/Users/alfa/Projects/demo", "öteki hesaba eklenen kayıt aynı konuşmayı göstermeli")
    check("remoteMcpServersConfig" not in copied and "bridgeSessionIds" not in copied, "hesaba özel alanlar öteki hesaba taşınmamalı")
    check(copied["isStarred"] is True, "pinli oturum öteki hesaba pinli eklenmeli")
    check(set(a.rows()[S1]["on"]) == {ACCOUNT, ACCOUNT2}, "tabloda iki hesap da açık görünmeli")
    report = a.sync()
    check(report["recordsSent"] == 1 and parts_of(base, f"desktop/{ACCOUNT2}/{ORGANIZATION2}/local_{U1}.json") != [], "öteki hesaba eklenen kayıt GitHub'a gitmeli")
    report = b.sync()
    check(report["recordsAdded"] == 1 and json.loads((b.second() / f"local_{U1}.json").read_text())["cwd"] == "/Users/beta/Projects/demo", "öteki Mac'te de o hesabın listesine eklenmeli")
    check(a.sync()["recordsSent"] == 0, "ekleme bir kez gitmeli")
    print("13 oturumu başka hesabın listesine ekleme: tamam")

    a.assign(S1, ACCOUNT, "off", claude="open", expect=1)
    check((a.records / f"local_{U1}.json").exists(), "Claude o hesapla açıkken çıkarma yapılmamalı")
    kept = a.read_record(U1)
    a.assign(S1, ACCOUNT, "off")
    check(not (a.records / f"local_{U1}.json").exists() and json.loads((a.parked() / f"local_{U1}.json").read_text()) == kept, "çıkarılan kayıt listeden kalkıp olduğu gibi saklanmalı")
    check((a.records / f"deleted_{U1}").exists() and (a.records / f"deleted_{S1}").exists(), "Claude'un geri eklememesi için silme işareti yazılmalı")
    row = a.rows()[S1]
    check(set(row["on"]) == {ACCOUNT2} and set(row["parked"]) == {ACCOUNT}, f"tabloda çıkarılan hesap kapalı ve geri getirilebilir görünmeli: {row}")
    before = parts_of(base, record_path)
    report = a.sync()
    marker = parts_of(base, marker_path)
    check(report["removalsSent"] == 1 and len(marker) == 1 and marker[0].endswith("-Mac-A"), f"çıkarma GitHub'a işaret olarak gitmeli: {marker}")
    check(parts_of(base, record_path) == before and before != [], "çıkarılan oturumun kaydı GitHub'dan silinmemeli")
    check(parts_of(base, f"projects/_home-Projects-demo/{S1}.jsonl") != [], "konuşmanın kendisi GitHub'da kalmalı")
    check(a.sync()["removalsSent"] == 0, "işaret bir kez gitmeli")
    b.config(ACCOUNT)
    report = b.sync(claude="open")
    check(report["removalsWaiting"] == 1 and (b.records / f"local_{U1}.json").exists(), "Claude o hesapla açıkken kayıt yerinde kalıp beklemeli")
    b.config(ACCOUNT2)
    report = b.sync(claude="open")
    check(report["recordsRemoved"] == 1 and report["accounts"][ACCOUNT]["removed"] == 1 and not (b.records / f"local_{U1}.json").exists(), "Claude başka hesapla açıkken çıkarma uygulanmalı")
    check((b.parked() / f"local_{U1}.json").exists() and (b.second() / f"local_{U1}.json").exists(), "yalnız o hesabın kaydı kalkmalı, öteki hesabınki durmalı")
    check(b.transcript(demo_b, S1).read_bytes() == a.transcript(demo_a, S1).read_bytes(), "konuşmanın kendisine dokunulmamalı")
    b.config(None)
    report = c.sync()
    check(report["recordsRemoved"] == 1 and not (c.records / f"local_{U1}.json").exists(), "üçüncü Mac'te de o hesaptan çıkmalı")
    check(all(m.sync()["recordsRemoved"] == 0 for m in (a, b, c)) and parts_of(base, marker_path) == marker, "çıkarmadan sonra durulmalı")
    print("14 hesaptan çıkarma: her Mac'e yayılır, GitHub'da silinmez, işaretlenir: tamam")

    b.assign(S1, ACCOUNT, "on")
    check((b.records / f"local_{U1}.json").exists() and not (b.parked() / f"local_{U1}.json").exists(), "geri getirilen kayıt listeye dönmeli")
    check(not (b.records / f"deleted_{U1}").exists() and not (b.records / f"deleted_{S1}").exists(), "geri getirilince silme işaretleri kalkmalı")
    report = b.sync()
    check(report["removalsCleared"] == 1 and parts_of(base, marker_path) == [] and parts_of(base, record_path) == before, "geri getirince GitHub'daki işaret kalkmalı, kayıt yerinde olmalı")
    report = a.sync()
    check(report["recordsRestored"] == 1 and (a.records / f"local_{U1}.json").exists() and a.read_record(U1) == kept, "öteki Mac'te de aynı kayıt, hesaba özel alanlarıyla geri gelmeli")
    check(not (a.records / f"deleted_{U1}").exists() and not (a.parked() / f"local_{U1}.json").exists(), "geri gelen kaydın silme işareti ve saklanan kopyası kalmamalı")
    check(c.sync()["recordsRestored"] == 1 and (c.records / f"local_{U1}.json").exists(), "üçüncü Mac'te de geri gelmeli")
    check(all(m.sync()["recordsRestored"] == 0 and m.sync()["removalsCleared"] == 0 for m in (a, b, c)), "geri getirmeden sonra durulmalı")
    print("15 çıkarılanı geri getirme: tamam")

    a.assign(S1, ACCOUNT, "off")
    a.assign(S1, ACCOUNT2, "off")
    row = a.rows()[S1]
    check(row["on"] == [] and set(row["parked"]) == {ACCOUNT, ACCOUNT2}, f"her hesaptan çıkarılan oturum tabloda kalmalı: {row}")
    check(a.sync()["removalsSent"] == 2 and b.sync()["recordsRemoved"] == 2, "iki hesaptan çıkarma da yayılmalı")
    check(b.rows()[S1]["on"] == [] and b.transcript(demo_b, S1).exists(), "öteki Mac'te de iki hesapta kapalı, döküm yerinde olmalı")
    b.assign(S1, ACCOUNT2, "on")
    b.sync()
    a.sync()
    check(set(a.rows()[S1]["on"]) == {ACCOUNT2} and set(a.rows()[S1]["parked"]) == {ACCOUNT}, "yalnız geri getirilen hesap açılmalı")
    a.assign(S8, ACCOUNT2, "on")
    a.sync()
    a.assign(S8, ACCOUNT2, "off")
    a.sync()
    report = c.sync()
    row = c.rows()[S8]
    check(ACCOUNT2 in row["parked"] and ACCOUNT2 not in row["on"] and not (c.second() / f"local_{U8}.json").exists(), f"o kaydı hiç görmemiş Mac de çıkarılmış olarak bilmeli: {row}")
    c.assign(S8, ACCOUNT2, "on")
    check(c.sync()["removalsCleared"] == 1 and a.sync()["recordsRestored"] == 1 and (a.second() / f"local_{U8}.json").exists(), "o Mac'ten geri getirilince her yerde geri gelmeli")
    a.assign(S1, ACCOUNT, "on")
    for mac in (a, b, c):
        mac.sync()
    check(all(set(m.rows()[S1]["on"]) == {ACCOUNT, ACCOUNT2} and m.rows()[S1]["parked"] == [] for m in (a, b, c)), "sonunda üç Mac'te de iki hesap açık olmalı")
    print("16 her hesaptan çıkarma, hiç görmemiş Mac'ten geri getirme: tamam")

    a.rewrite(U8, isArchived=True, archiveSetAtMs=5000)
    report = a.sync()
    check(report["recordsSent"] == 2 and report["recordsShared"] == 1 and (json.loads((a.second() / f"local_{U8}.json").read_text()).get("isArchived") is True), f"arşivlenen kayıt gitmeli, öteki hesaptaki kopyası da arşivlenmeli: {report['recordsSent']} {report['recordsShared']}")
    report = b.sync()
    got = b.read_record(U8)
    check(report["recordsUpdated"] == 2 and json.loads((b.second() / f"local_{U8}.json").read_text()).get("isArchived") is True and got["isArchived"] is True and got["archiveSetAtMs"] == 5000 and f"local_{U8}" in b.archived(), "arşivleme öteki Mac'e yansımalı")
    b.rewrite(U8, drop=("archiveSetAtMs",), isArchived=False)
    idle = a.sync()["recordsWaiting"]
    check(b.sync()["recordsSent"] == 2, "arşivden çıkarma gitmeli, öteki hesaptaki kopyaya da işlenmeli")
    a.config(ACCOUNT)
    report = a.sync(claude="open")
    check(report["recordsWaiting"] == idle + 1 and a.read_record(U8)["isArchived"] is True, f"Claude o hesapla açıkken arşiv durumu beklemeli: {report['recordsWaiting']} / {idle}")
    a.config(None)
    report = a.sync()
    got = a.read_record(U8)
    check(report["recordsUpdated"] == 1 and got["isArchived"] is False and "archiveSetAtMs" not in got and f"local_{U8}" not in a.archived(), "arşivden çıkarma öteki Mac'e yansımalı")
    a.rewrite(U8, lastActivityAt=9000, completedTurns=9, title="Plan (devam)")
    b.rewrite(U8, isArchived=True, archiveSetAtMs=7000)
    b.sync()
    a.sync()
    got = a.read_record(U8)
    check(got["title"] == "Plan (devam)" and got["isArchived"] is True and got["archiveSetAtMs"] == 7000, f"ilerleme buradan, arşiv durumu öteki Mac'ten gelmeli: {got}")
    sent = json.loads(content(base, f"desktop/{ACCOUNT}/{ORGANIZATION}/local_{U8}.json"))
    check(sent["title"] == "Plan (devam)" and sent["isArchived"] is True, "GitHub'daki kayıtta ikisi birlikte olmalı")
    b.sync()
    got = b.read_record(U8)
    check(got["title"] == "Plan (devam)" and got["isArchived"] is True, "öteki Mac de aynı sonuca varmalı")
    check(a.sync()["recordsSent"] == 0 and b.sync()["recordsSent"] == 0 and b.sync()["recordsUpdated"] == 0, "arşiv eşitlemesinden sonra kayıtlar gidip gelmemeli")
    d = Mac(base, "macD", "delta", "Mac-D")
    demo_d = d.key + "-Projects-demo"
    d.write(d.transcript(demo_d, S8), a.transcript(demo_a, S8).read_bytes())
    d.write(d.transcript(d.key, S2), a.transcript(a.key, S2).read_bytes())
    d.record(U8, cliSessionId=S8, cwd=d.home + "/Projects/demo", title="Plan (devam)", lastActivityAt=9000, completedTurns=9)
    d.record(U2, cliSessionId=S2, cwd=d.home, title="Ev oturumu", lastActivityAt=500, completedTurns=1)
    d.sync()
    check(d.read_record(U8)["isArchived"] is True and d.read_record(U8)["archiveSetAtMs"] == 7000, "ilk karşılaşmada daha yeni arşiv zamanı kazanmalı")
    check(d.read_record(U2)["isArchived"] is True, "ilk karşılaşmada zaman yoksa arşivlenmiş olan kazanmalı")
    print("17 arşiv durumu eşitlenir: tamam")

    S9, S10, S11 = (f"aaaaaaaa-0000-4000-8000-0000000000{n}" for n in (19, 20, 21))
    U9, U10, U11 = (f"bbbbbbbb-0000-4000-8000-0000000000{n}" for n in (19, 20, 21))
    for session in (S9, S10, S11):
        a.write(a.transcript(demo_a, session), lines("alt", 2))
    a.record(U9, cliSessionId=S9, cwd=a.home + "/Projects/demo", title="Alt iş", lastActivityAt=40, completedTurns=1,
             spawnedFrom={"sessionId": f"local_{U1}", "taskId": "t1", "sideSession": True})
    a.record(U10, cliSessionId=S10, cwd=a.home + "/Projects/demo", title="Altın altı", lastActivityAt=99000, completedTurns=1,
             spawnedFrom={"sessionId": f"local_{U9}", "taskId": "t2", "sideSession": True, "userFork": True})
    a.record(U11, cliSessionId=S11, cwd=a.home + "/Projects/demo", title="Ayrılmış", lastActivityAt=30, completedTurns=1, lineageDetached=True,
             spawnedFrom={"sessionId": f"local_{U1}", "taskId": "t3", "sideSession": True})
    rows = a.rows()
    order = list(rows)
    check(rows[S9]["parent"] == S1 and rows[S9]["depth"] == 1 and rows[S10]["parent"] == S9 and rows[S10]["depth"] == 2, f"alt oturum üst oturumuna bağlanmalı: {rows[S9]} {rows[S10]}")
    check(order[:3] == [S1, S9, S10], f"alt oturumlar üst oturumun hemen altında, aile en yeni devama göre sıralanmalı: {[o[-2:] for o in order[:4]]}")
    check(rows[S10]["fork"] is True and rows[S9]["fork"] is False, "çatal ile alt oturum ayırt edilmeli")
    check(rows[S11].get("parent") is None and rows[S11]["depth"] == 0 and rows[S11]["orphan"] is False, "kullanıcının ayırdığı oturum üst düzeyde görünmeli")
    a.sync()
    b.sync()
    check(b.rows()[S9]["parent"] == S1 and b.rows()[S10]["parent"] == S9, "öteki Mac'te de aynı bağ görünmeli")
    a.assign(S1, ACCOUNT, "off")
    rows = a.rows()
    check(all(ACCOUNT not in rows[s]["on"] and ACCOUNT in rows[s]["parked"] for s in (S1, S9, S10)), f"üst oturum kapanınca alt oturumları da o hesaptan çıkmalı: {[rows[s]['on'] for s in (S1, S9, S10)]}")
    check(ACCOUNT in rows[S11]["on"], "üstünden ayrılmış oturum bundan etkilenmemeli")
    check(rows[S9]["parent"] == S1 and rows[S9]["depth"] == 1, f"çıkarılsa da alt oturum üst oturumun altında görünmeli: {rows[S9]}")
    a.assign(S9, ACCOUNT, "on")
    rows = a.rows()
    check(ACCOUNT in rows[S9]["on"] and ACCOUNT in rows[S10]["on"] and ACCOUNT not in rows[S1]["on"], "alt oturum açılınca kendi altındakiler gelmeli, üstü değişmemeli")
    a.assign(S1, ACCOUNT, "on")
    a.assign(S1, ACCOUNT2, "on")
    rows = a.rows()
    check(all(set(rows[s]["on"]) == {ACCOUNT, ACCOUNT2} for s in (S1, S9, S10)) and set(rows[S11]["on"]) == {ACCOUNT}, f"üst oturum başka hesaba eklenince alt oturumları da eklenmeli: {[rows[s]['on'] for s in (S1, S9, S10, S11)]}")
    report = a.sync()
    check(report["removalsSent"] == 0 and report["recordsSent"] >= 2, f"çıkarıp geri alınan gitmemeli, yeni eklenenler gitmeli: {report['removalsSent']} {report['recordsSent']}")
    report = b.sync()
    check(all(set(b.rows()[s]["on"]) == {ACCOUNT, ACCOUNT2} for s in (S1, S9, S10)), "öteki Mac'te de aile iki hesapta olmalı")
    print("18 alt oturumlar üst oturumun altında ve onunla birlikte açılıp kapanır: tamam")

    S12, U12 = "aaaaaaaa-0000-4000-8000-000000000022", "bbbbbbbb-0000-4000-8000-000000000022"
    S13, U13 = "aaaaaaaa-0000-4000-8000-000000000023", "bbbbbbbb-0000-4000-8000-000000000023"
    talk = lines("silinecek", 30)
    a.write(a.transcript(demo_a, S12), talk)
    a.write(a.projects / demo_a / S12 / "subagents" / "agent-y.jsonl", lines("yan", 2))
    a.record(U12, cliSessionId=S12, cwd=a.home + "/Projects/demo", title="Claude'da silinecek", lastActivityAt=70, completedTurns=1)
    a.write(a.transcript(demo_a, S13), lines("elle", 2))
    a.record(U13, cliSessionId=S13, cwd=a.home + "/Projects/demo", title="İşaretsiz kaybolan", lastActivityAt=60, completedTurns=1)
    a.sync()
    b.sync()
    check(b.read_record(U12)["title"] == "Claude'da silinecek" and b.transcript(demo_b, S12).read_bytes() == talk, "yeni oturum öteki Mac'e gelmeli")

    def delete_in_claude(mac, key):
        (mac.records / f"local_{U12}.json").unlink()
        (mac.records / f"deleted_{S12}").write_text("1786476315070")
        mac.transcript(key, S12).unlink()
        (mac.projects / key / S12 / "subagents" / "agent-y.jsonl").unlink()

    delete_in_claude(b, demo_b)
    (b.records / f"local_{U13}.json").unlink()
    gone_record = f"desktop/{ACCOUNT}/{ORGANIZATION}/local_{U12}.json"
    gone_marker = f"desktop/{ACCOUNT}/{ORGANIZATION}/removed_{U12}.json"
    kept_parts = parts_of(base, gone_record)
    report = b.sync(claude="open")
    marker = parts_of(base, gone_marker)
    check(report["removalsSent"] == 1 and len(marker) == 1 and marker[0].endswith("-Mac-B"), f"Claude'da silinen oturum o hesapta çıkarıldı diye işaretlenmeli: {marker}")
    check(parts_of(base, gone_record) == kept_parts and kept_parts != [] and content(base, f"projects/_home-Projects-demo/{S12}.jsonl") == talk, "Claude'da silinenin kaydı da konuşması da GitHub'da kalmalı")
    check(not b.transcript(demo_b, S12).exists() and not (b.records / f"local_{U12}.json").exists(), "silinen o Mac'e yeniden inmemeli")
    check(ACCOUNT in b.rows()[S12]["parked"], f"silinen oturum o Mac'in tablosunda geri getirilebilir görünmeli: {b.rows()[S12]}")
    check(parts_of(base, f"desktop/{ACCOUNT}/{ORGANIZATION}/removed_{U13}.json") == [], "silme işareti olmadan kaybolan kayıt yayılmamalı")
    report = a.sync()
    check(report["recordsRemoved"] == 1 and not (a.records / f"local_{U12}.json").exists() and (a.records / f"local_{U13}.json").exists(), "öteki Mac'te yalnız Claude'da silinen o hesaptan çıkmalı")
    check(a.transcript(demo_a, S12).read_bytes() == talk, "öteki Mac'te konuşmanın kendisi diskte kalmalı")
    a.assign(S12, ACCOUNT, "on")
    check(a.sync()["removalsCleared"] == 1, "geri getirme GitHub'daki işareti kaldırmalı")
    report = b.sync()
    check(report["recordsRestored"] == 1 and b.read_record(U12)["title"] == "Claude'da silinecek" and not (b.records / f"deleted_{S12}").exists(), f"silen Mac'te de kayıt geri gelmeli: {report['recordsRestored']} {report['recordsWaiting']}")
    check(b.transcript(demo_b, S12).read_bytes() == talk and (b.projects / demo_b / S12 / "subagents" / "agent-y.jsonl").exists(), "geri getirilen oturumun silinmiş konuşması yeniden inmeli")
    delete_in_claude(b, demo_b)
    check(b.sync()["removalsSent"] == 1, "yeniden silinince yeniden işaretlenmeli")
    b.assign(S12, ACCOUNT, "on")
    report = b.sync()
    check(report["removalsCleared"] == 1 and b.transcript(demo_b, S12).read_bytes() == talk and (b.records / f"local_{U12}.json").exists(), "silen Mac'ten geri getirince konuşma aynı eşitlemede yeniden inmeli")
    check(a.sync()["recordsRemoved"] == 0 and (a.records / f"local_{U12}.json").exists(), "işaret kalkmadan önce eşitlenmemiş Mac'te kayıt yerinde kalmalı")
    print("19 Claude'da silinen oturum işaretlenir, geri getirilince konuşması yeniden iner: tamam")

    S14, U14 = "aaaaaaaa-0000-4000-8000-000000000024", "bbbbbbbb-0000-4000-8000-000000000024"
    start = lines("uyuyan", 20)
    a.write(a.transcript(demo_a, S14), start)
    a.record(U14, cliSessionId=S14, cwd=a.home + "/Projects/demo", title="Kapatılacak", lastActivityAt=80, completedTurns=1)
    a.sync()
    b.sync()
    extra = lines("sonradan", 12, day=4)
    b.append(b.transcript(demo_b, S14), extra)
    a.assign(S14, ACCOUNT, "off")
    a.sync()
    report = b.sync()
    check(report["uploadedBytes"] == len(extra) and report["recordsRemoved"] == 1, "öteki Mac'teki fazlalık GitHub'a gitmeli, kayıt orada da çıkmalı")
    report = a.sync()
    check(report["downloadedBytes"] == 0 and a.transcript(demo_a, S14).read_bytes() == start, f"hiçbir hesapta açık olmayan oturum GitHub'dan veri almamalı: {report['downloadedBytes']}")
    check(content(base, f"projects/_home-Projects-demo/{S14}.jsonl") == start + extra, "kapalı oturumun içeriği GitHub'da tam durmalı")
    a.assign(S14, ACCOUNT2, "on")
    report = a.sync()
    check(report["downloadedBytes"] == len(extra) and a.transcript(demo_a, S14).read_bytes() == start + extra, "bir hesapta yeniden açılınca eksik kısım inmeli")
    a.assign(S14, ACCOUNT2, "off")
    b.assign(S14, ACCOUNT, "on")
    more14 = lines("yine", 5, day=6)
    b.append(b.transcript(demo_b, S14), more14)
    b.sync()
    report = a.sync()
    check(report["recordsRestored"] == 1 and a.transcript(demo_a, S14).read_bytes() == start + extra + more14, "öteki Mac'te yeniden açılan oturum burada da açılıp güncellenmeli")
    print("20 hiçbir hesapta açık olmayan oturum veri almaz: tamam")

    S15, U15, S16, U16, S17, U17 = (f"{kind}-0000-4000-8000-0000000000{n}" for n in (25, 26, 27) for kind in ("aaaaaaaa", "bbbbbbbb"))

    def opening(cwd, email=None):
        rows = [{"type": "queue-operation", "operation": "enqueue", "timestamp": "2026-11-01T08:00:00.000Z"},
                {"type": "user", "cwd": cwd, "timestamp": "2026-11-01T08:00:01.000Z", "n": 0}]
        if email:
            rows.append({"type": "attachment", "entrypoint": "claude-desktop", "cwd": cwd, "timestamp": "2026-11-01T08:00:02.000Z",
                         "attachment": {"type": "session_context", "context": {"userEmail": f"The user's email address is {email}."}}})
        return "".join(json.dumps(row, separators=(",", ":")) + "\n" for row in rows).encode()

    (a.state / "emails.json").write_text(json.dumps({ACCOUNT2: "ikinci@ornek.com"}))
    (b.state / "emails.json").write_text(json.dumps({ACCOUNT2: "ikinci@ornek.com"}))
    a.write(a.transcript(demo_a, S15), opening("/Users/alfa/Projects/demo", "Ikinci@ornek.com") + lines("kok", 3))
    a.record(U15, cliSessionId=S15, cwd=a.home + "/Projects/demo", title="Burada açılan", lastActivityAt=90, completedTurns=1, createdAt=7000)
    a.write(a.transcript(demo_a, S16), opening("/Users/beta/Projects/demo") + lines("kok", 3))
    a.record(U16, cliSessionId=S16, cwd=a.home + "/Projects/demo", title="Öteki Mac'te açılmış", lastActivityAt=91, completedTurns=1, createdAt=6000)
    a.write(a.transcript(demo_a, S17), opening("/Volumes/Disk/is", "yabanci@ornek.com") + lines("kok", 3))
    a.record(U17, cliSessionId=S17, cwd="/Volumes/Disk/is", title="Bilinmeyen hesap", lastActivityAt=92, completedTurns=1, createdAt=5000)
    report = a.sync()
    origin = lambda uuid: f"desktop/origins/local_{uuid}.json"
    first = json.loads(content(base, origin(U15)))
    check(first == {"account": ACCOUNT2, "createdAt": 7000, "email": "Ikinci@ornek.com", "home": "/Users/alfa", "host": "Mac-A"}, f"ilk hesap dökümdeki e-postadan, ilk Mac dökümdeki klasörden bulunmalı: {first}")
    check(parts_of(base, origin(U15))[0].endswith("-Mac-A") and report["originsSent"] >= 3, "köken dosyası GitHub'a gitmeli")
    second = json.loads(content(base, origin(U16)))
    check(second == {"account": ACCOUNT, "createdAt": 6000, "home": "/Users/beta"}, f"başka Mac'te açılmış oturumda Mac adı boş kalmalı, e-posta yoksa listeleyen tek hesap yazılmalı: {second}")
    third = json.loads(content(base, origin(U17)))
    check(third == {"createdAt": 5000, "email": "yabanci@ornek.com", "host": "Mac-A"}, f"e-postası bilinmeyen hesap uydurulmamalı: {third}")
    check(parts_of(base, origin(U1)) != [], "eski oturumların kökeni de yazılmalı")
    rows = a.rows()
    check(rows[S15]["originAccount"] == ACCOUNT2 and rows[S15]["originHost"] == "Mac-A" and rows[S16].get("originHost") is None and rows[S16]["originHome"] == "/Users/beta", f"tabloda köken görünmeli: {rows[S15]} {rows[S16]}")
    check(a.sync()["originsSent"] == 0, "köken bir kez yazılmalı")
    report = b.sync()
    claimed = json.loads(content(base, origin(U16)))
    check(report["originsSent"] == 1 and claimed == {"account": ACCOUNT, "createdAt": 6000, "home": "/Users/beta", "host": "Mac-B"} and parts_of(base, origin(U16))[0].endswith("-Mac-B"), f"oturumun açıldığı Mac eşitlenince adını yazmalı: {report['originsSent']} {claimed}")
    rows = b.rows()
    check(rows[S15]["originAccount"] == ACCOUNT2 and rows[S15]["originHost"] == "Mac-A" and rows[S17].get("originAccount") is None and rows[S17]["originEmail"] == "yabanci@ornek.com", "öteki Mac'te de aynı köken görünmeli")
    a.sync()
    check(a.rows()[S16]["originHost"] == "Mac-B", "ilk Mac'in adı öteki Mac'lere de ulaşmalı")
    b.assign(S15, ACCOUNT2, "on")
    b.append(b.transcript(demo_b, S15), lines("devam", 4, day=8))
    b.rewrite(U15, lastActivityAt=95000, completedTurns=4)
    b.sync()
    a.sync()
    check(json.loads(content(base, origin(U15))) == first and a.rows()[S15]["originHost"] == "Mac-A" and a.rows()[S15]["host"] == "Mac-B", "başka hesaba eklenip başka Mac'te devam edilse de köken değişmemeli")
    print("21 ilk açıldığı hesap ve bilgisayar: tamam")

    for mac in (a, b, c, d):
        mac.sync()
    second = f"file://{base}/remote2.git"
    subprocess.run(["git", "init", "-q", "--bare", "-b", "main", str(base / "remote2.git")], check=True)
    for key, value in (("uploadpack.allowFilter", "true"), ("uploadpack.allowAnySHA1InWant", "true"), ("receive.autogc", "false"), ("gc.auto", "0"), ("maintenance.auto", "false")):
        subprocess.run(["git", "-C", str(base / "remote2.git"), "config", key, value], check=True)
    own = list(a.state.glob("index*.json"))
    check(len(own) == 1, f"tek repoyla tek dizin dosyası olmalı: {[p.name for p in own]}")
    stamp = own[0].stat().st_mtime_ns
    known = a.rows()[S15].get("host")
    check(known == "Mac-B", f"ilk repoda son devam bilgisi: {known}")
    report = a.sync(remote=second)
    check(report["uploadedFiles"] > 10 and report["downloadedFiles"] == 0, f"başka repoya bağlanınca her şey oraya gönderilmeli: {report['uploadedFiles']}")
    check(len(list(a.state.glob("index*.json"))) == 2 and own[0].stat().st_mtime_ns == stamp, "öteki reponun dizini ayrı tutulmalı, ilkininkine dokunulmamalı")
    check(len(list(a.state.glob("last-report*.json"))) == 2, "her reponun son eşitleme raporu ayrı durmalı")
    elsewhere = {row["id"]: row for row in json.loads(a.cli("sessions", "--json", remote=second))}
    check(elsewhere[S15].get("host") == "Mac-A" and a.rows()[S15].get("host") == "Mac-B", "son devam bilgisi bağlı repoya göre görünmeli")
    report = a.sync()
    check(report["uploadedFiles"] == 0 and report["downloadedFiles"] == 0 and report["pushes"] == 0, "ilk repoya dönünce eşitleme boş geçmeli")
    own[0].rename(a.state / "index.json")
    report = a.sync()
    check(report["uploadedFiles"] == 0 and report["pushes"] == 0 and own[0].exists(), "eski adla duran dizin de kullanılmalı")
    print("22 her reponun durumu ayrı tutulur: tamam")

    for mac in (a, b, c, d):
        quiet = mac.sync()
        check(quiet["uploadedFiles"] == 0 and quiet["downloadedFiles"] == 0 and quiet["forks"] == [] and quiet["conflicts"] == [], f"sonunda bütün Mac'ler durulmalı: {quiet['uploadedFiles']} {quiet['downloadedFiles']}")
        check(quiet["recordsSent"] == 0 and quiet["recordsUpdated"] == 0 and quiet["recordsAdded"] == 0 and quiet["pushes"] == 0, f"sonunda kayıtlar da durulmalı: {quiet['recordsSent']} {quiet['recordsUpdated']} {quiet['recordsAdded']}")
    check(not any(name.startswith("history/") for name in tree(base)), "geçmiş dosyası depoya gitmemeli")
    leftovers = [str(path) for mac in (a, b, c, d) for path in mac.root.rglob(".cgs-tmp-*")]
    check(not leftovers, f"geçici dosya kaldı: {leftovers}")
    for mac in (a, b, c, d):
        size = sum(f.stat().st_size for f in (mac.state / "repo.git").rglob("*") if f.is_file())
        pack = mac.state / "scratch" / "objects" / "pack"
        check(not pack.exists() or not any(pack.iterdir()), "geçici nesneler temizlenmeli")
        check(size < 600_000, f"yerel depo parçaları tutmamalı: {size} bayt")
    done = subprocess.run(["git", "-C", str(base / "remote.git"), "fsck", "--no-dangling"], capture_output=True, text=True)
    check(done.returncode == 0, f"uzak depo bozuk: {done.stderr}")
    print(f"hepsi tamam ({checks} denetim)")


if __name__ == "__main__":
    main()
