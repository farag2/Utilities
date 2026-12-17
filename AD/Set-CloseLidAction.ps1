<#
	.SYNOPSIS
	Set action when lid is closed

	.PARAMETER Action
	Action to do

	.EXAMPLE Set "Do nothing"
	Set-CloseLidAction -Action DoNothing

	.NOTES
	https://learn.microsoft.com/en-us/windows-hardware/customize/power-settings/power-button-and-lid-settings-lid-switch-close-action
#>
function Set-CloseLidAction
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory = $true)]
		[ValidateSet(
			"DoNothing",
			"Sleep",
			"Hibernate",
			"ShutDown"
		)]
		[string]
		$Action
	)

	$LidActions = @{
		DoNothing = 0
		Sleep     = 1
		Hibernate = 2
		ShutDown  = 3
	}

	# While being plugged in
	& powercfg.exe /SETACVALUEINDEX SCHEME_CURRENT SUB_BUTTONS LIDACTION $LidActions[$Action]
	# While working on battery
	& powercfg.exe /SETDCVALUEINDEX SCHEME_CURRENT SUB_BUTTONS LIDACTION $LidActions[$Action]
	# Apply changes
	& powercfg.exe /SETACTIVE SCHEME_CURRENT
}
Set-CloseLidAction -Action DoNothing