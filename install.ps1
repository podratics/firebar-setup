# Prepares Firefox for a person who has Firebar: hides the tabs of Firefox, and gives Firebar its shortcut.
#
# Run it with this command in Windows PowerShell or PowerShell 7:
#   irm https://raw.githubusercontent.com/podratics/firebar-setup/master/install.ps1 | iex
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

# The styles for the window of Firefox, which go to chrome\firebar.css in the profile.
$Stylesheet = @'
/*
 * Optional styles for the window of Firefox around the Firebar sidebar. The file is in the folder `chrome` of a profile,
 * where `userChrome.css` imports it.
 *
 * The styles of Firefox win over the ones of a user, so each declaration needs `!important`.
 *
 * Switches in about:config. An absent one is `false`, and a change applies at once:
 *   firebar.chrome.keepHeader      keeps the header of the sidebar panel
 *   firebar.chrome.keepBarAtButton leaves the Command Bar below its toolbar button, not in the middle of the window
 *   firebar.chrome.keepTabButtons  keeps the buttons of Firefox for its own tabs in the toolbar
 *   firebar.chrome.hoverReveal     hides the sidebar until the pointer reaches the edge of the window
 *   firebar.chrome.roundedContent  puts a gap and rounded corners around the page
 */

/* The header of the panel, which shows the name of the extension and a close button. */
@media not -moz-pref('firebar.chrome.keepHeader') {
  #sidebar-box[sidebarcommand='firebar_podratic_com-sidebar-action'] {
    > #sidebar-panel-header {
      display: none !important;
    }

    /* The page of the extension is now at the top of the panel, so it takes the rounded corners of the panel. */
    > .sidebar-browser-stack,
    > .sidebar-browser-stack > #sidebar {
      border-start-start-radius: inherit !important;
      border-start-end-radius: inherit !important;
    }
  }
}

/*
 * The launcher of Firefox, the column with its own tabs. With "Hide tabs and sidebar", Firefox lets its sidebar button and
 * its shortcut show the launcher, and it then shows next to Firebar with the same tabs. While Firebar is open, the
 * launcher stays hidden, so the button shows and hides only Firebar. While Firebar is closed, the launcher can show, so
 * the user can always open a sidebar from it.
 */
@media -moz-pref('sidebar.verticalTabs') and -moz-pref('sidebar.visibility', 'hide-sidebar') {
  :root:has(#sidebar-box[sidebarcommand='firebar_podratic_com-sidebar-action']:not([hidden])) {
    --firebar-launcher: hidden !important;

    #sidebar-container,
    #sidebar-launcher-splitter {
      display: none !important;
    }
  }
}

/* The launcher that Firefox hides itself. The sidebar at the edge of the window needs to know both cases. */
:root:has(#sidebar-container[hidden]) {
  --firebar-launcher: hidden !important;
}

/*
 * The buttons of Firefox that list its tabs and open a new one. With vertical tabs there is no tab strip, so Firefox puts
 * them in the navigation toolbar, where they repeat the sidebar of Firebar. The page that customizes the toolbar still
 * shows them, so the user can also remove them there.
 */
@media -moz-pref('sidebar.verticalTabs') and (not -moz-pref('firebar.chrome.keepTabButtons')) {
  :root:not([customizing]) {
    #alltabs-button,
    #new-tab-button {
      display: none !important;
    }
  }
}

/*
 * The Command Bar is the popup of the toolbar button. Firefox opens a popup below its anchor, and no style of the popup
 * can name a place in the window. So the anchor moves to the middle of the window while the Command Bar is open, and the
 * button draws its icon itself. The anchor is a part of the toolbar button, or of the extensions button when that menu
 * holds the toolbar button.
 */
@media not -moz-pref('firebar.chrome.keepBarAtButton') {
  :root:has(#customizationui-widget-panel [id*='firebar_podratic_com']) {
    /* The width of the page of the Command Bar and of its border, without the space for the shadow. */
    --firebar-bar-width: 642px;

    /*
     * Firefox moves this popup a little toward the edge of the window. The margin puts the border at the anchor. The
     * space for the shadow is not the same on each system.
     */
    #customizationui-widget-panel {
      margin-inline: calc(-1 * var(--panel-box-shadow-margin, 0px)) !important;
      /*
       * Firefox scales a popup up from the corner at its anchor, which is at the end of the Command Bar. The bar is in
       * the middle of the window, so it grows from the middle of its top edge.
       */
      --panel-animation-origin-x: 50% !important;
    }

    #firebar_podratic_com-BAP[open] > .toolbarbutton-badge-stack,
    #unified-extensions-button[open] > .toolbarbutton-icon {
      position: fixed !important;
      inset-block-start: 16vh !important;
      inset-inline-end: max(8px, calc(50vw - var(--firebar-bar-width) / 2)) !important;
      width: 1px !important;
      height: 1px !important;
      padding: 0 !important;
      /* Firefox closes a popup whose anchor is not visible, so the anchor stays visible and shows nothing. */
      opacity: 0 !important;
      pointer-events: none !important;
    }

    #firebar_podratic_com-BAP[open],
    #unified-extensions-button[open] {
      --firebar-button-image: url('chrome://mozapps/skin/extensions/extension.svg');

      &::before {
        content: '' !important;
        width: calc(16px + 2 * var(--toolbarbutton-inner-padding, 8px)) !important;
        height: calc(16px + 2 * var(--toolbarbutton-inner-padding, 8px)) !important;
        border-radius: var(--toolbarbutton-border-radius, 4px) !important;
        background-color: var(--toolbarbutton-active-background, transparent) !important;
        background-image: var(--firebar-button-image) !important;
        background-position: center !important;
        background-repeat: no-repeat !important;
        background-size: 16px !important;
        fill: currentColor !important;
        -moz-context-properties: fill !important;
      }
    }

    #firebar_podratic_com-BAP[open] {
      --firebar-button-image: var(--webextension-toolbar-image);
    }
  }
}

/*
 * The sidebar that opens at the edge of the window, over the page. When the user shows the native launcher, that edge
 * belongs to it, and the panel stays a column. The panel moves with a transform and keeps its width, because Firefox
 * saves each change of the width.
 */
@media -moz-pref('firebar.chrome.hoverReveal') {
  @container style(--firebar-launcher: hidden) {
    #sidebar-box[sidebarcommand='firebar_podratic_com-sidebar-action'] {
      /* The strip at the edge of the window that opens the sidebar. */
      --firebar-hot-zone: 4px;
      --firebar-open-delay: 80ms;
      --firebar-close-delay: 250ms;
      --firebar-slide-duration: 180ms;
      --firebar-hidden-position: -100%;

      position: absolute !important;
      inset-block: 0 !important;
      inset-inline: 0 auto !important;
      /* Firefox adds a gap for a column on the right. */
      padding: 0 !important;
      z-index: var(--browser-area-z-index-sidebar-expand-on-hover, 4) !important;
      transform: translateX(var(--firebar-hidden-position)) !important;
      transition:
        transform var(--firebar-slide-duration) cubic-bezier(0.2, 0, 0, 1) var(--firebar-close-delay),
        box-shadow var(--firebar-slide-duration) linear var(--firebar-close-delay) !important;
      /* Firefox animates a panel that opens as a column. This one does not move the page. */
      view-transition-name: none !important;

      /* The scrollbar of the page is at this edge, so the strip covers less of it. */
      &[sidebar-positionend] {
        --firebar-hot-zone: 2px;
        --firebar-hidden-position: 100%;

        inset-inline: auto 0 !important;
      }

      &:-moz-locale-dir(rtl) {
        --firebar-hidden-position: 100%;
      }

      &[sidebar-positionend]:-moz-locale-dir(rtl) {
        --firebar-hidden-position: -100%;
      }

      /* The strip is a part of the panel, so the pointer on the strip is on the panel. */
      &::before {
        content: '' !important;
        position: absolute !important;
        inset-block: 0 !important;
        inset-inline: 100% auto !important;
        width: var(--firebar-hot-zone) !important;
      }

      &[sidebar-positionend]::before {
        inset-inline: auto 100% !important;
      }

      /* The menu of the sidebar belongs to the document in the panel, so the pointer on the menu is on the panel too. */
      &:hover {
        transform: none !important;
        transition-delay: var(--firebar-open-delay) !important;
        box-shadow: 0 0 24px rgb(0 0 0 / 0.35) !important;
      }

      @media (prefers-reduced-motion: reduce) {
        --firebar-slide-duration: 0s;
      }

      /* The splitter sizes a column. The user turns the switch off to change the width. */
      & + #sidebar-splitter {
        display: none !important;
      }
    }
  }
}

/* The page reaches the edge of the window, so it has no border and no rounded corner there. */
@media -moz-pref('firebar.chrome.hoverReveal') and (not -moz-pref('firebar.chrome.roundedContent')) {
  @container style(--firebar-launcher: hidden) {
    #sidebar-box[sidebarcommand='firebar_podratic_com-sidebar-action']:not([hidden])
      ~ #tabbrowser-tabbox
      > #tabbrowser-tabpanels
      > :not(.split-view-panel)
      .browserContainer {
      border-inline-width: 0 !important;
      border-start-start-radius: 0 !important;
      border-start-end-radius: 0 !important;
    }
  }
}

/* The gap and the rounded corners around the page, while the sidebar is open. */
@media -moz-pref('firebar.chrome.roundedContent') {
  :root:not([inDOMFullscreen], [inFullscreen])
    #sidebar-box[sidebarcommand='firebar_podratic_com-sidebar-action']:not([hidden])
    ~ #tabbrowser-tabbox {
    margin: 0 8px 8px !important;

    /* The splitter between the sidebar and the page is 4 px wide. */
    @media not -moz-pref('firebar.chrome.hoverReveal') {
      margin-inline-start: 4px !important;

      &[sidebar-positionend] {
        margin-inline: 8px 4px !important;
      }
    }

    > #tabbrowser-tabpanels > :not(.split-view-panel) .browserContainer {
      border: none !important;
      border-radius: 8px !important;
      overflow: clip !important;
    }
  }
}
'@.Replace("`r`n", "`n") + "`n"

# Tells whether a profile has Firebar. Firefox lists its add-ons in extensions.json.
function Test-HasFirebar($Dir) {
  $text = Read-ProfileFile $Dir 'extensions.json'
  return $null -ne $text -and [regex]::IsMatch($text, '"id"\s*:\s*"firebar@podratic\.com"')
}

# Adds the line that loads the styles to the start of userChrome.css, because CSS ignores an import after another rule.
function Get-StyleChanges($Dir) {
  $userChrome = Read-ProfileFile $Dir 'chrome\userChrome.css'
  $text = "$userChrome"
  if (-not $Import.IsMatch($text)) {
    $created = ''
    if ($null -eq $userChrome) { $created += ', created this file' }
    if (-not [IO.Directory]::Exists([IO.Path]::Combine($Dir, 'chrome'))) { $created += ', created this folder' }
    # A byte order mark and a @charset rule stay first
    $start = [regex]::Match($text, '\A(?:\u00EF\u00BB\u00BF)?(?:@charset "[^"]*";(?:\r?\n)?)?').Value
    $line = "@import url(`"firebar.css`"); /* firebar chrome:install$created */$(Get-LineEnding $text)"
    $text = $start + $line + $text.Substring($start.Length)
  }
  @{
    Path = 'chrome\firebar.css'
    Text = $Stylesheet
    Description = 'Wrote the styles to chrome\firebar.css. They hide the header of the Firebar sidebar.'
  }
  @{
    Path = 'chrome\userChrome.css'
    Text = $text
    Description = 'Added a line to chrome\userChrome.css. It loads the styles.'
  }
}

# Adds the preferences to user.js. The earlier value of each one stays in a comment, for the removal.
function Get-PreferenceChange($Dir) {
  $userJs = Read-ProfileFile $Dir 'user.js'
  $text = "$userJs"
  $installed = Read-Block $text
  $hasCreatedFile = $null -eq $userJs
  $values = New-Object Collections.Specialized.OrderedDictionary
  $before = @()
  if ($null -ne $installed) {
    $hasCreatedFile = $installed.HasCreatedFile
    $values = $installed.Preferences
    $before = $installed.Before
  }
  $earlier = Read-Preferences "$(Read-ProfileFile $Dir 'prefs.js')"
  $own = Read-Preferences ($Block.Replace($text, ''))
  $toolbar = $earlier[$BookmarksPreference]
  if ($own.Contains($BookmarksPreference)) { $toolbar = $own[$BookmarksPreference] }

  foreach ($preference in $Preferences) {
    $name = $preference.Name
    if (-not $values.Contains($name)) {
      # A person who always shows the bookmarks toolbar uses it
      if ($name -eq $BookmarksPreference -and $toolbar -eq '"always"') {
        Write-Host '  - Kept the bookmarks toolbar, because you set Firefox to always show it.'
        continue
      }
      if ($earlier.Contains($name)) { $before += "user_pref(`"$name`", $($earlier[$name]));" }
    }
    $values[$name] = $preference.Value
  }

  $firstLine = $BlockStart
  if ($hasCreatedFile) { $firstLine += $CreatedFile }
  $lines = @($firstLine)
  foreach ($line in $before) { $lines += "$BeforeMark$line" }
  foreach ($name in $values.Keys) { $lines += "user_pref(`"$name`", $($values[$name]));" }
  $lines += $BlockEnd
  $lineEnding = Get-LineEnding $text
  $newBlock = ($lines -join $lineEnding) + $lineEnding

  $match = $Block.Match($text)
  if ($match.Success) {
    $text = $text.Remove($match.Index, $match.Length).Insert($match.Index, $newBlock)
  } else {
    $text += $newBlock
  }
  $toolbarText = ''
  if ($values.Contains($BookmarksPreference)) { $toolbarText = ' and its bookmarks toolbar' }
  @{
    Path = 'user.js'
    Text = $text
    Description = "Added settings to user.js. They hide the tabs of Firefox$toolbarText, and let Firefox load the styles."
  }
}

# Writes a text in quotes, as JSON has it.
function ConvertTo-QuotedText($Text) {
  $builder = New-Object Text.StringBuilder
  foreach ($character in $Text.ToCharArray()) {
    $code = [int]$character
    $part = switch ($code) {
      8 { '\b' }
      9 { '\t' }
      10 { '\n' }
      12 { '\f' }
      13 { '\r' }
      34 { '\"' }
      92 { '\\' }
      default { if ($code -lt 32) { '\u{0:x4}' -f $code } else { [string]$character } }
    }
    [void]$builder.Append($part)
  }
  return '"' + $builder.ToString() + '"'
}

# Clears the shortcut "New Tab" of Firefox in customKeys.json, and keeps the earlier text for the removal.
function Get-ShortcutChanges($Dir) {
  $text = Read-ProfileFile $Dir 'customKeys.json'
  $shortcuts = @()
  $original = ''
  if ($null -ne $text) {
    if (-not $KnownCustomKeys.IsMatch($text)) {
      Write-Host '  - Did not change customKeys.json, because it has a form that this script does not know.'
      Write-Host '    Do this step yourself: open about:keyboard in Firefox, and clear the shortcut "New Tab".'
      return
    }
    $shortcuts = @(Get-Shortcuts $text)
    $original = '"originalText":' + (ConvertTo-QuotedText $text) + ','
  }
  # The person or an earlier run already cleared or moved the shortcut
  if (@($shortcuts | Where-Object { $_.Id -ceq $NewTabKey }).Count -gt 0) { return }
  $newText = Format-Shortcuts ($shortcuts + @{ Id = $NewTabKey; Keys = '' })
  @{
    Path = 'firebar-custom-keys.json'
    Text = '{' + $original + '"writtenText":' + (ConvertTo-QuotedText $newText) + '}'
    Description = 'Saved the earlier shortcuts in firebar-custom-keys.json, for the removal.'
  }
  @{
    Path = 'customKeys.json'
    Text = $newText
    Description = 'Cleared the shortcut "New Tab" of Firefox in customKeys.json, so that Ctrl+T opens Firebar.'
  }
}

# Prepares one profile. It reads everything before the first change.
function Install-InProfile($Dir) {
  $changes = @(Get-StyleChanges $Dir) + @(Get-PreferenceChange $Dir) + @(Get-ShortcutChanges $Dir)
  if ((Update-Profile $Dir $changes) -eq 0) {
    Write-Host '  Nothing to change. Everything is already set up.'
  }
}

try {
  $profiles = @(Get-FirefoxProfiles | Where-Object { Test-HasFirebar $_.Dir })
  if ($profiles.Count -eq 0) {
    Write-Host 'No Firefox profile on this computer has Firebar. Nothing changed.'
    Write-Host 'Install Firebar in Firefox, then run this command again.'
    return
  }
  $failures = Invoke-ForEachProfile ${function:Install-InProfile} $profiles
  if ($failures -lt $profiles.Count) {
    Write-Host 'Next: start Firefox. It reads the changes when it starts.'
  }
  Write-Host 'To remove the changes later, close Firefox and run this command:'
  Write-Host '  irm https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.ps1 | iex'
} catch {
  Write-Host "The script stopped. $((Get-InnerException $_).Message)"
}
}
