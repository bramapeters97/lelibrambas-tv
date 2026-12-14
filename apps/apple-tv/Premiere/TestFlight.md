# MyPremierePlus · Draft beta notes for 1.0.0 (3)

## Beta description

Rediscover the family archive on iPhone or iPad. Browse films by collection, search by year or a word from the description, and pick up where you left off. Your favourites and viewing history stay on this device.

## Release notes

Choose a profile beneath a family film, customise Home, tune into a programme already under way or save an eligible film for offline playback. Family premieres use a real countdown and an existing film on this device. Admin roles, uploads, edits, deletion and AI covers are local demonstrations. Streaming and downloads over cellular are off by default.

## What to test

Use Wi-Fi first. Please keep films and screenshots within the family. Report the device model, system version, build, steps and what happened. Leave private titles, images and stream links out of feedback.

1. Open Home, pull down to refresh and browse a collection. Open a film from its artwork. Check that a coming-soon title is browsable but cannot play.
2. Save a favourite and relaunch. Check Library. Search by a title fragment or a description, change the year and category, and clear the filters.
3. Play a film, rotate, seek to the middle and watch for at least ten seconds. Close it. Check Continue Watching and History. Quit and reopen, then resume. Try Start from beginning. Play to the end and check the film leaves Continue Watching.
4. On a compatible device try Picture in Picture, return to full screen, and try AirPlay with a trusted receiver. Check interruptions, lock and unlock, and disconnecting the receiver.
5. In Settings, turn off history and confirm that new plays do not update it. Clear history, confirm favourites remain and test the app-switcher privacy option. Check offline retry, large text, VoiceOver and Reduce Motion.

6. Edit initials and a symbol. Switch profiles and check that downloads, favourites, history and playlists stay separate. Check the family intro, photo crop and appearance across a restart.
7. Save an eligible MP4 and an eligible on-demand HLS film. Pause and resume, switch profiles during transfer, then relaunch in Airplane Mode. Check playback and seeking. Remove only the local copy. Restore Wi-Fi and confirm the original is unchanged.
8. Switch TV channels, return to Live, rotate and wait through a film boundary. Try headphones, an interruption, a receiver disconnect and the sleep timer. Check that regular film progress is unchanged.
9. On the first profile tap the Admin shield and schedule a 30-second sample, return to Home, join, save a reminder and let the timer reach zero. Verify the app waits for Play now. Clear the demonstration in Admin.

10. Open Settings with the sliders. Under Customization, choose Theme and audition a score. Preview, save and relaunch. Check Silent with the intro enabled. Confirm the original jingle remains selectable and that editing the family name leaves the app name unchanged.

## Release operator

1. **Confirm access boundaries before sharing.** The viewer uses the existing read-only API and streaming URLs. A previous live check played a stream without a client account. Current synthetic runs skip the live check. A TestFlight invitation limits access to the build. Anyone with a working media link may still be able to use it. Review the Worker, artwork protection, link expiry and Cloudflare Stream settings. If membership enforcement is required, protect all three on the server and support that flow in the app before distribution. Never embed admin or service credentials.
2. Run the simulator suite from the README. Verify a physical iPhone, particularly media routing, backgrounding, privacy and the oldest OS you intend to support. Do not send real media to third parties for testing.
3. With the owner's signing approval, select the enrolled Apple Developer team under **Premiere → Signing & Capabilities**. Confirm the team controls the proposed explicit iOS ID `com.lelibrambas.plus.premiere` or register it. Confirm or create its iOS record in App Store Connect. Leave the existing tvOS app and other phone IDs untouched. If the product should instead share an existing App Store record, decide that before registration. Verify that version 1.0.0 build 3 is unused for the new ID, increment the build if needed, and use the owner's authorized contact email and privacy information. No email or account data is included here.
4. Review server/CDN log retention and App Privacy answers with the owner. Confirm export compliance for the actual binary. The client uses Apple's HTTPS stack and media frameworks. No tracking SDK or custom cryptography is included.
5. Choose **Premiere**, **Any iOS Device (arm64)**, then **Product → Archive**. Use the new signed archive in Organizer, check signing and run **Validate App**. The unsigned engineering archive cannot be installed through TestFlight as supplied.
6. **Stop before upload.** Only after explicit owner approval use the internal TestFlight distribution option and add authorized internal testers. Enter the beta description and testing instructions above. Do not submit a public version or start an external beta.
