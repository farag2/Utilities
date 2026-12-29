# https://learn.microsoft.com/en-us/visualstudio/install/create-an-offline-installation-of-visual-studio


[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

if ($PSVersionTable.PSVersion.Major -eq 5)
{
	# Progress bar can significantly impact cmdlet performance
	# https://github.com/PowerShell/PowerShell/issues/2138
	$Script:ProgressPreference = "SilentlyContinue"
}

$DownloadsFolder = Get-ItemPropertyValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" -Name "{374DE290-123F-4565-9164-39C4925E467B}"
$Parameters = @{
    Uri             = "https://aka.ms/vs/stable/channel"
    OutFile         = "$DownloadsFolder\VisualStudio.Stable.chman"
    UseBasicParsing = $true
    Verbose         = $true
}
Invoke-WebRequest @Parameters

$VS = Get-Content -Path "$DownloadsFolder\VisualStudio.Stable.chman" -Encoding UTF8 -Force | ConvertFrom-Json
($VS.channelItems | Where-Object -FilterScript {$_.id -like "VisualStudio.*.Release.Bootstrappers.Setup"}).payloads.url
