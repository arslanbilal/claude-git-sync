import json
import os
import re
import subprocess
import sys
import tempfile
import time
import unicodedata
from datetime import datetime
from pathlib import Path

BINARY = os.environ.get("CGS_BINARY") or str(Path(__file__).resolve().parents[2] / "build/dev/Claude Git Sync.app/Contents/MacOS/ClaudeGitSync")
SORTS = ["activity", "created", "size", "turns", "title", "folder", "origin"]
GROUPS = ["none", "folder", "originAccount", "originHost", "lastHost", "month"]
TEXT_SORTS = {"title", "folder", "origin"}
failures = []
warnings = []
checks = 0


def run(queries, extra):
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as handle:
        json.dump(queries, handle)
        name = handle.name
    try:
        done = subprocess.run([BINARY, "--cli", "table", name, *extra], capture_output=True)
    finally:
        os.unlink(name)
    if done.returncode != 0:
        raise SystemExit(f"tablo komutu çalışmadı: {done.stderr.decode()[-400:]}")
    return json.loads(done.stdout)


def check(condition, message, warn=False):
    global checks
    checks += 1
    if not condition:
        (warnings if warn else failures).append(message)


PUNCTUATION = " _-,;:!?.'\"()[]{}@*/\\&#%`^+<=>|~$"


def natural(text):
    base = unicodedata.normalize("NFKD", text or "")
    base = "".join(c for c in base if not unicodedata.combining(c)).casefold().replace("ı", "i")
    key = []
    for part in re.findall(r"\d+|\D", base):
        if part.isdigit():
            key.append((2, int(part), ""))
        elif part.isalpha():
            key.append((3, 0, part))
        elif part in PUNCTUATION:
            key.append((0, PUNCTUATION.index(part), ""))
        else:
            key.append((1, ord(part), ""))
    return key


def known(row, sort):
    if sort in ("size", "turns"):
        return row.get(sort) is not None
    if sort == "origin":
        return row.get("originAccount") is not None or row.get("originEmail") is not None
    return True


def value(row, sort):
    if sort == "size":
        return row["size"] if row.get("size") is not None else -1
    if sort == "turns":
        return row["turns"] if row.get("turns") is not None else -1
    if sort == "created":
        return row["created"] if row.get("created") is not None else row["lastActivity"]
    if sort == "activity":
        return row["lastActivity"]
    if sort == "title":
        return natural(row["title"])
    if sort == "folder":
        return natural(row["folder"])
    return natural(row["originLabel"])


def bucket(row, group):
    if group == "none":
        return ""
    if group == "folder":
        return row["folder"]
    if group == "originAccount":
        if row.get("originAccount") is not None:
            return row["originAccount"]
        return "e:" + row["originEmail"] if row.get("originEmail") is not None else "?"
    if group == "originHost":
        if row.get("originHost") is not None:
            return row["originHost"]
        return "h:" + row["originHome"] if row.get("originHome") is not None else "?"
    if group == "lastHost":
        return row["host"] if row.get("host") is not None else "?"
    return datetime.fromtimestamp(row["lastActivity"] / 1000).strftime("%Y-%m")


def ordered(pairs, ascending, label, warn, flags=None):
    for index, ((first_id, first), (second_id, second)) in enumerate(zip(pairs, pairs[1:])):
        if flags is not None:
            one, two = flags[index], flags[index + 1]
            if one != two:
                check(one, f"{label}: bilinmeyen değerli {first_id[:8]}, bilinen {second_id[:8]} satırından önce")
                continue
            if not one:
                continue
        good = first <= second if ascending else first >= second
        check(good, f"{label}: {first_id[:8]} ile {second_id[:8]} sırası yanlış", warn)


def main():
    extra = sys.argv[1:]
    sorting = [{"sort": sort, "ascending": ascending, "group": group} for sort in SORTS for ascending in (False, True) for group in GROUPS]
    data = run(sorting, extra)
    rows = {row["id"]: row for row in data["all"]}
    accounts = data["accounts"]
    every = set(rows)
    parent = {row["id"]: row.get("parent") for row in data["all"]}
    print(f"{len(rows)} oturum, {len(accounts)} hesap")

    def descendant(child, ancestor):
        cursor = parent.get(child)
        while cursor is not None:
            if cursor == ancestor:
                return True
            cursor = parent.get(cursor)
        return False

    for query, result in zip(sorting, data["results"]):
        sort, ascending, group = query["sort"], query["ascending"], query["group"]
        label = f"{sort} {'artan' if ascending else 'azalan'} · grup {group}"
        warn = sort in TEXT_SORTS
        shown = [row_id for section in result["sections"] for row_id in section["rows"]]
        check(len(shown) == len(set(shown)), f"{label}: tekrar eden satır var")
        check(set(shown) == every, f"{label}: eksik ya da fazla satır ({len(set(shown))}/{len(every)})")
        keys = [section["key"] for section in result["sections"]]
        check(len(keys) == len(set(keys)), f"{label}: aynı grup iki kez")
        heads = []
        for section in result["sections"]:
            ids = section["rows"]
            present = set(ids)
            roots = [row_id for row_id in ids if parent.get(row_id) is None]
            for position, row_id in enumerate(ids):
                up = parent.get(row_id)
                if up is not None:
                    check(up in present and ids.index(up) < position and all(descendant(between, up) for between in ids[ids.index(up) + 1:position]),
                          f"{label}: {row_id[:8]} üst oturumunun altında değil")
            tops = {}

            def top(row_id):
                if row_id not in tops:
                    own = [value(rows[row_id], sort)] if known(rows[row_id], sort) else []
                    tops[row_id] = max(own + [best for kid in ids if parent.get(kid) == row_id for best in [top(kid)] if best is not None], default=None)
                return tops[row_id]

            def place(row_id):
                if sort in ("activity", "size", "turns"):
                    best = top(row_id)
                    return (-1, False) if best is None else (best, True)
                return value(rows[row_id], sort), known(rows[row_id], sort)
            siblings = [roots] + [[kid for kid in ids if parent.get(kid) == row_id] for row_id in ids]
            for line in siblings:
                ordered([(row_id, place(row_id)[0]) for row_id in line], ascending, label + " (aileler)", warn, [place(row_id)[1] for row_id in line])
            for row_id in roots:
                check(bucket(rows[row_id], group) == section["key"], f"{label}: {row_id[:8]} yanlış grupta")
            if roots:
                heads.append((section["key"], *place(roots[0])))
        if group != "none":
            if sort in ("size", "turns"):
                totals = [(section["key"], sum(max(rows[m].get(sort) or 0, 0) for m in section["members"])) for section in result["sections"]]
                ordered(totals, ascending, label + " (grup toplamları)", False)
            else:
                ordered([(key, item) for key, item, *_ in heads], ascending, label + " (grupların ilk satırı)", warn,
                        [rest[0] if rest else True for _, _, *rest in heads])

    now = time.time()
    hosts = sorted({row.get("originHost") or "" for row in rows.values()})
    lasts = sorted({row.get("host") or "" for row in rows.values()})

    def period(name, row):
        stamp = row["lastActivity"] / 1000
        age = now - stamp
        if name == "today":
            return datetime.fromtimestamp(stamp).date() == datetime.fromtimestamp(now).date()
        if name == "week":
            return age <= 7 * 86400
        if name == "month":
            return age <= 30 * 86400
        return age > 30 * 86400

    flags = {
        "inParent": lambda row: row["inParent"],
        "hidden": lambda row: not row["on"],
        "folderMissing": lambda row: row["folderMissing"],
        "forks": lambda row: row["fork"],
        "large": lambda row: (row.get("size") or 0) > 100_000_000,
    }

    def origin(row):
        return row["originAccount"] if row.get("originAccount") in accounts else ""

    cases = []
    for account in accounts:
        cases.append(({"on": [account]}, lambda row, a=account: a in row["on"]))
    for account in accounts:
        cases.append(({"off": [account]}, lambda row, a=account: a not in row["on"]))
    for first, second in zip(accounts, accounts[1:]):
        cases.append(({"on": [first], "off": [second]}, lambda row, a=first, b=second: a in row["on"] and b not in row["on"]))
        cases.append(({"on": [first, second]}, lambda row, a=first, b=second: a in row["on"] and b in row["on"]))
    for account in accounts + [""]:
        cases.append(({"originAccounts": [account]}, lambda row, a=account: origin(row) == a))
    if len(accounts) > 1:
        cases.append(({"originAccounts": accounts[:2]}, lambda row: origin(row) in accounts[:2]))
    for host in hosts:
        cases.append(({"originHosts": [host]}, lambda row, h=host: (row.get("originHost") or "") == h))
    for host in lasts:
        cases.append(({"lastHosts": [host]}, lambda row, h=host: (row.get("host") or "") == h))
    for name in ("today", "week", "month", "older"):
        cases.append(({"periods": [name]}, lambda row, n=name: period(n, row)))
    cases.append(({"periods": ["today", "older"]}, lambda row: period("today", row) or period("older", row)))
    for value_ in (True, False):
        cases.append(({"archive": [value_]}, lambda row, v=value_: row["archived"] == v))
    cases.append(({"archive": [True, False]}, lambda row: True))
    for value_ in (True, False):
        cases.append(({"pins": [value_]}, lambda row, v=value_: row["pinned"] == v))
    cases.append(({"pins": [True, False]}, lambda row: True))
    cases.append(({"pins": [True], "archive": [False]}, lambda row: row["pinned"] and not row["archived"]))
    removed = lambda row: bool(set(row["parked"]) & set(accounts))
    cases.append(({"deleted": ["everywhere"]}, lambda row: removed(row) and not row["on"]))
    cases.append(({"deleted": ["somewhere"]}, lambda row: removed(row) and bool(row["on"])))
    cases.append(({"deleted": ["nowhere"]}, lambda row: not removed(row)))
    cases.append(({"deleted": ["everywhere", "somewhere", "nowhere"]}, lambda row: True))
    cases.append(({"deleted": ["somewhere"], "archive": [True]}, lambda row: removed(row) and bool(row["on"]) and row["archived"]))
    for name, test in flags.items():
        cases.append(({"flags": [name]}, test))
    cases.append(({"flags": ["folderMissing", "large"]}, lambda row: flags["folderMissing"](row) and flags["large"](row)))
    if accounts and hosts:
        cases.append(({"on": [accounts[0]], "originHosts": [hosts[-1]]}, lambda row: accounts[0] in row["on"] and (row.get("originHost") or "") == hosts[-1]))
    cases.append(({"periods": ["month"], "flags": ["hidden"]}, lambda row: period("month", row) and not row["on"]))
    cases.append(({"scope": "partial"}, lambda row: not set(accounts) <= set(row["on"])))
    gone = lambda row: bool(set(row["parked"]) & set(accounts)) and not row["on"]
    cases.append(({"shelf": "all"}, lambda row: True))
    cases.append(({"shelf": "active"}, lambda row: not row["archived"] and not gone(row)))
    cases.append(({"shelf": "archived"}, lambda row: row["archived"] and not gone(row)))
    cases.append(({"shelf": "deleted"}, gone))
    cases.append(({"shelf": "active", "on": [accounts[0]]}, lambda row: not row["archived"] and not gone(row) and accounts[0] in row["on"]))
    cases.append(({"shelf": "deleted", "archive": [True]}, lambda row: gone(row) and row["archived"]))
    word = next((w for row in rows.values() for w in re.findall(r"[A-Za-z]{5,}", row["title"])), "Code")
    def place(folder):
        if "/scratch-workspaces/" in folder:
            return ""
        base, _, tree = folder.partition("/.claude/worktrees/")
        home = os.path.expanduser("~")
        base = "~" + base[len(home):] if base == home or base.startswith(home + "/") else base
        return "" if base in ("~", "") else base + (" › " + tree if tree else "")

    words = [word, "work", "worktrees", "scratch", "notes"] + sorted({Path(row["folder"]).name for row in rows.values() if place(row["folder"])})[:6]
    for item in dict.fromkeys(words):
        cases.append(({"search": item}, lambda row, w=item.casefold(): w in row["title"].casefold() or w in place(row["folder"]).casefold()))

    queries = []
    for filters, _ in cases:
        for sort, ascending in (("size", False), ("activity", False)):
            queries.append(dict(filters, sort=sort, ascending=ascending, group="folder"))
    filtered = run(queries, extra)
    for index, (filters, test) in enumerate(cases):
        expected = {row_id for row_id, row in rows.items() if test(row)}
        for result, mode in zip(filtered["results"][index * 2:index * 2 + 2], ("boyut", "son etkinlik")):
            label = f"süzgeç {json.dumps(filters, ensure_ascii=False)} · {mode}"
            shown = {row_id for section in result["sections"] for row_id in section["rows"]}
            context = set(result["context"])
            counts = {row_id: sum(descendant(hit, row_id) for hit in expected) for row_id in shown}
            check(result["below"] == {row_id: count for row_id, count in counts.items() if count}, f"{label}: daraltma sayısı yalnız bu listede görünecek alt oturumları saymalı")
            if "search" in filters:
                sought = filters["search"].casefold()
                check(all(sought in (rows[row_id]["title"] + " " + result["places"].get(row_id, "")).casefold() for row_id in expected), f"{label}: aranan sözcük satırda görünmeli")
            check(expected <= shown and shown - expected == context, f"{label}: beklenen {len(expected)}, gelen {len(shown)}, bağlam {len(context)}")
            check(all(any(descendant(hit, row_id) for hit in expected) for row_id in context), f"{label}: bağlam satırı uyan bir alt oturumun üstü değil")
            check(all(parent.get(row_id) is None or parent[row_id] in shown for row_id in shown), f"{label}: alt oturum üstü olmadan görünmemeli")
        if filters.get("on") or filters.get("flags") or filters.get("originAccounts") or "deleted" in filters or "archive" in filters or "shelf" in filters:
            print(f"  {json.dumps(filters, ensure_ascii=False)}: {len(expected)} oturum")

    for row_id, row in rows.items():
        up = parent.get(row_id)
        check(up is None or rows[up]["pinned"] == row["pinned"], f"pin ailede ortak olmalı: {row_id[:8]}")
        check(not row["itself"] or not row["on"] or row["pinned"], f"kendisi pinli oturum pinli sayılmalı: {row_id[:8]}")
        check(not row["fromParent"] or (row["pinned"] and not row["itself"] and up is not None), f"üstünden pinli sayılan satır yanlış: {row_id[:8]}")
        family = [other for other in rows if other == row_id or descendant(other, row_id)] if up is None else []
        own = any(rows[other]["itself"] and (rows[other]["on"] or other == row_id) for other in family)
        check(up is not None or row["pinned"] == own, f"hiçbir üyesi pinli olmayan aile pinli görünmemeli: {row_id[:8]}")

    shelves = run([{"shelf": name} for name in ("active", "archived", "deleted")], extra)
    counts = [sum(len(section["rows"]) for section in result["sections"]) - len(result["context"]) for result in shelves["results"]]
    check(sum(counts) == len(rows), f"sekmeler bütün oturumları tam bir kez bölmeli: {counts} toplam {sum(counts)}, oturum {len(rows)}")
    print(f"  sekmeler (aktif, arşivlenen, silinen): {counts} · toplam {sum(counts)} / {len(rows)}")
    print(f"denetim: {checks} · hata: {len(failures)} · uyarı (yazı sıralaması, yaklaşık karşılaştırma): {len(warnings)}")
    for line in failures[:30]:
        print("HATA", line)
    for line in warnings[:12]:
        print("uyarı", line)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
