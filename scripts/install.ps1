<#
.SYNOPSIS
    One-command Windows installer for Balatro Advisor and all dependencies.

.DESCRIPTION
    Installs:
      1. Lovely Injector v0.10.0 (winmm.dll into Balatro Steam directory)
      2. Steamodded (smods) 26.1002.0 + DVPreview UIBox compatibility patch + Steam achievements enabled
      3. Divvy's Preview (DVPreview) v4.1.2 (provides DV.SIM scoring simulator)
      4. Balatro Advisor (mod\BalatroAdvisor)

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1 -OnlyMod
#>

[CmdletBinding()]
param(
    [string]$GameDir = "",
    [string]$ModsDir = "",
    [switch]$OnlyMod
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir

$LovelyVersion = "v0.10.0"
$LovelyAsset = "lovely-x86_64-pc-windows-msvc.zip"
$SmodsVersion = "26.1002.0"
$DvPreviewTag = "v4.1"
$DvPreviewAsset = "DVPreview_v4.1.2.zip"

function Find-BalatroGameDir {
    $steamCandidates = @()

    # Check registry for Steam install path
    foreach ($regPath in @("HKCU:\Software\Valve\Steam", "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam", "HKLM:\SOFTWARE\Valve\Steam")) {
        if (Test-Path $regPath) {
            $props = Get-ItemProperty $regPath -ErrorAction SilentlyContinue
            if ($props.SteamPath) { $steamCandidates += $props.SteamPath }
            if ($props.InstallPath) { $steamCandidates += $props.InstallPath }
        }
    }

    $steamCandidates += @(
        "${env:ProgramFiles(x86)}\Steam",
        "$env:ProgramFiles\Steam",
        "C:\Steam",
        "D:\Steam",
        "D:\SteamLibrary"
    )

    foreach ($root in ($steamCandidates | Select-Object -Unique)) {
        if (-not $root -or -not (Test-Path $root)) { continue }
        $direct = Join-Path $root "steamapps\common\Balatro"
        if (Test-Path (Join-Path $direct "Balatro.exe")) {
            return $direct
        }
        $vdf = Join-Path $root "steamapps\libraryfolders.vdf"
        if (Test-Path $vdf) {
            $content = Get-Content $vdf -Raw
            $matches = [regex]::Matches($content, '"path"\s+"([^"]+)"')
            foreach ($m in $matches) {
                $lib = $m.Groups[1].Value -replace '\\\\', '\'
                $cand = Join-Path $lib "steamapps\common\Balatro"
                if (Test-Path (Join-Path $cand "Balatro.exe")) {
                    return $cand
                }
            }
        }
    }
    return ""
}

function Patch-Steamodded {
    param([string]$SmodsDir)

    # 1. Patch src\utils.lua (DVPreview UIBox nil-hole crash fix)
    $utilsPath = Join-Path $SmodsDir "src\utils.lua"
    if (Test-Path $utilsPath) {
        $text = [System.IO.File]::ReadAllText($utilsPath).Replace("`r`n", "`n")
        $oldBlock = @"
        e.children[1].children[2]:remove()
        e.children[1].children[2] = nil
        if G.GAME.current_scoring_calculation.replace_ui then
            e.children[1].UIBox:add_child(G.GAME.current_scoring_calculation:replace_ui(), e.children[1])
        else
            e.children[1].UIBox:add_child(SMODS.GUI.hand_chips_container(scale), e.children[1])
        end
"@.Replace("`r`n", "`n")

        $newBlock = @"
        local parent = e.children[1]
        parent.children[2]:remove()
        table.remove(parent.children, 2)
        local new_ui = G.GAME.current_scoring_calculation.replace_ui and G.GAME.current_scoring_calculation:replace_ui() or SMODS.GUI.hand_chips_container(scale)
        parent.UIBox:set_parent_child(new_ui, parent)
        table.insert(parent.children, 2, table.remove(parent.children))
        parent.UIBox:recalculate()
"@.Replace("`r`n", "`n")

        if ($text.Contains($newBlock)) {
            Write-Host "[patch_smods] src\utils.lua already patched."
        } elseif ($text.Contains($oldBlock)) {
            $updated = $text.Replace($oldBlock, $newBlock)
            [System.IO.File]::WriteAllText($utilsPath, $updated, [System.Text.UTF8Encoding]::new($false))
            Write-Host "[patch_smods] Patched src\utils.lua (fixed DVPreview UIBox nil-hole crash)."
        } else {
            Write-Host "[patch_smods] NOTE: Expected Steamodded 26.1002.0 block not found in src\utils.lua."
        }
    }

    # 2. Ensure Steam achievements are enabled (["achievements"] = 2)
    $cfgPath = Join-Path $SmodsDir "config.lua"
    if (-not (Test-Path $cfgPath)) {
        $defaultCfg = @"
return {
    ["no_mod_badges"] = false,
    ["graphics_mipmap_level"] = 3,
    ["graphics_mipmap_level_options"] = {0, 2, 4, 8},
    ["achievements"] = 2,
    ["seeded_unlocks"] = false,
}
"@
        [System.IO.File]::WriteAllText($cfgPath, $defaultCfg, [System.Text.UTF8Encoding]::new($false))
        Write-Host "[patch_smods] Created smods\config.lua with achievements = 2."
    } else {
        $cfgText = [System.IO.File]::ReadAllText($cfgPath)
        if ($cfgText -notmatch '\["achievements"\]\s*=\s*2\b') {
            if ($cfgText -match '\["achievements"\]\s*=\s*\d+') {
                $cfgText = [regex]::Replace($cfgText, '(\["achievements"\]\s*=\s*)\d+', '${1}2')
            } else {
                $cfgText = [regex]::Replace($cfgText, '\}\s*$', "    [`"achievements`"] = 2,`n}`n")
            }
            [System.IO.File]::WriteAllText($cfgPath, $cfgText, [System.Text.UTF8Encoding]::new($false))
            Write-Host "[patch_smods] Updated smods\config.lua to set achievements = 2."
        }
    }
}

if (-not $GameDir) {
    $GameDir = Find-BalatroGameDir
}
if (-not $ModsDir) {
    $ModsDir = Join-Path $env:APPDATA "Balatro\Mods"
}

Write-Host "==> Platform: Windows"
Write-Host "==> Balatro game dir: $(if ($GameDir) { $GameDir } else { '<not found>' })"
Write-Host "==> Balatro Mods dir: $ModsDir"

if (-not $OnlyMod -and (-not $GameDir -or -not (Test-Path $GameDir))) {
    Write-Error "Could not locate Balatro Steam install directory. Pass it with: -GameDir 'C:\Path\To\Balatro'"
    exit 1
}

$TmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("balatro-advisor-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $TmpDir -Force | Out-Null
New-Item -ItemType Directory -Path $ModsDir -Force | Out-Null

try {
    if (-not $OnlyMod) {
        # 1. Lovely Injector
        Write-Host "==> Installing Lovely Injector $LovelyVersion ($LovelyAsset)..."
        $lovelyZip = Join-Path $TmpDir $LovelyAsset
        Invoke-WebRequest -Uri "https://github.com/ethangreen-dev/lovely-injector/releases/download/$LovelyVersion/$LovelyAsset" -OutFile $lovelyZip
        Expand-Archive -Path $lovelyZip -DestinationPath $GameDir -Force

        # 2. Steamodded (smods)
        Write-Host "==> Installing Steamodded ($SmodsVersion)..."
        $smodsZip = Join-Path $TmpDir "smods.zip"
        $smodsExtract = Join-Path $TmpDir "smods_extract"
        Invoke-WebRequest -Uri "https://github.com/Steamodded/smods/archive/refs/tags/$SmodsVersion.zip" -OutFile $smodsZip
        Expand-Archive -Path $smodsZip -DestinationPath $smodsExtract -Force
        $extractedFolder = Get-ChildItem -Path $smodsExtract -Directory | Select-Object -First 1

        $smodsDest = Join-Path $ModsDir "smods"
        $cfgBackup = Join-Path $TmpDir "smods_config.lua.bak"
        if (Test-Path (Join-Path $smodsDest "config.lua")) {
            Copy-Item (Join-Path $smodsDest "config.lua") $cfgBackup -Force
        }
        if (Test-Path $smodsDest) {
            Remove-Item $smodsDest -Recurse -Force
        }
        Move-Item $extractedFolder.FullName $smodsDest
        if (Test-Path $cfgBackup) {
            Copy-Item $cfgBackup (Join-Path $smodsDest "config.lua") -Force
        }

        Patch-Steamodded -SmodsDir $smodsDest

        # 3. Divvy's Preview (DVPreview)
        Write-Host "==> Installing Divvy's Preview ($DvPreviewAsset)..."
        $dvZip = Join-Path $TmpDir $DvPreviewAsset
        $dvDest = Join-Path $ModsDir "DVPreview"
        Invoke-WebRequest -Uri "https://github.com/DivvyCr/Balatro-Preview/releases/download/$DvPreviewTag/$DvPreviewAsset" -OutFile $dvZip
        if (Test-Path $dvDest) {
            Remove-Item $dvDest -Recurse -Force
        }
        New-Item -ItemType Directory -Path $dvDest -Force | Out-Null
        Expand-Archive -Path $dvZip -DestinationPath $dvDest -Force
    }

    # 4. Balatro Advisor
    Write-Host "==> Installing Balatro Advisor..."
    $advisorDest = Join-Path $ModsDir "BalatroAdvisor"
    if (Test-Path $advisorDest) {
        Remove-Item $advisorDest -Recurse -Force
    }
    Copy-Item (Join-Path $RepoRoot "mod\BalatroAdvisor") $advisorDest -Recurse -Force

    # Verification
    Write-Host ""
    Write-Host "==> Verifying installation..."
    $required = @("BalatroAdvisor.json", "config.lua", "main.lua", "fast_sim.lua", "advisor_engine.lua", "blind_advisor.lua", "consumable_advisor.lua", "shop_advisor.lua", "pack_advisor.lua", "quick_actions.lua")
    foreach ($f in $required) {
        if (-not (Test-Path (Join-Path $advisorDest $f))) {
            throw "Missing required file: $(Join-Path $advisorDest $f)"
        }
    }
    if (-not $OnlyMod) {
        if (-not (Test-Path (Join-Path $GameDir "winmm.dll"))) { throw "Missing Lovely winmm.dll in $GameDir" }
        if (-not (Test-Path (Join-Path $ModsDir "smods\src\utils.lua"))) { throw "Missing Steamodded in $ModsDir\smods" }
        if (-not (Test-Path (Join-Path $ModsDir "DVPreview\lib"))) { throw "Missing DVPreview in $ModsDir\DVPreview" }
    }

    Write-Host "SUCCESS! Balatro Advisor installed cleanly." -ForegroundColor Green
    Write-Host ""
    Write-Host "Launch Balatro normally from Steam!"
    Write-Host "Verify load in Lovely log: $ModsDir\lovely\log\"
}
finally {
    if (Test-Path $TmpDir) {
        Remove-Item $TmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
