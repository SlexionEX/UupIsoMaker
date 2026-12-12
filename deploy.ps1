# ---------------------------------------------------------------------------
#  Deploy Slexion UUP Builder.
#  windeployqt is unusable in this shell (Qt 6.7+ named-pipe QProcess bug),
#  so the small Widgets + Network runtime closure is assembled by hand.
# ---------------------------------------------------------------------------
$ErrorActionPreference = "Stop"

. "$PSScriptRoot\toolchain.ps1"

$src    = $PSScriptRoot
$build  = Join-Path $src "build"
$dist   = Join-Path $src "dist"
$exeOut = Join-Path $dist "SlexionUUPBuilder.exe"

$qt = Resolve-QtKit
if (-not $qt) {
    throw "Qt 6 kit not found. Install a Qt 6 msvc2022_64 kit or set QT_ROOT_DIR to its path."
}

function CopyFile($from, $to) {
    if (-not (Test-Path $from)) { throw "missing: $from" }
    $dir = Split-Path $to -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Copy-Item -LiteralPath $from -Destination $to -Force
}

if (Test-Path $dist) { Remove-Item -LiteralPath $dist -Recurse -Force }
New-Item -ItemType Directory -Path $dist -Force | Out-Null

CopyFile (Join-Path $build "SlexionUUPBuilder.exe") $exeOut

foreach ($m in @("Qt6Core", "Qt6Gui", "Qt6Widgets", "Qt6Network")) {
    CopyFile (Join-Path $qt "bin\$m.dll") (Join-Path $dist "$m.dll")
}

CopyFile (Join-Path $qt "plugins\platforms\qwindows.dll")         (Join-Path $dist "platforms\qwindows.dll")
CopyFile (Join-Path $qt "plugins\styles\qmodernwindowsstyle.dll") (Join-Path $dist "styles\qmodernwindowsstyle.dll")
# TLS is mandatory: every API call is https.
CopyFile (Join-Path $qt "plugins\tls\qschannelbackend.dll")       (Join-Path $dist "tls\qschannelbackend.dll")
CopyFile (Join-Path $qt "plugins\tls\qcertonlybackend.dll")       (Join-Path $dist "tls\qcertonlybackend.dll")
CopyFile (Join-Path $qt "plugins\networkinformation\qnetworklistmanager.dll") (Join-Path $dist "networkinformation\qnetworklistmanager.dll")
foreach ($p in @("qjpeg", "qsvg", "qico", "qgif")) {
    CopyFile (Join-Path $qt "plugins\imageformats\$p.dll") (Join-Path $dist "imageformats\$p.dll")
}
CopyFile (Join-Path $qt "bin\Qt6Svg.dll") (Join-Path $dist "Qt6Svg.dll")

# MSVC runtime: taken from the Visual Studio redistributable folder when present.
$redist = $null
foreach ($root in @("C:\Program Files\Microsoft Visual Studio",
                    "C:\Program Files (x86)\Microsoft Visual Studio")) {
    if (-not (Test-Path $root)) { continue }
    $hit = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
           ForEach-Object { Join-Path $_.FullName "VC\Redist\MSVC" } |
           Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($hit) { $redist = $hit; break }
}
if ($redist) {
    $crt = Get-ChildItem $redist -Directory | Sort-Object Name -Descending | ForEach-Object {
        Get-ChildItem (Join-Path $_.FullName "x64") -Directory -Filter "Microsoft.VC*.CRT" -ErrorAction SilentlyContinue
    } | Select-Object -First 1
    if ($crt) {
        foreach ($f in @("msvcp140.dll", "msvcp140_1.dll", "msvcp140_2.dll",
                         "msvcp140_atomic_wait.dll", "vcruntime140.dll",
                         "vcruntime140_1.dll", "vcruntime140_threads.dll", "concrt140.dll")) {
            $p = Join-Path $crt.FullName $f
            if (Test-Path $p) { CopyFile $p (Join-Path $dist $f) }
        }
    }
}

Write-Host ("[OK] deployed to {0} ({1} files)" -f $dist, (Get-ChildItem $dist -Recurse -File).Count)
