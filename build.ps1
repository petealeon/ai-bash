#Requires -Version 5.1
<#
.SYNOPSIS
Builds AI BASH for Windows and packages it with SDL2.

.DESCRIPTION
Runs `odin build` for a 64-bit Windows GUI executable, copies the SDL2.dll
that ships in Odin's vendor\sdl2 directory next to it, and creates
dist\ai_bash-windows-x86_64.zip. Requires Odin (with its vendor\sdl2 folder)
on PATH and an MSVC build tools environment (link.exe on PATH).

Run from the repository root:
    .\build.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$OutDir = Join-Path $Root 'dist'
$StageDir = Join-Path $OutDir 'ai_bash-windows-x86_64'
$ZipPath = Join-Path $OutDir 'ai_bash-windows-x86_64.zip'

$OdinCmd = Get-Command odin -ErrorAction SilentlyContinue
if (-not $OdinCmd) {
    throw 'Odin was not found on PATH. Install Odin dev-2026-08 or newer and reopen your terminal.'
}
$OdinDir = Split-Path -Parent $OdinCmd.Source
$SDL2Dll = Join-Path $OdinDir 'vendor\sdl2\SDL2.dll'
if (-not (Test-Path -LiteralPath $SDL2Dll)) {
    throw "Could not find SDL2.dll at $SDL2Dll. Expected Odin's vendor\sdl2 folder next to odin.exe."
}

if (Test-Path -LiteralPath $OutDir) {
    Remove-Item -LiteralPath $OutDir -Recurse -Force
}
New-Item -ItemType Directory -Path $StageDir -Force | Out-Null

$ExePath = Join-Path $StageDir 'ai_bash.exe'

Write-Host 'Building ai_bash.exe...'
& odin build (Join-Path $Root 'src') -o:speed -out:$ExePath '-extra-linker-flags:/SUBSYSTEM:WINDOWS /ENTRY:mainCRTStartup'
if ($LASTEXITCODE -ne 0) {
    throw "Odin build failed with exit code $LASTEXITCODE."
}

Copy-Item -LiteralPath $SDL2Dll -Destination (Join-Path $StageDir 'SDL2.dll')
Copy-Item -LiteralPath (Join-Path $Root 'README.md') -Destination $StageDir
Copy-Item -LiteralPath (Join-Path $Root 'LICENSE') -Destination $StageDir

Write-Host 'Creating zip...'
Compress-Archive -Path (Join-Path $StageDir '*') -DestinationPath $ZipPath -Force

Write-Host "Built: $ZipPath"
