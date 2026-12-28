$scoopFunctions = 'cache_path', 'check_hash', 'Start-Download'
if (@(Get-Command $scoopFunctions -ErrorAction SilentlyContinue).Count -lt 3) {
    throw 'This script must be run inside Scoop.'
}
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot '..\signed-download.ps1')
. (Join-Path $PSScriptRoot 'common.ps1')

$entry = Get-InstallerEntry
$downloadUrl = $entry.url
$expectedHash = $entry.hash
$cacheKey = "$downloadUrl#/$expectedHash.7z"
$cachedFile = cache_path $app $version $cacheKey
$archivePath = Join-Path $dir 'dl.7z'
$url = $downloadUrl

if (!(Test-Path -LiteralPath $cachedFile) -or !$use_cache) {
    $releaseInfo = Get-DDRelease $manifest.checkver.url
    if ($releaseInfo.Url -ne $downloadUrl) {
        throw "API only signs current release, not pinned installer URL: $downloadUrl"
    }
    $signedUrl = $releaseInfo.SignedUrl
    Save-InstallerToCache $cachedFile $signedUrl
    $url = $signedUrl
}

Assert-InstallerHash $cachedFile $expectedHash

Copy-Item -LiteralPath $cachedFile -Destination $archivePath -Force
Expand-7zipArchive -Path $archivePath -DestinationPath $dir
Remove-Item -LiteralPath $archivePath -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $dir 'download.json') -Force -ErrorAction SilentlyContinue

$legacyPath = Join-Path $env:LocalAppData 'NeteaseDD'
$legacyLink = Get-Item -LiteralPath $legacyPath -Force -ErrorAction SilentlyContinue
if ($legacyLink.LinkType -eq 'Junction') {
    $linkParent = Split-Path -Parent $legacyLink.Target.TrimEnd('\')
    if ($linkParent -eq (Split-Path -Parent $dir)) {
        [System.IO.Directory]::Delete($legacyLink.FullName)
    }
}
