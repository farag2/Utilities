<#
.SYNOPSIS
    Checks a bare metal Hyper-V host and sets up GPU-P (GPU partitioning) for a VM
    in which Claude Code tests a WinUI 3 + .NET 11 app with Mica and Acrylic.

.DESCRIPTION
    Without -ConfigureGpu the script only checks the host and, if -VMName is given, the VM. It changes nothing.
    With -ConfigureGpu, if the checks GPU-P depends on have passed, it copies the host's graphics driver
    to the guest OS, prepares the VM for GPU-P and adds a GPU partition. Low RAM and network problems
    do not stop the setup.

    Run the setup in Windows PowerShell 5.1 (powershell.exe) as administrator with the VM turned off.
    -WhatIf shows what would be done without changing anything; -Confirm asks for confirmation
    before each step.
    Run the script with -ConfigureGpu again after every graphics driver update on the host.

    Exit codes without -ConfigureGpu: 0 - no failed checks (there may be warnings); 1 - some checks failed.
    Exit codes with -ConfigureGpu:    0 - setup completed; 1 - setup not started because of failed checks;
                                      2 - error during setup.
    In both modes 3 means an unexpected error: the checks were not completed.

.EXAMPLE
    .\Setup-WinUI3TestHost.ps1
    Checks the host only.

.EXAMPLE
    .\Setup-WinUI3TestHost.ps1 -VMName Win11-WinUI3-Test -ConfigureGpu -WhatIf
    Checks the host and the VM and shows the setup steps without changing anything.

.EXAMPLE
    .\Setup-WinUI3TestHost.ps1 -VMName Win11-WinUI3-Test -ConfigureGpu
    Runs the checks and sets up GPU-P.

.EXAMPLE
    .\Setup-WinUI3TestHost.ps1 -Json
    Outputs the check results (and the setup steps with -ConfigureGpu) as UTF-8 JSON, handy for Claude Code and CI.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    # Name of the test VM (Generation 2, Windows 11).
    [string]$VMName,

    # Set up GPU-P for the VM once the checks have passed.
    [switch]$ConfigureGpu,

    # Part of the graphics card name if the host has several (for example "Radeon" or "RTX").
    [string]$GpuName,

    # Minimum free space on the volume that holds the VM disks.
    [int]$MinFreeDiskGB = 120,

    # Size of the high MMIO window for the VM (usually at least the amount of video memory).
    [int]$HighMmioGB = 32,

    # Output the results as JSON instead of colored text.
    [switch]$Json
)

$ErrorActionPreference = 'Stop'

# -WhatIf is handled here: otherwise it also applies to module autoloading (dozens of "What if: Set Alias" lines).
$dryRun = [bool]$WhatIfPreference
$WhatIfPreference = $false
# Same for -Confirm: ask once per step in Confirm-Step, not for every command inside a step.
$ConfirmPreference = 'None'

$results = New-Object System.Collections.Generic.List[object]

# Without this, Cyrillic text in redirected JSON output turns into "?????" (OEM code pages such as 437).
$previousEncoding = $null
if ($Json) {
    try {
        $previousEncoding = [Console]::OutputEncoding
        [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
    } catch { Write-Verbose "Could not switch the output to UTF-8: $($_.Exception.Message)" }
}

function Add-Result {
    param(
        [string]$Area,
        [ValidateSet('OK', 'INFO', 'WARN', 'FAIL')][string]$Status,
        [string]$Message,
        # This failed check does not prevent GPU-P setup.
        [switch]$NonBlocking
    )
    $results.Add([pscustomobject]@{
        Area     = $Area
        Status   = $Status
        Message  = $Message
        Blocking = ($Status -eq 'FAIL' -and -not $NonBlocking)
    })
    if (-not $Json) {
        $color = @{ OK = 'Green'; INFO = 'Cyan'; WARN = 'Yellow'; FAIL = 'Red' }[$Status]
        Write-Host ('[{0,-4}] {1}: {2}' -f $Status, $Area, $Message) -ForegroundColor $color
    }
}

function Confirm-Step([string]$Target, [string]$Action) {
    if ($dryRun) {
        Add-Result 'Dry run' 'INFO' "$Action -> $Target"
        return $false
    }
    if ($PSCmdlet.ShouldProcess($Target, $Action)) { return $true }
    Add-Result 'Setup' 'WARN' "Step skipped: $Action"
    return $false
}

# The only way out of the script: JSON is printed whatever the outcome, errors included.
function Exit-Script([int]$Code) {
    if ($Json) {
        ConvertTo-Json -InputObject $results.ToArray() -Depth 3
        if ($previousEncoding) {
            try { [Console]::OutputEncoding = $previousEncoding } catch { Write-Verbose $_.Exception.Message }
        }
    }
    exit $Code
}

trap {
    Add-Result 'Script' 'FAIL' "Unexpected error (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)"
    Exit-Script 3
}

function Write-Section([string]$Title) {
    if (-not $Json) { Write-Host "`n== $Title ==" -ForegroundColor Cyan }
}

# Hyper-V returns the GPU name in one of these formats:
#   \\?\PCI#VEN_1002&DEV_15BF...#4&1b34...#{guid}
#   PCI\VEN_1002&DEV_15BF...\4&1b34...\{guid}\GPUPARAV
# Convert both to PNPDeviceID: PCI\VEN_1002&DEV_15BF...\4&1b34...
function ConvertTo-PnpDeviceId([string]$InstancePath) {
    $id = $InstancePath -replace '^\\\\\?\\', ''
    $id = $id -replace '[#\\]\{[0-9a-fA-F\-]+\}(\\.*)?$', ''
    return ($id -replace '#', '\')
}

function Test-HttpsEndpoint([string]$Url) {
    # Any HTTP response from the site (even 403/404) means that DNS, TCP, TLS and the proxy work.
    # The exception is 407: it comes from the proxy itself, so the request never reached the site.
    try {
        $null = Invoke-WebRequest -Uri $Url -Method Head -UseBasicParsing -TimeoutSec 15
        return $true
    } catch {
        Write-Verbose "$Url : $($_.Exception.Message)"
        $property = $_.Exception.PSObject.Properties['Response']
        if (-not $property -or -not $property.Value) { return $false }
        return ([int]$property.Value.StatusCode -ne 407)
    }
}

# A volume locked by BitLocker shows up as a partition, but its files are not visible.
function Test-BitLockerLocked([string]$Drive) {
    try {
        $volume = Get-CimInstance -Namespace root\cimv2\Security\MicrosoftVolumeEncryption `
            -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$Drive'"
        if (-not $volume) { return $false }
        return ((Invoke-CimMethod -InputObject $volume -MethodName GetLockStatus).LockStatus -eq 1)
    } catch {
        Write-Verbose "Could not read the BitLocker state of ${Drive}: $($_.Exception.Message)"
        return $false
    }
}

if ($ConfigureGpu -and -not $VMName) {
    throw '-ConfigureGpu requires -VMName.'
}

# ---------------------------------------------------------------------------
Write-Section 'Permissions and environment'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).
    IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($isAdmin) {
    Add-Result 'Permissions' 'OK' 'Running as administrator'
} elseif ($ConfigureGpu) {
    Add-Result 'Permissions' 'FAIL' '-ConfigureGpu must be run as administrator'
} else {
    Add-Result 'Permissions' 'WARN' 'Without administrator rights, the Hyper-V and GPU-P checks may be incomplete'
}

if ($ConfigureGpu -and $PSVersionTable.PSEdition -ne 'Desktop') {
    Add-Result 'PowerShell' 'FAIL' "-ConfigureGpu requires Windows PowerShell 5.1 (powershell.exe), current: $($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion)"
}

# ---------------------------------------------------------------------------
Write-Section 'Operating system'

$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$build = [int]$os.BuildNumber
$isServer = $os.ProductType -ne 1
$homeSkus = 98, 99, 100, 101   # Windows Home (N, Country Specific, Single Language, regular)

if ($homeSkus -contains [int]$os.OperatingSystemSKU) {
    Add-Result 'OS' 'FAIL' "$($os.Caption): the Home edition does not include Hyper-V"
} elseif ($isServer) {
    if ($build -ge 26100) {
        Add-Result 'OS' 'OK' "$($os.Caption) (build $build): GPU-P is officially supported (with certified server GPUs)"
    } else {
        Add-Result 'OS' 'WARN' "$($os.Caption) (build $build): GPU-P in Hyper-V is officially supported starting with Windows Server 2025; DDA is more reliable here"
    }
} elseif ($build -ge 22000) {
    Add-Result 'OS' 'OK' "$($os.Caption) (build $build): GPU-P works but is not officially documented for client Windows"
} else {
    Add-Result 'OS' 'WARN' "$($os.Caption) (build $build): Windows 11 is recommended on the host"
}

# ---------------------------------------------------------------------------
Write-Section 'Processor and virtualization'

$cpus = @(Get-CimInstance Win32_Processor)
$threads = [int]$cs.NumberOfLogicalProcessors
Add-Result 'CPU' $(if ($threads -ge 8) { 'OK' } else { 'WARN' }) `
    ("{0} x {1}, threads: {2}{3}" -f $cpus.Count, $cpus[0].Name.Trim(), $threads,
        $(if ($threads -lt 8) { ' (8 or more recommended for the host plus a VM running .NET builds and Claude Code)' } else { '' }))

if ($cs.HypervisorPresent) {
    # While the hypervisor is running, VirtualizationFirmwareEnabled/SLAT from Win32_Processor are unreliable.
    Add-Result 'Virtualization' 'OK' 'The hypervisor is already running'
} else {
    $fwOff  = @($cpus | Where-Object { -not $_.VirtualizationFirmwareEnabled })
    $noSlat = @($cpus | Where-Object { -not $_.SecondLevelAddressTranslationExtensions })
    if ($fwOff.Count) {
        Add-Result 'Virtualization' 'FAIL' 'Hardware virtualization (Intel VT-x / AMD-V) is disabled in BIOS/UEFI'
    } elseif ($noSlat.Count) {
        Add-Result 'Virtualization' 'FAIL' 'The processor does not support SLAT (EPT/RVI)'
    } else {
        Add-Result 'Virtualization' 'OK' 'VT-x/AMD-V and SLAT are available, the hypervisor is not running yet'
    }
}

# ---------------------------------------------------------------------------
Write-Section 'Hyper-V'

$hvModule = [bool](Get-Module -ListAvailable -Name Hyper-V)
$hvState = $null
try {
    if ($isServer) {
        $hvState = if ((Get-WindowsFeature -Name Hyper-V).Installed) { 'Enabled' } else { 'Disabled' }
    } else {
        $hvState = [string](Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V).State
    }
} catch { Write-Verbose "Could not read the Hyper-V role state: $($_.Exception.Message)" }

if ($hvState -eq 'EnablePending') {
    Add-Result 'Hyper-V' 'FAIL' 'The role is enabled, but a restart is required'
} elseif ($hvState -and $hvState -ne 'Enabled') {
    $cmd = if ($isServer) { 'Install-WindowsFeature Hyper-V -IncludeManagementTools -Restart' }
           else { 'Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All' }
    Add-Result 'Hyper-V' 'FAIL' "The role is not enabled ($hvState). Enable it: $cmd"
} elseif (-not $hvModule) {
    Add-Result 'Hyper-V' 'FAIL' 'The Hyper-V PowerShell module is missing (feature Microsoft-Hyper-V-Management-PowerShell)'
} elseif (-not $hvState) {
    Add-Result 'Hyper-V' 'WARN' 'The Hyper-V module is present, but the role state could not be read (administrator rights required)'
} else {
    Add-Result 'Hyper-V' 'OK' 'The role is enabled, the PowerShell module is installed'
}

# ---------------------------------------------------------------------------
Write-Section 'Memory'

# Installed amount: TotalPhysicalMemory excludes the memory reserved for integrated graphics.
$ramGB = [math]::Round((Get-CimInstance Win32_PhysicalMemory | Measure-Object -Property Capacity -Sum).Sum / 1GB)
$freeGB = [math]::Round($os.FreePhysicalMemory * 1KB / 1GB, 1)
$ramStatus = if ($ramGB -lt 16) { 'FAIL' } elseif ($ramGB -lt 32) { 'WARN' } else { 'OK' }
Add-Result 'RAM' $ramStatus -NonBlocking "Total $ramGB GB, free $freeGB GB (32 GB or more recommended; with GPU-P, VM memory must be static)"

# ---------------------------------------------------------------------------
Write-Section 'Graphics card and GPU-P (needed for Mica and Acrylic)'

$videos = @(Get-CimInstance Win32_VideoController)
Add-Result 'Display adapters' 'OK' (($videos | ForEach-Object { "$($_.Name) [$($_.DriverVersion)]" }) -join '; ')

$pGpus = @()
$selectedGpu = $null
$gpuError = $null
if ($hvModule) {
    try {
        if (Get-Command Get-VMHostPartitionableGpu -ErrorAction SilentlyContinue) {
            $pGpus = @(Get-VMHostPartitionableGpu)
        } else {
            $pGpus = @(Get-VMPartitionableGpu)
        }
    } catch { $gpuError = $_.Exception.Message }
}

$pGpuInfo = foreach ($g in $pGpus) {
    $pnpId = ConvertTo-PnpDeviceId $g.Name
    $video = $videos | Where-Object { $_.PNPDeviceID -eq $pnpId } | Select-Object -First 1
    [pscustomobject]@{
        Gpu          = $g
        PnpDeviceId  = $pnpId
        IsDisplay    = [bool]$video   # not a graphics card: for example an NPU, which can also appear in this list
        FriendlyName = $(if ($video) { $video.Name } else { "not a display adapter: $pnpId" })
    }
}
$pGpuInfo = @($pGpuInfo)

if ($pGpuInfo.Count) {
    $matchingGpus = @($pGpuInfo | Where-Object { $_.IsDisplay -and (-not $GpuName -or $_.FriendlyName -like "*$GpuName*") })
    $selectedGpu = $matchingGpus | Select-Object -First 1
    $names = ($pGpuInfo | ForEach-Object { $_.FriendlyName }) -join '; '
    if ($selectedGpu) {
        Add-Result 'GPU-P' 'OK' "Support partitioning: $names. Will be used: $($selectedGpu.FriendlyName)"
        if ($matchingGpus.Count -gt 1) {
            Add-Result 'GPU-P' 'WARN' "Matching graphics cards: $($matchingGpus.Count), using the first one. To choose another, specify -GpuName more precisely"
        }
    } else {
        Add-Result 'GPU-P' 'FAIL' "No suitable graphics card$(if ($GpuName) { " with a name containing '$GpuName'" }). Found: $names"
    }
} elseif ($gpuError) {
    Add-Result 'GPU-P' $(if ($ConfigureGpu) { 'FAIL' } else { 'WARN' }) "Could not query GPU-P: $gpuError"
} elseif (-not $hvModule) {
    Add-Result 'GPU-P' 'WARN' 'Not checked: the Hyper-V module is missing'
} elseif (-not $isAdmin) {
    Add-Result 'GPU-P' 'WARN' 'The list is empty; without administrator rights it can be empty even if there are such GPUs. Run again as administrator'
} else {
    Add-Result 'GPU-P' 'FAIL' 'No GPU supports partitioning. Without a GPU in the VM, Mica and Acrylic may not appear or may be rendered in software (WARP). Update the GPU driver or use DDA (Windows Server only)'
}

# ---------------------------------------------------------------------------
Write-Section 'VM storage'

$vhdDir = $null
if ($hvModule) {
    try { $vhdDir = (Get-VMHost).VirtualHardDiskPath }
    catch { Write-Verbose "Could not read the VM disk folder: $($_.Exception.Message)" }
}
if (-not $vhdDir) { $vhdDir = "$env:SystemDrive\" }
try {
    $driveInfo = New-Object System.IO.DriveInfo ([System.IO.Path]::GetPathRoot($vhdDir))
    $freeDiskGB = [math]::Round($driveInfo.AvailableFreeSpace / 1GB)
    $diskStatus = if ($freeDiskGB -ge $MinFreeDiskGB) { 'OK' } else { 'WARN' }
    Add-Result 'Disk' $diskStatus "VM disk folder: $vhdDir, free $freeDiskGB GB (at least $MinFreeDiskGB GB needed: Windows 11, .NET 11 SDK, NuGet cache)"
} catch {
    Add-Result 'Disk' 'WARN' "Could not check free space for $vhdDir : $($_.Exception.Message)"
}

# ---------------------------------------------------------------------------
Write-Section 'Network (from the host; run the same checks inside the VM)'

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    if ([Net.WebRequest]::DefaultWebProxy) {
        [Net.WebRequest]::DefaultWebProxy.Credentials = [Net.CredentialCache]::DefaultNetworkCredentials
    }
} catch { Write-Verbose "Could not configure TLS 1.2 or the proxy: $($_.Exception.Message)" }

$endpoints = [ordered]@{
    'Anthropic API (Claude Code)' = 'https://api.anthropic.com'
    'Claude sign-in'              = 'https://claude.ai'
    'NuGet (Windows App SDK)'     = 'https://api.nuget.org/v3/index.json'
    '.NET SDK downloads'          = 'https://builds.dotnet.microsoft.com'
    'GitHub'                      = 'https://github.com'
}
foreach ($name in $endpoints.Keys) {
    $url = $endpoints[$name]
    if (Test-HttpsEndpoint $url) {
        Add-Result 'Network' 'OK' "$name ($url) is reachable"
    } else {
        Add-Result 'Network' 'FAIL' -NonBlocking "$name ($url) is not reachable: check DNS, firewall and proxy"
    }
}

# ---------------------------------------------------------------------------
$vm = $null
$vhdPaths = @()
if ($VMName) {
    Write-Section "VM '$VMName'"
    if (-not $hvModule) {
        Add-Result 'VM' 'FAIL' 'Cannot check the VM: the Hyper-V module is missing'
    } else {
        try { $vm = Get-VM -Name $VMName } catch { Add-Result 'VM' 'FAIL' "VM not found: $($_.Exception.Message)" }
    }

    if ($vm) {
        if ($vm.Generation -ne 2) {
            Add-Result 'VM' 'FAIL' "Generation $($vm.Generation): GPU-P requires a generation 2 VM"
        } else {
            Add-Result 'VM' 'OK' "Generation 2, state: $($vm.State)"
        }

        if ($ConfigureGpu -and $vm.State -ne 'Off') {
            if ($dryRun) {
                Add-Result 'VM' 'WARN' "The VM must be turned off for setup (current state: $($vm.State)); continuing without changes because of -WhatIf"
            } else {
                Add-Result 'VM' 'FAIL' "The VM must be turned off for setup (current state: $($vm.State))"
            }
        }

        # Guest OS version (only available for a running VM with integration services)
        try {
            $kvp = Get-CimInstance -Namespace root\virtualization\v2 -ClassName Msvm_KvpExchangeComponent |
                   Where-Object { $_.SystemName -eq $vm.Id.Guid }
            $guestInfo = @{}
            foreach ($item in @($kvp.GuestIntrinsicExchangeItems)) {
                $doc = [xml]$item
                $n = $doc.SelectSingleNode("/INSTANCE/PROPERTY[@NAME='Name']/VALUE")
                $d = $doc.SelectSingleNode("/INSTANCE/PROPERTY[@NAME='Data']/VALUE")
                if ($n -and $d) { $guestInfo[$n.InnerText] = $d.InnerText }
            }
            # OSBuildNumber and OSName are unreliable here (Windows 11 calls itself "Windows 10"), so use OSVersion.
            if ($guestInfo['OSVersion']) {
                $guestBuild = [int](($guestInfo['OSVersion'] -split '\.')[2])
                $guestName = if ($guestBuild -ge 22000) { 'Windows 11' } else { 'Windows 10' }
                $guestStatus = if ($guestBuild -lt 22000) { 'WARN' } else { 'OK' }
                Add-Result 'Guest OS' $guestStatus "$guestName, build $guestBuild (host: $build)$(if ($guestBuild -lt 22000) { '; Mica requires Windows 11' })"
            }
        } catch { Write-Verbose "Could not read the guest OS version: $($_.Exception.Message)" }

        $snapshots = @(Get-VMSnapshot -VMName $VMName)
        if ($snapshots.Count) {
            Add-Result 'Checkpoints' $(if ($ConfigureGpu) { 'FAIL' } else { 'WARN' }) `
                "Found: $($snapshots.Count). Checkpoints are not supported with GPU-P: delete them and wait for the disks to merge"
        } else {
            Add-Result 'Checkpoints' 'OK' 'None'
        }

        if ((Get-VMMemory -VMName $VMName).DynamicMemoryEnabled) {
            Add-Result 'VM memory' 'WARN' 'Dynamic memory is enabled; GPU-P setup will disable it'
        } else {
            Add-Result 'VM memory' 'OK' "Static, $([math]::Round($vm.MemoryStartup / 1GB)) GB"
        }

        if (@(Get-VMGpuPartitionAdapter -VMName $VMName).Count) {
            Add-Result 'GPU in VM' 'OK' 'A GPU partition is already added (-ConfigureGpu will recreate it and copy the driver again)'
        } else {
            Add-Result 'GPU in VM' 'WARN' 'No GPU partition added'
        }

        $nics = @(Get-VMNetworkAdapter -VMName $VMName | Where-Object { $_.SwitchName })
        if ($nics.Count) {
            Add-Result 'VM network' 'OK' "Connected to switch: $(($nics.SwitchName | Select-Object -Unique) -join ', ')"
        } else {
            Add-Result 'VM network' 'FAIL' -NonBlocking 'The VM is not connected to a virtual switch: Claude Code inside the VM will have no network access'
        }

        # Skip physical disks passed through to the VM: Mount-VHD cannot mount them
        $vhdPaths = @(Get-VMHardDiskDrive -VMName $VMName | Where-Object { $_.Path -match '\.a?vhdx?$' } |
                      ForEach-Object { $_.Path })
        if (-not $vhdPaths.Count) {
            Add-Result 'VM disk' 'FAIL' 'The VM has no virtual disk (VHD/VHDX)'
        }
    }
}

# ---------------------------------------------------------------------------
$fails = @($results | Where-Object { $_.Status -eq 'FAIL' })
$warns = @($results | Where-Object { $_.Status -eq 'WARN' })
$blockers = @($results | Where-Object { $_.Blocking })

if (-not $Json) {
    Write-Host ("`nSummary: OK {0}, WARN {1}, FAIL {2}" -f @($results | Where-Object { $_.Status -eq 'OK' }).Count, $warns.Count, $fails.Count) `
        -ForegroundColor $(if ($fails.Count) { 'Red' } elseif ($warns.Count) { 'Yellow' } else { 'Green' })
}

if (-not $ConfigureGpu) {
    Exit-Script $(if ($fails.Count) { 1 } else { 0 })
}

if ($blockers.Count) {
    Add-Result 'Setup' 'FAIL' "GPU-P was not set up. Fix these first: $(($blockers.Area | Select-Object -Unique) -join ', ')"
    Exit-Script 1
}

# ===========================================================================
# GPU-P setup
# Driver first, then VM settings and the GPU partition: if copying fails, the VM keeps its previous configuration.
# ===========================================================================
Write-Section "GPU-P setup for '$VMName' ($($selectedGpu.FriendlyName))"

$exitCode = 0
try {
    # 1. Host graphics driver files
    $driver = Get-WmiObject Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'" |
              Where-Object { $_.DeviceID -eq $selectedGpu.PnpDeviceId } | Select-Object -First 1
    if (-not $driver) { throw "Driver not found for $($selectedGpu.PnpDeviceId)" }

    $escapedId = $driver.DeviceID.Replace('\', '\\')
    $driverFiles = @(Get-WmiObject Win32_PnPSignedDriverCIMDataFile |
                     Where-Object { $_.Antecedent -like "*`"$escapedId`"*" } |
                     ForEach-Object { ([wmi]$_.Dependent).Name } | Sort-Object -Unique)
    if (-not $driverFiles.Count) { throw "Driver files not found for $($driver.InfName)" }

    # Take the driver folder from DISM: after a driver update without a reboot, WMI still
    # lists the files of the old version (verified on Adrenalin 25.x -> 26.11.2).
    $infFile = (Get-WindowsDriver -Online -Driver $driver.InfName | Select-Object -First 1).OriginalFileName
    if (-not $infFile -or -not (Test-Path $infFile)) { throw "Driver folder for $($driver.InfName) not found in DriverStore" }
    $repoFolder = Split-Path $infFile
    $repoName = Split-Path $repoFolder -Leaf

    $wmiFolders = @($driverFiles | ForEach-Object {
        if ($_ -match '\\DriverStore\\FileRepository\\([^\\]+)\\') { $Matches[1] } } | Sort-Object -Unique)
    if ($wmiFolders -notcontains $repoName) {
        Add-Result 'Driver' 'WARN' "WMI returns files of an old driver version ($($wmiFolders -join ', ')); System32/SysWOW64 files are taken from the host using the names in that list"
    }

    # Files outside DriverStore are copied from the host in their current version
    $otherFiles = @($driverFiles | Where-Object {
        $_ -notmatch '\\DriverStore\\FileRepository\\' -and $_ -notmatch '^[a-z]:\\windows\\inf\\' })

    Add-Result 'Driver' 'INFO' "$($driver.InfName) $($driver.DriverVersion): folder $repoName, other files: $($otherFiles.Count)"

    # 2. Copy the driver to the VM disk
    if (Confirm-Step ($vhdPaths -join '; ') 'Mount the VM disk and copy the host graphics driver') {
        $mountedPath = $null
        $dismountFailed = $false
        try {
            # There may be several disks: find the one with Windows
            $guest = $null
            $lockedPaths = @()
            foreach ($path in $vhdPaths) {
                $vhd = Mount-VHD -Path $path -PassThru
                $mountedPath = $path   # right after Mount-VHD: the disk gets dismounted even if the next command fails
                $diskNumber = ($vhd | Get-Disk).Number

                $parts = @(Get-Partition -DiskNumber $diskNumber -ErrorAction SilentlyContinue |
                           Where-Object { $_.Type -eq 'Basic' } | Sort-Object Size -Descending)
                foreach ($part in $parts) {
                    if (-not $part.DriveLetter) {
                        $part | Add-PartitionAccessPath -AssignDriveLetter
                        $part = Get-Partition -DiskNumber $diskNumber -PartitionNumber $part.PartitionNumber
                    }
                    $root = "$($part.DriveLetter):"
                    if ([System.IO.Directory]::Exists("$root\Windows\System32")) { $guest = $root; break }
                    if (Test-BitLockerLocked $root) { $lockedPaths += $path }
                }
                if ($guest) { break }

                Dismount-VHD -Path $path
                $mountedPath = $null
            }

            if (-not $guest) {
                if ($lockedPaths.Count) {
                    throw ("The VM disk is encrypted with BitLocker and locked: $(($lockedPaths | Select-Object -Unique) -join '; '). " +
                           'In the VM, run Suspend-BitLocker -MountPoint C: -RebootCount 0, shut it down and run this script again; ' +
                           'after setup, turn protection back on: Resume-BitLocker -MountPoint C:')
                }
                throw "Windows not found on the VM disks: $($vhdPaths -join '; ')"
            }

            $repoTarget = "$guest\Windows\System32\HostDriverStore\FileRepository"
            New-Item -ItemType Directory -Force -Path $repoTarget | Out-Null
            Copy-Item -Path $repoFolder -Destination $repoTarget -Recurse -Force
            foreach ($file in $otherFiles) {
                if (-not (Test-Path $file)) { continue }
                $target = $guest + $file.Substring(2)
                New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
                Copy-Item -Path $file -Destination $target -Force
            }

            $hostCount = @(Get-ChildItem -Path $repoFolder -Recurse -File -Force).Count
            $guestCount = @(Get-ChildItem -Path "$repoTarget\$repoName" -Recurse -File -Force).Count
            if (-not $guestCount -or $guestCount -lt $hostCount) {
                throw "The driver was not copied completely: $guestCount files in the VM, $hostCount on the host"
            }
            Add-Result 'Driver' 'OK' "Copied to the VM: $guestCount files in HostDriverStore, the rest in System32/SysWOW64"

            # Delete copies from previous runs only now that the new one is in place
            Get-ChildItem -Path $repoTarget -Directory | Where-Object { $_.Name -ne $repoName } | ForEach-Object {
                Remove-Item -Path $_.FullName -Recurse -Force
                Add-Result 'Driver' 'INFO' "Old copy deleted: $($_.Name)"
            }
        } finally {
            if ($mountedPath) {
                try { Dismount-VHD -Path $mountedPath } catch {
                    $dismountFailed = $true
                    Add-Result 'VM disk' 'FAIL' "Could not dismount the disk: $($_.Exception.Message). Dismount it manually: Dismount-VHD -Path '$mountedPath'"
                }
            }
        }
        if ($dismountFailed) { throw 'VM settings and the GPU partition were not changed: the VM disk is still mounted on the host' }
    }

    # 3. VM settings that GPU-P needs to start
    if (Confirm-Step $VMName 'Disable checkpoints and dynamic memory, configure cache and MMIO') {
        Set-VM -Name $VMName -CheckpointType Disabled -AutomaticStopAction ShutDown `
               -GuestControlledCacheTypes $true -LowMemoryMappedIoSpace 1GB -HighMemoryMappedIoSpace ([int64]$HighMmioGB * 1GB)
        Set-VMMemory -VMName $VMName -DynamicMemoryEnabled $false
        Add-Result 'VM settings' 'OK' 'Configured'
    }

    # 4. GPU partition
    if (Confirm-Step $VMName "Add a GPU partition: $($selectedGpu.FriendlyName)") {
        Get-VMGpuPartitionAdapter -VMName $VMName | Remove-VMGpuPartitionAdapter
        Add-VMGpuPartitionAdapter -VMName $VMName -InstancePath $selectedGpu.Gpu.Name
        if (-not @(Get-VMGpuPartitionAdapter -VMName $VMName).Count) { throw 'The GPU partition did not appear in the VM configuration' }
        Add-Result 'GPU in VM' 'OK' 'GPU partition added'
    }
} catch {
    Add-Result 'Setup' 'FAIL' "Error: $($_.Exception.Message)"
    $exitCode = 2
}

if ($exitCode -or $Json) { Exit-Script $exitCode }

if ($dryRun) {
    Write-Host "`nDry run (-WhatIf) completed, nothing was changed." -ForegroundColor Cyan
    Exit-Script 0
}

Write-Host @"

Done. Next steps:
  1. Run Start-VM -Name '$VMName' and connect via RDP / Enhanced Session.
  2. In the VM: Task Manager -> Performance -> GPU should show $($selectedGpu.FriendlyName).
     Do NOT install the graphics driver inside the VM.
  3. In the VM: Settings -> Personalization -> Colors -> Transparency effects: On.
  4. In the app, check MicaController.IsSupported() and DesktopAcrylicController.IsSupported().
"@ -ForegroundColor Cyan
Exit-Script 0
