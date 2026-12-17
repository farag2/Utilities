# Unmap all drives
Get-PSDrive -Name "U", "H", "L", "P", "T" -ErrorAction Ignore | Remove-PSDrive -Force

# Map drives
# Without the Global scope drives disappear when the script ends
$Parameters = @{
	Name       = "U"
	PSProvider = "FileSystem"
	Root       = "<\\fileserver>\folder"
	Persist    = $true
	Scope      = "Global"
}
New-PSDrive @Parameters

$Parameters = @{
	Name       = "H"
	PSProvider = "FileSystem"
	Root       = "<\\fileserver>\folder"
	Persist    = $true
	Scope      = "Global"
}
New-PSDrive @Parameters

$Parameters = @{
	Name       = "L"
	PSProvider = "FileSystem"
	Root       = "<\\fileserver>\folder"
	Persist    = $true
	Scope      = "Global"
}
New-PSDrive @Parameters

$Parameters = @{
	Name       = "P"
	PSProvider = "FileSystem"
	Root       = "<\\fileserver>\folder"
	Persist    = $true
	Scope      = "Global"
}
New-PSDrive @Parameters

$Parameters = @{
	Name       = "T"
	PSProvider = "FileSystem"
	Root       = "<\\fileserver>\folder"
	Persist    = $true
	Scope      = "Global"
}
New-PSDrive @Parameters

pause
