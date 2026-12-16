# mac-uninstall-app

A small bash script that finds a Mac app's leftover files and, if asked, sends them to the Trash or to a holding folder. It never deletes anything permanently.

## Usage

```
bash uninstall-app.sh "/Applications/Some App.app"
```

The script lists what it found, with sizes, then asks you what to do:

```
What would you like to do?
  t  send the items to the Trash
  m  move them to a holding folder in your home folder (easy to undo)
  q  quit; nothing is changed
Choose [t/m/Q] t

Also remove the 2 possibly related item(s)? [y]es, [N]o, [r]eview each one r
...
Move 5 item(s), about 2.9M, to the Trash? [y]es, [N]o, [r]eview each one y
```

Answer with the letter or the whole word, in any case. Return picks the default, shown in capitals, which is always the choice that changes nothing. "Review each one" goes through the items one at a time: `y` remove it, `n` keep it, `a` remove it and all the rest, `s` keep it and skip the rest, `q` quit without changing anything.

Options:

```
--trash             send the items to the Trash (skips the first question)
--move              move them to ~/Uninstalled Apps instead, easy to undo
-n, --dry-run       only list what was found; ask nothing, change nothing
-y, --yes           answer yes to "Move N items?" and to retrying as admin
--include-related   also remove "possibly related" items without asking
--id ID --name NAME the app itself is already gone: give its bundle ID
--restore FOLDER    put back what --move put in FOLDER
```

Run it as your normal user, not with `sudo`. When an item needs admin rights, the script asks before it uses `sudo`.

- When it isn't run from a terminal (for example from another script) and has no `--trash` or `--move`, it only lists, like `--dry-run`. "Possibly related" items are then left alone unless you give `--include-related`.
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
- The original dry run has been run on a real Mac. The questions, `--move` and `--restore` were tested only against a mock Library folder on Linux, and `--trash` only with stand-ins for the trash command and Finder, so treat them as unverified on macOS.
