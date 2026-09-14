# Noise Pollution

A menu bar noise generator for macOS. Five colours of noise, a volume slider, and
nothing else — no Dock icon, no windows.

```text
┌──────────────────────────────┐
│  Noise Pollution         ▶   │
│  Playing Pink                │
├──────────────────────────────┤
│  ( ) White              ☀    │
│  (•) Pink               〰    │
│  ( ) Brown              ≈    │
│  ( ) Green              🍃   │
│  ( ) Rain               ☂    │
│  −3 dB/octave. Balanced.     │
├──────────────────────────────┤
│  Volume                 40%  │
│  🔈 ●━━━━━━━━━━━━━━     🔊   │
├──────────────────────────────┤
│  Launch at Login       ( ●)  │
│  Quit Noise Pollution   ⌘Q   │
└──────────────────────────────┘
```

## Install

Requires macOS 14+ and a Swift toolchain. Xcode is **not** needed — the Command
Line Tools are enough.

### Disk image (traditional drag-to-install)

```sh
make dmg          # -> build/NoisePollution-1.0.0.dmg
open build/NoisePollution-1.0.0.dmg
```

The image mounts with the app next to an `Applications` symlink, so you drag one
onto the other as usual. Dropping into `/Applications` prompts for an admin
password; if you don't have one, drop it into `~/Applications` instead — macOS
treats that as a first-class app location and it needs no authorisation.

### Straight from the command line

```sh
make install                            # -> ~/Applications, no password needed
make install INSTALL_DIR=/Applications  # system-wide, needs admin
```

### Gatekeeper

The bundle is ad-hoc signed, which is enough to launch and to register a login
item, but it is not notarised. That doesn't matter for an image you built
yourself: nothing applies a quarantine flag locally, so it opens without a
prompt. If you ever send the DMG somewhere and it comes back downloaded, clear
the flag:

```sh
xattr -dr com.apple.quarantine "/Applications/Noise Pollution.app"
```

## Targets

| Target | Effect |
| --- | --- |
| `make` / `make app` | Build a signed bundle at `build/Noise Pollution.app` |
| `make dmg` | Build a drag-to-install disk image in `build/` |
| `make run` | Build and launch from `build/` without installing |
| `make install` | Install to `$(INSTALL_DIR)` (default `~/Applications`) and launch |
| `make stop` | Quit any running instance |
| `make uninstall` | Quit, remove the installed copy, delete preferences |
| `make icon` | Re-render `AppIcon.icns` |
| `make clean` | Remove build artifacts |

## Using it

Click the waveform in the menu bar. The icon is a variable-value SF Symbol, so
its bars fill in proportion to volume and it shows a slash when stopped.
`Space` toggles playback while the panel is open, `⌘Q` quits.

Selection, volume, and playback state persist, so an app launched at login picks
up exactly where you left it.

## The noise

| Kind | Spectrum | Character |
| --- | --- | --- |
| White | Flat | Bright, hissy |
| Pink | −3 dB/octave | Balanced, natural — the usual choice for focus |
| Brown | −6 dB/octave | Deep and rumbling, like distant surf |
| Green | Mid hump ~500 Hz | Pink with a broad midrange lift |
| Rain | High-tilted + slow gusts | Amplitude breathes over ~1.5 s |

Implementation notes, all in `Sources/NoisePollution/NoiseVoice.swift`:

- **White** — xorshift128 PRNG. `SystemRandomNumberGenerator` is not real-time
  safe, so it can't be used on the audio thread.
- **Pink** — Paul Kellet's refined 6-pole filter bank.
- **Brown** — leaky integration of white noise. The leak is what stops DC from
  wandering off, which a pure integrator would do.
- **Green** — pink noise mixed with a low-Q bandpass (Cytomic TPT state variable
  filter, stable under modulation).
- **Rain** — two one-pole highpasses to tilt bright, a lowpass to soften, then
  amplitude modulation from a heavily-smoothed noise source acting as a gust LFO.

Each kind carries a `trim` constant that loudness-matches it to the others
(measured RMS normalised to ~0.16), so switching kinds at a fixed volume doesn't
jump. The slider itself is cubed before hitting the engine — loudness is roughly
logarithmic, and a linear slider feels unusable at the quiet end.

The two channels run independent generators with different seeds, so the stereo
image is decorrelated rather than a mono hiss doubled.

## Design notes

**Real-time safety.** The render callback allocates nothing, takes no locks, and
makes no ObjC calls. Parameters cross the thread boundary through
`AudioParameters`, whose fields are all word-sized primitives — atomic on Apple
silicon. A parameter may be observed one buffer late, which is inaudible because
gain is smoothed anyway. Taking a lock here would risk priority inversion and
dropouts.

**Fades.** Start and stop ramp gain over 250 ms via a one-pole smoother, and
teardown is deferred until the ramp finishes. Cutting the graph mid-waveform
produces an audible click.

**Device changes.** Plugging in headphones invalidates the graph's format, so
`AVAudioEngineConfigurationChange` triggers a rebuild that preserves play state.

**Launch at login** uses `SMAppService`, which needs a signed bundle — the ad-hoc
signature the Makefile applies is sufficient. macOS may still route the request
through System Settings › General › Login Items; the panel surfaces that and
links straight there. The toggle always reflects the status the system actually
reports, never what was requested.

## Layout

```text
Package.swift
Makefile
Resources/Info.plist                    LSUIElement — menu bar only
Tools/GenerateIcon.swift                renders AppIcon.iconset
Sources/NoisePollution/
  NoisePollutionApp.swift               @main, MenuBarExtra scene
  ControlPanelView.swift                the popover
  NoiseController.swift                 observable state + persistence
  NoiseEngine.swift                     AVAudioEngine graph, fades, params
  NoiseVoice.swift                      DSP: PRNG, filters, noise kinds
  NoiseKind.swift                       the five colours
  LaunchAtLogin.swift                   SMAppService wrapper
```
