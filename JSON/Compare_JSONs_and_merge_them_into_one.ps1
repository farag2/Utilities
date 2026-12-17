# Compare 2 JSONs and merge them into one
Remove-TypeData System.Array -ErrorAction Ignore

$Parameters = @{
	Uri             = "https://raw.githubusercontent.com/Sophia-Community/SophiApp/d9629d4dfdb0600bdf3a2289dbb0b0775d9528c1/SophiApp/SophiApp/Resources/UIData.json"
	UseBasicParsing = $true
}
$Full = Invoke-RestMethod @Parameters

$Parameters = @{
	Uri             = "https://raw.githubusercontent.com/Sophia-Community/SophiApp/d9629d4dfdb0600bdf3a2289dbb0b0775d9528c1/SophiApp/SophiApp/Localizations/UIData_TR.json"
	UseBasicParsing = $true
}
$Translation = Invoke-RestMethod @Parameters

# In this case we add Turkish translation
$ID = "TR"

$Full | ForEach-Object -Process {
	$UiData = $_
	$Data = $Translation | Where-Object -FilterScript {$_.Id -eq $UiData.Id}

	$UiData.Header | Add-Member -Name $ID -MemberType NoteProperty -Value $Data.Header.$ID -Force
	$UiData.Description | Add-Member -Name $ID -MemberType NoteProperty -Value $Data.Description.$ID -Force
	
	if ($UiData.ChildElements)
	{
		$UiData.ChildElements | ForEach-Object -Process {
			$UiChild = $_
			$Child = $Data.ChildElements | Where-Object -FilterScript {$_.Id -eq $UiChild.Id}

			$UiChild.ChildHeader | Add-Member -Name $ID -MemberType NoteProperty -Value $Child.ChildHeader.$ID -Force
			$UiChild.ChildDescription | Add-Member -Name $ID -MemberType NoteProperty -Value $Child.ChildDescription.$ID -Force
		}
	}
}

# JSON must not have the BOM: https://datatracker.ietf.org/doc/html/rfc8259#section-8.1. WriteAllText saves in UTF-8 without BOM both in PowerShell 5.1 and 7
[System.IO.File]::WriteAllText("D:\3.json", (ConvertTo-Json -InputObject $Full -Depth 4).Replace("\u0027", "'"))
