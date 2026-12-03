# Agent Installation & Maintenance Runbook

If a user pointed you to this repository and asked you to install **Balatro Advisor** on their machine, follow these exact steps.

## 1. Detect OS and Run the Installer

### macOS (Apple Silicon & Intel) or Linux / Steam Deck (Steam Proton)
```bash
git clone https://github.com/fryezero/balatro-advisor.git
cd balatro-advisor
chmod +x scripts/install.sh scripts/create_macos_launcher.sh
./scripts/install.sh
```

- The script auto-discovers Balatro across Steam's `libraryfolders.vdf`. If Balatro is in a non-standard directory, pass `--game-dir "/path/to/Balatro"`.
- On **macOS**, it installs:
  - Lovely Injector `v0.10.0` (`liblovely.dylib` + `run_lovely_macos.sh`, clears `com.apple.quarantine`)
  - Steamodded `26.1002.0` + `patches/smods-utils-nil-hole.patch` + `["achievements"] = 2` in `smods/config.lua`
  - Divvy's Preview `v4.1.2` (`DVPreview/`, required for `DV.SIM.run`)
  - `BalatroAdvisor/` (`mod/BalatroAdvisor/*`)
  - `~/Applications/Balatro Modded.app` (Spotlight/Raycast-indexed, auto-starts Steam in background, no Terminal window)
- On **Linux / Steam Deck (Proton)**, it installs Lovely's `winmm.dll` into the Balatro game directory and mods into Steam's Proton prefix (`compatdata/2379780/.../AppData/Roaming/Balatro/Mods`). Remind the user to set Balatro's Steam Launch Options to:
  ```
  WINEDLLOVERRIDES="winmm=n,b" %command%
  ```

### Windows (PowerShell)
```powershell
git clone https://github.com/fryezero/balatro-advisor.git
cd balatro-advisor
powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1
```
- Pure PowerShell (no Python required). Auto-discovers Steam via registry + `libraryfolders.vdf`, installs Lovely `v0.10.0` (`winmm.dll`), Steamodded `26.1002.0` + `utils.lua` crash patch + Steam achievements enabled, `DVPreview v4.1.2`, and `BalatroAdvisor`.
- If Balatro is in a custom path, pass `-GameDir "D:\Games\Balatro"`.

### Updating Only `BalatroAdvisor` (Dependencies Already Installed)
- macOS / Linux: `./scripts/install.sh --only-mod`
- Windows: `powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1 -OnlyMod`

## 2. Verify the Installation

1. **Close any running Balatro instance** before launching so Lovely loads the new files.
2. **Launch Balatro**:
   - **macOS:** `open "$HOME/Applications/Balatro Modded.app"` (do NOT launch via Steam's Play button on macOS — macOS SIP/Steam strips `DYLD_INSERT_LIBRARIES`).
   - **Windows / Linux (Proton):** Launch Balatro normally via Steam (`steam://rungameid/2379780`).
3. **Wait ~5 seconds** and check the newest Lovely log file:
   - **macOS:** `~/Library/Application Support/Balatro/Mods/lovely/log/`
   - **Windows:** `%APPDATA%\Balatro\Mods\lovely\log\`
   - **Linux (Proton):** `~/.local/share/Steam/steamapps/compatdata/2379780/pfx/drive_c/users/steamuser/AppData/Roaming/Balatro/Mods/lovely/log/`
4. **Confirm this line appears with zero errors:**
   ```
   Balatro Advisor v3.3 loaded (all 15 decks + higher stakes + FastSim + quick actions + Dagger feeding)!
   ```

## 3. Common Pitfalls Already Handled by the Installer

- **Crash on entering a run (`engine/ui.lua:574: attempt to index field 'T' (a nil value)`):** Caused by an interaction between Steamodded `26.1002.0`'s `G.FUNCS.SMODS_scoring_calculation_function` and `DVPreview`'s extra sidebar preview row. Both `install.sh` (`scripts/patch_smods.py`) and `install.ps1` apply `patches/smods-utils-nil-hole.patch` automatically.
- **Lovely `v0.10.0` DLL name on Windows/Proton:** Lovely `v0.10.0` uses `winmm.dll` (not the older `version.dll`). Do not set `WINEDLLOVERRIDES="version=n,b"` — use `winmm=n,b`.
- **DVPreview archive layout:** `DVPreview_v4.1.2.zip` contains loose `lib/`, `lovely/`, `src/` folders (no outer directory), so it must be extracted into `Mods/DVPreview/` rather than `Mods/`.
- **Steam Achievements:** `smods/config.lua` is configured with `["achievements"] = 2` so modded runs still earn Steam achievements.
