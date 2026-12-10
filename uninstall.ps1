param([string]$GameDir)

$ErrorActionPreference = 'Stop'
$requestedDirectory = $GameDir
. "$PSScriptRoot\install.ps1"
$directory = Find-Dungeonbound $requestedDirectory
if (!(Test-Path -LiteralPath $directory -PathType Container)) {
    throw "Expected a game directory: $directory"
}

foreach ($entry in @('override.cfg', 'dbo')) {
    $sources = @(Get-OverlaySource $entry)
    if ($entry -eq 'dbo') {
        $sources += Join-Path $PSScriptRoot 'dbo'
    }
    $destination = Join-Path $directory $entry
    $receipt = Get-CopyReceipt $directory $entry
    $item = Get-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue
    $matchesCopy = !$item -or ($item.PSIsContainer -eq ($entry -eq 'dbo') -and !(Test-ReparsePoint $item))
    foreach ($source in $sources) {
        if (Test-OverlayLink $item $source) {
            Remove-OverlayEntry $item
            break
        }
        if ($matchesCopy -and (Test-CopyReceipt $receipt $source)) {
            if ($item) {
                Remove-OverlayEntry $item
            }
            [IO.File]::Delete($receipt)
            break
        }
    }
}

Write-Host "Removed Dungeonbound Overlay from $directory"
