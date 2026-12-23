# Solfejonator

Learn solfège by ear, with your voice and the songs you like. A native desktop app for Linux and
macOS written in [Odin](https://odin-lang.org) with vinland-ui.

![Levels](docs/images/levels.png)

- **Levels.** Ten steps and 50 levels, from one easy note to all twelve. Listen, hear it inside,
  sing, and name what you hear.
- **Mistakes come back.** A missed note is practised alone until it is right, then the melody starts
  over, until you get all of it in one go.
- **Ears first.** Nothing about your pitch shows while you sing. The review comes after the level:
  every note where you put it, the line of your voice, and both to listen to,
  alone or together.
- **Songs.** Give it a recording. It takes the singer out, writes the melody as syllables and lets
  you step in, with speed, pitch and phrase loops.
- **Your names.** Movable or fixed do, Sol or So, Ti or Si, La- or Do-based minor, numbers, letters.
- **Private.** Your voice stays in memory and is gone when you leave the review.

![The review of a level](docs/images/review.png)

## Build

You need the Odin compiler (built with `dev-2026-11`), SDL3, and vinland-ui in a folder next to this
one.

```sh
./build.sh release
./build/solfejonator
```

Adding songs also needs [uv](https://docs.astral.sh/uv/). The first song downloads about 3 GB of
tools and models; after that everything but the search for words and cover works offline. Songs land in
`~/Music/Solfejonator` as [`.solpak`](docs/FORMAT.md) files. Use recordings you have the right to use.

Headphones help: without them the microphone hears the app as well.

## Test

```sh
odin test src -collection:vinland=../vinland-ui -o:speed -out:build/tests
uv run tools/forge/test_melody.py
../vinland-ui/build/vui-test tests/e2e/solfejonator.vt
```

## Read more

- [How it compares with research on ear training](docs/RESEARCH.md), including where it goes against it
- [Why the levels come in this order](docs/CURRICULUM.md)
- [The `.solpak` format](docs/FORMAT.md)

## Licence

MIT, see [LICENSE](LICENSE). The sampled instruments and fonts have their own:
[sounds](assets/sounds/CREDITS.md), [Nunito Sans](assets/fonts/NunitoSans-OFL.txt),
[Noto Music](assets/fonts/NotoMusic-OFL.txt) (both OFL).
