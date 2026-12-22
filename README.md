# WOLFY QUOTEX SCREEN READER

Android screen-reading assistant for visible trading-chart text. It does **not** use Finnhub or another market-data feed. It asks Android for explicit MediaProjection screen-sharing consent, then runs on-device OCR over the center portion of the display.

## Important limitations

- Quotex has no authorized integration in this app. It does not log in, inspect hidden data, interact with Quotex, or place orders.
- OCR displays visible text and numeric candidates only. OCR can misread chart labels, prices, OTC text, account figures, or overlays.
- Visible-screen OCR cannot reliably reconstruct candle OHLC, chart scales, OTC pricing, or binary-option expiry outcomes. Therefore, this build always reports **WAIT** and never produces a BUY/SELL direction, confidence, or win-rate claim.
- Screen pixels and recognized text are processed locally in memory; the app does not save or upload screen captures or OCR readouts. Stop capture from the app or Android's screen-sharing notification when finished.
- Screen capture can expose sensitive content. Start it only when the chart is visible, and stop before opening account or personal information.
- This independent research utility is not affiliated with Quotex. Binary options are high risk.

## Run

1. Install Flutter stable (Dart 3.4+) and Android Studio with Java 17.
2. Connect an Android device or start an emulator.
3. From the project directory:

   ```sh
   flutter pub get
   flutter run
   ```

4. Tap **Start**, approve Android's screen-sharing prompt, then switch to the chart. The persistent Android notification includes a stop action.

The chart readout is current only while Android screen sharing is active. Screen-reader permission is granted by Android for that capture session; the app does not bypass or persist it.

## Build release APKs

```sh
flutter build apk --release --split-per-abi
```

For most modern Android phones, use `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`. Older 32-bit ARM phones use `app-armeabi-v7a-release.apk`; x86-64 is generally for emulators.

GitHub Actions runs `flutter analyze`, `flutter test`, and builds optimized ABI-specific release APKs. The artifacts are attached to each successful workflow run. CI release builds are signed with the debug certificate for testing, not a private Play Store signing key. If Android reports a signature conflict while installing, uninstall the earlier Wolfy app first.

## Implementation

- `android/.../MainActivity.kt`: starts capture only after Android's MediaProjection permission result and exposes Flutter platform channels.
- `android/.../ScreenCaptureService.kt`: foreground MediaProjection service, periodic image sampling, center-screen crop OCR with Google ML Kit, and transient readout events.
- `lib/services/quotex_screen_reader.dart`: platform/event channel client.
- `lib/ui/dashboard_screen.dart`: capture controls, OCR readout, privacy notes, and conservative WAIT-only result.
