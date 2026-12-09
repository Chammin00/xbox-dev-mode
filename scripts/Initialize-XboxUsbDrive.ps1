[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $false)]
    [ValidatePattern('^[A-Za-z]$')]
    [string]$DriveLetter,

    [Parameter(Mandatory = $false)]
    [string]$ConfigPath,

    [Parameter(Mandatory = $false)]
    [switch]$SyncStaging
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

if (-not (Test-Path -Path $ConfigPath)) {
    throw [System.IO.FileNotFoundException]::new("Configuration file not found: $ConfigPath")
}

$Config = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json

if (-not $DriveLetter) {
    if ($null -ne $Config.usb -and -not [string]::IsNullOrWhiteSpace($Config.usb.driveLetter)) {
        $DriveLetter = $Config.usb.driveLetter.TrimEnd(':', '\')
    }
    else {
        $RemovableVolumes = @(Get-Volume | Where-Object {
            $null -ne $_.DriveLetter -and $_.DriveLetter -ne 'C' -and ($_.DriveType -eq 'Removable' -or $_.DriveType -eq 'Fixed')
        })

        Write-Host 'Available non-system drives:' -ForegroundColor Cyan
        foreach ($Vol in $RemovableVolumes) {
            $SizeGb = [math]::Round($Vol.Size / 1GB, 2)
            Write-Host ("  [{0}:] {1} ({2}, {3} GB, {4})" -f $Vol.DriveLetter, $Vol.FileSystemLabel, $Vol.FileSystem, $SizeGb, $Vol.DriveType)
        }

        $Prompted = Read-Host 'Enter target external USB drive letter (e.g. E)'
        $DriveLetter = $Prompted.Trim().TrimEnd(':', '\')
    }
}

$DriveLetter = $DriveLetter.ToUpperInvariant()
if ($DriveLetter -eq 'C') {
    throw 'Refusing to modify system drive C:. Select an external USB drive instead.'
}

$Volume = Get-Volume -DriveLetter $DriveLetter -ErrorAction Stop
if ($Volume.FileSystem -ne 'NTFS') {
    throw ("Drive {0}: is formatted as {1}. Xbox Dev Mode requires NTFS for external storage permissions. Format {0}: as NTFS in Disk Management or Explorer first, then re-run this script." -f $DriveLetter, $Volume.FileSystem)
}

$RootPath = "{0}:\" -f $DriveLetter
$Folders = @($Config.usb.folders)
$CreatedFolders = New-Object System.Collections.Generic.List[string]

foreach ($RelFolder in $Folders) {
    $FullPath = Join-Path -Path $RootPath -ChildPath ($RelFolder -replace '/', '\')
    if (-not (Test-Path -Path $FullPath)) {
        if ($PSCmdlet.ShouldProcess($FullPath, 'Create directory')) {
            New-Item -Path $FullPath -ItemType Directory -Force | Out-Null
            $CreatedFolders.Add($FullPath)
        }
    }
}

if ($PSCmdlet.ShouldProcess($RootPath, 'Grant ALL APPLICATION PACKAGES (S-1-15-2-1) full read/write permissions')) {
    Write-Host ("Applying Xbox UWP permissions (ALL APPLICATION PACKAGES) to {0} ..." -f $RootPath) -ForegroundColor Cyan
    $IcaclsOutput = & icacls.exe $RootPath /grant '*S-1-15-2-1:(OI)(CI)F' /T /C /Q 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Warning ("icacls returned exit code {0}. Some system folders (e.g. System Volume Information) may be skipped, which is normal." -f $LASTEXITCODE)
    }
    if ($null -ne $IcaclsOutput) {
        $ErrorLines = @($IcaclsOutput | Where-Object { $_ -match 'Failed processing' })
        if ($ErrorLines.Count -gt 0) {
            Write-Verbose ($ErrorLines -join [Environment]::NewLine)
        }
    }
}

$SyncedFiles = 0
if ($SyncStaging) {
    $StagingRoot = Join-Path -Path $ProjectRoot -ChildPath 'usb-staging'
    if (Test-Path -Path $StagingRoot) {
        $StagingItems = @(Get-ChildItem -Path $StagingRoot -Recurse -File | Where-Object { $_.Name -ne 'README.txt' })
        foreach ($File in $StagingItems) {
            $RelPath = $File.FullName.Substring($StagingRoot.Length).TrimStart('\')
            $DestPath = Join-Path -Path $RootPath -ChildPath $RelPath
            $DestDir = Split-Path -Parent $DestPath
            if (-not (Test-Path -Path $DestDir)) {
                New-Item -Path $DestDir -ItemType Directory -Force | Out-Null
            }
            if ($PSCmdlet.ShouldProcess($DestPath, 'Copy staged file')) {
                Copy-Item -Path $File.FullName -Destination $DestPath -Force
                $SyncedFiles++
            }
        }
    }
}

[PSCustomObject]@{
    Drive          = $RootPath
    FileSystem     = $Volume.FileSystem
    FoldersCreated = $CreatedFolders.Count
    TotalFolders   = $Folders.Count
    PermissionsSet = 'ALL APPLICATION PACKAGES (S-1-15-2-1) Full Control'
    FilesSynced    = $SyncedFiles
    Status         = 'Ready'
}
