param([switch]$ProbeOnly,[switch]$AllowIconRemoval)
$ErrorActionPreference='Stop'
$p=@(Get-Process AudioShareServer -ErrorAction Stop)
if($p.Count -ne 1){throw 'Run exactly one AudioShareServer instance before testing.'}
$target=$p[0];$processId=$target.Id
$initialPath=$target.Path
$config=Join-Path (Split-Path $initialPath) 'config.ini'
$configHash=if(Test-Path $config){(Get-FileHash $config -Algorithm SHA256).Hash}else{$null}
$listenerBefore=@(Get-NetTCPConnection -OwningProcess $processId -State Listen -ErrorAction SilentlyContinue).Count
Add-Type -TypeDefinition @'
using System;using System.Text;using System.Runtime.InteropServices;
public static class TrayRecoveryTest {
 public delegate bool EnumProc(IntPtr h,IntPtr p);
 [StructLayout(LayoutKind.Sequential)]public struct Rect {public int Left,Top,Right,Bottom;}
 [StructLayout(LayoutKind.Sequential)]public struct Identifier {public uint Size;public IntPtr Window;public uint Id;public Guid Guid;}
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]public struct NotifyData {
  public uint Size;public IntPtr Window;public uint Id,Flags,Callback;public IntPtr Icon;
  [MarshalAs(UnmanagedType.ByValTStr,SizeConst=128)]public string Tip;
  public uint State,StateMask;
  [MarshalAs(UnmanagedType.ByValTStr,SizeConst=256)]public string Info;
  public uint Timeout;
  [MarshalAs(UnmanagedType.ByValTStr,SizeConst=64)]public string Title;
  public uint InfoFlags;public Guid Guid;public IntPtr BalloonIcon;
 }
 [DllImport("user32.dll")]static extern bool EnumWindows(EnumProc cb,IntPtr p);
 [DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint id);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("shell32.dll")]static extern int Shell_NotifyIconGetRect(ref Identifier id,out Rect rect);
 [DllImport("shell32.dll",CharSet=CharSet.Unicode,EntryPoint="Shell_NotifyIconW",SetLastError=true)]static extern bool Notify(uint operation,ref NotifyData data);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]public static extern uint RegisterWindowMessage(string message);
 [DllImport("user32.dll",SetLastError=true)]static extern IntPtr SendMessageTimeout(IntPtr h,uint m,UIntPtr w,IntPtr l,uint f,uint t,out UIntPtr result);
 public static IntPtr MainWindow(int pid){IntPtr found=IntPtr.Zero;EnumWindows((h,l)=>{uint p;GetWindowThreadProcessId(h,out p);if(p!=(uint)pid)return true;var c=new StringBuilder(256);var title=new StringBuilder(256);GetClassName(h,c,256);GetWindowText(h,title,256);if(c.ToString()=="#32770"&&title.ToString()=="Audio Share Server"){found=h;return false;}return true;},IntPtr.Zero);return found;}
 public static bool HasIcon(IntPtr h){var id=new Identifier{Size=(uint)Marshal.SizeOf(typeof(Identifier)),Window=h,Id=0};Rect r;return Shell_NotifyIconGetRect(ref id,out r)==0;}
 public static bool RemoveIcon(IntPtr h){var d=new NotifyData{Size=(uint)Marshal.SizeOf(typeof(NotifyData)),Window=h,Id=0,Tip="",Info="",Title=""};return Notify(2,ref d);}
 public static bool SendTaskbarCreated(IntPtr h){uint m=RegisterWindowMessage("TaskbarCreated");if(m==0)throw new Exception("Cannot register TaskbarCreated");UIntPtr result;return SendMessageTimeout(h,m,UIntPtr.Zero,IntPtr.Zero,2,3000,out result)!=IntPtr.Zero;}
}
'@
$window=[TrayRecoveryTest]::MainWindow($processId)
if($window -eq [IntPtr]::Zero){throw 'Audio Share main dialog could not be identified.'}
$initialIcon=[TrayRecoveryTest]::HasIcon($window)
if($ProbeOnly){[PSCustomObject]@{ProcessId=$processId;HasIcon=$initialIcon;Listening=($listenerBefore -gt 0)}|ConvertTo-Json -Compress;exit}
if(-not $AllowIconRemoval){throw 'This regression test removes only the app notification icon. Pass -AllowIconRemoval deliberately.'}
if(-not $initialIcon){throw 'Expected an existing icon before simulating Explorer icon loss.'}
if(@(Get-NetTCPConnection -OwningProcess $processId -State Established -ErrorAction SilentlyContinue).Count){throw 'A streaming client is connected; defer the regression test.'}
if(-not [TrayRecoveryTest]::RemoveIcon($window)){throw 'Could not simulate tray icon loss; no valid regression result.'}
if([TrayRecoveryTest]::HasIcon($window)){throw 'Icon was not removed; no valid regression result.'}
if(-not [TrayRecoveryTest]::SendTaskbarCreated($window)){throw 'Could not deliver Explorer restart notification.'}
$restored=$false
for($i=0;$i -lt 30;$i++){if([TrayRecoveryTest]::HasIcon($window)){$restored=$true;break};Start-Sleep -Milliseconds 100}
$current=Get-Process -Id $processId -ErrorAction Stop
$listenersAfter=@(Get-NetTCPConnection -OwningProcess $processId -State Listen -ErrorAction SilentlyContinue).Count
$sameConfig=if($configHash){(Get-FileHash $config -Algorithm SHA256).Hash -eq $configHash}else{$true}
$result=[PSCustomObject]@{IconRestored=$restored;SameProcess=($current.Path -eq $initialPath);ServerStillListening=($listenerBefore -eq $listenersAfter -and $listenersAfter -gt 0);ConfigUnchanged=$sameConfig;ProcessId=$processId;Simulation='App icon removed, then actual TaskbarCreated message delivered; Explorer and server were not restarted.'}
$result|ConvertTo-Json -Compress
if(-not $restored -or -not $result.SameProcess -or -not $result.ServerStillListening -or -not $sameConfig){exit 1}
