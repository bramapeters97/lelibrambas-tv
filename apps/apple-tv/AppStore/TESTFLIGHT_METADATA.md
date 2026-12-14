# TestFlight metadata draft

Replace all angle-bracket placeholders before enabling testers.

**Beta app description**

Native Apple TV client for the MyPremierePlus film archive. This beta validates live-catalogue browsing, search, details, public poster artwork, retry/error states, and native video playback.

**Feedback email**

`<TESTFLIGHT_FEEDBACK_EMAIL>`

**What to Test**

1. Launch and confirm Home appears directly without login or activation.
2. Relaunch and confirm the current catalogue is requested again; network failure must show the existing retry state.
3. Browse Home and Collections; test long titles, empty states, loading, and Siri Remote focus order.
4. Search for a catalogue title and open its detail page; confirm its preview begins after one second.
5. Start playback; test play/pause, ±10-second seeking, scrubbing, audio, Back, and replay.
6. Test network loss and unavailable video recovery.

**Login instructions for testers**

No login, account, gateway, or activation is required.

**Known limitations**

- Video playback requires internet access to Cloudflare Stream.
- No offline download or public account registration.
- The beta expires according to Apple’s TestFlight window.
