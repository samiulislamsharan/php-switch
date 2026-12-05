# Runs install.ps1, then downloads, switches to and removes real PHP builds.
# It changes your profile, user PATH and PHP folder, so run it only on a
# throwaway machine such as CI.
#   ./tests/windows.test.ps1

$root = Split-Path -Parent $PSScriptRoot
function Fail([string]$Message) { Write-Host "FAIL: $Message" -ForegroundColor Red; exit 1 }

& (Join-Path $root 'install.ps1') -Yes
$ErrorActionPreference = 'Stop'   # any Write-Error from here on fails the test
. (Join-Path $HOME '.php-switch\switch-php.ps1')

install-php 8.3 -Use
$version = & php -r 'echo PHP_VERSION;'
if ($version -notlike '8.3.*') { Fail "php is $version, not 8.3 ($((Get-Command php).Source))" }
if (-not (& php -m | Select-String -Pattern '^mbstring$' -Quiet)) { Fail 'mbstring is not enabled' }

install-php 8.4 -Persist
$version = & php -r 'echo PHP_VERSION;'
if ($version -notlike '8.4.*') { Fail "php is $version, not 8.4" }
$userPhprc = [Environment]::GetEnvironmentVariable('PHPRC', 'User')
if ($userPhprc -notlike '*php-8.4.*') { Fail "user PHPRC is $userPhprc, not an 8.4 folder" }
switch-php -List

remove-php 8.3 -Permanent -Confirm:$false
if (Get-PhpInstall | Where-Object { $_.Version.Major -eq 8 -and $_.Version.Minor -eq 3 }) { Fail '8.3 is still installed' }

Write-Host "PASS: installed, switched to and removed PHP ($($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion))" -ForegroundColor Green
