import base64
import http.server
import os
import subprocess
import sys
import threading
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import two_macs as t
from two_macs import ACCOUNT, BINARY, ORGANIZATION, Mac, check, content, lines, tree

S1, S2 = (f"eeeeeeee-0000-4000-8000-00000000000{n}" for n in (1, 2))
U1, U2 = (f"ffffffff-0000-4000-8000-00000000000{n}" for n in (1, 2))
SECRET = "kisi:gizli"


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *arguments):
        pass

    def body(self):
        if self.headers.get("Transfer-Encoding", "").lower() != "chunked":
            return self.rfile.read(int(self.headers.get("Content-Length") or 0))
        data = b""
        while True:
            size = int(self.rfile.readline().split(b";")[0].strip() or b"0", 16)
            if size == 0:
                while self.rfile.readline().strip():
                    pass
                return data
            data += self.rfile.read(size)
            self.rfile.readline()

    def answer(self, status, fields, data):
        self.send_response(status)
        for name, value in fields:
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(data)
        self.close_connection = True

    def serve(self):
        data = self.body() if self.command == "POST" else b""
        secret = self.server.secret
        if secret and self.headers.get("Authorization", "") != "Basic " + base64.b64encode(secret.encode()).decode():
            self.server.refused += 1
            return self.answer(401, [("WWW-Authenticate", 'Basic realm="deneme"')], b"")
        path, _, query = self.path.partition("?")
        environment = {
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin", "HOME": str(self.server.root), "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_PROJECT_ROOT": str(self.server.root), "GIT_HTTP_EXPORT_ALL": "1", "REQUEST_METHOD": self.command, "PATH_INFO": path, "QUERY_STRING": query,
            "CONTENT_TYPE": self.headers.get("Content-Type", ""), "CONTENT_LENGTH": str(len(data)), "REMOTE_USER": "deneme", "REMOTE_ADDR": "127.0.0.1",
        }
        if self.headers.get("Git-Protocol"):
            environment["GIT_PROTOCOL"] = self.headers["Git-Protocol"]
        if self.headers.get("Content-Encoding"):
            environment["HTTP_CONTENT_ENCODING"] = self.headers["Content-Encoding"]
        done = subprocess.run(["git", "http-backend"], input=data, env=environment, capture_output=True)
        head, _, rest = done.stdout.partition(b"\r\n\r\n")
        status, fields = 200, []
        for line in head.decode().split("\r\n"):
            name, _, value = line.partition(": ")
            if name.lower() == "status":
                status = int(value.split()[0])
            elif name:
                fields.append((name, value))
        self.server.served += 1
        self.answer(status, fields, rest)

    do_GET = serve
    do_POST = serve


def bare(root, name="remote.git", branch="main"):
    root.mkdir(parents=True, exist_ok=True)
    subprocess.run(["git", "init", "-q", "--bare", "-b", branch, str(root / name)], check=True)
    for key, value in (("uploadpack.allowFilter", "true"), ("uploadpack.allowAnySHA1InWant", "true"), ("receive.autogc", "false"), ("gc.auto", "0"),
                       ("maintenance.auto", "false"), ("http.receivepack", "true")):
        subprocess.run(["git", "-C", str(root / name), "config", key, value], check=True)


def fill(root, name, branch, file):
    work = root / (name + ".work")
    quiet = ["git", "-c", "user.name=deneme", "-c", "user.email=deneme@localhost", "-c", "commit.gpgsign=false"]
    subprocess.run(["git", "init", "-q", "-b", branch, str(work)], check=True)
    (work / file).parent.mkdir(parents=True, exist_ok=True)
    (work / file).write_text("başka bir projenin dosyası\n")
    subprocess.run([*quiet, "-C", str(work), "add", "-A"], check=True)
    subprocess.run([*quiet, "-C", str(work), "commit", "-q", "-m", "ilk"], check=True)
    subprocess.run([*quiet, "-C", str(work), "push", "-q", f"file://{root / name}", branch], check=True)


def serve(root, secret):
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    server.root, server.secret, server.served, server.refused = root, secret, 0, 0
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def run(mac, *arguments, remote=None):
    command = [str(BINARY), "--cli", *arguments, "--root", str(mac.root), "--home", mac.home, "--remote", remote or mac.remote, "--host", mac.host, "--claude", "closed"]
    return subprocess.run(command, capture_output=True, text=True)


def failed(done):
    return done.returncode == 1 and done.stdout.strip() == "" and done.stderr.startswith("Hata:")


def addresses(mac):
    table = [
        ("owner/claude-sessions", None),
        ("claude-sessions", None),
        ("https://gitlab.example.com", None),
        ("bos luk/x", None),
        ("https://github.com/owner/x", ("github", "github.com", "github.com/owner/x")),
        ("git@github.com:owner/x.git", ("github", "github.com", "github.com/owner/x")),
        ("github.com/owner/x", ("github", "github.com", "github.com/owner/x")),
        ("https://gist.github.com/sahip/depo", ("github", "gist.github.com", "gist.github.com/sahip/depo")),
        ("https://github.example.com/grup/repo.git", ("web", "github.example.com", "github.example.com/grup/repo")),
        ("https://gitlab.example.com/grup/alt/repo.git", ("web", "gitlab.example.com", "gitlab.example.com/grup/alt/repo")),
        ("git@gitlab.example.com:grup/alt/repo.git", ("ssh", "gitlab.example.com", "gitlab.example.com/grup/alt/repo")),
        ("ssh://git@gitlab.example.com:2222/grup/alt/repo.git", ("ssh", "gitlab.example.com", "gitlab.example.com/grup/alt/repo")),
        ("gitlab.example.com/grup/alt/repo", ("web", "gitlab.example.com", "gitlab.example.com/grup/alt/repo")),
        ("HTTPS://GitLab.Example.com/Grup/Alt/Repo/", ("web", "gitlab.example.com", "gitlab.example.com/grup/alt/repo")),
        ("sunucu:depolar/x.git", ("ssh", "sunucu", "sunucu/depolar/x")),
        ("/tmp/x/remote.git", ("yerel", "-", "/tmp/x/remote")),
        ("file:///tmp/x/remote.git", ("yerel", "-", "/tmp/x/remote")),
    ]
    for given, expected in table:
        done = run(mac, "address", given)
        if expected is None:
            check(done.returncode == 1 and "adres değil" in done.stdout, f"adres sayılmamalı: {given} → {done.stdout}")
        else:
            check(done.returncode == 0 and tuple(done.stdout.strip().split("\t")[:3]) == expected, f"adres yanlış okundu: {given} → {done.stdout}")
    done = run(mac, "address", "https://kisi:gizli@gitlab.example.com/grup/repo.git")
    fields = done.stdout.strip().split("\t")
    check(fields[3] == "https://kisi:•••@gitlab.example.com/grup/repo.git" and fields[4] == "https://gitlab.example.com/grup/repo.git", f"şifre gizlenmeli, yalın adres kimliksiz olmalı: {fields}")
    print("G1 adres okuma: GitHub, başka sunucu, ssh, yerel ve adres olmayanlar: tamam")


def private(base, server):
    root = base / "ozel"
    port = server.server_address[1]
    url = f"http://{SECRET}@127.0.0.1:{port}/remote.git"
    a, b = Mac(base, "MacA", "maca", "Mac-A"), Mac(base, "MacB", "macb", "Mac-B")
    a.remote = b.remote = url
    demo_a, demo_b = a.key + "-Projects-demo", b.key + "-Projects-demo"

    done = run(a, "inspect", url)
    check(done.returncode == 0 and "boş: true" in done.stdout and "durum: ready" in done.stdout, f"boş gizli repo kullanılabilir görünmeli: {done.stdout}{done.stderr}")
    check("gizli" not in done.stdout + done.stderr, f"şifre çıktıda görünmemeli: {done.stdout}{done.stderr}")
    check(server.refused >= 1, "kimliksiz bakış sunucudan reddedilmiş olmalı")

    first = lines("ilk", 30)
    a.write(a.transcript(demo_a, S1), first)
    a.record(U1, cliSessionId=S1, cwd=a.home + "/Projects/demo", title="Öteki sunucu", lastActivityAt=1000, completedTurns=2)
    report = a.sync()
    names = tree(root)
    check(report["uploadedFiles"] == 1 and report["recordsSent"] == 1 and report["pushes"] >= 1, f"ilk yükleme: {report['uploadedFiles']} dosya, {report['recordsSent']} kayıt")
    check(".claude-git-sync" in names and "README.md" in names, f"depo şablonu konmalı: {names[:4]}")
    check(content(root, f"projects/_home-Projects-demo/{S1}.jsonl") == first, "parçalar uç uca eklenince dosya çıkmalı")
    check(json_of(root, f"desktop/{ACCOUNT}/{ORGANIZATION}/local_{U1}.json")["title"] == "Öteki sunucu", "kayıt gitmeli")

    done = run(a, "inspect", url)
    check("boş: false" in done.stdout and "bizim: true" in done.stdout and "durum: ready" in done.stdout, f"dolu repo bizim görünmeli: {done.stdout}")

    report = b.sync()
    check(report["downloadedFiles"] == 1 and report["recordsAdded"] == 1, f"ilk indirme: {report['downloadedFiles']} dosya, {report['recordsAdded']} kayıt")
    check(b.transcript(demo_b, S1).read_bytes() == first, "öteki Mac'te döküm aynı olmalı")

    more = lines("devam", 12)
    b.append(b.transcript(demo_b, S1), more)
    report = b.sync()
    check(report["uploadedBytes"] == len(more), f"yalnız eklenen kısım gitmeli: {report['uploadedBytes']} / {len(more)}")
    done = run(a, "look")
    check(done.returncode == 1 and "inmemiş değişiklik var" in done.stdout, f"öteki Mac'in gönderdiği görülmeli: {done.returncode} {done.stdout}{done.stderr}")
    report = a.sync()
    check(report["downloadedBytes"] == len(more) and a.transcript(demo_a, S1).read_bytes() == first + more, "uzayan döküm geri inmeli")
    check(report.get("lastPusher") == "Mac-B", f"son gönderen yazmalı: {report.get('lastPusher')}")
    done = run(a, "look")
    check(done.returncode == 0 and "aynı" in done.stdout, f"eşitlemeden sonra aynı görünmeli: {done.returncode} {done.stdout}{done.stderr}")

    for mac in (a, b):
        named = [path.name for path in mac.state.rglob("*") if "gizli" in path.name]
        check(named == [], f"şifre durum dosyalarının adında geçmemeli: {named}")
        log = "\n".join(path.read_text() for path in sorted((mac.state / "logs").glob("*.log")))
        check("gizli" not in log and "kisi:•••@127.0.0.1" in log, "günlükte şifre gizlenmeli")
    print("G2 girişli sunucu: gönder, öteki Mac'e indir, geri gönder; şifre adlara ve günlüğe yazılmaz: tamam")

    wrong = url.replace("gizli", "yanlis")
    before = tree(root)
    done = run(a, "inspect", wrong)
    check("durum: unknown" in done.stdout and "Anahtar Zinciri" in done.stdout, f"yanlış şifrede giriş ipucu verilmeli: {done.stdout}")
    done = run(a, "sync", "--json", remote=wrong)
    check(failed(done) and tree(root) == before, f"yanlış şifreyle eşitleme olmamalı: {done.returncode} {done.stdout[-200:]}{done.stderr[-200:]}")
    check("gizli" not in done.stderr and "yanlis" not in done.stderr, f"hata metninde şifre geçmemeli: {done.stderr}")
    print("G3 yanlış şifre: bağlanmaz, ne yapılacağını söyler: tamam")

    bare(root, "yabanci.git")
    fill(root, "yabanci.git", "main", "src/main.c")
    foreign = f"http://{SECRET}@127.0.0.1:{port}/yabanci.git"
    done = run(a, "inspect", foreign)
    check("foreign" in done.stdout and "Claude Git Sync'in reposu değil" in done.stdout and "src" in done.stdout, f"başka projenin reposu reddedilmeli: {done.stdout}")
    done = run(a, "sync", "--json", remote=foreign)
    kept = subprocess.run(["git", "-C", str(root / "yabanci.git"), "ls-tree", "-r", "--name-only", "main"], capture_output=True, text=True).stdout.split()
    check(failed(done) and "Claude Git Sync'in reposu değil" in done.stderr and kept == ["src/main.c"], f"başka projenin reposuna hiçbir şey gönderilmemeli: {done.returncode} {kept} {done.stderr[-200:]}")
    print("G4 başka projenin reposu: reddedilir, içine yazılmaz: tamam")

    bare(root, "dal.git", "master")
    fill(root, "dal.git", "master", "README.md")
    done = run(a, "inspect", f"http://{SECRET}@127.0.0.1:{port}/dal.git")
    check("durum: unknown" in done.stdout and "'main' dalı yok" in done.stdout and "master" in done.stdout, f"main dalı olmayan repo söylenmeli: {done.stdout}")
    done = run(a, "inspect", f"http://{SECRET}@127.0.0.1:{port}/olmayan.git")
    check("durum: unknown" in done.stdout and "önce o sunucuda" in done.stdout, f"olmayan repoda önce açın denmeli: {done.stdout}")
    done = run(a, "inspect", "http://127.0.0.1:1/remote.git")
    check("durum: unknown" in done.stdout and "VPN" in done.stdout, f"ulaşılamayan sunucuda VPN ipucu verilmeli: {done.stdout}")
    print("G5 yanlış dal, olmayan repo, ulaşılamayan sunucu: açıklamasıyla reddedilir: tamam")


def json_of(root, path):
    import json
    return json.loads(content(root, path))


def public(base, server):
    root = base / "acik"
    url = f"http://127.0.0.1:{server.server_address[1]}/remote.git"
    c = Mac(base, "MacC", "macc", "Mac-C")
    c.remote = url
    c.write(c.transcript(c.key + "-Projects-demo", S2), lines("acik", 8))
    c.record(U2, cliSessionId=S2, cwd=c.home + "/Projects/demo", title="Açık sunucu", lastActivityAt=1000, completedTurns=1)
    done = run(c, "inspect", url)
    check("durum: open" in done.stdout and "herkese açık" in done.stdout, f"girişsiz okunan repo herkese açık sayılmalı: {done.stdout}{done.stderr}")
    done = run(c, "sync", "--json")
    refs = subprocess.run(["git", "-C", str(root / "remote.git"), "for-each-ref"], capture_output=True, text=True).stdout
    check(failed(done) and "herkese açık" in done.stderr, f"herkese açık repoyla eşitleme reddedilmeli: {done.returncode} {done.stdout[-300:]}{done.stderr[-300:]}")
    check(refs.strip() == "", f"herkese açık repoya hiçbir şey gönderilmemeli: {refs}")
    done = run(c, "init-repo")
    check(failed(done) and "herkese açık" in done.stderr, f"şablon kurulumu da reddedilmeli: {done.returncode} {done.stderr[-200:]}")
    refs = subprocess.run(["git", "-C", str(root / "remote.git"), "for-each-ref"], capture_output=True, text=True).stdout
    check(refs.strip() == "", f"şablon da herkese açık repoya konmamalı: {refs}")
    print("G6 girişsiz okunan (herkese açık) sunucu: bağlanmaz, eşitlemez, içine yazmaz: tamam")


def over_ssh(base, closed, opened):
    d = Mac(base, "MacD", "macd", "Mac-D")
    d.write(d.transcript(d.key + "-Projects-demo", S2), lines("ssh", 8))
    try:
        for address in ("git@127.0.0.1:remote.git", "ssh://git@127.0.0.1:2222/remote.git"):
            os.environ["CGS_SSH_SITE"] = f"http://127.0.0.1:{opened.server_address[1]}"
            done = run(d, "inspect", address)
            check("durum: open" in done.stdout and "herkese açık" in done.stdout, f"ssh adresindeki herkese açık repo tanınmalı: {done.stdout}{done.stderr}")
            for command in (["sync", "--json"], ["init-repo"]):
                done = run(d, *command, remote=address)
                check(failed(done) and "herkese açık" in done.stderr, f"ssh adresindeki herkese açık repoya {command[0]} reddedilmeli: {done.returncode} {done.stderr[-300:]}")
            os.environ["CGS_SSH_SITE"] = f"http://127.0.0.1:{closed.server_address[1]}"
            refused = closed.refused
            done = run(d, "inspect", address)
            check("durum: open" not in done.stdout and closed.refused > refused, f"giriş isteyen repo herkese açık sayılmamalı: {done.stdout}{done.stderr}")
    finally:
        os.environ.pop("CGS_SSH_SITE", None)
    config = base / "ssh_config"
    config.write_text("Match originalhost depo user git\n  HostName git.ornek.invalid\nHost depo\n  HostName baska.ornek.invalid\nHost alti\n  HostName 2001:db8::1\n")
    os.environ["CGS_SSH_CONFIG"] = str(config)
    try:
        for address, site in (("git@depo:x/y.git", "https://git.ornek.invalid/x/y.git"), ("ssh://git@depo:2222/x/y.git", "https://git.ornek.invalid/x/y.git"),
                              ("ali@depo:x/y.git", "https://baska.ornek.invalid/x/y.git"), ("git@alti:x/y.git", "https://[2001:db8::1]/x/y.git"),
                              ("ssh://git@[2001:db8::2]/x/y.git", "https://[2001:db8::2]/x/y.git")):
            done = run(d, "web-address", address)
            check(done.stdout.strip() == site, f"{address} -> {done.stdout}{done.stderr}, beklenen {site}")
    finally:
        os.environ.pop("CGS_SSH_CONFIG", None)
    print("G7 ssh adresi: aynı repo web'den girişsiz okunabiliyorsa reddedilir: tamam")


def main():
    base = Path(sys.argv[1]).resolve()
    if base.exists() and any(base.iterdir()):
        raise SystemExit("boş bir klasör verin")
    base.mkdir(parents=True, exist_ok=True)
    bare(base / "ozel")
    bare(base / "acik")
    closed, opened = serve(base / "ozel", SECRET), serve(base / "acik", None)
    try:
        addresses(Mac(base, "MacX", "macx", "Mac-X"))
        private(base, closed)
        public(base, opened)
        over_ssh(base, closed, opened)
    finally:
        closed.shutdown()
        opened.shutdown()
    print(f"hepsi tamam ({t.checks} denetim)")


if __name__ == "__main__":
    main()
