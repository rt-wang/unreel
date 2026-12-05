"""Tiny App Store Connect API client for TestFlight chores.

Reads credentials from Config/AppStoreConnect.env (git-ignored):

    ASC_KEY_ID=...
    ASC_ISSUER_ID=...
    ASC_KEY_PATH=Config/AuthKey_XXXX.p8

Needs: pip install pyjwt cryptography requests

    python scripts/asc.py status                 # builds, groups, review state
    python scripts/asc.py get /v1/apps           # any GET, prints JSON
    python scripts/asc.py post /v1/... '{json}'  # any POST
    python scripts/asc.py patch /v1/... '{json}' # any PATCH
"""
import json
import pathlib
import sys
import time

import jwt
import requests

ROOT = pathlib.Path(__file__).resolve().parent.parent
BUNDLE_ID = "sh.shen.unreel"
API = "https://api.appstoreconnect.apple.com"


def load_env():
    env = {}
    for line in (ROOT / "Config/AppStoreConnect.env").read_text().splitlines():
        if "=" in line and not line.startswith("#"):
            k, v = line.split("=", 1)
            env[k.strip()] = v.strip()
    return env


def token(env):
    key = (ROOT / env["ASC_KEY_PATH"]).read_text()
    now = int(time.time())
    return jwt.encode(
        {"iss": env["ASC_ISSUER_ID"], "iat": now, "exp": now + 15 * 60, "aud": "appstoreconnect-v1"},
        key,
        algorithm="ES256",
        headers={"kid": env["ASC_KEY_ID"], "typ": "JWT"},
    )


def call(method, path, body=None):
    env = load_env()
    r = requests.request(
        method,
        path if path.startswith("http") else API + path,
        headers={"Authorization": f"Bearer {token(env)}", "Content-Type": "application/json"},
        data=json.dumps(body) if body is not None else None,
        timeout=60,
    )
    if r.status_code >= 400:
        sys.exit(f"{method} {path} -> {r.status_code}\n{r.text}")
    return r.json() if r.text else {}


def status():
    apps = call("GET", f"/v1/apps?filter[bundleId]={BUNDLE_ID}")["data"]
    if not apps:
        sys.exit(f"No App Store Connect app for {BUNDLE_ID}")
    app = apps[0]
    print(f"App: {app['attributes']['name']} ({app['id']})")

    builds = call("GET", f"/v1/builds?filter[app]={app['id']}&sort=-uploadedDate&limit=5&include=preReleaseVersion")
    versions = {v["id"]: v["attributes"]["version"] for v in builds.get("included", [])}
    for b in builds["data"]:
        a = b["attributes"]
        ver = versions.get(b["relationships"]["preReleaseVersion"]["data"]["id"], "?")
        review = call("GET", f"/v1/builds/{b['id']}/betaAppReviewSubmission").get("data")
        state = review["attributes"]["betaReviewState"] if review else "not submitted"
        print(f"Build {ver} ({a['version']}): processing={a['processingState']} expired={a['expired']} beta review={state}  [{b['id']}]")

    for g in call("GET", f"/v1/betaGroups?filter[app]={app['id']}")["data"]:
        a = g["attributes"]
        kind = "internal" if a["isInternalGroup"] else "external"
        link = a.get("publicLink") if a.get("publicLinkEnabled") else "off"
        print(f"Group '{a['name']}' ({kind}): public link={link}  [{g['id']}]")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    if cmd == "status":
        status()
    elif cmd in ("get", "post", "patch", "delete"):
        body = json.loads(sys.argv[3]) if len(sys.argv) > 3 else None
        print(json.dumps(call(cmd.upper(), sys.argv[2], body), indent=2))
    else:
        sys.exit(__doc__)
