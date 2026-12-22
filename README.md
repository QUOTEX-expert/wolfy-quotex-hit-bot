# WOLFY QUOTEX HIT BOT

An independent Android market-analysis assistant with a dark Wolfy dashboard, Finnhub live feed, transparent technical indicators, locally saved signal history, and historical backtesting. It does **not** connect to Quotex accounts, read Quotex's internal data, or place trades.

> **Risk notice:** Binary options are high-risk products. This app is informational only. Its backtest hit rate is not a guaranteed win probability, and past results do not predict future outcomes. Confirm quotes and expiry rules on your own platform before making any manual decision.

## Features

- Nine supported markets: EUR/USD, GBP/USD, USD/JPY, AUD/USD, USD/CAD, EUR/GBP, GBP/JPY, BTC/USD, ETH/USD.
- 5-second, 15-second, 30-second, 1-minute, and 5-minute analysis.
- Finnhub REST candles at 1-minute and 5-minute resolutions, plus Finnhub WebSocket trade ticks for live prices and locally built candles.
- 5/15/30-second candles are built only from received live ticks. Finnhub candle history is not available for those intervals; the app does not resample minute history and present it as seconds data.
- EMA 9/21/50/200, RSI, MACD, Bollinger Bands, Stochastic RSI, ADX, CCI, ATR, rolling support/resistance, candlestick pattern, trend, and volatility checks.
- Multi-confirmation signal filter, sideways-market rejection, false-breakout filter, support/resistance proximity filter, and a two-candle per-market cooldown.
- Signal confidence is shown only for a confirmation profile with at least 10 resolved outcomes. It is the observed hit rate from the local backtest/forward-calibration sample—not a probability guarantee. Signals without enough calibration are shown as WAIT.
- Signal history and API token are local; the token is stored with Android secure storage.
- Automatic watchlist streaming and scanning; no trades are executed.
- GitHub Actions builds, analyzes, and tests the app, then publishes the debug APK as a workflow artifact.

## Requirements

- Flutter stable (Dart 3.4 or newer).
- Android Studio or Android SDK with Android SDK Platform 35+ and Java 17.
- A Finnhub account and API token. Finnhub availability for forex/crypto symbols, WebSocket subscriptions, and historical resolutions varies by account plan and market.

## Run on Android

1. Install Flutter and Android Studio, then run `flutter doctor` and resolve any Android toolchain warnings.
2. Clone or download this project and open a terminal in its directory.
3. Resolve packages:

   ```sh
   flutter pub get
   ```

4. Connect an Android device with USB debugging enabled, or start an Android emulator.
5. Run:

   ```sh
   flutter run
   ```

6. In the app, tap the key icon, enter your Finnhub token, and choose **Save & Connect**. The token is not embedded in the APK.

To build optimized release APKs for Android device architectures:

```sh
flutter build apk --release --split-per-abi
```

The APKs are written to `build/app/outputs/flutter-apk/`. Most modern Android phones use `app-arm64-v8a-release.apk`; older 32-bit Android devices use `app-armeabi-v7a-release.apk`. Use `app-x86_64-release.apk` for x86-64 Android devices/emulators.

When installing on a phone, start with the ARM64 APK for most Android devices. If Android reports a signature conflict with an older Wolfy build, uninstall the earlier copy and then install this APK. This CI build uses a debug certificate for local testing; a store-distributed app should use a privately managed release-signing key.

## Build APKs with GitHub Actions

Push the project to a GitHub repository or use **Actions → Android APK → Run workflow**. The workflow runs `flutter analyze`, `flutter test`, and `flutter build apk --release --split-per-abi`. Download `wolfy-quotex-hit-bot-release-apks` from the completed run's Artifacts section. No API token is needed to build.

## Market data and signal behavior

The app connects to `wss://ws.finnhub.io` for trade ticks and Finnhub's forex/crypto candle endpoints for 1-minute or 5-minute historical bars. Forex uses Finnhub's OANDA symbol format; crypto uses Coinbase USD pairs. Provider errors, no-data responses, and unsupported feeds are shown rather than replaced with demo prices.

Historical candles are downloaded for each supported asset when a token is configured. Backtesting uses only the returned candles, a next-bar-open entry assumption, and a one-candle close for the selected interval. Short-timeframe calibration begins with actual streamed candles and resolved forward outcomes; until the required samples exist, the signal remains WAIT. Historical records are device-local and are not uploaded.

Entry is a **manual next-candle reference** only. No automated trading, Quotex integration, guaranteed accuracy claims, or financial advice are provided.

## Project layout

```text
lib/
  domain/       market models, indicator calculations, signal engine, backtest
  services/     Finnhub REST/WebSocket, candle aggregation, local storage
  ui/           dashboard, branding, candle chart
android/        Android manifest, Gradle configuration, launcher mark
test/           focused calculation and candle-buffer tests
.github/        Android debug APK workflow
```

## Troubleshooting

- **No live prices:** Confirm the token is valid and that the Finnhub plan permits the selected symbol's WebSocket feed.
- **Candles unavailable:** The provider may not expose history for that symbol or plan. The app leaves the chart/analysis empty and reports the issue.
- **WAIT / calibration pending:** A complete candle history and enough resolved outcomes for the exact confirmation profile are required before a calibrated signal is eligible.
- **Android build errors:** Run `flutter doctor`, ensure Java 17 is selected, then run `flutter clean && flutter pub get`.
