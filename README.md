# myPantry

An iOS app for cataloging what is in your pantry, so you can check from the store aisle whether you already have something before you buy another one.

## The problem

It is easy to come home with a third jar of cumin or a fourth box of spaghetti because you could not remember what was on the shelf. myPantry keeps a quick, photo-backed list of your dry goods, spices, noodles and other shelf-stable items, along with roughly how much of each is left.

## Features (v0.1)

- **Add items by barcode or by search.** Scan a barcode with the camera (VisionKit `DataScannerViewController`), or tap + to search Open Food Facts by name and pick a product. "Add manually" is always there for things the database doesn't have.
- **Product matching.** A scanned barcode is looked up in [Open Food Facts](https://world.openfoodfacts.org), a free, open product database. A match fills in the name, brand, size, a suggested category and a product photo. Anything you typed is never overwritten.
- **"You already have this."** Scanning a barcode that is already in your pantry shows the item and its quantity instead of adding a duplicate. This is the main in-store flow.
- **Photos.** Take a picture with the camera or pick one from your library. Photos are resized and stored outside the main database.
- **One-tap quantity.** Full, 3/4, 1/2, 1/4 or Empty. Tap an item's gauge on the list, swipe for Used Some or Restock, or long-press.
- **Counts.** "On Hand" counts the open one plus spares, so two creamers with one half full is not low. Finishing one with spares left opens the next. "Usually Buy" shows in store reminders, like "Creamer (2)".
- **Custom low level per item.** Each item has its own "Low at" level (3/4, 1/2, 1/4 or Empty, default 1/4). Rice might be low at 1/2 while a spice you rarely use is only low when empty.
- **Store arrival reminders.** Save the stores you shop at (searched with Apple Maps). When you arrive at one, myPantry sends a notification listing items that are low or empty. It uses `CLMonitor` geofences, so it works with the app closed, but it needs location access set to "Always". Stores live under Settings. Each item can opt out with "Remind me at stores" or be limited to specific stores (default: any store), reminders are limited to one per store every 2 hours, and the Stores screen has a test button.
- **Settings.** Choose whether list rows show a level gauge or the fraction left (3/4, 1/2, and so on).
- **Multiple pantries.** The title at the top is the current pantry's name. Tap it to switch pantries, create a new one, or rename the current one.
- **Shared pantries (iCloud).** Share a pantry from Settings with the standard iOS share sheet. Everyone in it edits the same items in real time through CloudKit, with no server of our own. Starting to share needs the Pantry Sharing subscription ($1.99/month or $9.99/year, `tech.mcclain.myPantry.sharing.monthly` / `.yearly`, one subscription group). Invitees join free, and managing an existing share stays free. `Products.storekit` is the local StoreKit configuration used when running from Xcode and in tests; debug builds also offer a local unlock on the paywall.
- **Expiration dates.** Optional per item, and suggested for categories that tend to expire (dairy, bread, condiments, beverages, snacks, baking, canned goods). Items expiring within 7 days get a clock badge, and a reminder fires 2 days before.
- **Widgets.** A Running Low widget for the Home Screen (small, medium, large) and Lock Screen (inline, circular, rectangular). The app writes a small snapshot to the App Group `group.tech.mcclain.myPantry` whenever the pantry changes and reloads the widgets; tapping one opens the app with the low filter on (`mypantry://low`).
- **Search and filter.** The search field is phrased as "Do I have...?", and the exclamation point toolbar toggle shows only items that are running low.

## Tech

- SwiftUI, iOS 26+
- Core Data with `NSPersistentCloudKitContainer` (private and shared iCloud databases). SwiftData still can't use CloudKit's shared database as of the iOS 27 SDK, so it is only used to read the pre-0.3 store once, in `LegacyImporter`.
- Swift 6 language mode
- Swift Testing for unit tests
- Project generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`

## Getting started

```bash
brew install xcodegen
xcodegen generate
open myPantry.xcodeproj
```

The generated `myPantry.xcodeproj` is committed so the project opens without XcodeGen, but `project.yml` is the source of truth. After editing `project.yml` or adding files, run `xcodegen generate` again.

In debug builds, launch with the argument `-seedSampleData` to fill an empty pantry with example items.

Run the tests from the command line:

```bash
xcodebuild test -project myPantry.xcodeproj -scheme myPantry -destination 'platform=iOS Simulator,name=iPhone Duo'
```

The live barcode scanner needs a physical iPhone. In the simulator, the scan screen falls back to typing the barcode in by hand, which still runs the product lookup.

## Project layout

```
myPantry/
  Persistence/ Core Data model and entities (Pantry, PantryItem, GroceryStore), PersistenceController, PantrySession, legacy import
  Sharing/     Accepting invites, ShareLink support, sharing management, purchase gate
  Models/      QuantityLevel, ItemCategory, Expiration
  Views/       Pantry list, item editor, quantity picker
  Scanning/    Barcode scanner, camera picker, Open Food Facts lookup
  Stores/      Saved stores, geofence monitoring, arrival notifications
  Icons/       Default.icon, the app icon (Icon Composer)
  Resources/   Asset catalog
myPantryTests/  Unit tests
```

## Product lookup

`OpenFoodFactsLookup` calls `GET /api/v2/product/{barcode}.json` on Open Food Facts. Reads need no API key, only a descriptive `User-Agent`. Lookups go through the `ProductLookup` protocol, and the base URL is configurable, so the app can later be pointed at a Cloudflare Worker that proxies and caches lookups, merges in other databases (for products Open Food Facts does not have), or adds rate limiting, without changing the views.

## iCloud setup

- CloudKit container: `iCloud.tech.mcclain.myPantry` (registered on the team through automatic signing).
- While developing, Core Data creates the CloudKit schema in the Development environment as records are saved.
- **Before shipping to the App Store or TestFlight users outside the team**, deploy the schema to Production in the [CloudKit Console](https://icloud.developer.apple.com/) (Schema, Deploy Schema Changes). Without that, sync and sharing fail in release builds.
- `aps-environment` is `development` in the entitlements; Xcode switches it to production for distribution builds.

## App Store Connect setup for sharing

Create a subscription group (for example "Pantry Sharing") with two auto-renewable subscriptions: `tech.mcclain.myPantry.sharing.monthly` at $1.99/month and `tech.mcclain.myPantry.sharing.yearly` at $9.99/year. Add a privacy policy and terms of use link, which App Review requires for subscriptions.

## Ideas for later

- Cloudflare Worker in front of product lookups, with caching and fallback sources
- Shopping list built from items that are running low, opened from the arrival notification
- iCloud sync (CloudKit) so a household shares one pantry
- Expiration dates and reminders
- Home screen widget and a quick "Do I have this?" Siri shortcut

