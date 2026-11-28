<#
.SYNOPSIS
    Downloads the Space Engineers Dedicated Server and Torch binaries needed to build the plugin.

.DESCRIPTION
    - GameBinaries\  : the DLLs from DedicatedServer64 of the Space Engineers Dedicated Server
                       (Steam app 298740), fetched with DepotDownloader using an anonymous login.
                       Only DLLs are downloaded, not the game content, and no Steam account is needed.
    - TorchBinaries\ : the latest Torch server build from build.torchapi.com.

    These are the folders the project's HintPaths point to, so "GPS Organizer.sln" builds as-is
    afterwards. Always fetches the latest public versions, so the plugin is compiled against
    the same binaries a live server runs.

    Existing GameBinaries\ / TorchBinaries\ folders (for example junctions created by
    "Setup (run before opening plugin).bat") are left alone unless -Force is passed.

.EXAMPLE
    .\tools\Setup-Binaries.ps1
    .\tools\Setup-Binaries.ps1 -Force
#>
[CmdletBinding()]
param(
    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
    [string]$CacheDir = (Join-Path ([IO.Path]::GetTempPath()) 'gps-organizer-build-cache'),
    [string]$DepotDownloaderVersion = '3.4.0',
    [string]$TorchUrl = 'https://build.torchapi.com/job/Torch/job/master/lastSuccessfulBuild/artifact/bin/torch-server.zip',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # the progress bar makes Invoke-WebRequest very slow in Windows PowerShell
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$SteamAppId = 298740 # Space Engineers Dedicated Server, available to anonymous Steam logins
$GameDir = Join-Path $RepoRoot 'GameBinaries'
$TorchDir = Join-Path $RepoRoot 'TorchBinaries'

function Remove-BinariesFolder([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        # Junction/symlink from the setup .bat: delete only the link, never the files it points to.
        [IO.Directory]::Delete($Path)
    }
    else {
        Remove-Item -LiteralPath $Path -Recurse -Force
    }
}

function Test-SkipFolder([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    if ($Force) {
        Remove-BinariesFolder $Path
        return $false
    }
    Write-Host "$Path already exists, skipping (use -Force to replace it)."
    return $true
}

New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null

# --- Space Engineers Dedicated Server DLLs -------------------------------------------------
if (-not (Test-SkipFolder $GameDir)) {
    $ddDir = Join-Path $CacheDir "DepotDownloader-$DepotDownloaderVersion"
    $ddExe = Join-Path $ddDir 'DepotDownloader.exe'
    if (-not (Test-Path -LiteralPath $ddExe)) {
        $ddZip = Join-Path $CacheDir "DepotDownloader-$DepotDownloaderVersion.zip"
        $ddUrl = "https://github.com/SteamRE/DepotDownloader/releases/download/DepotDownloader_$DepotDownloaderVersion/DepotDownloader-windows-x64.zip"
        Write-Host "Downloading DepotDownloader $DepotDownloaderVersion..."
        Invoke-WebRequest -Uri $ddUrl -OutFile $ddZip -UseBasicParsing
        Expand-Archive -LiteralPath $ddZip -DestinationPath $ddDir -Force
    }

    $dsDir = Join-Path $CacheDir 'SpaceEngineersDedicated'
    $fileList = Join-Path $CacheDir 'ds-filelist.txt'
    # Every DLL next to SpaceEngineersDedicated.exe, so MSBuild can resolve transitive references.
    Set-Content -LiteralPath $fileList -Value 'regex:^DedicatedServer64/[^/]+\.dll$' -Encoding ASCII

    Write-Host "Downloading Space Engineers Dedicated Server DLLs (Steam app $SteamAppId, anonymous)..."
    & $ddExe -app $SteamAppId -os windows -filelist $fileList -dir $dsDir
    if ($LASTEXITCODE -ne 0) { throw "DepotDownloader failed with exit code $LASTEXITCODE." }

    $dsBin = Join-Path $dsDir 'DedicatedServer64'
    if (-not (Test-Path -LiteralPath (Join-Path $dsBin 'Sandbox.Game.dll'))) {
        throw "Sandbox.Game.dll was not found in $dsBin. The Dedicated Server layout may have changed."
    }
    New-Item -ItemType Directory -Force -Path $GameDir | Out-Null
    Copy-Item -Path (Join-Path $dsBin '*.dll') -Destination $GameDir -Force
    Write-Host "GameBinaries ready: $((Get-ChildItem -LiteralPath $GameDir -Filter *.dll).Count) DLLs."
}

# --- Torch server ----------------------------------------------------------------------------
if (-not (Test-SkipFolder $TorchDir)) {
    $torchZip = Join-Path $CacheDir 'torch-server.zip'
    Write-Host 'Downloading the latest Torch server build...'
    Invoke-WebRequest -Uri $TorchUrl -OutFile $torchZip -UseBasicParsing
    Expand-Archive -LiteralPath $torchZip -DestinationPath $TorchDir -Force

    foreach ($required in 'Torch.dll', 'Torch.API.dll', 'Torch.Server.exe', 'NLog.dll') {
        if (-not (Test-Path -LiteralPath (Join-Path $TorchDir $required))) {
            throw "$required was not found in $TorchDir. The Torch package layout may have changed."
        }
    }
    Write-Host 'TorchBinaries ready.'
}

Write-Host 'Done. Build with: msbuild "GPS Organizer.sln" /p:Configuration=Release /p:Platform=x64'
