# Oh Mah Jong

Oh Mah Jong (OMJ) is OpenGameStudio’s remake of **OGS Mahjong**.
We started with a Godot prototype and ended up making the game twice.
This is the **Qenesis version**, written in Haxe.

Play Mahjong solitaire, Shisen-Sho or Shisen-Sho with gravity.
Every Mahjong deal has a solution. Think you’ve found a tricky one?
Send a friend the game code and they’ll get the same tiles in the same
places. You can also build and share your own layouts.

OMJ runs on Windows, Linux, macOS, Android and in a web browser.

This source snapshot includes the Classic and New Year tiles. The Neo
theme and the music track *East River* are available only in the full game.

## Run from source

Use a Qenesis SDK that includes `qbt automate`. Add its `bin` directory
to your `PATH` and run one of these commands from the repository root.

```sh
qbt run qenomj -b         # Desktop
qbt run qenomj html5 -b   # Local web server
```

For the web build, press `b` then Enter to open the game in your default
browser (WebGL 2 required). Press `q` then Enter to stop the server.

## Licenses

The [source code](LICENSE) is licensed under MIT and the
[original content](LICENSE-CONTENT.md) under CC BY 4.0.
See the [third-party notices](THIRD_PARTY_NOTICE) and
[full credits and license texts](res/qenomj/licenses.txt).
