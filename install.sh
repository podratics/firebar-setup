#!/bin/sh
#
# Prepares Firefox for a person who has Firebar: hides the tabs of Firefox, and gives Firebar its shortcut.
#
# Save this file, read it, and run it with `sh`. Or download and run it with one command.
#   macOS: curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/install.sh | sh
#   Linux: if command -v curl >/dev/null; then curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/install.sh; else wget -qO- https://raw.githubusercontent.com/podratics/firebar-setup/master/install.sh; fi | sh
#
# https://github.com/podratics/firebar-setup lists each change.
#
# The work is done by the Perl program below, because macOS and most Linux systems have Perl. The function runs in the last
# line, so a download that stops in the middle does nothing.

firebar_setup() {
  if ! command -v perl > /dev/null 2>&1; then
    echo 'This script needs Perl, and this computer does not have it. Nothing changed.' >&2
    echo 'Do the steps on the setup page of Firebar instead.' >&2
    return 1
  fi
  PERL_BADLANG=0 perl - <<'FIREBAR_PERL'
use strict;
use warnings;

$| = 1;

# A test sets this variable to use other folders in place of the real folders of Firefox. A semicolon separates them.
my $FIREFOX_DIR_VARIABLE = 'FIREBAR_SETUP_FIREFOX_DIR';

# The preference of Firefox that hides its bookmarks toolbar.
my $BOOKMARKS_PREFERENCE = 'browser.toolbars.bookmarks.visibility';

# What the installation sets in user.js, in order, with the values as user.js has them.
my @PREFERENCES = (
  ['sidebar.verticalTabs', 'true'],
  ['sidebar.visibility', '"hide-sidebar"'],
  [$BOOKMARKS_PREFERENCE, '"never"'],
  ['toolkit.legacyUserProfileCustomizations.stylesheets', 'true'],
);

# The marks around the lines in user.js, and the mark of a line that keeps an earlier value of a preference.
my $BLOCK_START = '// firebar chrome:install start';
my $BLOCK_END = '// firebar chrome:install end';
my $CREATED_FILE = ', created this file';
my $BEFORE_MARK = '// before: ';
my $BLOCK = qr{// firebar chrome:install start(, created this file)?\r?\n(.*?)// firebar chrome:install end(?:\r?\n)?}s;

# The line that loads the styles in userChrome.css.
my $IMPORT = qr{\@import url\("firebar\.css"\); /\* firebar chrome:install([^*]*)\*/(?:\r?\n)?};

# A text in quotes, one preference line, and one shortcut of customKeys.json.
my $QUOTED = qr/"[^"\\]*(?:\\.[^"\\]*)*"/s;
my $PREFERENCE = qr/user_pref\(\s*"([^"]+)"\s*,\s*(true|false|-?\d+|$QUOTED)\s*\)/;
my $SPACE = qr/[ \t\r\n]*/;
my $KEY_PART = qr/$QUOTED$SPACE:$SPACE$QUOTED/;
my $SHORTCUT = qr/($QUOTED)$SPACE:$SPACE\{$SPACE((?:$KEY_PART(?:$SPACE,$SPACE$KEY_PART)*)?)$SPACE\}/;

# The shortcut "New Tab" of Firefox.
my $NEW_TAB_KEY = '"key_newNavigatorTab"';

# Prints a line.
sub say_line {
  print join('', @_), "\n";
}

# Stops with the reason why the system refused an action on a file or a folder. macOS keeps the folder of Firefox from every
# other app until the person allows it, and it shows no question: the action fails with EPERM.
sub stop_for_refusal {
  my ($action) = @_;
  my ($reason, $is_blocked_by_macos) = ("$!", $^O eq 'darwin' && $!{EPERM});
  die "Cannot $action: $reason\n" unless $is_blocked_by_macos;
  die join "\n", (
    "Cannot $action: $reason",
    '',
    'macOS does not let this terminal app use the files of Firefox. To allow it:',
    '  1. Open System Settings > Privacy & Security > Files & Folders.',
    '  2. Find the app where you ran this command, such as Terminal, and turn on "Firefox.app" below it.',
    '  3. Quit the terminal app, open it again, and run the same command.',
    'The setup page of Firebar has pictures of these steps. You can turn the switch off again after that.',
    '',
  );
}

# Reads the bytes of a file, or returns undef when the file does not exist.
sub read_file {
  my ($path) = @_;
  return undef unless -e $path;
  open(my $handle, '<:raw', $path) or stop_for_refusal("read $path");
  local $/;
  my $text = <$handle>;
  close($handle);
  return defined $text ? $text : '';
}

# Writes the bytes of a file.
sub write_file {
  my ($path, $text) = @_;
  open(my $handle, '>:raw', $path) or stop_for_refusal("write $path");
  print {$handle} $text or stop_for_refusal("write $path");
  close($handle) or stop_for_refusal("write $path");
}

# Creates a folder, unless it exists.
sub create_dir {
  my ($dir) = @_;
  -d $dir or mkdir($dir) or stop_for_refusal("create $dir");
}

# Tells whether two texts are the same. Both can be undef.
sub is_same {
  my ($left, $right) = @_;
  return !defined $left && !defined $right if !defined $left || !defined $right;
  return $left eq $right;
}

# Returns the line ending that a text uses.
sub get_line_ending {
  return $_[0] =~ /\r\n/ ? "\r\n" : "\n";
}

# Lists the folders where Firefox keeps its list of profiles.
sub list_firefox_dirs {
  if (exists $ENV{$FIREFOX_DIR_VARIABLE}) {
    die "The variable $FIREFOX_DIR_VARIABLE is empty.\n" if $ENV{$FIREFOX_DIR_VARIABLE} eq '';
    return split /;/, $ENV{$FIREFOX_DIR_VARIABLE};
  }
  my $home = $ENV{HOME};
  die "The variable HOME is empty, so the script cannot find Firefox.\n" if !defined $home || $home eq '';
  return ("$home/Library/Application Support/Firefox") if $^O eq 'darwin';
  my $config = $ENV{XDG_CONFIG_HOME};
  $config = "$home/.config" if !defined $config || $config !~ m{^/};
  return (
    "$home/.mozilla/firefox",
    "$config/mozilla/firefox",
    "$home/snap/firefox/common/.mozilla/firefox",
    "$home/.var/app/org.mozilla.firefox/.mozilla/firefox",
  );
}

# Lists the profiles in the profiles.ini of a folder. Each one has a name and a folder.
sub list_profiles_in {
  my ($root) = @_;
  my $text = read_file("$root/profiles.ini");
  return () unless defined $text;
  my (@names, %sections, $current);
  for my $line (split /[\r\n]+/, $text) {
    if ($line =~ /^\s*\[/) {
      $current = $line =~ /^[ \t]*\[(Profile\d+)\][ \t]*$/ ? $1 : undef;
      push @names, $current if defined $current && !exists $sections{$current};
      $sections{$current} ||= {} if defined $current;
    } elsif (defined $current && $line =~ /^[ \t]*([^#;=][^=]*)=(.*)$/) {
      $sections{$current}{$1} = $2;
    }
  }
  my @profiles;
  for my $section (@sections{@names}) {
    my $path = $section->{Path};
    next unless defined $path;
    my $is_relative = defined $section->{IsRelative} && $section->{IsRelative} eq '1';
    push @profiles, {
      name => defined $section->{Name} ? $section->{Name} : $path,
      dir => $is_relative ? "$root/$path" : $path,
    };
  }
  return @profiles;
}

# Lists the folders in the folder where Firefox creates its profiles. The profile selector of Firefox does not write its
# profiles to profiles.ini. A folder that is not a profile has no list of add-ons, so the script never changes it.
sub list_profile_folders {
  my ($root) = @_;
  my $parent = $^O eq 'darwin' ? "$root/Profiles" : $root;
  my $handle;
  if (!opendir($handle, $parent)) {
    return () if $!{ENOENT} || $!{ENOTDIR};
    stop_for_refusal("read $parent");
  }
  my @names = sort grep { !/^\.\.?$/ } readdir $handle;
  closedir($handle);
  return map { { name => $_, dir => "$parent/$_" } } @names;
}

# Returns the identity of a folder, which is the same for each path to it.
sub get_folder_id {
  return join ':', (stat($_[0]))[0, 1];
}

# Lists every profile of this person whose folder exists, once.
sub list_profiles {
  my %is_known;
  return grep { -d $_->{dir} && !$is_known{get_folder_id($_->{dir})}++ }
    map { (list_profiles_in($_), list_profile_folders($_)) } list_firefox_dirs();
}

# Reads the answer of `lsof -t` for a lock file: its exit code, and the processes that have the file open. It ends with 1 and
# prints nothing when no process has. Every other answer can hide a running Firefox, so it counts as open.
sub is_open_answer {
  my ($exit_code, @processes) = @_;
  return $exit_code != 1 || @processes > 0;
}

# Tells whether a Firefox runs on a profile. The lock file stays after the end of Firefox, without the lock.
sub is_firefox_open {
  my ($dir) = @_;
  my $lock_path = "$dir/.parentlock";
  return 0 unless -e $lock_path;
  if ($^O eq 'darwin') {
    open(my $list, '-|', '/usr/sbin/lsof', '-t', $lock_path) or die "Cannot tell whether Firefox is open: $!\n";
    my @processes = <$list>;
    close($list);
    # A signal that ended the program is in the lower bits
    return is_open_answer($? & 127 ? -1 : $? >> 8, @processes);
  }
  my $inode = (stat($lock_path))[1];
  my $locks = read_file('/proc/locks');
  die "Cannot tell whether Firefox is open, because /proc/locks does not exist.\n" unless defined $locks;
  return scalar grep { / POSIX / && /:\Q$inode\E\s/ } split /\n/, $locks;
}

# Stops the work on a profile that the script must not change now.
sub check_profile {
  my ($dir) = @_;
  if (is_firefox_open($dir)) {
    # On macOS, Firefox stays open without a window
    my $step = $^O eq 'darwin' ? 'Quit Firefox with Command+Q' : 'Close every window of Firefox';
    die "Firefox is open with this profile. $step, then run the same command again.\n";
  }
  # Files of root in the folder of a person would stop Firefox from saving its settings
  die "The folder belongs to another user. Run the command as that user, without sudo.\n" unless -o $dir;
}

# Reads the preferences in a text as [name, value] pairs, in order. The last value of a name wins.
sub parse_preferences {
  my ($text) = @_;
  my (@names, %values);
  while ($text =~ /^[ \t]*$PREFERENCE/mg) {
    push @names, $1 unless exists $values{$1};
    $values{$1} = $2;
  }
  return map { [$_, $values{$_}] } @names;
}

# Reads the block of the installation in user.js: its preferences, its lines with earlier values, and whether the
# installation created the file. It returns undef without a block.
sub read_block {
  my ($text) = @_;
  if ($text !~ $BLOCK) {
    if (index($text, $BLOCK_START) >= 0 || index($text, $BLOCK_END) >= 0) {
      die "user.js has only one of the lines \"$BLOCK_START\" and \"$BLOCK_END\". Delete it, then try again.\n";
    }
    return undef;
  }
  my ($created, $lines) = ($1, $2);
  return {
    has_created_file => defined $created,
    preferences => [parse_preferences($lines)],
    before => [$lines =~ m{^// before: ([^\r\n]*)}mg],
  };
}

# Tells whether a customKeys.json has only the form that Firefox writes. The script changes no other file.
sub is_known_custom_keys {
  return $_[0] =~ /\A$SPACE\{$SPACE(?:$SHORTCUT(?:$SPACE,$SPACE$SHORTCUT)*)?$SPACE\}$SPACE\z/;
}

# Lists the shortcuts of a customKeys.json as [id, keys] pairs. The keys are empty for a cleared shortcut.
sub list_shortcuts {
  my ($text) = @_;
  my @shortcuts;
  push @shortcuts, [$1, $2] while $text =~ /$SHORTCUT/g;
  return @shortcuts;
}

# Writes shortcuts as Firefox does, without spaces between the parts.
sub format_shortcuts {
  my $text = '{' . join(',', map { "$_->[0]:{$_->[1]}" } @_) . '}';
  $text =~ s/($QUOTED)|[ \t\r\n]+/defined $1 ? $1 : ''/ge;
  return $text;
}

# Applies the changes that differ from the files, after it copied the existing files to a backup folder. Each change has a
# path, a text (undef deletes the file), and a description. It prints each change, and returns their number.
sub apply_changes {
  my ($dir, @changes) = @_;
  my @pending = grep { !is_same($_->{current}, $_->{text}) }
    map { { %$_, current => read_file("$dir/$_->{path}") } } @changes;
  my @existing = grep { defined $_->{current} } @pending;
  my $backup;
  if (@existing) {
    my ($second, $minute, $hour, $day, $month, $year) = gmtime;
    my $time = sprintf('%04d-%02d-%02dT%02d-%02d-%02d', $year + 1900, $month + 1, $day, $hour, $minute, $second);
    my $number = 1;
    $number++ while -e "$dir/firebar-backups/$time-$number";
    $backup = "firebar-backups/$time-$number";
    create_dir("$dir/firebar-backups");
    create_dir("$dir/$backup");
    write_file("$dir/$backup/" . ($_->{path} =~ m{([^/]+)$})[0], $_->{current}) for @existing;
  }
  for my $change (@pending) {
    my $path = "$dir/$change->{path}";
    if (defined $change->{text}) {
      create_dir("$dir/$1") if $change->{path} =~ m{^(.+)/};
      write_file($path, $change->{text});
    } else {
      unlink($path) or stop_for_refusal("delete $path");
    }
    say_line("  - $change->{description}");
  }
  say_line("  - Copied the files as they were before to $backup.") if defined $backup;
  return scalar @pending;
}

# Runs the work on each profile. A profile that the script cannot change does not stop the others. It returns the number of
# profiles that did not work.
sub for_each_profile {
  my ($work, @profiles) = @_;
  my $failures = 0;
  for my $profile (@profiles) {
    say_line('');
    say_line("Firefox profile \"$profile->{name}\" ($profile->{dir}):");
    next if eval { check_profile($profile->{dir}); $work->($profile->{dir}); 1 };
    $failures++;
    print "  Not finished. $@";
  }
  say_line('');
  return $failures;
}

# The styles for the window of Firefox, which go to chrome/firebar.css in the profile.
my $STYLESHEET = <<'FIREBAR_CSS';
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
FIREBAR_CSS

# Tells whether a profile has Firebar. Firefox lists its add-ons in extensions.json.
sub has_firebar {
  my $text = read_file("$_[0]{dir}/extensions.json");
  return defined $text && $text =~ /"id"\s*:\s*"firebar\@podratic\.com"/;
}

# Adds the line that loads the styles to the start of userChrome.css, because CSS ignores an import after another rule.
sub plan_styles {
  my ($dir) = @_;
  my $user_chrome = read_file("$dir/chrome/userChrome.css");
  my $text = defined $user_chrome ? $user_chrome : '';
  if ($text !~ $IMPORT) {
    my $created = (defined $user_chrome ? '' : ', created this file') . (-e "$dir/chrome" ? '' : ', created this folder');
    my $line = "\@import url(\"firebar.css\"); /* firebar chrome:install$created */" . get_line_ending($text);
    # A byte order mark and a @charset rule stay first
    $text =~ s/\A((?:\xEF\xBB\xBF)?(?:\@charset "[^"]*";(?:\r?\n)?)?)/$1$line/;
  }
  return (
    {
      path => 'chrome/firebar.css',
      text => $STYLESHEET,
      description => 'Wrote the styles to chrome/firebar.css. They hide the header of the Firebar sidebar.',
    },
    { path => 'chrome/userChrome.css', text => $text, description => 'Added a line to chrome/userChrome.css. It loads the styles.' },
  );
}

# Adds the preferences to user.js. The earlier value of each one stays in a comment, for the removal.
sub plan_preferences {
  my ($dir) = @_;
  my $user_js = read_file("$dir/user.js");
  my $text = defined $user_js ? $user_js : '';
  my $prefs_js = read_file("$dir/prefs.js");
  my $block = read_block($text) || { has_created_file => !defined $user_js, preferences => [], before => [] };
  (my $own_text = $text) =~ s/$BLOCK//;
  my %earlier = map { @$_ } parse_preferences(defined $prefs_js ? $prefs_js : '');
  my %chosen = (%earlier, map { @$_ } parse_preferences($own_text));

  my @names = map { $_->[0] } @{ $block->{preferences} };
  my %values = map { @$_ } @{ $block->{preferences} };
  my @before = @{ $block->{before} };
  for my $preference (@PREFERENCES) {
    my ($name, $value) = @$preference;
    if (!exists $values{$name}) {
      # A person who always shows the bookmarks toolbar uses it
      if ($name eq $BOOKMARKS_PREFERENCE && defined $chosen{$name} && $chosen{$name} eq '"always"') {
        say_line('  - Kept the bookmarks toolbar, because you set Firefox to always show it.');
        next;
      }
      push @names, $name;
      push @before, "user_pref(\"$name\", $earlier{$name});" if defined $earlier{$name};
    }
    $values{$name} = $value;
  }

  my $line_ending = get_line_ending($text);
  my $new_block = join '', map { "$_$line_ending" } (
    $BLOCK_START . ($block->{has_created_file} ? $CREATED_FILE : ''),
    (map { "$BEFORE_MARK$_" } @before),
    (map { "user_pref(\"$_\", $values{$_});" } @names),
    $BLOCK_END,
  );
  $text =~ s/$BLOCK/$new_block/ or $text .= $new_block;
  my $toolbar = exists $values{$BOOKMARKS_PREFERENCE} ? ' and its bookmarks toolbar' : '';
  return {
    path => 'user.js',
    text => $text,
    description => "Added settings to user.js. They hide the tabs of Firefox$toolbar, and let Firefox load the styles.",
  };
}

# Writes a text in quotes, as JSON has it.
sub quote {
  my ($text) = @_;
  my %short = ("\b" => '\b', "\t" => '\t', "\n" => '\n', "\f" => '\f', "\r" => '\r', '"' => '\"', '\\' => '\\\\');
  $text =~ s/([\x00-\x1F"\\])/defined $short{$1} ? $short{$1} : sprintf('\u%04x', ord $1)/ge;
  return "\"$text\"";
}

# Clears the shortcut "New Tab" of Firefox in customKeys.json, and keeps the earlier text for the removal.
sub plan_shortcut {
  my ($dir) = @_;
  my $text = read_file("$dir/customKeys.json");
  if (defined $text && !is_known_custom_keys($text)) {
    say_line('  - Did not change customKeys.json, because it has a form that this script does not know.');
    say_line('    Do this step yourself: open about:keyboard in Firefox, and clear the shortcut "New Tab".');
    return ();
  }
  my @shortcuts = defined $text ? list_shortcuts($text) : ();
  # The person or an earlier run already cleared or moved the shortcut
  return () if grep { $_->[0] eq $NEW_TAB_KEY } @shortcuts;
  my $new_text = format_shortcuts(@shortcuts, [$NEW_TAB_KEY, '']);
  my $original = defined $text ? '"originalText":' . quote($text) . ',' : '';
  my $name = $^O eq 'darwin' ? 'Command+T' : 'Ctrl+T';
  return (
    {
      path => 'firebar-custom-keys.json',
      text => "{$original\"writtenText\":" . quote($new_text) . '}',
      description => 'Saved the earlier shortcuts in firebar-custom-keys.json, for the removal.',
    },
    {
      path => 'customKeys.json',
      text => $new_text,
      description => "Cleared the shortcut \"New Tab\" of Firefox in customKeys.json, so that $name opens Firebar.",
    },
  );
}

# Prepares one profile. It reads everything before the first change.
sub install_in {
  my ($dir) = @_;
  my @changes = (plan_styles($dir), plan_preferences($dir), plan_shortcut($dir));
  say_line('  Nothing to change. Everything is already set up.') if apply_changes($dir, @changes) == 0;
}

# Returns the exit code.
sub main {
  my @profiles = grep { has_firebar($_) } list_profiles();
  if (!@profiles) {
    say_line('No Firefox profile on this computer has Firebar. Nothing changed.');
    say_line('Install Firebar in Firefox, then run this command again.');
    return 1;
  }
  my $failures = for_each_profile(\&install_in, @profiles);
  say_line('Next: start Firefox. It reads the changes when it starts.') if $failures < @profiles;
  say_line('To remove the changes later, close Firefox and run this command:');
  say_line($^O eq 'darwin' ? '  curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.sh | sh' : '  if command -v curl >/dev/null; then curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.sh; else wget -qO- https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.sh; fi | sh');
  return $failures > 0 ? 1 : 0;
}

my $exit_code = eval { main() };
if (!defined $exit_code) {
  print "The script stopped. $@";
  exit 1;
}
exit $exit_code;
FIREBAR_PERL
}

firebar_setup
