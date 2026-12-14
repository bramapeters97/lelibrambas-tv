# MyPremierePlus for iPhone and iPad

Open `Premiere.xcodeproj`, select **Premiere** and choose an iPhone or iPad Simulator. A normal Run reads the existing family catalogue. **Product → Test** uses fictional films and a separate local library. Never record the live archive.

For a private demonstration, add `--ui-testing --test-arrival --seed-library` to the Debug Run arguments. The first flag selects fixtures. The second keeps the intro and chooser. The third supplies two in-progress films and a favourite. Leave off the third flag to check persistence without seeding. Use `--reset-fixtures` only for a one-time reset of the synthetic library. Add `--preview-music` to hear the intro and audition sounds in an interactive synthetic run. Automated tests mute the playback gain. Remove all flags for normal operation.

## One minute in the family cinema

1. Choose the first profile after the gold reveal. Open **Admin** with the checkmarked shield on Home. The sliders open **Settings**.
2. Select **30-second premiere**, choose a playable film and tap **Schedule sample**. Join on Home and tap **Watch later**. The film behind the sample stays available separately.
3. Open **TV**. Change channels, switch back and watch how the programme has advanced. Return to Home as the countdown ends.
4. Tap **Play now**. For 60 seconds after release the sample keeps the spotlight. Afterwards it remains in the catalogue until you clear the local demo. The next premiere or normal featured film takes its place.

Use Xcode 26 or newer for the Liquid Glass APIs. The project was built with Xcode 27.2, Swift 6 language mode for the app, and a minimum deployment target of iOS 18. It supports iPhone in portrait and both landscape orientations and iPad in all four orientations. No dependency installation, media imports or service changes are required.

## Repository decisions

The starting tree was `abc2fbc` on 14 November 2026. The history review compared 18 remote branches. The TV shelves branch at `b4528c2` diverged, but its shelf work was already present in the starting tree. The remaining older branch tips were ancestors of the baseline.

| Implementation | What informed this target |
| --- | --- |
| React viewer in `apps/tv/src` | Richest web implementation, including desktop and mobile presentation changes in `50951d7`. The generated Expo project and its native pins stay separate. |
| Native Apple viewer | The live catalogue and Cloudflare resolver are the best fit for this family archive. The prior Classic, Cinema and Compact phone variants arrived in `88c18c2` with refinements through `7776bbf`. Subsequent Apple changes include tvOS configuration and branding. |
| MyPremierePlus | The separate November work through `07bf8bb` is a broader product demo with administration and sample content. It has no role in the production data path. |

The new project sits alongside the Apple apps to preserve their targets, signing settings, schemes and assets. The app ID is proposed independently of the existing tvOS and phone IDs. See [TestFlight.md](TestFlight.md) for the proposed beta, release checklist and security gates.

## How it works

### Arrival, profiles and appearance

The pre-selection cover comes from one read-only catalogue request using the shared Movies API loader and editorial fields. The chooser can render immediately without selecting a profile, opening a personal library or migrating old history. A missing or inaccessible cover uses the family mark. Art is downsampled, cached in memory and cleared on revocation. A sharp aspect-fill crop, soft intermediate layer and enlarged colour field share one decoded image. The compact landscape and iPad landscape layouts separate the film title and viewer controls. The app uses the transparent P+ ribbon for the default family logo and keeps product branding in Settings even after a family chooses a different mark.

The original three viewer IDs seed a protected local roster once. The first seed is Admin. New profiles use stable UUIDs and start as Viewers. Only the active Admin may change roles, and the last Admin cannot be demoted. Anyone at the chooser can select a profile. These roles demonstrate local navigation and offer no authentication or server access control.

Open Settings with the sliders. The **Customization** section shows the live editor directly under the profile. The Admin banner opens the same controls independently. Changing a draft replaces Done with Cancel and Save. Both leave Settings open. The switcher asks before discarding a draft. Identity, Home and Theme are saved together to the existing appearance file. Each family can use a mark, tagline, header photo, focal point, placements, theme, typeface and shelf order. PhotosPicker provides a selected image locally. The intro preview uses the draft. The daily feature is stable for the local calendar day. Latest upload uses creation timestamps. A missing selection falls back to another film. My Favourites always belongs to the current viewer.

### Identity and music

**Settings → Customization → Theme → Intro soundtrack** offers ten scores plus Original and Silent. The button next to each score previews the recording. Choosing a row updates only the draft. Done returns to the inline controls. Preview intro uses the draft mark, name, tagline, palette, font and score. Cancel discards the draft, Reset chooses Golden Hour, and Save persists the stable score identifier. The launch toggle is independent.

A fresh install records Golden Hour in protected local storage. An earlier unversioned appearance without a soundtrack key, an existing roster or a legacy library inherits Original. The factory name migrates in memory. An explicit family name saved with the current schema is preserved even if it matches an old default. A prior installation with no saved local state cannot be distinguished from a new install.

The shared Core package contains [CinemaBrand](../Packages/LeliBrambasCore/Sources/LeliBrambasCore/CinemaBrand.swift), [CinemaScore](../Packages/LeliBrambasCore/Sources/LeliBrambasCore/CinemaScore.swift), ten short 48 kHz stereo AAC files and a measured waveform index. Apple TV uses the package resource bundle. This project links Core statically and copies the same Scores folder. Original uses the unchanged MP3. The playback actor gives video and live channels priority, uses an ambient session for music, and serializes preview stop and launch teardown. Reduce Motion fades the tail within the shorter existing timeline.

[Artwork preparation](../AssetSources/README.md) covers the iPhone, iPad and tvOS catalogues. The display name, launch glyph and icon are independent of family preferences. Scheme names, bundle identifiers and storage paths remain stable.

### Catalogue and playback

The app compiles the existing Apple catalogue loader and links the shared LeliBrambasCore sources. Priority orders categories, upload time orders recent additions and Search folds case, width and accents. For You uses the active viewer’s history and favourites. A priority of −1 permits browsing a coming-soon title. Playback requires current eligibility and an available source. Legacy Cloudflare watch links are upgraded locally before resolution.

The native AVKit player uses the resolved source and offers scrubbing, routing and Picture in Picture where supported. Resume positions are saved every five seconds and at pause, background, exit and completion. Resume begins at five seconds and ends at 94%. Turning off history stops new records. Streaming and download cellular preferences are separate and initially off.

**TV** has independent channel clocks and a persistent player. Tuning uses wall time since each saved anchor modulo the sum of valid durations. Going Live or returning to the foreground rejoins the current slot. Collection lineups follow eligible films. Saved playlists, order and the last channel belong to the viewer. Channels never write on-demand progress. A cancellable 30-minute sleep timer stops playback.

### Downloads

Start from Details or the on-screen film control. Open Downloads from Home or Library. The app-lifetime manager associates each transfer UUID with its initiating viewer, reconnects to background sessions, and checks for missing or purged files. Eligible progressive MP4 files use URLSession download tasks. Finite, playable, unprotected HLS uses AVAssetDownloadURLSession and an offline asset-cache check. A streamable title may have no downloadable rendition. No alternate URLs are inferred.

An offline start uses only verified local copies for the selected viewer. Transient errors retain them. An authoritative empty result, revoked access, removal or loss of eligibility invalidates copies, including those held by inactive profiles. A device without a connection can learn of a server-side revocation only on a later response.

### Admin and local events

The video library lists only films returned to this client. Normal edits, deletion, AI cover generation, photo and frame choices, upload progress and publication are simulated. No upload or write endpoint is called. The cover pool contains exactly five generated scenery images from the existing MyPremiereCore demonstration. The Stock image sets in Assets.xcassets are compiled for the app. Raw preview files, the test movie, overrides and test launch options are excluded from Release.

A demo entry has its own negative ID, title, scene, release time and positive source ID. Selecting an eligible original provides genuine playback. The schedule, attendance and reminders persist on this device across profile changes. The device clock gates every catalogue route and playback request. A downloaded original can supply an offline release. There is no remote invitation, shared server clock, group playback or background notification. Clearing demos leaves the originals and downloaded media in place.

### Data and privacy

Library-v1 and Appearance-v1 remain readable. The original unscoped library moves once to the first selected profile without replacing an existing file. Local metadata, appearance and media are protected and excluded from backup. Offline snapshots keep minimal display metadata and optional poster thumbnails. The app’s index stores no stream URLs or signed credentials. Normal app storage uses Application Support and system-managed HLS packages. A managed Simulator that denies atomic replacements can use an installation-specific temporary root for Debug synthetic tests only.

The privacy manifest was reviewed against the current calls. The client adds no tracking or analytics, uses protected files for preferences, and totals downloaded file sizes without querying free disk capacity or file timestamps. The app switcher shield is a local display preference. Review server logging and retention independently before distribution.

Apple references include [Designing for iOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-ios/), [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons/), [AVRoutePickerView](https://developer.apple.com/documentation/avkit/avroutepickerview) and [Offline playback and storage](https://developer.apple.com/documentation/avfoundation/offline-playback-and-storage).

## Reproduce the checks

Run in this directory with the selected Xcode toolchain. Supply an installed simulator name. The offline suite intentionally skips the live network test. Successful and failed test bundles remain local under the ignored `../BuildArtifacts/Premiere` directory.

```sh
./Scripts/verify-simulator.sh "iPhone 18 Pro Max"
./Scripts/verify-simulator.sh "iPhone 17e"
swift test --package-path ../Packages/LeliBrambasCore
```

The offline UI test generates a synthetic film in the test runner and serves it over loopback. It downloads the bytes, shuts down the origin, terminates the app, relaunches offline, selects the same viewer and checks local playback, seeking, resume and deletion. It cannot substitute the bundled clip. The other UI tests can optionally use local 16-second scenic movies with `--scenic-fixtures` on Simulator. They fall back to the existing Debug movie when the local clips are absent.

To export only named synthetic screenshots from a saved test bundle, use `./Scripts/export-screenshots.sh /path/to/Premiere.xcresult /path/to/new-folder`. The script accepts the UI suite's numbered PNG attachments and ignores unrelated logs, recordings and diagnostic attachments.

To verify a live stream privately, select **Premiere Live Check** in Xcode and choose **Product → Test**. It fetches the live catalogue, uses a muted AVPlayer and checks that playback advances with a video frame available, then seeks to three seconds and verifies continued playback. It does not display, export or attach the frame. Switch back to **Premiere** afterwards.

For a local unsigned device archive, choose an unused path and run the following. The check verifies the icon, platform, ID, version, symbols, privacy manifest, transport restrictions and absence of debug media. It does not contact Apple.

```sh
archive="../BuildArtifacts/Premiere/Premiere-$(date +%Y%m%d-%H%M%S).xcarchive"
xcodebuild -project Premiere.xcodeproj -scheme Premiere -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" \
  CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES archive
./Scripts/check-archive.sh "$archive"
```
