## 2027.1.2

- **flags**: Added an experimental on-screen Sustain Pedal control bar below the keyboard (opt-in under Settings → Experimental Features)
- **flags**: Enabled iPad support for experimental feature toggles and remote feature updates

## 2026.12.31

- **piano,ui,ci**: Fixed the top bar title clipping controls on smaller phones with a compact layout and smooth scrolling title.
- **piano,ui,ci**: Improved piano key responsiveness with instant touch playback, smoother multi-touch chords, and sliding across keys (glissando) when scroll is disabled.
- **piano,ui,ci**: Fixed the sustain pedal toggle so sustained notes hold and release naturally without cutting off held keys.
- **piano,ui,ci**: Reduced audio latency on mobile and web.
- **telemetry**: Added a Diagnostics & Privacy toggle in Settings so you can turn anonymous crash reports and diagnostics off at any time (and clear any unsent reports immediately)
- **telemetry**: Added an Experimental Features section in Settings with optional beta invite code support
- **telemetry**: Updated the Privacy Policy and Apple privacy manifest to clearly describe opt-out anonymous diagnostics and confirm all audio synthesis stays on your device
- **deploy**: Update docker-compose image to pocketpiano.app

## 2026.11.28

- Add status page link
- Add community forum and issue tracker links

## 2026.10.23

- Switched to date-based version numbers (for example, 2026.10.23) so it is easier to see when each update was released.
- General stability and performance improvements.

## 2.0.0

- Refreshed the app's design for a cleaner, more consistent look.
- Fixed piano playback speed.
- Upgraded the piano sound engine with dynamic sustain support.
- Added a chord detector when playing in landscape mode.
- Added support for holding the Spacebar to sustain notes.

## 1.7.0

- Added octave controls to the keyboard.
- Added language support for English, German, Spanish, French, Japanese, Korean, Chinese, and Russian.
- Fixed a crash that occurred on some devices when memory was low.
- Added sustain support.

## 1.6.0

- Refreshed the app's visual design and styling.
- Upgraded the piano sound engine for improved audio playback.
