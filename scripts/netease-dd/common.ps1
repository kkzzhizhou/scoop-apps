function Get-DDRelease($ApiUrl = $json.checkver.url) {
    $apiParams = @{
        Uri             = $ApiUrl
        UseBasicParsing = $true
        TimeoutSec      = 30
        ErrorAction     = 'Stop'
    }
    $response = Invoke-RestMethod @apiParams
    $release = $response.data
    if ($response.code -ne 0 -or !$release.x64_version -or !$release.x64_download_link) {
        throw 'NetEase DD API did not return a valid x64 release.'
    }
    $signedUrl = [string]$release.x64_download_link
    return @{
        Version   = [string]$release.x64_version
        Url       = $signedUrl.Split('?')[0]
        SignedUrl = $signedUrl
    }
}
