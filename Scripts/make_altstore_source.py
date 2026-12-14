#!/usr/bin/env python3
"""Create an AltStore source manifest whose metadata is read from the finished IPA."""

import argparse
import datetime
import hashlib
import json
import os
import plistlib
import re
import zipfile
from urllib.parse import quote


def fail(message):
    raise SystemExit(f"AltStore manifest error: {message}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("ipa")
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY"), required=False)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--out", default="altstore-source.json")
    parser.add_argument("--notes-file", help="Text shown as the version's What's New in AltStore")
    args = parser.parse_args()

    if not args.repo or not re.fullmatch(r"[^/]+/[^/]+", args.repo):
        fail("--repo must be OWNER/REPOSITORY")

    try:
        with zipfile.ZipFile(args.ipa) as archive:
            app_plists = [
                name for name in archive.namelist()
                if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name)
            ]
            if len(app_plists) != 1:
                fail(f"expected one Payload/*.app/Info.plist, found {len(app_plists)}")
            info = plistlib.loads(archive.read(app_plists[0]))
    except (OSError, zipfile.BadZipFile, KeyError, plistlib.InvalidFileException) as exc:
        fail(f"could not read IPA: {exc}")

    bundle_id = info.get("CFBundleIdentifier")
    version = info.get("CFBundleShortVersionString")
    build = info.get("CFBundleVersion", version)
    min_os = info.get("MinimumOSVersion", "16.0")
    if not bundle_id or not version:
        fail("IPA is missing CFBundleIdentifier or CFBundleShortVersionString")

    privacy = {
        key: value for key, value in info.items()
        if key.endswith("UsageDescription") and isinstance(value, str)
    }
    size = os.path.getsize(args.ipa)
    digest = hashlib.sha256()
    with open(args.ipa, "rb") as ipa_file:
        for chunk in iter(lambda: ipa_file.read(1024 * 1024), b""):
            digest.update(chunk)

    filename = os.path.basename(args.ipa)
    download_url = (
        f"https://github.com/{args.repo}/releases/download/"
        f"{quote(args.tag, safe='()')}/{quote(filename)}"
    )
    website = f"https://github.com/{args.repo}"
    date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    description = (
        "Learn songs by ear, one instrument at a time. Import a song you own, split it into "
        "vocals, drums, bass and other instruments with on-device AI (plus a beta guitar "
        "model), then slow it down, mute or solo parts, and play along with the built-in "
        "metronome and an interactive fretboard. Everything runs and stays on your iPhone."
    )
    notes = "Bug fixes and improvements."
    if args.notes_file and os.path.exists(args.notes_file):
        with open(args.notes_file, encoding="utf-8") as notes_file:
            text = notes_file.read().strip()
        # Drop merge/attribution trailers and keep AltStore's sheet readable.
        lines = [line.rstrip() for line in text.splitlines()
                 if not re.match(r"^(Co-authored-by|Signed-off-by):", line, re.I)]
        text = "\n".join(lines).strip()
        if text:
            notes = text if len(text) <= 1200 else text[:1197].rstrip() + "..."
    version_info = {
        "version": str(version),
        "buildVersion": str(build),
        "date": date,
        "localizedDescription": notes,
        "downloadURL": download_url,
        "size": size,
        "sha256": digest.hexdigest(),
        "minOSVersion": str(min_os),
    }
    # The icon committed with this exact release (raw files are served per tag).
    icon_url = (
        f"https://raw.githubusercontent.com/{args.repo}/{quote(args.tag, safe='')}/"
        "MusicPracticeApp/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
    )
    # Screenshots committed with this release (MusicPracticeApp/Docs/Screenshots/*.jpg).
    shots_dir = os.path.join("MusicPracticeApp", "Docs", "Screenshots")
    screenshots = []
    if os.path.isdir(shots_dir):
        screenshots = [
            f"https://raw.githubusercontent.com/{args.repo}/{quote(args.tag, safe='')}/"
            f"MusicPracticeApp/Docs/Screenshots/{quote(name)}"
            for name in sorted(os.listdir(shots_dir)) if name.lower().endswith((".jpg", ".png"))
        ]
    app = {
        "beta": False,
        "name": "Music Practice",
        "bundleIdentifier": str(bundle_id),
        "developerName": "IStoleThis",
        "subtitle": "Split songs into instruments and play along",
        "localizedDescription": description,
        "category": "entertainment",
        "tintColor": "FF7845",
        "iconURL": icon_url,
        "versions": [version_info],
        "screenshots": screenshots,
        "screenshotURLs": screenshots,
        "appPermissions": {"entitlements": [], "privacy": privacy},
        # Compatibility fields used by older AltStore / SideStore versions.
        "version": str(version),
        "versionDate": date,
        "versionDescription": notes,
        "downloadURL": download_url,
        "size": size,
    }
    source = {
        "name": "Music Practice",
        "iconURL": icon_url,
        "tintColor": "FF7845",
        "nsfw": False,
        "identifier": "io.github.istolethis.music-practice",
        "subtitle": "Every new build of Music Practice",
        "description": description,
        "website": website,
        "apps": [app],
        "news": [],
    }

    with open(args.out, "w", encoding="utf-8") as output:
        json.dump(source, output, indent=2)
        output.write("\n")

    print(f"Manifest: {args.out}")
    print(f"App: {bundle_id} {version} ({build}), iOS {min_os}+")
    print(f"IPA: {filename} ({size} bytes)")
    print(f"SHA-256: {digest.hexdigest()}")
    print(f"Download: {download_url}")
    print(f"Icon: {icon_url}")


if __name__ == "__main__":
    main()
