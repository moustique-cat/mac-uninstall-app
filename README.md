# mac-uninstall-app

A small bash script that finds a Mac app's leftover files and, if asked, sends them to the Trash or to a holding folder. It never deletes anything permanently.

## Usage

```
bash uninstall-app.sh "/Applications/Some App.app"           # list only (dry run)
bash uninstall-app.sh --trash "/Applications/Some App.app"   # move items to the Trash
bash uninstall-app.sh --move "/Applications/Some App.app"    # move items to a holding folder instead
bash uninstall-app.sh --trash --include-related "/Applications/Some App.app"
bash uninstall-app.sh --id com.example.app --name "Some App"   # app already deleted
bash uninstall-app.sh --restore "$HOME/Uninstalled Apps/Some App 2026-01-31_120000"   # undo a --move
```

Run it as your normal user, not with `sudo`. When an item needs admin rights, the script asks before it uses `sudo`.

- The dry run lists each item with its size, and the total it would remove.
- `--trash` uses the `trash` command built into macOS 15 and later. If that is missing or fails, it asks Finder instead, and macOS then asks once whether Terminal may control Finder. If an item can't be trashed, the script prints the error it got.
- `--move` puts items in `~/Uninstalled Apps/<app> <timestamp>/`, keeping their original folder structure, with a `moved-items.txt` list. Review the folder, then trash it yourself.
- `--restore <folder>` puts everything from a `--move` holding folder back where it was. It never overwrites: if something already exists at the original location, that item stays in the holding folder. It is safe to run again.
- If the app came with an installer package, the dry run prints `pkgutil --files <id>` commands so you can see what else the package installed (for example in `/usr/local`). Run them before removing anything: the package receipts are among the items removed.
- The script exits with status 1 if any item was left in place.

## Limits

- Matching is by bundle identifier and app name, so files stored under an unrelated name are missed.
- If the bundle identifier has only two parts (such as `com.example`, often a developer prefix typed by mistake with `--id`), items that merely start with it are listed as "possibly related", not removed.
- macOS may block some items from being moved (other apps' containers, the app itself). The script lists them so you can remove them in Finder.
- Folders that macOS privacy protection hides from Terminal (for example `~/Library/Cookies`) are reported but not searched.
- System extensions are not removed by moving files.
- The dry run has been run on a real Mac. `--move` and `--restore` were tested only against a mock Library folder on Linux, and `--trash` only with stand-ins for the trash command and Finder, so treat them as unverified on macOS.
