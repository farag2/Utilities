# Convert Word files to PDF. If a corrupted file is found it will be written to variable

# Remove all records about corrupted files
Remove-ItemProperty -Path HKCU:\Software\Microsoft\Office\16.0\Word\Resiliency\DisabledItems -Name * -ErrorAction Ignore
Clear-Variable -Name CorruptedFiles, SkippedFiles -Force -ErrorAction Ignore

$Word = New-Object -ComObject Word.Application
# We need $true to see if Word found a corrupted file or other information pop-ups
$Word.Visible = $true

Get-ChildItem -Path "D:\folder" -Include *.docx, *.doc -Recurse -File | ForEach-Object -Process {
	if (Test-Path -Path "$($_.DirectoryName)\$($_.BaseName).pdf")
	{
		$SkippedFiles += "`n$($_.FullName)"

		return
	}

	Write-Verbose -Message $_.FullName -Verbose

	$Document = $Word.Documents.Open($_.FullName)

	# Check if a registry key was created that indicates that a corrupted file were found
	$Path = Get-Item -Path HKCU:\Software\Microsoft\Office\16.0\Word\Resiliency\DisabledItems -ErrorAction Ignore
	foreach ($Item in $Path.Property)
	{
		# Decode binary record that actually is a full path to a corrupted file
		if ([System.Text.Encoding]::Unicode.GetString((Get-ItemPropertyValue -Path HKCU:\Software\Microsoft\Office\16.0\Word\Resiliency\DisabledItems -Name $Item)) -match [regex]::Escape($_.FullName))
		{
			$CorruptedFiles += "`n$($_.FullName)"

			# Do not convert a corrupted file
			if ($Document)
			{
				$Document.Close($false)
			}

			return
		}
	}

	# https://learn.microsoft.com/en-us/office/vba/api/word.wdsaveformat
	$Document.SaveAs("$($_.DirectoryName)\$($_.BaseName).pdf", 17)
	$Document.Close()
}

# Garbage collection
$Word.Quit()
$null = [System.Runtime.Interopservices.Marshal]::ReleaseComObject($Word)
[System.GC]::Collect()
[System.GC]::WaitForPendingFinalizers()

if ($SkippedFiles)
{
	[PSCustomObject]@{
		"Skipped Files" = $SkippedFiles
	} | Format-Table -AutoSize -Wrap
}

if ($CorruptedFiles)
{
	[PSCustomObject]@{
		"Corrupted Files" = $CorruptedFiles
	} | Format-Table -AutoSize -Wrap
}
