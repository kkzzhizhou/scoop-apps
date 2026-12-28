if (!(Get-Command Start-Download -ErrorAction SilentlyContinue) -or !$json -or !$cachedir) {
    throw 'This script must be run inside Scoop checkver.'
}
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot '..\signed-download.ps1')
. (Join-Path $PSScriptRoot 'common.ps1')

$releaseInfo = Get-DSRelease
if (!$ForceUpdate -and (!$Update -or $releaseInfo.Version -eq $expected_ver)) {
    return @{ Version = $releaseInfo.Version; Matches = @{} }
}

$fileHash = Save-InstallerHash $releaseInfo.Url $releaseInfo.SignedUrl $releaseInfo.Version
return @{
    Version = $releaseInfo.Version
    Matches = @{ url64 = $releaseInfo.Url; hash64 = $fileHash }
}
