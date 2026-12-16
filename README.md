# mac-uninstall-app

A small bash script that finds a Mac app's leftover files and, if asked, sends them to the Trash or to a holding folder. It never deletes anything permanently.

## Usage

```
bash uninstall-app.sh "/Applications/Some App.app"           # list only (dry run)
bash uninstall-app.sh --trash "/Applications/Some App.app"   # ask Finder to move items to the Trash
bash uninstall-app.sh --move "/Applications/Some App.app"    # move items to a holding folder instead
bash uninstall-app.sh --trash --include-related "/Applications/Some App.app"
bash uninstall-app.sh --id com.example.app --name "Some App"   # app already deleted
```

- `--trash` uses the `trash` command built into macOS 15 and later. If that is missing or fails, it asks Finder instead, and macOS then asks once whether Terminal may control Finder. If an item can't be trashed, the script prints the error it got.
- `--move` puts items in `~/Uninstalled Apps/<app> <timestamp>/`, keeping their original folder structure, with a `moved-items.txt` list. Review the folder, then trash it yourself.

## Limits

- Matching is by bundle identifier and app name, so files stored under an unrelated name are missed.
- macOS may block some items from being moved (other apps' containers, the app itself). The script lists them so you can remove them in Finder.
- Folders that macOS privacy protection hides from Terminal (for example `~/Library/Cookies`) are reported but not searched.
- System extensions are not removed by moving files.
- The dry run has been run on a real Mac. `--move` was tested only against a mock Library folder on Linux, and `--trash` only with stand-ins for the trash command and Finder, so treat both as unverified on macOS.
