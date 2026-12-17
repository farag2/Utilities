# Add new "UA" property to JSON
Remove-TypeData System.Array -ErrorAction Ignore
$Terminal = Get-Content -Path "D:\Downloads\1.js" -Encoding UTF8 -Force | ConvertFrom-Json

$Terminal | ForEach-Object {
	$_.Header | Add-Member -MemberType NoteProperty -Name "UA" -Value "" -Force
}
$Terminal | ForEach-Object {
	$_.Description | Add-Member -MemberType NoteProperty -Name "UA" -Value "" -Force
}
<#
$Terminal | Where-Object -FilterScript {$_.ChildElements.ChildDescription} | ForEach-Object {
	$_.ChildElements.ChildDescription | Add-Member -MemberType NoteProperty -Name "UA" -Value "" -Force
}
#>

# JSON must not have the BOM: https://datatracker.ietf.org/doc/html/rfc8259#section-8.1. WriteAllText saves in UTF-8 without BOM both in PowerShell 5.1 and 7
[System.IO.File]::WriteAllText("D:\Downloads\1.js", (ConvertTo-Json -InputObject $Terminal -Depth 4))
