# My Workout build notes

Swift 6.4.2 runs on x86_64 Linux with the Darwin SDK containing iPhoneOS27.2.sdk. The untouched 3.0 app is saved in commit 83a5fbf on feature/v3.1. The repository had no commits before this baseline.

Use the installed Swift native build system for tests in this environment.

```bash
CLANG_MODULE_CACHE_PATH=/tmp/my-workout-core-clang swift test --build-system native --scratch-path /tmp/my-workout-core-native
APPIMAGE_EXTRACT_AND_RUN=1 MYWORKOUT_IOS_SDK_VERSION=27.2 XDG_CACHE_HOME=/tmp/my-workout-build-cache xtool dev build --configuration release --ipa
```

The iOS build needs host socket access for the Swift build service. Tests use the native fallback because sandboxed SwiftBuild cannot open its socket pair.

## My Workout 3.1 release

The release metadata is version 3.1.0, build 6. Build the Linux/LiveContainer IPA with the command above, then copy `xtool/MyWorkout.ipa` to `dist/MyWorkout-3.1.ipa`. The previous `dist/MyWorkout-3.0.ipa` is retained.

Swift Charts, Accessibility chart descriptors, the provider clients, Coach UI, and program-change handling compile in the Linux xtool build. No third-party dependencies were added. The SDK remains 27.2 and the deployment target remains iOS 17. The existing ad-hoc signing linker option is preserved for LiveContainer to re-sign on the phone.

The owner requested completion without further feature checks and will test the app afterward. No new device, native SwiftData runtime, real Google-account, or paid AI-provider result is claimed. Manual cases are listed in QA_LOG.md.

Google account backup requires the owner's OAuth client configuration in Settings → Google → Add Google credentials; no rebuild is needed. See Google-Setup.md. AI providers are configured with the user's own key inside Settings; keys are not compiled into the IPA.

The source remains on feature/v3.1. The original repository had no main branch, so the 3.0 baseline for source comparison is 83a5fbf.
