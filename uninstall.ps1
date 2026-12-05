param([string]$GameDir)

$ErrorActionPreference = 'Stop'
$requestedDirectory = $GameDir
. "$PSScriptRoot\install.ps1"
$directory = Find-Dungeonbound $requestedDirectory
if (!(Test-Path -LiteralPath $directory -PathType Container)) {
    throw "Expected a game directory: $directory"
}

foreach ($entry in @('override.cfg', 'dbo')) {
    $source = Join-Path $PSScriptRoot $entry
    $destination = Join-Path $directory $entry
    $receipt = Get-CopyReceipt $directory $entry
    $item = Get-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue
    $matchesCopy = !$item -or ($item.PSIsContainer -eq ($entry -eq 'dbo') -and !(Test-ReparsePoint $item))
    if (Test-OverlayLink $item $source) {
        Remove-OverlayEntry $item
    } elseif ($matchesCopy -and (Test-CopyReceipt $receipt $source)) {
        if ($item) {
            Remove-OverlayEntry $item
        }
        [IO.File]::Delete($receipt)
    }
}

Write-Host "Removed Dungeonbound Overlay from $directory"
