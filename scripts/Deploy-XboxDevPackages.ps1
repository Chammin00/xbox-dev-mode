[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $false)]
    [string]$XboxIp,

    [Parameter(Mandatory = $false)]
    [int]$Port,

    [Parameter(Mandatory = $false)]
    [string]$Username,

    [Parameter(Mandatory = $false)]
    [string]$Password,

    [Parameter(Mandatory = $false)]
    [string]$PackagesDirectory,

    [Parameter(Mandatory = $false)]
    [string]$ConfigPath,

    [Parameter(Mandatory = $false)]
    [switch]$TestConnection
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
if (-not $PackagesDirectory) {
    $PackagesDirectory = Join-Path -Path $ProjectRoot -ChildPath 'packages'
}

if (-not (Test-Path -Path $ConfigPath)) {
    throw [System.IO.FileNotFoundException]::new("Configuration file not found: $ConfigPath")
}

$Config = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json

if (-not $XboxIp) {
    $XboxIp = $Config.xbox.ipAddress
}
if (-not $Port) {
    $Port = if ($null -ne $Config.xbox.devicePortalPort) { [int]$Config.xbox.devicePortalPort } else { 11443 }
}
if (-not $Username -and $null -ne $Config.xbox.username) {
    $Username = $Config.xbox.username
}
if (-not $Password -and $null -ne $Config.xbox.password) {
    $Password = $Config.xbox.password
}

if ([string]::IsNullOrWhiteSpace($XboxIp)) {
    $XboxIp = (Read-Host 'Enter your Xbox Dev Mode IP address (shown on Dev Home)').Trim()
}

$BaseUrl = "https://{0}:{1}" -f $XboxIp, $Port

Add-Type -AssemblyName System.Net.Http

function New-XboxHttpClient {
    param(
        [string]$User,
        [string]$Pass
    )

    $Handler = New-Object System.Net.Http.HttpClientHandler
    if ($PSVersionTable.PSVersion.Major -ge 6) {
        $Handler.ServerCertificateCustomValidationCallback = [System.Net.Http.HttpClientHandler]::DangerousAcceptAnyServerCertificateValidator
    }
    else {
        [System.Net.ServicePointManager]::ServerCertificateValidationCallback = { $true }
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
    }

    $Client = New-Object System.Net.Http.HttpClient($Handler)
    $Client.Timeout = [TimeSpan]::FromMinutes(15)

    if (-not [string]::IsNullOrWhiteSpace($User)) {
        $RawCred = "{0}:{1}" -f $User, $Pass
        $EncodedCred = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes($RawCred))
        $Client.DefaultRequestHeaders.Authorization = New-Object System.Net.Http.Headers.AuthenticationHeaderValue('Basic', $EncodedCred)
    }

    return $Client
}

$HttpClient = New-XboxHttpClient -User $Username -Pass $Password

try {
    if ($TestConnection) {
        Write-Host ("Testing Xbox Device Portal at {0} ..." -f $BaseUrl) -ForegroundColor Cyan
        $OsResp = $HttpClient.GetAsync("$BaseUrl/api/os/info").GetAwaiter().GetResult()
        if (-not $OsResp.IsSuccessStatusCode) {
            throw ("Xbox Device Portal returned HTTP {0} ({1}). Check IP, credentials, and ensure Remote Access is enabled in Dev Home." -f [int]$OsResp.StatusCode, $OsResp.ReasonPhrase)
        }
        $OsInfo = $OsResp.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json

        $PkgResp = $HttpClient.GetAsync("$BaseUrl/api/app/packagemanager/packages").GetAwaiter().GetResult()
        $InstalledCount = 0
        if ($PkgResp.IsSuccessStatusCode) {
            $PkgJson = $PkgResp.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
            if ($null -ne $PkgJson.InstalledPackages) {
                $InstalledCount = @($PkgJson.InstalledPackages).Count
            }
        }

        return [PSCustomObject]@{
            PortalUrl         = $BaseUrl
            ComputerName      = $OsInfo.ComputerName
            OsVersion         = $OsInfo.OsVersion
            InstalledPackages = $InstalledCount
            Status            = 'Connected'
        }
    }

    if (-not (Test-Path -Path $PackagesDirectory)) {
        throw [System.IO.DirectoryNotFoundException]::new("Packages directory not found: $PackagesDirectory")
    }

    $PackageFiles = @(Get-ChildItem -Path $PackagesDirectory -File | Where-Object {
        $_.Extension -in @('.msix', '.msixbundle', '.appx', '.appxbundle')
    })

    if ($PackageFiles.Count -eq 0) {
        Write-Warning ("No .msix/.msixbundle/.appx/.appxbundle files found in {0}. Run scripts\Get-XboxDevPackages.ps1 or place package files there first." -f $PackagesDirectory)
        return
    }

    $DepDir = Join-Path -Path $PackagesDirectory -ChildPath 'dependencies'
    $DepFiles = @()
    if (Test-Path -Path $DepDir) {
        $DepFiles = @(Get-ChildItem -Path $DepDir -File | Where-Object {
            $_.Extension -in @('.msix', '.msixbundle', '.appx', '.appxbundle')
        })
    }

    $Results = New-Object System.Collections.Generic.List[PSCustomObject]

    foreach ($PkgFile in $PackageFiles) {
        if (-not $PSCmdlet.ShouldProcess($PkgFile.Name, "Deploy package to $BaseUrl")) {
            continue
        }

        Write-Host ("Uploading {0} to {1} ..." -f $PkgFile.Name, $BaseUrl) -ForegroundColor Cyan

        $Multipart = New-Object System.Net.Http.MultipartFormDataContent
        $Streams = New-Object System.Collections.Generic.List[System.IO.FileStream]

        try {
            $MainStream = [System.IO.File]::OpenRead($PkgFile.FullName)
            $Streams.Add($MainStream)
            $MainContent = New-Object System.Net.Http.StreamContent($MainStream)
            $Multipart.Add($MainContent, $PkgFile.Name, $PkgFile.Name)

            foreach ($Dep in $DepFiles) {
                $DepStream = [System.IO.File]::OpenRead($Dep.FullName)
                $Streams.Add($DepStream)
                $DepContent = New-Object System.Net.Http.StreamContent($DepStream)
                $Multipart.Add($DepContent, $Dep.Name, $Dep.Name)
            }

            $EncodedName = [System.Uri]::EscapeDataString($PkgFile.Name)
            $UploadUrl = "{0}/api/app/packagemanager/package?package={1}" -f $BaseUrl, $EncodedName
            $Resp = $HttpClient.PostAsync($UploadUrl, $Multipart).GetAwaiter().GetResult()

            if (-not $Resp.IsSuccessStatusCode) {
                $ErrBody = $Resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
                $Results.Add([PSCustomObject]@{
                    Package = $PkgFile.Name
                    Status  = "UploadFailed (HTTP $([int]$Resp.StatusCode))"
                    Details = $ErrBody
                })
                continue
            }

            # Poll installation state until finished
            $InstallStatus = 'Installed'
            $Details = 'Completed'
            $MaxChecks = 120
            for ($i = 0; $i -lt $MaxChecks; $i++) {
                Start-Sleep -Seconds 2
                $StateResp = $HttpClient.GetAsync("$BaseUrl/api/app/packagemanager/state").GetAwaiter().GetResult()
                if ($StateResp.StatusCode -eq [System.Net.HttpStatusCode]::OK) {
                    $StateBody = $StateResp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
                    if (-not [string]::IsNullOrWhiteSpace($StateBody)) {
                        $StateObj = $StateBody | ConvertFrom-Json
                        if ($null -ne $StateObj.Code -and $StateObj.Code -ne 0) {
                            $InstallStatus = 'InstallFailed'
                            $Details = $StateObj.Reason
                        }
                        elseif ($null -ne $StateObj.Reason) {
                            $Details = $StateObj.Reason
                        }
                    }
                    break
                }
                elseif ($StateResp.StatusCode -ne [System.Net.HttpStatusCode]::NoContent) {
                    $InstallStatus = "StateCheckHTTP$([int]$StateResp.StatusCode)"
                    $Details = $StateResp.ReasonPhrase
                    break
                }
            }

            $Results.Add([PSCustomObject]@{
                Package = $PkgFile.Name
                Status  = $InstallStatus
                Details = $Details
            })
        }
        finally {
            foreach ($S in $Streams) {
                $S.Dispose()
            }
            $Multipart.Dispose()
        }
    }

    $Results
}
finally {
    if ($null -ne $HttpClient) {
        $HttpClient.Dispose()
    }
}
