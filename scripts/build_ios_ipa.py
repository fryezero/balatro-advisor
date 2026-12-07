#!/usr/bin/env python3
"""
Build a sideloadable iOS .ipa of Balatro with Balatro Advisor embedded natively.

Uses your legally owned Steam copy of Balatro (Balatro.love / Balatro.exe) plus
blake502/balatro-mobile-maker's official iOS LÖVE2D base IPA and mobile patches,
then embeds mod/BalatroAdvisor directly inside game.love (no Lovely/SMODS dylib
or jailbreak needed — works with Sideloadly, AltStore, SideStore, LiveContainer,
Feather, ESign, TrollStore, etc.).
"""

from __future__ import annotations

import argparse
import hashlib
import os
import plistlib
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

IOS_BASE_IPA_URL = (
    "https://github.com/blake502/balatro-apk-maker/releases/download/"
    "Additional-Tools-1.0/balatro-base.ipa"
)

DEFAULT_LOVE_CANDIDATES = [
    Path.home() / "Library/Application Support/Steam/steamapps/common/Balatro/Balatro.app/Contents/Resources/Balatro.love",
    Path.home() / ".local/share/Steam/steamapps/common/Balatro/Balatro.exe",
    Path("C:/Program Files (x86)/Steam/steamapps/common/Balatro/Balatro.exe"),
]

ADVISOR_FILES = [
    "fast_sim.lua",
    "advisor_engine.lua",
    "shop_advisor.lua",
    "consumable_advisor.lua",
    "pack_advisor.lua",
    "blind_advisor.lua",
    "quick_actions.lua",
    "main.lua",
    "config.lua",
]


def apply_line_patch(path: Path, needle: str, replacement: str, label: str) -> None:
    raw = path.read_bytes()
    # Preserve CRLF if present
    crlf = b"\r\n" in raw
    text = raw.decode("utf-8")
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if needle in line:
            lines[i] = replacement
            sep = "\r\n" if crlf else "\n"
            out = sep.join(lines) + (sep if text.endswith(("\n", "\r")) else "")
            path.write_bytes(out.encode("utf-8"))
            print(f"  [patch ok] {label} ({path.name}:{i + 1})")
            return
    raise RuntimeError(f"Patch target not found for {label} in {path}: {needle!r}")


def locate_balatro_love(explicit: str | None) -> Path:
    if explicit:
        p = Path(explicit).expanduser().resolve()
        if not p.is_file():
            raise FileNotFoundError(f"Balatro archive not found: {p}")
        return p
    for cand in DEFAULT_LOVE_CANDIDATES:
        if cand.is_file():
            return cand
    raise FileNotFoundError(
        "Could not find Steam Balatro.love / Balatro.exe automatically. "
        "Pass --love /path/to/Balatro.love"
    )


def ensure_base_ipa(cache_path: Path, explicit: str | None) -> Path:
    if explicit:
        p = Path(explicit).expanduser().resolve()
        if not p.is_file():
            raise FileNotFoundError(f"Base IPA not found: {p}")
        return p
    if cache_path.is_file() and cache_path.stat().st_size > 1_000_000:
        print(f"==> Using cached iOS base IPA: {cache_path}")
        return cache_path
    cache_path.parent.mkdir(parents=True, exist_ok=True)
    print(f"==> Downloading iOS base IPA from {IOS_BASE_IPA_URL}...")
    urllib.request.urlretrieve(IOS_BASE_IPA_URL, cache_path)
    if not cache_path.is_file() or cache_path.stat().st_size < 1_000_000:
        raise RuntimeError("Downloaded balatro-base.ipa looks invalid or empty")
    return cache_path


def patch_game_tree(game_dir: Path, mod_dir: Path, disable_crt: bool = False) -> None:
    print("==> Applying iOS mobile compatibility patches (from balatro-mobile-maker)...")

    # 1. Mobile OS compatibility in globals.lua (removes mobile exit loadstring)
    apply_line_patch(
        game_dir / "globals.lua",
        "loadstring",
        "\n".join(
            [
                "    -- Removed 'loadstring' line which generated lua code that exited upon starting on mobile",
                "    if love.system.getOS() == 'Android' or love.system.getOS() == 'iOS' then",
                "        self.F_SAVE_TIMER = 5",
                "        self.F_DISCORD = true",
                "        self.F_NO_ACHIEVEMENTS = true",
                "        self.F_CRASH_REPORTS = false",
                "        self.F_SOUND_THREAD = true",
                "        self.F_VIDEO_SETTINGS = false",
                "        self.F_ENGLISH_ONLY = false",
                "        self.F_QUIT_BUTTON = false",
                "    end",
            ]
        ),
        "globals.lua mobile OS support",
    )

    # 2. On-screen touch keyboard, landscape lock, and iOS High-DPI in button_callbacks.lua
    apply_line_patch(
        game_dir / "functions/button_callbacks.lua",
        "G.CONTROLLER.text_input_hook == e and G.CONTROLLER.HID.controller",
        "  if G.CONTROLLER.text_input_hook == e and (G.CONTROLLER.HID.controller or G.CONTROLLER.HID.touch) then",
        "button_callbacks.lua touch keyboard",
    )
    apply_line_patch(
        game_dir / "functions/button_callbacks.lua",
        "resizable = true,",
        "    resizable = not (love.system.getOS() == 'Android' or love.system.getOS() == 'iOS'),",
        "button_callbacks.lua landscape orientation",
    )
    apply_line_patch(
        game_dir / "functions/button_callbacks.lua",
        "highdpi = (love.system.getOS() == 'OS X')",
        "    highdpi = (love.system.getOS() == 'OS X' or love.system.getOS() == 'Android' or love.system.getOS() == 'iOS')",
        "button_callbacks.lua iOS high-DPI",
    )

    # 3. OpenGL ES flame shader highp-local fix (keep LÖVE's default precision & effect() signature
    #    intact so Apple's strict GLSL ES compiler never hits parameter-precision mismatch on effect()!)
    flame_path = game_dir / "resources/shaders/flame.fs"
    flame_txt = flame_path.read_text(encoding="utf-8")
    flame_replacements = [
        ("    vec2 uv = ", "    MY_HIGHP_OR_MEDIUMP vec2 uv = "),
        ("    vec2 floored_uv = ", "    MY_HIGHP_OR_MEDIUMP vec2 floored_uv = "),
        ("    vec2 uv_scaled_centered = ", "    MY_HIGHP_OR_MEDIUMP vec2 uv_scaled_centered = "),
        ("    vec2 flame_up_vec = ", "    MY_HIGHP_OR_MEDIUMP vec2 flame_up_vec = "),
        ("    float scale_fac = ", "    MY_HIGHP_OR_MEDIUMP float scale_fac = "),
        ("    vec2 sv = ", "    MY_HIGHP_OR_MEDIUMP vec2 sv = "),
        ("    float speed = ", "    MY_HIGHP_OR_MEDIUMP float speed = "),
        ("\tvec2 sv2 = ", "\tMY_HIGHP_OR_MEDIUMP vec2 sv2 = "),
        ("\tfloat smoke_res = ", "\tMY_HIGHP_OR_MEDIUMP float smoke_res = "),
    ]
    replaced_n = 0
    for old, new in flame_replacements:
        if old in flame_txt:
            flame_txt = flame_txt.replace(old, new, 1)
            replaced_n += 1
    if replaced_n < 5:
        raise RuntimeError(f"Unexpected flame.fs layout (only matched {replaced_n} lines)")
    flame_path.write_text(flame_txt, encoding="utf-8")
    print(f"  [patch ok] flame.fs GLES highp locals ({replaced_n} vars, effect() signature preserved)")

    # 4. conf.lua high-DPI scaling
    apply_line_patch(
        game_dir / "conf.lua",
        "t.window.width = 0",
        "\tt.window.width = 0\n\tt.window.usedpiscale = false",
        "conf.lua usedpiscale=false",
    )

    # 5. main.lua refresh-rate FPS cap (60Hz/120Hz ProMotion) + Balatro Advisor standalone bootstrap
    apply_line_patch(
        game_dir / "main.lua",
        "G.FPS_CAP = G.FPS_CAP or",
        "\t\tG.FPS_CAP = G.FPS_CAP or select(3, love.window.getMode())['refreshrate']",
        "main.lua refresh-rate FPS cap",
    )
    apply_line_patch(
        game_dir / "main.lua",
        "love.mouse.setVisible(false)",
        "\n".join(
            [
                "\tlove.mouse.setVisible(false)",
                "\t-- Balatro Advisor v5.0.0 (embedded standalone)",
                "\tdo",
                "\t\tlocal ok, err = pcall(function()",
                "\t\t\tlocal fn, lerr = love.filesystem.load('BalatroAdvisor/main.lua')",
                "\t\t\tif not fn then error(lerr) end",
                "\t\t\tfn()",
                "\t\tend)",
                "\t\tif not ok then",
                "\t\t\tprint('[BalatroAdvisor] Bootstrap error: ' .. tostring(err))",
                "\t\tend",
                "\tend",
            ]
        ),
        "main.lua BalatroAdvisor bootstrap",
    )

    if disable_crt:
        apply_line_patch(game_dir / "globals.lua", "crt = ", "            crt = 0,", "globals.lua disable CRT")
        apply_line_patch(game_dir / "game.lua", "G.SHADERS['CRT'])", "", "game.lua disable CRT shader")

    # 6. Copy Balatro Advisor modules into game.love/BalatroAdvisor/
    dest_mod = game_dir / "BalatroAdvisor"
    dest_mod.mkdir(parents=True, exist_ok=True)
    for fname in ADVISOR_FILES:
        src = mod_dir / fname
        if not src.is_file():
            raise FileNotFoundError(f"Missing advisor module: {src}")
        shutil.copy2(src, dest_mod / fname)
    print(f"==> Embedded {len(ADVISOR_FILES)} Balatro Advisor modules into game.love/BalatroAdvisor/")


def pack_love(game_dir: Path, out_love: Path) -> None:
    print(f"==> Packing patched game.love -> {out_love}")
    with zipfile.ZipFile(out_love, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for root, dirs, files in os.walk(game_dir):
            dirs.sort()
            files.sort()
            for fname in files:
                full = Path(root) / fname
                rel = full.relative_to(game_dir).as_posix()
                zf.write(full, rel)


def build_ipa(
    base_ipa: Path,
    game_love: Path,
    out_ipa: Path,
    display_name: str | None = None,
    bundle_id: str | None = None,
) -> None:
    print(f"==> Building iOS IPA -> {out_ipa}")
    out_ipa.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(base_ipa, "r") as zin, zipfile.ZipFile(
        out_ipa, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6
    ) as zout:
        for item in zin.infolist():
            # Drop stale code signature & any pre-existing game.love so sideloaders re-sign cleanly
            if item.filename.startswith("Payload/Balatro.app/_CodeSignature"):
                continue
            if item.filename == "Payload/Balatro.app/game.love":
                continue

            data = zin.read(item.filename)
            if item.filename == "Payload/Balatro.app/Info.plist" and (display_name or bundle_id):
                pl = plistlib.loads(data)
                if display_name:
                    pl["CFBundleDisplayName"] = display_name
                    pl["CFBundleName"] = display_name
                if bundle_id:
                    pl["CFBundleIdentifier"] = bundle_id
                data = plistlib.dumps(pl, fmt=plistlib.FMT_BINARY)

            # Preserve exact ZipInfo metadata (especially Unix executable bit 0755 on Payload/Balatro.app/Balatro)
            new_info = zipfile.ZipInfo(filename=item.filename, date_time=item.date_time)
            new_info.compress_type = item.compress_type
            new_info.external_attr = item.external_attr
            new_info.internal_attr = item.internal_attr
            new_info.create_system = item.create_system
            zout.writestr(new_info, data)

        # Store game.love (STORED avoids double-compressing an already-zipped archive & loads faster on iPhone!)
        love_info = zipfile.ZipInfo(filename="Payload/Balatro.app/game.love")
        love_info.compress_type = zipfile.ZIP_STORED
        love_info.external_attr = 0o644 << 16
        zout.writestr(love_info, game_love.read_bytes())


def sha256_of(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent
    ap = argparse.ArgumentParser(description="Build sideloadable iOS Balatro IPA with Balatro Advisor")
    ap.add_argument("--love", help="Path to Steam Balatro.love or Balatro.exe (auto-detected if omitted)")
    ap.add_argument("--mod-dir", default=str(repo_root / "mod/BalatroAdvisor"), help="Path to mod/BalatroAdvisor")
    ap.add_argument("--base-ipa", help="Path to cached balatro-base.ipa (downloaded automatically if omitted)")
    ap.add_argument("--out", default=str(repo_root / "Balatro-Advisor.ipa"), help="Output .ipa path")
    ap.add_argument("--out-love", help="Optional path to also save the patched game.love for desktop testing")
    ap.add_argument("--display-name", default="Balatro Advisor", help="iOS Home Screen app name")
    ap.add_argument("--bundle-id", default="org.htf65jud.balatro.advisor", help="iOS CFBundleIdentifier")
    ap.add_argument("--disable-crt", action="store_true", help="Disable CRT shader")
    args = ap.parse_args()

    love_src = locate_balatro_love(args.love)
    mod_dir = Path(args.mod_dir).expanduser().resolve()
    out_ipa = Path(args.out).expanduser().resolve()
    cache_ipa = Path(tempfile.gettempdir()) / "balatro-ios-cache/balatro-base.ipa"
    base_ipa = ensure_base_ipa(cache_ipa, args.base_ipa)

    print(f"==> Source game: {love_src}")
    print(f"==> Advisor mod: {mod_dir}")

    with tempfile.TemporaryDirectory(prefix="balatro-ios-work-") as tmp:
        work = Path(tmp)
        game_dir = work / "Balatro"
        print("==> Extracting game archive...")
        with zipfile.ZipFile(love_src, "r") as zf:
            zf.extractall(game_dir)

        patch_game_tree(game_dir, mod_dir, disable_crt=args.disable_crt)

        game_love = work / "game.love"
        pack_love(game_dir, game_love)

        if args.out_love:
            out_love_path = Path(args.out_love).expanduser().resolve()
            out_love_path.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(game_love, out_love_path)
            print(f"==> Saved patched game.love -> {out_love_path}")

        build_ipa(
            base_ipa=base_ipa,
            game_love=game_love,
            out_ipa=out_ipa,
            display_name=args.display_name,
            bundle_id=args.bundle_id,
        )

    size_mb = out_ipa.stat().st_size / (1024 * 1024)
    print(f"\nSUCCESS! Built {out_ipa} ({size_mb:.1f} MB)")
    print(f"SHA256: {sha256_of(out_ipa)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
