# Native activity simulator fixture

This branch-only debug entry point uses the real Flutter platform channel,
production portrait loader, iOS coordinator and WidgetKit extension. No user
account, backend requests, authentication, production push or fake audio.
The fixture query is compiled only for debug simulators and requires an explicit
launch argument. The app's normal entry point never invokes it.

Use the `SadaFM native Live Activity simulator captures` Codemagic manual
workflow on the isolated fixture branch (free Mac M2 only). The previous
unsigned simulator compile workflow remains available.

The UI test verifies that the OS ActivityKit session exists, matches phase and
kind, has the expected portrait, and is subsequently ended. Compact and expanded
attempt screenshots are native simulator captures, not artwork; visually
inspect them before claiming that a given system surface rendered. If SpringBoard
cannot show an expanded view, the capture remains an attempt, not a pass.
No claim about physical hardware, remote APNs, actual audio or the lock screen.

The temporary XCTest target is added only on CI's disposable checkout through
Xcodeproj. Source files and app release routes on main stay untouched.
