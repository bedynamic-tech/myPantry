# Localization

Languages: English (source), Spanish, French, German, Italian, Portuguese (Brazil), Japanese, Korean, Chinese (Simplified).

Translations live in `translations.py`. The String Catalogs (`myPantry/Resources/Localizable.xcstrings`, `myPantry/Resources/InfoPlist.xcstrings`, `Widgets/Localizable.xcstrings`) are generated from it.

After adding or changing user-facing text:

1. Build (string extraction is on: `SWIFT_EMIT_LOC_STRINGS`), for example
   `xcodebuild build -scheme myPantry -destination 'platform=iOS Simulator,name=iPhone Duo' -derivedDataPath /tmp/ddloc`
2. `python3 Localization/collect_keys.py /tmp/ddloc /tmp/keys.json`
3. Add the new keys to `translations.py`, then `python3 Localization/build_catalogs.py /tmp/keys.json` (it stops on any missing key).

Strings shown with `Text("...")`, `Label`, `Button` and similar are picked up automatically. Strings built in code must use `String(localized:)`.
