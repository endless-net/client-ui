param(
  [Parameter(Mandatory)][string]$BuildRoot,
  [Parameter(Mandatory)][string]$Generator
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$BuildRoot = [IO.Path]::GetFullPath($BuildRoot)

function Invoke-Checked([string]$Program, [string[]]$Arguments) {
  & $Program @Arguments
  if ($LASTEXITCODE -ne 0) { throw "$Program exited with $LASTEXITCODE" }
}

function Get-PinnedSource($Name, $Url, $Revision, $Existing) {
  $directory = $Existing
  if (!$directory) { $directory = Join-Path $BuildRoot $Name }
  if (!(Test-Path -LiteralPath (Join-Path $directory '.git'))) {
    if ($Existing) { throw "Missing checkout for $Name" }
    Invoke-Checked git @('init', '-q', $directory) | Out-Host
    Invoke-Checked git @('-C', $directory, 'remote', 'add', 'origin', $Url) | Out-Host
    Invoke-Checked git @('-C', $directory, 'fetch', '--depth=1', 'origin', $Revision) | Out-Host
    Invoke-Checked git @('-C', $directory, 'checkout', '--detach', $Revision) | Out-Host
  }
  if ((git -C $directory rev-parse HEAD) -ne $Revision) { throw "Unexpected $Name revision" }
  Invoke-Checked git @('-C', $directory, 'diff', '--quiet', 'HEAD', '--')
  return [IO.Path]::GetFullPath($directory)
}

$null = New-Item -Force -ItemType Directory -Path $BuildRoot
$baseline = (Get-Content -Raw -LiteralPath "$PSScriptRoot/vcpkg.json" | ConvertFrom-Json).'builtin-baseline'
$registry = Get-PinnedSource 'vcpkg' 'https://github.com/microsoft/vcpkg.git' $baseline $env:ENDLESSNET_RDP_VCPKG
$source = Get-PinnedSource 'FreeRDP' 'https://github.com/FreeRDP/FreeRDP.git' 'fe1886e0d4a32b2570d7546c27cf47fb2b58973a' $env:ENDLESSNET_RDP_SOURCE
if (!(Test-Path -LiteralPath "$registry/vcpkg.exe")) {
  Invoke-Checked "$registry/bootstrap-vcpkg.bat" @('-disableMetrics')
}
$deps = Join-Path $BuildRoot 'deps'
if ($env:ENDLESSNET_RDP_DEPS) { $deps = $env:ENDLESSNET_RDP_DEPS }
Invoke-Checked "$registry/vcpkg.exe" @('install','--disable-metrics','--triplet=x64-windows',"--x-install-root=$deps","--x-manifest-root=$PSScriptRoot")
$stage = Join-Path $BuildRoot 'stage'
$build = Join-Path $BuildRoot 'build'
Invoke-Checked cmake @('-S',$source,'-B',$build,'-G',$Generator,'-A','x64',
  "-DCMAKE_TOOLCHAIN_FILE=$registry/scripts/buildsystems/vcpkg.cmake",
  '-DVCPKG_MANIFEST_MODE=OFF',"-DVCPKG_INSTALLED_DIR=$deps",
  '-DVCPKG_TARGET_TRIPLET=x64-windows',"-DCMAKE_INSTALL_PREFIX=$stage",
  '-DCMAKE_INSTALL_BINDIR=bin','-DCMAKE_INSTALL_LIBDIR=lib',
  '-DBUILD_SHARED_LIBS=ON','-DBUILD_TESTING=OFF','-DWITH_SAMPLE=OFF',
  '-DWITH_CLIENT_COMMON=OFF','-DWITH_CLIENT=OFF','-DWITH_SERVER=OFF',
  '-DWITH_SERVER_INTERFACE=OFF','-DWITH_CHANNELS=OFF','-DWITH_WINPR_TOOLS=OFF',
  '-DWITH_MANPAGES=OFF','-DWITH_FFMPEG=OFF','-DWITH_SWSCALE=OFF','-DWITH_AAD=OFF')
Invoke-Checked cmake @('--build',$build,'--config','Release','--parallel','4')
Invoke-Checked cmake @('--install',$build,'--config','Release')
$licenses = Join-Path $stage 'licenses'
$null = New-Item -Force -ItemType Directory -Path $licenses
Copy-Item -LiteralPath "$source/LICENSE" -Destination "$licenses/FreeRDP.txt"
foreach ($package in 'openssl','cjson','zlib') {
  Copy-Item -LiteralPath "$deps/x64-windows/share/$package/copyright" -Destination "$licenses/$package.txt"
}
Get-ChildItem -LiteralPath "$deps/x64-windows/bin" -Filter '*.dll' | Copy-Item -Destination "$stage/bin"
