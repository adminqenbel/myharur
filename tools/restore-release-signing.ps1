param(
  [string]$BackupPath,
  [switch]$VerifyOnly
)
$ErrorActionPreference = 'Stop'
$workspace = Split-Path $PSScriptRoot -Parent
$directory = Join-Path $workspace '.supabase/signing'
if (!$BackupPath) { $BackupPath = Join-Path $directory 'myharur-signing-backup.dpapi' }
$secure = (Get-Content -LiteralPath $BackupPath -Raw).Trim() | ConvertTo-SecureString
$payload = [Net.NetworkCredential]::new('', $secure).Password | ConvertFrom-Json
$pin = Get-Content (Join-Path $PSScriptRoot 'release-signing.json') -Raw | ConvertFrom-Json
if ($payload.package_id -ne $pin.package_id -or $payload.signer_sha256 -ne $pin.signer_sha256) {
  throw 'Backup does not match the permanent signing identity.'
}
$bytes = [Convert]::FromBase64String($payload.keystore_base64)
$expectedHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
$destination = Join-Path $directory 'myharur-release.jks'
$owner = [Security.Principal.WindowsIdentity]::GetCurrent().User
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
function Protect-Path([string]$Path, [bool]$IsDirectory) {
  $acl = Get-Acl -LiteralPath $Path
  $acl.SetAccessRuleProtection($true, $false)
  $inherit = if ($IsDirectory) { [Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit' } else { [Security.AccessControl.InheritanceFlags]::None }
  foreach ($identity in @($owner, $system)) {
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($identity, [Security.AccessControl.FileSystemRights]::FullControl,
      $inherit, [Security.AccessControl.PropagationFlags]::None, [Security.AccessControl.AccessControlType]::Allow))
  }
  Set-Acl -LiteralPath $Path -AclObject $acl
}
if (Test-Path -LiteralPath $destination) {
  if ((Get-FileHash $destination -Algorithm SHA256).Hash -ne $expectedHash) {
    throw 'Existing key differs from the backup. Do not replace signing keys automatically.'
  }
} elseif ($VerifyOnly) {
  throw 'The local keystore is missing; run without VerifyOnly to restore it.'
}
if (!$VerifyOnly) {
  New-Item -ItemType Directory -Path $directory -Force | Out-Null
  Protect-Path $directory $true
  [IO.File]::WriteAllBytes($destination, $bytes)
  $properties = 'storeFile=' + $destination.Replace('\', '/') + "`nstorePassword=" + $payload.store_password +
    "`nkeyAlias=" + $payload.alias + "`nkeyPassword=" + $payload.key_password + "`n"
  $propertiesPath = Join-Path $workspace 'android/key.properties'
  [IO.File]::WriteAllText($propertiesPath, $properties)
  Protect-Path $propertiesPath $false
}
$keytool = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin/keytool.exe' } else { (Get-Command keytool).Source }
$env:MYHARUR_BACKUP_STORE_PASS = $payload.store_password
try {
  $certificatePath = Join-Path $directory 'verified-signer.der'
  & $keytool -exportcert -keystore $destination -storepass:env MYHARUR_BACKUP_STORE_PASS -alias $payload.alias -file $certificatePath 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0 -or (Get-FileHash $certificatePath -Algorithm SHA256).Hash.ToLower() -ne $pin.signer_sha256) {
    throw 'Restored signing certificate does not match the permanent identity.'
  }
} finally {
  Remove-Item Env:MYHARUR_BACKUP_STORE_PASS -ErrorAction SilentlyContinue
}
Write-Output 'Encrypted signing backup verified against the permanent certificate.'
