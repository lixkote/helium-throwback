# build requirements for win11, installs only whats missing
# same stuff as helium-windows devutils\setup.ps1 but without winget configure, that one needs the ms store
param([Parameter(Mandatory)][string]$Hw)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

. "$PSScriptRoot\7z.ps1"

$Kits = "${env:ProgramFiles(x86)}\Windows Kits\10"
$VsInstaller = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer"

function Step($text) { Write-Host "==> $text" -ForegroundColor Cyan }

function Install-Pkg($id, $extra = @()) {
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) { throw "No winget, install $id by hand and run this again" }
    # 0x8A15002B = already installed, nothing newer. 3010 = wants a reboot
    $ErrorActionPreference = 'Continue'
    winget.exe install -e --id $id --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity @extra
    if ($LASTEXITCODE -notin 0, 3010, -1978335189) { throw "winget install $id failed ($LASTEXITCODE)" }
}

function Update-Path {
    $env:PATH = [Environment]::GetEnvironmentVariable('PATH', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('PATH', 'User')
}

function Test-Python {
    # python.exe can be just the store stub
    $ErrorActionPreference = 'Continue'
    if (-not (Get-Command python.exe -ErrorAction SilentlyContinue)) { return $false }
    $v = python -c "import sys; print(sys.version_info >= (3, 11))" 2>$null
    return "$v" -eq 'True'
}

function Get-Vs {
    if (-not (Test-Path "$VsInstaller\vswhere.exe")) { return $null }
    & "$VsInstaller\vswhere.exe" -products * -version '[18.0,19.0)' -property installationPath @args | Select-Object -First 1
}

function Test-Vs {
    $vs = Get-Vs -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 Microsoft.VisualStudio.Component.VC.ATLMFC
    $vs -and (Test-Path "$Kits\Include\10.0.28000.0\um\dcomp.h")
}

function Clear-VsProcesses {
    # vs installer bails with 8006 when any of these run
    while (Get-Process devenv, Blend -ErrorAction SilentlyContinue) {
        Read-Host 'Save your work and close Visual Studio, then press Enter'
    }
    Get-Process MSBuild, VBCSCompiler, vctip, mspdbsrv, 'ServiceHub*', PerfWatson2 -ErrorAction SilentlyContinue |
        Stop-Process -Force -ErrorAction SilentlyContinue
}

$me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run -Setup from an elevated PowerShell' }

Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' LongPathsEnabled 1 -Type DWord

if (-not (Find-7z)) {
    Step '7-Zip'
    Install-Pkg 7zip.7zip
    if (-not (Find-7z)) { throw 'Need 7-Zip 24.05 or newer, get it from 7-zip.org and run -Setup again' }
}

if (-not (Test-Python)) {
    Step 'Python'
    Install-Pkg Python.Python.3.14
    Update-Path
    if (-not (Test-Python)) { throw 'python still doesnt work. Turn off the python.exe aliases in Settings > Apps > App execution aliases, open a new terminal and run -Setup again' }
}
Step 'Python modules'
$ErrorActionPreference = 'Continue'
python -m pip install --quiet --disable-pip-version-check requests Pillow
if ($LASTEXITCODE -ne 0) { throw 'pip failed' }
$ErrorActionPreference = 'Stop'

if (-not (Test-Vs)) {
    Step 'Visual Studio 2026 and SDK 28000, this takes a while'
    $config = "$Hw\.config\helium.vsconfig"
    $vs = Get-Vs
    if ($vs) {
        # vs is there, just add the missing parts
        $modify = "modify --installPath `"$vs`" --config `"$config`" --includeRecommended --passive --norestart"
        foreach ($try in 1..3) {
            Clear-VsProcesses
            $p = Start-Process "$VsInstaller\setup.exe" -Wait -PassThru -ArgumentList $modify
            if ($p.ExitCode -ne 8006) { break }
            Write-Host 'Visual Studio is still busy, trying again'
            Start-Sleep 5
        }
        if ($p.ExitCode -eq 8006) { throw 'Something keeps Visual Studio open, reboot and run -Setup first thing' }
        if ($p.ExitCode -notin 0, 3010) { throw "Visual Studio installer failed ($($p.ExitCode))" }
    } else {
        # no quotes around the path, ps5 eats them. -Root has no spaces anyway
        Install-Pkg Microsoft.VisualStudio.Community @('--override', "--config $config --includeRecommended --passive --norestart --wait")
    }
    if (-not (Test-Vs)) { throw 'Visual Studio 2026 C++ tools or SDK 10.0.28000 still missing, check the Visual Studio Installer' }
}

# vs doesnt install the debuggers, gn wants dbghelp.dll from there
if (-not (Test-Path "$Kits\Debuggers\x64\dbghelp.dll")) {
    Step 'SDK debugging tools'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $exe = "$env:TEMP\winsdksetup.exe"
    Invoke-WebRequest -UseBasicParsing -OutFile $exe 'https://go.microsoft.com/fwlink/?linkid=2370315'
    $p = Start-Process $exe -Wait -PassThru -ArgumentList '/features OptionId.WindowsDesktopDebuggers /quiet /norestart'
    Remove-Item $exe
    if ($p.ExitCode -notin 0, 3010 -or -not (Test-Path "$Kits\Debuggers\x64\dbghelp.dll")) { throw "SDK debugging tools failed ($($p.ExitCode))" }
}

Step 'All there'
