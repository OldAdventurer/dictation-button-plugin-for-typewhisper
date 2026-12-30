# Dictation Button Plug-in

**For [TypeWhisper](https://www.typewhisper.com/en/) on MacBook Pro models with a Touch Bar**

I still use the Touch Bar on my MacBook Pro. I wanted to start dictating without remembering another keyboard shortcut. There was room for a button right next to the volume controls.

So I built one. Tap the blue waveform, speak, then tap the square to finish. If you prefer, hold the button while you talk and let go when you’re done.

I’m sharing it for free. If you still use your Touch Bar too, I hope you find it useful.

— [Jakub Adamus](https://adamus.sk/) · [@OldAdventurer](https://github.com/OldAdventurer)

**Version 1.0.0** · [Set up the button](#try-it-on-your-mac) · [Troubleshooting](#if-the-blue-waveform-is-missing) · [Build from source](#build-and-test) · [MIT license](LICENSE)

## What the four icons mean

![The waveform means ready, the square means recording, three dots mean processing and the warning triangle signals an error.](docs/button-states.png)

## Try it on your Mac

Use a MacBook Pro with a Touch Bar, macOS 14 or later, and the direct-download edition of TypeWhisper 1.9.1 or later. Choose a working speech engine in TypeWhisper first. The add-on itself requires no API key.

[Build the plug-in](#build-and-test) and use the resulting bundle. If you already have `DictationButtonPlugin-1.0.0.zip`, unzip it first. If you installed an earlier test build, remove it in TypeWhisper settings before installing this version so you have only one button.

1. Quit TypeWhisper when it finishes any active recording. In Finder, press Shift-Command-G and enter `~/Library/Application Support/TypeWhisper/Plugins/`.
2. Copy `TouchBarDictationButtonPlugin.bundle` into that folder. Open TypeWhisper and enable Dictation Button Plug-in in the plug-ins list.
3. In TypeWhisper Settings → Advanced, enable API Server. Check that TypeWhisper has Microphone and Accessibility access for recording and pasting.
4. Open **System Settings → Keyboard → Touch Bar Settings**. Set **Touch Bar shows** to **App Controls**, turn on **Show Control Strip**, then click **Done**.

   ![Touch Bar Settings with red outlines around App Controls and the enabled Show Control Strip switch.](docs/touch-bar-settings.png)

5. In a blank note, tap the blue waveform and speak. Tap the stop square to finish.

## If the blue waveform is missing

- **No brightness or volume controls?** Collapse the Control Strip and check the two settings in step 4.
- **Only the waveform is missing?** Keep TypeWhisper open and the plug-in enabled. Go to **TypeWhisper → Settings → Dictation Button Plug-in → Restore Touch Bar button**.
- **Seeing a microphone instead?** That’s Apple Dictation. Look for the blue waveform to the left of the brightness control.

## Using the button

In **TypeWhisper → Settings → Dictation Button Plug-in**, choose **Tap to toggle** (the default) or **Hold to talk**. You can also stop a recording there or check what a warning means.

If you tap again while TypeWhisper is finishing, the next recording starts as soon as TypeWhisper is ready. Wait for the square before you speak. Tap again to cancel.

Before dictating in a terminal, check whether your TypeWhisper workflow presses Return automatically. This can run the text as a command.

<details>
<summary>Recording limits and quick restarts</summary>

Recordings stop after five minutes. After a successful stop, the plug-in waits half a second and retries a busy engine for up to two seconds. Switching apps or releasing the button in hold mode cancels a pending restart. If the square stays visible after you try to stop, open the plug-in settings and choose **Stop recording**.

</details>

## How it works

The add-on registers a single item in the macOS Control Strip while enabled. It loads the blue icon from the installed TypeWhisper app and tries to restore the button when the Control Strip process restarts. It leaves your system layout unchanged. It uses undocumented macOS interfaces that may change across releases. This build targets the direct-download edition only.

Dictation Button Plug-in reads TypeWhisper's local API connection details and sends authenticated POST requests to the dictation start and stop endpoints on 127.0.0.1. It does not collect audio, read transcript text, or send requests to other hosts. Your chosen TypeWhisper engine and workflows determine whether processing uses a cloud service.

To remove the button, disable Dictation Button Plug-in. To uninstall, quit TypeWhisper and move TouchBarDictationButtonPlugin.bundle out of its Plugins folder.

## Build and test

To regenerate the illustrated guide from the four original Touch Bar screenshots, run `swift docs/RenderGuide.swift` from the directory containing this README.

For a release build, use Xcode with Swift 6, the direct-download TypeWhisper application, and a matching checkout of [typewhisper-mac](https://github.com/TypeWhisper/typewhisper-mac). Set TYPEWHISPER_SDK to its TypeWhisperPluginSDK directory. Run the following from the folder containing build.sh.

```sh
TYPEWHISPER_SDK=/path/to/typewhisper-mac/TypeWhisperPluginSDK bash build.sh
```

The build links the host's framework and creates an ad hoc signed universal bundle, a plug-in ZIP and a source ZIP. The bundle is for local testing and is not notarized. For an offline test of the button state transitions, run these commands from TypeWhisperPluginSDK/Plugins/TouchBarDictationButtonPlugin.

```sh
xcrun swiftc -swift-version 6 Dictation.swift Tests/DictationTests.swift -o /tmp/TouchBarDictationButtonTests
/tmp/TouchBarDictationButtonTests
```

## Credits and license

[Jakub Adamus](https://adamus.sk/) designed the button and tested it on a MacBook Pro. ChatGPT and OpenAI Codex helped with development, tests and documentation. Neither tool is required to use the button.

The original add-on code and documentation are available under the [MIT license](LICENSE). You may use, modify and share them for free, including commercially, with the copyright and license notice.

This independent plug-in is not affiliated with or endorsed by Apple or the TypeWhisper project. TypeWhisper and its SDK are separate dependencies covered by [their own terms](https://github.com/TypeWhisper/typewhisper-mac/blob/main/LICENSE). The [TypeWhisper name and artwork](https://github.com/TypeWhisper/typewhisper-mac/blob/main/TRADEMARK.md) and third-party elements visible in screenshots belong to their respective owners.

Mac, MacBook Pro, macOS and Touch Bar are trademarks of Apple Inc., registered in the U.S. and other countries and regions.
