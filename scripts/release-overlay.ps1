param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet('install', 'uninstall')]
    [string]$Action,
    [Parameter(Position = 1)]
    [string]$GameDir
)

$ErrorActionPreference = 'Stop'
$template = [Text.Encoding]::ASCII.GetBytes("[autoload]`n`nDboOverlay=`"*res://dbo/loader.gd`"`n")
$templateBytes = [Convert]::ToBase64String($template)

function Find-Dungeonbound {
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
                return $candidate
            }
        }
    }
    throw 'Dungeonbound was not found. Pass its game directory with -GameDir.'
}

function Get-Entry([string]$Path) {
    Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
}

function Test-SafeEntry($Item, [bool]$Directory) {
    $Item -and $Item.PSIsContainer -eq $Directory -and
        !(($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
          ($Item.Attributes -band [IO.FileAttributes]::Device))
}

function Test-Template([string]$Path) {
    (Test-SafeEntry (Get-Entry $Path) $false) -and
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($Path)) -ceq $templateBytes
}

function Save-Release([string]$Scratch) {
    $repo = 'https://github.com/KyleDerZweite/dungeonbound'
    $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/KyleDerZweite/dungeonbound/releases/latest'
    $version = $release.tag_name
    if ($release.draft -or $release.prerelease -or $version -cnotmatch '^v[0-9]+\.[0-9]+\.[0-9]+\z') {
        throw 'No stable overlay release was found.'
    }

    $name = "dungeonbound-overlay-$version.zip"
    $archive = Join-Path $Scratch $name
    $checksum = Join-Path $Scratch 'checksum'
    $url = "$repo/releases/download/$version/$name"
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $archive
    Invoke-WebRequest -UseBasicParsing -Uri "$url.sha256" -OutFile $checksum
    $digest = [IO.File]::ReadAllText($checksum).TrimEnd("`r", "`n")
    if ($digest -cnotmatch '^([0-9a-f]{64})[ \t][ \t*](.+)\z' -or $Matches[2] -cne $name) {
        throw 'Invalid overlay checksum file.'
    }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $Matches[1]) {
        throw 'Overlay checksum mismatch.'
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $payload = Join-Path $Scratch 'payload'
    [IO.Directory]::CreateDirectory($payload) | Out-Null
    $zip = [IO.Compression.ZipFile]::OpenRead($archive)
    try {
        foreach ($entry in $zip.Entries) {
            $relative = $entry.FullName
            if ($relative -cmatch '^dbo/([a-z0-9_-]+/)*\z') {
                continue
            }
            if ($relative -cne 'override.cfg' -and
                ($relative -cnotmatch '^dbo/([a-z0-9_-]+/)*[a-z0-9_-]+\.gd\z' -or
                 $relative -match '/(?:con|prn|aux|nul|com[0-9]|lpt[0-9])(?:/|\.gd$)')) {
                throw "Unexpected ZIP entry: $relative"
            }
            $target = Join-Path $payload $relative
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target)
            if ((Get-Item -LiteralPath $target).Length -ne $entry.Length) {
                throw "Incomplete ZIP entry: $relative"
            }
        }
    } finally {
        $zip.Dispose()
    }
    if (!(Test-Template (Join-Path $payload 'override.cfg')) -or
        !(Test-SafeEntry (Get-Entry (Join-Path $payload 'dbo/loader.gd')) $false)) {
        throw 'The overlay ZIP is missing its loader or exact override template.'
    }
    [IO.File]::WriteAllText((Join-Path $payload 'version'), "$version`n")
}

function Get-TreeInventory([string]$Path, [string]$Prefix = '') {
    foreach ($item in Get-ChildItem -LiteralPath $Path -Force) {
        if (!(Test-SafeEntry $item $item.PSIsContainer)) {
            throw "Unsafe overlay path: $($item.FullName)"
        }
        $relative = "$Prefix/$($item.Name)"
        if ($item.PSIsContainer) {
            "directory $relative"
            Get-TreeInventory $item.FullName $relative
        } else {
            "$((Get-FileHash -LiteralPath $item.FullName).Hash) $relative"
        }
    }
}

function Assert-Owned {
    $versionPath = Join-Path $state 'version'
    $savedDbo = Join-Path $state 'dbo'
    $gameDbo = Join-Path $game 'dbo'
    if (!(Test-SafeEntry (Get-Entry $state) $true) -or
        !(Test-SafeEntry (Get-Entry $versionPath) $false) -or
        [IO.File]::ReadAllText($versionPath).TrimEnd("`n") -cnotmatch '^v[0-9]+\.[0-9]+\.[0-9]+\z' -or
        !(Test-Template (Join-Path $state 'override.cfg')) -or
        !(Test-SafeEntry (Get-Entry $savedDbo) $true) -or
        !(Test-SafeEntry (Get-Entry (Join-Path $savedDbo 'loader.gd')) $false) -or
        (Get-ChildItem -LiteralPath $state -Force | Where-Object {
            $_.Name -cnotin @('version', 'override.cfg', 'dbo', 'original.cfg')
        })) {
        throw 'The overlay receipt is invalid.'
    }
    if ((Get-Entry $original) -and !(Test-Template $original)) {
        throw 'The saved override is invalid.'
    }
    if (!(Test-Template (Join-Path $game 'override.cfg')) -or
        !(Test-SafeEntry (Get-Entry $gameDbo) $true) -or
        ((Get-TreeInventory $gameDbo | Sort-Object) -join "`n") -cne
        ((Get-TreeInventory $savedDbo | Sort-Object) -join "`n")) {
        throw 'The installed overlay differs from its receipt. No files were changed.'
    }
}

function Move-Entry([string]$From, [string]$To) {
    if ((Get-Entry $From).PSIsContainer) {
        [IO.Directory]::Move($From, $To)
    } else {
        [IO.File]::Move($From, $To)
    }
}

if (!$GameDir) { $GameDir = Find-Dungeonbound }
$gameItem = Get-Item -LiteralPath $GameDir -Force
if (!(Test-SafeEntry $gameItem $true)) {
    throw "Expected a game directory: $GameDir"
}
$game = $gameItem.FullName
$stateName = '.dungeonbound-overlay-release'
$state = Join-Path $game $stateName
$original = Join-Path $state 'original.cfg'
$lock = Join-Path $game "$stateName.lock"
$scratch = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$transaction = $null
try {
    if ($Action -eq 'install') {
        [IO.Directory]::CreateDirectory($scratch) | Out-Null
        Save-Release $scratch
    }
    try {
        New-Item -Path $lock -ItemType Directory | Out-Null
    } catch {
        throw "Could not acquire the overlay transaction directory in $game. See interrupted-install recovery in the user guide. $_"
    }
    $transaction = $lock
    [IO.File]::WriteAllText((Join-Path $transaction 'pid'), "$PID")
    $journal = Join-Path $transaction 'incoming'
    $committed = Join-Path $transaction 'committed'
    $old = Join-Path $transaction 'old'
    $new = Join-Path $transaction 'new'
    [IO.Directory]::CreateDirectory($old) | Out-Null
    [IO.Directory]::CreateDirectory($new) | Out-Null

    $previous = @()
    $adopt = $false
    if (Get-Entry $state) {
        Assert-Owned
        $previous = @('override.cfg', 'dbo', $stateName)
    } elseif ($Action -eq 'uninstall') {
        Write-Host "No release overlay is installed in $game"
        return
    } else {
        foreach ($entry in @('dbo', '.dungeonbound-overlay-override.cfg.copy', '.dungeonbound-overlay-dbo.copy')) {
            if (Get-Entry (Join-Path $game $entry)) {
                throw "Install path is already occupied: $entry"
            }
        }
        $override = Join-Path $game 'override.cfg'
        if (Get-Entry $override) {
            if (!(Test-Template $override)) {
                throw 'The existing override.cfg differs from the overlay template or is unsafe.'
            }
            if ([Console]::IsInputRedirected -or
                (Read-Host 'Adopt the existing overlay override.cfg? Type yes to continue') -cne 'yes') {
                throw 'Override adoption declined.'
            }
            $adopt = $true
            $previous = @('override.cfg')
        }
    }

    $incoming = @()
    if ($Action -eq 'install') {
        $receipt = Join-Path $new $stateName
        Copy-Item -LiteralPath (Join-Path $scratch 'payload') -Destination $receipt -Recurse
        if ($adopt) {
            Copy-Item -LiteralPath $override -Destination (Join-Path $receipt 'original.cfg')
        } elseif (Get-Entry $original) {
            Copy-Item -LiteralPath $original -Destination (Join-Path $receipt 'original.cfg')
        }
        Copy-Item -LiteralPath (Join-Path $receipt 'dbo') -Destination $new -Recurse
        Copy-Item -LiteralPath (Join-Path $receipt 'override.cfg') -Destination $new
        $incoming = @($stateName, 'dbo', 'override.cfg')
    } elseif (Get-Entry $original) {
        Copy-Item -LiteralPath $original -Destination (Join-Path $new 'override.cfg')
        $incoming = @('override.cfg')
    }

    [IO.File]::WriteAllLines($journal, [string[]]$incoming)
    foreach ($entry in $previous) {
        Move-Entry (Join-Path $game $entry) (Join-Path $old $entry)
    }
    foreach ($entry in $incoming) {
        Move-Entry (Join-Path $new $entry) (Join-Path $game $entry)
    }
    [IO.File]::WriteAllText($committed, '')
    if ($Action -eq 'install') {
        $version = [IO.File]::ReadAllText((Join-Path $state 'version')).TrimEnd("`n")
        Write-Host "Installed Dungeonbound Overlay $version in $game"
    } else {
        Write-Host "Uninstalled Dungeonbound Overlay from $game"
    }
} finally {
    try {
        if ($transaction) {
            if ($journal -and !(Get-Entry $committed) -and (Get-Entry $journal)) {
                try {
                    foreach ($entry in [IO.File]::ReadAllLines($journal)) {
                        $staged = Join-Path $new $entry
                        $installed = Join-Path $game $entry
                        if (!(Get-Entry $staged) -and (Get-Entry $installed)) {
                            Move-Entry $installed $staged
                        }
                    }
                    foreach ($entry in @('override.cfg', 'dbo', $stateName)) {
                        $originalEntry = Join-Path $old $entry
                        if (Get-Entry $originalEntry) {
                            Move-Entry $originalEntry (Join-Path $game $entry)
                        }
                    }
                } catch {
                    throw "Rollback failed. Recovery files are in ${transaction}: $_"
                }
            }
            Remove-Item -LiteralPath $transaction -Recurse -Force
        }
    } finally {
        if (Get-Entry $scratch) {
            Remove-Item -LiteralPath $scratch -Recurse -Force
        }
    }
}
