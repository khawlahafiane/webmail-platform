#!/usr/bin/env python3
"""Quality gate : bloque si de nouveaux findings graves apparaissent."""
import json, sys, collections, pathlib

R = pathlib.Path("reports")
B = pathlib.Path("security/baseline.json")
BLOCK_SEMGREP = {"ERROR"}
BLOCK_TRIVY = {"CRITICAL", "HIGH"}


def semgrep(path):
    d = json.load(open(path))
    c = collections.Counter()
    for r in d["results"]:
        if r["extra"]["severity"] in BLOCK_SEMGREP:
            c[r["check_id"] + "|" + r["path"]] += 1
    return c


def trivy(path):
    d = json.load(open(path))
    c = collections.Counter()
    for res in d.get("Results", []):
        for v in res.get("Vulnerabilities") or []:
            if v["Severity"] in BLOCK_TRIVY:
                c[v["VulnerabilityID"] + "|" + v["PkgName"]] += 1
    return c


def current():
    return {
        "semgrep": semgrep(R / "semgrep.json"),
        "trivy-fs": trivy(R / "trivy-fs.json"),
        "trivy-image": trivy(R / "trivy-image.json"),
    }


if "--init-baseline" in sys.argv:
    cur = current()
    json.dump({k: dict(v) for k, v in cur.items()}, open(B, "w"), indent=2, sort_keys=True)
    print("Baseline ecrite :", {k: sum(v.values()) for k, v in cur.items()})
    sys.exit(0)

base = json.load(open(B))
fail = False
for tool, cnt in current().items():
    b = base.get(tool, {})
    new = {k: n - b.get(k, 0) for k, n in cnt.items() if n > b.get(k, 0)}
    if new:
        fail = True
        print("[BLOCAGE] %s : %d nouveau(x) finding(s) grave(s)" % (tool, sum(new.values())))
        for k, n in sorted(new.items()):
            print("   -", k, "(+%d)" % n)
    else:
        print("[OK] %s : aucun nouveau finding bloquant (baseline : %d)" % (tool, sum(b.values())))

sys.exit(1 if fail else 0)
