# App Store listing and App Review notes (draft)

The text for App Store Connect, version 1.0. Paste each part into its field. Character limits in brackets.

## Name [30]

RemoteFM1

## Subtitle [30]

FM-1 firmware synth and AUv3

## Promotional text [170]

Play firmware for the M-VAVE FM-1 on your iPhone, iPad or Mac, with or without the hardware. Use an FM-1 or an
Ableton Move as its panel, or load it as an AUv3 in a DAW.

## Description [4000]

RemoteFM1 runs firmware for the M-VAVE FM-1 synthesizer on your iPhone, iPad and Mac. The firmware plays the same
way it does on the hardware: the same screen, knobs, buttons and keys, on an on-screen FM-1.

No FM-1? No problem. RemoteFM1 plays the firmware on your device. If you do have an FM-1, connect it over Bluetooth
MIDI or USB and it becomes the panel: its keys, knobs and screen control the firmware, and the sound comes from your
device.

BUILT-IN FIRMWARE
- FIZZ
- Saadet, by Kerem Kilic
- Boardwalk, by Charles Vestal

More firmware is available from Get firmware, made by the FM-1 community and updated by their authors.

AUDIO UNIT
- Load RemoteFM1 as an AUv3 instrument in GarageBand, Logic Pro, AUM, Cubasis and other hosts.
- Play it from your host's MIDI and sync to its clock.
- Each instance saves its firmware's memory with your project.

YOUR SOUNDS, SAFE
- Save named states of a firmware's memory and load them again later.
- Safety copies are made automatically before updates, restores and fresh starts.
- Share states as files, and back up everything in Files.
- Open a firmware's own editor, where its author made one, to manage presets.

CONTROLLERS
- An FM-1 over Bluetooth or USB.
- An Ableton Move over your local network: its pads, knobs and screen play the firmware, and it browses and loads
  firmware.
- Any MIDI keyboard or controller, with MIDI learn for the knobs.

AND MORE
- Five themes and a theme editor.
- Full, Controls and Screen views, swiped sideways.
- Record audio, and video from the camera, and save to Photos.
- Feed your microphone or audio interface into firmware that takes audio input.

RemoteFM1 collects no data. No account, no ads, no tracking.

M-VAVE and FM-1 are trademarks of their owners. Ableton and Move are trademarks of Ableton AG. RemoteFM1 is an
independent app and is not affiliated with M-VAVE or Ableton.

## Keywords [100]

synthesizer,synth,auv3,audio unit,firmware,midi,fm-1,chiptune,groovebox,music,instrument,bluetooth

(Apple rejects other companies' trademarks in keywords, so Ableton, Move and M-VAVE are left out. Check before
adding "fm-1".)

## URLs

- Support URL: https://github.com/Quixotic7/RemoteFM1IOS/issues
- Privacy policy URL: https://github.com/Quixotic7/RemoteFM1IOS/blob/main/docs/PRIVACY.md (works once PR #5 is on main)
- Marketing URL (optional): https://remotefm1.com

## App Privacy

Data not collected.

## Age rating

No objectionable content. One question needs care: unrestricted web access. The firmware editors open a page the
catalog lists, but the app doesn't stop that page following its own links, so the honest answer is probably "Yes"
(which makes the rating 17+). To keep 4+, the editor's web view would need to stay on the editor's own site; that's
a small change I can make.

## App Review notes [4000]

Hello, and thank you for reviewing RemoteFM1.

No sign-in is needed, and no hardware is needed to review the app. When the app opens, it plays one of its built-in
firmwares on the device. Tap the on-screen keys at the bottom, and turn the knobs to change the sound. Swipe sideways
to change views. Pull down the bar at the top to open the menu.

What the app is: the M-VAVE FM-1 is a small hardware synthesizer that runs community firmware. RemoteFM1 runs that
firmware on iPhone, iPad and Mac, and can use a real FM-1 or an Ableton Move as its controller. Both are optional.

Things to try:
1. Menu › Firmware: switch between the built-in firmwares (FIZZ, Saadet, Boardwalk).
2. Menu › Firmware › Save state…, then States: save and load the firmware's memory.
3. The Audio Unit: in GarageBand, add an instrument track and choose Audio Units › Quixotic7 › RemoteFM1.
4. Menu › Firmware › Get firmware: download another firmware and play it.

About Get firmware (guidelines 2.5.2 and 4.7): a downloaded firmware is a .rfm1 file. It contains a WebAssembly
module, which the app runs in its built-in interpreter (wasm3). No native code is downloaded, nothing is compiled at
run time, and the app uses no JIT. A firmware can only do what the FM-1 hardware can: draw its 240 × 240 screen,
light its LEDs, read its keys and knobs, make sound and save its memory. It has no access to the network, files,
the camera, the microphone (except audio input when the user turns it on), or any iOS API. Every firmware is a
synthesizer for the FM-1. It does not change what the app is or does.

Firmware editors: some firmware authors publish a web page for managing presets. "Open its manager" shows that page
in a web view, connected to the firmware playing in the app. The app opens only the page the catalog lists for that
firmware.

Permissions: Bluetooth (an FM-1 over Bluetooth MIDI), local network (an Ableton Move), microphone and camera
(recording, only when turned on), Photos add-only (saving recordings, only when turned on).

The FM-1 connection: Menu › Sound source › FM-1. The Ableton Move: Menu › MIDI & audio › Ableton Move. Both need the
hardware; I can send a video of them working if that helps.

If you have any questions, please contact me. Thank you.

## Contact for App Review

Your name, phone and email in App Store Connect. A demo account isn't needed: uncheck "Sign-in required".
