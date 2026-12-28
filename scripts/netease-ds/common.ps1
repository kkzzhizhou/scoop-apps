function Get-DSRelease($ApiUrl = $json.checkver.url) {
    $timeUrl = $ApiUrl -replace '/pc/pc-channel-package/get-by-channel-id$', '/init/server/time'
    $headers = @{
        Origin          = 'https://ds.163.com'
        Referer         = 'https://ds.163.com/pc/'
        'GL-ClientType' = '60'
        'GL-DeviceId'   = [guid]::NewGuid().ToString()
    }
    $timeParams = @{
        Uri             = $timeUrl
        Headers         = $headers
        SessionVariable = 'dsSession'
        UseBasicParsing = $true
        TimeoutSec      = 30
        ErrorAction     = 'Stop'
    }
    Invoke-RestMethod @timeParams | Out-Null

    $cookie = $dsSession.Cookies.GetCookies([uri]$timeUrl)['GL-XSRF-TOKEN']
    if (!$cookie) { throw 'NetEase DS session token is missing.' }
    $token = [uri]::UnescapeDataString($cookie.Value)

    $body = '{}'
    $sha1 = [Security.Cryptography.SHA1]::Create()
    try {
        $bytes = $sha1.ComputeHash([Text.Encoding]::UTF8.GetBytes($body + $token))
        $hexSum = [BitConverter]::ToString($bytes).Replace('-', '')
        $headers['GL-CheckSum'] = $hexSum.ToLowerInvariant()
    } finally {
        $sha1.Dispose()
    }
    $headers['GL-X-XSRF-TOKEN'] = $token

    $packageParams = @{
        Uri             = $ApiUrl
        Method          = 'Post'
        Headers         = $headers
        WebSession      = $dsSession
        Body            = $body
        ContentType     = 'application/json; charset=UTF-8'
        UseBasicParsing = $true
        TimeoutSec      = 30
        ErrorAction     = 'Stop'
    }
    $response = Invoke-RestMethod @packageParams
    $release = $response.result
    if ($response.code -ne 200 -or !$release.x64Version -or !$release.fullPackageUrl) {
        throw 'NetEase DS API did not return a valid x64 release.'
    }
    $signedUrl = [string]$release.fullPackageUrl
    return @{
        Version   = [string]$release.x64Version
        Url       = $signedUrl.Split('?')[0]
        SignedUrl = $signedUrl
    }
}
