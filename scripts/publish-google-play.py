"""Publish a signed Android App Bundle (.aab) to Google Play Console."""
import argparse
import json
import os
import pathlib
import re
import sys

from google.oauth2 import service_account
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError
from googleapiclient.http import MediaFileUpload

SCOPES = ["https://www.googleapis.com/auth/androidpublisher"]
DEFAULT_PACKAGE = "com.datvip.cam"
DEFAULT_NOTES_VI = (
    "Sửa triệt để lỗi văng ứng dụng khi bật chế độ Camera kép "
    "(quay phim và chụp ảnh đồng thời 2 camera trước/sau) và tối ưu độ ổn định."
)
DEFAULT_NOTES_EN = (
    "Fixed crash when enabling Dual Camera mode for concurrent front/back "
    "photo and video capture, and improved overall stability."
)


def parse_gradle_version(gradle_file: pathlib.Path):
    if not gradle_file.is_file():
        return None, None
    text = gradle_file.read_text(encoding="utf-8")
    code_match = re.search(r"versionCode\s*=\s*(\d+)", text)
    name_match = re.search(r'versionName\s*=\s*"([^"]+)"', text)
    code = int(code_match.group(1)) if code_match else None
    name = name_match.group(1) if name_match else None
    return code, name


def load_credentials():
    raw_json = os.environ.get("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON", "").strip()
    key_file = os.environ.get("GOOGLE_PLAY_SERVICE_ACCOUNT_FILE", "").strip()
    if raw_json:
        info = json.loads(raw_json)
        return service_account.Credentials.from_service_account_info(info, scopes=SCOPES)
    if key_file:
        return service_account.Credentials.from_service_account_file(key_file, scopes=SCOPES)
    raise SystemExit("Missing GOOGLE_PLAY_SERVICE_ACCOUNT_JSON environment variable.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--package", default=DEFAULT_PACKAGE)
    parser.add_argument("--aab", default="signed-output/CameraHT-release-signed.aab")
    parser.add_argument("--track", default="production")
    parser.add_argument("--status", default="completed")
    parser.add_argument("--version-code", type=int, default=None)
    parser.add_argument("--version-name", default=None)
    parser.add_argument("--notes-vi", default=DEFAULT_NOTES_VI)
    parser.add_argument("--notes-en", default=DEFAULT_NOTES_EN)
    parser.add_argument(
        "--gradle-file",
        default="android/app/build.gradle.kts",
        help="Path to build.gradle.kts for automatic versionCode/versionName detection",
    )
    parser.add_argument(
        "--verify-only",
        action="store_true",
        help="Verify Google Play API credentials and permissions without modifying releases",
    )
    args = parser.parse_args()

    creds = load_credentials()
    service = build("androidpublisher", "v3", credentials=creds, cache_discovery=False)

    gradle_code, gradle_name = parse_gradle_version(pathlib.Path(args.gradle_file))
    expected_code = args.version_code or gradle_code
    version_name = args.version_name or gradle_name

    edit = service.edits().insert(packageName=args.package, body={}).execute()
    edit_id = edit["id"]
    print(f"Opened Google Play edit {edit_id} for {args.package}", flush=True)

    if args.verify_only:
        tracks = service.edits().tracks().list(packageName=args.package, editId=edit_id).execute()
        for item in tracks.get("tracks", []):
            track_name = item.get("track")
            releases = item.get("releases", [])
            summary = [
                f"{r.get('name', '?')}:{r.get('versionCodes', [])}:{r.get('status', '?')}"
                for r in releases
            ]
            print(f"Track '{track_name}': {summary}", flush=True)
        service.edits().delete(packageName=args.package, editId=edit_id).execute()
        print("Verified Google Play API access and cleaned up temporary edit.", flush=True)
        return

    existing_bundles = (
        service.edits().bundles().list(packageName=args.package, editId=edit_id).execute()
    )
    existing_codes = {int(b["versionCode"]) for b in existing_bundles.get("bundles", [])}
    if expected_code and expected_code in existing_codes:
        print(
            f"Version code {expected_code} already exists on Google Play; skipping duplicate upload.",
            flush=True,
        )
        service.edits().delete(packageName=args.package, editId=edit_id).execute()
        return

    aab_path = pathlib.Path(args.aab)
    if not aab_path.is_file():
        service.edits().delete(packageName=args.package, editId=edit_id).execute()
        raise SystemExit(f"Signed AAB not found at {aab_path}")

    print(f"Uploading {aab_path} to Google Play...", flush=True)
    media = MediaFileUpload(str(aab_path), mimetype="application/octet-stream", resumable=True)
    bundle = (
        service.edits()
        .bundles()
        .upload(packageName=args.package, editId=edit_id, media_body=media)
        .execute()
    )
    uploaded_code = int(bundle["versionCode"])
    release_name = f"{uploaded_code} ({version_name})" if version_name else str(uploaded_code)
    print(f"Uploaded bundle versionCode={uploaded_code}, releaseName='{release_name}'", flush=True)

    release_body = {
        "name": release_name,
        "versionCodes": [str(uploaded_code)],
        "status": args.status,
        "releaseNotes": [
            {"language": "vi", "text": args.notes_vi},
            {"language": "en-US", "text": args.notes_en},
        ],
    }
    service.edits().tracks().update(
        packageName=args.package,
        editId=edit_id,
        track=args.track,
        body={"track": args.track, "releases": [release_body]},
    ).execute()

    try:
        committed = service.edits().commit(packageName=args.package, editId=edit_id).execute()
        print(
            f"Committed Google Play edit {committed.get('id')} to track '{args.track}'.",
            flush=True,
        )
    except HttpError as err:
        if err.resp.status == 400 and "changesNotSentForReview" in str(err):
            committed = (
                service.edits()
                .commit(
                    packageName=args.package,
                    editId=edit_id,
                    changesNotSentForReview=True,
                )
                .execute()
            )
            print(
                f"Committed Google Play edit {committed.get('id')} "
                f"(changesNotSentForReview=True) to track '{args.track}'.",
                flush=True,
            )
        else:
            raise


if __name__ == "__main__":
    try:
        main()
    except HttpError as exc:
        print(f"Google Play API error ({exc.resp.status}): {exc}", file=sys.stderr, flush=True)
        raise SystemExit(1)
