"""Submit the dual-camera update once Apple has processed its signed binary."""
import os
import time

import jwt
import requests

VERSION = "1.2.4"
BUILD = "176"


def api(method, path, data=None, **params):
    now = int(time.time())
    token = jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now - 5,
                        "exp": now + 120, "aud": "appstoreconnect-v1"},
                       os.environ["ASC_PRIVATE_KEY"], algorithm="ES256",
                       headers={"kid": os.environ["ASC_KEY_ID"]})
    response = requests.request(method, "https://api.appstoreconnect.apple.com/v1/" + path,
                                headers={"Authorization": "Bearer " + token}, params=params,
                                json={"data": data} if data else None, timeout=60)
    if not response.ok:
        for error in response.json().get("errors", []):
            print(error.get("code"), error.get("detail"), flush=True)
        response.raise_for_status()
    return response.json() if response.content else {}


def ref(kind, identifier):
    return {"data": {"type": kind, "id": identifier}}


app, = api("GET", "apps", **{"filter[bundleId]": "com.datvip.cam"})["data"]
appid = app["id"]
for _ in range(80):
    result = api("GET", "builds", **{"filter[app]": appid, "filter[version]": BUILD,
                                    "include": "preReleaseVersion"})
    trains = {v["id"] for v in result.get("included", []) if v["attributes"]["version"] == VERSION}
    builds = [b for b in result["data"] if b["relationships"]["preReleaseVersion"]["data"]["id"] in trains]
    state = builds[0]["attributes"]["processingState"] if builds else "NOT_VISIBLE"
    print("Apple build", BUILD, state, flush=True)
    if state == "VALID":
        break
    if state in ("FAILED", "INVALID"):
        raise SystemExit("Apple could not process the binary")
    time.sleep(30)
else:
    raise SystemExit("Build processing has not completed")

versions = api("GET", f"apps/{appid}/appStoreVersions",
               **{"filter[platform]": "IOS", "filter[versionString]": VERSION})["data"]
if versions:
    version, = versions
else:
    version = api("POST", "appStoreVersions", {"type": "appStoreVersions",
                  "attributes": {"platform": "IOS", "versionString": VERSION, "releaseType": "AFTER_APPROVAL"},
                  "relationships": {"app": ref("apps", appid)}})["data"]
vid = version["id"]
print("Version", vid, version["attributes"]["appStoreState"], flush=True)
if version["attributes"]["appStoreState"] in ("WAITING_FOR_REVIEW", "IN_REVIEW", "READY_FOR_SALE"):
    raise SystemExit(0)
api("PATCH", f"appStoreVersions/{vid}/relationships/build", ref("builds", builds[0]["id"])["data"])
notes = {"vi": "Sửa triệt để lỗi văng ứng dụng khi bật chế độ Camera kép (chụp ảnh và quay video đồng thời 2 camera trước/sau) và tối ưu độ ổn định.",
         "en": "Fixed crash when enabling Dual Camera mode for concurrent front/back photo and video capture, and improved overall stability."}
for loc in api("GET", f"appStoreVersions/{vid}/appStoreVersionLocalizations")["data"]:
    language = loc["attributes"]["locale"].split("-")[0]
    if language in notes:
        api("PATCH", "appStoreVersionLocalizations/" + loc["id"],
            {"type": loc["type"], "id": loc["id"], "attributes": {"whatsNew": notes[language]}})

submissions = api("GET", f"apps/{appid}/reviewSubmissions", **{"filter[platform]": "IOS"})["data"]
drafts = [s for s in submissions if s["attributes"]["state"] == "READY_FOR_REVIEW"]
if drafts:
    submission, = drafts
else:
    submission = api("POST", "reviewSubmissions", {"type": "reviewSubmissions",
                     "attributes": {"platform": "IOS"}, "relationships": {"app": ref("apps", appid)}})["data"]
sid = submission["id"]
items = api("GET", f"reviewSubmissions/{sid}/items", include="appStoreVersion")["data"]
if items:
    if len(items) != 1 or items[0]["relationships"].get("appStoreVersion", {}).get("data") != ref("appStoreVersions", vid)["data"]:
        raise SystemExit("Another item is present in the review draft")
else:
    api("POST", "reviewSubmissionItems", {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": ref("reviewSubmissions", sid), "appStoreVersion": ref("appStoreVersions", vid)}})
result = api("PATCH", "reviewSubmissions/" + sid, {"type": "reviewSubmissions", "id": sid,
             "attributes": {"submitted": True}})
print("Review submission", sid, result["data"]["attributes"]["state"])
