[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $false)]
    [string]$ConfigPath,

    [Parameter(Mandatory = $false)]
    [string]$OutputDirectory,

    [Parameter(Mandatory = $false)]
    [string[]]$PackageName,

    [Parameter(Mandatory = $false)]
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $ScriptDir) {
    $ScriptDir = $PSScriptRoot
}
$ProjectRoot = Split-Path -Parent $ScriptDir
Set-Location -Path $ProjectRoot

if (-not $ConfigPath) {
    $ConfigPath = Join-Path -Path $ProjectRoot -ChildPath 'config.json'
}
if (-not $OutputDirectory) {
    $OutputDirectory = Join-Path -Path $ProjectRoot -ChildPath 'packages'
}

if (-not (Test-Path -Path $ConfigPath)) {
    throw [System.IO.FileNotFoundException]::new("Configuration file not found: $ConfigPath")
}
if (-not (Test-Path -Path $OutputDirectory)) {
    New-Item -Path $OutputDirectory -ItemType Directory -Force | Out-Null
}

# Ensure TLS 1.2 on PowerShell 5.1
try {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
}
catch {
    Write-Verbose 'TLS 1.2 already configured by runtime.'
}

$Config = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
$Packages = @($Config.packages)

if ($null -ne $PackageName -and $PackageName.Count -gt 0) {
    $Packages = @($Packages | Where-Object { $PackageName -contains $_.name })
}

$Headers = @{
    'User-Agent' = 'XboxDevModeToolkit/1.0'
    'Accept'     = 'application/vnd.github+json'
}

$Results = New-Object System.Collections.Generic.List[PSCustomObject]

foreach ($Pkg in $Packages) {
    $Name = $Pkg.name
    $Repo = $Pkg.githubRepo
    $Fallback = $Pkg.fallbackUrl

    if ([string]::IsNullOrWhiteSpace($Repo)) {
        $Results.Add([PSCustomObject]@{
            Name        = $Name
            Category    = $Pkg.category
            Status      = 'ManualDownload'
            Version     = ''
            File        = ''
            AppType     = $Pkg.recommendedAppType
            DownloadUrl = $Fallback
        })
        continue
    }

    $ApiUrl = "https://api.github.com/repos/$Repo/releases/latest"
    $Release = $null

    try {
        $Release = Invoke-RestMethod -Uri $ApiUrl -Headers $Headers -Method Get
    }
    catch {
        # Some repos only publish prereleases; fall back to /releases list
        try {
            $AllReleases = @(Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases" -Headers $Headers -Method Get)
            if ($AllReleases.Count -gt 0) {
                $Release = $AllReleases[0]
            }
        }
        catch {
            $Results.Add([PSCustomObject]@{
                Name        = $Name
                Category    = $Pkg.category
                Status      = 'LookupFailed'
                Version     = ''
                File        = ''
                AppType     = $Pkg.recommendedAppType
                DownloadUrl = $Fallback
            })
            continue
        }
    }

    if ($null -eq $Release -or $null -eq $Release.assets) {
        $Results.Add([PSCustomObject]@{
            Name        = $Name
            Category    = $Pkg.category
            Status      = 'NoReleaseAssets'
            Version     = ''
            File        = ''
            AppType     = $Pkg.recommendedAppType
            DownloadUrl = $Fallback
        })
        continue
    }

    $Pattern = if (-not [string]::IsNullOrWhiteSpace($Pkg.assetPattern)) { $Pkg.assetPattern } else { '\.(msixbundle|appxbundle|msix|appx)$' }
    $MatchedAssets = @($Release.assets | Where-Object { $_.name -match $Pattern })

    if ($MatchedAssets.Count -eq 0) {
        $Results.Add([PSCustomObject]@{
            Name        = $Name
            Category    = $Pkg.category
            Status      = 'NoMatchingAsset'
            Version     = $Release.tag_name
            File        = ''
            AppType     = $Pkg.recommendedAppType
            DownloadUrl = $Fallback
        })
        continue
    }

    $Asset = $MatchedAssets[0]
    $DestFile = Join-Path -Path $OutputDirectory -ChildPath $Asset.name

    # Also collect any Microsoft runtime dependency .appx/.msix assets in the same release
    $DepAssets = @($Release.assets | Where-Object {
        $_.name -ne $Asset.name -and $_.name -match '(?i)^Microsoft\..*\.(appx|msix)$'
    })
    if ($DepAssets.Count -gt 0) {
        $DepDir = Join-Path -Path $OutputDirectory -ChildPath 'dependencies'
        if (-not (Test-Path -Path $DepDir)) {
            if ($PSCmdlet.ShouldProcess($DepDir, 'Create dependencies directory')) {
                New-Item -Path $DepDir -ItemType Directory -Force | Out-Null
            }
        }
        foreach ($DepAsset in $DepAssets) {
            $DepDest = Join-Path -Path $DepDir -ChildPath $DepAsset.name
            if ((-not (Test-Path -Path $DepDest)) -or $Force) {
                if ($PSCmdlet.ShouldProcess($DepDest, "Download dependency $($DepAsset.name)")) {
                    Write-Host ("  Dependency -> {0}" -f $DepAsset.name) -ForegroundColor DarkCyan
                    Invoke-WebRequest -Uri $DepAsset.browser_download_url -OutFile $DepDest -Headers @{ 'User-Agent' = 'XboxDevModeToolkit/1.0' } -UseBasicParsing
                }
            }
        }
    }

    if ((Test-Path -Path $DestFile) -and (-not $Force)) {
        $Results.Add([PSCustomObject]@{
            Name        = $Name
            Category    = $Pkg.category
            Status      = 'AlreadyDownloaded'
            Version     = $Release.tag_name
            File        = $Asset.name
            AppType     = $Pkg.recommendedAppType
            DownloadUrl = $Asset.browser_download_url
        })
        continue
    }

    if ($PSCmdlet.ShouldProcess($DestFile, "Download $Name ($($Release.tag_name))")) {
        Write-Host ("Downloading {0} ({1}) -> {2}" -f $Name, $Release.tag_name, $Asset.name) -ForegroundColor Cyan
        try {
            Invoke-WebRequest -Uri $Asset.browser_download_url -OutFile $DestFile -Headers @{ 'User-Agent' = 'XboxDevModeToolkit/1.0' } -UseBasicParsing
            $Results.Add([PSCustomObject]@{
                Name        = $Name
                Category    = $Pkg.category
                Status      = 'Downloaded'
                Version     = $Release.tag_name
                File        = $Asset.name
                AppType     = $Pkg.recommendedAppType
                DownloadUrl = $Asset.browser_download_url
            })
        }
        catch {
            Write-Warning ("Failed to download {0}: {1}" -f $Name, $_.Exception.Message)
            $Results.Add([PSCustomObject]@{
                Name        = $Name
                Category    = $Pkg.category
                Status      = 'DownloadFailed'
                Version     = $Release.tag_name
                File        = ''
                AppType     = $Pkg.recommendedAppType
                DownloadUrl = $Fallback
            })
        }
    }
}

$Results
