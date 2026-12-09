[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $ScriptDir) {
    $ScriptDir = $PSScriptRoot
}
Set-Location -Path $ScriptDir

$ConfigPath = Join-Path -Path $ScriptDir -ChildPath 'config.json'
$ScriptsDir = Join-Path -Path $ScriptDir -ChildPath 'scripts'

function Get-ToolkitConfig {
    return (Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json)
}

function Save-ToolkitConfig {
    param([PSCustomObject]$ConfigObject)
    $ConfigObject | ConvertTo-Json -Depth 10 | Set-Content -Path $ConfigPath -Encoding UTF8
}

function Show-ToolkitMenu {
    $Cfg = Get-ToolkitConfig
    $IpDisplay = if ([string]::IsNullOrWhiteSpace($Cfg.xbox.ipAddress)) { '(not set)' } else { $Cfg.xbox.ipAddress }
    $PortDisplay = if ($null -ne $Cfg.xbox.devicePortalPort) { $Cfg.xbox.devicePortalPort } else { 11443 }

    Write-Host ''
    Write-Host '================================================' -ForegroundColor Cyan
    Write-Host '           XBOX DEV MODE TOOLKIT                ' -ForegroundColor Cyan
    Write-Host '================================================' -ForegroundColor Cyan
    Write-Host ("  Target Xbox : https://{0}:{1}" -f $IpDisplay, $PortDisplay) -ForegroundColor Gray
    Write-Host ("  Workspace   : {0}" -f $ScriptDir) -ForegroundColor Gray
    Write-Host '------------------------------------------------' -ForegroundColor DarkGray
    Write-Host '  [1] Configure Xbox IP and Device Portal login'
    Write-Host '  [2] Test Xbox Device Portal connection'
    Write-Host '  [3] Prepare external NTFS USB drive (folders + permissions)'
    Write-Host '  [4] Download latest UWP packages from GitHub'
    Write-Host '  [5] Batch-deploy all packages to Xbox'
    Write-Host '  [6] Open Xbox Device Portal in browser'
    Write-Host '  [7] Open XB Dev Store catalog in browser'
    Write-Host '  [Q] Quit'
    Write-Host '------------------------------------------------' -ForegroundColor DarkGray
}

$Running = $true
while ($Running) {
    Show-ToolkitMenu
    $Choice = (Read-Host 'Select an option').Trim().ToUpperInvariant()

    try {
        switch ($Choice) {
            '1' {
                $Cfg = Get-ToolkitConfig
                $NewIp = (Read-Host ("Xbox IP address [{0}]" -f $Cfg.xbox.ipAddress)).Trim()
                if (-not [string]::IsNullOrWhiteSpace($NewIp)) {
                    $Cfg.xbox.ipAddress = $NewIp
                }
                $NewUser = (Read-Host ("Device Portal username (leave blank if none) [{0}]" -f $Cfg.xbox.username)).Trim()
                $Cfg.xbox.username = $NewUser
                if (-not [string]::IsNullOrWhiteSpace($NewUser)) {
                    $SecPass = Read-Host 'Device Portal password' -AsSecureString
                    $Bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecPass)
                    try {
                        $Cfg.xbox.password = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($Bstr)
                    }
                    finally {
                        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($Bstr)
                    }
                }
                else {
                    $Cfg.xbox.password = ''
                }
                Save-ToolkitConfig -ConfigObject $Cfg
                Write-Host 'Saved settings to config.json.' -ForegroundColor Green
            }
            '2' {
                $DeployScript = Join-Path -Path $ScriptsDir -ChildPath 'Deploy-XboxDevPackages.ps1'
                $Conn = & $DeployScript -TestConnection
                $Conn | Format-List
            }
            '3' {
                $UsbScript = Join-Path -Path $ScriptsDir -ChildPath 'Initialize-XboxUsbDrive.ps1'
                $SyncAns = (Read-Host 'Also copy files from usb-staging\ to the USB drive? (y/N)').Trim().ToUpperInvariant()
                if ($SyncAns -eq 'Y') {
                    $UsbRes = & $UsbScript -SyncStaging
                }
                else {
                    $UsbRes = & $UsbScript
                }
                $UsbRes | Format-List
            }
            '4' {
                $FetchScript = Join-Path -Path $ScriptsDir -ChildPath 'Get-XboxDevPackages.ps1'
                $FetchRes = & $FetchScript
                $FetchRes | Format-Table Name, Category, Status, Version, File -AutoSize
                $Manual = @($FetchRes | Where-Object { $_.Status -ne 'Downloaded' -and $_.Status -ne 'AlreadyDownloaded' })
                if ($Manual.Count -gt 0) {
                    Write-Host 'Manual / catalog downloads (drop into packages\ folder):' -ForegroundColor Yellow
                    foreach ($Item in $Manual) {
                        Write-Host ("  - {0}: {1}" -f $Item.Name, $Item.DownloadUrl)
                    }
                }
            }
            '5' {
                $DeployScript = Join-Path -Path $ScriptsDir -ChildPath 'Deploy-XboxDevPackages.ps1'
                $DepRes = & $DeployScript
                if ($null -ne $DepRes) {
                    $DepRes | Format-Table Package, Status, Details -AutoSize
                }
            }
            '6' {
                $Cfg = Get-ToolkitConfig
                $Url = "https://{0}:{1}" -f $Cfg.xbox.ipAddress, $Cfg.xbox.devicePortalPort
                Start-Process $Url
            }
            '7' {
                $Cfg = Get-ToolkitConfig
                Start-Process $Cfg.catalogUrl
            }
            'Q' {
                $Running = $false
            }
            default {
                Write-Warning 'Invalid option. Choose 1-7 or Q.'
            }
        }
    }
    catch {
        Write-Host ("Error: {0}" -f $_.Exception.Message) -ForegroundColor Red
    }
}
