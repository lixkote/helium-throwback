# 7z.exe that can open .zst (24.05+), nothing if there is none
function Find-7z {
    $dirs = @(
        (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\7zFM.exe' -ErrorAction SilentlyContinue).Path
        (Get-ItemProperty 'HKLM:\SOFTWARE\7-Zip' -ErrorAction SilentlyContinue).Path
        (Get-ItemProperty 'HKCU:\SOFTWARE\7-Zip' -ErrorAction SilentlyContinue).Path
        "$env:ProgramFiles\7-Zip"
    )
    foreach ($dir in $dirs) {
        if (-not $dir) { continue }
        $exe = [IO.Path]::Combine($dir, '7z.exe')
        if (-not (Test-Path $exe)) { continue }
        $v = (Get-Item $exe).VersionInfo
        if ($v.FileMajorPart * 100 + $v.FileMinorPart -ge 2405) { return $exe }
    }
}
