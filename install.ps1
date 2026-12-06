# RecAdium Studio Setup - applies RecAdium branding + server settings to YOUR installed
# Studio launcher. Ships no Rec Room / RecFlare program files.
$ErrorActionPreference = 'Stop'
$here  = Split-Path -Parent $MyInvocation.MyCommand.Path
$brand = Join-Path $here 'brand'
$app   = Join-Path $env:LOCALAPPDATA 'Programs\recroom-studio-launcher'
$res   = Join-Path $app 'resources'
$asar  = Join-Path $res 'app.asar'
function Step($t){ Write-Host "`n>> $t" -ForegroundColor Red }

Write-Host "=== RecAdium Studio Setup ===" -ForegroundColor Red
if (-not (Test-Path $asar)) {
  Step "Studio launcher not installed - looking for the RecFlare setup file"
  $dl = Join-Path $env:USERPROFILE 'Downloads'
  $setup = Get-ChildItem -Path $here, $dl -Filter 'RecFlareStudioLauncher*Setup*.exe' -ErrorAction SilentlyContinue |
           Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if (-not $setup) {
    Write-Host "`nCouldn't find the RecFlare Studio Launcher setup (.exe)." -ForegroundColor Yellow
    Write-Host "Download it from RecFlare, put it in this folder or your Downloads, then run this again."
    exit 1
  }
  Write-Host "Running $($setup.Name) - finish the installer window that opens..."
  Start-Process -FilePath $setup.FullName -Wait
  for ($i=0; $i -lt 60 -and -not (Test-Path $asar); $i++) { Start-Sleep -Seconds 2 }
  if (-not (Test-Path $asar)) {
    Write-Host "`nThe launcher still isn't installed. Finish its setup, then run this again." -ForegroundColor Yellow
    exit 1
  }
  Write-Host "Launcher installed." -ForegroundColor Green
}

Step "Closing the Studio launcher if it's open"
Get-Process | Where-Object { $_.Path -and $_.Path -like "$app*" } | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 1

Step "Backing up the original launcher files"
$orig = "$asar.bak-original"
if (-not (Test-Path $orig)) {
  if (Test-Path "$asar.bak-recflare") { Copy-Item "$asar.bak-recflare" $orig } else { Copy-Item $asar $orig }
}
foreach ($f in @("$res\launcher.ico","$res\assets\icon")) { if ((Test-Path $f) -and -not (Test-Path "$f.bak-original")) { Copy-Item $f "$f.bak-original" } }

Step "Applying RecAdium branding"
$data  = [IO.File]::ReadAllBytes($orig)
$size2 = [BitConverter]::ToUInt32($data,4)
$jlen  = [BitConverter]::ToUInt32($data,12)
$hdr   = [Text.Encoding]::UTF8.GetString($data,16,$jlen) | ConvertFrom-Json
$base  = 8 + $size2
$imgs  = 'recflare-studio-logo.png','studio_logo_text_centered-557eceeb.png','logo-225242f7.png','studio_logo-1ee184d9.png','studio_background_dark-735d9f88.png','studio_background_pattern-85478a8f.png','backgroundPattern-230a45c1.png'
$sha   = [Security.Cryptography.SHA256]::Create()
function Hex($b,$o,$n){ ($sha.ComputeHash($b,$o,$n) | ForEach-Object { $_.ToString('x2') }) -join '' }
$out = New-Object IO.MemoryStream
function Walk($node,$path){
  foreach ($p in $node.files.PSObject.Properties) {
    $m = $p.Value; $q = "$path/$($p.Name)"
    if ($m.PSObject.Properties.Name -contains 'files') { Walk $m $q; continue }
    $raw = New-Object byte[] $m.size
    [Array]::Copy($data, $base + [long]$m.offset, $raw, 0, $m.size)
    $b = $raw; $name = Split-Path $q -Leaf
    if ($q -like '/theme/assets/*' -and $imgs -contains $name) { $b = [IO.File]::ReadAllBytes((Join-Path $brand $name)) }
    elseif ($q -eq '/theme/index.html' -or $q -eq '/theme/assets/main.js' -or $q -eq '/theme/assets/theme.css') {
      $t = [Text.Encoding]::UTF8.GetString($raw)
      $t = $t.Replace('RecFlare','RecAdium').Replace('#ff6727','#e4172b').Replace('#FF6727','#e4172b').Replace('#ff6738','#e4172b').Replace('#FF6738','#e4172b')
      $b = [Text.Encoding]::UTF8.GetBytes($t)
    }
    elseif ($q -eq '/main.js') {
      $t = [Text.Encoding]::UTF8.GetString($raw).Replace('display_name: "RecFlare Studio"','display_name: "RecAdium Studio"')
      $b = [Text.Encoding]::UTF8.GetBytes($t)
    }
    $m.size = $b.Length; $m.offset = [string]$out.Length
    if ($m.PSObject.Properties.Name -contains 'integrity') {
      $bs = 4194304; $blocks = @()
      for ($i=0; $i -lt $b.Length; $i += $bs) { $blocks += (Hex $b $i ([Math]::Min($bs, $b.Length-$i))) }
      if ($blocks.Count -eq 0) { $blocks = @(Hex $b 0 0) }
      $m.integrity = [pscustomobject]@{ algorithm='SHA256'; hash=(Hex $b 0 $b.Length); blockSize=$bs; blocks=[object[]]$blocks }
    }
    $out.Write($b,0,$b.Length)
  }
}
Walk $hdr ''
$jb  = [Text.Encoding]::UTF8.GetBytes(($hdr | ConvertTo-Json -Depth 100 -Compress))
$pad = (4 - ($jb.Length % 4)) % 4
$hp  = New-Object IO.MemoryStream
$hp.Write([BitConverter]::GetBytes([uint32](4 + $jb.Length + $pad)),0,4)
$hp.Write([BitConverter]::GetBytes([uint32]$jb.Length),0,4)
$hp.Write($jb,0,$jb.Length); if ($pad) { $hp.Write((New-Object byte[] $pad),0,$pad) }
$fs = [IO.File]::Create($asar)
$fs.Write([BitConverter]::GetBytes([uint32]4),0,4)
$fs.Write([BitConverter]::GetBytes([uint32]$hp.Length),0,4)
$hp.WriteTo($fs); $out.WriteTo($fs); $fs.Close()

Step "Installing the RecAdium icon"
$ico = Join-Path $res 'recadium-studio.ico'
Copy-Item (Join-Path $brand 'recadium-studio.ico') $ico -Force
Copy-Item (Join-Path $brand 'recadium-studio.ico') "$res\launcher.ico" -Force
if (Test-Path "$res\assets\icon") { Copy-Item (Join-Path $brand 'recadium-studio-icon.png') "$res\assets\icon" -Force }

Step "Pointing Studio at the RecAdium servers"
$cfgDir = Join-Path $env:LOCALAPPDATA 'RecRoomStudioPatch'
New-Item -ItemType Directory -Force $cfgDir | Out-Null
@"
[Launcher]
UseInstalledTemplate=1

[Network]
ServerUrl=https://ns.recadium.xyz
StudioCdnUrl=
WebUrl=
PatchKitApiUrl=
PatchKitCacheUrl=
PatchKitKeysUrl=
PatchKitAppSecretSha256=f31e174f7cd5991d0e45db176e6283bfe04a74d91a95929c465e2edace7770e6

[Services]
"@ | Set-Content -Encoding ASCII (Join-Path $cfgDir 'services.ini')

Step "Creating the RecAdium Studio desktop shortcut"
$sh = New-Object -ComObject WScript.Shell
$desk = [Environment]::GetFolderPath('Desktop')
Get-ChildItem $desk -Filter '*Studio Launcher*.lnk' -ErrorAction SilentlyContinue | Remove-Item -Force
$l = $sh.CreateShortcut((Join-Path $desk 'RecAdium Studio.lnk'))
$l.TargetPath = Join-Path $app 'Launch.cmd'; $l.WorkingDirectory = $app
$l.IconLocation = "$ico,0"; $l.Save()

Write-Host "`n=== Done! ===" -ForegroundColor Green
Write-Host "Open 'RecAdium Studio' from your desktop and sign in with your RecAdium account."
Write-Host "Also install Unity 6000.0.27f1 in Unity Hub (with Android Build Support)."
