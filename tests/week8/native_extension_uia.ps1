param([Parameter(Mandatory=$true)][ValidateSet('list','allow','invoke')][string]$Mode)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=New-Object System.Text.UTF8Encoding($false)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$windows=@(Get-Process chrome -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -like '*PGVN Native Extension QA*' })
if ($windows.Count -ne 1) { throw "Expected one QA browser window, found $($windows.Count)" }
$condition=New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty,$windows[0].Id)
$items=[System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)
if ($Mode -eq 'list') {
  $names=@($items | Where-Object { $_.Current.ControlType.ProgrammaticName -eq 'ControlType.MenuItem' } | ForEach-Object { $_.Current.Name })
  ConvertTo-Json -InputObject $names -Compress
} elseif ($Mode -eq 'allow') {
  $dialog=@($items | Where-Object { $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Window' -and $_.Current.Name -like '*PhishGuardVN*quyền*' })
  if ($dialog.Count -ne 1) { throw 'Expected one PhishGuardVN permission dialog' }
  $name=New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty,'Đọc và thay đổi dữ liệu của bạn trên phishguardvn-api.onrender.com')
  if (-not $dialog[0].FindFirst([System.Windows.Automation.TreeScope]::Descendants,$name)) { throw 'Permission dialog does not name the expected API host' }
  $name=New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty,'Cho phép')
  $button=$dialog[0].FindFirst([System.Windows.Automation.TreeScope]::Descendants,$name)
  if (-not $button) { throw 'Allow button not found' }
  $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
  'allowed expected HTTPS origin'
} else {
  $menu=@($items | Where-Object { $_.Current.ControlType.ProgrammaticName -eq 'ControlType.MenuItem' -and $_.Current.Name -eq 'Kiểm tra bằng PhishGuardVN' })
  if ($menu.Count -ne 1) { throw "Expected one native menu item, got $($menu.Count)" }
  $menu[0].GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
  'invoked native PhishGuardVN context menu'
}
