#Requires -RunAsAdministrator

# Create table with scheduled tasks info that were created a week before the current day
Get-ScheduledTask | Where-Object -FilterScript {$null -ne $_.Date} | ForEach-Object -Process {
	$Task = $_

	$_.Date.Split("T") | Where-Object -FilterScript {$_ -notmatch ":"} | ForEach-Object -Process {
		# Convert the date string into a [datetime] object
		$Date = [datetime]::ParseExact($_, "yyyy-MM-dd", $Null)

		# If task creation date is between the date that less than week ago and the current day
		if ($Date -gt (Get-Date).AddDays(-8) -and ($Date -lt (Get-Date)))
		{
			[PSCustomObject]@{
				"Task Name"     = $Task.TaskName
				Path            = $Task.TaskPath
				"Date Creation" = $Task.Date
			}
		}
	}
}
