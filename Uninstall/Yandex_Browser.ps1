# Silently uninstall Yandex Browser
# Get the Yandex Browser uninstall string
# Get-Package doesn't list installed programs in PowerShell 7, so we read the registry
$UninstallKeys = Get-ItemProperty -Path HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*, HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*, HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\* -ErrorAction Ignore
[string]$YandexUninstallString = ($UninstallKeys | Where-Object -FilterScript {$_.DisplayName -eq "Yandex"} | Select-Object -First 1).UninstallString
if ($YandexUninstallString)
{
	# Stop all Yandex Browser processes
	Stop-Process -Name browser, searchbandapp64 -Force -ErrorAction Ignore
	Get-Service -Name YandexBrowserService -ErrorAction Ignore | Stop-Service -Force

	# Backup the Yandex Browser bookmarks before removing. Bookmarks (without an extension) is just a JSON file
	# Get the current user Desktop folder location
	$DesktopFolderLocation = Get-ItemPropertyValue -Path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" -Name Desktop
	Get-Item -Path "$env:LOCALAPPDATA\Yandex\YandexBrowser\User Data\Default\Bookmarks" -Force -ErrorAction Ignore | Copy-Item -Destination $DesktopFolderLocation -Force -ErrorAction Ignore

	# Get arguments
	[string[]]$YandexBrowserSetup = ($YandexUninstallString -Replace("\s*--",",--")).Split(",").Trim()
	# Uninstall Yandex Browser
	Start-Process -FilePath $YandexBrowserSetup[0].Trim('"') -ArgumentList "$($YandexBrowserSetup[1..2]) --force-uninstall" -Wait

	# Get the pinned Yandex button uninstall string. In Russian only
	[string]$YandexUninstallString = ($UninstallKeys | Where-Object -FilterScript {$_.DisplayName -eq "Кнопка `"Яндекс`" на панели задач"} | Select-Object -First 1).UninstallString
	if ($YandexUninstallString)
	{
		# Get arguments
		[string[]]$YandexBrowserSetup = ($YandexUninstallString -Replace("\s*--",",--")).Split(",").Trim()
		# Uninstall the Yandex button
		Start-Process -FilePath $YandexBrowserSetup[0].Trim('"') -ArgumentList $YandexBrowserSetup[1..1] -Wait
	}

	# Remove leftovers
	$YandexTrails = @(
		"$env:TEMP\pin",
		"$env:TEMP\YaLogs",
		"$env:TEMP\yandex_browser_installer.log",
		"$env:TEMP\YandexWorking.exe",
		"$env:LOCALAPPDATA\Yandex",
		"$env:APPDATA\Yandex"
	)
	Remove-Item -Path $YandexTrails -Recurse -Force -ErrorAction Ignore
}
