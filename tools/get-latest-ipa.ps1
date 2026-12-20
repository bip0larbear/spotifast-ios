# Downloads the newest green build of Spotifast iPhone and opens Sideloadly.
$ErrorActionPreference = 'Stop'
$repo = 'bip0larbear/spotifast-ios'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'latest'
New-Item -ItemType Directory -Force $out | Out-Null

Write-Host 'Looking for the newest green build...'
$run = gh run list --repo $repo --workflow build.yml --status success --limit 1 --json databaseId,headSha,displayTitle | ConvertFrom-Json
if (-not $run) { Write-Host 'No green build found.'; Read-Host 'Press Enter'; exit 1 }
$id = $run[0].databaseId
$stamp = Join-Path $out 'run.txt'
if ((Test-Path $stamp) -and (Get-Content $stamp) -eq "$id" -and (Test-Path (Join-Path $out 'Spotifast.ipa'))) {
    Write-Host "Already have the newest build: $($run[0].displayTitle)"
} else {
    $tmp = Join-Path $out 'download'
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
    gh run download $id --repo $repo --name Spotifast-ipa --dir $tmp
    $ipa = Get-ChildItem $tmp -Filter *.ipa -Recurse | Select-Object -First 1
    if (-not $ipa) { Write-Host 'The build had no .ipa.'; Read-Host 'Press Enter'; exit 1 }
    Copy-Item $ipa.FullName (Join-Path $out 'Spotifast.ipa') -Force
    Remove-Item -Recurse -Force $tmp
    Set-Content $stamp "$id"
    Write-Host "Downloaded: $($run[0].displayTitle)"
}

$ipaPath = Join-Path $out 'Spotifast.ipa'
Set-Clipboard -Value $ipaPath
Start-Process (Join-Path $env:LOCALAPPDATA 'Sideloadly\sideloadly.exe')
Start-Process explorer.exe "/select,`"$ipaPath`""
Write-Host ''
Write-Host 'Sideloadly is open and the file is selected in Explorer.'
Write-Host 'Drag Spotifast.ipa onto Sideloadly (its path is also on your clipboard), then press Start.'
Start-Sleep -Seconds 6
