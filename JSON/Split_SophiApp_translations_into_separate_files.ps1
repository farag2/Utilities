# Split SophiApp translations into separate files
Remove-TypeData System.Array -ErrorAction Ignore
$Parameters = @{
	Uri             = "https://raw.githubusercontent.com/Sophia-Community/SophiApp/d9629d4dfdb0600bdf3a2289dbb0b0775d9528c1/SophiApp/SophiApp/Resources/UIData.json"
	UseBasicParsing = $true
}

$Tags = @("EN", "RU", "DE", "UA", "IT", "TR")
foreach ($Tag in $Tags)
{
	$Terminal = Invoke-RestMethod @Parameters
	$Terminal | ForEach-Object {	
		$_.Header = $_.Header | Select-Object -Property * -ExcludeProperty @($Tags | Where-Object -FilterScript {$_ -ne $Tag})
		$_.Description = $_.Description | Select-Object -Property * -ExcludeProperty @($Tags | Where-Object -FilterScript {$_ -ne $Tag})

		if ($_.ChildElements)
		{
			$_.ChildElements | ForEach-Object {
				$_.ChildHeader = $_.ChildHeader | Select-Object -Property * -ExcludeProperty @($Tags | Where-Object -FilterScript {$_ -ne $Tag})
				$_.ChildDescription = $_.ChildDescription | Select-Object -Property * -ExcludeProperty @($Tags | Where-Object -FilterScript {$_ -ne $Tag})
			}
		}

		$_
	}

	$FilteredJSON = "D:\UIData_$Tag.json"
	# Fix escaped single quotes
	# JSON must not have the BOM: https://datatracker.ietf.org/doc/html/rfc8259#section-8.1. WriteAllText saves in UTF-8 without BOM both in PowerShell 5.1 and 7
	[System.IO.File]::WriteAllText($FilteredJSON, (ConvertTo-Json -InputObject $Terminal -Depth 4).Replace("\u0027", "'"))
}
