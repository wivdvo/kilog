# Implementing `custom_keychron` behavior on a built-in ISO MacBook keyboard

Audience: a technically comfortable Mac user who wants the repository's typing behavior on Apple's internal ISO keyboard. Date: 4 September 2026. Scope: macOS only; repository commit `bd4757f7614d583715602da8efac9eb72d727959`; current Karabiner-Elements 16.2.0. Assumptions: the desired positions are the repository's `[`, `;`, `'`, `-`; the built-in spare ISO key is the key immediately right of left Shift; US/ABC logical output is preferred. Excluded: reflashing Apple's keyboard controller, which is not an available or supported route; Windows/Linux portability; Keychron-only wireless and LED hardware.

## Direct answer

Use Karabiner-Elements on macOS, scoped to `is_built_in_keyboard`, and keep the macOS input source on ABC or U.S. Make the extra ISO key set a variable while it is physically down and clear the variable on release. Under that variable, translate `[`, `;`, `'`, and `-` to `ü`, `ö`, `ä`, and `ß`; put Shift-specific mappings first for `Ü`, `Ö`, `Ä`, and `?`. This recreates the useful typing behavior with a much smaller and safer rule set than copying the firmware's German-host indirection.

## What the repository actually achieves

The Keychron firmware uses five QMK layers: Mac base/Fn, Windows base/Fn, and an umlaut layer. The spare ISO key is `LT(UMLAUT, KC_NO)`, so tapping it emits nothing and holding it exposes four German positions. The layer produces `[ -> ü`, `; -> ö`, `' -> ä`, and `- -> ß`; Shift gives the three capital umlauts, while Shift+the ß position naturally gives `?`. All other cells are transparent, so Fn and ordinary keys continue to work. [Repository keymap, lines 38-110](https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/keymap/keymap.c#L38-L110).

The unusual design choice is that every connected OS is set to the plain German input layout. QMK therefore emits the German-layout scancodes needed to reconstruct a logical US base. The source contains 17 custom printable keycodes for shifted symbols and dead-key macros, swaps Y/Z, moves logical backslash to the ISO key beside Enter, and converts physical Caps Lock to Escape (Fn+that key is Caps Lock). The source helper temporarily removes physical Shift, emits the chosen German-layout scancode, then restores Shift; dead keys also emit Space. [Repository handler, lines 224-355](https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/keymap/keymap.c#L224-L355).

The firmware also forces RGB to solid white while preserving on/off state and shows a battery animation after a wireless connection. These features are Keychron-hardware-specific; they are not meaningful ports to the built-in MacBook keyboard, whose backlight and battery are managed as parts of the Mac. [RGB logic](https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/keymap/keymap.c#L114-L148); [battery greeting](https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/keymap/keymap.c#L150-L221).

Important audit caveat: the plan says 16 custom keycodes, but the enum has 17. It also says hardware flash/testing had not started. Therefore the source is strong evidence of intended behavior and compilation, but not proof of real-device behavior on every OS. [Plan status](https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/PLAN.md#L5-L36); [plan risks](https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/PLAN.md#L243-L263).

## Why the Mac implementation should be simpler

On one Mac, keeping ABC/U.S. means ordinary keys already produce the desired US characters. Only the momentary state and four special outputs are missing. Karabiner-Elements explicitly supports virtual modifiers made with a variable, conditions on that variable, built-in-keyboard scoping, mandatory/optional modifier handling, and ordered first-match evaluation. [Virtual modifier](https://karabiner-elements.pqrs.org/docs/json/extra/virtual-modifier/); [variables](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to/set-variable/); [modifier semantics](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/from/modifiers/); [evaluation priority](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-evaluation-priority/).

For ABC/U.S., macOS composes umlauts with Option-U followed by the letter; Option-S produces ß. Apple documents dead-key entry and recommends Keyboard Viewer to inspect Option/Shift mappings. [Apple: enter accented characters](https://support.apple.com/guide/mac-help/enter-characters-with-accent-marks-on-mac-mh27474/26/mac/26). The exact ABC sequences were independently checked against the Apple-supplied `com.apple.keylayout.ABC` data on the research Mac using `UCKeyTranslate`: Option-S -> ß; Option-U then u -> ü; Option-U then Shift-u -> Ü.

## Ready-to-import rule

The companion JSON contains two separately enableable rules. The first is the recommended umlaut layer. The second optionally reproduces the repository's Caps-Lock-as-Escape behavior while leaving Fn/Globe+Caps as Caps Lock.

Installation:

1. Install Karabiner-Elements 16.2.0 or later and complete its prompts for background services, Accessibility, and the DriverKit virtual keyboard. Current installation guidance lists Input Monitoring too, while the newer required-settings page notes that Accessibility normally covers it. [Installation](https://karabiner-elements.pqrs.org/docs/getting-started/installation/); [required settings](https://karabiner-elements.pqrs.org/docs/manual/misc/required-macos-settings/); [16.2.0 release](https://github.com/pqrs-org/Karabiner-Elements/releases/tag/v16.2.0).
2. Set the macOS input source to ABC or U.S. Apple documents input-source setup under System Settings > Keyboard > Text Input > Edit. [Apple input sources](https://support.apple.com/guide/mac-help/change-input-sources-settings-mchl84525d76/mac).
3. Open Karabiner-EventViewer, choose Capture Raw Input Events, select the built-in keyboard, and press the key immediately right of left Shift. It should normally report `non_us_backslash`. Karabiner key names are hardware/HID-like, not printed symbols. [EventViewer](https://karabiner-elements.pqrs.org/docs/manual/operation/eventviewer/); [non-ANSI key names](https://karabiner-elements.pqrs.org/docs/help/troubleshooting/symbols-with-non-ansi-keyboard/).
4. If EventViewer reports `grave_accent_and_tilde`, either replace `non_us_backslash` once in the JSON or use Karabiner 16.2's Devices > Swap ISO layout-specific keys option. Set Virtual Keyboard type to ISO. [Keyboard type and ISO swap](https://karabiner-elements.pqrs.org/docs/manual/configuration/configure-keyboard-type/).
5. Put the companion JSON in `~/.config/karabiner/assets/complex_modifications/`, then use Karabiner-Elements Settings > Complex Modifications > Add predefined rule and enable the first rule. Karabiner documents that directory and UI flow. [File locations](https://karabiner-elements.pqrs.org/docs/json/location/); [custom rule format](https://karabiner-elements.pqrs.org/docs/json/root-data-structure/).

## Resulting keymap

Hold the ISO key beside left Shift:

| Physical target | Output | With Shift | Implementation |
|---|---:|---:|---|
| `[` | ü | Ü | Option-U, then u / Shift-u |
| `;` | ö | Ö | Option-U, then o / Shift-o |
| `'` | ä | Ä | Option-U, then a / Shift-a |
| `-` | ß | `?` | Option-S / Shift-/ |

Tap the ISO key alone: no output. All other keys while it is held: unchanged. Command, Control, Option, and Fn chords on the four targets deliberately bypass text composition, preserving normal shortcut behavior. Caps Lock is accepted and preserved; verify its exact interaction if it matters to the workflow. Auto-repeat is disabled for the four synthesized outputs, matching the firmware's effective one-tap-per-press behavior for its custom paths.

## What not to use

`hidutil` alone cannot implement the layer. Apple's `UserKeyMapping` is a static source-HID-usage to destination-HID-usage table; it has no held-key variable, conditions, or multi-event output. Its mappings disappear at reboot or when the keyboard service is removed. [Apple TN2450](https://developer.apple.com/library/archive/technotes/tn2450/_index.html).

A custom `.keylayout` plus mapping the ISO key to Right Option can work, but it turns the ISO key into a real Option modifier and can interfere with Option shortcuts; it also adds input-layout maintenance. Using a German input source plus all 17 base remaps is the closest semantic clone of the firmware, but is unnecessary for a Mac-only implementation and expands the failure surface substantially.

## Limitations and verification

- The exact ISO event name is hardware- and ISO-swap-dependent; EventViewer is decisive.
- Test `Shift + ISO + target` on the exact MacBook. If EventViewer misses the three-key chord, the hardware matrix may be the limitation. [Karabiner three-key troubleshooting](https://karabiner-elements.pqrs.org/docs/help/troubleshooting/cannot-use-some-key-combination/).
- The rule depends on ABC/U.S. and intentionally disables itself under other input sources. EventViewer's Variables tab shows the active source identifier. [Input-source condition](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/conditions/input-source/).
- Karabiner requires sensitive system permissions because it receives and modifies keyboard events. Apple describes the privacy impact of Input Monitoring; Karabiner says its event processing remains local. [Apple Input Monitoring](https://support.apple.com/en-asia/guide/mac-help/mchl4cedafb6/mac); [Karabiner privacy](https://karabiner-elements.pqrs.org/docs/privacy/).
- The report does not claim FileVault preboot support. After-login behavior is the target.

## Validation checklist

1. Tap ISO: nothing.
2. Hold ISO and type `[ ; ' -`: `üöäß`.
3. Hold Shift+ISO and type `[ ; ' -`: `ÜÖÄ?`.
4. Hold ISO and type other letters: unchanged.
5. Confirm Command/Control/Option/Fn shortcuts on the four targets remain ordinary shortcuts.
6. Toggle Caps Lock and retest lowercase/capital umlauts.
7. In EventViewer, confirm the layer variable returns to 0 after ISO release, including after fast rolls and interrupted chords.

## Claim-to-source ledger

- `custom_keychron` keymap, wivdvo, commit bd4757f, 2026-07-09; direct source inspection, URLs above.
- `custom_keychron` PLAN/README/CLAUDE, wivdvo, commit bd4757f; direct source inspection; documentation contradictions disclosed.
- Karabiner-Elements documentation, pqrs.org, pages last modified January-September 2026; virtual modifiers, variables, modifiers, device/input-source conditions, ISO handling, install/permissions, file format.
- Karabiner-Elements v16.2.0 release, pqrs-org, 2026-08-30.
- Apple TN2450, Apple Developer, 2017; authoritative `hidutil` capability and lifetime.
- Apple Mac Help for input sources and accented characters, current macOS 26 guide, accessed 2026-09-04.

Research stopped after the source behavior, current host-side mechanism, ISO identification, permission requirements, alternatives, and executable configuration all had primary support or an explicit limitation. Further broad searching was unlikely to change the recommendation; remaining uncertainty requires testing on the user's exact MacBook.
