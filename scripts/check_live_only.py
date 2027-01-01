#!/usr/bin/env python3
"""Keep the backend-only branch free of production demo state."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
forbidden_paths = (
    "lib/main_preview.dart", "lib/app/router.dart",
    "assets/avatars", "assets/room_gifs",
    ".github/workflows/android-offline-preview.yml",
)
forbidden_tokens = (
    "SadaApp.preview", "DemoRoom", "DemoActivity", "demoAvatarFor",
    "RoomGifPicker.offline", "PreviewRoomCreation", "RoomStandings.preview",
    "DemoNote", "SADAFM_ANDROID_PREVIEW", "asset:assets/avatars/",
)
errors = [p for p in forbidden_paths if (root / p).exists()]
for path in (root / "lib").rglob("*.dart"):
    for token in forbidden_tokens:
        if token in path.read_text():
            errors.append(f"{path.relative_to(root)}: {token}")
if errors:
    print("Backend-only branch contains preview code:", *errors, sep="\n", file=sys.stderr)
    sys.exit(1)
print("PASS: only backend-backed runtime routes and data adapters.")
