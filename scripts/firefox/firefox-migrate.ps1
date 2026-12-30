<#
.SYNOPSIS
    Imports existing Firefox data into firefox-aoks on first install.

.DESCRIPTION
    WHY THIS SCRIPT EXISTS
    ----------------------
    "firefox-aoks" is a separate Scoop app from the usual extras "firefox" app:
    it has its own app folder (...\apps\firefox-aoks) and its own persist folder
    (...\persist\firefox-aoks). Without migration, a first install would start
    with an empty profile and all bookmarks, passwords, extensions, settings and
    distribution files would appear to be gone.

    This script runs during Scoop's "pre_install" hook. That is before Scoop
    links persisted folders into the app, so whatever this script puts into the
    persist folder becomes the initial persisted data of firefox-aoks.

    WHERE THE DATA COMES FROM (checked in this order)
    -------------------------------------------------
    1) A currently installed Scoop "firefox" app (extras), local or global.
       - Only a real Scoop installation counts: apps\firefox must contain
         firefox.exe together with Scoop install metadata (the same signs
         "scoop list firefox" / Scoop's installed check rely on).
       - A leftover persist\firefox folder from an already uninstalled app is
         NOT used; it could be arbitrarily old/obsolete.
       - Only the persist items declared in the firefox-aoks manifest (see
         -PersistItems, currently "distribution" and "profile") are copied
         from persist\firefox. Other items such as "addition" or "profile.ORG"
         are ignored.
       - The old Scoop firefox autostart entries/tasks are NOT cleaned here;
         the script exports the old app folder in the environment variable
         SCOOP_FIREFOX_MIGRATED_APP_DIR so firefox-cleanup.ps1 (post_install)
         can clean them up as part of the takeover.

    2) Only if no installed Scoop "firefox" was found: a regular (non-Scoop)
       Mozilla Firefox installation on Windows.
       - Located via registry App Paths, Mozilla install keys and the usual
         Program Files / LocalAppData install folders. Any path inside a Scoop
         root is ignored (that would not be a regular installation).
       - The regular Firefox's own autostart entries are left completely alone.
       - Mozilla\Firefox\profiles.ini and installs.ini are read and profiles
         that belong to Scoop (paths under a Scoop root) are ignored.
       - The active profile is chosen in this order:
           1. default target in installs.ini (most reliable),
           2. profile marked "Default=1" in profiles.ini (legacy marker),
           3. another registered profile,
           4. as a fallback for missing/broken ini files: existing profile
              folder under Profiles\* that contains prefs.js.
         Within the same priority the profile with prefs.js wins, then the
         most recently modified prefs.js.
       - Only that active profile is copied to persist\firefox-aoks\profile.
         Other profiles are not migrated.
       - For other persist items (e.g. "distribution"), the same-named file or
         folder is copied from the regular Firefox installation directory when
         present.

    SAFETY RULES
    ------------
      * First install only: if the target persist folder already contains
        anything, the script exits immediately and never overwrites it.
      * Data is copied, never moved. Both source installations stay intact.
      * If Firefox is currently running from the source installation, the
        import is skipped with a warning (copying an in-use profile is unsafe).
      * Copies are made into a staging folder "<target>.migrating" first.
        Only after everything succeeded is it moved into place. On failure the
        staging folder is removed, a warning is shown, and the Scoop install
        continues with a fresh profile.
      * Browser lock files (parent.lock, lock) are excluded from profile
        copies. Directory junctions inside copied trees are not followed.
      * Warnings never abort the Scoop installation.

.PARAMETER PersistDir
    Target persist folder of firefox-aoks, normally passed as $persist_dir by
    Scoop, e.g. C:\ProgramData\scoop\persist\firefox-aoks.

.PARAMETER PersistItems
    The "persist" list from the firefox-aoks manifest ($manifest.persist).
    Entries can be simple names ("profile") or [source, target] pairs
    (for example @("distribution", "custom-dist")). The script uses these as
    the exact list of items to import.

.PARAMETER ScoopDir
    Local (user) Scoop root, normally $scoopdir, e.g. C:\Users\<name>\scoop.
    Used to find a local installation of the Scoop "firefox" app.

.PARAMETER GlobalDir
    Global Scoop root, normally $globaldir, e.g. C:\ProgramData\scoop.
    Used to find a globally installed Scoop "firefox" app.

.PARAMETER FirefoxDataDir
    Firefox profile data folder, defaults to %APPDATA%\Mozilla\Firefox.
    Only used for the regular (non-Scoop) Firefox fallback.

.PARAMETER DefaultInstallDir
    Optional explicit installation folder of a regular Firefox. Useful for
    tests or unusual setups; normally left empty so the folder is detected
    from the registry and standard install locations.

.EXAMPLE
    # Normal use by the firefox-aoks manifest pre_install hook:
    .\firefox-migrate.ps1 -PersistDir $persist_dir -PersistItems $manifest.persist -ScoopDir $scoopdir -GlobalDir $globaldir

.EXAMPLE
    # Standalone test with explicit regular Firefox folders:
    .\firefox-migrate.ps1 -PersistDir 'C:\ProgramData\scoop\persist\firefox-aoks' -FirefoxDataDir 'C:\Users\me\AppData\Roaming\Mozilla\Firefox' -DefaultInstallDir 'C:\Program Files\Mozilla Firefox'

.NOTES
    This script only copies data into a fresh persist folder. It never modifies
    or removes anything in the source Firefox installation or its profile.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$PersistDir,

    [object[]]$PersistItems = @('distribution', 'profile'),

    [string]$ScoopDir,
    [string]$GlobalDir,
    [string]$FirefoxDataDir = (Join-Path $env:APPDATA 'Mozilla\Firefox'),
    [string]$DefaultInstallDir
)

# Converts a path to a normalized absolute path and removes a trailing
# backslash (except for drive roots like "C:\"). Returns $null for empty or
# invalid paths instead of throwing, so callers can skip bad candidates.
function Get-AbsoluteDirectoryPath {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }

    try {
        $full = [System.IO.Path]::GetFullPath($Path)
    } catch {
        return $null
    }

    if ($full.Length -gt 3) {
        $full = $full.TrimEnd('\')
    }

    return $full
}

# Returns $true if $Path is one of $Directories or lies inside one of them.
# Used to decide "is this path inside a Scoop root / inside a Scoop app
# folder?" without being fooled by simple string prefix matches
# (C:\apps\firefox2 is NOT inside C:\apps\firefox).
function Test-PathUnderDirectory {
    param(
        [string]$Path,
        [string[]]$Directories
    )

    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }

    $normalizedPath = $Path.TrimEnd('\')
    if ($normalizedPath.Length -eq 2 -and $normalizedPath[1] -eq ':') {
        $normalizedPath += '\'
    }

    foreach ($directory in @($Directories)) {
        if ([string]::IsNullOrWhiteSpace($directory)) { continue }

        $normalizedDirectory = $directory.TrimEnd('\')
        if ($normalizedPath.Equals($normalizedDirectory, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }

        if ($normalizedPath.StartsWith($normalizedDirectory + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }

    return $false
}

# Collects all Scoop root folders that may hold an installed Scoop firefox:
#   - the root derived from the target persist folder (always included),
#   - the explicit local/global roots passed by the manifest,
#   - when running standalone without explicit roots: the standard
#     %ProgramData%\scoop and %USERPROFILE%\scoop locations.
# Duplicates are removed and results are kept in priority order.
function Get-ScoopBases {
    param(
        [string]$PersistDir,
        [string]$ScoopDir,
        [string]$GlobalDir
    )

    $targetBase = Split-Path -Path (Split-Path -Path $PersistDir -Parent) -Parent
    $raw = @($targetBase, $ScoopDir, $GlobalDir)

    # When run standalone (without explicit Scoop bases), fall back to the
    # standard installation locations. The manifest passes the configured
    # $scoopdir and $globaldir, which also covers custom Scoop roots.
    $programData = [System.Environment]::GetFolderPath('CommonApplicationData')
    $userProfile = [System.Environment]::GetFolderPath('UserProfile')
    if ([string]::IsNullOrWhiteSpace($GlobalDir) -and -not [string]::IsNullOrWhiteSpace($programData)) {
        $raw += (Join-Path -Path $programData -ChildPath 'scoop')
    }
    if ([string]::IsNullOrWhiteSpace($ScoopDir) -and -not [string]::IsNullOrWhiteSpace($userProfile)) {
        $raw += (Join-Path -Path $userProfile -ChildPath 'scoop')
    }

    $bases = @()
    foreach ($candidate in $raw) {
        $full = Get-AbsoluteDirectoryPath -Path $candidate
        if ($null -eq $full) { continue }
        if ($bases -notcontains $full) { $bases += $full }
    }

    return $bases
}

# Turns the manifest's persist definition into a clean list of Source/Target
# pairs. Handles both "profile" and @("distribution", "dist") forms and
# normalizes slashes; empty or invalid entries are skipped.
function Get-PersistDefinitions {
    param([object[]]$Items)

    $definitions = @()
    foreach ($item in @($Items)) {
        if ($null -eq $item) { continue }

        $source = $null
        $target = $null
        if ($item -is [string]) {
            $source = $item
            $target = $item
        } elseif ($item -is [System.Collections.IEnumerable]) {
            $parts = @($item)
            if ($parts.Count -gt 0) { $source = [string]$parts[0] }
            if ($parts.Count -gt 1) { $target = [string]$parts[1] }
            if ([string]::IsNullOrWhiteSpace($target)) { $target = $source }
        } else {
            continue
        }

        if ([string]::IsNullOrWhiteSpace($source) -or [string]::IsNullOrWhiteSpace($target)) { continue }

        $source = $source.Trim().Replace('/', '\').Trim('\')
        $target = $target.Trim().Replace('/', '\').Trim('\')
        if ([string]::IsNullOrWhiteSpace($source) -or [string]::IsNullOrWhiteSpace($target)) { continue }

        $definitions += [pscustomobject]@{
            Source = $source
            Target = $target
        }
    }

    return $definitions
}

# Checks whether any currently running "firefox" process was started from
# inside $InstallDir. Used to avoid copying a profile while Firefox is using
# it. Processes whose executable path cannot be read are ignored.
function Test-FirefoxRunningFrom {
    param([string]$InstallDir)

    $normalized = Get-AbsoluteDirectoryPath -Path $InstallDir
    if ($null -eq $normalized) { return $false }

    foreach ($process in @(Get-Process -Name firefox -ErrorAction SilentlyContinue)) {
        $path = $null
        try {
            $path = $process.Path
        } catch {
            continue
        }

        if ([string]::IsNullOrWhiteSpace($path)) { continue }
        if (Test-PathUnderDirectory -Path $path -Directories @($normalized)) {
            return $true
        }
    }

    return $false
}

# Detects a REAL installed Scoop "firefox" app in a Scoop root and returns
# information about it, or $null if none is installed.
#
# A real installation must have:
#   <root>\apps\firefox\<version>\firefox.exe
# plus Scoop install metadata (scoop-install.json / install.json or a current
# manifest, depending on the Scoop version), where <version> can also be the
# "current" junction. This mirrors what "scoop list" treats as installed.
# A persist folder without such an app folder does NOT count (leftover data).
function Get-ScoopFirefoxInstall {
    param([string]$Base)

    # Matches what `scoop list` considers an installed app: an app directory
    # with a runnable current/version installation and Scoop install metadata.
    $appDir = Join-Path -Path $Base -ChildPath 'apps\firefox'
    if (-not (Test-Path -LiteralPath $appDir -PathType Container)) { return $null }

    $candidates = @()
    $currentDir = Join-Path -Path $appDir -ChildPath 'current'
    if (Test-Path -LiteralPath $currentDir -PathType Container) {
        $candidates += $currentDir
    }
    $candidates += @(Get-ChildItem -LiteralPath $appDir -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'current' -and $_.Name -notlike '_*.old*' } | ForEach-Object { $_.FullName })

    foreach ($candidateDir in $candidates) {
        if (-not (Test-Path -LiteralPath (Join-Path -Path $candidateDir -ChildPath 'firefox.exe') -PathType Leaf)) { continue }

        $hasMetadata = $false
        foreach ($metadataName in @('scoop-install.json', 'install.json', 'scoop-manifest.json', 'manifest.json')) {
            if (Test-Path -LiteralPath (Join-Path -Path $candidateDir -ChildPath $metadataName) -PathType Leaf) {
                $hasMetadata = $true
                break
            }
        }
        if (-not $hasMetadata) { continue }

        return [pscustomobject]@{
            Base = $Base
            AppDir = $appDir
            VersionDir = $candidateDir
            PersistDir = (Join-Path -Path $Base -ChildPath 'persist\firefox')
        }
    }

    return $null
}

# Reads the unnamed (default) string value of a registry key. Returns $null
# if the key/value is missing or inaccessible.
function Get-RegistryDefaultValue {
    param([string]$KeyPath)

    try {
        $key = Get-Item -LiteralPath $KeyPath -ErrorAction Stop
        $value = $key.GetValue('')
        if ($value -is [string]) { return $value }
    } catch {
    }

    return $null
}

# Finds the installation folder of a regular (non-Scoop) Windows Firefox.
# Candidates are checked in this order:
#   1. explicit -DefaultInstallDir (tests/unusual setups),
#   2. registry App Paths\firefox.exe entries (HKLM/HKCU, 64/32-bit view),
#   3. Mozilla\Mozilla Firefox\<version>\Main registry entries
#      ("Install Directory" / "PathToExe"),
#   4. standard Program Files / Program Files (x86) / LocalAppData folders.
# A candidate is accepted only if it is not inside a Scoop root and actually
# contains firefox.exe, so stale registry entries pointing to removed
# installations are ignored.
function Find-DefaultFirefoxInstallDir {
    param(
        [string[]]$Bases,
        [string]$DefaultInstallDir
    )

    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($DefaultInstallDir)) {
        $candidates += $DefaultInstallDir
    }

    $appPathKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\firefox.exe',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\firefox.exe',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\firefox.exe',
        'HKCU:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\firefox.exe'
    )
    foreach ($keyPath in $appPathKeys) {
        $raw = Get-RegistryDefaultValue -KeyPath $keyPath
        if ([string]::IsNullOrWhiteSpace($raw)) { continue }

        $exe = $raw.Trim()
        if ($exe.StartsWith('"')) {
            $end = $exe.IndexOf('"', 1)
            if ($end -gt 1) { $exe = $exe.Substring(1, $end - 1) }
        } else {
            $match = [regex]::Match($exe, '^(.+?\.exe)(?:\s|$)', 'IgnoreCase')
            if ($match.Success) { $exe = $match.Groups[1].Value }
        }

        $parent = Split-Path -Path $exe -Parent
        if (-not [string]::IsNullOrWhiteSpace($parent)) {
            $candidates += $parent
        }
    }

    $mozillaKeys = @(
        'HKLM:\SOFTWARE\Mozilla\Mozilla Firefox',
        'HKLM:\SOFTWARE\WOW6432Node\Mozilla\Mozilla Firefox',
        'HKCU:\SOFTWARE\Mozilla\Mozilla Firefox',
        'HKCU:\SOFTWARE\WOW6432Node\Mozilla\Mozilla Firefox'
    )
    foreach ($rootPath in $mozillaKeys) {
        if (-not (Test-Path -LiteralPath $rootPath)) { continue }

        $versionNames = @()
        try {
            $rootKey = Get-Item -LiteralPath $rootPath -ErrorAction Stop
            $versionNames = @($rootKey.GetSubKeyNames() | Where-Object { $_ -match '^\d' })
            $currentVersion = $rootKey.GetValue('CurrentVersion')
            if ($currentVersion -is [string] -and -not [string]::IsNullOrWhiteSpace($currentVersion)) {
                $versionNames = @($versionNames) + @($currentVersion)
            }
        } catch {
            continue
        }

        foreach ($versionName in ($versionNames | Select-Object -Unique)) {
            $mainPath = Join-Path -Path $rootPath -ChildPath "$versionName\Main"
            try {
                $mainKey = Get-Item -LiteralPath $mainPath -ErrorAction Stop
            } catch {
                continue
            }

            $installDir = $mainKey.GetValue('Install Directory')
            if ($installDir -is [string] -and -not [string]::IsNullOrWhiteSpace($installDir)) {
                $candidates += $installDir
            }

            $pathToExe = $mainKey.GetValue('PathToExe')
            if ($pathToExe -is [string] -and -not [string]::IsNullOrWhiteSpace($pathToExe)) {
                $parent = Split-Path -Path $pathToExe -Parent
                if (-not [string]::IsNullOrWhiteSpace($parent)) {
                    $candidates += $parent
                }
            }
        }
    }

    $programFiles = [System.Environment]::GetFolderPath('ProgramFiles')
    $programFilesX86 = [System.Environment]::GetFolderPath('ProgramFilesX86')
    $localAppData = [System.Environment]::GetFolderPath('LocalApplicationData')
    if (-not [string]::IsNullOrWhiteSpace($programFiles)) {
        $candidates += (Join-Path -Path $programFiles -ChildPath 'Mozilla Firefox')
    }
    if (-not [string]::IsNullOrWhiteSpace($programFilesX86)) {
        $candidates += (Join-Path -Path $programFilesX86 -ChildPath 'Mozilla Firefox')
    }
    if (-not [string]::IsNullOrWhiteSpace($localAppData)) {
        $candidates += (Join-Path -Path $localAppData -ChildPath 'Mozilla Firefox')
        $candidates += (Join-Path -Path $localAppData -ChildPath 'Programs\Mozilla Firefox')
    }

    foreach ($candidate in $candidates) {
        $full = Get-AbsoluteDirectoryPath -Path $candidate
        if ($null -eq $full) { continue }
        if (Test-PathUnderDirectory -Path $full -Directories $Bases) { continue }
        if (-not (Test-Path -LiteralPath (Join-Path -Path $full -ChildPath 'firefox.exe') -PathType Leaf)) { continue }
        return $full
    }

    return $null
}

# Minimal parser for Firefox's profiles.ini / installs.ini files.
# Returns a list of hashtables: @{ Name = "<section>"; Values = @{ key = value } }
# Blank lines and ;/# comments are ignored; surrounding quotes are removed.
function Read-IniSections {
    param([string]$Path)

    $sections = @()
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $sections }

    $current = $null
    foreach ($line in @(Get-Content -LiteralPath $Path -ErrorAction SilentlyContinue)) {
        $trimmed = $line.Trim()
        if ($trimmed.Length -eq 0 -or $trimmed.StartsWith(';') -or $trimmed.StartsWith('#')) { continue }

        if ($trimmed -match '^\[(.+)\]$') {
            $current = @{ Name = $Matches[1].Trim(); Values = @{} }
            $sections += $current
            continue
        }

        if ($null -eq $current) { continue }

        $separator = $trimmed.IndexOf('=')
        if ($separator -lt 1) { continue }

        $key = $trimmed.Substring(0, $separator).Trim()
        $value = $trimmed.Substring($separator + 1).Trim()
        if ($value.Length -ge 2) {
            $first = $value[0]
            $last = $value[$value.Length - 1]
            if (($first -eq '"' -and $last -eq '"') -or ($first -eq "'" -and $last -eq "'")) {
                $value = $value.Substring(1, $value.Length - 2)
            }
        }

        $current.Values[$key] = $value
    }

    return $sections
}

# Converts a "Path"/"Default" value from profiles.ini or installs.ini into an
# absolute folder path. Relative paths are resolved against FirefoxDataDir
# unless "IsRelative=0" is set, and forward slashes are accepted.
function Resolve-FirefoxProfilePath {
    param(
        [string]$FirefoxDataDir,
        [string]$ProfilePath,
        [string]$IsRelative
    )

    if ([string]::IsNullOrWhiteSpace($ProfilePath)) { return $null }

    $path = $ProfilePath.Trim().Replace('/', '\')
    $relative = $true
    if ($IsRelative -eq '0') { $relative = $false }
    if ([System.IO.Path]::IsPathRooted($path)) { $relative = $false }

    if ($relative) {
        $path = Join-Path -Path $FirefoxDataDir -ChildPath $path
    }

    return Get-AbsoluteDirectoryPath -Path $path
}

# Returns $true for profile paths that are managed by Scoop: anything inside
# a Scoop root, or any path containing \persist\firefox[-aoks]\ or
# \apps\firefox[-aoks]\. Such profiles are never imported as a "regular
# Firefox" profile.
function Test-ScoopProfilePath {
    param(
        [string]$Path,
        [string[]]$Bases
    )

    $normalized = Get-AbsoluteDirectoryPath -Path $Path
    if ($null -eq $normalized) { return $true }
    if (Test-PathUnderDirectory -Path $normalized -Directories $Bases) { return $true }
    if ($normalized -match '(?i)\\persist\\firefox(?:-aoks)?(?:\\|$)') { return $true }
    if ($normalized -match '(?i)\\apps\\firefox(?:-aoks)?(?:\\|$)') { return $true }

    return $false
}

# Returns the last write time used to rank profiles: prefs.js's modification
# time if prefs.js exists, otherwise the profile folder's own modification
# time. Used only as the final tie-breaker between profiles of equal priority.
function Get-ProfileLastWriteUtc {
    param([string]$Path)

    $prefsPath = Join-Path -Path $Path -ChildPath 'prefs.js'
    if (Test-Path -LiteralPath $prefsPath -PathType Leaf) {
        try {
            $prefsItem = Get-Item -LiteralPath $prefsPath -Force -ErrorAction Stop
            return $prefsItem.LastWriteTimeUtc
        } catch {
        }
    }

    try {
        $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        return $item.LastWriteTimeUtc
    } catch {
        return [datetime]::MinValue
    }
}

# Chooses the active profile of a regular Firefox installation.
#
# Reads profiles.ini and installs.ini from FirefoxDataDir and builds a
# candidate list, skipping profiles that belong to Scoop. Each candidate gets:
#   Rank 0 = listed as default in installs.ini (Firefox's authoritative record)
#   Rank 1 = marked "Default=1" in a [Profile*] section (legacy default)
#   Rank 2 = other profile registered in profiles.ini
#   Rank 3 = unregistered folder under Profiles\* containing prefs.js
#            (fallback for missing/broken ini files)
#   PrefsRank 0 = has prefs.js, 1 = no prefs.js
# The candidate with the lowest Rank, then lowest PrefsRank, then newest
# prefs.js modification time is returned. Returns $null if nothing is found.
function Get-FirefoxActiveProfileDir {
    param(
        [string]$FirefoxDataDir,
        [string[]]$Bases
    )

    $profiles = @{}
    $installDefaults = @{}
    $iniFiles = @(
        (Join-Path -Path $FirefoxDataDir -ChildPath 'profiles.ini'),
        (Join-Path -Path $FirefoxDataDir -ChildPath 'installs.ini')
    )

    foreach ($iniFile in $iniFiles) {
        foreach ($section in @(Read-IniSections -Path $iniFile)) {
            $sectionName = [string]$section.Name

            if ($sectionName -match '^(?i:Profile)') {
                $profilePath = Resolve-FirefoxProfilePath -FirefoxDataDir $FirefoxDataDir -ProfilePath ([string]$section.Values['Path']) -IsRelative ([string]$section.Values['IsRelative'])
                if ($null -eq $profilePath) { continue }
                if (-not (Test-Path -LiteralPath $profilePath -PathType Container)) { continue }
                if (Test-ScoopProfilePath -Path $profilePath -Bases $Bases) { continue }

                $key = $profilePath.ToLowerInvariant()
                $isDefault = ([string]$section.Values['Default']) -eq '1'
                if ($profiles.ContainsKey($key)) {
                    if ($isDefault) {
                        $profiles[$key].IsDefault = $true
                        if (-not $profiles[$key].IsInstallDefault) { $profiles[$key].Rank = 1 }
                    }
                    continue
                }

                # An installs.ini default (processed below) is more authoritative
                # than the legacy Default=1 flag in a [Profile*] section.
                $rank = 2
                if ($isDefault) { $rank = 1 }
                $hasPrefs = Test-Path -LiteralPath (Join-Path -Path $profilePath -ChildPath 'prefs.js') -PathType Leaf
                $prefsRank = 1
                if ($hasPrefs) { $prefsRank = 0 }

                $profiles[$key] = [pscustomobject]@{
                    Path = $profilePath
                    IsDefault = $isDefault
                    IsInstallDefault = $false
                    FromSection = $true
                    HasPrefs = $hasPrefs
                    LastWriteUtc = (Get-ProfileLastWriteUtc -Path $profilePath)
                    Rank = $rank
                    PrefsRank = $prefsRank
                }
            } elseif ($sectionName -match '^(?i:Install)') {
                $defaultPath = Resolve-FirefoxProfilePath -FirefoxDataDir $FirefoxDataDir -ProfilePath ([string]$section.Values['Default']) -IsRelative ''
                if ($null -eq $defaultPath) { continue }
                if (-not (Test-Path -LiteralPath $defaultPath -PathType Container)) { continue }
                if (Test-ScoopProfilePath -Path $defaultPath -Bases $Bases) { continue }

                $installDefaults[$defaultPath.ToLowerInvariant()] = $defaultPath
            }
        }
    }

    foreach ($key in @($installDefaults.Keys)) {
        $defaultPath = $installDefaults[$key]
        if ($profiles.ContainsKey($key)) {
            $profiles[$key].IsInstallDefault = $true
            $profiles[$key].Rank = 0
            continue
        }

        $hasPrefs = Test-Path -LiteralPath (Join-Path -Path $defaultPath -ChildPath 'prefs.js') -PathType Leaf
        $prefsRank = 1
        if ($hasPrefs) { $prefsRank = 0 }

        $profiles[$key] = [pscustomobject]@{
            Path = $defaultPath
            IsDefault = $false
            IsInstallDefault = $true
            FromSection = $false
            HasPrefs = $hasPrefs
            LastWriteUtc = (Get-ProfileLastWriteUtc -Path $defaultPath)
            Rank = 0
            PrefsRank = $prefsRank
        }
    }

    # Fallback for broken or missing ini files: existing profile directories
    # with prefs.js that are not registered and not managed by Scoop.
    $profilesRoot = Join-Path -Path $FirefoxDataDir -ChildPath 'Profiles'
    if (Test-Path -LiteralPath $profilesRoot -PathType Container) {
        foreach ($directory in @(Get-ChildItem -LiteralPath $profilesRoot -Directory -Force -ErrorAction SilentlyContinue)) {
            $path = $directory.FullName.TrimEnd('\')
            if (Test-ScoopProfilePath -Path $path -Bases $Bases) { continue }

            $key = $path.ToLowerInvariant()
            if ($profiles.ContainsKey($key)) { continue }

            $hasPrefs = Test-Path -LiteralPath (Join-Path -Path $path -ChildPath 'prefs.js') -PathType Leaf
            if (-not $hasPrefs) { continue }

            $profiles[$key] = [pscustomobject]@{
                Path = $path
                IsDefault = $false
                IsInstallDefault = $false
                FromSection = $false
                HasPrefs = $true
                LastWriteUtc = (Get-ProfileLastWriteUtc -Path $path)
                Rank = 3
                PrefsRank = 0
            }
        }
    }

    $candidates = @($profiles.Values)
    if ($candidates.Count -eq 0) { return $null }

    $best = @($candidates | Sort-Object -Property Rank, PrefsRank, @{ Expression = { $_.LastWriteUtc }; Descending = $true } | Select-Object -First 1)[0]
    if ($null -eq $best) { return $null }

    return $best.Path
}

# Copies a whole folder tree with robocopy into $Destination.
#   /E        copy subfolders including empty ones
#   /COPY:DAT /DCOPY:DAT  copy data/attributes/timestamps
#   /XJ       do not follow directory junctions (avoids loops)
#   /R:2 /W:1 retry twice, wait 1 second between retries
#   /XF ...   optionally skip browser lock files (parent.lock, lock)
# Robocopy exit codes below 8 mean success. Returns $true or $false.
function Copy-TreeRobocopy {
    param(
        [string]$Source,
        [string]$Destination,
        [switch]$ExcludeBrowserLocks
    )

    $parent = Split-Path -Path $Destination -Parent
    if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }

    $robocopyArgs = @(
        $Source,
        $Destination,
        '/E',
        '/COPY:DAT',
        '/DCOPY:DAT',
        '/XJ'
    )
    if ($ExcludeBrowserLocks) {
        $robocopyArgs += @('/XF', 'parent.lock', 'lock')
    }
    $robocopyArgs += @(
        '/R:2',
        '/W:1',
        '/NFL',
        '/NDL',
        '/NJH',
        '/NJS',
        '/NP'
    )
    & robocopy @robocopyArgs | Out-Null
    return ($LASTEXITCODE -lt 8)
}

# Copies one persist item. If the source is a folder, robocopy is used (see
# Copy-TreeRobocopy); if it is a single file, Copy-Item copies it.
# Creates missing parent folders of the destination. Returns $true on success.
function Copy-PersistEntry {
    param(
        [string]$Source,
        [string]$Destination,
        [switch]$ExcludeBrowserLocks
    )

    $parent = Split-Path -Path $Destination -Parent
    if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }

    $item = Get-Item -LiteralPath $Source -Force -ErrorAction Stop
    if ($item.PSIsContainer) {
        return (Copy-TreeRobocopy -Source $Source -Destination $Destination -ExcludeBrowserLocks:$ExcludeBrowserLocks)
    }

    Copy-Item -LiteralPath $Source -Destination $Destination -Force -ErrorAction Stop
    return $true
}

# Moves the fully prepared staging folder to the final persist path.
# At this point the target is either absent or an empty directory (checked
# earlier), so it is removed first if necessary. If moving fails, the staging
# folder is deleted and a warning is shown; returns $true or $false.
function Complete-PersistMigration {
    param(
        [string]$Staging,
        [string]$PersistDir
    )

    try {
        if (Test-Path -LiteralPath $PersistDir) {
            Remove-Item -LiteralPath $PersistDir -Recurse -Force -ErrorAction Stop
        }
        Move-Item -LiteralPath $Staging -Destination $PersistDir -ErrorAction Stop
        return $true
    } catch {
        Remove-Item -LiteralPath $Staging -Recurse -Force -ErrorAction SilentlyContinue
        Write-Warning "Could not move imported Firefox data into '$PersistDir': $($_.Exception.Message)"
        return $false
    }
}

# ---------------------------------------------------------------------------
# MAIN FLOW
# ---------------------------------------------------------------------------

# Normalize the target path first; without a valid target there is nothing to do.
$PersistDir = Get-AbsoluteDirectoryPath -Path $PersistDir
if ($null -eq $PersistDir) { return }

# Cleared on every run; set only when an installed Scoop firefox is taken over so
# the cleanup hook knows to remove that old installation's autostart leftovers.
[System.Environment]::SetEnvironmentVariable('SCOOP_FIREFOX_MIGRATED_APP_DIR', $null)

# Parse the persist list from the manifest (e.g. "distribution", "profile").
$Definitions = @(Get-PersistDefinitions -Items $PersistItems)
if ($Definitions.Count -eq 0) { return }

# FIRST-INSTALL CHECK:
# Never overwrite data that already belongs to firefox-aoks.
# If the target persist folder exists and contains ANY file or folder, stop
# silently. That covers updates/reinstalls and guarantees existing user data
# is never touched.
if (Test-Path -LiteralPath $PersistDir) {
    $persistItem = Get-Item -LiteralPath $PersistDir -Force -ErrorAction SilentlyContinue
    if ($null -eq $persistItem -or -not $persistItem.PSIsContainer) { return }
    $existing = Get-ChildItem -LiteralPath $PersistDir -Force -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $existing) { return }
}

# Scoop roots to search for an installed Scoop firefox. $targetBase is the root
# that contains the target persist folder (normally the same root as the
# firefox-aoks installation being performed).
$Bases = @(Get-ScoopBases -PersistDir $PersistDir -ScoopDir $ScoopDir -GlobalDir $GlobalDir)
$targetBase = Get-AbsoluteDirectoryPath -Path (Split-Path -Path (Split-Path -Path $PersistDir -Parent) -Parent)
# All copied data goes here first; $PersistDir is only replaced at the very end.
$staging = "$PersistDir.migrating"

# ---------------------------------------------------------------------------
# 1. Currently installed Scoop firefox (local or global). Leftover persist
#    data from an uninstalled firefox app is intentionally ignored.
# ---------------------------------------------------------------------------

# Collect every real Scoop firefox installation found in the Scoop roots.
# Priority 0 = installed in the same Scoop root as the target; priority 1 =
# the other root (for example a local firefox-aoks taking over global extras
# firefox). On a tie the first root wins (target root comes first in $Bases).
$scoopInstalls = @()
foreach ($base in $Bases) {
    $install = Get-ScoopFirefoxInstall -Base $base
    if ($null -eq $install) { continue }

    $priority = 0
    if ($base -ine $targetBase) { $priority += 1 }
    $install | Add-Member -NotePropertyName Priority -NotePropertyValue $priority
    $scoopInstalls += $install
}

$selectedScoop = @($scoopInstalls | Sort-Object -Property Priority | Select-Object -First 1)[0]
if ($null -ne $selectedScoop) {
    # Copying a profile that is currently open in Firefox can produce a broken
    # or inconsistent copy, so skip the import with a clear warning instead.
    if (Test-FirefoxRunningFrom -InstallDir $selectedScoop.AppDir) {
        Write-Warning "Scoop firefox is running from '$($selectedScoop.AppDir)'. Skipping import of its persistent data to avoid copying an in-use profile. Close Firefox and reinstall firefox-aoks to retry."
        return
    }

    Write-Host "Found installed Scoop firefox at '$($selectedScoop.AppDir)'. Copying its persisted items to '$PersistDir'..."

    # Start with a clean staging folder.
    if (Test-Path -LiteralPath $staging) {
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path $staging -Force | Out-Null

    # Copy each manifest persist item from <old persist>\<source> to
    # <staging>\<target>. Missing items are noted and skipped; a failed copy
    # aborts the whole migration (the staging folder is discarded).
    $copiedItems = @()
    $missingItems = @()
    $failed = $false
    foreach ($definition in $Definitions) {
        $sourcePath = Join-Path -Path $selectedScoop.PersistDir -ChildPath $definition.Source
        if (-not (Test-Path -LiteralPath $sourcePath)) {
            $missingItems += $definition.Source
            continue
        }

        $destinationPath = Join-Path -Path $staging -ChildPath $definition.Target
        # Skip stale browser lock files when copying the profile.
        $isProfileItem = ($definition.Source -ieq 'profile') -or ($definition.Target -ieq 'profile')
        try {
            $ok = Copy-PersistEntry -Source $sourcePath -Destination $destinationPath -ExcludeBrowserLocks:$isProfileItem
        } catch {
            $ok = $false
        }

        if (-not $ok) {
            $failed = $true
            break
        }
        $copiedItems += $definition.Source
    }

    if ($failed) {
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        Write-Warning "Copying persisted data from '$($selectedScoop.PersistDir)' failed. Continuing with fresh data."
        return
    }

    if ($copiedItems.Count -eq 0) {
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        Write-Warning "Scoop firefox is installed at '$($selectedScoop.AppDir)', but none of the persisted items ($(($Definitions | ForEach-Object { $_.Source }) -join ', ')) exist in '$($selectedScoop.PersistDir)'. Continuing with fresh data."
        return
    }

    if ($missingItems.Count -gt 0) {
        Write-Warning "Some persisted items of Scoop firefox were not found in '$($selectedScoop.PersistDir)': $($missingItems -join ', ')."
    }

    # Everything copied: move staging into place. Then tell the cleanup hook
    # (through the environment variable) which old Scoop firefox installation
    # was replaced, so its Scoop-owned autostart entries/tasks get cleaned up.
    if (Complete-PersistMigration -Staging $staging -PersistDir $PersistDir) {
        [System.Environment]::SetEnvironmentVariable('SCOOP_FIREFOX_MIGRATED_APP_DIR', $selectedScoop.AppDir)
        Write-Host "Copied persisted item(s) from Scoop firefox: $($copiedItems -join ', ')."
    }
    return
}

# ---------------------------------------------------------------------------
# 2. Regular (non-Scoop) Firefox installation.
#    Only reached when no installed Scoop firefox was found above.
# ---------------------------------------------------------------------------

# Find a normal Windows Firefox installation (registry + standard folders).
$installDir = Find-DefaultFirefoxInstallDir -Bases $Bases -DefaultInstallDir $DefaultInstallDir
if ($null -eq $installDir) { return }

# Same safety rule as above: do not copy while Firefox is running.
if (Test-FirefoxRunningFrom -InstallDir $installDir) {
    Write-Warning "Firefox is running from '$installDir'. Skipping import of its persisted data to avoid copying an in-use profile. Close Firefox and reinstall firefox-aoks to retry."
    return
}

# Determine whether the manifest wants a profile, and if so, which profile is
# the active one of the regular Firefox installation.
$profileDir = $null
$needsProfile = $false
foreach ($definition in $Definitions) {
    if ($definition.Source -ieq 'profile') {
        $needsProfile = $true
        break
    }
}
if ($needsProfile) {
    $profileDir = Get-FirefoxActiveProfileDir -FirefoxDataDir $FirefoxDataDir -Bases $Bases
}

# Resolve each manifest persist item to a real source path:
#   "profile"       -> the active regular Firefox profile found above
#   anything else   -> <regular Firefox install dir>\<item>, e.g. "distribution"
$resolvedItems = @()
foreach ($definition in $Definitions) {
    if ($definition.Source -ieq 'profile') {
        if ($null -ne $profileDir) {
            $resolvedItems += [pscustomobject]@{
                Source = $profileDir
                Target = $definition.Target
                IsProfile = $true
            }
        }
        continue
    }

    $candidate = Join-Path -Path $installDir -ChildPath $definition.Source
    if (Test-Path -LiteralPath $candidate) {
        $resolvedItems += [pscustomobject]@{
            Source = $candidate
            Target = $definition.Target
            IsProfile = $false
        }
    }
}

if ($resolvedItems.Count -eq 0) {
    if ($needsProfile -and $null -eq $profileDir) {
        Write-Warning "Firefox is installed at '$installDir', but no active profile was found in '$FirefoxDataDir'. Continuing with fresh data."
    } else {
        Write-Warning "Firefox is installed at '$installDir', but none of the persisted items ($(($Definitions | ForEach-Object { $_.Source }) -join ', ')) could be located. Continuing with fresh data."
    }
    return
}

# Start with a clean staging folder.
if (Test-Path -LiteralPath $staging) {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
}
New-Item -ItemType Directory -Path $staging -Force | Out-Null

# Copy the resolved items into the staging folder; any failure discards the
# staging folder and leaves the source installation completely untouched.
Write-Host "Found Firefox at '$installDir'. Importing persisted items into '$PersistDir'..."
$failed = $false
$importedTargets = @()
foreach ($entry in $resolvedItems) {
    $destinationPath = Join-Path -Path $staging -ChildPath $entry.Target
    try {
        $ok = Copy-PersistEntry -Source $entry.Source -Destination $destinationPath -ExcludeBrowserLocks:$entry.IsProfile
    } catch {
        $ok = $false
    }

    if (-not $ok) {
        $failed = $true
        break
    }
    $importedTargets += $entry.Target
}

if ($failed) {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    Write-Warning "Copying persisted data from Firefox at '$installDir' failed. Continuing with fresh data."
    return
}

# Move staging into place only after everything succeeded. No env var is set
# here: the regular Firefox installation keeps its own autostart entries.
if (Complete-PersistMigration -Staging $staging -PersistDir $PersistDir) {
    if ($needsProfile -and $null -ne $profileDir) {
        Write-Host "Imported active Firefox profile from '$profileDir' into the persisted Scoop profile."
    }
    Write-Host "Imported persisted item(s) into firefox-aoks: $($importedTargets -join ', ')."
}
