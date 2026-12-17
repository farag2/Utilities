<#
	.PARAMETER Path
	Path to Yandex Disk folder to rename files

	.PARAMETER Token
	Yandex Disk token

	.PARAMETER PartNumber
	PartNumber to rename files into

	.EXAMPLE
	Rename-YandexDiskFiles -Path disk:/folder -Token your_token -PartNumber C244003

	.OUTPUT
	All files in folder will be renamed into pattern_1, pattern_2, etc.

	.ACCESS LEVEL
	cloud_api:disk.app_folder
	cloud_api:disk.read
	cloud_api:disk.info
	cloud_api:disk.write
	yadisk:disk

	.NOTES
	disk:/folder

	.LINK
	https://oauth.yandex.ru
	https://oauth.yandex.ru/verification_code
	https://oauth.yandex.ru/authorize?response_type=token&client_id=<clientid>
	https://oauth.yandex.ru/client/new/
	https://yandex.ru/dev/disk-api/doc/ru/concepts/quickstart
#>
function Rename-YandexDiskFiles
{
	param
	(
		[Parameter(Mandatory = $true)]
		[string]
		$Path,

		[Parameter(Mandatory = $true)]
		[string]
		$Token,

		[Parameter(Mandatory = $true)]
		[string]
		$PartNumber
	)

	[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

	# Encode folder path
	$EncodePath = [System.Uri]::EscapeDataString($Path)

	$Headers = @{
		Authorization = "OAuth $Token"
		Accept        = "application/json"
	}
	# API returns only 20 items by default, so we get the whole list page by page
	$Items = @()
	do
	{
		$Parameters = @{
			Uri             = "https://cloud-api.yandex.net/v1/disk/resources?path=$EncodePath&sort=name&limit=1000&offset=$($Items.Count)"
			Headers         = $Headers
			Method          = "Get"
			UseBasicParsing = $true
		}
		$Response = Invoke-RestMethod @Parameters
		$Page     = @($Response._embedded.items)
		$Items   += $Page
	}
	while (($Page.Count -gt 0) -and ($Items.Count -lt $Response._embedded.total))

	Write-Host -Object $Path -ForegroundColor Green
	Write-Host -Object ""

	$i = 1

	# List files in folder
	$Files = @($Items | Where-Object -FilterScript {$_.type -eq "file"})
	# Names already in use. Renaming must never overwrite an existing file
	$UsedNames = @($Files.name)
	$Pattern   = "^$([regex]::Escape($PartNumber))_\d+$"
	foreach ($File in $Files)
	{
		$OriginalName = $file.name
		# Get file extension. We can use a .NET class only as Get-Item cmdlet meant to be used in NTFS file system
		$FileExtension = [System.IO.Path]::GetExtension($OriginalName)

		# File is renamed already
		if ([System.IO.Path]::GetFileNameWithoutExtension($OriginalName) -match $Pattern)
		{
			Write-Host -Object "$OriginalName is already renamed" -ForegroundColor Red
			continue
		}

		# pattern_1.extension, pattern_2.extension. Skip numbers that are taken
		do
		{
			$NewName = "$($PartNumber)_$i$($FileExtension)"
			$i++
		}
		while ($UsedNames -contains $NewName)

		# Encode folder path
		$OldFullName = [System.Uri]::EscapeDataString("$Path/$OriginalName")
		$NewFullName = [System.Uri]::EscapeDataString("$Path/$NewName")

		# Rename files
		$Parameters = @{
			Uri             = "https://cloud-api.yandex.net/v1/disk/resources/move?from=$OldFullName&path=$NewFullName&overwrite=false"
			Headers         = $Headers
			Method          = "Post"
			UseBasicParsing = $true
		}
		$null = Invoke-RestMethod @Parameters

		Write-Host -Object "$OriginalName ➔ $NewName" -ForegroundColor Green
	}
}
$Parameters = @{
	Path       = "disk:/folder"
 	# Your token from https://oauth.yandex.ru/authorize?response_type=token&client_id=<Your_ClientID> page
	Token      = ""
	PartNumber = "Pattern"
}
Rename-YandexDiskFiles @Parameters
