#Requires -RunAsAdministrator



# Install the "W11 Cursors Dark Free" cursors
# https://jepricreations.com/products/w11-cursor-concept-free

[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12


if ($PSVersionTable.PSVersion.Major -eq 5)
{
	# Progress bar can significantly impact cmdlet performance
	# https://github.com/PowerShell/PowerShell/issues/2138
	$Script:ProgressPreference = "SilentlyContinue"
}

# "Dark" or "Light"
$Theme   = "Dark"
$Folder  = "W11 Cursor $Theme Free"
# tar.exe cannot open an archive if its path contains characters outside the system code page (e.g. a Cyrillic username), so we download it to the $env:SystemRoot\Cursors folder
$Archive = "$env:SystemRoot\Cursors\w11-cursor-concept-free.zip"

# https://github.com/farag2/Sophia-Script-for-Windows/tree/main/Cursors
$Parameters = @{
	Uri             = "https://raw.githubusercontent.com/farag2/Sophia-Script-for-Windows/refs/heads/main/Cursors/w11-cursor-concept-free.zip"
	OutFile         = $Archive
	UseBasicParsing = $true
	Verbose         = $true
	ErrorAction     = "Stop"
}
Invoke-WebRequest @Parameters

if (-not (Test-Path -Path "$env:SystemRoot\Cursors\$Folder"))
{
	New-Item -Path "$env:SystemRoot\Cursors\$Folder" -ItemType Directory -Force
}

# Extract archive from "dark" or "light" folder only
& "$env:SystemRoot\System32\tar.exe" -xvf $Archive -C "$env:SystemRoot\Cursors\$Folder" --strip-components=1 "$($Theme.ToLower())/"
$ExitCode = $LASTEXITCODE

Remove-Item -Path $Archive, "$env:SystemRoot\Cursors\$Folder\Install.inf" -Force -ErrorAction Ignore

# Do not apply the scheme if the archive was extracted only in part
if ($ExitCode -ne 0)
{
	Write-Warning -Message "Cannot extract $Archive"
	exit
}

$Cursors = [ordered]@{
	Arrow       = "arrow.cur"
	Help        = "help.cur"
	AppStarting = "appstarting.ani"
	Wait        = "wait.ani"
	Crosshair   = "crosshair.cur"
	IBeam       = "ibeam.cur"
	NWPen       = "nwpen.cur"
	No          = "no.cur"
	SizeNS      = "sizens.cur"
	SizeWE      = "sizewe.cur"
	SizeNWSE    = "sizenwse.cur"
	SizeNESW    = "sizenesw.cur"
	SizeAll     = "sizeall.cur"
	UpArrow     = "uparrow.cur"
	Hand        = "hand.cur"
	Pin         = "pin.cur"
	Person      = "person.cur"
}
foreach ($Cursor in $Cursors.Keys)
{
	New-ItemProperty -Path "HKCU:\Control Panel\Cursors" -Name $Cursor -PropertyType ExpandString -Value "%SystemRoot%\Cursors\$Folder\$($Cursors[$Cursor])" -Force
}
New-ItemProperty -Path "HKCU:\Control Panel\Cursors" -Name "(default)" -PropertyType String -Value "$Folder by Jepri Creations" -Force
New-ItemProperty -Path "HKCU:\Control Panel\Cursors" -Name "Scheme Source" -PropertyType DWord -Value 1 -Force

if (-not (Test-Path -Path "HKCU:\Control Panel\Cursors\Schemes"))
{
	New-Item -Path "HKCU:\Control Panel\Cursors\Schemes" -Force
}
# The order of $Cursors is the order Windows expects in a scheme
$Scheme = ($Cursors.Values | ForEach-Object -Process {"%SystemRoot%\Cursors\$Folder\$_"}) -join ","
New-ItemProperty -Path "HKCU:\Control Panel\Cursors\Schemes" -Name "$Folder by Jepri Creations" -PropertyType String -Value $Scheme -Force

# Reload cursor on-the-fly
$Signature = @{
	Namespace        = "WinAPI"
	Name             = "Cursor"
	Language         = "CSharp"
	MemberDefinition = @"
[DllImport("user32.dll", EntryPoint = "SystemParametersInfo")]
public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);
"@
}
if (-not ("WinAPI.Cursor" -as [type]))
{
	Add-Type @Signature
}
[WinAPI.Cursor]::SystemParametersInfo(0x0057, 0, [IntPtr]::Zero, 0)
