# uzdoom.exe -iwad ABYSAP.wad -file brutal22test6.pk3 EdayTest001.pk3 EdayMusic001.wad

[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

if ($PSVersionTable.PSVersion.Major -eq 5)
{
	# Progress bar can significantly impact cmdlet performance
	# https://github.com/PowerShell/PowerShell/issues/2138
	$Script:ProgressPreference = "SilentlyContinue"
}

# https://github.com/UZDoom/UZDoom
$Parameters = @{
	Uri             = "https://api.github.com/repos/UZDoom/UZDoom/releases/latest"
	UseBasicParsing = $true
	Verbose         = $true
}
$URL = ((Invoke-RestMethod @Parameters).assets | Where-Object -FilterScript {$_.name -like "Windows-*-x86_64.zip"}).browser_download_url

$DownloadsFolder = Get-ItemPropertyValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" -Name "{374DE290-123F-4565-9164-39C4925E467B}"
$Parameters = @{
	Uri             = $URL
	OutFile         = "$DownloadsFolder\UZDoom.zip"
	UseBasicParsing = $true
	Verbose         = $true
}
Invoke-WebRequest @Parameters

if (-not (Test-Path -Path "$DownloadsFolder\UZDoom"))
{
	New-Item -Path "$DownloadsFolder\UZDoom" -ItemType Directory -Force
}

# tar.exe cannot open an archive if its path contains characters outside the system code page (e.g. a Cyrillic username), so we use relative paths
Push-Location -Path $DownloadsFolder
& "$env:SystemRoot\System32\tar.exe" -xvf UZDoom.zip -C UZDoom
Pop-Location

# https://www.moddb.com/mods/brutal-doom/downloads/brutal-doom-v22-beta-test
Start-Process -FilePath https://www.moddb.com/mods/brutal-doom/downloads/brutal-doom-v22-beta-test

# https://github.com/farag2/Utilities/tree/master/Download/UZDoom
$Parameters = @{
	Uri             = "https://github.com/farag2/Utilities/raw/refs/heads/master/Download/UZDoom/doom2.wad"
	OutFile         = "$DownloadsFolder\UZDoom\doom2.wad"
	UseBasicParsing = $true
	Verbose         = $true
}
Invoke-Webrequest @Parameters
