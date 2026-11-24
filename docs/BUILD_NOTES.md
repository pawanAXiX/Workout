# My Workout build notes

Swift 6.4.2 runs on x86_64 Linux with the Darwin SDK containing iPhoneOS27.2.sdk. The untouched 3.0 app is saved in commit 83a5fbf on feature/v3.1. The repository had no commits before this baseline.

Use the installed Swift native build system for tests in this environment.

```bash
CLANG_MODULE_CACHE_PATH=/tmp/my-workout-core-clang swift test --build-system native --scratch-path /tmp/my-workout-core-native
APPIMAGE_EXTRACT_AND_RUN=1 MYWORKOUT_IOS_SDK_VERSION=27.2 XDG_CACHE_HOME=/tmp/my-workout-build-cache xtool dev build --configuration release --ipa
```

The iOS build needs host socket access for the Swift build service. Tests use the native fallback because sandboxed SwiftBuild cannot open its socket pair.
