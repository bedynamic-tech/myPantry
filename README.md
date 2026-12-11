# Pantry

An iOS app for cataloging what is in your pantry, so you can check from the store aisle whether you already have something before you buy another one.

## The problem

It is easy to come home with a third jar of cumin or a fourth box of spaghetti because you could not remember what was on the shelf. Pantry keeps a quick, photo-backed list of your dry goods, spices, noodles and other shelf-stable items, along with roughly how much of each is left.

## Features (v0.1)

- **Add items by barcode or by hand.** Scan a barcode with the camera (VisionKit `DataScannerViewController`), or type the name yourself.
- **Product matching.** A scanned barcode is looked up in [Open Food Facts](https://world.openfoodfacts.org), a free, open product database. A match fills in the name, brand, size, a suggested category and a product photo. Anything you typed is never overwritten.
- **"You already have this."** Scanning a barcode that is already in your pantry shows the item and its quantity instead of adding a duplicate. This is the main in-store flow.
- **Photos.** Take a picture with the camera or pick one from your library. Photos are resized and stored outside the main database.
- **One-tap quantity.** Full, 3/4, 1/2, 1/4 or Empty. Items at 1/4 or below are flagged as running low.
- **Search and filter.** The search field is phrased as "Do I have...?", and a toolbar toggle shows only items that are running low.

## Tech

- SwiftUI and SwiftData, iOS 18+
- Swift 6 language mode
- Swift Testing for unit tests
- Project generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`

## Getting started

```bash
brew install xcodegen
xcodegen generate
open PantryApp.xcodeproj
```

The generated `PantryApp.xcodeproj` is committed so the project opens without XcodeGen, but `project.yml` is the source of truth. After editing `project.yml` or adding files, run `xcodegen generate` again.

Run the tests from the command line:

```bash
xcodebuild test -project PantryApp.xcodeproj -scheme PantryApp -destination 'platform=iOS Simulator,name=iPhone Duo'
```

The live barcode scanner needs a physical iPhone. In the simulator, the scan screen falls back to typing the barcode in by hand, which still runs the product lookup.

## Project layout

```
PantryApp/
  Models/      PantryItem (SwiftData), QuantityLevel, ItemCategory
  Views/       Pantry list, item editor, quantity picker
  Scanning/    Barcode scanner, camera picker, Open Food Facts lookup
  Resources/   Asset catalog
PantryAppTests/  Unit tests
```

## Product lookup

`OpenFoodFactsLookup` calls `GET /api/v2/product/{barcode}.json` on Open Food Facts. Reads need no API key, only a descriptive `User-Agent`. Lookups go through the `ProductLookup` protocol, and the base URL is configurable, so the app can later be pointed at a Cloudflare Worker that proxies and caches lookups, merges in other databases (for products Open Food Facts does not have), or adds rate limiting, without changing the views.

## Ideas for later

- Cloudflare Worker in front of product lookups, with caching and fallback sources
- Shopping list built from items that are running low
- iCloud sync (CloudKit) so a household shares one pantry
- Expiration dates and reminders
- Home screen widget and a quick "Do I have this?" Siri shortcut
- App icon
