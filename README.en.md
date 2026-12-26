# Horizon

[Français](README.md)

An iPhone app that saves a video or its audio from a public link. Everything runs on the iPhone: no computer left on, no server, no in-app account.

- Videos go to **Photos**.
- Audio (M4A, or MP3 when the site provides it) stays in Horizon and in **Files**.
- The engine is [yt-dlp](https://github.com/yt-dlp/yt-dlp), built into the app.

Requires an iPhone with iOS 17 or later. **The app is in French only for now.**

## Install

Horizon is not on the App Store. You need a computer the first time, then for each reinstall.

1. Download `Horizon.ipa` from the [latest release](https://github.com/ismollite/Horizon/releases/latest).
2. Install [iloader](https://github.com/nab138/iloader/releases) on the computer. On Windows you also need [iTunes](https://apple.co/ms).
3. Plug in the iPhone, unlock it and tap **Trust**.
4. In iloader, sign in with your Apple account, select the iPhone, then import `Horizon.ipa`.
5. On the iPhone, turn on **Settings > Privacy & Security > Developer Mode**, at the very bottom, then restart.
6. If the iPhone asks: **Settings > General > VPN & Device Management**, tap your account, then **Trust**.

With a free Apple account the app stops opening after 7 days: repeat step 4.
iloader is a separate project. You give your Apple account to iloader, never to Horizon.

### With SideStore or AltStore

If you already use one of them, add this source to install Horizon and get its updates:

```
https://raw.githubusercontent.com/ismollite/Horizon/main/source.json
```

## Limits

- Public content only: no private accounts, no protected (DRM) content.
- Keep Horizon open during a long download: iOS quickly pauses apps you leave.
- Photos, and carousel items after the first one, are not downloaded.
- Video from Dailymotion, and other sites that stream the same way, does not work yet.
- A site can change and block downloads until the engine is updated.

## Privacy

Horizon has no server, no ads and no analytics. The app contacts the sites of the links you give it, and `pypi.org` to update its engine.

## Responsible use

Save only your own content, or content you have the right to copy. Many sites forbid downloading in their terms of service; you are responsible for how you use the app.

Horizon is not affiliated with any supported site, or with Apple.

## Build

See [docs/fabriquer.md](docs/fabriquer.md) (in French).

## License

Horizon's code: [MIT](LICENSE). Bundled components: [LICENCES-TIERS.md](LICENCES-TIERS.md).
