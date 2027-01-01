#!/bin/sh
#
# Removes the changes of the Firebar setup from Firefox.
#
# Save this file, read it, and run it with `sh`. Or download and run it with one command.
#   macOS: curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.sh | sh
#   Linux: if command -v curl >/dev/null; then curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.sh; else wget -qO- https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.sh; fi | sh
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

# Tells whether a profile has a change of the installation. A firebar.css that the person put there is not one.
sub has_installation {
  my $dir = $_[0]{dir};
  my ($user_chrome, $user_js) = map { my $text = read_file("$dir/$_"); defined $text ? $text : '' } ('chrome/userChrome.css', 'user.js');
  return $user_chrome =~ $IMPORT || index($user_js, $BLOCK_START) >= 0 || index($user_js, $BLOCK_END) >= 0
    || -e "$dir/firebar-custom-keys.json" || -d "$dir/firebar-package";
}

# Reads a text in quotes, as the installation wrote it.
sub unquote {
  my ($text) = @_;
  my %characters = (b => "\b", t => "\t", n => "\n", f => "\f", r => "\r");
  $text = substr($text, 1, -1);
  $text =~ s/\\(?:u([0-9a-fA-F]{4})|(.))/defined $1 ? chr(hex $1) : exists $characters{$2} ? $characters{$2} : $2/gse;
  return $text;
}

# Removes the styles and the line that loads them. A file that the installation created goes too, when it is empty.
sub plan_styles_removal {
  my ($dir) = @_;
  my $text = read_file("$dir/chrome/userChrome.css");
  return () if !defined $text || $text !~ $IMPORT;
  my $has_created_file = index($1, 'created this file') >= 0;
  $text =~ s/$IMPORT//;
  return (
    { path => 'chrome/firebar.css', text => undef, description => 'Deleted the styles in chrome/firebar.css.' },
    {
      path => 'chrome/userChrome.css',
      text => $has_created_file && $text eq '' ? undef : $text,
      description => 'Removed the line that loads the styles from chrome/userChrome.css.',
    },
  );
}

# Removes the preferences from user.js, and gives each one its earlier value in prefs.js. Firefox copies the values of
# user.js to prefs.js, so without the second part its tabs would stay hidden.
sub plan_preferences_removal {
  my ($dir) = @_;
  my $text = read_file("$dir/user.js");
  my $block = defined $text ? read_block($text) : undef;
  return () unless defined $block;
  $text =~ s/$BLOCK//;
  my @changes = ({
    path => 'user.js',
    text => $block->{has_created_file} && $text eq '' ? undef : $text,
    description => 'Removed the settings from user.js.',
  });

  my $prefs_js = read_file("$dir/prefs.js");
  my %is_ours = map { $_->[0] => 1 } @PREFERENCES;
  my %values = map { @$_ } @{ $block->{preferences} };
  my %before = map { @$_ } parse_preferences(join "\n", @{ $block->{before} });
  if (defined $prefs_js) {
    for my $name (grep { $is_ours{$_} } keys %values) {
      my $earlier = defined $before{$name} ? "user_pref(\"$name\", $before{$name});" : undef;
      # A value that the person changed after the installation stays
      $prefs_js =~ s/^user_pref\("\Q$name\E", \Q$values{$name}\E\);(\r?\n|\z)/defined $earlier ? "$earlier$1" : ''/me;
    }
    push @changes, { path => 'prefs.js', text => $prefs_js, description => 'Restored the earlier settings in prefs.js.' };
  }
  my @other_names = sort grep { !$is_ours{$_} } keys %values;
  say_line('  - Firefox keeps these settings. Reset each one in about:config: ', join(', ', @other_names)) if @other_names;
  return @changes;
}

# Gives the shortcut "New Tab" back to Firefox. A shortcut that the person changed after the installation stays.
sub plan_shortcut_removal {
  my ($dir) = @_;
  my $record = read_file("$dir/firebar-custom-keys.json");
  return () unless defined $record;
  my $text = read_file("$dir/customKeys.json");
  my $is_known = $record =~ /\A\{(?:"originalText":($QUOTED),)?"writtenText":($QUOTED)\}\s*\z/;
  my ($original, $written) = $is_known ? (defined $1 ? unquote($1) : undef, unquote($2)) : ();
  if (!$is_known || (defined $text && $text ne $written && !is_known_custom_keys($text))) {
    say_line('  - Did not change customKeys.json, because it has a form that this script does not know.');
    say_line('    Do this step yourself: open about:keyboard in Firefox, and reset the shortcut "New Tab".');
    return ();
  }
  my $new_text = $text;
  if (defined $text && $text eq $written) {
    $new_text = $original;
  } elsif (defined $text) {
    my @shortcuts = list_shortcuts($text);
    my @others = grep { $_->[0] ne $NEW_TAB_KEY } @shortcuts;
    if (grep { $_->[0] eq $NEW_TAB_KEY && $_->[1] eq '' } @shortcuts) {
      $new_text = !@others && !defined $original ? undef : format_shortcuts(@others);
    }
  }
  return (
    {
      path => 'customKeys.json',
      text => $new_text,
      description => 'Gave the shortcut "New Tab" back to Firefox in customKeys.json.',
    },
    {
      path => 'firebar-custom-keys.json',
      text => undef,
      description => 'Deleted the saved shortcuts in firebar-custom-keys.json.',
    },
  );
}

# Removes the installation from one profile. It reads everything before the first change.
sub uninstall_from {
  my ($dir) = @_;
  my $user_chrome = read_file("$dir/chrome/userChrome.css");
  my $has_created_folder = defined $user_chrome && $user_chrome =~ $IMPORT && index($1, 'created this folder') >= 0;
  my @changes = (plan_styles_removal($dir), plan_preferences_removal($dir), plan_shortcut_removal($dir));
  apply_changes($dir, @changes);
  # `rmdir` leaves a folder that has other files
  rmdir("$dir/chrome") if $has_created_folder;
  if (opendir(my $handle, "$dir/firebar-package")) {
    unlink(map { "$dir/firebar-package/$_" } grep { /\.xpi$/ } readdir $handle);
    closedir($handle);
    rmdir("$dir/firebar-package") and say_line('  - Deleted the package of Firebar in firebar-package.');
  }
  if (-e "$dir/firebar-default-profile.json") {
    say_line('  - Firefox still opens this profile by default. To change that, open about:profiles.');
  }
}

# Returns the exit code.
sub main {
  my @profiles = grep { has_installation($_) } list_profiles();
  if (!@profiles) {
    say_line('No Firefox profile on this computer has changes of the Firebar setup. Nothing changed.');
    return 0;
  }
  my $failures = for_each_profile(\&uninstall_from, @profiles);
  if ($failures < @profiles) {
    say_line('Next: start Firefox. Firebar itself is still installed. To remove it, open about:addons.');
  }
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
