# Avatar Battle · Flutter

Local review edition of the avatar creator, exploration map and combat interface. Use Flutter 3.44.9. The companion Unity project supplies the native battle scene.

```sh
flutter pub get
dart run build_runner build
flutter test
```

To play the native battle on an iOS simulator, export the companion Unity project with Simulator SDK into this project's ios/unityLibrary folder. Then run:

```sh
bash scripts/run-ios-simulator.sh --dart-define=BASE_URL=https://your-backend.example
```

Avatar generation and account services require your own compatible backend. The default address is deliberately unassigned. Configure signing under your own Apple team and Android keystore for device distribution.

## Art

The forest tile atlas is CC0, with source and credits in assets/world/LICENSE.txt. The remaining bundled artwork uses new review-edition illustrations, icons, terrain and fighter sprites. Style thumbnails are illustrative previews.
