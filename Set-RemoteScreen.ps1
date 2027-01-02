#Requires -RunAsAdministrator
#Requires -Version 5.1

<#
	.SYNOPSIS
	Set up a remote Windows PC for work through RDP and RustDesk

	.DESCRIPTION
	RDP:
	- the picture keeps updating while the RDP window is minimized. This works on the PC you connect from
	- 60 frames per second instead of 30. This works on the PC you connect to, after a restart

	RustDesk, for a PC without a monitor:
	- adds your screen size to the virtual display of RustDesk
	- creates the scheduled task "RustDesk screen". It starts at logon and, after every connection,
	  leaves one virtual display with your size and scale

	While a real monitor is on, the task does nothing.
	A monitor that does not report its model (an old VGA cable, some KVM switches) looks like no monitor and will be turned off.
	The screen of a virtual machine may look like a real monitor, then the task does nothing.
	A size chosen by hand in RustDesk is set back while the task is running.

	.PARAMETER Width
	Width of the monitor you sit at, in pixels

	.PARAMETER Height
	Height of the monitor you sit at, in pixels

	.PARAMETER Scale
	Scale of the remote screen, percent

	.EXAMPLE
	powershell.exe -ExecutionPolicy Bypass -File .\Set-RemoteScreen.ps1 -Width 2560 -Height 1440 -Scale 125

	.NOTES
	RustDesk has to be installed. Log: %LOCALAPPDATA%\RustDeskScreen.log
	Run it under the account you work in. It can be run again, for example with another size

	To undo the RustDesk part:
	Unregister-ScheduledTask -TaskName "RustDesk screen" -Confirm:$false
	Get-CimInstance -ClassName Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object {$_.CommandLine -like "*-File*RustDeskScreen\Watch-*"} | ForEach-Object {Stop-Process -Id $_.ProcessId -Force}
	Remove-Item -Path "$env:ProgramFiles\RustDeskScreen" -Recurse -Force
#>
[CmdletBinding()]
param
(
	[ValidateRange(640, 7680)]
	[int]
	$Width = 3440,

	[ValidateRange(480, 4320)]
	[int]
	$Height = 1440,

	[ValidateSet(100, 125, 150, 175, 200, 225)]
	[int]
	$Scale = 150
)

#region RDP
# The picture keeps updating while the RDP window is minimized
$Paths = @(
	"HKCU:\Software\Microsoft\Terminal Server Client",
	"HKLM:\Software\Microsoft\Terminal Server Client",
	"HKLM:\Software\Wow6432Node\Microsoft\Terminal Server Client"
)
foreach ($Path in $Paths)
{
	if (-not (Test-Path -Path $Path))
	{
		New-Item -Path $Path -Force | Out-Null
	}
	New-ItemProperty -Path $Path -Name RemoteDesktop_SuppressWhenMinimized -Value 2 -PropertyType DWord -Force | Out-Null
}

# 60 frames per second instead of 30, after a restart. RDP takes the size and the scale of the screen from the client
New-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations" -Name DWMFRAMEINTERVAL -Value 15 -PropertyType DWord -Force | Out-Null
#endregion RDP

#region RustDesk
# The virtual display of RustDesk knows 10 sizes at most, its driver fills 0-8 itself
$Monitors = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\WUDF\Services\usbmmIdd\Parameters\Monitors"
if (-not (Test-Path -Path $Monitors))
{
	New-Item -Path $Monitors -Force | Out-Null
}
$Sizes = 0..8 | ForEach-Object -Process {(Get-ItemProperty -Path $Monitors).$_}
if ($Sizes -notcontains "$Width,$Height")
{
	New-ItemProperty -Path $Monitors -Name 9 -Value "$Width,$Height" -PropertyType String -Force | Out-Null
}

# RustDesk adds virtual displays at every connection and sets them to 1920x1080.
# This script waits for that and leaves one display of the right size.
# It does nothing in an RDP session and while a real monitor is on. A video output without a monitor is turned off
$Watcher = @'
$Width  = %Width%
$Height = %Height%
$Scale  = %Scale%
$Log    = "$env:LOCALAPPDATA\RustDeskScreen.log"

# One copy per session is enough
$Mutex = New-Object -TypeName System.Threading.Mutex -ArgumentList $false, "Local\RustDeskScreen"
if (-not $Mutex.WaitOne(0))
{
	exit
}

Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public class RdShown
{
	public string Name;
	public bool On, Main, Fits;
	public string Monitor = "";
	public int W, H, X, Y;
}

public static class RdScreen
{
	[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
	struct DEVMODE
	{
		[MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string n;
		public short a, b, size, extra;
		public int fields, x, y, o, fo;
		public short c, d, yr, tt, col;
		[MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string form;
		public short lp;
		public int bpp, w, h, flags, hz, i1, i2, i3, i4, i5, i6, i7, i8;
	}

	[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
	struct DD
	{
		public int cb;
		[MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string name;
		[MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string str;
		public int flags;
		[MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string id;
		[MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string key;
	}

	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string d, int m, ref DEVMODE v);
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplayDevices(string d, uint i, ref DD v, uint f);
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsEx(string d, ref DEVMODE m, IntPtr h, int f, IntPtr p);
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsEx(string d, IntPtr m, IntPtr h, int f, IntPtr p);
	[DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint f, out uint p, out uint m);
	[DllImport("user32.dll")] static extern int QueryDisplayConfig(uint f, ref uint p, byte[] pa, ref uint m, byte[] ma, IntPtr t);
	[DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(byte[] b);
	[DllImport("user32.dll")] static extern int DisplayConfigSetDeviceInfo(byte[] b);
	[DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
	[DllImport("user32.dll")] static extern IntPtr OpenInputDesktop(uint f, bool i, uint a);
	[DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr h);

	static readonly int[] Scales = { 100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500 };

	static DEVMODE NewMode()
	{
		var m = new DEVMODE();
		m.size = (short)Marshal.SizeOf(typeof(DEVMODE));
		return m;
	}

	static DD NewDevice()
	{
		var d = new DD();
		d.cb = Marshal.SizeOf(typeof(DD));
		return d;
	}

	// Not an RDP session, and no lock screen or UAC prompt in front
	public static bool Ready()
	{
		if (GetSystemMetrics(0x1000) != 0) return false;
		IntPtr h = OpenInputDesktop(0, false, 0x100);
		if (h == IntPtr.Zero) return false;
		CloseDesktop(h);
		return true;
	}

	// Changes as soon as a display is plugged in, unplugged, turned on or off, or gets another size
	public static string State()
	{
		var s = new StringBuilder();
		var d = NewDevice();
		for (uint i = 0; EnumDisplayDevices(null, i, ref d, 0); i++)
		{
			s.Append(d.name).Append(d.flags & 5);
			var m = NewMode();
			if ((d.flags & 1) != 0 && EnumDisplaySettings(d.name, -1, ref m)) s.Append(' ').Append(m.w).Append('x').Append(m.h);
			var o = NewDevice();
			for (uint k = 0; EnumDisplayDevices(d.name, k, ref o, 0); k++) s.Append(' ').Append(o.id).Append(o.flags & 1);
			s.Append(';');
		}
		return s.ToString();
	}

	// Displays that are on, and virtual displays of RustDesk that have the size
	public static List<RdShown> Get(int w, int h)
	{
		var r = new List<RdShown>();
		var d = NewDevice();
		for (uint i = 0; EnumDisplayDevices(null, i, ref d, 0); i++)
		{
			var s = new RdShown { Name = d.name, On = (d.flags & 1) != 0, Main = (d.flags & 4) != 0 };
			var m = NewMode();
			if (d.str == "USB Mobile Monitor Virtual Display")
				for (int k = 0; EnumDisplaySettings(d.name, k, ref m); k++) if (m.w == w && m.h == h) s.Fits = true;
			m = NewMode();
			if (s.On && EnumDisplaySettings(d.name, -1, ref m)) { s.W = m.w; s.H = m.h; s.X = m.x; s.Y = m.y; }
			// A real monitor has its own id, an output without a monitor has Default_Monitor
			var o = NewDevice();
			if (d.str != "USB Mobile Monitor Virtual Display")
				for (uint k = 0; EnumDisplayDevices(d.name, k, ref o, 0); k++)
					if ((o.flags & 1) != 0 && o.id.IndexOf("Default_Monitor", StringComparison.OrdinalIgnoreCase) < 0) s.Monitor = o.id;
			if (s.On || s.Fits) r.Add(s);
		}
		return r;
	}

	// 0x20, 0x80000, 0x100000: position, width, height; 0x10000001: save and wait for Apply; 0x10: main display
	public static int Set(string n, int w, int h, int x, int y, bool main)
	{
		var m = NewMode();
		m.fields = 0x20 | 0x80000 | 0x100000;
		m.w = w; m.h = h; m.x = x; m.y = y;
		return ChangeDisplaySettingsEx(n, ref m, IntPtr.Zero, 0x10000001 | (main ? 0x10 : 0), IntPtr.Zero);
	}

	public static int Apply()
	{
		return ChangeDisplaySettingsEx(null, IntPtr.Zero, IntPtr.Zero, 0, IntPtr.Zero);
	}

	static byte[] Pack(int type, int size, byte[] path)
	{
		var b = new byte[size];
		BitConverter.GetBytes(type).CopyTo(b, 0);
		BitConverter.GetBytes(size).CopyTo(b, 4);
		Array.Copy(path, 0, b, 8, 12);
		return b;
	}

	// The scale of the only active display. percent = 0 only reads it
	public static int Scale(int percent)
	{
		uint p, m;
		GetDisplayConfigBufferSizes(2, out p, out m);
		var pa = new byte[p * 72];
		var ma = new byte[m * 64];
		if (QueryDisplayConfig(2, ref p, pa, ref m, ma, IntPtr.Zero) != 0 || p != 1) return -1;
		var b = Pack(-3, 32, pa);
		if (DisplayConfigGetDeviceInfo(b) != 0) return -1;
		int best = -BitConverter.ToInt32(b, 20), now = best + BitConverter.ToInt32(b, 24), max = best + BitConverter.ToInt32(b, 28);
		if (percent == 0) return Scales[now];
		int want = Math.Min(Array.IndexOf(Scales, percent), max);
		b = Pack(-4, 24, pa);
		BitConverter.GetBytes(want - best).CopyTo(b, 20);
		return DisplayConfigSetDeviceInfo(b);
	}
}
"@

function Write-Log ($Text)
{
	if ((Test-Path -Path $Log) -and (Get-Item -Path $Log).Length -gt 100KB)
	{
		Remove-Item -Path $Log
	}
	Add-Content -Path $Log -Value "$(Get-Date -Format "yyyy-MM-dd HH:mm:ss") $Text"
}

function Test-Layout
{
	$On = @([RdScreen]::Get($Width, $Height) | Where-Object -FilterScript {$_.On})
	return ($On.Count -eq 1 -and $On[0].Fits -and $On[0].W -eq $Width -and $On[0].H -eq $Height)
}

# Returns $true when there is nothing left to do
function Set-Layout
{
	$All = @([RdScreen]::Get($Width, $Height))
	$New = $All | Where-Object -FilterScript {$_.Fits} | Sort-Object -Property Main, On -Descending | Select-Object -First 1
	if (-not $New)
	{
		return $true
	}

	$Real = $All | Where-Object -FilterScript {$_.Monitor} | Select-Object -First 1
	if ($Real)
	{
		Write-Log "A real monitor is on, nothing changed: $($Real.Monitor)"
		return $true
	}

	if (-not (Test-Layout))
	{
		$Old = @($All | Where-Object -FilterScript {$_.On})
		$null = [RdScreen]::Set($New.Name, $Width, $Height, 0, 0, $true)
		foreach ($Display in $Old | Where-Object -FilterScript {$_.Name -ne $New.Name})
		{
			$null = [RdScreen]::Set($Display.Name, 0, 0, 0, 0, $false)
		}
		$null = [RdScreen]::Apply()
		Start-Sleep -Seconds 3

		if (-not (Test-Layout))
		{
			foreach ($Display in $Old)
			{
				$null = [RdScreen]::Set($Display.Name, $Display.W, $Display.H, $Display.X, $Display.Y, $Display.Main)
			}
			$null = [RdScreen]::Apply()
			Write-Log "The new layout did not apply, the old one is back"
			return $false
		}
		Write-Log "Displays on before: $($Old.Count), now one, ${Width}x${Height}"
	}

	if ([RdScreen]::Scale(0) -ne $Scale)
	{
		$null = [RdScreen]::Scale($Scale)
		Start-Sleep -Seconds 1
		Write-Log "Scale: $([RdScreen]::Scale(0))%"
	}
	return $true
}

$Seen  = ""
$Calm  = 0
$Tries = 0
while ($true)
{
	Start-Sleep -Seconds 1
	if (-not [RdScreen]::Ready())
	{
		$Seen = ""
		continue
	}

	$State = [RdScreen]::State()
	if ($State -ne $Seen)
	{
		$Seen  = $State
		$Calm  = 0
		$Tries = 0
		continue
	}

	# RustDesk sets its own size within 3 seconds after it adds a display, so wait until nothing changes for 4
	$Calm++
	if ($Calm -ne 4)
	{
		continue
	}

	try
	{
		$Done = Set-Layout
	}
	catch
	{
		$Done = $false
		Write-Log $_.Exception.Message
	}
	$Tries++
	$Seen = [RdScreen]::State()
	if (-not $Done -and $Tries -lt 3)
	{
		$Calm = 0
	}
}
'@
$Watcher = $Watcher.Replace("%Width%", $Width).Replace("%Height%", $Height).Replace("%Scale%", $Scale)

$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$Folder   = "$env:ProgramFiles\RustDeskScreen"
$File     = "$Folder\Watch-RustDeskScreen.ps1"
$Task     = "RustDesk screen"

# A repeated run replaces the script that is at work
if (Get-ScheduledTask -TaskName $Task -ErrorAction Ignore)
{
	Stop-ScheduledTask -TaskName $Task
	Unregister-ScheduledTask -TaskName $Task -Confirm:$false
}
Get-CimInstance -ClassName Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object -FilterScript {$_.CommandLine -like "*-File*$File*"} | ForEach-Object -Process {
	Stop-Process -Id $_.ProcessId -Force -ErrorAction Ignore
}

New-Item -Path $Folder -ItemType Directory -Force | Out-Null
Set-Content -Path $File -Value $Watcher -Encoding ASCII -Force

$Parameters = @{
	TaskName  = $Task
	Action    = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument "--headless `"$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe`" -NoProfile -ExecutionPolicy Bypass -File `"$File`""
	Trigger   = New-ScheduledTaskTrigger -AtLogOn -User $Identity.Name
	Principal = New-ScheduledTaskPrincipal -UserId $Identity.Name -LogonType Interactive -RunLevel Limited
	Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
}
Register-ScheduledTask @Parameters -Force | Out-Null
Start-ScheduledTask -TaskName $Task
#endregion RustDesk

Write-Host "Ready: RustDesk ${Width}x${Height}, $Scale%. If RustDesk still shows a small screen, press + once in its menu: Display > Virtual display"
