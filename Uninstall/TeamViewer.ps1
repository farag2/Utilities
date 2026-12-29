# Silently uninstall TeamViewer
# Get the TeamViewer uninstall string
# Get-Package doesn't list installed programs in PowerShell 7, so we read the registry
$UninstallKeys = Get-ItemProperty -Path HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*, HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*, HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\* -ErrorAction Ignore
$TeamViewerUninstallString = ($UninstallKeys | Where-Object -FilterScript {$_.DisplayName -eq "TeamViewer"} | Select-Object -First 1).UninstallString
if ($TeamViewerUninstallString)
{
	# Stop all TeamViewer processes
	Stop-Process -Name TeamViewer, TeamViewer_Service, tv_w32, tv_x64 -Force -ErrorAction Ignore
	Get-Service -Name TeamViewer -ErrorAction Ignore | Stop-Service -Force

	# Uninstall TeamViewer. Capital "S"
	Start-Process -FilePath $TeamViewerUninstallString.Trim('"') -ArgumentList "/S" -Wait

	# Remove leftovers
	$TeamViewerTrails = @(
		"HKLM:\Software\TeamViewer",
		"HKCU:\Software\TeamViewer",
		"$env:LOCALAPPDATA\TeamViewer",
		"$env:APPDATA\TeamViewer"
	)
	Remove-Item -Path $TeamViewerTrails -Recurse -Force -ErrorAction Ignore
}
