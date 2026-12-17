# Calculate videofiles' length in folder
function Get-Duration
{
	[CmdletBinding()]
	Param
	(
		[string]
		$Path,

		[string]
		$Extension
	)

	$Shell = New-Object -ComObject Shell.Application
	$TotalDuration = [timespan]0

	$Files = Get-ChildItem -Path $Path -Filter *.$Extension | ForEach-Object -Process {
		$Folder = $Shell.Namespace($Path)
		$File = $Folder.ParseName($_.Name)
		$Duration = [timespan]$Folder.GetDetailsOf($File, 27)
		$TotalDuration += $Duration

		[PSCustomObject]@{
			File     = $_.Name
			Duration = $Duration
		}
	}

	$Files | Sort-Object -Property Duration | Format-Table -AutoSize
	"Total duration $TotalDuration"
}
Get-Duration -Path D:\folder -Extension mp4
