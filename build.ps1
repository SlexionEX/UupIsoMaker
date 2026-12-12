$ErrorActionPreference = "Stop"

# --- toolchain: auto-detected, no machine specific paths --------------------
. "$PSScriptRoot\toolchain.ps1"

$qt = Resolve-QtKit
if (-not $qt) {
    throw "Qt 6 kit not found. Install a Qt 6 msvc2022_64 kit or set QT_ROOT_DIR to its path."
}

$tc = Resolve-MsvcToolchain
if (-not $tc) { throw "MSVC toolset not found (Visual Studio with C++ workload required)." }
$msvc = $tc.Msvc
$sdkv = $tc.Sdk
$sdk  = "C:\Program Files (x86)\Windows Kits\10"
if (-not $sdkv) { throw "Windows 10/11 SDK not found." }

$cmakeCmd = Get-Command cmake -ErrorAction SilentlyContinue
if (-not $cmakeCmd) {
    $cmakeCmd = Get-ChildItem -LiteralPath 'D:\Programs\WinGet-Packages' -Filter 'cmake.exe' -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
}
if (-not $cmakeCmd) { throw "cmake.exe not found" }
$cmake = if ($cmakeCmd.Source) { $cmakeCmd.Source } else { $cmakeCmd.FullName }

$ninja = (Get-Command ninja -ErrorAction SilentlyContinue).Source
if (-not $ninja) { $ninja = Join-Path $qt "..\..\Tools\Ninja\ninja.exe" }
if (-not (Test-Path $ninja)) { throw "ninja.exe not found" }

$src   = $PSScriptRoot
$build = Join-Path $src "build"

# vcvarsall.bat shells out to reg.exe, which is blocked in this environment,
# so the toolchain environment is assembled by hand.
$env:PATH    = "$msvc\bin\Hostx64\x64;$sdk\bin\$sdkv\x64;$env:PATH"
$env:INCLUDE = "$msvc\include;$sdk\Include\$sdkv\ucrt;$sdk\Include\$sdkv\um;$sdk\Include\$sdkv\shared;$sdk\Include\$sdkv\winrt"
$env:LIB     = "$msvc\lib\x64;$sdk\Lib\$sdkv\ucrt\x64;$sdk\Lib\$sdkv\um\x64"
$env:PreferredToolArchitecture = "x64"
$env:CL = "/utf-8"

Write-Host "[..] Qt: $qt"
Write-Host "[..] MSVC: $msvc"
Write-Host "[..] SDK: $sdkv"

& $cmake -S $src -B $build -G Ninja `
    -DCMAKE_BUILD_TYPE=Release `
    -DCMAKE_PREFIX_PATH="$qt" `
    -DCMAKE_MAKE_PROGRAM="$ninja"
if ($LASTEXITCODE -ne 0) { Write-Host "[FAIL] configure"; exit 1 }

& $cmake --build $build
if ($LASTEXITCODE -ne 0) { Write-Host "[FAIL] build"; exit 1 }

Write-Host "[OK] build finished"
