"""Release unreel to TestFlight (beta) or the App Store.

Run through scripts/release.sh, which sets up the Python venv.
Each step is its own command, so the release skill can stop between them,
for example to ask the user before an irreversible submit.

    device                         Find the connected iPhone (prints its id)
    preflight                      Git status, versions, signing and API checks
    bump [--marketing 1.1]         Build number +1, and optionally a new version
    build                          Debug build for a quick compile check
    install [--device ID]          Build and install on the phone
    upload                         Archive, sign for the App Store and upload with the API key
    wait [--build N]               Wait until the build is VALID (default: current build)
    beta --notes TEXT [--build N] [--submit]
                                   What to Test, add to the 'Beta' group, and with
                                   --submit send it to beta review
    appstore --notes TEXT [--build N] [--submit]
                                   Find or create the App Store version, set What's New,
                                   attach the build, and with --submit send it to review
    status                         Builds, beta groups, App Store versions

Steps that change App Store Connect print what they would do and change
nothing unless --submit (or --yes for bump) is given. Upload is the one
exception: it uploads straight away, so only run it when you mean to.
"""
import argparse
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import asc  # noqa: E402

ROOT = asc.ROOT
PBX = ROOT / "Unreel.xcodeproj/project.pbxproj"
EXPORT_OPTIONS = ROOT / "scripts/ExportOptions.plist"
APP_ID = "6843212866"
BETA_GROUP = "76fd0853-97c6-4da3-a3df-192c60a49333"
PUBLIC_LINK = "https://testflight.apple.com/join/6Xw1yKKu"
COPYRIGHT = "2026 Ruotian Wang"
LOCALE = "en-US"


def sh(cmd, check=True, quiet=False):
    if not quiet:
        print("$", " ".join(cmd), flush=True)
    r = subprocess.run(cmd, cwd=ROOT, text=True, capture_output=True)
    if check and r.returncode != 0:
        sys.exit(r.stdout[-4000:] + r.stderr[-4000:])
    return r


def stop_for_user(msg):
    """Exit with a message the skill relays to the user word for word."""
    print("\nACTION NEEDED FROM YOU:\n" + msg, flush=True)
    sys.exit(3)


# ---------------------------------------------------------------- versions

def versions():
    text = PBX.read_text()
    m = set(re.findall(r"MARKETING_VERSION = ([^;]+);", text))
    b = set(re.findall(r"CURRENT_PROJECT_VERSION = ([^;]+);", text))
    if len(m) != 1 or len(b) != 1:
        sys.exit(f"Targets disagree on versions: MARKETING_VERSION={m} CURRENT_PROJECT_VERSION={b}")
    return m.pop(), int(b.pop())


def latest_uploaded_build():
    data = asc.call("GET", f"/v1/builds?filter[app]={APP_ID}&sort=-uploadedDate&limit=1")["data"]
    return int(data[0]["attributes"]["version"]) if data else 0


def cmd_bump(a):
    marketing, build = versions()
    new_build = max(build, latest_uploaded_build()) + 1
    new_marketing = a.marketing or marketing
    print(f"{marketing} ({build})  ->  {new_marketing} ({new_build})")
    if not a.yes:
        print("Dry run. Add --yes to write project.pbxproj.")
        return
    text = PBX.read_text()
    text = re.sub(r"CURRENT_PROJECT_VERSION = [^;]+;", f"CURRENT_PROJECT_VERSION = {new_build};", text)
    text = re.sub(r"MARKETING_VERSION = [^;]+;", f"MARKETING_VERSION = {new_marketing};", text)
    PBX.write_text(text)
    print("Written.")


# ---------------------------------------------------------------- device

def connected_devices():
    with tempfile.NamedTemporaryFile(suffix=".json") as f:
        sh(["xcrun", "devicectl", "list", "devices", "--json-output", f.name], quiet=True)
        devs = json.load(open(f.name))["result"]["devices"]
    out = []
    for d in devs:
        hw, cp, dp = d["hardwareProperties"], d["connectionProperties"], d["deviceProperties"]
        if hw.get("platform") != "iOS" or hw.get("reality") == "virtual":
            continue
        out.append({
            "id": d["identifier"],
            "name": dp.get("name") or hw.get("marketingName"),
            "model": hw.get("marketingName"),
            "tunnel": cp.get("tunnelState"),
            "pairing": cp.get("pairingState"),
            "devmode": dp.get("developerModeStatus"),
        })
    return out


def pick_device(want=None):
    devs = connected_devices()
    for d in devs:
        print(f"  {d['name']} ({d['model']}): {d['tunnel']}, {d['pairing']}, developer mode {d['devmode']}  [{d['id']}]")
    if want:
        devs = [d for d in devs if d["id"] == want]
    # Prefer phones that are connected and ready; only complain about the
    # others when none is.
    live = [d for d in devs if d["tunnel"] == "connected"]
    ready = [d for d in live if d["pairing"] == "paired" and d["devmode"] in ("enabled", None)]
    if len(ready) == 1:
        return ready[0]
    devs = live or devs
    if any(d["pairing"] != "paired" for d in devs):
        stop_for_user("Unlock the iPhone, tap Trust on the 'Trust This Computer?' prompt and enter your passcode. Then rerun.")
    if any(d["devmode"] not in ("enabled", None) for d in devs):
        stop_for_user("Turn on Developer Mode: iPhone Settings > Privacy & Security > Developer Mode, then restart the phone and confirm. Then rerun.")
    live = [d for d in devs if d["tunnel"] == "connected"]
    if not live:
        stop_for_user("No iPhone is connected. Plug the phone into this Mac with a cable (or put it on the same Wi-Fi), unlock it, and rerun.")
    if len(live) > 1:
        stop_for_user("Several iPhones are connected. Say which one to use (by name or id) and rerun with --device ID.")
    return live[0]


def cmd_device(a):
    d = pick_device(a.device)
    print(f"Using {d['name']}: {d['id']}")


# ---------------------------------------------------------------- build

def xcodebuild(args):
    r = sh(["xcodebuild", "-project", "Unreel.xcodeproj", "-scheme", "Unreel", *args], check=False)
    log = r.stdout + r.stderr
    if "Failed to Use Accounts" in log or "No Accounts" in log or "not signed in" in log.lower():
        stop_for_user("Xcode needs you to sign in again: Xcode > Settings > Accounts, select your Apple ID "
                      "(team 67K94N9B2N) and sign in. Then rerun.")
    if "Developer Mode" in log and "disabled" in log:
        stop_for_user("Turn on Developer Mode on the iPhone (Settings > Privacy & Security > Developer Mode). Then rerun.")
    if r.returncode != 0:
        errs = [l for l in log.splitlines() if "error" in l.lower()]
        sys.exit("\n".join(errs[-30:]) or log[-4000:])
    return log


def cmd_build(a):
    xcodebuild(["-destination", "generic/platform=iOS", "-derivedDataPath", "build", "-allowProvisioningUpdates", "build"])
    print("BUILD SUCCEEDED")


def cmd_install(a):
    d = pick_device(a.device)
    xcodebuild(["-destination", f"id={d['id']}", "-derivedDataPath", "build", "-allowProvisioningUpdates", "build"])
    app = ROOT / "build/Build/Products/Debug-iphoneos/Unreel.app"
    sh(["xcrun", "devicectl", "device", "install", "app", "--device", d["id"], str(app)])
    print(f"Installed on {d['name']}.")


PROFILE_NAME = "unreel App Store"


def distribution_identity():
    out = sh(["security", "find-identity", "-v", "-p", "codesigning"], quiet=True).stdout
    return "Apple Distribution" in out


def ensure_profile():
    """Install the App Store provisioning profile, making a new one if it has expired."""
    import base64
    import os
    profiles = asc.call("GET", f"/v1/profiles?filter[name]={PROFILE_NAME}&filter[profileState]=ACTIVE")["data"]
    if not profiles:
        bundle = [b for b in asc.call("GET", f"/v1/bundleIds?filter[identifier]={asc.BUNDLE_ID}")["data"]
                  if b["attributes"]["identifier"] == asc.BUNDLE_ID][0]
        certs = [c for c in asc.call("GET", "/v1/certificates?filter[certificateType]=DISTRIBUTION")["data"]]
        if not certs:
            stop_for_user("There's no Apple Distribution certificate for team 67K94N9B2N. Ask Claude to create one "
                          "with the API key (it goes in your login keychain), then rerun the upload.")
        profiles = [asc.call("POST", "/v1/profiles", {"data": {"type": "profiles",
            "attributes": {"name": PROFILE_NAME, "profileType": "IOS_APP_STORE"},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle["id"]}},
                              "certificates": {"data": [{"type": "certificates", "id": c["id"]} for c in certs]}}}})["data"]]
        print("Made a new provisioning profile.")
    attrs = profiles[0]["attributes"]
    for d in ("~/Library/MobileDevice/Provisioning Profiles", "~/Library/Developer/Xcode/UserData/Provisioning Profiles"):
        d = os.path.expanduser(d)
        os.makedirs(d, exist_ok=True)
        pathlib.Path(d, attrs["uuid"] + ".mobileprovision").write_bytes(base64.b64decode(attrs["profileContent"]))


def cmd_upload(a):
    """Archive, sign with the Apple Distribution certificate, and upload with the
    App Store Connect API key. No Xcode sign-in needed."""
    marketing, build = versions()
    if not distribution_identity():
        stop_for_user("This Mac has no Apple Distribution signing certificate in the keychain. Ask Claude to "
                      "create one with the API key, then rerun the upload.")
    ensure_profile()
    archive = ROOT / "build/Unreel.xcarchive"
    out = ROOT / "build/ipa"
    sh(["rm", "-rf", str(archive), str(out)], quiet=True)
    xcodebuild(["-configuration", "Release", "-destination", "generic/platform=iOS",
                "-archivePath", str(archive), "-allowProvisioningUpdates", "archive"])
    print("ARCHIVE SUCCEEDED")
    print("Signing. If macOS asks whether codesign may use the \"Apple Distribution\" key, "
          "enter your Mac password and click Always Allow.", flush=True)
    sh(["xcodebuild", "-exportArchive", "-archivePath", str(archive),
        "-exportOptionsPlist", str(EXPORT_OPTIONS), "-exportPath", str(out)])
    env = asc.load_env()
    keydir = (ROOT / env["ASC_KEY_PATH"]).parent
    r = subprocess.run(["xcrun", "altool", "--upload-app", "-f", str(out / "Unreel.ipa"), "-t", "ios",
                        "--apiKey", env["ASC_KEY_ID"], "--apiIssuer", env["ASC_ISSUER_ID"]],
                       cwd=ROOT, text=True, capture_output=True, env={**os.environ, "API_PRIVATE_KEYS_DIR": str(keydir)})
    log = r.stdout + r.stderr
    if "UPLOAD SUCCEEDED" not in log:
        sys.exit(log[-4000:])
    for line in log.splitlines():
        if "WARN" in line:
            print("Apple warning:", line.split("]", 1)[-1].strip())
    print(f"Uploaded {marketing} ({build}). Apple is processing it, usually 10 to 20 minutes.")


# ---------------------------------------------------------------- App Store Connect

def find_build(number):
    data = asc.call("GET", f"/v1/builds?filter[app]={APP_ID}&filter[version]={number}&include=preReleaseVersion")
    return data["data"][0] if data["data"] else None


def cmd_wait(a):
    number = a.build or versions()[1]
    deadline = time.time() + a.minutes * 60
    while True:
        b = find_build(number)
        state = b["attributes"]["processingState"] if b else "not yet listed"
        print(time.strftime("%H:%M"), f"build {number}: {state}", flush=True)
        if state == "VALID":
            print(f"BUILD_ID={b['id']}")
            return
        if state in ("FAILED", "INVALID"):
            sys.exit(f"Build {number} is {state}. Check the email from App Store Connect.")
        if time.time() > deadline:
            sys.exit(f"Still not VALID after {a.minutes} minutes. Run wait again later.")
        time.sleep(60)


def valid_build(number):
    b = find_build(number or versions()[1])
    if not b or b["attributes"]["processingState"] != "VALID":
        sys.exit("That build isn't VALID yet. Run wait first.")
    return b


def cmd_beta(a):
    b = valid_build(a.build)
    bid, number = b["id"], b["attributes"]["version"]
    print(f"Build {number} [{bid}]")
    if not a.submit:
        print(f"Dry run. Would set What to Test to:\n  {a.notes}\nadd it to the 'Beta' group and submit it for beta review."
              "\nAdd --submit to do it.")
        return
    locs = asc.call("GET", f"/v1/builds/{bid}/betaBuildLocalizations")["data"]
    loc = next((l for l in locs if l["attributes"]["locale"] == LOCALE), None)
    if loc:
        asc.call("PATCH", f"/v1/betaBuildLocalizations/{loc['id']}",
                 {"data": {"type": "betaBuildLocalizations", "id": loc["id"], "attributes": {"whatsNew": a.notes}}})
    else:
        asc.call("POST", "/v1/betaBuildLocalizations",
                 {"data": {"type": "betaBuildLocalizations", "attributes": {"locale": LOCALE, "whatsNew": a.notes},
                           "relationships": {"build": {"data": {"type": "builds", "id": bid}}}}})
    print("What to Test set.")
    asc.call("POST", f"/v1/betaGroups/{BETA_GROUP}/relationships/builds", {"data": [{"type": "builds", "id": bid}]})
    print("Added to the 'Beta' group.")
    existing = asc.call("GET", f"/v1/builds/{bid}/betaAppReviewSubmission").get("data")
    if existing:
        print(f"Already in beta review: {existing['attributes']['betaReviewState']}")
    else:
        r = _post_allowing("/v1/betaAppReviewSubmissions",
                           {"data": {"type": "betaAppReviewSubmissions",
                                     "relationships": {"build": {"data": {"type": "builds", "id": bid}}}}})
        if r == "ANOTHER_BUILD_IN_REVIEW":
            print("Another build of this version is already in beta review, and Apple allows only one at a time. "
                  "Submit this one again once that review finishes (rerun beta --submit), or bump the version number.")
            return
        print("Submitted for beta review.")
    print(f"Testers join with {PUBLIC_LINK}")


def _post_allowing(path, body):
    """POST, but return the error code instead of exiting on a known 4xx."""
    env = asc.load_env()
    r = asc.requests.post(asc.API + path, json=body, timeout=60,
                          headers={"Authorization": f"Bearer {asc.token(env)}"})
    if r.status_code < 400:
        return None
    codes = [e.get("code", "") for e in r.json().get("errors", [])]
    for c in codes:
        if c.endswith("ANOTHER_BUILD_IN_REVIEW"):
            return "ANOTHER_BUILD_IN_REVIEW"
    sys.exit(f"POST {path} -> {r.status_code}\n{r.text}")


EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}


def cmd_appstore(a):
    b = valid_build(a.build)
    marketing = b["attributes"].get("version")
    pre = asc.call("GET", f"/v1/builds/{b['id']}/preReleaseVersion")["data"]["attributes"]["version"]
    print(f"Build {pre} ({marketing}) [{b['id']}]")
    vs = asc.call("GET", f"/v1/apps/{APP_ID}/appStoreVersions?filter[platform]=IOS")["data"]
    same = [v for v in vs if v["attributes"]["versionString"] == pre]
    v = same[0] if same else None
    if v and v["attributes"]["appStoreState"] not in EDITABLE:
        sys.exit(f"App Store version {pre} is {v['attributes']['appStoreState']} and can't take a new build. "
                 "Bump the version (bump --marketing X.Y --yes), upload, and rerun.")
    plan = f"use App Store version {pre}" if v else f"create App Store version {pre}"
    if not a.submit:
        print(f"Dry run. Would {plan}, set What's New to:\n  {a.notes}\nattach this build, and submit it for App Review."
              "\nAdd --submit to do it.")
        return
    if not v:
        v = asc.call("POST", "/v1/appStoreVersions",
                     {"data": {"type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": pre, "copyright": COPYRIGHT},
                               "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]
        print(f"Created version {pre}. Description, keywords and screenshots carry over from the last version.")
    vid = v["id"]
    if not v["attributes"].get("copyright"):
        asc.call("PATCH", f"/v1/appStoreVersions/{vid}",
                 {"data": {"type": "appStoreVersions", "id": vid, "attributes": {"copyright": COPYRIGHT}}})
    released = any(x["attributes"]["appStoreState"] in ("READY_FOR_SALE", "REPLACED_WITH_NEW_VERSION",
                                                       "DEVELOPER_REMOVED_FROM_SALE", "REMOVED_FROM_SALE") for x in vs)
    if released:  # Apple refuses What's New on an app's first version
        for loc in asc.call("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations")["data"]:
            asc.call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}",
                     {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"whatsNew": a.notes}}})
        print("What's New set.")
    asc.call("PATCH", f"/v1/appStoreVersions/{vid}/relationships/build", {"data": {"type": "builds", "id": b["id"]}})
    print("Build attached.")
    subs = asc.call("GET", f"/v1/reviewSubmissions?filter[app]={APP_ID}&filter[state]=READY_FOR_REVIEW")["data"]
    sub = subs[0]["id"] if subs else asc.call(
        "POST", "/v1/reviewSubmissions",
        {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                  "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]["id"]
    asc.call("POST", "/v1/reviewSubmissionItems",
             {"data": {"type": "reviewSubmissionItems",
                       "relationships": {"reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub}},
                                         "appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
    r = asc.call("PATCH", f"/v1/reviewSubmissions/{sub}",
                 {"data": {"type": "reviewSubmissions", "id": sub, "attributes": {"submitted": True}}})
    print(f"Submitted for App Review: {r['data']['attributes']['state']}")


def cmd_status(a):
    asc.status()
    for v in asc.call("GET", f"/v1/apps/{APP_ID}/appStoreVersions?filter[platform]=IOS")["data"]:
        print(f"App Store version {v['attributes']['versionString']}: {v['attributes']['appStoreState']}  [{v['id']}]")


def cmd_preflight(a):
    dirty = sh(["git", "status", "--short"], quiet=True).stdout.strip()
    print("Uncommitted changes:\n" + dirty if dirty else "Git tree is clean.")
    print("Branch:", sh(["git", "branch", "--show-current"], quiet=True).stdout.strip())
    marketing, build = versions()
    print(f"Project version: {marketing} ({build}); highest uploaded build: {latest_uploaded_build()}")
    for secret in ("Config/AppStoreConnect.env",):
        if sh(["git", "ls-files", "--error-unmatch", secret], check=False, quiet=True).returncode == 0:
            sys.exit(f"{secret} is tracked by git. Remove it from the index before releasing.")
    print("Apple Distribution certificate: in keychain" if distribution_identity()
          else "Apple Distribution certificate: MISSING (upload will stop)")
    print("App Store Connect API: OK" if asc.call("GET", f"/v1/apps/{APP_ID}") else "API failed")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    s = p.add_subparsers(dest="cmd", required=True)
    s.add_parser("device").add_argument("--device")
    s.add_parser("preflight")
    x = s.add_parser("bump"); x.add_argument("--marketing"); x.add_argument("--yes", action="store_true")
    s.add_parser("build")
    s.add_parser("install").add_argument("--device")
    s.add_parser("upload")
    x = s.add_parser("wait"); x.add_argument("--build", type=int); x.add_argument("--minutes", type=int, default=45)
    for name in ("beta", "appstore"):
        x = s.add_parser(name); x.add_argument("--notes", required=True); x.add_argument("--build", type=int)
        x.add_argument("--submit", action="store_true")
    s.add_parser("status")
    a = p.parse_args()
    globals()["cmd_" + a.cmd](a)


if __name__ == "__main__":
    main()
