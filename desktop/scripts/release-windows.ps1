$ErrorActionPreference = 'Stop'
$desktop = Split-Path -Parent $PSScriptRoot
$out = Join-Path (Split-Path -Parent $desktop) 'dist\windows'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $csc)) {
    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
}
Push-Location -LiteralPath $desktop
try {
    cargo build --locked --release --target-dir target -p lazydeck-daemon
    if ($LASTEXITCODE -ne 0) { throw "Cargo build failed ($LASTEXITCODE)" }
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    & $csc /nologo /target:winexe /optimize+ /codepage:65001 /reference:System.Windows.Forms.dll /reference:System.Drawing.dll "/out:$out\LazyDeck.exe" scripts\Tray.cs
    if ($LASTEXITCODE -ne 0) { throw "Tray build failed ($LASTEXITCODE)" }
    Copy-Item -LiteralPath 'target\release\lazydeck-daemon.exe' -Destination $out -Force
    Write-Output $out
} finally {
    Pop-Location
}
