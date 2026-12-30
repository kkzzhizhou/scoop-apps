<#
.SYNOPSIS
    Cleans up Scoop Firefox launch-on-login and background-update leftovers.
.DESCRIPTION
    Firefox registers launch-on-login through a value named
    "Mozilla-Firefox-<install hash>" in HKCU\Software\Microsoft\Windows\CurrentVersion\Run.
    Scoop installs every Firefox version into a new directory, so each update gets a
    new install hash. Firefox then treats the update as a fresh install and registers
    another autostart value, while already registered values remain because the old
    executables still exist. The same install-hash churn also leaves a
    "Firefox Background Update" scheduled task per install.

    This script removes only entries/tasks that point into the Scoop app directory
    passed via -Dir, and (on install) seeds the persisted profile's user.js so that
    Firefox no longer re-enables launch-on-login by default on every new version.
.PARAMETER Dir
    The Scoop app directory used by the hook ($dir). Can be the "current" junction
    (post_install) or the version directory (pre_uninstall).
.PARAMETER PersistDir
    The Scoop persist directory for Firefox ($persist_dir).
.PARAMETER Uninstall
    Only clean autostart entries and scheduled tasks; do not modify user.js.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Dir,

    [Parameter(Mandatory = $true)]
    [string]$PersistDir,

    [switch]$Uninstall
)

function Test-UnderAppDir {
    param(
        [string]$Path,
        [string]$Prefix
    )

    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }

    try {
        $fullPath = [System.IO.Path]::GetFullPath($Path)
    } catch {
        return $false
    }

    return $fullPath.StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Remove-ScoopFirefoxAutostartEntries {
    param([string]$Prefix)

    $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    if (-not (Test-Path -LiteralPath $runKey)) { return }

    try {
        $key = Get-Item -LiteralPath $runKey -ErrorAction Stop
    } catch {
        return
    }

    $names = @($key.GetValueNames() | Where-Object { $_ -like 'Mozilla-Firefox-*' })
    foreach ($name in $names) {
        $value = $null
        try {
            $value = $key.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        } catch {
            continue
        }

        if ($value -isnot [string]) { continue }

        $command = $value.Trim()
        if ($command -notmatch '^(?:"(?<exe>[^"]+)"|(?<exe>\S+))\s+-os-autostart(?:\s|$)') { continue }

        $exe = $Matches['exe']
        if ([System.IO.Path]::GetFileName($exe) -ine 'firefox.exe') { continue }

        if (Test-UnderAppDir -Path $exe -Prefix $Prefix) {
            Remove-ItemProperty -LiteralPath $runKey -Name $name -ErrorAction SilentlyContinue
        }
    }
}

function Remove-ScoopFirefoxScheduledTasks {
    param(
        [string]$AppDir,
        [string]$Prefix
    )

    if (-not (Get-Command -Name Get-ScheduledTask -ErrorAction SilentlyContinue)) { return }

    try {
        $tasks = @(Get-ScheduledTask -TaskPath '\Mozilla\' -ErrorAction SilentlyContinue)
    } catch {
        return
    }

    foreach ($task in $tasks) {
        if ($task.TaskName -notlike 'Firefox Background Update*') { continue }

        $belongsToApp = $false
        foreach ($action in @($task.Actions)) {
            if ($null -eq $action) { continue }

            if (Test-UnderAppDir -Path $action.Execute -Prefix $Prefix) {
                $belongsToApp = $true
                break
            }

            if ($action.Arguments -and $action.Arguments.IndexOf($AppDir, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $belongsToApp = $true
                break
            }
        }

        if ($belongsToApp) {
            Unregister-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -Confirm:$false -ErrorAction SilentlyContinue
        }
    }
}

function Set-FirefoxLaunchOnLoginOptOut {
    param([string]$PersistDir)

    $profileDir = Join-Path -Path $PersistDir -ChildPath 'profile'
    $userJs = Join-Path -Path $profileDir -ChildPath 'user.js'

    $begin = '// >>> scoop-aoks firefox launch-on-login >>>'
    $end = '// <<< scoop-aoks firefox launch-on-login <<<'
    $block = @(
        $begin
        'user_pref("browser.startup.windowsLaunchOnLogin.defaultEnabled", false);'
        'user_pref("browser.startup.windowsLaunchOnLogin.alreadyApplied", true);'
        $end
    ) -join "`r`n"

    $content = ''
    if (Test-Path -LiteralPath $userJs) {
        try {
            $content = [System.IO.File]::ReadAllText($userJs)
        } catch {
            return
        }
    } else {
        try {
            New-Item -ItemType Directory -Path $profileDir -Force | Out-Null
        } catch {
            return
        }
    }

    $pattern = '(?s)' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end)
    if ([regex]::IsMatch($content, $pattern)) {
        $evaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($match) $block }
        $content = [regex]::Replace($content, $pattern, $evaluator)
    } else {
        if ($content.Length -gt 0) {
            $content = $content.TrimEnd("`r", "`n") + "`r`n`r`n"
        }
        $content += $block + "`r`n"
    }

    try {
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($userJs, $content, $utf8NoBom)
    } catch {
    }
}

$appDir = Split-Path -Path $Dir -Parent
if ([string]::IsNullOrWhiteSpace($appDir) -or -not (Test-Path -LiteralPath $appDir)) {
    return
}

$appPrefix = [System.IO.Path]::GetFullPath($appDir).TrimEnd('\') + '\'

Remove-ScoopFirefoxAutostartEntries -Prefix $appPrefix
Remove-ScoopFirefoxScheduledTasks -AppDir $appDir -Prefix $appPrefix

if (-not $Uninstall) {
    Set-FirefoxLaunchOnLoginOptOut -PersistDir $PersistDir
}
