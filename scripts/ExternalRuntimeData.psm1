Set-StrictMode -Version 3.0

function Move-DirectoryContent {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string] $From,

        [Parameter(Mandatory = $true)]
        [string] $To
    )

    foreach ($item in Get-ChildItem -LiteralPath $From -Force -ErrorAction Stop) {
        $destination = Join-Path $To $item.Name
        $existing = Get-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue

        if ($null -eq $existing) {
            Move-Item -LiteralPath $item.FullName -Destination $destination -Force -ErrorAction Stop
            continue
        }

        $itemIsLink = [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
        $existingIsLink = [bool]($existing.Attributes -band [IO.FileAttributes]::ReparsePoint)

        if (!$itemIsLink -and !$existingIsLink -and $item.PSIsContainer -and $existing.PSIsContainer) {
            # Both are regular directories: merge recursively
            Move-DirectoryContent -From $item.FullName -To $existing.FullName
            [IO.Directory]::Delete($item.FullName)
        } elseif (!$itemIsLink -and !$existingIsLink -and !$item.PSIsContainer -and !$existing.PSIsContainer) {
            # Both are regular files: Target holds the most recently used data, so let it win
            Move-Item -LiteralPath $item.FullName -Destination $existing.FullName -Force -ErrorAction Stop
        } else {
            throw "Cannot merge '$($item.FullName)' into '$destination' because their types conflict. Back up or merge them manually and retry."
        }
    }
}

function Mount-ExternalRuntimeData {
    <#
    .SYNOPSIS
        Persist an application's external runtime data directory through a junction.

    .DESCRIPTION
        Links Target to Source (typically $persist_dir) with an NTFS junction.
        Idempotent and safe whether or not Source already exists:
        - Target missing: creates Source if needed and mounts the junction.
        - Target already linked to Source: leaves the existing link in place.
        - Target is another junction/symlink: unlinks it without touching its target, then mounts Source.
        - Target is a regular directory: merges all items (including hidden ones) into Source, with
          same-name files from Target winning over older copies in Source, then mounts Source.

    .PARAMETER Source
        The persistent storage path, typically $persist_dir (or a subdirectory of it).

    .PARAMETER Target
        The runtime data path the application actually reads and writes.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Source,

        [Parameter(Mandatory = $true, Position = 1)]
        [ValidateNotNullOrEmpty()]
        [string] $Target
    )

    $Source = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Source)
    $Target = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Target)
    $normalizedSource = $Source.TrimEnd('\')

    $targetItem = Get-Item -LiteralPath $Target -Force -ErrorAction SilentlyContinue
    if ($null -ne $targetItem) {
        if (!$targetItem.PSIsContainer) {
            throw "Cannot mount runtime data to '$Target' because it is not a directory."
        }

        if ($targetItem.LinkType -eq 'Junction' -or $targetItem.LinkType -eq 'SymbolicLink') {
            $linkTarget = ([string](@($targetItem.Target)[0])) -replace '^\\\\\?\\', ''
            if ($linkTarget.TrimEnd('\') -eq $normalizedSource) {
                # Already mounted to Source; make sure Source itself exists
                [IO.Directory]::CreateDirectory($Source) | Out-Null
                return
            }

            # Another link: unlink the link only, never its contents
            [IO.Directory]::Delete($targetItem.FullName)
        } elseif ($targetItem.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Cannot mount runtime data to '$Target' because it is an unsupported reparse point."
        } else {
            # Regular directory: move/merge its contents (including hidden items) into Source
            [IO.Directory]::CreateDirectory($Source) | Out-Null
            Move-DirectoryContent -From $targetItem.FullName -To $Source
            # Non-recursive delete only removes an empty directory, so leftover files are never lost
            [IO.Directory]::Delete($targetItem.FullName)
        }
    }

    [IO.Directory]::CreateDirectory($Source) | Out-Null
    # Windows PowerShell 5.1 expands wildcards in New-Item -Target, while PowerShell 6+ resolves it literally
    $linkSource = if ($PSVersionTable.PSVersion.Major -lt 6) { [WildcardPattern]::Escape($Source) } else { $Source }
    New-Item -ItemType Junction -Path $Target -Target $linkSource -ErrorAction Stop | Out-Null
}

function Dismount-ExternalRuntimeData {
    <#
    .SYNOPSIS
        Remove an external runtime data link without deleting persisted data.

    .DESCRIPTION
        Unlinks the junction/symbolic link at Target only (never its contents) and never removes a
        regular directory or file, so data is safe even if the link was replaced by a real directory.
        When -Source is given, only unlinks a link pointing to that path.
        Unlink failures emit a warning instead of aborting uninstall/update hooks.

    .PARAMETER Target
        The runtime data path to unlink.

    .PARAMETER Source
        Optional. Expected link destination, typically $persist_dir. When given, links pointing
        elsewhere are left untouched.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false, Position = 1)]
        [string] $Source,

        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Target
    )

    $Target = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Target)
    $targetItem = Get-Item -LiteralPath $Target -Force -ErrorAction SilentlyContinue
    if ($null -eq $targetItem) {
        return
    }

    if (!$targetItem.PSIsContainer -or ($targetItem.LinkType -ne 'Junction' -and $targetItem.LinkType -ne 'SymbolicLink')) {
        Write-Verbose "Leaving '$Target' untouched because it is not a directory link."
        return
    }

    if ($Source) {
        $Source = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Source)
        $linkTarget = ([string](@($targetItem.Target)[0])) -replace '^\\\\\?\\', ''
        if ($linkTarget.TrimEnd('\') -ne $Source.TrimEnd('\')) {
            Write-Verbose "Leaving link '$Target' untouched because it points to '$linkTarget' instead of '$Source'."
            return
        }
    }

    try {
        [IO.Directory]::Delete($targetItem.FullName)
    } catch {
        Write-Warning "Failed to remove link '$Target': $($_.Exception.Message)"
    }
}

Export-ModuleMember `
    -Function `
    Mount-ExternalRuntimeData, Dismount-ExternalRuntimeData
