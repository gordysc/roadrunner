# Roadrunner

Roadrunner is a macOS app that tests the speed of your network connection.

## Features

- **Speed test:** Roadrunner measures ping, jitter, download speed and upload speed. A dial and a chart show the speed live while the test runs.
- **Loaded ping:** Roadrunner also measures ping during the download and upload tests. If the loaded ping is much higher than the idle ping, your router holds too much data in its queues ("bufferbloat"). Then calls and games lag while other people download.
- **History:** Roadrunner saves each result. The **History** screen shows averages, a trend chart and a list of tests. You can copy the history as CSV.
- **Settings:** You can set the test length (5, 10 or 20 seconds per direction) and the number of parallel streams. Roadrunner can also run a test when it opens.

Keyboard shortcuts: **⌘R** starts a test. **⌘.** stops a test.

## How the test works

Roadrunner can use two test servers. Select the server in **Settings**.

- **Apple** (default): The content delivery network of Apple. The `networkQuality` command in macOS uses the same servers. Each download stream gets one 4 GB file, so a test sends few requests.
- **Cloudflare**: The free endpoints at `speed.cloudflare.com`. Cloudflare limits large downloads from one IP address. After a few tests on a fast connection, Cloudflare can slow or block downloads for some time.

Each test has three steps:

1. **Ping:** Roadrunner sends 15 small requests on one open connection.
2. **Download:** Six parallel streams download data for 10 seconds. Roadrunner counts the bytes as they arrive.
3. **Upload:** Six parallel streams upload data for 10 seconds.

Each stream uses its own connection.

Roadrunner ignores the first 2 seconds of each transfer, because TCP starts slowly. The result is the average speed after that time.

Roadrunner keeps the history in `~/Library/Application Support/Roadrunner/history.json`. It does not save your IP address.

## Build from source

You must have macOS 15 or later, and Xcode with Swift 6.

1. Open Terminal in the project folder.
2. Type `make install`.

The command builds the app, copies it to `/Applications`, and opens it.

Other `make` targets:

| Target | Result |
| --- | --- |
| `make app` | Builds `build/Roadrunner.app`. |
| `make run` | Builds the app and opens it from `build/`. |
| `make test` | Runs the unit tests. |
| `make icon` | Makes `Resources/AppIcon.icns` again. |
| `make clean` | Removes the build output. |

To also run a short live test against Cloudflare, type `ROADRUNNER_NETWORK_TESTS=1 swift test --filter LiveSpeedTest`.

To start a test as Roadrunner opens, for one launch only, type `open -a Roadrunner --args -runOnLaunch YES`.
