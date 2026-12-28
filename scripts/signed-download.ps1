function Save-InstallerHash($BareUrl, $SignedUrl, $Version) {
    ensure $cachedir | Out-Null
    $archivePath = Join-Path $cachedir "$app.$([guid]::NewGuid()).download"
    try {
        Start-Download $SignedUrl $archivePath $null | Out-Null
        $hashResult = Get-FileHash -LiteralPath $archivePath -Algorithm SHA256 -ErrorAction Stop
        $fileHash = $hashResult.Hash.ToLowerInvariant()
        $cachePath = cache_path $app $Version "$BareUrl#/$fileHash.7z"
        Move-Item -LiteralPath $archivePath -Destination $cachePath -Force -ErrorAction Stop
        return $fileHash
    } catch {
        Remove-Item -LiteralPath $archivePath -Force -ErrorAction SilentlyContinue
        throw
    }
}

function Get-InstallerEntry {
    $entry = $manifest.download.$ProcessorArchitecture
    if (!$entry.url -or !$entry.hash) {
        throw "$app $ProcessorArchitecture installer URL/hash missing from manifest download."
    }
    return $entry
}

function Save-InstallerToCache($CachedFile, $SignedUrl) {
    ensure $cachedir | Out-Null
    Start-Download $SignedUrl "$CachedFile.download" $null | Out-Null
    Move-Item "$CachedFile.download" $CachedFile -Force
}

function Assert-InstallerHash($CachedFile, $ExpectedHash) {
    if ($check_hash -ne $false) {
        $ok, $err = check_hash $CachedFile $ExpectedHash $app
        if (!$ok) {
            Remove-Item -LiteralPath $CachedFile -Force -ErrorAction SilentlyContinue
            throw $err
        }
    }
}
