# Removes the changes of the Firebar setup from Firefox.
#
# Run it with this command in Windows PowerShell or PowerShell 7:
#   irm https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.ps1 | iex
#
# https://github.com/podratics/firebar-setup lists each change.
#
# The braces keep the functions out of your PowerShell window after the script ends.

& {
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

# A test sets this variable to use other folders in place of the real folders of Firefox. A semicolon separates them.
$FirefoxDirVariable = 'FIREBAR_SETUP_FIREFOX_DIR'

# The preference of Firefox that hides its bookmarks toolbar.
$BookmarksPreference = 'browser.toolbars.bookmarks.visibility'

# What the installation sets in user.js, in order, with the values as user.js has them.
$Preferences = @(
  @{ Name = 'sidebar.verticalTabs'; Value = 'true' }
  @{ Name = 'sidebar.visibility'; Value = '"hide-sidebar"' }
  @{ Name = $BookmarksPreference; Value = '"never"' }
  @{ Name = 'toolkit.legacyUserProfileCustomizations.stylesheets'; Value = 'true' }
)

# The marks around the lines in user.js, and the mark of a line that keeps an earlier value of a preference.
$BlockStart = '// firebar chrome:install start'
$BlockEnd = '// firebar chrome:install end'
$CreatedFile = ', created this file'
$BeforeMark = '// before: '
$Block = [regex]'// firebar chrome:install start(, created this file)?\r?\n([\s\S]*?)// firebar chrome:install end(?:\r?\n)?'

# The line that loads the styles in userChrome.css.
$Import = [regex]'@import url\("firebar\.css"\); /\* firebar chrome:install([^*]*)\*/(?:\r?\n)?'

# A text in quotes, one preference line, and one shortcut of customKeys.json.
$Quoted = '"[^"\\]*(?:\\[\s\S][^"\\]*)*"'
$PreferenceLine = [regex]('(?m)^[ \t]*user_pref\(\s*"([^"]+)"\s*,\s*(true|false|-?[0-9]+|' + $Quoted + ')\s*\)')
$Space = '[ \t\r\n]*'
$KeyPart = $Quoted + $Space + ':' + $Space + $Quoted
$ShortcutText = "($Quoted)" + $Space + ':' + $Space + '\{' + $Space +
  "((?:$KeyPart(?:$Space,$Space$KeyPart)*)?)" + $Space + '\}'
$Shortcut = [regex]$ShortcutText
$KnownCustomKeys = [regex]('\A' + $Space + '\{' + $Space +
  "(?:$ShortcutText(?:$Space,$Space$ShortcutText)*)?" + $Space + '\}' + $Space + '\z')

# The shortcut "New Tab" of Firefox.
$NewTabKey = '"key_newNavigatorTab"'

# This encoding keeps each byte of a file, whatever its real encoding is.
$Latin1 = [Text.Encoding]::GetEncoding(28591)

# Reads a file in the folder of a profile, or returns $null when the file does not exist.
function Read-ProfileFile($Dir, $Path) {
  $fullPath = [IO.Path]::Combine($Dir, $Path)
  if (-not [IO.File]::Exists($fullPath)) { return $null }
  return $Latin1.GetString([IO.File]::ReadAllBytes($fullPath))
}

# Returns the line ending that a text uses.
function Get-LineEnding($Text) {
  if ($Text.Contains("`r`n")) { return "`r`n" }
  return "`n"
}

# Returns the error that Windows or this script gave, without the ones that PowerShell puts around it.
function Get-InnerException($ErrorRecord) {
  $exception = $ErrorRecord.Exception
  while ($exception.InnerException) { $exception = $exception.InnerException }
  return $exception
}

# Lists the folders where Firefox keeps its list of profiles.
function Get-FirefoxDirs {
  $dir = [Environment]::GetEnvironmentVariable($FirefoxDirVariable)
  if ($null -ne $dir) {
    if ($dir -eq '') { throw "The variable $FirefoxDirVariable is empty." }
    return $dir.Split(';')
  }
  if (-not $env:APPDATA) { throw 'The variable APPDATA is empty. This script is for Windows.' }
  [IO.Path]::Combine($env:APPDATA, 'Mozilla', 'Firefox')
  # Windows gives the Firefox of the Microsoft Store a folder of its own
  if ($env:LOCALAPPDATA) {
    [IO.Path]::Combine($env:LOCALAPPDATA, 'Packages\Mozilla.Firefox_n80bbvh6b1yt2\LocalCache\Roaming\Mozilla\Firefox')
  }
}

# Lists the profiles in the profiles.ini of a folder. Each one has a name and a folder.
function Get-ListedProfiles($Root) {
  $iniPath = [IO.Path]::Combine($Root, 'profiles.ini')
  if (-not [IO.File]::Exists($iniPath)) { return }
  $sections = New-Object Collections.Specialized.OrderedDictionary
  $current = $null
  foreach ($line in ([IO.File]::ReadAllText($iniPath) -split '[\r\n]+')) {
    if ($line -match '^\s*\[') {
      $current = $null
      if ($line -cmatch '^[ \t]*\[(Profile[0-9]+)\][ \t]*$') {
        $current = $Matches[1]
        if (-not $sections.Contains($current)) { $sections.Add($current, @{}) }
      }
    } elseif ($null -ne $current -and $line -match '^[ \t]*([^#;=][^=]*)=(.*)$') {
      $sections[$current][$Matches[1]] = $Matches[2]
    }
  }
  foreach ($section in $sections.Values) {
    if (-not $section.ContainsKey('Path')) { continue }
    $dir = $section['Path']
    if ($section['IsRelative'] -eq '1') { $dir = [IO.Path]::Combine($Root, $dir.Replace('/', '\')) }
    $name = $section['Path']
    if ($section.ContainsKey('Name')) { $name = $section['Name'] }
    @{ Name = $name; Dir = $dir }
  }
}

# Lists the folders in the folder where Firefox creates its profiles. The profile selector of Firefox does not write its
# profiles to profiles.ini. A folder that is not a profile has no list of add-ons, so the script never changes it.
function Get-ProfileFolders($Root) {
  $parent = [IO.Path]::Combine($Root, 'Profiles')
  if (-not [IO.Directory]::Exists($parent)) { return }
  foreach ($dir in ([IO.Directory]::GetDirectories($parent) | Sort-Object)) {
    @{ Name = [IO.Path]::GetFileName($dir); Dir = $dir }
  }
}

# Lists every profile of this person whose folder exists, once.
function Get-FirefoxProfiles {
  # The names in this table ignore the case, as the paths of Windows do
  $knownDirs = @{}
  $profiles = @(foreach ($root in Get-FirefoxDirs) {
    foreach ($firefoxProfile in @(Get-ListedProfiles $root) + @(Get-ProfileFolders $root)) {
      if (-not [IO.Directory]::Exists($firefoxProfile.Dir)) { continue }
      $firefoxProfile.Dir = [IO.Path]::GetFullPath($firefoxProfile.Dir).TrimEnd('\')
      if ($knownDirs.ContainsKey($firefoxProfile.Dir)) { continue }
      $knownDirs[$firefoxProfile.Dir] = $true
      $firefoxProfile
    }
  })
  # The name of a profile folder starts with random letters. The same name in two places is one profile, which the Firefox
  # of the Microsoft Store took from another Firefox: it keeps only its own changes in its folder.
  $folderNames = @($profiles | ForEach-Object { [IO.Path]::GetFileName($_.Dir) })
  foreach ($firefoxProfile in $profiles) {
    $folderName = [IO.Path]::GetFileName($firefoxProfile.Dir)
    $firefoxProfile.IsShared = @($folderNames | Where-Object { $_ -eq $folderName }).Count -gt 1
    $firefoxProfile
  }
}

# Stops the work on a profile that Firefox uses. Firefox opens the lock file for itself alone. The file stays after the end.
function Assert-FirefoxIsClosed($Dir) {
  $lockPath = [IO.Path]::Combine($Dir, 'parent.lock')
  if (-not [IO.File]::Exists($lockPath)) { return }
  try {
    [IO.File]::Open($lockPath, 'Open', 'ReadWrite', 'ReadWrite').Dispose()
  } catch {
    # 32 is the number of Windows for a file that another program uses
    if (((Get-InnerException $_).HResult -band 0xFFFF) -ne 32) { throw }
    throw 'Firefox is open with this profile. Close every window of Firefox, then run the same command again.'
  }
}

# Reads the preferences in a text by their names, in order. The last value of a name wins.
function Read-Preferences($Text) {
  $values = New-Object Collections.Specialized.OrderedDictionary
  foreach ($match in $PreferenceLine.Matches($Text)) {
    $values[$match.Groups[1].Value] = $match.Groups[2].Value
  }
  # The comma keeps PowerShell from splitting the list
  return , $values
}

# Reads the block of the installation in user.js: its preferences, its lines with earlier values, and whether the
# installation created the file. It returns $null without a block.
function Read-Block($Text) {
  $match = $Block.Match($Text)
  if (-not $match.Success) {
    if ($Text.Contains($BlockStart) -or $Text.Contains($BlockEnd)) {
      throw "user.js has only one of the lines `"$BlockStart`" and `"$BlockEnd`". Delete it, then try again."
    }
    return $null
  }
  $lines = $match.Groups[2].Value
  return @{
    HasCreatedFile = $match.Groups[1].Success
    Preferences = Read-Preferences $lines
    Before = @([regex]::Matches($lines, '(?m)^// before: ([^\r\n]*)') | ForEach-Object { $_.Groups[1].Value })
  }
}

# Lists the shortcuts of a customKeys.json. The keys are empty for a cleared shortcut.
function Get-Shortcuts($Text) {
  foreach ($match in $Shortcut.Matches($Text)) {
    @{ Id = $match.Groups[1].Value; Keys = $match.Groups[2].Value }
  }
}

# Writes shortcuts as Firefox does, without spaces between the parts.
function Format-Shortcuts($Shortcuts) {
  $parts = @($Shortcuts | ForEach-Object { $_.Id + ':{' + $_.Keys + '}' })
  return [regex]::Replace('{' + ($parts -join ',') + '}', "($Quoted)|[ \t\r\n]+", '$1')
}

# Applies the changes that differ from the files, after it copied the existing files to a backup folder. Each change has a
# path, a text ($null deletes the file), and a description. It prints each change, and returns their number.
function Update-Profile($Dir, $Changes) {
  $pending = @(foreach ($change in $Changes) {
    $current = Read-ProfileFile $Dir $change.Path
    # `Equals` of an object keeps the difference between $null and an empty text
    if (-not [object]::Equals($current, $change.Text)) {
      @{
        Path = [IO.Path]::Combine($Dir, $change.Path)
        Text = $change.Text
        Current = $current
        Description = $change.Description
      }
    }
  })
  $existing = @($pending | Where-Object { $null -ne $_.Current })
  $backup = $null
  if ($existing.Count -gt 0) {
    $time = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH-mm-ss', [Globalization.CultureInfo]::InvariantCulture)
    $number = 1
    while ([IO.Directory]::Exists([IO.Path]::Combine($Dir, 'firebar-backups', "$time-$number"))) { $number++ }
    $backup = "firebar-backups\$time-$number"
    $backupDir = [IO.Path]::Combine($Dir, $backup)
    [void][IO.Directory]::CreateDirectory($backupDir)
    foreach ($change in $existing) {
      $copyPath = [IO.Path]::Combine($backupDir, [IO.Path]::GetFileName($change.Path))
      [IO.File]::WriteAllBytes($copyPath, $Latin1.GetBytes($change.Current))
    }
  }
  foreach ($change in $pending) {
    if ($null -eq $change.Text) {
      [IO.File]::Delete($change.Path)
    } else {
      [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($change.Path))
      [IO.File]::WriteAllBytes($change.Path, $Latin1.GetBytes($change.Text))
    }
    Write-Host "  - $($change.Description)"
  }
  if ($backup) { Write-Host "  - Copied the files as they were before to $backup." }
  return $pending.Count
}

# Runs the work on each profile. A profile that the script cannot change does not stop the others. It returns the number of
# profiles that did not work.
function Invoke-ForEachProfile($Work, $Profiles) {
  $failures = 0
  foreach ($firefoxProfile in $Profiles) {
    Write-Host ''
    Write-Host "Firefox profile `"$($firefoxProfile.Name)`" ($($firefoxProfile.Dir)):"
    try {
      if ($firefoxProfile.IsShared) {
        throw 'Two kinds of Firefox share this profile, so the script does not change it. Do the steps on the setup page.'
      }
      Assert-FirefoxIsClosed $firefoxProfile.Dir
      & $Work $firefoxProfile.Dir
    } catch {
      $failures++
      Write-Host "  Not finished. $((Get-InnerException $_).Message)"
    }
  }
  Write-Host ''
  return $failures
}

# Tells whether a profile has a change of the installation. A firebar.css that the person put there is not one.
function Test-HasInstallation($Dir) {
  $userChrome = "$(Read-ProfileFile $Dir 'chrome\userChrome.css')"
  $userJs = "$(Read-ProfileFile $Dir 'user.js')"
  return $Import.IsMatch($userChrome) -or $userJs.Contains($BlockStart) -or $userJs.Contains($BlockEnd) -or
    [IO.File]::Exists([IO.Path]::Combine($Dir, 'firebar-custom-keys.json')) -or
    [IO.Directory]::Exists([IO.Path]::Combine($Dir, 'firebar-package'))
}

# Reads a text in quotes, as the installation wrote it.
function ConvertFrom-QuotedText($Text) {
  return [regex]::Replace($Text.Substring(1, $Text.Length - 2), '\\(?:u([0-9a-fA-F]{4})|([\s\S]))', {
    param($escape)
    if ($escape.Groups[1].Success) { return [string][char][Convert]::ToInt32($escape.Groups[1].Value, 16) }
    switch -CaseSensitive ($escape.Groups[2].Value) {
      'b' { return "`b" }
      't' { return "`t" }
      'n' { return "`n" }
      'f' { return "`f" }
      'r' { return "`r" }
      default { return $_ }
    }
  })
}

# Removes the styles and the line that loads them. A file that the installation created goes too, when it is empty.
function Get-StyleRemovals($Dir) {
  $text = "$(Read-ProfileFile $Dir 'chrome\userChrome.css')"
  $match = $Import.Match($text)
  if (-not $match.Success) { return }
  $text = $text.Remove($match.Index, $match.Length)
  if ($text -eq '' -and $match.Groups[1].Value.Contains('created this file')) { $text = $null }
  @{ Path = 'chrome\firebar.css'; Text = $null; Description = 'Deleted the styles in chrome\firebar.css.' }
  @{
    Path = 'chrome\userChrome.css'
    Text = $text
    Description = 'Removed the line that loads the styles from chrome\userChrome.css.'
  }
}

# Removes the preferences from user.js, and gives each one its earlier value in prefs.js. Firefox copies the values of
# user.js to prefs.js, so without the second part its tabs would stay hidden.
function Get-PreferenceRemovals($Dir) {
  $text = "$(Read-ProfileFile $Dir 'user.js')"
  $installed = Read-Block $text
  if ($null -eq $installed) { return }
  $match = $Block.Match($text)
  $text = $text.Remove($match.Index, $match.Length)
  if ($text -eq '' -and $installed.HasCreatedFile) { $text = $null }
  @{ Path = 'user.js'; Text = $text; Description = 'Removed the settings from user.js.' }

  $values = $installed.Preferences
  $before = Read-Preferences ($installed.Before -join "`n")
  $ourNames = @($Preferences | ForEach-Object { $_.Name })
  $prefsJs = Read-ProfileFile $Dir 'prefs.js'
  if ($null -ne $prefsJs) {
    foreach ($name in $ourNames) {
      if (-not $values.Contains($name)) { continue }
      # A value that the person changed after the installation stays
      $line = [regex]::Escape("user_pref(`"$name`", $($values[$name]));")
      $found = [regex]::Match($prefsJs, "(?m)^$line(\r?\n|\z)")
      if (-not $found.Success) { continue }
      $earlierLine = ''
      if ($before.Contains($name)) { $earlierLine = "user_pref(`"$name`", $($before[$name]));$($found.Groups[1].Value)" }
      $prefsJs = $prefsJs.Remove($found.Index, $found.Length).Insert($found.Index, $earlierLine)
    }
    @{ Path = 'prefs.js'; Text = $prefsJs; Description = 'Restored the earlier settings in prefs.js.' }
  }
  $otherNames = @($values.Keys | Where-Object { $ourNames -cnotcontains $_ } | Sort-Object)
  if ($otherNames.Count -gt 0) {
    Write-Host "  - Firefox keeps these settings. Reset each one in about:config: $($otherNames -join ', ')"
  }
}

# Gives the shortcut "New Tab" back to Firefox. A shortcut that the person changed after the installation stays.
function Get-ShortcutRemovals($Dir) {
  $record = Read-ProfileFile $Dir 'firebar-custom-keys.json'
  if ($null -eq $record) { return }
  $text = Read-ProfileFile $Dir 'customKeys.json'
  $match = [regex]::Match($record, '\A\{(?:"originalText":(' + $Quoted + '),)?"writtenText":(' + $Quoted + ')\}\s*\z')
  $original = $null
  $written = $null
  if ($match.Groups[1].Success) { $original = ConvertFrom-QuotedText $match.Groups[1].Value }
  if ($match.Success) { $written = ConvertFrom-QuotedText $match.Groups[2].Value }
  if (-not $match.Success -or ($null -ne $text -and $text -cne $written -and -not $KnownCustomKeys.IsMatch($text))) {
    Write-Host '  - Did not change customKeys.json, because it has a form that this script does not know.'
    Write-Host '    Do this step yourself: open about:keyboard in Firefox, and reset the shortcut "New Tab".'
    return
  }
  $newText = $text
  if ($null -ne $text -and $text -ceq $written) {
    $newText = $original
  } elseif ($null -ne $text) {
    $shortcuts = @(Get-Shortcuts $text)
    $others = @($shortcuts | Where-Object { $_.Id -cne $NewTabKey })
    if (@($shortcuts | Where-Object { $_.Id -ceq $NewTabKey -and $_.Keys -eq '' }).Count -gt 0) {
      $newText = $null
      if ($others.Count -gt 0 -or $null -ne $original) { $newText = Format-Shortcuts $others }
    }
  }
  @{
    Path = 'customKeys.json'
    Text = $newText
    Description = 'Gave the shortcut "New Tab" back to Firefox in customKeys.json.'
  }
  @{
    Path = 'firebar-custom-keys.json'
    Text = $null
    Description = 'Deleted the saved shortcuts in firebar-custom-keys.json.'
  }
}

# Deletes a folder that has no files.
function Remove-EmptyDir($Dir) {
  if ([IO.Directory]::Exists($Dir) -and [IO.Directory]::GetFileSystemEntries($Dir).Length -eq 0) {
    [IO.Directory]::Delete($Dir)
  }
}

# Removes the installation from one profile. It reads everything before the first change.
function Uninstall-FromProfile($Dir) {
  $importLine = $Import.Match("$(Read-ProfileFile $Dir 'chrome\userChrome.css')")
  $changes = @(Get-StyleRemovals $Dir) + @(Get-PreferenceRemovals $Dir) + @(Get-ShortcutRemovals $Dir)
  [void](Update-Profile $Dir $changes)
  if ($importLine.Success -and $importLine.Groups[1].Value.Contains('created this folder')) {
    Remove-EmptyDir ([IO.Path]::Combine($Dir, 'chrome'))
  }
  $packageDir = [IO.Path]::Combine($Dir, 'firebar-package')
  if ([IO.Directory]::Exists($packageDir)) {
    foreach ($path in [IO.Directory]::GetFiles($packageDir, '*.xpi')) { [IO.File]::Delete($path) }
    Remove-EmptyDir $packageDir
    Write-Host '  - Deleted the package of Firebar in firebar-package.'
  }
  if ([IO.File]::Exists([IO.Path]::Combine($Dir, 'firebar-default-profile.json'))) {
    Write-Host '  - Firefox still opens this profile by default. To change that, open about:profiles.'
  }
}

try {
  $profiles = @(Get-FirefoxProfiles | Where-Object { Test-HasInstallation $_.Dir })
  if ($profiles.Count -eq 0) {
    Write-Host 'No Firefox profile on this computer has changes of the Firebar setup. Nothing changed.'
    return
  }
  $failures = Invoke-ForEachProfile ${function:Uninstall-FromProfile} $profiles
  if ($failures -lt $profiles.Count) {
    Write-Host 'Next: start Firefox. Firebar itself is still installed. To remove it, open about:addons.'
  }
} catch {
  Write-Host "The script stopped. $((Get-InnerException $_).Message)"
}
}
