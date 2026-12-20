#!/usr/bin/env bash
# Runs inside the Android emulator job. Installs the app with every runtime
# permission granted (-g) so no permission dialog blocks the test, turns
# Bluetooth and Location on, then runs the smoke test. "flutter test" later
# reinstalls with "adb install -r", which keeps the grants.
set -x
adb wait-for-device
# Build here, not in an earlier step: the emulator step runs with a different
# Android home folder, so an earlier build is signed with a different debug
# key, the reinstall by "flutter test" fails, and the grants below are lost.
flutter build apk --debug
adb install -r -g build/app/outputs/flutter-apk/app-debug.apk
adb shell cmd bluetooth_manager enable || true
adb shell cmd location set-location-enabled true || true
sleep 5
adb shell dumpsys bluetooth_manager | grep -iE 'enabled|state:' | head -5 || true
adb shell dumpsys package sg.massgamesclub.pulseproto | grep -E 'BLUETOOTH_SCAN|ACCESS_FINE_LOCATION' | head -3 || true
set -o pipefail
flutter test integration_test/smoke_test.dart -d emulator-5554 2>&1 | tee smoke.log
