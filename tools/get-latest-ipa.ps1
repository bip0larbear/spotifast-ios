# Downloads the newest green build of Spotifast iPhone and opens Sideloadly.
# It gets the file with Home Screen widgets and lyrics on the Lock Screen, which
# takes one more App ID of a free Apple ID. With -NoWidgets: the file without them.
# (-Widgets still works, and changes nothing: it is the default now.)
param([switch]$Widgets, [switch]$NoWidgets)
$ErrorActionPreference = 'Stop'
$artifact = if ($NoWidgets) { 'Spotifast-ipa' } else { 'Spotifast-with-widgets-ipa' }
$repo = 'bip0larbear/spotifast-ios'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'latest'
New-Item -ItemType Directory -Force $out | Out-Null

Write-Host 'Looking for the newest green build...'
$run = gh run list --repo $repo --workflow build.yml --status success --limit 1 --json databaseId,headSha,displayTitle | ConvertFrom-Json
if (-not $run) { Write-Host 'No green build found.'; Read-Host 'Press Enter'; exit 1 }
$id = $run[0].databaseId
$stamp = Join-Path $out 'run.txt'
if ((Test-Path $stamp) -and (Get-Content $stamp) -eq "$id $artifact" -and (Test-Path (Join-Path $out 'Spotifast.ipa'))) {
    Write-Host "Already have the newest build: $($run[0].displayTitle)"
} else {
    $tmp = Join-Path $out 'download'
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
    gh run download $id --repo $repo --name $artifact --dir $tmp
    $ipa = Get-ChildItem $tmp -Filter *.ipa -Recurse | Select-Object -First 1
    if (-not $ipa) { Write-Host 'The build had no .ipa.'; Read-Host 'Press Enter'; exit 1 }
    Copy-Item $ipa.FullName (Join-Path $out 'Spotifast.ipa') -Force
    Remove-Item -Recurse -Force $tmp
    Set-Content $stamp "$id $artifact"
    Write-Host "Downloaded: $($run[0].displayTitle)"
}

$ipaPath = Join-Path $out 'Spotifast.ipa'

# Your private app name lives only on this PC, in a file in your user folder
# (one line, e.g. the name you say to Siri). GitHub only ever builds "Spotifast".
$nameFile = Join-Path $env:USERPROFILE '.spotifast-app-name'
if (Test-Path $nameFile) {
    $name = (Get-Content $nameFile -TotalCount 1).Trim()
    if ($name) {
        Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
        $zip = [System.IO.Compression.ZipFile]::Open($ipaPath, 'Update')
        try {
            $entry = $zip.Entries | Where-Object { $_.FullName -match '^Payload/[^/]+\.app/Info\.plist$' } | Select-Object -First 1
            $reader = New-Object System.IO.StreamReader($entry.Open())
            $plist = $reader.ReadToEnd(); $reader.Close()
            if ($plist.StartsWith('bplist')) {
                Write-Host 'This build has a binary Info.plist; installing it as Spotifast.'
            } else {
                $safe = [System.Security.SecurityElement]::Escape($name)
                $plist = $plist -replace '(<key>CFBundleDisplayName</key>\s*<string>)[^<]*', "`${1}$safe"
                $plist = $plist -replace '(<key>CFBundleSpokenName</key>\s*<string>)[^<]*', "`${1}$safe"
                $entry.Delete()
                $new = $zip.CreateEntry($entry.FullName)
                $writer = New-Object System.IO.StreamWriter($new.Open())
                $writer.Write($plist); $writer.Close()
                Write-Host "App name set to $name."
            }
        } finally { $zip.Dispose() }
    }
}
# Extra themes that live only on this PC (same idea as the name above):
# %USERPROFILE%\.spotifast-themes.json is packed into the app as extra-themes.json.
$themesFile = Join-Path $env:USERPROFILE '.spotifast-themes.json'
if (Test-Path $themesFile) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::Open($ipaPath, 'Update')
    try {
        $plist = $zip.Entries | Where-Object { $_.FullName -match '^Payload/[^/]+\.app/Info\.plist$' } | Select-Object -First 1
        $appDir = $plist.FullName.Substring(0, $plist.FullName.Length - 'Info.plist'.Length)
        $old = $zip.GetEntry($appDir + 'extra-themes.json')
        if ($old) { $old.Delete() }
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $themesFile, $appDir + 'extra-themes.json') | Out-Null
        Write-Host 'Your extra themes were added.'
    } finally { $zip.Dispose() }
}

# The name Spotify's device list shows for your phone, also only on this PC:
# %USERPROFILE%\.spotifast-device-name (one line). Without it: "Spotifast iPhone".
$deviceFile = Join-Path $env:USERPROFILE '.spotifast-device-name'
if (Test-Path $deviceFile) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::Open($ipaPath, 'Update')
    try {
        $plist = $zip.Entries | Where-Object { $_.FullName -match '^Payload/[^/]+\.app/Info\.plist$' } | Select-Object -First 1
        $appDir = $plist.FullName.Substring(0, $plist.FullName.Length - 'Info.plist'.Length)
        $old = $zip.GetEntry($appDir + 'device-name.txt')
        if ($old) { $old.Delete() }
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $deviceFile, $appDir + 'device-name.txt') | Out-Null
        Write-Host 'Your device name was added.'
    } finally { $zip.Dispose() }
}

Set-Clipboard -Value $ipaPath
Start-Process (Join-Path $env:LOCALAPPDATA 'Sideloadly\sideloadly.exe')
Start-Process explorer.exe "/select,`"$ipaPath`""
# The window closes by itself here: drag Spotifast.ipa from Explorer onto Sideloadly, then press Start.
