# mac-uninstall-app

A small bash script that finds a Mac app's leftover files and, if asked, moves them to a holding folder. It never deletes anything.

## Usage

```
bash uninstall-app.sh "/Applications/Some App.app"          # list only (dry run)
bash uninstall-app.sh --move "/Applications/Some App.app"   # move what was found
bash uninstall-app.sh --move --include-related "/Applications/Some App.app"
bash uninstall-app.sh --id com.example.app --name "Some App"   # app already deleted
```

Moved items go to `~/Uninstalled Apps/<app> <timestamp>/`, keeping their original folder structure, with a `moved-items.txt` list. Review the folder, then trash it yourself.

## Limits

- Matching is by bundle identifier and app name, so files stored under an unrelated name are missed.
- macOS may block Terminal from moving some items (other apps' containers, the app itself). The script lists them so you can remove them in Finder.
- System extensions are not removed by moving files.
- The matching and move logic was tested against a mock Library folder on Linux; the macOS-specific steps have not been verified on a Mac. Do a dry run first.
