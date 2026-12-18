<p align="center"><img src="Docs/icon.png" width="104" alt="KeyTrace app icon"></p>
<h1 align="center">KeyTrace · 琴迹</h1>
<p align="center">A native macOS piano practice tracker. See which keys you play, record MIDI and room audio, and replay a passage with velocity, tempo and pedal data.</p>
<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> &nbsp; · &nbsp;
  <a href="https://github.com/Wubeizhongxinghua/KeyTrace/releases/latest/download/KeyTrace-macOS-universal.zip"><strong>Download for macOS</strong></a> ·
  <a href="https://github.com/Wubeizhongxinghua/KeyTrace/releases/latest">Release notes</a>
</p>

![Connect a piano over USB or Bluetooth MIDI, track practice automatically, press Command R to record and save, then replay in Library](Docs/en/workflow.svg)

**Connect your piano and look for the green dot.** Play a few notes and press ⌘1 to see your practice stats. Press ⌘R to start recording, press it again to save, then open Library with ⌘3.

## Get started

**v1.3.2** runs on macOS 15 or later. The universal app includes Apple silicon (`arm64`) and Intel (`x86_64`) builds. Runtime testing was on Apple silicon. The app has a local ad hoc signature and has not been notarized by Apple. macOS may block launch. You can also [build from source](#build-and-test).

1. Unzip the download, move `KeyTrace.app` to Applications and open it. The first launch uses Simplified Chinese if the preferred system language is Chinese, and English otherwise. The top-right globe and the **语言 / Language** menu both switch languages immediately and remember your choice.
2. Connect the piano using one of the options below. Open **Connect MIDI** at the top right to see the inputs. In narrow windows the button reads **MIDI**.
3. Check for a green dot and the port name. Play a chord and confirm that **Notes played** increases in **Overview**.

| Connection | Instructions |
| --- | --- |
| USB cable | Connect the piano’s **USB TO HOST** or **USB COMPUTER** port to your Mac with a USB data cable. |
| Five-pin MIDI | Connect **MIDI OUT** on the piano to **MIDI IN** on a USB MIDI interface, then plug the interface into your Mac. |
| Bluetooth MIDI | Press ⌘B to open **Bluetooth MIDI Setup** and connect the piano’s MIDI port. A Bluetooth audio connection alone carries no keystrokes. |

**Auto-connect · Prefer USB** is on by default. KeyTrace selects a single recognized USB MIDI input automatically. With multiple USB inputs, it selects a unique FP-40 match or waits for you to choose. With no USB input, it looks for a single matching FP-40 Bluetooth port. KeyTrace listens to one input at a time.

If your piano is missing, check the data cable and manufacturer’s driver, then click **Rescan**. Some ports appear as **MIDI** and can be selected manually. A manually selected port reconnects when it returns with the same device ID. **Pause MIDI input** stays in effect across hot plugs. Select a port or **Auto-connect · Prefer USB** to resume.

![Switching languages, viewing sample USB and Bluetooth MIDI inputs and changing the pause limit](Docs/en/setup.gif)

**Tracking starts with your first note.** Recording is optional. Close the window to keep tracking in the background and click the Dock icon to return. Closing, quitting or putting the Mac to sleep stops and saves an active recording. Tracking requires the app to be running, the Mac awake and a MIDI source connected.

### Choose an appearance

Open **Appearance** in the menu bar or click the sliders at the top right. **System** follows macOS automatically. Select **Light** or **Dark** to keep a fixed appearance. KeyTrace remembers your choice.

![Switching between System, Light and Dark, then viewing Overview, Studio and Library in Dark mode](Docs/en/appearance.gif)

The GIFs use native KeyTrace views with simulated performances, practice data and sample MIDI ports.

### Try it without a piano

- In **Overview**, choose **View demo** for simulated statistics and **My data** to return. The demo is read-only. Incoming MIDI still counts toward the active archive.
- In an idle **Studio**, open **Preview Demo** and press Space to play *Glimmer*. In **Live**, click, hold or drag across the onscreen keys. You can record these notes. Onscreen playing and app playback add nothing to practice totals.
- For a full library, locate `Examples/Classical/练习数据.keytrace` in the download. Copy the entire `Classical` folder to a writable location and open the copied `.keytrace` file. The [separate sample ZIP](https://github.com/Wubeizhongxinghua/KeyTrace/releases/latest/download/KeyTrace-Classical.zip) contains the same `Classical/` folder.

The [seven hand-programmed MIDI arrangements](Examples/README.md) include Bach’s Prelude in C (BWV 846), Beethoven’s *Für Elise*, Petzold’s Minuet in G and *Twinkle, Twinkle, Little Star*. The three advanced excerpts are the third movement of Beethoven’s *Moonlight Sonata* and Chopin’s *Waterfall* (Op. 10 No. 1) and *Winter Wind* (Op. 25 No. 11) études.

In **Library**, open a take marked **MIDI + Audio** to compare MIDI playback with a synthesized M4A. In **Overview**, choose **All time** to explore the simulated history.

> **The sample archive is writable.** Before practicing, use the folder menu at the top left to switch back to your own archive.

## Explore your practice

Choose **Today**, **7 days**, **30 days** or **All time** to see practice time, notes played, distinct pitches and average velocity. Click a recent bar or a calendar square to inspect one day. Browse years with the arrows. Weeks start on Monday. Each shade adds 15 minutes, up to 60+. More practice gives a darker square in Light mode and a brighter one in Dark mode.

![Selecting a date and inspecting individual keys, octaves and velocity](Docs/en/overview.gif)

- The **keyboard heatmap** covers A0–C8. Blue shows counts relative to the busiest key in the selection. Rose shows mean velocity on a fixed scale up to 127. Bar heights follow the same measure. Hover a key or a cell in **Notes by octave** to inspect it. Click to pin or unpin.
- **Velocity distribution** includes notes outside the piano range. Hover or click a bin for the count. The bins run from 1–7 through 120–127. The dashed line marks the mean.

<details>
<summary>How practice time and notes are counted</summary>

The timer adds intervals between consecutive key presses and releases. In **Appearance, timing & data settings**, choose 15, 30 (default), 60 or 120 seconds. The limit applies to new input. A 31-second gap at the default contributes zero seconds, even on a held note. Intervals split at local midnight.

Each Note On with velocity 1–127 counts once, including each note in a chord. Releases, zero-velocity Note On events and pedals add no strikes. Average velocity is the arithmetic mean of all counted strikes.

</details>

## Record in Studio

Press **Start Recording** (⌘R), play, then press **Stop & Save** (⌘R). MIDI captures note timing, velocity, pedal changes and estimated tempo. For room sound, enable **Record Mic** first and grant access to the Mac’s default input. Headphones can keep piano sound out of the mic. With audio alone you can listen back, but note and tempo tracks require MIDI.

![Live recording with rising notes and the velocity, tempo and pedal tracks](Docs/en/recording.gif)

Notes rise as you play and fall during playback. Length shows how long a key was held. Darker colors indicate stronger attacks. Hover a bar for its note and velocity. Use the corner arrows to hide the tracks or the green window button for full screen.

| Track | What to look for |
| --- | --- |
| Velocity | Each rose dot is a strike. Hover over individual dots to compare notes in a chord. |
| Est. BPM | The solid line follows estimated tempo. A dashed line shows the optional reference. Pauses break the curve. |
| Pedals | Sustain (CC64), sostenuto (CC66) and soft (CC67) show values from 0 to 127. Values of 64 or higher appear pressed. The display shows the maximum across channels and the recording retains each channel. |

Live tracks show the last 12 seconds. KeyTrace includes pedal positions already received at the start and releases held notes and pedals at the end.

## Replay a passage

Open a recording from **Library**. Press Space to play or pause, drag the slider or click a track to seek. Jump five seconds either way, return to the start, stop or adjust volume. For long takes, switch between **Show All** and a 20-second close-up. Choose 0.5×, 0.75×, 1×, 1.25×, 1.5× or 2× without changing the recorded tempo.

![Seeking during playback and adjusting subdivision and reference BPM](Docs/en/playback.gif)

For a dual recording, switch between the Mac’s synthesized **MIDI** piano and recorded **Audio**. Both use the current Mac output and share the recorded note display. If audio ends early or cannot be read, KeyTrace falls back to MIDI. Choose **Back to Live** to play again.

### Piano effects

![The same piano passage in all eight Studio effects](Docs/en/effects.gif)

In **Studio → Effects**, choose Aurora, Amber, Minimal, Tide, Ribbon, Ember, Neon or Ink. Adjust the glow, particles and trails with **Effect intensity**, or use **Reset**. **Time span** shows 2–8 seconds of notes. macOS Reduce Motion turns off extra animation. All eight styles use the original MIDI velocity.

### Set the beat

Before recording, open **Tempo**. Choose **Auto** or 1–4 notes per beat. For a quarter-note beat, use 2 for even eighths or 4 for sixteenths. Set a reference of 30–240 BPM or use **Tap Tempo** for at least three beats.

The estimator groups attacks less than 45 ms apart and needs at least three stable intervals. A dash means too little evidence. Complex rhythms can give half or double tempo. During playback, **Recalculate & Save** stores the new settings and curve and updates the MIDI tempo events while preserving note timing. KeyTrace keeps externally edited MIDI files intact. Export a fresh copy to get the new tempo.

## Find and export recordings

Search **Library** by name. The **…** menu in Library and Studio lets you rename a take, show its files in Finder, export or delete it. Renaming keeps file IDs stable. Deletion permanently removes the recording and its files while retaining daily statistics.

![Searching for a recording, renaming it and choosing an export format](Docs/en/library.gif)

| Export | Source | Output |
| --- | --- | --- |
| Export MIDI | MIDI track | Standard `.mid` with note timings, velocities, pedals and available tempo events |
| Export Piano Audio | MIDI track | Synthesized stereo AAC in `.m4a`, 44.1 kHz with a 1.5-second tail. Rendering can be canceled. |
| Export Recorded Audio | Audio track | A copy of the original `.m4a` |

## Manage local archives

KeyTrace creates the first archive in **Music → 琴迹 → 我的练习** and reopens the last archive at launch. Earlier local data is copied on migration. The folder menu shows the current location, recent archives and **Show in Finder**. Stop recording before switching.

![Creating an archive, opening another and saving a copy](Docs/en/archives.gif)

- **New Archive** creates an empty archive in a new folder. **Open Archive** accepts a folder or its `.keytrace` file. You can also double-click the file in Finder.
- **Save Archive As** copies data and recordings and switches autosave to the copy. For a manual backup, quit and copy the whole folder. Keep one archive per folder and avoid simultaneous edits on multiple devices.
- The `练习数据.keytrace` SQLite file holds daily statistics, recording titles, MIDI events and tempo data. The sibling `录音/` folder holds matching `.mid` and `.m4a` files where available. Keep its name and file IDs intact. Playback reads MIDI events from the database. Missing MIDI files can be rebuilt. Restore missing audio from a backup.
- If the archive moves out of reach, tracking pauses. Reopen it with ⌘O. macOS stores preferences and recent archive locations separately.

## Shortcuts

| Keys | Action |
| --- | --- |
| ⌘1 / ⌘2 / ⌘3 | Overview / Studio / Library |
| ⌘B | Bluetooth MIDI Setup |
| ⌘R / Space | Start or save a recording / play or pause in playback |
| ⌘N / ⌘O / ⇧⌘S | New Archive / Open Archive / Save Archive As |
| ⌘0 / ⌘W / ⌘Q | Show window / close and keep tracking / quit |

## Build and test

Use macOS 15+ with Xcode or Command Line Tools providing Swift and the macOS 15 SDK or newer. The app uses SwiftUI, CoreMIDI, AVFoundation and SQLite. Run commands from the repository root.

```sh
./build.sh              # Local architecture, 琴迹.app
./build.sh --universal  # Both architectures, .build/release/KeyTrace.app
./test.sh               # Swift tests
./sample.sh --verify    # Check the bundled archive on a temporary copy
./preview.sh            # Render both languages into Preview/
./preview.sh --sizes    # Preview compact and wide layouts in both languages
./preview.sh --dark     # Preview Dark mode
./demo.sh               # Generate README GIFs with ffmpeg and ffprobe
./release.sh            # Package ZIPs and SHA256SUMS.txt in dist/
```
