#!/usr/bin/env python3
import argparse
import datetime as dt
import json
import re
from pathlib import Path


SOURCE_RELEASE_TAG = "ios-source"
APP_BUNDLE_ID = "app.intermusic.ios"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ipa", required=True, type=Path)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--repository", required=True)
    parser.add_argument("--build-number", required=True)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    match = re.fullmatch(r"ios-v(.+)", args.tag)
    if not match:
        parser.error("--tag must use the ios-v<version> format")
    if not re.fullmatch(r"[^/]+/[^/]+", args.repository):
        parser.error("--repository must use the owner/name format")
    if not args.ipa.is_file():
        parser.error(f"IPA not found: {args.ipa}")

    version = match.group(1)
    release_base = f"https://github.com/{args.repository}/releases"
    icon_url = (
        f"{release_base}/download/{SOURCE_RELEASE_TAG}/InterMusic-icon.png"
    )
    ipa_url = f"{release_base}/download/{args.tag}/InterMusic.ipa"
    app = {
        "name": "InterMusic",
        "bundleIdentifier": APP_BUNDLE_ID,
        "developerName": "InterMusic",
        "subtitle": "La musique, à toi.",
        "localizedDescription": (
            "Découvre des albums et des artistes, recherche des morceaux, "
            "garde tes favoris et écoute leurs extraits."
        ),
        "iconURL": icon_url,
        "tintColor": "#E04F33",
        "category": "entertainment",
        "versions": [
            {
                "version": version,
                "buildVersion": args.build_number,
                "date": dt.datetime.now(dt.timezone.utc)
                .replace(microsecond=0)
                .isoformat()
                .replace("+00:00", "Z"),
                "localizedDescription": "Version iOS initiale.",
                "downloadURL": ipa_url,
                "size": args.ipa.stat().st_size,
                "minOSVersion": "17.0",
            }
        ],
        "appPermissions": {"entitlements": [], "privacy": {}},
    }
    source = {
        "name": "InterMusic",
        "subtitle": "Une écoute simple, sans bruit autour.",
        "description": "InterMusic pour iPhone et iPad.",
        "iconURL": icon_url,
        "tintColor": "#E04F33",
        "apps": [app],
        "news": [],
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(source, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
