# Hidden URIs
# https://learn.microsoft.com/en-us/windows/apps/develop/launch/launch-settings
# GUIDs in file names depend on Windows version
$Files = Get-ChildItem -Path "$env:SystemRoot\ImmersiveControlPanel\Settings\AllSystemSettings_*.xml" -File

$String = "Defender"
$Items = $Files | ForEach-Object -Process {([xml](Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8)).PCSettings.SearchableContent} | Where-Object -FilterScript {$_.FileName -match $String} | Where-Object -FilterScript {$_.ApplicationInformation.DeepLink}

foreach ($Item in $Items)
{
	[PSCustomObject]@{
		FileName = $Item.FileName
		DeepLink = $Item.ApplicationInformation.DeepLink
	}
}
# windowsdefender://CoreIsolation
