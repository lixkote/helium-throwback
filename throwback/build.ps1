# builds helium throwback on win11 x64
#   .\throwback\build.ps1 -Setup     first time, elevated (vs, sdk, python, 7zip)
#   .\throwback\build.ps1            build, run again to continue if it stopped
param(
    [string]$Root = "$env:SystemDrive\ht",
    [switch]$Setup,
    [switch]$Clean,
    [int]$Jobs
)
$ErrorActionPreference = 'Stop'

# helium-windows commit this was made against
$HwCommit = 'a2c0cdd211aee6263fe5c26de1af7702d48d2a2a'
$Fork = Split-Path -Parent $PSScriptRoot
$Hw = Join-Path $Root 'helium-windows'
$Core = Join-Path $Hw 'helium-chromium'
$Src = Join-Path $Hw 'build\src'
$Ninja = Join-Path $Src 'out\Default\build.ninja'

function Run {
    # native stderr is not an error
    $ErrorActionPreference = 'Continue'
    & $args[0] @($args | Select-Object -Skip 1)
    if ($LASTEXITCODE -ne 0) { throw "$($args -join ' ') failed ($LASTEXITCODE)" }
}

if ($Root -match '\s') { throw 'No spaces in -Root, chromium hates them' }
if (-not (Get-Command git.exe -ErrorAction SilentlyContinue)) { throw 'Install git first: winget install Git.Git' }

if (-not (Test-Path "$Hw\.git")) {
    New-Item -ItemType Directory -Force $Root | Out-Null
    Run git -c core.autocrlf=false clone -c core.autocrlf=false --no-checkout https://github.com/imputnet/helium-windows.git $Hw
    Run git -C $Hw checkout -q $HwCommit
    Run git -C $Hw apply "$PSScriptRoot\helium-windows.patch"
}
if (-not (Test-Path "$Core\.git")) {
    Run git clone -c core.autocrlf=false $Fork $Core
}

if ($Setup) {
    Run powershell -NoProfile -ExecutionPolicy Bypass -File "$Hw\devutils\setup.ps1" -Path $Hw -SkipDevDrive
    Write-Host "`nDone, open a new terminal and run throwback\build.ps1"
    return
}

if (-not (Get-Command python.exe -ErrorAction SilentlyContinue)) { throw 'No python, run with -Setup first' }

# half prepared tree cant be patched again, downloads stay cached
if ((Test-Path $Src) -and ($Clean -or -not (Test-Path $Ninja))) {
    Write-Host 'Removing the old source tree'
    Run cmd /c rd /s /q "$Src"
}

if (-not (Test-Path $Src)) {
    $free = (Get-PSDrive (Split-Path -Qualifier $Root).TrimEnd(':')).Free / 1GB
    if ($free -lt 120) { throw ('Only {0:n0} GB free on {1}, needs about 120' -f $free, $Root) }
    # pick up new commits from the fork
    Run git -C $Core fetch -q $Fork HEAD
    Run git -C $Core checkout -q --detach FETCH_HEAD
}

Push-Location $Hw
try {
    if (Test-Path $Ninja) {
        Write-Host 'Continuing the build'
        $j = if ($Jobs) { "'$Jobs'" } else { 'None' }
        Run python -c "from scripts import gn; gn.autoninja(gn.RELEASE_TARGETS, $j)"
    } elseif ($Jobs) {
        Run python build.py -j $Jobs
    } else {
        Run python build.py
    }
    Run python package.py
} finally {
    Pop-Location
}

Write-Host "`nReady:"
Get-ChildItem "$Hw\build\helium-throwback_*" | ForEach-Object { Write-Host "  $($_.FullName)" }
