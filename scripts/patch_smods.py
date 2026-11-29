#!/usr/bin/env python3
"""
Idempotent post-install patcher for Steamodded (smods):
1. Fixes a nil-hole crash in G.FUNCS.SMODS_scoring_calculation_function (src/utils.lua)
   when DVPreview adds an extra preview row to the scoring sidebar
   ("engine/ui.lua:574: attempt to index field 'T' (a nil value)").
2. Ensures Steam achievements remain enabled (["achievements"] = 2) in config.lua.
"""

from pathlib import Path
import re
import sys

OLD_BLOCK = """        e.children[1].children[2]:remove()
        e.children[1].children[2] = nil
        if G.GAME.current_scoring_calculation.replace_ui then
            e.children[1].UIBox:add_child(G.GAME.current_scoring_calculation:replace_ui(), e.children[1])
        else
            e.children[1].UIBox:add_child(SMODS.GUI.hand_chips_container(scale), e.children[1])
        end"""

NEW_BLOCK = """        local parent = e.children[1]
        parent.children[2]:remove()
        table.remove(parent.children, 2)
        local new_ui = G.GAME.current_scoring_calculation.replace_ui and G.GAME.current_scoring_calculation:replace_ui() or SMODS.GUI.hand_chips_container(scale)
        parent.UIBox:set_parent_child(new_ui, parent)
        table.insert(parent.children, 2, table.remove(parent.children))
        parent.UIBox:recalculate()"""


def patch_utils(smods_dir: Path) -> None:
    utils_path = smods_dir / "src" / "utils.lua"
    if not utils_path.is_file():
        print(f"[patch_smods] WARNING: {utils_path} not found; skipping utils.lua patch.")
        return

    text = utils_path.read_text(encoding="utf-8")
    normalized = text.replace("\r\n", "\n")

    if NEW_BLOCK in normalized:
        print("[patch_smods] src/utils.lua already patched.")
        return

    if OLD_BLOCK in normalized:
        updated = normalized.replace(OLD_BLOCK, NEW_BLOCK, 1)
        utils_path.write_text(updated, encoding="utf-8")
        print("[patch_smods] Patched src/utils.lua (fixed DVPreview UIBox nil-hole crash).")
    else:
        print(
            "[patch_smods] NOTE: Expected Steamodded 26.1002.0 block not found in src/utils.lua "
            "(likely a newer Steamodded version where it is already fixed)."
        )


def ensure_achievements_config(smods_dir: Path) -> None:
    cfg_path = smods_dir / "config.lua"
    if not cfg_path.is_file():
        cfg_path.write_text(
            'return {\n'
            '    ["no_mod_badges"] = false,\n'
            '    ["graphics_mipmap_level"] = 3,\n'
            '    ["graphics_mipmap_level_options"] = {0, 2, 4, 8},\n'
            '    ["achievements"] = 2,\n'
            '    ["seeded_unlocks"] = false,\n'
            '}\n',
            encoding="utf-8",
        )
        print("[patch_smods] Created smods/config.lua with achievements enabled (= 2).")
        return

    text = cfg_path.read_text(encoding="utf-8")
    if re.search(r'\["achievements"\]\s*=\s*2\b', text):
        print("[patch_smods] smods/config.lua already has achievements = 2.")
        return

    if re.search(r'\["achievements"\]\s*=\s*\d+', text):
        updated = re.sub(r'(\["achievements"\]\s*=\s*)\d+', r"\g<1>2", text)
    else:
        updated = re.sub(r"\}\s*$", '    ["achievements"] = 2,\n}\n', text)
    cfg_path.write_text(updated, encoding="utf-8")
    print("[patch_smods] Updated smods/config.lua to set achievements = 2.")


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: patch_smods.py <path-to-smods-dir>", file=sys.stderr)
        return 1
    smods_dir = Path(sys.argv[1]).expanduser().resolve()
    if not smods_dir.is_dir():
        print(f"[patch_smods] ERROR: smods directory not found: {smods_dir}", file=sys.stderr)
        return 1
    patch_utils(smods_dir)
    ensure_achievements_config(smods_dir)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
