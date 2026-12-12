<#
.SYNOPSIS
  Prints the SHA-256 certificate fingerprint of the release keystore, formatted for
  docs/.well-known/assetlinks.json (Android App Links verification).

.USAGE
  powershell -File tool\print_release_sha256.ps1
  # or without key.properties:
  powershell -File tool\print_release_sha256.ps1 -Keystore android\app\release-keystore.jks -Alias upload

  Equivalent manual command:
    keytool -list -v -keystore android\app\release-keystore.jks -alias upload | findstr SHA256
#>
param(
  [string]$Keystore,
  [string]$Alias
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$props = @{}
$propsFile = Join-Path $root 'android\key.properties'
if (Test-Path $propsFile) {
  Get-Content $propsFile | Where-Object { $_ -match '^\s*[^#\s][^=]*=' } | ForEach-Object {
    $k, $v = $_ -split '=', 2
    $props[$k.Trim()] = $v.Trim()
  }
}

if (-not $Keystore) {
  if (-not $props.storeFile) { throw 'Pass -Keystore or create android\key.properties (see key.properties.example).' }
  $Keystore = $props.storeFile
  if (-not [IO.Path]::IsPathRooted($Keystore)) { $Keystore = Join-Path $root "android\app\$Keystore" }
}
if (-not $Alias) { $Alias = $props.keyAlias }
if (-not $Alias) { throw 'Pass -Alias or set keyAlias in android\key.properties.' }

$keytool = 'keytool'
if ($env:JAVA_HOME -and (Test-Path "$env:JAVA_HOME\bin\keytool.exe")) { $keytool = "$env:JAVA_HOME\bin\keytool.exe" }

# Password is passed via an environment variable, not on the command line.
if ($props.storePassword) { $env:CP_STOREPASS = $props.storePassword; $pwArgs = @('-storepass:env', 'CP_STOREPASS') } else { $pwArgs = @() }
try {
  $out = & $keytool -list -v -keystore $Keystore -alias $Alias @pwArgs 2>&1
} finally {
  Remove-Item Env:\CP_STOREPASS -ErrorAction SilentlyContinue
}
$line = $out | Select-String -Pattern 'SHA-?256:\s*([0-9A-F:]+)' | Select-Object -First 1
if (-not $line) { Write-Error ($out -join "`n"); exit 1 }
$fp = $line.Matches[0].Groups[1].Value
Write-Host "SHA-256 fingerprint:`n$fp`n"
Write-Host 'Paste it into docs\.well-known\assetlinks.json -> sha256_cert_fingerprints.'
