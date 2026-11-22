# Preset catalog

`catalog.json` is the public list the app's **Store** reads (Presets tab → shop icon). It is a plain
file in this repo, served from `raw.githubusercontent.com`; there is no server and no account.
The app keeps the last good copy for offline use and only ever adds a **copy** of a preset to
the user's own presets.

## Add a preset

1. In the app, make the look (Edit / Mix / Match another photo), then copy it with *Copy as JSON*.
2. Add one object to `presets` in `catalog.json`:

       { "id": "summer-mint", "pack": "Vietnam", "name": "Summer Mint", "author": "you",
         "desc": "Mint sky, matte", "tags": ["Colour","Soft"], "look": { ... } }

   - `id`: unique, `a-z 0-9 - _`, at most 40 characters. Never reuse or change an id once published.
   - `pack`: optional group shown as a filter chip. `name`: at most 60 characters.
   - `look`: the `look` object of a `charmcam.preset` JSON as copied from the app.
3. Open a pull request. A reviewer previews it in the app before merging.

The app ignores a bad entry (and clamps every value into range), so one broken preset cannot
break the store. `flutter test` (in `app/`) validates this file.

## Format

`{ "fmt": "charmcam.catalog", "v": 1, "updated": "YYYY-MM-DD", "presets": [ ... ] }`

`app/test/gen_catalog_test.dart` regenerates the starter entries.
