# builds helium throwback on win11 x64
#   .\throwback\build.ps1 -Setup     first time, elevated (vs, sdk, python, 7zip)
#   .\throwback\build.ps1            build, run again to continue if it stopped
param(
    [string]$Root = "$env:SystemDrive\ht",
    [switch]$Setup,
    [switch]$Clean,
    # thin lto wants about 45 gb for one link, off by default when there is less ram
    [switch]$Lto,
    [int]$Jobs,
    # stop after this many failed steps, 0 is never
    [int]$MaxFail
)
$ErrorActionPreference = 'Stop'

. "$PSScriptRoot\7z.ps1"

# helium-windows commit this was made against
$HwCommit = 'a2c0cdd211aee6263fe5c26de1af7702d48d2a2a'
$Fork = Split-Path -Parent $PSScriptRoot
$Hw = Join-Path $Root 'helium-windows'
$Core = Join-Path $Hw 'helium-chromium'
$Src = Join-Path $Hw 'build\src'
$Ninja = Join-Path $Src 'out\Default\build.ninja'
$Log = Join-Path $Root 'build.log'
# whats already done, lives in the tree so it goes away with it
$State = Join-Path $Src '.throwback'
$Journal = Join-Path $State 'patches'

function Run {
    # native stderr is not an error
    $ErrorActionPreference = 'Continue'
    & $args[0] @($args | Select-Object -Skip 1)
    if ($LASTEXITCODE -ne 0) { throw "$($args -join ' ') failed ($LASTEXITCODE)" }
}

function RunLog {
    # start-transcript misses native output on ps5
    $ErrorActionPreference = 'Continue'
    & $args[0] @($args | Select-Object -Skip 1) 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $Log -Append | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$($args -join ' ') failed ($LASTEXITCODE), log is in $Log" }
}

function Step($name, $code) {
    if (Test-Path "$State\$name") { return }
    Write-Host "==> $name" -ForegroundColor Cyan
    RunLog python -c $code
    New-Item -ItemType Directory -Force $State | Out-Null
    New-Item -ItemType File "$State\$name" | Out-Null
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
    Run powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\setup.ps1" -Hw $Hw
    Write-Host "`nDone, open a new terminal and run throwback\build.ps1"
    return
}

if (-not (Get-Command python.exe -ErrorAction SilentlyContinue)) { throw 'No python, run with -Setup first' }
$SevenZip = Find-7z
if (-not $SevenZip) { throw 'No 7-Zip 24.05 or newer, run with -Setup first' }

# python.org only ships python.exe, without python3.exe next to it gn gets the store stub
$PyExe = python -c 'import sys; print(sys.executable)'
$Py3 = Join-Path (Split-Path $PyExe) 'python3.exe'
if (-not (Test-Path $Py3)) { Copy-Item $PyExe $Py3 }
$env:PATH = "$(Split-Path $PyExe);$env:PATH"

# tree from before the journal existed, everything up to 068 is in there
if ((Test-Path "$Src\chrome\test\enterprise\e2e\infra\installer_data.rej") -and -not (Test-Path $State)) {
    New-Item -ItemType Directory $State | Out-Null
    $keys = foreach ($line in Get-Content "$Fork\patches\series") {
        $name = ($line -replace '\s+#.*', '').Trim()
        if (-not $name -or $name.StartsWith('#')) { continue }
        "helium-chromium/$name"
        if ($name -like '*/rework/068-*') { break }
    }
    $keys | Set-Content -Encoding Ascii $Journal
    New-Item -ItemType File "$State\unpack" | Out-Null
}

if ((Test-Path $Src) -and ($Clean -or -not (Test-Path "$State\unpack"))) {
    Write-Host 'Removing the old source tree'
    Run cmd /c rd /s /q "$Src"
}

if (-not (Test-Path $Src)) {
    $free = (Get-PSDrive (Split-Path -Qualifier $Root).TrimEnd(':')).Free / 1GB
    if ($free -lt 120) { throw ('Only {0:n0} GB free on {1}, needs about 120' -f $free, $Root) }
}

# pick up new commits from the fork
Run git -C $Core fetch -q $Fork HEAD
Run git -C $Core checkout -q --detach FETCH_HEAD

$env:PYTHONUNBUFFERED = 1
$env:PYTHONIOENCODING = 'utf-8'
$env:HELIUM_PATCH_JOURNAL = $Journal
$env:SEVENZIP = $SevenZip
Push-Location $Hw
try {
    # same steps as build.py, but it can stop and continue after any of them
    Step unpack ('import os; from scripts import DOWNLOAD_CACHE, SOURCE_TREE, source; from _common import USE_REGISTRY, ExtractorEnum as E; ' +
        'SOURCE_TREE.mkdir(parents=True, exist_ok=True); DOWNLOAD_CACHE.mkdir(parents=True, exist_ok=True); ' +
        'source.fetch(True, False, {E.SEVENZIP: os.environ[''SEVENZIP''], E.WINRAR: USE_REGISTRY}); source.prune()')
    # always runs, new patches from the fork land on top
    RunLog python -c 'from scripts import source; source.apply_patches()'
    Step substitute 'from scripts import source; source.substitute()'
    Step version 'from scripts import source; source.set_version()'
    Step resources 'from scripts import source, remoteexec; source.copy_resources(); remoteexec.configure()'
    if (-not (Test-Path $Ninja)) {
        RunLog python -c 'from scripts import gn; gn.write_args(False, False)'
        $ram = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB
        if (-not $Lto -and $ram -lt 60) {
            Add-Content -Encoding Ascii "$Src\out\Default\args.gn" "`nuse_thin_lto=false"
        }
        RunLog python -c 'from scripts import gn; gn.gen()'
    }
    $j = if ($Jobs) { "'$Jobs'" } else { 'None' }
    # keep going, so one run shows all the errors
    RunLog python -c "from scripts import gn; gn.autoninja(('-k', '$MaxFail', *gn.RELEASE_TARGETS), $j)"
    RunLog python package.py
} finally {
    Pop-Location
}

Write-Host "`nReady:"
Get-ChildItem "$Hw\build\helium-throwback_*" | ForEach-Object { Write-Host "  $($_.FullName)" }
