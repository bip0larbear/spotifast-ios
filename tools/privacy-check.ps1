# Run on the PC before pushing. Checks the repo, its history and commit
# messages for your private words (the app name in %USERPROFILE%\.spotifast-app-name
# the device name in %USERPROFILE%\.spotifast-device-name and theme names in
# %USERPROFILE%\.spotifast-themes.json) without printing them.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$terms = @()
$nameFile = Join-Path $env:USERPROFILE '.spotifast-app-name'
if (Test-Path $nameFile) { $terms += (Get-Content $nameFile -TotalCount 1).Trim() }
$deviceFile = Join-Path $env:USERPROFILE '.spotifast-device-name'
if (Test-Path $deviceFile) { $terms += (Get-Content $deviceFile -TotalCount 1).Trim() }
$themesFile = Join-Path $env:USERPROFILE '.spotifast-themes.json'
if (Test-Path $themesFile) {
    (Get-Content $themesFile -Raw | ConvertFrom-Json).themes | ForEach-Object { $terms += $_.name; $terms += $_.id }
}
$terms = $terms | Where-Object { $_ -and $_.Length -ge 3 } | Sort-Object -Unique
$text = (git grep -I -i -h -e . -- . ':!core/vendor') + (git log -p --all --format='%an %ae %s %b') -join "`n"
$found = 0
for ($i = 0; $i -lt $terms.Count; $i++) {
    if ($text.IndexOf($terms[$i], [StringComparison]::OrdinalIgnoreCase) -ge 0) { Write-Host "Private word #$($i+1) found in the repo or its history"; $found++ }
}
bash tools/privacy-check.sh; if ($LASTEXITCODE -ne 0) { $found++ }
if ($found) { exit 1 } else { Write-Host "No private words found ($($terms.Count) checked)" }
