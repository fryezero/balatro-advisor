#!/usr/bin/env bash
set -euo pipefail

# Balatro Advisor — One-command installer for macOS (Apple Silicon & Intel) and Linux / Steam Deck (Proton)
#
# Installs:
#   1. Lovely Injector v0.10.0
#   2. Steamodded (smods) 26.1002.0 + DVPreview UIBox compatibility patch + Steam achievements enabled
#   3. Divvy's Preview (DVPreview) v4.1.2 (provides DV.SIM scoring simulator)
#   4. Balatro Advisor (mod/BalatroAdvisor)
#   5. macOS native launcher app (~/Applications/Balatro Modded.app)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

LOVELY_VERSION="v0.10.0"
SMODS_VERSION="26.1002.0"
DVPREVIEW_TAG="v4.1"
DVPREVIEW_ASSET="DVPreview_v4.1.2.zip"

GAME_DIR=""
MODS_DIR=""
ONLY_MOD=false
SKIP_LAUNCHER=false

usage() {
    cat <<'USAGE'
Usage: ./scripts/install.sh [options]

Options:
  --game-dir <path>   Override Balatro Steam game directory
  --mods-dir <path>   Override Balatro Mods directory
  --only-mod          Only install/update BalatroAdvisor (skip Lovely, Steamodded, DVPreview)
  --skip-launcher     (macOS) Skip creating ~/Applications/Balatro Modded.app
  -h, --help          Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --game-dir)      GAME_DIR="$2"; shift 2 ;;
        --mods-dir)      MODS_DIR="$2"; shift 2 ;;
        --only-mod)      ONLY_MOD=true; shift ;;
        --skip-launcher) SKIP_LAUNCHER=true; shift ;;
        -h|--help)       usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
    esac
done

OS="$(uname -s)"
ARCH="$(uname -m)"

find_steam_game_dir() {
    local candidates=()
    if [[ "$OS" == "Darwin" ]]; then
        candidates+=("$HOME/Library/Application Support/Steam")
    else
        candidates+=(
            "$HOME/.local/share/Steam"
            "$HOME/.steam/steam"
            "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
        )
    fi

    for steam_root in "${candidates[@]}"; do
        [[ -d "$steam_root" ]] || continue
        if [[ -d "$steam_root/steamapps/common/Balatro" ]]; then
            echo "$steam_root/steamapps/common/Balatro"
            return 0
        fi
        local vdf="$steam_root/steamapps/libraryfolders.vdf"
        if [[ -f "$vdf" ]]; then
            while IFS= read -r lib; do
                if [[ -d "$lib/steamapps/common/Balatro" ]]; then
                    echo "$lib/steamapps/common/Balatro"
                    return 0
                fi
            done < <(grep -E '"path"' "$vdf" | sed -E 's/.*"path"[[:space:]]+"([^"]+)".*/\1/')
        fi
    done
    return 1
}

find_mods_dir() {
    if [[ "$OS" == "Darwin" ]]; then
        echo "$HOME/Library/Application Support/Balatro/Mods"
        return 0
    fi
    # Linux / Steam Deck Proton prefix for Balatro (AppID 2379780)
    local steam_roots=(
        "$HOME/.local/share/Steam"
        "$HOME/.steam/steam"
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
    )
    for steam_root in "${steam_roots[@]}"; do
        local pfx="$steam_root/steamapps/compatdata/2379780/pfx/drive_c/users/steamuser/AppData/Roaming/Balatro"
        if [[ -d "$pfx" ]]; then
            echo "$pfx/Mods"
            return 0
        fi
    done
    # Fallback to default Steam location even if Balatro hasn't been launched yet
    echo "$HOME/.local/share/Steam/steamapps/compatdata/2379780/pfx/drive_c/users/steamuser/AppData/Roaming/Balatro/Mods"
}

if [[ -z "$GAME_DIR" ]]; then
    GAME_DIR="$(find_steam_game_dir || true)"
fi
if [[ -z "$MODS_DIR" ]]; then
    MODS_DIR="$(find_mods_dir)"
fi

echo "==> Platform: $OS ($ARCH)"
echo "==> Balatro game dir: ${GAME_DIR:-<not found>}"
echo "==> Balatro Mods dir: $MODS_DIR"

if [[ "$ONLY_MOD" == false && ( -z "$GAME_DIR" || ! -d "$GAME_DIR" ) ]]; then
    echo "ERROR: Could not locate Balatro Steam install directory." >&2
    echo "Pass it manually with: ./scripts/install.sh --game-dir \"/path/to/Balatro\"" >&2
    exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

mkdir -p "$MODS_DIR"

if [[ "$ONLY_MOD" == false ]]; then
    # ------------------------------------------------------------------
    # 1. Lovely Injector
    # ------------------------------------------------------------------
    if [[ "$OS" == "Darwin" ]]; then
        if [[ "$ARCH" == "arm64" || "$ARCH" == "aarch64" ]]; then
            LOVELY_ASSET="lovely-aarch64-apple-darwin.tar.gz"
        else
            LOVELY_ASSET="lovely-x86_64-apple-darwin.tar.gz"
        fi
        echo "==> Installing Lovely Injector $LOVELY_VERSION ($LOVELY_ASSET)..."
        curl -fsSL -o "$TMP_DIR/$LOVELY_ASSET" \
            "https://github.com/ethangreen-dev/lovely-injector/releases/download/$LOVELY_VERSION/$LOVELY_ASSET"
        tar -xzf "$TMP_DIR/$LOVELY_ASSET" -C "$GAME_DIR"
        chmod +x "$GAME_DIR/run_lovely_macos.sh" 2>/dev/null || true
        xattr -dr com.apple.quarantine "$GAME_DIR/liblovely.dylib" "$GAME_DIR/run_lovely_macos.sh" 2>/dev/null || true
    else
        # Steam on Linux/Steam Deck runs Balatro via Proton (Windows binary -> winmm.dll)
        LOVELY_ASSET="lovely-x86_64-pc-windows-msvc.zip"
        echo "==> Installing Lovely Injector $LOVELY_VERSION ($LOVELY_ASSET for Steam Proton)..."
        curl -fsSL -o "$TMP_DIR/$LOVELY_ASSET" \
            "https://github.com/ethangreen-dev/lovely-injector/releases/download/$LOVELY_VERSION/$LOVELY_ASSET"
        unzip -qo "$TMP_DIR/$LOVELY_ASSET" -d "$GAME_DIR"
    fi

    # ------------------------------------------------------------------
    # 2. Steamodded (smods)
    # ------------------------------------------------------------------
    echo "==> Installing Steamodded ($SMODS_VERSION)..."
    curl -fsSL -o "$TMP_DIR/smods.tar.gz" \
        "https://github.com/Steamodded/smods/archive/refs/tags/$SMODS_VERSION.tar.gz"
    mkdir -p "$TMP_DIR/smods_extract"
    tar -xzf "$TMP_DIR/smods.tar.gz" -C "$TMP_DIR/smods_extract"
    SMODS_EXTRACTED="$(find "$TMP_DIR/smods_extract" -mindepth 1 -maxdepth 1 -type d | head -n 1)"

    # Preserve existing smods/config.lua if present
    if [[ -f "$MODS_DIR/smods/config.lua" ]]; then
        cp "$MODS_DIR/smods/config.lua" "$TMP_DIR/smods_config.lua.bak"
    fi
    rm -rf "$MODS_DIR/smods"
    mv "$SMODS_EXTRACTED" "$MODS_DIR/smods"
    if [[ -f "$TMP_DIR/smods_config.lua.bak" ]]; then
        cp "$TMP_DIR/smods_config.lua.bak" "$MODS_DIR/smods/config.lua"
    fi

    # Patch smods/src/utils.lua (DVPreview UIBox nil-hole crash fix) & enable Steam achievements
    if command -v python3 >/dev/null 2>&1; then
        python3 "$SCRIPT_DIR/patch_smods.py" "$MODS_DIR/smods"
    else
        echo "WARNING: python3 not found; skipping smods utils.lua patch (see patches/smods-utils-nil-hole.patch)." >&2
    fi

    # ------------------------------------------------------------------
    # 3. Divvy's Preview (DVPreview)
    # ------------------------------------------------------------------
    echo "==> Installing Divvy's Preview ($DVPREVIEW_ASSET)..."
    curl -fsSL -o "$TMP_DIR/$DVPREVIEW_ASSET" \
        "https://github.com/DivvyCr/Balatro-Preview/releases/download/$DVPREVIEW_TAG/$DVPREVIEW_ASSET"
    rm -rf "$MODS_DIR/DVPreview"
    mkdir -p "$MODS_DIR/DVPreview"
    unzip -qo "$TMP_DIR/$DVPREVIEW_ASSET" -d "$MODS_DIR/DVPreview"
fi

# ------------------------------------------------------------------
# 4. Balatro Advisor
# ------------------------------------------------------------------
echo "==> Installing Balatro Advisor..."
rm -rf "$MODS_DIR/BalatroAdvisor"
mkdir -p "$MODS_DIR/BalatroAdvisor"
cp -R "$REPO_ROOT/mod/BalatroAdvisor/." "$MODS_DIR/BalatroAdvisor/"

# ------------------------------------------------------------------
# 5. macOS Launcher App
# ------------------------------------------------------------------
if [[ "$OS" == "Darwin" && "$SKIP_LAUNCHER" == false && -n "$GAME_DIR" && -d "$GAME_DIR/Balatro.app" ]]; then
    echo "==> Creating macOS launcher app..."
    bash "$SCRIPT_DIR/create_macos_launcher.sh" "$GAME_DIR"
fi

# ------------------------------------------------------------------
# Verification
# ------------------------------------------------------------------
echo ""
echo "==> Verifying installation..."
MISSING=0
for f in BalatroAdvisor.json config.lua main.lua fast_sim.lua advisor_engine.lua blind_advisor.lua consumable_advisor.lua shop_advisor.lua pack_advisor.lua quick_actions.lua; do
    if [[ ! -f "$MODS_DIR/BalatroAdvisor/$f" ]]; then
        echo "  [MISSING] $MODS_DIR/BalatroAdvisor/$f" >&2
        MISSING=1
    fi
done
if [[ "$ONLY_MOD" == false ]]; then
    [[ -d "$MODS_DIR/smods" ]] || { echo "  [MISSING] $MODS_DIR/smods" >&2; MISSING=1; }
    [[ -d "$MODS_DIR/DVPreview/lib" ]] || { echo "  [MISSING] $MODS_DIR/DVPreview/lib" >&2; MISSING=1; }
    if [[ "$OS" == "Darwin" ]]; then
        [[ -f "$GAME_DIR/liblovely.dylib" ]] || { echo "  [MISSING] $GAME_DIR/liblovely.dylib" >&2; MISSING=1; }
    else
        [[ -f "$GAME_DIR/winmm.dll" ]] || { echo "  [MISSING] $GAME_DIR/winmm.dll" >&2; MISSING=1; }
    fi
fi

if [[ "$MISSING" -ne 0 ]]; then
    echo "ERROR: Installation verification failed." >&2
    exit 1
fi

echo "SUCCESS! Balatro Advisor installed cleanly."
echo ""
if [[ "$OS" == "Darwin" ]]; then
    echo "How to launch on macOS:"
    echo "  • Open 'Balatro Modded' from Spotlight / Raycast / ~/Applications/Balatro Modded.app"
    echo "  • Or run: \"$GAME_DIR/run_lovely_macos.sh\""
    echo ""
    echo "Verify load in Lovely log:"
    echo "  $MODS_DIR/lovely/log/"
else
    echo "IMPORTANT for Steam on Linux / Steam Deck (Proton):"
    echo "  Set Balatro's Steam Launch Options to:"
    echo '    WINEDLLOVERRIDES="winmm=n,b" %command%'
    echo "  Then launch Balatro normally from Steam."
    echo ""
    echo "Verify load in Lovely log:"
    echo "  $MODS_DIR/lovely/log/"
fi
