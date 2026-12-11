# RemoteFM1 for iOS (plan)

Status (2026-10-28): on the owner's iPhone: M1 passed (Bluetooth, FM-1 7938); the store build (FIZZ, Saadet, Boardwalk,
LOOM-8) on TestFlight (build 4); USB audio through the FM-1 clean with render ahead (section 9); M7's imported .rfm1 firmware works (15 files; ChoralRoot
.rfm1 at about 36 % of the core thread's time). Earlier: M0 done; M1 built; M2's and M3's simulator parts done (README.md says how to build and test).
On the simulator, with the fake unit: the app sends the test pattern and shows panel events; ChoralRoot, Felucca
and Melodee run in the standalone app and in the AUv3, and make sound; AU instances keep their core and flash in
`fullState`, and share one FM-1 through the lease (section 4: takeover both ways, reconnect after a reload, between
the app and the extension). Nothing yet on the iPhone, the real "FM-1 7938" or a real host (AUM, GarageBand): the
device parts of M1–M4. Owner's decisions in section 7.

An iPhone/iPad host for FM-1 firmware cores, with a real FM-1 running RemoteFM1 firmware 0.2.2 as the panel: keys,
buttons, encoders and MASTER come in; the firmware's 240×240 screen and LEDs go out; sound plays on the iOS device.
One app, two forms: a standalone app and an AUv3 instrument (AUM, Logic for iPad, GarageBand, ...).

## 1. What it reuses

| Piece | From | On iOS |
| --- | --- | --- |
| libremotefm1: codec, screen encoder, panel, session, fake unit (`host/src/*.c`, `host/include/rfm`, `proto/rfm1.h`) | RemoteFM1 0.3.1 (tag v0.3.1, e6fa19d, MPL-2.0; `vendor/RemoteFM1`, its own submodule) | as is: portable C99, no OS calls. Bluetooth pacing, lossy tiles and HOLD (whole screen changes) are already in it; 0.3's MIDI_IN (the TRS jack's MIDI) and 0.3.1's TOUCH and SA_INFO (user banks) too |
| CoreMIDI back end (`plugin/RemoteMidi.c` + `RemoteCandidates.h`, RemoteFM1's `host/src/macos/host.c` glue) | FM1VST 0.6.2 | CoreMIDI's API is the same on iOS; built with `RFM_NO_LIBUSB` (no vendor bulk on iOS: SysEx only, over Bluetooth or USB) |
| `RemoteLink` (session thread, event queue, triple buffer) | FM1VST `plugin/RemoteLink.*` (no JUCE) | as is, except its unit lock (flock), which is replaced by the lease in section 4 |
| Device (clock, resampler), core descriptor ABI 6 (`engine/`, `core-api/fm1core.h`) | FM1VST | as is |
| Core loader (`engine/cores.cpp`) | FM1VST | replaced: slots instead of copies (section 3) |
| The cores (`core-glue/`, `cores/` submodules, `cmake/FM1Cores.cmake`) | FM1VST | cross-compiled for iOS (arm64 device, arm64 simulator) |
| Test pattern (`host/tools/fm1remote/patterns.cpp`) | RemoteFM1 | M1's screen, before any core |
| Bluetooth sheet (`CABTMIDICentralViewController`), Xcode setup | FIZZ iOS (`FMToneSeq` branch `ios-app`) | same approach |
| Installing RemoteFM1 on the FM-1 (the FM-1's USB-MIDI update protocol, `.fwsc` checks, resume) | FM1Kit 0.4.x (Drew Robinson, MIT, `github.com/ocean/FM1Kit`), a Swift package | as is, through SwiftPM (`.upToNextMinor(from: "0.4.5")`); section 13. It replaces the website's installer, whose code is GPL |

FM1VST goes in as a git submodule at `v0.6.2` (it pins RemoteFM1 at exactly v0.2.2, `59a5b52`, and the cores).
Nothing in either repo is edited from here; a change they need is reported to them.

## 2. Engine choice: a native Swift/AUv3 shell, not JUCE

- **Native.** SwiftUI app + AUv3 extension (Apple's Audio Unit extension template: Swift UI, a C++ render kernel)
  around a shared framework, `RFMKit`, holding libremotefm1, the CoreMIDI back end, `RemoteLink`, the Device and the
  cores. The render kernel is fm1remote's engine: the core runs on the render thread; panel events come in through a
  lock-free queue; the LCD and LEDs go out through a triple buffer.
- **Why not JUCE.** FM1VST's JUCE plugin is mostly a desktop UI (Editor, PanelComponent, Sheet: about 6,000 lines)
  that the FM-1 itself replaces here. Its macOS-only parts (dylib copies, libusb, video recording) need rewriting for
  iOS anyway. The AUv3-specific work (state, the shared session, the Bluetooth sheet) is simpler in native code.
  JUCE 8 is AGPLv3 or commercial: one more licence to settle. Native drops all of that. The cost: the AUv3 boilerplate
  and, later, the parameter tree, which we write ourselves.
- **No emulator engine.** fm1emu (Rust) runs real firmware binaries, but iOS forbids JIT, and its interpreter runs
  Felucca at about 0.9× real time natively on an M5 Max (emulator evaluation, 2026-10-27). Too slow on a phone.
  Native cores built in; imported firmware is section 9 (measured on the iPhone, 2026-10-28).

## 3. One firmware image per instance: slots

A core is the firmware compiled as one unit: all of its state is C globals. On macOS FM1VST gets one copy per
instance by copying the dylib to a temp file and loading the copy. On iOS, loading code from outside the signed
bundle is not allowed in App Store/TestFlight builds, and may not work in dev-signed builds either (to test).

Plan: each core is built once, then placed in the bundle as N separate signed frameworks (`FM1Core_choralroot_1` ..
`_4`, the same binary with a different install name). A new instance takes the first free slot of its core in its
process. Slots that are never loaded cost nothing at run time. A fifth ChoralRoot in one host shows "at most 4
ChoralRoot per host". Every instance of our AUv3 in one host app runs in the same extension process (seen in M2 on
the simulator: two instances, one pid; to confirm in AUM and GarageBand), so slots are per host app.

Measured in M3 (iOS simulator): a slot is 1.0–1.2 MB on disk, so 4 slots of the 3 cores add 13 MB to the app (about
120 MB if all ~30 cores shipped this way). A booted slot adds 2.5 MB (ChoralRoot, Felucca) to 3.2 MB (Melodee) of
memory; FIZZ (added 2026-10-28) 4.7 MB, and its renders average 0.66 ms per 512 frames (6 % of the buffer: it draws
with plutovg) against 0.1–0.26 ms for the others. Saadet (added 2026-10-28): a slot is 0.55 MB on disk, a booted slot
2.4 MB, renders 0.08 ms per 512 frames (0.7 %). Boardwalk: 0.6 MB on disk, 2.5 MB booted, 0.14 ms (1.3 %). LOOM-8 0.9.3: 0.95 MB on disk, 2.6 MB
booted, 0.10 ms (0.9 %). `dlclose` really unloads a slot on macOS and the simulator, so a slot
is reusable after a firmware reboot (the loader retires a slot whose image stays mapped). The extension's memory limit
can only be measured on a device.

How the cores are built: `cores/CMakeLists.txt` uses FM1VST's `FM1Cores.cmake` and the cores' glue as they are, and
links each core's objects into a framework exporting only `fm1core_get`. The cores' generate steps write into the
firmware tree, so `scripts/build_cores.sh` builds from a copy under `build/cores/src`, never in vendor/. The only
iOS change a core needed: ChoralRoot's debug profiler includes `<libproc.h>`, which iOS lacks; `cores/ios/libproc.h`
stands in for it (the profiler then reads 0, as on any non-Apple host). FM1VST's conformance test passes on our
macOS builds of the three cores.

## 4. AUv3: sharing one FM-1 between instances

### What the firmware does with a second host (PROTOCOL.md section 2)

- HELLO is answered at any time. HELLO_R byte 58 (`session8`) says whether a session is running, not whose.
- A SESSION start always wins. On the same transport it restarts the session; on another transport it moves the
  session there. There is no owner check.
- Panel events and SysEx replies go to the session's MIDI port, so CoreMIDI delivers them to **every** client
  connected to the FM-1's source.
- libremotefm1 restarts a session it thinks it lost (no PANEL_R for 1.6 s, or one without the session flag). Two
  hosts both running libremotefm1 therefore take the unit back from each other, again and again.

So the device can't share. The instances must agree among themselves, and only one runs a session at a time.

### The design

- **Instance ID.** Each instance has a UUID, saved in its AU state, so it survives the host reloading the
  extension or the project.
- **The lease.** A small shared record in the App Group container (mmap'd, no file lock): owner UUID, an epoch
  (bumped on every takeover), the owner's heartbeat time, its host and core names (for the "in use" text). File locks
  are not used: iOS kills a suspended app that holds a lock in a shared container (0xdead10cc), and a suspended owner
  would hold the unit forever.
- **"Use this FM-1"** (one tap): write self as owner with epoch + 1, post a Darwin notification, wait up to 300 ms for
  the old owner to confirm it let go (a suspended owner can't send anyway), then start the session. The SESSION start
  resets the unit (black screen, LEDs off), and the new owner sends its full screen.
- **The old owner** checks the epoch before every send burst on its session thread, and on the notification. On a
  newer epoch it stops sending at once, closes its CoreMIDI links and does **not** send SESSION 0 (that could end the
  new owner's session). It keeps running headless: sound and host MIDI work, and its UI shows "Panel in use by
  <host> / <core>" with the same button.
- **Non-owners** keep no CoreMIDI connection to the FM-1, so they never see its panel events.
- **Suspend and reload.** When the host is suspended, the unit ends the session by itself after its keepalive (3 s).
  When the owner wakes, libremotefm1 finds the unit and starts again, unless the epoch moved. A reloaded instance whose
  UUID is still the lease's owner reconnects without a tap. A new instance takes the unit only if nobody holds it
  (heartbeat older than 3 s). Otherwise it waits for a tap.
- **Across devices.** A Mac running FM1VST and an iPhone running this app will fight over the unit as above. The app
  can only say so ("the FM-1 has a session from elsewhere": HELLO_R `session8` = 1 with no lease owner). The fix
  belongs in the protocol (e.g. an owner token in SESSION, or a "taken" notice): proposed to RemoteFM1, not done here.
- **As built (M4).** The record is 4 KiB, `lease.bin` in the App Group (`RFMCore/RFMLease.cpp`); the rules are in
  `RFMKit/PanelSession.swift`. RemoteLink's session thread checks the epoch before each run, pump, frame and poll;
  on a newer epoch it drops the run (no SESSION 0), closes its CoreMIDI links, then acks. A deallocated owner sets
  the pid to 0 and keeps its UUID, so a reload reconnects. Instances that come back together wait 2 s before
  claiming a free or stale unit. A restored UUID that is already live (a duplicated track) gets a new UUID and never
  claims by itself. "The FM-1 has a session from elsewhere" is a guess: HELLO_R's session flag with no owner here
  in the last 6 s. Limit: between the epoch check and a write already under way, a stale owner can still finish
  that one write (microseconds); the new owner starts only after the old one's ack. On the simulator an ack took
  2 ms, within one process and between the app and the extension.
- **Fallback without an App Group** (if one turns out not to work for an extension): Darwin notify state
  (`notify_set_state`, 64 bits: a short owner ID + epoch) carries the same lease, without the host/core names. M2 on
  the simulator: the App Group container, an mmap'd file in it, Darwin notifications and notify state all work between
  the app and the extension, so the fallback is likely unneeded (to confirm on a team-signed device build).

## 5. iOS and AUv3 constraints

The M2 column is what the iOS 27.0 simulator showed (`scripts/sim_autest.sh`: the app loads the extension twice out
of process, renders, restores state, and collects the probes). Simulator results can differ on a device; the same
probes run on the iPhone from the app's "AU test" button.

| Constraint | Plan | M2 on the simulator | Still needs the device |
| --- | --- | --- | --- |
| CoreMIDI from inside an extension: not confirmed by Apple's documentation | Fallback A: the standalone app as a bridge (shared-memory ring in the App Group); it must be running. Fallback B: the host's MIDI routing (AU MIDI out → FM-1, FM-1 → AU MIDI in); works in AUM, not in GarageBand | client and ports created (status 0) inside the extension; the simulator lists no MIDI endpoints at all, in the app or the extension | whether the extension sees the FM-1 and can run a session |
| Bluetooth pairing UI | in the app (`CABTMIDICentralViewController`) and inside the extension's view. Hosts have their own (AUM's Bluetooth MIDI button) | presents inside the extension and scans. On iOS 27.0 the panel crashed in the app and the extension (`UIScreen.main.applicationFrame` is NaN there); `RFMKit/UI/BluetoothSheet.swift` builds its table itself only in that case. SwiftUI `.sheet` crashed in the extension too: it presents with UIKit | real pairing; whether iOS 27 devices have the same bug |
| The Bluetooth link belongs to the app that made it: FIZZ saw it drop when its app was relaunched | if a link made in the app doesn't survive the app closing, pair from the host or from the extension | not testable | device only |
| USB on the owner's iPhone 13 Pro Max: with FIZZ, the FM-1 did not appear over the Lightning camera adapter | Bluetooth first. USB is tested on a USB-C iPad when there is one | not testable | device only |
| Render thread | no allocation, no locks: Device and the queues already are. The core's `frame()` (screen drawing) ran there too, as in FM1VST (M7: the core now renders ahead on its own thread, section 9). 44.1 kHz resampled to the session rate | C++ kernel renders silence, takes host MIDI; a std::thread in the extension keeps running while it renders | timing under load |
| Memory | measured with 1, 4 and 8 instances | `os_proc_available_memory` is 0 (no limit on the simulator); footprint ~23 MB | the real limit: device only |
| State (`fullState`) | core id, version, instance UUID, settings, and the 1 MiB flash image compressed (`flash_sync` first). A core whose version changed boots from the saved flash as FM1VST does | M4: core id and version, settings and the flash (LZFSE: 1 MiB → ~1.3 KB for a near-empty image) survive a restore into a new instance; ChoralRoot's saved tempo comes back | real hosts' project save and reload |
| Background audio (standalone) | `UIBackgroundModes: audio`, an active audio session, so the unit keeps its panel while the app is in the background | key added; the session activates | behaviour in the background; the save-on-background path (not run headless) |
| Cores on the render thread (M3) | the core runs in the AVAudioSourceNode's callback; with sound off, on a timer thread | 48 kHz, 512-frame renders: average 90–190 µs (1–2 % of the buffer), one early peak of 3.3 ms on the iPhone simulator; sound after the fake unit's key presses on all three cores | timing on the iPhone 13 Pro Max; Melodee's `swapcontext` (deprecated API) on a device; a team-signed build loading the slot frameworks |
| Cores in the AU's render kernel (M4) | `rfme_render_midi`: host MIDI applied at its frame, the core's MIDI out to the AU's MIDI output | two instances (ChoralRoot, Felucca) in one extension: average 50–120 µs, max under 0.7 ms per ~470 frames at 44.1 kHz; host notes sound | timing in AUM/GarageBand; many instances; the MIDI output (built, not tested); host SysEx to the core (not passed yet) |

## 6. Milestones

Each one ends in something tested: on the Mac (`swift test`, ctest for the C), on the simulator headless (the fake
unit), and on the owner's device when it involves the FM-1.

| | What | Done when |
| --- | --- | --- |
| M0 | Skeleton: Xcode project (app, AUv3 extension, `RFMKit`), FM1VST submodule, libremotefm1 + CoreMIDI back end built for iOS | headless simulator build passes; libremotefm1's own tests pass on the Mac |
| M1 | Standalone: Bluetooth sheet, find the FM-1 by HELLO, session, test pattern; HELLO_R fields and link stats on screen. The fake unit for the simulator | on the owner's iPhone: the pattern moves on the FM-1, its keys light their LEDs on the pattern screen |
| M2 | AUv3 test run (no core yet): the extension loads in AUM; CoreMIDI from the extension; Bluetooth sheet inside it; App Group with the team; memory limit; the Bluetooth link after the app closes | each row of section 5 answered and written here; fallback chosen if needed. Simulator part done; device part waits for the iPhone |
| M3 | Cores on iOS: ChoralRoot, Felucca, Melodee cross-compiled, slots, Device on AVAudioEngine; FM-1 as the panel, sound from the phone; flash saved in Documents | play ChoralRoot on the FM-1, hear it on the phone; reboot keeps its settings. Simulator part done (fake unit, all three cores); device part waits for the iPhone |
| M4 | AUv3 instrument: render kernel, host MIDI in/out, `fullState`, the lease, "Use this FM-1", headless instances | two instances in AUM: one tap moves the panel; suspend and project reload reconnect. Simulator part done (`scripts/sim_aucoretest.sh`, a shared fake unit); device part waits for the iPhone |
| M5 | More cores (not gated), Tier 2 parameters as AU parameters, an on-screen LCD mirror and touch keys for use without an FM-1 | per core: its conformance test passes on iOS |
| M6 | The App Store build (section 7): the core flag, the permitted cores, App Review | when there are cores to ship. The flag is built (`RFM_STORE_BUILD`); the store build carries FIZZ |
| M7 | Imported firmware (section 9): the firmware folder, .rfm1 (Wasm) cores, `frame()` off the audio thread | a Felucca .rfm1 imported from Files plays on the iPhone next to the built-in FIZZ. Part 1 done (2026-10-28): the core backend interface (`RFMCoreBackend.h`, native cores behind it) and the render-ahead core thread (section 9). Part 2 built (2026-10-28): the wasm3 backend, the firmware folder, the App Group mirror, imported firmware in the app and the AUv3 (section 9); on the simulator Felucca and ChoralRoot .rfm1 play in both. Device part waits for the iPhone |
| M8 | MIDI controllers, MIDI learn and the OMX-27 (section 10): controller input in the app, learned knobs and buttons in the app and the AUv3, the OMX-27 in REMOTE mode in the app | a MIDI keyboard plays the keys, a learned knob turns KN1, an OMX-27 plays the FM-1 and shows its LEDs and screen, on the iPhone. Built (2026-10-29): the engine and Swift sides with their tests, the UI in the app and the AUv3; on the simulator the pages and learn mode are checked by screenshots. Everything with a real controller or OMX-27 waits for the device |

Code is written by Opus subagents, one milestone at a time; Claude designs, reviews and tests.

## 7. Decisions

Decided by the owner (2026-10-27):

- (2026-10-31) **Melodee is no longer built in.** The owner's word: Melodee comes as an .rfm1 from the catalog
  (melodee-1.5.1.rfm1, Kerem Kilic's latest release built as his official one, RemoteFM1FW 2026-10-31d), not the
  modified 1.4.5 core. The full build's cores are ChoralRoot, Felucca, FIZZ, Saadet, Boardwalk, LOOM-8;
  build_cores.sh removes slots of a core it no longer builds. A built-in core's memory (<id>.bin) becomes its .rfm1's
  at that one's first boot (CorePlayer.adoptBuiltInFlash, a safety copy first), so nothing played on it is lost.

- **Firmwares:** ChoralRoot, Felucca, Melodee first (M3), then the cores that aren't gated; never the gated ones
  (fm106, rainbow, fartmachine, x0x, nomansky, orbit, sloop, sloopdx).
- **Devices:** one universal app, iPhone and iPad. Developed and tested on the iPhone 13 Pro Max over Bluetooth;
  USB-MIDI when a USB-C iPad is available.
- **Test unit:** the RemoteFM1 unit that advertises "FM-1 7938".
- **Distribution:** this repo is GPL, and the owner also wants an App Store app. The owner has a paid Apple Developer
  account (this Mac's Xcode only lists the free Personal Team so far: sign in with the paid team before M1's device
  install).

### GPL and the App Store: two builds from one repo

GPLv3's terms conflict with the App Store's only for code by **other** people. The owner holds the copyright to their
own code (this app; libremotefm1; FM1VST's `engine/`, `core-api/`, `RemoteLink` and `RemoteMidi.c`: every commit
there is the owner's), so the owner may also publish it on the App Store. A core's glue goes with its core: some glue
files are copies of firmware code (e.g. `core-glue/fm1base/loom_*.c`, `core-glue/plat/x0x_*.c`). The cores are the
problem:

- Every core except amb is GPL-3.0-only, and none is the owner's alone. ChoralRoot (and PurpleMonkey, built on it) is
  a Felucca fork: it carries Leo Kuroshita's Felucca, Kerem Kilic's Melodee engines, Charles Vestal's Velo/MONK-1
  key sensing, SLOOP's resampler, Dexed (GPL-3.0-or-later), and a contributor's commits (genkigenki). It also compiles
  in Casio's CZ-1 preset tones and Sequential's Prophet-5 programs, for which no licence was granted.
- amb (Charles Vestal, on fm1-base) is MPL-2.0, which the App Store allows.

So:

| Build | Cores | How it ships |
| --- | --- | --- |
| **Full** (GPL) | every core that isn't gated | Xcode installs and ad-hoc builds on the owner's devices; the source is public |
| **App Store** | FIZZ (MPL-2.0, the owner's: `vendor/FIZZ`), Saadet (MPL-2.0, Kerem Kilic's permission; its store variant), Boardwalk and LOOM-8 (MPL-2.0, Charles Vestal), amb, plus each core whose authors all give written permission for App Store distribution | App Store / TestFlight |

- One build flag picks the cores (as FM1VST's `FM1_PUBLIC_BUILD` does). As built: every core is built; the Xcode
  setting `RFM_STORE_BUILD` (default NO) decides what `scripts/embed_cores.sh` puts in the app. YES embeds only the
  cores in `cores/store-cores.txt` (now `fizz`), removes other cores' slots left in the app, and fails the build if a
  core outside the list would be embedded or the list names one that wasn't built. `scripts/testflight.sh` archives
  with YES and checks the archive's cores. Xcode builds on the owner's devices keep all four cores (the owner,
  2026-10-28: TestFlight / App Store builds carry only FIZZ; later that day: and Saadet, Boardwalk and LOOM-8).
- **LOOM-8** (`vendor/loom`, 0.9.3, MPL-2.0 since 0.8): its factory closed hat (`app/samples/909_hat.wav`) is GPL-3.0
  and not in LOOM-8's firmware image; it is in none of our builds either. `build_cores.sh` does not copy the file and
  `cores/loom/gen_samples_rfm.py` makes the samples header with the hat's row empty (n 0), as the FM-1's image has it;
  the rest of the factory set is built in, as in LOOM-8's host build. FM1VST's own LOOM-8 core (0.6.1, GPL) is not
  built here.
- **Saadet** (`vendor/saadet`, Kerem Kilic, MPL-2.0 in its fm1-base build; he gave the owner permission to include it)
  bundles Roland's Juno-106, Sequential's Prophet-5/10 and Casio's CZ-1 factory sounds with no licence granted. Full
  builds carry them; store builds carry a store variant of the same core (id `saadet`, version `0.1.1-store`) built
  without them: `cores/saadet/store/` replaces the three generated bank headers with empty ones (Saadet has no switch
  of its own), and `scripts/embed_cores.sh` takes it from `build/cores/<plat>/frameworks-store`. The app falls back to the first core it has when a
  saved choice or a restored AU state names one this build lacks.
- To get a core into the App Store build, the owner asks its authors for an extra permission (GPLv3 section 7).
  There is a precedent: Leo Kuroshita let fm1-base take his Felucca code under MPL-2.0 (felucca-bsp#4). ChoralRoot in
  the App Store would also need the Casio and Sequential sound data left out or cleared.
- **Other people's libraries in both builds:** wasm3 (MIT, `RFMKit/Sources/CWasm3`), the four UI fonts (OFL) and
  FM1Kit (MIT, a SwiftPM dependency of RFMKit: the installer of section 13; its licence text is shown on the install
  page). MIT and OFL allow the App Store.
- **Contributions:** for the owner to keep shipping this repo on the App Store after others contribute, the repo
  needs either a section 7 permission for app stores in its licence, or a contributor agreement. Recommended: the
  permission, in `LICENSE`, before the first outside contribution. The owner decides.
- The App Store edition needs something to play from the first day: amb alone is thin. Until there is permission for
  more, the App Store app may not be worth shipping. Work on it waits until the Full build works (M4).

## 8. Risks

- CoreMIDI may not work inside an AUv3 extension (section 5): the fallbacks are clumsier for the user.
- Bluetooth only on the iPhone: about 35 KB/s with 0.2.2, so a page change takes a moment, shown whole (HOLD).
- The lease relies on every instance behaving; a crashed owner is only detected through its stale heartbeat (3 s).
- Slots cap instances per core per host (4 proposed).
- Cross-compiling ~30 cores: their generate steps need Python with Pillow and fontTools on the build Mac, and some
  glue may assume macOS (so far only ChoralRoot's `<libproc.h>`). Each core gets its conformance test before it
  ships.
- App size: 4 identical slots per core cost 4× on disk.
- The App Store build depends on other authors' permission; without it, only amb can ship there.

## 9. Imported firmware: .rfm1 and .fwsc

The owner's aim: users drop firmware files into the app's folder (Files) and switch between them. iOS loads no
unsigned native code and allows no JIT, so an imported firmware runs in an interpreter. Two kinds were measured on the
owner's iPhone 13 Pro Max (A15, iOS 26.3) on 2026-10-28. Details and raw numbers: `spikes/wasm-speed/README.md`,
`spikes/emu-speed/README.md`.

**.rfm1: a firmware's host build (the fm1core ABI, FM1VST's glue) compiled to WebAssembly**, run by wasm3 (MIT).
Audio is bit-identical to the native core. % of a 128-frame buffer at 48 kHz, chord held, mean / p99:

| | 1 instance | 2 | 4 | 8 |
| --- | --- | --- | --- | --- |
| Felucca | 6 / 13 | 13 / 27 | 26 / 54 | 51 / 110 |
| ChoralRoot (its screen redrawing) | 11 / 15, max 77 | 22 / 135 | | |

(Native: under 1%. WAMR's fast interpreter: the same within ~10%.)
- Sound costs 15–25× native. A screen redraw costs a few ms interpreted and ran inside the audio callback:
  ChoralRoot's redraws are what drop out. Running `frame()` off the audio thread is the key change.
- **Render ahead (built, M7 part 1).** Every core, native or Wasm, now runs on its engine's own core thread
  (`RFMEngine.cpp`), never in the audio callback. In audio mode the thread renders into a lock-free ring kept a host
  buffer + 6 ms ahead (`rfme_set_latency`), in 64-frame chunks; the callback only copies from the ring, queues the
  host's MIDI stamped with its frame and wakes the thread (a Mach semaphore). Latency = target + one chunk: 512 frames
  (10.7 ms) at 128-frame buffers and 48 kHz, 896 (18.7 ms) with the simulator's 512-frame renders; the AU reports it
  as `latency`. Host MIDI sounds exactly that much later than its frame, and the core's MIDI out keeps its place.
  Missing frames are silence, counted (underruns). The thread is a Mach real-time thread with the host buffer as its
  period and joins the audio workgroup (the AU's `renderContextObserver`; the app's output unit's
  `kAudioOutputUnitProperty_OSWorkgroup`). Without audio it runs the timer clock. Measured on the simulator (7 cores,
  48 kHz, 512-frame renders): the callback went from 71–962 µs average (FIZZ; max 3.2 ms) to 3–4 µs (max 12 µs),
  0 underruns; on the Mac, a frame() made 3 ms slower every 15 ms gives 0 underruns in 10 s of 128-frame callbacks,
  12 ms slower gives counted underruns. A host's offline render (`renderingOffline`) waits for the core thread.
  On the owner's iPhone 13 Pro Max (2026-10-28) it ended the dropouts heard through the FM-1 as a USB sound card
  ("works, drops, works" before; clean after). Measured on the Mac first (`spikes/usb-audio`): the FM-1's USB audio
  out doesn't drop with screen traffic at any rate; a late render reproduces the dropouts.
- Each Wasm instance has its own memory, so .rfm1 cores need no slots and have no 4-instance cap.
- **As built (M7 part 2).** wasm3 v0.5.0 is the `CWasm3` target (unchanged, -O3 in every configuration).
  `RFMWasmCore.cpp`: the loader checks a file as docs/RFM1-FORMAT.md says (the magic, the manifest, imports only from
  the WASI list with their signatures, the exports and theirs, one fixed memory of at most 32 MiB, active data only,
  then `rfm1_version`, `rfm1_layout`, manifest vs descriptor) and refuses with one line; `WasmCore` is the backend
  (each instance its own wasm3 runtime, the module compiled whole up front; the file's bytes shared). Loading an
  instance takes 13 ms (Felucca) / 17 ms (ChoralRoot) on the Mac. The folder is `Documents/Firmware` (Files app,
  `com.quixotic7.rfm1` opens in the app, "Add firmware…"); the app mirrors valid files into the App Group as
  `Firmware/<sha256>.rfm1` with `index.json` for the extension (`Firmware.swift`). Catalog key of an imported file:
  `rfm1:<sha256>`, so it sits next to a built-in core of the same id. Saved choices (the app's, the AU's `fullState`)
  keep kind, id, version, SHA-256; a restore finds the same file, else the same id and kind ("Felucca 1.6.2 instead
  of 1.6.1"), else the same id of the other kind, else the first core. A Wasm core over ~90 % of the audio time, or
  with repeated underruns, shows a note. Simulator (iPhone 17, 512-frame renders at 48 kHz, one instance): Felucca
  .rfm1 570 µs average per render on the core thread (5 %), max 1.3 ms; ChoralRoot 768 µs (7 %), max 3.8 ms, frame()
  max 2.7 ms; 0 underruns (native Felucca: 72 µs, 1 %).
- Porting was small: Felucca built unchanged, ChoralRoot with one stand-in header (`<os/lock.h>`).
- The format must fix: flat exported entry points (a host can't call wasm32 function-table pointers), wasm32 struct
  offsets (`fm1panel_t` matches; the descriptor doesn't), a fixed import list (a few WASI stubs), fixed memory, Wasm
  MVP + sign-ext, sat-float-to-int and bulk memory, no clock or entropy that changes the output.
- Licensing: the app ships only the interpreter; a user's .rfm1 comes from its author's release (GPL source there).
  FM1VST's glue could build .rfm1 files for the cores it already has, published with their source.

**Deleting (the owner's iPhone test: a long press was too hidden).** The Firmware page's Imported section has Edit: a
red minus per file, then "Delete?" in the row (no dialog, as in the sheet everywhere); Get firmware's page of an
installed firmware has Delete. Built-in cores can't be deleted. The selection moves first when it is the file
(`CorePlayer.replacement`: the same id's other file, newest, else its built-in core, else the first core), then the
file goes from Documents/Firmware and the mirror. An AU instance playing it keeps its loaded module (Restart works from
memory) and says the file was deleted; its project's next restore resolves its CoreRef as above. The folder shows in
the Files app and in a Mac's Finder: `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` are in
App/Info.plist itself (the INFOPLIST_KEY_ build settings didn't reach the merged plist), and `sync()` at launch makes
`Firmware/` with its README.txt.

**Get firmware (built).** The app lists .rfm1 files it can download, from feeds (`FirmwareFeeds.swift`):
remotefm1.com's `catalog.json` (entries with an `rfm1` object) and the RemoteFM1FW GitHub releases (`<id>-<version>.rfm1`
assets with their `sha256` digest), merged to one entry per firmware id at its newest version (numeric dot parts, a
pre-release below its release), each feed's copy kept as an alternative, details from the catalog's entry of the same
id. The id is the manifest's: where the site has the Hub's (krisjangle for kris_jangle), it comes from the release
file with the same SHA-256, else from the site entry's file name (`manifestIDs`). `FirmwareStore` fetches them (20 s timeout), keeps each feed's last good list in Caches (shown offline, with its
date), downloads over https only to a temporary file with progress and Cancel, refuses a file whose size or SHA-256
differs, then hands it to `FirmwareLibrary.importFile`, the path a manual import takes (the loader's check, the App
Group mirror). An installed firmware (its manifest's id and version) with a newer listed version shows Update;
updating removes the older files of that id, and saved choices fall back to the same id (`CoreRef.resolve`). Checks:
at launch at most once a day and when the page opens; no background fetch. Built-in cores of the same or a newer
version aren't listed. More feeds (a firmware author's own) are more entries in `FirmwareFeed.defaults`; there is no
UI for adding one yet. For App Review (2.5.2): the user picks each download, every file is verified (size, SHA-256,
the format's checks: imports only from a fixed WASI list, fixed memory), it runs only in the sandboxed interpreter,
and nothing runs until the user selects it.

**.fwsc: the FM-1's own package, run by fm1-emu's interpreter** (MIT). x real time at 240 MHz (the FM-1's clock),
idle / chord:

| | Mac (M5 Max) interpreter | Mac JIT | iPhone interpreter |
| --- | --- | --- | --- |
| Felucca 1.6.1 | 1.30 / 1.28 | 5.05 / 4.95 | 0.79 / 0.74 |
| stock M-VAVE V15 | 5.35 / 2.85 | 7.50 / 4.55 | 2.99 / 1.42 |
| ChoralRoot 0.27, one-core build | 1.36 / 1.26 | 5.02 / 5.09 | 0.73 / 0.69 |

- On the iPhone heavy firmware runs below real time: not even one instance of Felucca or ChoralRoot.
- fm1-emu already pre-decodes and caches blocks; no cheap 2× is left. A ~40-line fork gains ~6%.
- The biggest lever is the emulated clock: Felucca and ChoralRoot spend spare cycles in a key-scan busy wait. At
  120 MHz the Mac runs them ~1.8× faster with the same sound on the test input (iPhone estimate ~1.3×, not run), but
  firmware may depend on its real clock.
- ChoralRoot's dual-core builds don't boot on fm1-emu (it doesn't model the P33 power interface they use).

**Decision (proposed):** .rfm1 first (M7): the firmware folder, file types, a wasm3 host behind the same engine as
the native cores, `frame()` off the audio thread, and a build target in FM1VST that makes .rfm1 files. .fwsc
emulation stays a later option for light or closed firmware (stock V15 already runs at 1.4×), and on newer iPhones.
App Review may still object to running imported code (guidelines 2.5.2, 4.7).

## 10. MIDI controllers, MIDI learn and the OMX-27 (M8)

The website's three additions, as the owner scoped them: controller input and MIDI learn in the app and the AUv3,
the OMX-27 in the app only (the AU later). The website (js/midi-map.js, omx27.js, omx27-views.js, omx-link.js) is the
reference for behaviour and wording; the stored map uses its ids, so a map reads the same in both.

- **Controller input (app).** `ControllerInput` (RFMKit/MIDI) connects the CoreMIDI sources picked on MIDI & audio ›
  MIDI input (All, None, one device), never the FM-1 and never the OMX-27 while it is in REMOTE mode. Channel messages
  go to the engine (`rfme_midi_in`): learn, then the learned map (when Use learned knobs is on), then notes 53.. on
  the keys' channel play the keys (transposed, -2..+2 octaves), the rest to the firmware's MIDI in. "...and reach the
  firmware's MIDI in" also sends the key notes there. The AU gets its host's MIDI the same way (its own AUSettings).
- **Keys from MIDI and Use learned knobs** (the owner's wish: the firmware has MIDI of its own, so the host's mapping
  can get in its way). Keys from MIDI: Any (the default), a channel 1–16, or Off (a row that opens a page in the
  sheet: a SwiftUI Menu was clipped and couldn't be used in AUM on an iPhone, so the sheet has no menus, popovers or
  dialogs; a learned encoder's mode is a page too); notes on other channels go to the
  firmware. A note-off lets go of the key its note-on pressed even after the setting changed (`noteKey` per channel).
  Use learned knobs off keeps the map but skips it (`rfme_set_midi`'s use_map): what it held is let go, its pots
  start again from their next value, mapped messages flow on to the keys and the firmware; learn still works. Both in
  `AUSettings` (the old `notesPlayKeys` reads as Any or Off, and is still written for an older build).
- **MIDI learn (app and AU).** Knobs from MIDI › Learn closes the sheet: the learnable controls (7 encoders, MASTER, 14
  buttons) are outlined, a tap picks one, the next CC or note binds to it (the mode guessed for an encoder's CC).
  The map is global (`MidiMapStore`: `midi-map.json` in the App Group, a Darwin notification on save) and runs on the
  core thread (`rfme_set_midi_map`), so it works with no window open. A learned MASTER pot picks MASTER up: a mark
  shows where the pot is and a toast says where to turn it. Code: RFMKit/MIDI (the map, the store, learn),
  Faceplate/LearnMode.swift and LearnViews.swift (the faceplate), MidiSheet.swift (the sheet's pieces), Toast.swift.
- **The OMX-27 (app).** `OmxLink` (RFMKit/OMX27) puts it in REMOTE mode; its keys, encoder and pots play the panel
  through `PanelOmxTarget` (its holds are its own: a touch letting go never lets go of the OMX's), the app lights its
  27 keys and draws its 128 x 32 screen. `AppMidi` (App/) owns it for the app's life; it keeps playing in the
  background with the sound on, and its LEDs and screen are cleared when the app terminates.
- **Tested.** `swift test`: the map, learn and the engine's feed (MidiMapTests, MidiEngineTests), the OMX wire, views,
  screen and link against a fake OMX-27 (OmxTests), the faceplate's sources, pickup mark and learn mode
  (PanelMidiTests). Simulator screenshots: the MIDI page, the input list, learn mode (`-learn`, `-learnpick KN1`,
  `-demomap`), the AU's Knobs from MIDI page and learn mode (`AUPAGE=midi scripts/sim_autest.sh`), the Keys from MIDI
  and Knob mode pages (`-sheetpage keychannel|midimode`, `AUPAGE=keychannel|midimode`).
- **The FM-1's TRS MIDI in (app and AU).** RemoteFM1 0.3 (caps bit 9, `RFM_CAP_MIDI_IN`) forwards the MIDI arriving
  at the unit's TRS jack in a session (MIDI_IN 0x54: 1..64 bytes of whole messages, channel and real time;
  RemoteFM1's docs/TRS-MIDI-HOSTS.md). libremotefm1 checks the body and calls the session's `midi_in`;
  `RemoteLink::cbMidiIn` splits it by status into a queue (`popMidi`, session thread -> one consumer), and the engine
  that is attached to the link (the app's, or the AU instance owning the lease) pops it next to the panel events
  and sends each message straight to the core's MIDI in (`toFirmware`: not learnt, not mapped, no keys), as the
  website does (`site.midiIn`, the firmware's own MIDI in). A clock from the jack goes there too, alongside the AU's
  host clock if that is on. Counted in Diagnostics › Link ("TRS MIDI in"; `rfmc_status_t.trs_midi_in`). An older
  firmware never sends it: nothing changes. Tested: TrsMidiTests (the fake unit's jack, `rfmc_fake_trs`, through
  the echo core: split, in order, several bodies). A real FM-1 with 0.3: not yet.
- **Device only, not tested yet.** A real MIDI keyboard or controller (USB, Bluetooth), learning from it and the mode
  guess on its knobs, a learned control in an AU host (AUM) routing MIDI to the instance, a real OMX-27 (its REMOTE
  firmware, the handshake, LEDs and screen pacing over USB on iOS, auto-reconnect on plugging in), the OMX in the
  background, `willClose()` on termination.

## 11. AU MIDI: the firmware's MIDI in and out, the host's clock

The owner's wish: in an AU host the firmware gets the MIDI (FIZZ drives each track from notes and takes CCs for its
parameters), follows the host's clock and transport, and its MIDI out reaches the host.

- **The switches** (the AU's sheet, MIDI; per instance in `AUSettings`, so in `fullState`): Keys from MIDI (Any, a
  channel, Off: the default since 1.2), MIDI octave (0), Send the host's clock and transport
  (on), Use learned knobs (on). All but the clock as the app's; Off, every note goes to the core's `midi_in`
  (RFMEngine's host MIDI path, section 10).
- **The host's clock.** Hosts don't send MIDI clock to instruments, so the render block reads `musicalContextBlock`
  (tempo, beat) and `transportStateBlock` (moving, cycling, the cycle) every buffer and `RFMHostClock` (plain C++,
  `rfmhc_run`) makes the messages with their frames: 0xF8 every 1/24 beat while moving; Start at beat 0, else Song
  Position (the next sixteenth) and Continue; a negative beat (count-in) waits for beat 0; Stop; a jump (a relocate,
  a loop the host wrapped, or a cycle ending inside the buffer, at its frame) is Stop, Song Position, Continue. The beat
  is the host's each buffer: a tick is never sent twice, one a jitter skipped goes at frame 0, a position more than a
  tick off is a jump. They join the host's MIDI in frame order (RFMKernelImpl.h `hostClock`), on the same stamped
  path, so they reach the core a latency later like a note. Without both blocks (AVAudioEngine, the AU test host)
  nothing is sent. While on, 0xF8 FA FB FC F2 in the host's MIDI are dropped; turned off while playing: a Stop.
- **MIDI out.** The core's packets are stamped with the frame its clock ran that millisecond at (`render_frame()`, not
  the start of the 64-frame chunk), decoded into whole messages (1-3 bytes, SysEx up to 4 KiB) and given to
  `MIDIOutputEventBlock` at the render's sample time + their frame: a latency behind the host, with the core's sound.
- **A stream's first buffers (fixed 2026-10-30).** Each host event is stamped with the engine's stream (its epoch);
  when the core thread sees a new stream it drops only the earlier streams' events, never the current one's, so MIDI,
  clock and parameter events in the AU's first renders (queued before the core thread noticed the boot) reach the core,
  in order, any already past at the first chunk. Before, it emptied the queue: in a Release build Start and clock 0
  were lost about 1 run in 3. A core change mid-stream (load, boot, power cycle, the clock changing hands) still drops
  what the old stream queued, and the render block starts its host clock again for the new stream (`rfme_stream`):
  Start, or Song Position and Continue. A controller's MIDI (`rfme_midi_in`) was never affected: it is dropped only
  at a boot. Tested: `testMIDIInTheFirstRenderReachesTheCore` (20 fresh AUs), `testHostClockStartsAgainForANewCore`.
- **Tested** (Mac): `HostClockTests` (start at 0, mid-song, 24 per beat over 64/512/4096-frame buffers at 44.1 and
  48 kHz, a tempo change, stop and continue, a relocate, loops wrapped at and inside a buffer, a count-in, jittered
  positions, no context); `AUMidiTests` through the real render block with a test core that echoes its MIDI in
  (`rfme_test_load_echo`): the switches, the clock arriving a latency (+ at most a device block) after its frame,
  the setting and the host's own clock, no context no clock, and channel, realtime, Song Position and SysEx coming out
  of the MIDI output block. The simulator's AU test checks nothing is sent without a context
  (`AUPAGE=sheet:midi scripts/sim_autest.sh` shows the switches).
- **Device and host only, not tested yet.** AUM (or another host) with its transport running: FIZZ or another
  firmware following tempo, start, stop and loops; a host that wraps its cycle differently from either case here; the
  MIDI output routed to a MIDI monitor or another instrument (timing against the sound, the latency the host applies
  to it, SysEx); the host's own MIDI clock routed in with the setting off.

## 12. AU parameters: the panel and the firmware's own parameters for the host

The owner's wish: MIDI-mappable parameters for the AU, as FM1VST has them for the knobs and buttons, and the
firmware's engine parameters too. A host maps its MIDI to an AU's parameters (AUM's MIDI control) and automates them
(Logic, Cubasis); MIDI learn (section 10) stays the AU's own way, and both work side by side.

- **The tree** (`HostParameters.swift`): 129 parameters, fixed for the AU's life. Addresses 0..128 are the engine's
  indices (`RFME_HP_*`: never renumbered; new ones go at the end); identifiers are FM1VST's, so its mappings read the
  same: `knob_master` (0..1023), `knob_select`, `knob_presets`, `knob_algo`, `knob_1`..`knob_4` (0..1), `btn_fx`..
  `btn_octup`, `key_00`..`key_26` (0 / 1, held from 0.5), `t2_00`..`t2_79` ("P01".."P80", 0..1); groups Knobs,
  Buttons, Keys, Firmware. Overview: Knob 1–4, Master, Select, Presets, Algo.
- **The knobs** (FM1VST's `KnobParameter`, without Stepped and without the nudge on a device turn): the core's
  `knob_target(role)` binds a knob to a map entry (0..1 is its range) or to nothing: then it is relative, centred
  0.5, a host change becomes detents (24 per travel, the remainder kept), and 400 device ms after the host's last
  change it springs back to 0.5. The value text says what the knob does now ("Voicing: +3", "Strum Rate: 40 ms",
  "turn", "+2").
- **Tier 2**: 80 slots bound in map order to the entries without `FM1P_HIDDEN` (every built-in map fits: ChoralRoot
  77, Felucca 73, Melodee 78); a meta entry's slot shows its target, re-read when `param_epoch` moves; unused slots
  say "–" and do nothing. FIZZ, Saadet, Boardwalk and LOOM-8 publish no map yet: their slots are unused and their
  knobs relative. .rfm1 version 1 doesn't reach the map or `knob_target` (section 9): the same.
- **Names don't change.** `AUParameter`'s name and range are fixed once a host has the tree. Apple allows a new tree
  with KVO on `parameterTree`, but a meta slot's target moves with every screen and part (Felucca's E1..E8), each
  rebuild is an XPC round for an out-of-process AU, and whether a host keeps its mappings and automation across it
  (AUM, GarageBand, Cubasis) is unknown. So the names stay generic ("Knob 1", "P01") and the firmware's name is in
  the value text, as FM1VST does for its knobs: a mapping never breaks.
- **Host -> core.** The tree's implementor observer (`rfme_hp_set`, a queue the core thread takes at each chunk)
  and the render block's `AURenderEventParameter` / `...Ramp` (a ramp's end value at its start), queued with the
  host's MIDI, stamped, so they apply at their frame a latency later. On the core thread (`RFMHostParams.cpp`) a
  button or key is merged with the panel's own holds, a turn is the unit's encoder event, MASTER the pot's, a bound
  knob or slot the entry's `set()`. Nothing locks or allocates on the render thread.
- **Core -> host.** Every 33 device ms the core thread reads MASTER, the epoch and the bound entries' values and
  publishes what the host should show (a triple buffer); the main queue reads it 30 times a second and calls
  `setValue` for each value that differs from the parameter's, unless the host still has a write to it in flight
  (write counters). A value after the host's own write isn't told back (two read-backs held off, and the same step
  is left alone); our own `setValue` isn't sent back to the core.
- **Restoring a project.** The firmware's flash holds its state (`fullState`, section 5); MASTER, which isn't in the
  flash, is now in `fullState` too (`rfm1.master`). For 1 s of device time after a boot every host write is dropped
  and the host is told the firmware's values instead, so a host restoring parameter values after `fullState`
  presses no button, turns no knob and leaves MASTER alone. Writes are also dropped for 150 ms after a knob's
  retarget (they were meant for the old target).
- **Tested** (Mac): `AUParamTests` through the real render block with the echo test core's small map: the tree's
  shape and identifiers, buttons and keys (a press and release inside one buffer still presses), Knob Master, an
  absolute knob and its retarget (CC from the firmware's side), a relative knob's detents, remainder and spring
  back, render events, Tier 2 binding, a meta slot's relabel, unused slots, the firmware's change reaching the
  host's observers without an echo, writes dropped after a boot; ChoralRoot's, Felucca's and Melodee's real maps on
  the engine. The simulator's AU test (`scripts/sim_autest.sh`): the tree out of process (129, the identifiers) and
  P01's texts and a write to it reaching ChoralRoot's Voicing.
- **Host only, not tested yet.** AUM's MIDI control of the parameters (a CC on a relative knob: a pot turned slowly
  jumps after each spring back, as in FM1VST), Logic's and Cubasis' automation (read and touch: whether they show
  the value texts, and how they record the firmware's own changes, which come as plain value changes, no touch
  gestures), a host restoring parameter values later than 1 s after the state, many instances' 30 Hz sync.

## 13. Installing RemoteFM1 from the app

The owner's wish: the app also puts RemoteFM1 on the FM-1, so nobody has to go to the website to do it. The website's
installer is GPL JavaScript; the app uses **FM1Kit** instead (Swift, MIT, `github.com/ocean/FM1Kit`, 0.4.x: it speaks
the FM-1's USB-MIDI update protocol, checks `.fwsc` packages, resumes a cut-off install, and has a `SimulatedFM1`).
Nothing of the website's installer was read or copied.

- **Where.** Controls › Settings › FM-1 firmware › Install RemoteFM1 on the FM-1 (value: "0.2.3 available" when the
  FM-1's RemoteFM1 is older), and Diagnostics' unit card (the RemoteFM1 version from HELLO_R, "Update available",
  the same page). Code: `RFMKit/Sources/RFMKit/Install/` (the logic and the page), `PanelSession.hold(as:)` /
  `endHold(restart:)`; the app adds a row and the page (`MainScreen`), and the card's lines (`DiagnosticsScreen`).
- **Releases.** `https://remotefm1.com/installer/releases.json` (newest first: version, identity, licence, SHA-256 of
  `firmware/remote-<version>.fwsc`, an optional USB-only package, notes), the last good copy in Caches. The newest
  release's Bluetooth package is the default; its USB-only package and older releases (under a disclosure) can be
  picked. 0.1.x is not offered: it answers as M-VAVE's V15 (`FM-1_015`), so the result can't be checked. RemoteFM1's
  identity carries its version (`FM-1_52XXYYZZ` = XX.YY.ZZ).
- **Checks before anything reaches the FM-1** (`FirmwarePackages`): the download's SHA-256 is releases.json's (else
  refused and not kept), FM1Kit reads it (`FwscPackage`: header, chip, every part's checksum, a firmware and a loader),
  and its identity is releases.json's.
- **The panel lets go** (`PanelLinkPausing`, `RemoteController`): before FM1Kit's first message the app's link stops
  (its session ends, its CoreMIDI links close) and the app takes the lease as "Use this FM-1" does, then holds it
  with no session (heartbeaten, named "RemoteFM1 app / installing firmware"), so an AU instance in another app drops
  and none claims the FM-1 meanwhile; the page says so when another app holds it. After the install, or on leaving
  the page, the link claims again and starts if it was running. While the FM-1 waits in its loader (a cut-off
  install) the panel stays off it.
- **The flow** (`FirmwareInstaller`): Check the FM-1 (FM1Kit's `identify`: a unit in its loader is offered "Finish
  the install"; `check`: what it runs and what the install does), then confirm (FM1Kit counts any change between
  custom firmwares, RemoteFM1 0.2.2 → 0.2.3 too, as a firmware switch, which can erase projects and samples; a
  reinstall is confirmed too; the page says plainly "Updates RemoteFM1 0.2.2 to 0.2.3." and warns about erasing only
  for a switch from another firmware), then the install in a full-screen cover that can't be dismissed (FM1Kit's
  `InstallProgress`: getting ready, installing, checking, restarting), the screen kept awake (`isIdleTimerDisabled`)
  and a background task's grace period. Errors in FM1Kit's words (`FM1Advice`), "Finish the install" (`resume`, the
  same package) when it was cut off.
- **USB only.** On a device the transport is FM1Kit's `CoreMIDITransport` less the Bluetooth MIDI ports (their
  device's driver owner names Bluetooth). FM1Kit refuses to start when more than one FM-1 answers; the page then asks
  to leave only one connected (the unit can't be followed through its restarts by a serial number: FM1Kit notes that Felucca's USB device reports
  none, and RemoteFM1 0.2 uses felucca-bsp's).
- **The prompt** (the owner's iPhone test: the page was hard to find; `InstallPrompt.swift`). Nothing is sent for it:
  `FM1Ports` reads CoreMIDI's device list (RemoteMidi.c's candidate rule; plus a USB port named FM-1 or Felucca with
  other USB IDs, which RemoteFM1 never has). A candidate the app's link has searched for 6 s with no answer to HELLO
  gives "This FM-1 isn't answering as RemoteFM1. Install it?" (it may run another firmware, or be stuck); a port with
  other USB IDs, after 2 s, "isn't running RemoteFM1"; Bluetooth only: connect a USB cable. Install opens the page,
  Not now is kept per newest release (UserDefaults). A unit that answers with an older RemoteFM1 than releases.json's
  newest gets a small notice (the list fetched once per launch then). Never while an install runs or the page is
  open, while an AU holds the unit, or with the fake unit (DEBUG's `-fm1prompt` forces one for screenshots). The AU
  can't install: its FM-1 card says to install from the app when its link finds a candidate that doesn't answer.
  Unsure: the USB IDs and names of an FM-1 on M-VAVE's firmware (if it is neither 1209:0001 nor named FM-1 or Felucca,
  it isn't seen).
- **Simulated.** In the simulator, with the fake unit, and with DEBUG's `-installdemo check|writing|finished|cutoff`
  the FM-1 is FM1Kit's `SimulatedFM1` running RemoteFM1 0.2.2; nothing there makes a CoreMIDI client.
- **Tested.** `swift test` (`InstallPromptTests`: the prompt's rules, the port rule, the DEBUG prompt and Not now;
  `FirmwareInstallTests`): releases.json and its cache, the package checks with RemoteFM1
  0.2.3's real package (`Fixtures/RemoteFM1`), a full install 0.2.2 → 0.2.3 on the SimulatedFM1 with the loader's
  second read, a tampered download and a wrong identity refused (the panel never paused), a cut-off install resumed,
  a unit waiting in its loader, a switch from another firmware, no FM-1, and the app's link and lease held and
  released around an install on a fake link. Screenshots: `MATCH=install ONLY=phone scripts/sim_shots.sh`,
  `MATCH=prompt`.
- **Device only, not tested yet.** A real FM-1 over USB from an iPhone or iPad: the handshake with RemoteFM1 0.2.x,
  its felucca-bsp loader (`ota-FM-1_900`, "Felucca Update") through FM1Kit's write and check, the identity after
  the restart, the Bluetooth filter, the panel reconnecting afterwards, an AU in another app yielding, the screen
  staying on, and a cable pulled mid-write then resumed; the prompt with a real FM-1 on another firmware (USB and
  Bluetooth) and with an older RemoteFM1.

## 14. Sending a DX7 cartridge (user banks)

RemoteFM1 0.3.0 keeps a DX7 32-voice bulk dump (4104 bytes, `F0 43 0n 09 20 00`, 4096 data, checksum, `F7`) as a
user bank (RemoteFM1's `docs/CART-UPLOAD.md`, branch cart-upload). Settings › Send a DX7 cartridge (RFMKit `Cart/`):
`DX7Cart` parses a file (one or more dumps back to back), recomputes a wrong checksum, sets the channel to 0, lists
the 32 voice names, and refuses anything else in plain words. `CartSender` lets the app's panel go of the FM-1 as for
an install (the session ended, the lease held as "sending a cartridge"), waits 400 ms, sends each dump as one SysEx
(MIDISendSysex) to the FM-1 destination found by RemoteMidi.c's rule (`ControllerInput.isFM1`; several: the page
asks), 1 s between dumps, Bluetooth in 512-byte parts 100 ms apart, then restarts the panel. 0.3.0 sends no reply:
"Sent: the FM-1 should now show the new USER bank". App only (not the AU). The simulator, the fake link and DEBUG's
`-cartdemo` use `FakeCartTransport`, which sends nothing. An .syx opened from Files or AirDrop lands on the page
(imported UTI `com.quixotic7.remotefm1.syx`). Tests: CartTests.

RemoteFM1 0.3.1 (16 slots; `docs/CART-UPLOAD.md` "0.3.1" and PROTOCOL.md section 8 on the standalone branch):
`CartBanks.swift` has the SA_INFO (0x0B) / SA_INFO_R (0x4B) codec in Swift (rf_pack7's 7-in-8, little endian; the
vendored libremotefm1 has no SA_INFO) and `FakeFM1`, a pretend 0.3.1 (or silent 0.3.0) behind FakeCartTransport.
The transport also listens: CoreMIDI's input port on the FM-1's sources (RemoteMidi.c's rule), SysEx7 UMP put back
together. BANKS and NAME go raw on the FM-1's port at any time, the panel's session left alone (BANKS on the page's
appearance); TARGET, DELETE and the dumps go while the panel is paused, as before, and the list is read again before it
starts. Each dump waits for STORED (2 s) instead of the 1 s; no reply to BANKS within 1 s is 0.3.0: the plain send, "up
to 3 banks, sending only". The page: "Banks on the FM-1: n of 16", each bank's Replace (an .syx with one cartridge),
Remove (an inline confirm) and Rename (10 characters); statuses in plain words. The simulator and `-cartdemo` use a
FakeFM1 (the demo with 4 banks).

**Rename (2026-10-30).** On the owner's phone Rename "did nothing". The NAME bytes match the firmware byte for byte
(`F0 7D 52 46 0B 00 01 00 44 58 20 42 61 00 73 65 F7` for slot 0 "DX Base", testNameGoldenBytes) and sa_info_cmd takes
it in a session too; but the unit answers `01 slot 0` *before* writing: sa_ub_poll starts a directory job (a sector
erase, then the program) and BANKS lists the old directory, `busy` 1, until it commits. The app read BANKS once 200 ms
after the reply and called it done, so the old name came back. Now it reads BANKS every 150 ms until not busy and the
new name shows (3 s at most), and every outcome says what the unit answered: "renamed X", "status n" in words, "didn't
answer NAME", or "said yes (status 0) but still lists …". FakeFM1.nameLag models the late write.

**Pickers.** The .syx picker opens files in place (asCopy false; CartSender.read reads them security-scoped) so the
picked file's folder is known; it and Add firmware… (fileImporter, fileDialogDefaultDirectory) open in the folder last
picked from (PickerFolder: a bookmark of the folder, else its URL; gone: the system's default).

## 15. Audio output (the app)

With the FM-1 on USB it is also a USB sound card and iOS sends the app's sound there. MIDI & audio › Audio output shows
the route (AVAudioSession.currentRoute) and opens the system route picker (an AVRoutePickerView out of sight, its button
triggered from the row): iPhone speaker, AirPods (A2DP: the session is .playback, no mixing, which allows every output),
headphones, or the FM-1. A note under it says when the sound goes to USB. We never override the route. On
routeChangeNotification the name is read again and, when the engine stopped (the device in use gone), a new engine is
started (AudioRoute.action); a rate or buffer change posts AVAudioEngineConfigurationChange as before, which rebuilds the
engine at the new rate and the core's render-ahead with it. Not in the AU (the host owns its audio).

## 16. Velocity and pressure from the FM-1's keys (TOUCH)

RemoteFM1 0.3.1 (standalone 9c41a14, docs/VELOCITY-HOSTS.md there): HELLO_R caps bit 10 `RFM_CAP_TOUCH`; after each
SESSION start's ACK the host sends TOUCH (0x14, flags8: bit 0 velocity, bit 1 pressure); PANEL_R's flags bits 1 / 2
confirm it; then a key arrives as `9F 53+k v` (its own velocity) and its pressure as poly aftertouch `AF 53+k p`.

- **The host library.** RemoteFM1 0.3.1 (tag v0.3.1, e6fa19d) has 9c41a14's TOUCH code unchanged; the submodule is
  at it and every host source comes from it again. (Until it was released the four changed sources and their headers
  were carried in a temporary `vendor/RemoteFM1-touch/` overlay; it is gone.)
- **Where it is wired.** RemoteLink: `setKeyTouch` (an atomic; the session thread gives it to the session's
  `cfg.key_touch` at each run and `rfm_session_set_key_touch` when it changes); status touch wanted / in force (PANEL_R)
  / sent. rfmc: `rfmc_set_key_touch`, `rfmc_status_t.touch*`, `rfmc_event_t.vel`, `RFMC_EV_PRESS`, the fake's
  `rfmc_fake_key_vel` / `rfmc_fake_press` / `fake_no_touch`. RFMEngine: a key's down event's `vel` becomes its
  `key_vel` (0: 100 as before); `RFM_EV_PRESS` p becomes `key_lean` = (p * 100 + 63) / 127, 0 when the key is let go
  or the session ends; `rfme_status_t.key_vel_last` / `key_lean_last` for tests.
- **The setting.** `AUSettings.keyTouch` ("Velocity & pressure from my FM-1", default on; fullState's settings, the
  app's defaults): the app's MIDI & audio page, the AU sheet's MIDI section. Off: TOUCH 0 in a session (none sent at
  a start); the keys at velocity 100, no pressure. Diagnostics (app and AU): "touch": the firmware's cap, what was
  asked, what PANEL_R confirms. Firmware before 0.3.1: no cap, nothing sent, nothing changes.
- **Which cores use it.** Only cores that read `fm1panel_t.key_vel` / `key_lean`: ChoralRoot 0.25.1+ (full builds;
  not in the store build) and fm1-base apps with APP_TOUCH. The store build's cores (FIZZ, Saadet, Boardwalk, Loom)
  read keys on / off only, so they sound the same either way.
- Tests: TouchTests (TOUCH after the ACK only with the cap and the setting on, PANEL_R's confirmation, 9F / AF to
  key_vel / key_lean on the echo core, off in a session, a unit before 0.3.1).

## 17. The firmware's button names on the faceplate

RemoteFM1 docs/BUTTON-LABELS.md (button-labels, 22e9514). The running core's descriptor `button_names[FM1P_NB]`
(FM1P_B_* order), read when the backend is made (RFMNativeCore; RFMWasmCore through rfm1_layout's offset), is exposed
by the engine as `rfme_button_names` / `rfme_button_names_gen` (moves on every core or setting change) and
`rfme_set_button_names` (the setting). RFMKit `ButtonNames` holds the rules: trimmed, upper-cased; nil/blank: the
printed name; a list not 14 long, or the setting off: all printed; OCT-/OCT+ never renamed. `PanelFeed.names` follows
the engine; the buttons show the name (shrinking to half size, then "…"), a renamed one has its printed name small
above the top row / below the bottom row. MIDI learn's bar, toasts and the mapping list say "PERF (ARP)"; the AU's
button parameters keep their printed names, their value text uses the firmware's ("PERF: down"). Setting
`AUSettings.buttonNames` ("Firmware's button names", default on; the app's sheet and per AU instance, under View).
Names today: ChoralRoot KEY BASS LOCK OPT PERF LOOP; FIZZ TRACKS MIX LATCH SHIFT SOUNDS MIDI FX PATTERNS; Felucca,
Melodee, Saadet, Boardwalk, LOOM-8, AMB none. Tested by ButtonNamesTests (the echo core has names) and AUParamTests.

## 18. Never losing a user's data: states, backups, reset, web managers (planned 2026-10-31)

The owner's aim: a user never loses a jam, can back up and share firmware states, and uses the same state in the app
and the AU. Today each firmware has one flash file (the app's Application Support; an AU instance's in the host's
project), a new version boots the old version's flash (it may not read it, or wipe it), and an update of a downloaded
firmware deletes the older .rfm1. Built in this order, each step usable by itself:

1. **Safety copies and safe writes.** Before anything risky (a firmware version change, deleting a firmware, loading a
   state, a reset, a restore, a web manager's bank write) the current flash is copied into a history; also a rolling
   copy (the last 10 saves and one a day for a week, per firmware). Flash writes go to a new file, are checked, then
   swapped in, the previous one kept. **Start fresh…** (was Reset firmware…; on the Firmware and States pages): a safety copy, then a fresh flash.
   *As built (2026-10-31):* `FlashHistory.swift`. `FlashFile.write`: temp file, fsync, read back and SHA-256
   compared, the old file renamed to `<name>.prev`, the temp renamed in; a sidecar `<name>.json` (firmware id,
   version, size, hash). `FlashFile.read`: a missing/unreadable/wrong-size file falls back to `.prev`, the note shown
   as the player's message. `FlashHistory` (root Application Support/FlashHistory/<id>/index.json + <uuid>.bin; the
   root is a parameter for step 2's App Group): event copies (newest 30), rolling copies at most every 5 min (the
   last 10 and the newest of each day for 7 days, relabelled "daily"), no copy equal to the newest (an event relabels
   it). CorePlayer: every write may be a rolling copy; a boot whose sidecar names another version copies first
   ("before update a→b"; a file without a sidecar: "first safety copy"); `willDelete` and Get firmware's update
   (`willReplace`) copy first; `resetFlash()` (copy, the file, .prev and sidecar removed, a fresh boot),
   `restore(_:)` (copy, then written and booted), `safetyCopy(_:)` (the hook for loading a state / a manager's write).
   The AU: `resetFlash()` (copy into the extension's own Application Support, fresh boot; the host keeps it at its
   next save) and a copy before a restored state of another version. UI: Firmware page › Safety copies (Restore asked
   inline) and Start fresh… (asked inline); the AU's Firmware and States pages have it too. Tests: FlashHistoryTests.
2. **Named states, shared.** A States page per firmware: Save as, Load, Rename, Delete, the safety history. A state:
   the flash, the firmware's id and version, the date, the settings outside the flash (MASTER, ...). Kept in the App
   Group, so the app and every AU instance see the same library (the AU's sheet: Save to library, Load from library).
   *As built (2026-10-31):* `StateLibrary.swift`: the App Group's `States/<firmware id>/<uuid>.flash` (LZFSE, written
   by FlashFile: temp, fsync, read back, renamed in; no .prev) and `<uuid>.json` (SavedState: name, note, firmware id,
   name, kind, version, file hash, date, flash size and hash, MASTER, transpose, keys' touch, origin app/au). Settings
   kept: MASTER, transpose, keyTouch (they change how it plays); key channel, notes to firmware, learned map, host
   clock and button names stay the instance's / app's. One file pair per state, no index, no locks: a save writes new
   files (bytes first), rename rewrites one entry atomically, delete removes entry then bytes; a list skips entries
   without bytes and removes bytes without an entry after an hour. Changes post the Darwin notification
   `<group>.states` (forwarded in-process as `StateLibrary.didChange`; the history posts it too). FlashHistory: root the
   App Group's `FlashHistory` (`FlashHistory.shared`; no group: Application Support), one `<uuid>.json` per copy instead
   of index.json (an index is split when read); prune only removes or relabels entries it listed, so concurrent
   writers never drop each other's copies; each process moves its step-1 Application Support/FlashHistory into the
   group once (`migrate`, idempotent). CorePlayer: `library`, `states`, `saveState(name:)`, `loadState(_:)` (another
   firmware or a wrong flash size refused; "before load state" copy, flash written, core rebooted, MASTER event,
   transpose/keyTouch into midiSettings, "made with <v>" in the message); `libraryGen` follows the notification. The
   AU: `library`, `firmware`, `saveState`, `loadState`, `restore(_:)` (copy, then loadLocked with the bytes; the host
   saves it in its project at its next save, said in the note). UI: `StatesList` (Faceplate/StatesList.swift: Save as…
   with "<Firmware> <date>", rows name / date · version · made with, Load asked inline, … → Rename / Delete asked);
   the app's Firmware › States (with a Safety copies row); the AU's Firmware › States & safety copies (Save to
   library…, the list, Safety copies with Restore). Tests: StateLibraryTests (CRUD, two libraries on one folder with
   concurrent saves/renames/deletes, notification, two histories writing at once, step-1 migration, AU→app and
   app→AU round trip with safety copies and AU restore). sim_shots: phone-states, phone-states-save (-statesdemo,
   -statessave); sim_autest AUPAGE=states.
3. **Files.** `.rfm1state` (one file: a manifest and the flash) to share and import (Files, AirDrop); Back up
   everything into the RemoteFM1 folder; the states mirrored there.
   *As built (2026-10-31):* `StateFile.swift`, format in docs/RFM1STATE-FORMAT.md: `RFM1STAT`, UInt32 LE manifest
   length, JSON manifest (format 1, the SavedState, flash encoding and length), the LZFSE flash; decode checks every
   length, the size and SHA-256 and refuses a bad file in plain words. `StateLibrary.importState/importFile`
   (duplicate = the same flash SHA-256 for that firmware: skipped, the library's returned; an id kept when free),
   `allStates()`. App/Info.plist exports `com.quixotic7.remotefm1.state` (.rfm1state, Owner): an opened file is
   imported and the sheet opens on its firmware's States page (that firmware selected; not installed: said, with
   Get firmware when the catalog lists its id). Share…: the state's … (StatesList `share`), a temporary .rfm1state
   in UIActivityViewController. **The AU has no share or export**: the library is the App Group's, so whatever the
   AU saves is in the app's States page and its Documents mirror; the AU's … says "Share it from the RemoteFM1 app"
   (no Exports folder to move, nothing to get out of step). `StateMirror`: Documents/States/<Firmware>/<name>.rfm1state
   + README.txt, synced at launch, on every library change (Darwin notification) and back in the foreground; the
   library wins (a rename moves the file, a delete removes it, a file removed in Files is written again); a
   .rfm1state the user puts anywhere in the folder is imported (then moved to its place); a ledger `.mirror.json`
   tells the mirror's files from the user's. Settings › Your data: Back up everything (`Backup.write`:
   Documents/Backups/RemoteFM1 backup <date>/ with States/, Current/ (`CorePlayer.currentFlashes()`, the running
   one saved first; the same flash once), Safety copies/ (the newest 3 per firmware), manifest.json, README.txt),
   Share the backup… (a zip by NSFileCoordinator `.forUploading`), Restore from backup… (a folder or .rfm1state files;
   a backup's States and Current imported, duplicates skipped, unreadable files named; a zip: unzip in Files first).
   Tests: StateFileTests (round trip, cut short / not a state / damaged / bad manifest, import duplicates, the mirror,
   backup contents, restore). sim_shots: phone-states-share (-statesshare), phone-settings-backup (-backupdemo).
4. **Versions.** A state remembers its firmware version; loading it into another version warns first (with a safety
   copy); an update keeps the previous .rfm1 until the user removes it; a flash that looks wiped after a boot offers
   the safety copy.
   *As built (2026-10-31):* a state from another version asks "was made with X; this is Y. Another version may not
   read it, or may reset it. Load it anyway?" (`SavedState.loadQuestion`); Get firmware's update keeps the newest older
   build of that firmware (the rest removed; its message says which is kept); after a version change the player watches
   the first 6 saves, and one that's (nearly) all erased while the old memory held something shows "<Firmware> started
   with an empty memory" with Restore it / Keep the new one (`CorePlayer.wipedCopy`, `WipedMemoryCard`). A firmware
   that resets to its own defaults rather than erasing isn't caught: the "before update" copy is still in Safety copies.
5. **The firmware's own web managers.** As the website does (RemoteFM1 `web/managers/`: `fm1-shim.js` replaces Web
   MIDI with a port named as the firmware's USB port, wired to the running firmware): a Manager page in a WKWebView
   loading remotefm1.com's hosted manager with the same shim injected, bridged to the engine. Needs host SysEx into
   the core's MIDI in (today only channel and system messages are passed) and the core's SysEx out back to the page.
   *As built (2026-10-31):* Firmware › "Open its manager" (the app, for the firmwares the site hosts a manager for:
   ChoralRoot (and PurpleMonkey), Felucca, Melodee, JIANT, GHOULBOX) opens remotefm1.com/managers/<id>/ in a
   WKWebView (`Managers/ManagerPage.swift`); a script injected at document start plays the site player's part of
   fm1-shim.js's protocol on its BroadcastChannel (hello -> state with the firmware's USB port name; midi both ways).
   The page's SysEx goes whole to the core's midi_in (`rfme_sysex_in`: USB-MIDI packets queued, fed as the core takes
   them), other messages as the firmware's own MIDI in; the core's MIDI out (`rfme_midi_out_enable(e, 2)`: kept on
   every clock, handed out at once without the audio clock) back to the page as whole messages (`UsbMidiDecoder`).
   Opening it keeps a "before manager write" safety copy. Seen on the simulator: ChoralRoot's device manager
   connected and read the running firmware. Not in the AU.
   *Every firmware's editor (2026-10-31, the owner's word):* "Open its editor" for every firmware whose catalog entry
   has an `editor` (about 40: SLOOP, Clipper, KARMA, DUELL, Skiff, ...), built in or downloaded (.rfm1): the site's
   hosted copy when there is one, else the author's own page. The injected script is now a whole Web MIDI (one port
   named as the firmware's USB port, always connected, sysex and the midi permission granted; it sets
   window.__fm1shim so the site's own shim stands aside). An editor's downloads (backups, presets) go to the share
   sheet (Save to Files); links to new windows open in Safari. Seen on the simulator: DUELL's own editor connected to
   the DUELL .rfm1 by itself and read its parts. Some editors may still want a real FM-1 (installers) or Chrome-only
   features.

### Another device and older versions (2026-11-01)

Users copied files from an iPhone to an iPad and couldn't get the same state back: the firmware's current memory
isn't in Files, and a state may need the version it was made with.

- Send to another device (Settings › Your data): one `.rfm1transfer` file (TransferFile.swift) with every state, each
  firmware's current memory as a state, and the `.rfm1` files of the versions they were made with. Opened on the
  other device: everything imported (duplicates skipped), then the From another device page offers to load each
  current memory.
- Older versions: every RemoteFM1FW release read on demand (FirmwareVersions.swift, cached); a firmware's Get
  firmware page lists them, and installing one keeps the version there.
- A state made with another version: the load question offers "Switch to 0.28 and load" or "Get 0.28 and load".

## 19. The battery (2026-11-01)

Users found the app drains the battery in the background: it keeps its audio session so a firmware plays with the
screen locked. Settings › MIDI & audio › In the background: **Play** Keep playing / Only with an FM-1 / Stop when I
leave (locking the screen too), and **Stop after 10 quiet minutes** (on; quiet: no key, knob, MIDI, and no sound above
-60 dBFS: `rfme_status.last_sound_ms`). In the background the app looks every 15 s (`App/Battery.swift`,
`BackgroundPolicy`); a stop saves the firmware, stops its clock and sound and lets the audio session go, so iOS
suspends the app; it runs again when the app comes back. The lock screen shows it as Now Playing (the firmware's name)
and Pause / Stop stop it there. In the background with no FM-1 showing the screen, the firmware redraws every 250 ms
instead of 15 (`rfme_set_frame_ms`; FIZZ: 4x fewer screen writes); the faceplate's display link pauses by itself.
Not measured on a device yet (Xcode's energy gauge over a locked hour would say what's left).

## 20. Fantasy CFW (2026-11-01, step 1)

Host-only `.rfm1` firmwares (FM1VST docs/VIRTUAL-CARTS.md): `"virtual": true`, up to 512 MiB of memory, and with
`"fs1"` the RemoteFM1 folder through `rfm1_host_1`.

- The loader (RFMWasmCore.cpp) checks virtual / needs / folders as the web player does. A memory check runs before
  an instance is made, and wasm3 allocates memory lazily (CWasm3/README.md's patches).
- The file API (RFMFileApi.h/.cpp) is platform-neutral, for the Android port. Answers are copied in before
  tick, frame, idle and audio.
- The folder (RemoteFM1Folder.swift): `Documents/RemoteFM1` for the app (Files shows it). `audio/` and `code/` are
  copied into the App Group's `RemoteFM1/` for the AU at launch and when the app returns to the front.
- The app shows a FANTASY CFW tag on the tile, the card and Get firmware, and a folder note with a prompt when
  `code/<id>/` is empty.
- Step 2, not done: a File Provider, so the App Group folder itself shows in Files and the AU's `data/` is shared.


## 21. Testers' list, 2026-11-01

- **Only each firmware's newest version** is listed, built in or imported (FirmwareListing.superseded); an older one
  still loads a state made with it. An older version's state loads into the newer one plainly; only a newer
  version's state asks "Load anyway?" and offers its own version.
- **Editors:** always the author's page (the catalog's `editor`, else ManagerList.authors), never remotefm1.com's copies (ChoralRoot's had no Digitone .syx).
  An editor's file inputs open the app's picker: any file (.dnsnd was greyed out), the last folder remembered.
- **Pickers** remember their folder: firmware, cartridge, editor, Restore (PickerFolder).
- **Slow redraws** (Rainbow Mode redraws all the time; frame() and audio share the core thread): a Wasm core redraws
  every 33 ms (the preview shows 30 fps), not 15, with 12 ms of headroom. On dropouts each window: headroom doubles
  (to 40 ms) and the screen slows to 50, then 66 ms; kept per firmware for the app's run (PerfGuard). The "too
  heavy" note only with nothing left. A real fix: docs/SPLIT-CARTS.md in FM1VST (screen on its own thread).
- **"Sound source"** is now "Firmware runs on", with Audio output right under it.
- **Screen view** shows the firmware's name; a tap opens it.
- **Firmware sidebar:** a swipe in from the left edge; a tap switches and closes; it keeps its scroll.
- **Get more firmware** is a big button under the built-ins; Get firmware has thumbnails and All / Not installed /
  Recently updated. The firmware lists sort by Name / Recently used / Recently updated (release dates from the
  RemoteFM1FW releases).
- **Rainbow Mode, take 3** (the phone: "0% of the audio time, 177 dropouts"): the core thread ran under a Mach time
  constraint of half a host buffer, which a Wasm core's screen redraw overruns many times over, and Mach demotes a
  thread that overruns. A Wasm core's thread is now an ordinary one at the highest QoS, out of the audio workgroup
  (rfme_set_realtime). When the ring is under half its target, a due frame() waits (up to 200 ms): the sound first.
  The load is counted per chunk, so a core that never catches up no longer reads 0%.
- **Stuttery menus:** pages read player.status (polled every 66 ms, its counters always move), so the whole main
  screen redrew 15 times a second. Pages read `running` now; live numbers sit in small `Live` views. The preview
  image is made only when read.
- **Editor dialogs:** WKWebView answers confirm() with false unless the app shows it, so the editor's "Place all?"
  was a Cancel. alert, confirm and prompt are now real dialogs.
- **Menus, take 2:** the main screen read `controller.panel`, whose lease ages move at every 66 ms poll, and
  `isRunning` was assigned each poll (observation fires on every assignment): 144 redraws of the main screen in 12 s
  on the Firmware page, now 5. Pages read `controller.lease` (LeaseSummary), set only when ownership changes.
- **Pickers:** the remembered folder isn't checked for existence (the app sees the picked file, never its folder, so
  outside folders always looked missing).
- **Key range:** let go, or a tap, puts it on whole keys (KeybedGeometry.snap).
- **Swipe in from the right:** the running firmware's editor.
- **More editors:** Mutable Dreams (listed on the site as "mutable"), Rainbow Mode and Hortator (Felucca's editor on
  their own sites; port "Felucca").
- **Editors from the catalog:** RemoteFM1FW's catalog may carry `editor` (https) and `port` (the USB MIDI port name the
  editor looks for); both win over the site catalog and the app's lists (ManagerList.authors / ports stay as the
  fallback). Asked of the RFM1Manager session, 2026-11-01.
- **RemoteFM1's editor in the app:** its DX7 cartridge page (what the website's RemoteFM1 editor is). The one sender
  lists "RemoteFM1 in this app" (CoreCartTransport: the running core's SysEx in and MIDI out; while RemoteFM1 runs)
  beside any FM-1 (CombinedCartTransport); the link is paused only for the real device. Open its editor / a swipe
  from the right open it. (RemoteFM1 0.3.1 in the engine answers BANKS: 0 of 16.) Syncing banks between the two:
  not yet.
- **FIZZ's editor:** https://quixotic7.github.io/FIZZ/manager/.
- **Screen reader:** Charles Vestal's FM-1 Screen Reader (charlesvestal.github.io/fm1-reader) opened like an editor
  for the firmwares on its list (X0X, FoMni, AMB-1, Polly, MONK-1, Mocky, CTL-1); AMB-1 1.3, X0X 1.2.0, FoMni 0.4
  answer its HELLO in the app's engine; Ripple 0.4 doesn't.
- **Bank sync (RemoteFM1 in the app and an FM-1):** RemoteFM1 0.3.1 lists its banks with each one's CRC-32 but can't
  send one back, so the app keeps every cartridge it sends (CartKeep: Files › RemoteFM1 › Cartridges, `<name>
  <crc>.syx`; a .syx put there counts) and "Copy this app's banks to FM-1" copies each bank the app has and the FM-1
  lacks from that copy, with its name. One way (the owner: sounds are made in the app); the FM-1's own banks stay. A bank the app never had is named in the result. A real two-way copy needs a "send a bank" request in
  RemoteFM1's SA_INFO (not there; the RemoteFM1 repo).
- **The screen reader's voice:** pages may play sound without a tap (mediaTypesRequiringUserActionForPlayback),
  the session mixes with others while a page is open (CorePlayer.setMixing), and the page's audio session is
  "playback" (navigator.audioSession), so it plays with the phone on silent. Page errors go to the "manager" log.
- **Launch notice (standalone app):** at launch, one alert when a newer build is out (release/ios.json, read from
  GitHub: set `build` when a build reaches testers) or RemoteFM1's own firmware has an update (not the other firmware's); Open TestFlight / Get firmware /
  Close. Closed, it stays away until the set changes (UpdateNotice). Not for launches with options; -updatenotice
  forces it.
- **Firmware update prompt (standalone app, 2026-12-11):** when a firmware starts (or runs at launch, after the
  launch notice) and Get firmware has a newer version of it, an alert: Download (its Get firmware page, the update
  started; the new version takes over, a safety copy first) or Not now (remembered for that version). Not in the AU.
  Not for launches with options; -updateprompt forces it (FirmwareUpdatePrompt).

## 22. Live audio input for .rfm1, ain1 (2026-11-02)

Spec: RemoteFM1 web/engine/API.md section 6 (FM1VST docs/VIRTUAL-CARTS.md section 8). `"wants": ["ain1"]` or
`"needs"` (virtual only); optional exports `rfm1_audio_in_info(state, latency)` on a change and
`rfm1_audio_in(in, n)` right before `rfm1_audio(out, n)`; latency = the round trip at 44.1 kHz.
- **Engine:** AudioIn ring (RFMCoreBackend.h) at 44.1 kHz, the reader held near a fixed level (512 frames), short =
  silence, far behind = dropped to the level; WasmCore calls the two exports; `rfme_ain_*` (rfme_ain_push_f32
  resamples float input, real-time safe). Tests: AudioInTests (Fixtures/ain_cart.rfm1 from RemoteFM1, Elasticat 0.4.0
  from FM1VST's elasticat worktree when present).
- **App:** Firmware page › Audio input for a firmware that takes it: on (the microphone asked then), the input (mic,
  headset, interface); kept per firmware. playAndRecord (speaker), an AVAudioSinkNode on the input. Round trip:
  input + output latency, two IO buffers, the ring, the headroom.
- **AU:** a second component, "Quixotic7: RemoteFM1 (audio in)", type aumf: one input bus the host routes, pulled each
  render into the ring; always on for a firmware that takes input.

## 23. Skins (2026-11-04)

An image behind the faceplate, like Koala Sampler's backgrounds (Skin.swift, SkinSettings.swift). Brian White's idea.
- **The user's:** the sheet's Background section: Background image (from Photos, stored scaled to 2048 px as a JPEG in
  the App Group's Skins folder, so the AU shows it too), Dim (0–0.8, default 0.25: the faceplate's colour over the image, so its labels stay legible), Remove. The theme's colours still
  draw the controls.
- **A firmware's:** docs/RFM1-FORMAT.md section 8 (`rfm1.skin` JSON with dim and colours, `rfm1.skin.background`,
  `.landscape`), added to any built file with scripts/rfm1_skin.py. Shown while that firmware plays in the app (not
  when the app is a remote for an FM-1) and in the AU, with its colours in place of the theme. Firmware skins (on by
  default) turns them off. Built-in native cores have none.
- Tests: SkinTests (sections read back, a skinned file still loads and plays, sizes, the store, which skin wins).

## 24. More output channels, aout1 (2026-11-06)

A firmware's own channels beside the master, up to 10 in all, as fm1-base's `usb_audio_channels` gives a computer over
USB (fm1-base #39, `plat_usb_ch`; LOOM-8 the first user). Spec: docs/RFM1-FORMAT.md section 9 (`rfm1_audio_out_info`,
`rfm1_audio_out` before `rfm1_audio`).
- **Engine:** CoreBackend `audio_out_channels` / `audio_ex`; CoreDevice keeps channels 3..N beside the master at
  44.1 kHz and resamples all of them together (LagrangeN); the engine's ring has 8 more channels;
  `rfme_render_events_aux`, `rfme_audio_out_channels`. Without the exports nothing changes.
- **AU:** the instrument has Main 1-2, the stereo pairs Out 3-4 .. 9-10 and eight mono outputs Out 3 .. Out 10 (a
  firmware's mono tracks, LOOM-8's, one by one), for a host's multi-output instrument;
  each render cycle is made once (at its first bus call) and every bus takes its pair. The effect variant stays stereo.
- **Still to do elsewhere:** FM1VST's glue fills the buffer (fm1-base's `plat_usb_ch`, Felucca's `FELUCCA_UAC_CH`)
  for .rfm1 and native cores; the native core ABI (fm1core.h) needs the same. Until then real firmwares give stereo.
- Tests: AudioOutTests (Fixtures/aout_cart.c: every channel its own level, at 44.1 and 48 kHz; a plain cart),
  AUOutputBusTests (each bus its pair, one render a cycle).

## 25. The built-in firmwares at their latest (2026-11-06)

FIZZ v0.12.0-beta.13, Boardwalk v0.9.2 (its glue: core_amb.c's additions for this fm1-base), LOOM-8 v0.14, and through
FM1VST fad3c29 (branch `aout1-multichannel`, not pushed yet: push it before this repo) ChoralRoot 0.29.2, Felucca
1.8.1, Melodee 1.6.1; Saadet v0.1.1 already was. LOOM-8 0.14 builds with FM1VST's glue (core-glue/fm1base/core_loom.*,
cores/loom retired): ten output channels (aout1, section 24), the 909 samples included. It is GPL-3.0-only as a whole,
so it left the store build (cores/store-cores.txt; the owner's call). The cores export the aout1 pair beside
_fm1core_get. Tests: CoreTests (versions, licences, testLoomTrackOneOnChannelThree).

LOOM-8 is no longer built in (the owner's call, 2026-11-06): its .rfm1 (0.14, in RemoteFM1FW's catalog) gives the same
ten channels through aout1, and Get firmware has it. vendor/loom removed; the native aout1 pair stays in NativeCore.

## 26. Another app taking the sound, and recording (2026-11-07)

A tester filming themself with the Camera app: the app's sound stopped and their FM-1 went back to its own firmware.
Nothing restarted the engine after an audio interruption, and with no sound in the background iOS suspended the app,
so the FM-1's heartbeat stopped. Now (CorePlayer):
- **Interruptions:** the firmware runs on its timer while another app has the sound; it plays again when that app
  lets go or when RemoteFM1 comes back to the front (Battery.becameActive). A media-services reset restarts it.
- **Play alongside other apps** (MIDI & audio, off by default, `rfm1.mixWithOthers`): the session mixes, so a camera
  or music app doesn't stop it. The lock screen's Now Playing controls don't show while it's on.

Recording (the quick menu, the top-left chip: Record, Take screenshot, Recording settings…; RFMKit Recording.swift,
App/Recorder.swift, App/RecordingViews.swift, App/RecordingOverlay.swift), the app only:
- Audio (on), Microphone (on, with Audio), Screen, Camera (front or rear, 0.5x-3x). The app's sound is
  the player's output tap; the microphone (the session's input: the built-in mic or an interface) a tap on the
  player's input (CorePlayer.recordingInput: playAndRecord meanwhile; a capture session can't record sound in the
  simulator). Each is a 24-bit WAV in RemoteFM1/audio/recordings ("<take> app.wav", "<take> mic.wav"), where firmwares
  read samples. A picture is written alone as it comes; at the end RecordingMux mixes the WAVs into it (each at its own
  start, the picture copied, AAC), all timed by the host clock. Screen and Camera both on make two videos of one take; videos go to RemoteFM1/recordings and screenshots to RemoteFM1/screenshots (lowercase; the first test
  build's Recordings folders are renamed), or to Photos with Copy to Photos.
- The camera session has no audio input and leaves the app's audio session alone, so recording never stops the sound.
- Screenshots: the whole screen, or the firmware's raw 240x240 screen.
- The camera and Photos ask for permission only when they're first used. Recording stops when the app leaves the front.
- Screen: the app's own window drawn into the video (drawHierarchy, ~30 a second, fewer when a frame is slow to draw:
  at most half the main thread), not ReplayKit: its videos had everything on screen (a secure layer didn't hide
  the badge from it), and it asked for permission.
- A badge with the time and Stop sits where the status bar was (hidden meanwhile); the camera's preview (an option,
  dragged anywhere) under it. Each is a small window of its own above the app's, so you see and tap them and a screen
  video, which draws only the app's window, never has them.
- Callbacks from the system (Photos' changes, ReplayKit's stop, the camera preview's rotation) are written outside
  the main actor (Recorder.swift's SystemCalls): written inside it, Swift 6 checks they run on the main thread and
  stopped the app on the phone (the first test build's crashes on stop and with Copy to Photos).
- Tests: RecordingTests (settings, outputs, names, the old folders renamed), RecordingMuxTests (two stems at their
  offsets, mono and another rate, one that began before the picture), AudioRestartTests (an interruption, the tap across a restart),
  TapLevelTests (a note heard in the tap). The screen and camera need a device: the simulator has no camera and
  ReplayKit gives it no frames.

## 27. Sound on the FM-1 over Bluetooth (2026-11-08)

RemoteFM1 0.3.6's audio mode (its docs/PROTOCOL.md section 9, docs/BLE-AUDIO.md): over Bluetooth MIDI the FM-1 plays
the app's sound (mono, 22,050 Hz, 4-bit ADPCM, ~13.7 KB/s) and shows "RemoteFM1" instead of the screen.
- MIDI & audio › Audio › "Sound on the FM-1 over Bluetooth", off by default, standalone only (not the AU's settings).
  Shown on a Bluetooth link whose FM-1 has caps bit 11, or while on. The line under it says what the FM-1 reports.
- The engine's render hands its output to the link (RemoteLink::pushAudio: mono into a lock-free ring); the session
  thread drains the ring into rfm_session_audio. While the FM-1 plays, the render's output here is silent (so a
  recording of the app's sound is silent too). The page draws the screen as usual.
- Off, the session over or the link lost: libremotefm1 ends the mode and the screen is sent again.
- The submodule needs host/src/audio.c in Package.swift.
- Tests: BleAudioTests (the echo core's CC 23 test tone: decoded on the fake, silent here; off; USB; a unit before 0.3.6).

## 28. The Ableton Move as a controller (2026-11-18, branch move-controller)

The owner's request (relayed by the RemoteFM1 firmware session): the website's Move support (RemoteFM1 PR 20) in the
app. The plan: side-session notes `move-controller-ios-plan.md`.

- The Move code is rfm1cs-abletonmove (vendor/rfm1cs-abletonmove, v0.5.11, MPL-2.0), shared with the website and
  Android: the core (mapping, screen, sequencer) and the session (Move Remote's protocol: HELLO, pings, silence,
  retries, LEDs, screen pacing, battery), the status words and the .rfmmove file. Its fixes and features go there, not here. Switch to it before taking a
  RemoteFM1 past its move-split merge (which deletes host/src/move).
- MoveLink (RFMCore, C++) only carries bytes and time: a network thread on rfm1cs_tcp (TCP 7720: move.local, an IP,
  or address:port) runs the socket and the session's rx and tick; the engine's core thread (RFMEngine's between hook,
  once a device ms) advances the sequencer by the device clock (its notes into the firmware then), passes the
  firmware's MIDI clock in, and the FM-1's LEDs and screen (byte-swapped: the panel's is big-endian). One mutex keeps
  the session to one thread at a time; the core thread only tries it.
- rfmm_* (RFMMove.h): the C API; MoveController (Swift): the switch, the address, the status, the settings in
  defaults, the 32 projects as files in Documents/move in the web's .rfmmove format (so files go between them).
- The firmware browser (2026-11-19, v0.5.10; the owner: one firmware and no Schwung FX outside RemoteFM14Move):
  `rfm_move_fw_caps(0)`. The Move lists what Get firmware offers (FirmwareStore.list, its feeds and rules) plus the
  firmware here, A-Z, one entry an id, the catalog's picture as a 64 x 64 dithered thumbnail (MoveFirmwareList.swift).
  A jog press plays one here (the version playing, else the newest); a download is Get firmware's install, its progress
  on the Move. The library (favourites, colours, tags) in defaults (`rfm1.move.library`). Unload keeps the firmware
  playing (the app always plays one). The firmware's own button names go to the Move on each firmware change
  (rfmm_firmware_changed; its live labels and readouts cleared). Not yet: the firmware's states from the Move, live
  labels and readouts (the engine reads neither fm1core_label nor readouts yet), FW_LEVEL (kept in the library, not
  applied: the app has no volume of its own besides MASTER). Nothing is built in for the Move: firmware stays in the catalog.
- With an FM-1 (the owner, 2026-11-19): the FM-1 on the app over USB or Bluetooth and the Move on the app at once.
  The firmware runs in the app's engine either way; My FM-1 attaches it to the FM-1's link, and the Move's core runs
  on the same engine, so both play it (MoveWithFM1Tests). Nothing connects the FM-1 to the Move.
- UI: Settings › MIDI & audio › Ableton Move; an "Ableton Move" switch in the top-left menu once it was turned on.
  NSLocalNetworkUsageDescription (iOS asks on the first connect).
- Not yet: Sample (the audio loop), the metronome click, the Move's speaker playing the app, the AU, encoder labels.
- Tests: MoveLinkTests against a fake Move on loopback (connect, LEDs and screen, a pad plays a key, MIDI mode into
  the firmware, a sequencer step plays on the beat, a lost link reconnects, the project files, the browser's jog press asks to play a firmware, the list).
