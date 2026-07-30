# SiriRemoteVibe Next-Phase Engineering Spec

## Goals

1. Make SiriRemoteVibe cursor movement eligible for macOS Universal Control handoff to an iPad.
2. Convert recently added hard-coded behavior into documented, hot-reloadable configuration.
3. Preserve the validated default layout and avoid reintroducing single-finger gesture conflicts.

## Current validated behavior

- One finger in the center moves the pointer.
- Immediate outer-ring rotation scrolls.
- An initial outer-ring dwell opens the native app switcher; rotation selects and lift commits.
- Two-finger tap performs right-click.
- Two-finger four-way swipes navigate Spaces, Mission Control, and App Exposé.
- Center-button tap sends Enter; holding it starts sticky drag.
- Back is Smart Back on macOS and Backspace in Microsoft Remote Desktop.
- Play/Pause selects the next tab; Home + Play/Pause selects the previous tab.
- App switching uses Command+Tab on macOS and held Option+Tab in Microsoft Remote Desktop.
- Siri short press sends Enter; physical Siri hold controls voice input and the remote microphone.

## Workstream A: Universal Control pointer handoff

### Problem

`CursorController.moveCursor` currently:

1. reads the current absolute Quartz cursor position;
2. adds the Siri Remote delta;
3. clamps the target to rectangles returned by `CGGetActiveDisplayList`;
4. posts an absolute `CGEvent` mouse move.

An iPad connected through Universal Control is not a `CGDirectDisplay`. The clamp therefore keeps
the synthetic cursor on the Mac. More importantly, Universal Control appears to hand off only
device-level relative HID motion, not ordinary synthetic absolute `CGEvent` movement.

### Evidence collected

- Removing only the display clamp is not expected to be sufficient: synthetic `CGEvent` motion is
  not treated as physical HID movement by Universal Control.
- `IOHIDUserDeviceCreateWithProperties` can create a virtual relative mouse, but Apple requires
  `com.apple.developer.hid.virtual.device`.
- The current self-signed/public build cannot obtain that restricted entitlement.
- The legacy `IOHIDPostEvent` API supports `kIOHIDSetRelativeCursorPosition` and requires Input
  Monitoring/Post Event approval. It is deprecated but still present in the macOS SDK and should be
  tested before committing to a DriverKit dependency.

### Experiments, in order

1. **Legacy relative HIDSystem probe**
   - Build a standalone signed diagnostic using `IOHIDParamConnect` and `IOHIDPostEvent`.
   - Post `NX_MOUSEMOVED` with `mouseMove.dx/dy` and
     `kIOHIDSetRelativeCursorPosition | kIOHIDPostHIDManagerEvent`.
   - Confirm ordinary Mac pointer movement first.
   - With Universal Control active, push repeatedly across the configured Mac edge.
   - Record return values, TCC prompts, and whether the iPad cursor appears.

2. **CGEvent delta probe**
   - As a negative-control experiment, post a mouse event with both an absolute edge location and
     `mouseEventDeltaX/Y`.
   - Do not merge this path unless it demonstrably crosses to the iPad.

3. **Virtual HID driver fallback**
   - If both user-space probes fail, evaluate
     `Karabiner-DriverKit-VirtualHIDDevice` as an optional integration.
   - Prefer communicating with an already installed compatible driver over embedding a new system
     extension.
   - If SiriRemoteVibe must ship its own driver, document Apple entitlement requirements, signing,
     installation approval, recovery, and release implications before implementation.

### Architecture if a relative path succeeds

- Add a `PointerBackend` protocol:
  - `CGEventPointerBackend`: current absolute path and multi-display behavior.
  - `RelativeHIDPointerBackend`: relative device-level motion.
- Keep clicks, dragging, and scrolling separate from movement backend selection.
- Select the relative backend only when initialization succeeds; surface failure explicitly in the
  Settings UI rather than silently falling back while claiming Universal Control support.
- Never remove the existing CGEvent backend; it is the portable default.

### Acceptance criteria

- The Siri Remote pointer crosses from the Mac to the paired iPad through the same configured edge
  used by the built-in trackpad.
- It can return from the iPad to the Mac.
- Pointer speed, acceleration, click, drag, and two-finger gestures remain correct on the Mac.
- Failure to initialize the relative backend is visible and does not break ordinary pointer use.

## Workstream B: Configuration-first gesture model

### Problem

Several validated behaviors are currently represented by constants or app-specific branches in
Swift. Changing them requires a rebuild and, without stable signing, previously required repeated
TCC approval.

### Settings to expose

Add a structured `settings.gestures` block rather than more unrelated top-level fields:

```jsonc
{
  "settings": {
    "gestures": {
      "twoFingerTapMaxDuration": 0.6,
      "twoFingerTapMaxDistance": 0.12,
      "twoFingerSwipeMaxDuration": 0.8,
      "twoFingerSwipeMinDistance": 0.12,
      "ringAppSwitch": {
        "enabled": true,
        "dwellDuration": 0.3,
        "dwellMoveTolerance": 0.06,
        "stepDistance": 36,
        "remoteStepInterval": 0.18
      }
    }
  }
}
```

Requirements:

- Decode every new field with the current validated value as its default.
- Encode it through `ConfigWriter`.
- Add it to `TuneSettings`, `applyTune`, persistence, and Settings UI.
- Hot reload all values without restarting the app.
- Keep old `swipeDistance/swipeDuration/swipeAxisRatio` decoding for compatibility, but document
  that they no longer control two-finger swipe classification after migration.

### Actions to expose

`smartBack` is now a first-class action. Complete its public surface:

- Add parser/encoder round-trip tests.
- Add it to layout editor labels and documentation.
- Add configurable fields:
  - editable action, default `delete`;
  - non-editable action, default `cmd+[`;
  - optional editable AX roles.
- Keep per-app overrides. Microsoft Remote Desktop must continue to override Back with repeatable
  Delete because macOS Accessibility cannot inspect focus inside the Windows session.

### App-switch profiles

Replace the hard-coded Microsoft Remote Desktop bundle check with config:

```jsonc
{
  "settings": {
    "appSwitchProfiles": {
      "default": {
        "modifier": "cmd",
        "reverseModifier": "shift",
        "stepInterval": 0
      },
      "com.microsoft.rdc.macos": {
        "modifier": "opt",
        "reverseModifier": "shift",
        "stepInterval": 0.18
      }
    }
  }
}
```

The profile must be captured when the ring dwell activates and remain fixed for the entire gesture.

### Center button behavior

Formalize the existing special-case semantics:

- `select` config action controls short press.
- `settings.selectHold` controls sticky-drag enablement and threshold.
- If `select` is absent, short press falls back to left click.
- Sticky-drag drop must remain guaranteed even if config reloads during a drag.

### Home layer behavior

Document and expose whether a layer is:

- `momentary`;
- `toggle`;
- `both` (current Home behavior).

Do not hard-code this distinction by button name.

### Tests

Add pure state-machine tests for:

- immediate ring movement cancels dwell and scrolls;
- small ring jitter does not cancel dwell;
- dwell activation freezes pointer movement;
- ring lift commits and releases Command/Option exactly once;
- two-finger tap versus swipe boundary;
- app-switch profile captured at gesture start;
- Smart Back editable/non-editable decisions;
- Home layer momentary and toggle transitions;
- center short press versus sticky-drag hold.

Avoid tests that require real Accessibility or HID devices. Extract classifiers and transition logic
into pure types under `SiriRemoteCore`.

## Workstream C: Stable local signing

Local development can use a self-signed code-signing identity named
`siriRemote Local Signing` from the login keychain. A stable certificate and Bundle ID produce a
certificate-based designated requirement, allowing TCC grants to survive rebuilds.

`app/create_app_bundle.sh` now:

- uses the stable identity automatically for local builds when present;
- does not contain a keychain password;
- keeps public Release builds ad-hoc through `HYPERVIBE_SIGN_MODE=adhoc`;
- falls back to ad-hoc when the local identity is absent.

Do not commit the private key, P12, password, or generated certificate artifacts.

## Delivery order

1. Extract and test gesture classifiers/state machines.
2. Add the structured config model and hot-reload wiring.
3. Move hard-coded App switch and layer behavior behind config.
4. Run the Universal Control probes.
5. Integrate a relative pointer backend only after a probe proves iPad handoff.
6. Update README/default examples and migrate the local config.

## Non-goals

- Do not attempt to software-trigger the Siri Remote microphone. Physical Siri-button activation is
  a firmware/Apple-driver requirement already established by testing.
- Do not reintroduce single-finger swipes; they conflict with pointer movement.
- Do not bundle PacketLogger or private signing material.
