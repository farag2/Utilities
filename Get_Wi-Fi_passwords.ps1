# Get Wi-Fi SSIDs and Passwords
# netsh output is localized, so we export profiles to XML files: they are the same for every language
$Folder = Join-Path -Path $env:TEMP -ChildPath ([guid]::NewGuid().Guid)
New-Item -Path $Folder -ItemType Directory -Force | Out-Null

try
{
	& "$env:SystemRoot\System32\netsh.exe" wlan export profile key=clear folder="$Folder" | Out-Null

	Get-ChildItem -LiteralPath $Folder -Filter *.xml -File | ForEach-Object -Process {
		$XML = New-Object -TypeName System.Xml.XmlDocument
		$XML.Load($_.FullName)

		[PSCustomObject]@{
			SSID     = $XML.WLANProfile.name
			Password = $XML.WLANProfile.MSM.security.sharedKey.keyMaterial
		}
	}
}
finally
{
	# Files contain passwords in plain text
	Remove-Item -LiteralPath $Folder -Recurse -Force
}
