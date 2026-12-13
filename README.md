# MouthKeys

<p align="center"><b><i>wicked fast, ultra-private voice to text for macOS</i></b></p>

<p align="center"><img src="docs/images/overlay.png" width="560" alt="The MouthKeys overlay mid-dictation: the live transcript of a prompt to a coding agent above a voice trace, a 13-second timer, 43 words and 203 words per minute in the foot row, and the active mic. History and copy sit on the left rail, cancel and reprocess on the right."></p>

<p align="center"><sub>mid-dictation: the live transcript, your voice as a trace, and the word count and words per minute as you speak.</sub></p>

<p align="center"><a href="https://github.com/BenevolentFutures/MouthKeys/releases/latest/download/MouthKeys.dmg"><img src="https://img.shields.io/github/v/release/BenevolentFutures/MouthKeys?style=for-the-badge&label=download%20MouthKeys.dmg&labelColor=111111&color=FF4F1F" height="36" alt="download MouthKeys.dmg, the latest release"></a></p>

<p align="center">free and open source · macOS 15 or later · Apple Silicon · <a href="https://mouthkeys.com">mouthkeys.com</a> · <a href="docs/BUILDING.md">build from source</a></p>

---

one key puts your spoken words anywhere the cursor is. no telemetry, fully local, and optimized exclusively for Apple Silicon Macs. free and open source.

## listen.

**your voice is the fastest way into your computer.**

we all use computers differently. it doesn't matter if you teach high school in rural France or you're a senior engineer at an AI lab: the best way to get what's in your head into your machine is to say it.

the average American types about 40 words a minute. with a little practice, it's common to see people speak to their computer at over 250.

| typing, average | speaking, practiced |
|:---:|:---:|
| **40 wpm** | **250+ wpm** |

## what you get.

- **instant.** stop talking and the words land. on an M4 Max, twenty seconds of speech transcribes in under a tenth of a second, and the stop path around the model takes about 4 ms. a stalled model never loses the recording: it is kept for Reprocess, even across a restart. [#9], [#10]
- **paste you can trust.** if a paste fails, you see it, and the words are waiting on your clipboard. your own clipboard comes back afterwards, images and files included, and back-to-back dictations queue instead of dropping. [#4], [`8ab26a8`][8ab26a8]
- **built for terminals.** Ghostty and [c11](https://github.com/Stage-11-Agentics/c11) always get Reliable Paste. turn on Spoken Send, say "send it", and Return follows, only in the pane or field you stopped in. [`8ed75b9`][8ed75b9], [#7], [#8]
- **history.** every dictation, one click from inserting it again. it opens right where you are, above the overlay. [#25]

<p align="center"><img src="docs/images/history.png" width="520" alt="The MouthKeys history browser open directly above the recording overlay: recent dictations newest first, each with its time, word count and destination app. Below it, the overlay is mid-dictation with its live transcript, voice trace, timer and counters."></p>

### and the small things.

- **Q for a question mark.** end with "Q", or say "Q Q" anywhere, and it types "?". off by default.
- **your voice, live.** a scrolling trace of your voice, a timer, a word count and words per minute while you speak. [#22], [#24], [#27]
- **your mic at a glance.** the active mic shows in the overlay, with the battery level of a Hollyland lapel mic. [#29], [#30]
- **an interface that stays quiet.** one visual language, Datasheet Mono: square, flat, monochrome, with orange marking only what is live. nothing on screen moves unless it means something. [#17], [design notes](design/visual-language/DESIGN.md)
- **hotkey, mic and media fixes.** holds that always end, removed mics that stay removed, media resumed only if we paused it, a hung mic routed around, and a hotkey to reprocess the last dictation. [#2], [`8295536`][8295536], [`68afebc`][68afebc], [`0e2948a`][0e2948a]

## install.

### download.

1. **[download MouthKeys.dmg](https://github.com/BenevolentFutures/MouthKeys/releases/latest/download/MouthKeys.dmg)**, the latest release.
2. open it and drag MouthKeys to Applications.
3. open MouthKeys. it walks you through the rest: Microphone, Accessibility and a speech model.

that's the whole install. you don't need to clone this repo, install Xcode or build anything. the app is signed with a Developer ID and notarized by Apple, so it opens like any other app.

it runs on macOS 15 or later. Parakeet, Nemotron and Cohere, the default engines, need Apple Silicon. Apple Speech needs macOS 26. Whisper up to Medium and Apple ASR Legacy, the older Apple engine, also run on Intel, which this fork has not tested.

**updating.** the app does not update itself. download the new DMG and drag MouthKeys over the old one; your settings, dictionary, history and permissions stay.

### build it yourself.

the code is all here, and you're welcome to build your own. it takes Xcode 26 and, ideally, a free Apple Account for signing:

```bash
git clone https://github.com/BenevolentFutures/MouthKeys.git
cd MouthKeys
./build.sh
```

[docs/BUILDING.md](docs/BUILDING.md) walks you through it: what to install, signing, a dev build that runs beside the downloaded app, installing your own build in its place, and what to do if the hotkeys go quiet.

### first launch.

**permissions.** Microphone, to hear you. Accessibility, to type into other apps. Apple ASR Legacy also asks for Speech Recognition. then pick a speech model. on Apple Silicon, setup starts English speakers on Parakeet TDT v2, the model we dictate with every day (about a 440 MiB download), and the other languages Parakeet covers on the multilingual v3 (about 460 MiB). v2 is a great default for English, and every other engine is there too, in setup or later in settings.

**coming from 0.1.0.** from 0.1.1 MouthKeys has its own bundle ID. on its first launch it copies your settings, dictionary and history from 0.1.0 once and leaves the old copy untouched. macOS sees a new app, so it asks for Microphone and Accessibility again.

**coming from FluidVoice.** stock FluidVoice and the earliest builds of this fork share the bundle ID `com.FluidApp.app`. if you have used either on this Mac, MouthKeys copies its settings, dictionary and history once, on first launch, and never changes the original. after that the two apps keep separate data and can run side by side. macOS does not carry permissions over, so you grant them again.

## privacy.

| | |
|---|---|
| **telemetry** | none. we just don't have any. |
| **user account** | none. you don't need to create anything. |
| **your voice** | local. audio and text stay on your Mac. |
| **updater** | off. the app never phones home to update itself. we think it's perfect, so we only ship an update when we absolutely have to. |

the app goes online only by your choice:

- to download the speech model you pick.
- for AI cleanup, if you set up a provider (unsupported, see below). Ollama and LM Studio stay on your Mac.
- for **Apple ASR Legacy**, which lets macOS choose where speech is recognized, and that may be Apple's servers. every other engine runs on the Mac.

Feedback opens a draft GitHub issue in your browser. the app posts nothing; you read it and submit it yourself.

## built on FluidVoice.

MouthKeys is a downstream fork of [FluidVoice](https://github.com/altic-dev/FluidVoice), taken on 2026-08-15 at upstream [`d62adc9`][base].

we simplified it, removed all the telemetry and the exotic AI features we never used, and had Claude hill-climb it for ultra-fast performance, exclusively on Apple Silicon Macs. if you want FluidVoice's AI features, FluidVoice is the app for that.

**Mac only.** no Windows, no Linux, no phones, because that's not where we work. MouthKeys was built to solve Stage 11's own problem, and we dictate with it all day.

much of *what you get* is ours; some is upstream's later work, ported by hand. [UPSTREAM.md](UPSTREAM.md) credits each commit.

### what's left out.

MouthKeys is narrower on purpose.

- **Fluid Intelligence.** FluidVoice's AI layer and its settings are not included. [#3]
- **support for AI cleanup.** the provider-based cleanup FluidVoice shipped is still in the app, under Advanced in the sidebar. we don't use it, test it or support it, and setup never asks about it. if you want it, it's yours: point your coding agent at the code and fix or change it to your heart's content.
- **telemetry.** we just don't have any. [`0e2948a`][0e2948a], [#3]
- **the built-in updater.** it updates to FluidVoice, which would replace this build, so it is off. you update by downloading the new release or rebuilding. [`19202c1`][19202c1], [#3]

### upstream.

we follow FluidVoice's work and port the fixes that fit here by hand, crediting each in the commit. what we took, what we skipped, and why: [UPSTREAM.md](UPSTREAM.md).

## contributing.

bugs and ideas go in [issues](https://github.com/BenevolentFutures/MouthKeys/issues). pull requests target `main`; start with [CONTRIBUTING.md](CONTRIBUTING.md), and [docs/BUILDING.md](docs/BUILDING.md) for the build.

---

*the best way to get what's in your head into your machine is to say it.*

---

## license.

GPL-3.0, unchanged from FluidVoice. See [LICENSE](LICENSE). FluidVoice versions published before 2026-02-23 were licensed under Apache License 2.0 ([upstream's note][relicense]); MouthKeys was forked after that date.

**Modification notice.** MouthKeys is a modified version of [FluidVoice](https://github.com/altic-dev/FluidVoice) by altic-dev. Atin Woodard has modified it since 2026-08-15. The changes are summarized under *what you get* and *built on FluidVoice* above; [UPSTREAM.md](UPSTREAM.md) and the git history record each one.

FluidVoice by altic-dev and its contributors built nearly all of this: the speech pipeline, hotkeys, typing, settings and model downloads. The models themselves come from NVIDIA, Cohere, OpenAI and Apple. If MouthKeys is useful to you, please [sponsor altic-dev](https://github.com/sponsors/altic-dev).

MouthKeys is not affiliated with or endorsed by altic-dev.

[base]: https://github.com/altic-dev/FluidVoice/commit/d62adc9ac35467f9933fda689111514545466a2d
[relicense]: https://github.com/altic-dev/FluidVoice/commit/76bc885e875e368fe5938fa44bd7246669c6b84f
[0e2948a]: https://github.com/BenevolentFutures/MouthKeys/commit/0e2948ac
[19202c1]: https://github.com/BenevolentFutures/MouthKeys/commit/19202c1a
[8ed75b9]: https://github.com/BenevolentFutures/MouthKeys/commit/8ed75b9a
[8ab26a8]: https://github.com/BenevolentFutures/MouthKeys/commit/8ab26a8f
[8295536]: https://github.com/BenevolentFutures/MouthKeys/commit/82955361
[68afebc]: https://github.com/BenevolentFutures/MouthKeys/commit/68afebce
[#2]: https://github.com/BenevolentFutures/MouthKeys/pull/2
[#3]: https://github.com/BenevolentFutures/MouthKeys/pull/3
[#4]: https://github.com/BenevolentFutures/MouthKeys/pull/4
[#7]: https://github.com/BenevolentFutures/MouthKeys/pull/7
[#8]: https://github.com/BenevolentFutures/MouthKeys/pull/8
[#9]: https://github.com/BenevolentFutures/MouthKeys/pull/9
[#10]: https://github.com/BenevolentFutures/MouthKeys/pull/10
[#17]: https://github.com/BenevolentFutures/MouthKeys/pull/17
[#22]: https://github.com/BenevolentFutures/MouthKeys/pull/22
[#24]: https://github.com/BenevolentFutures/MouthKeys/pull/24
[#25]: https://github.com/BenevolentFutures/MouthKeys/pull/25
[#27]: https://github.com/BenevolentFutures/MouthKeys/pull/27
[#29]: https://github.com/BenevolentFutures/MouthKeys/pull/29
[#30]: https://github.com/BenevolentFutures/MouthKeys/pull/30
