# Firebar setup

Firebar is an add-on that shows your tabs in the sidebar of Firefox. These scripts change some settings of Firefox that no add-on can change. You can use Firebar without them: the setup page of Firebar shows how to do the important steps by hand.

## Run it

Install Firebar in Firefox first. Then open a terminal, paste the command, close Firefox (on macOS, quit it with Command+Q), and press Enter.

Windows, in Windows PowerShell or PowerShell 7:

```powershell
irm https://raw.githubusercontent.com/podratics/firebar-setup/master/install.ps1 | iex
```

macOS:

```sh
curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/install.sh | sh
```

macOS 27 keeps the files of Firefox from other apps, and it does not ask you. The command then stops with "Operation not permitted". To allow it, open System Settings > Privacy & Security > Files & Folders, find your terminal app, and turn on "Firefox.app" below it. The switch shows only after the command stopped for the first time. Quit the terminal app, open it again, and run the same command. You can turn the switch off again after that.

Linux, with `curl` or `wget`:

```sh
if command -v curl >/dev/null; then curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/install.sh; else wget -qO- https://raw.githubusercontent.com/podratics/firebar-setup/master/install.sh; fi | sh
```

Start Firefox again when the command ends. The command prints each change that it makes. When it prints nothing, the download failed: check your connection, then run it again.

You need no administrator rights. Do not use `sudo`.

## What it changes

The script looks for the Firefox profiles that have Firebar, and changes all of them. It also finds the profiles that you created in the profile menu of Firefox. A profile is the folder where Firefox keeps your settings. The script writes only in the folders of these profiles, and it sends nothing to anybody.

| File in the profile        | Change                                                                                                                                                                   |
| -------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `chrome/firebar.css`       | New file with styles. They hide the header above the Firebar sidebar and the tab buttons of Firefox in the toolbar, and put the Command Bar in the middle of the window. |
| `chrome/userChrome.css`    | One new line at the start, which loads the styles.                                                                                                                       |
| `user.js`                  | A block of settings at the end. See the next table.                                                                                                                      |
| `customKeys.json`          | Clears the shortcut "New Tab" of Firefox, so that `Ctrl+T` (`Command+T` on macOS) opens the Command Bar of Firebar.                                                      |
| `firebar-custom-keys.json` | New file with the earlier shortcuts, for the removal.                                                                                                                    |
| `firebar-backups/`         | A copy of each file as it was before the change.                                                                                                                         |

| Setting in `user.js`                                  | Effect                                                                                                 |
| ----------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| `sidebar.verticalTabs`, `sidebar.visibility`          | Hide the tabs of Firefox.                                                                              |
| `browser.toolbars.bookmarks.visibility`               | Hides the bookmarks toolbar. The script leaves it out when you set Firefox to always show the toolbar. |
| `toolkit.legacyUserProfileCustomizations.stylesheets` | Lets Firefox load the styles.                                                                          |

Firefox reads `user.js` each time it starts, so a change of one of these settings in Firefox lasts until the next start. To show the bookmarks toolbar again, close Firefox, delete its line from `user.js`, start Firefox, and choose the toolbar in its menu.

- Your own styles, settings, and shortcuts in these files stay.
- A second run changes only what is missing.
- When Firefox is open, the script changes nothing in that profile and tells you to close it.
- When `customKeys.json` has a form that the script does not know, the script leaves the file as it is and tells you the step to do by hand.

## Read it first

The scripts are plain text. Read a script on this page before you run it: `install.ps1` and `uninstall.ps1` are for Windows, `install.sh` and `uninstall.sh` are for macOS and Linux. The styles are inside the installation scripts.

You can also download a script, read it, and run your copy. On Windows:

```powershell
irm https://raw.githubusercontent.com/podratics/firebar-setup/master/install.ps1 -OutFile install.ps1
notepad install.ps1
Get-Content -Raw install.ps1 | iex
```

On macOS and Linux (without `curl`, start with `wget https://raw.githubusercontent.com/podratics/firebar-setup/master/install.sh`):

```sh
curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/install.sh -o install.sh
less install.sh
sh install.sh
```

## Remove it

Close Firefox, then run the command. It removes what the installation added, and gives each setting its earlier value. It does not remove Firebar: do that in `about:addons`.

Windows:

```powershell
irm https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.ps1 | iex
```

macOS:

```sh
curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.sh | sh
```

Linux:

```sh
if command -v curl >/dev/null; then curl -fsSL https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.sh; else wget -qO- https://raw.githubusercontent.com/podratics/firebar-setup/master/uninstall.sh; fi | sh
```

The folder `firebar-backups/` stays. You can delete it.

## If an antivirus program warns you

A command that downloads a script and runs it at once is also a method of harmful programs, so an antivirus program can warn about it or stop it. These scripts have no program file, install nothing, and ask for no administrator rights.

Do not turn off your antivirus program. Do the steps on the setup page of Firebar by hand instead.

## Limits

- The script for macOS and Linux needs Perl. macOS and most Linux systems have it.
- No automatic test runs the script on macOS. The tests run on Windows and on Linux.
- On Linux, the script finds the Firefox of the system, of Snap, and of Flatpak. On Windows, it finds the Firefox from the installer and the one of the Microsoft Store. Nobody has tested the one of the Microsoft Store.
- When the Firefox of the Microsoft Store took a profile from another Firefox, the script does not change that profile.
- Firefox can rename a part of its window in an update. The styles then stop working for that part.
