param([string]$GameDir)

function Find-Dungeonbound([string]$RequestedDir) {
    if ($RequestedDir) {
        return (Get-Item -LiteralPath $RequestedDir -ErrorAction Stop).FullName
    }

    $steam = Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue
    $roots = @($steam.SteamPath)
    foreach ($base in @(${env:ProgramFiles(x86)}, $env:ProgramFiles, $env:SystemDrive)) {
        if ($base) {
            $roots += Join-Path "$($base.TrimEnd('\'))\" 'Steam'
        }
    }

    foreach ($root in ($roots | Where-Object { $_ } | Select-Object -Unique)) {
        $libraries = @($root)
        $vdf = Join-Path $root 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf -PathType Leaf) {
            foreach ($line in Get-Content -LiteralPath $vdf) {
                if ($line -match '^\s*"(?:path|[0-9]+)"\s*"([^"]+)"') {
                    $libraries += $Matches[1].Replace('\\', '\')
                }
            }
        }
        foreach ($library in $libraries) {
            $candidate = Join-Path $library 'steamapps\common\Dungeonbound'
            if (Test-Path -LiteralPath $candidate -PathType Container) {
                return (Get-Item -LiteralPath $candidate).FullName
            }
        }
    }
    throw 'Dungeonbound was not found. Pass its game directory with -GameDir.'
}

function Test-ReparsePoint($Item) {
    return $Item -and ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint)
}

function Test-OverlayLink($Item, [string]$Source) {
    return (Test-ReparsePoint $Item) -and @($Item.Target) -contains $Source
}

function Get-OverlaySource([string]$Entry) {
    if ($Entry -eq 'dbo') {
        return Join-Path $PSScriptRoot 'src'
    }
    return Join-Path $PSScriptRoot $Entry
}

function Get-CopyReceipt([string]$Directory, [string]$Entry) {
    return Join-Path $Directory ".dungeonbound-overlay-$Entry.copy"
}

function Test-CopyReceipt([string]$Receipt, [string]$Source) {
    $item = Get-Item -LiteralPath $Receipt -Force -ErrorAction SilentlyContinue
    return $item -and !$item.PSIsContainer -and !(Test-ReparsePoint $item) -and
        ([string](Get-Content -LiteralPath $Receipt -Raw -Encoding UTF8)).TrimEnd() -eq $Source
}

function Remove-OverlayEntry($Item) {
    if ($Item.PSIsContainer) {
        [IO.Directory]::Delete($Item.FullName, !(Test-ReparsePoint $Item))
    } else {
        [IO.File]::Delete($Item.FullName)
    }
}

function Install-Overlay([string]$Directory) {
    $entries = @{ 'override.cfg' = 'SymbolicLink'; 'dbo' = 'Junction' }
    $created = @()
    $receipts = @()
    $pending = @()
    foreach ($entry in $entries.Keys) {
        $source = Get-OverlaySource $entry
        $destination = Join-Path $Directory $entry
        $receipt = Get-CopyReceipt $Directory $entry
        Get-Item -LiteralPath $source -ErrorAction Stop | Out-Null
        $item = Get-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue
        $matchesCopy = $item -and ($item.PSIsContainer -eq ($entry -eq 'dbo')) -and
            !(Test-ReparsePoint $item) -and (Test-CopyReceipt $receipt $source)
        if ((Test-OverlayLink $item $source) -or $matchesCopy) {
            continue
        }
        if ($item -or (Get-Item -LiteralPath $receipt -Force -ErrorAction SilentlyContinue)) {
            throw "Install path is already occupied: $destination or $receipt"
        }
        $pending += $entry
    }

    try {
        foreach ($entry in $pending) {
            $source = Get-OverlaySource $entry
            $destination = Join-Path $Directory $entry
            try {
                $link = New-Item -Path $destination -ItemType $entries[$entry] -Value $source -ErrorAction Stop
                if (!$link) {
                    throw 'PowerShell did not create a link.'
                }
                $created += $link
            } catch {
                Write-Host "Could not create a link for $entry. Installing a copy. ($($_.Exception.Message))"
                $receipt = Get-CopyReceipt $Directory $entry
                $temporary = Join-Path $Directory ('.dungeonbound-overlay-' + [guid]::NewGuid())
                try {
                    Copy-Item -LiteralPath $source -Destination $temporary -Recurse -ErrorAction Stop
                    $receipts += New-Item -Path $receipt -ItemType File -Value $source -ErrorAction Stop
                    if ($entry -eq 'dbo') {
                        [IO.Directory]::Move($temporary, $destination)
                    } else {
                        [IO.File]::Move($temporary, $destination)
                    }
                    $created += Get-Item -LiteralPath $destination -ErrorAction Stop
                } finally {
                    $staged = Get-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
                    if ($staged) {
                        Remove-OverlayEntry $staged
                    }
                }
            }
        }
    } catch {
        foreach ($item in ($created + $receipts)) {
            Remove-OverlayEntry $item
        }
        throw
    }
    Write-Host "Installed Dungeonbound Overlay in $Directory"
}

if ($MyInvocation.InvocationName -ne '.') {
    $ErrorActionPreference = 'Stop'
    $directory = Find-Dungeonbound $GameDir
    if (!(Test-Path -LiteralPath $directory -PathType Container)) {
        throw "Expected a game directory: $directory"
    }
    Install-Overlay $directory
}
