# The `.solpak` format, version 1

A `.solpak` is a ZIP archive with one song: its sound without the singer, the singer alone, and the
melody as notes. It is a sibling of VikingForge's `.vikingloot`, with a melody where that one has a
guitar chart.

```
manifest.json        first entry, so a file can be listed without reading the rest
melody.json
stems/backing.ogg    everything except the lead voice
stems/vocals.ogg     the lead voice
audio/full.ogg       optional: the recording as it was
cover.jpg            optional
```

Audio is Ogg Vorbis. Entries may be stored or deflated. All sound files start at the same instant,
and every time in the pack is in seconds from it.

## manifest.json

| Field | Type | Meaning |
|---|---|---|
| `format` | string | Always `"solpak"` |
| `version` | number | `1` |
| `title`, `artist`, `album` | string | May be empty, except `title` |
| `year` | number | `0` when unknown |
| `duration` | number | Seconds |
| `melody` | string | Path of the melody file |
| `cover`, `full` | string | Paths, or `""` |
| `stems` | array | `{"id": "vocals", "file": "stems/vocals.ogg"}`. The id `vocals` is the voice that the "Singer" control turns down; every other stem is accompaniment |

## melody.json

```json
{
  "version": 1,
  "key": {"tonic": 7, "mode": "major", "confidence": 0.8},
  "tuning_cents": -12.0,
  "notes": [{"t": 12.41, "d": 0.38, "midi": 67, "lyric": "word", "line": 0}],
  "lines": [{"start": 12.4, "end": 16.0, "text": "The words of the line"}]
}
```

- `key.tonic` is a pitch class, 0 = C. `mode` is `major` or `minor`. `confidence` runs from 0 to 1.
  The learner can correct the key in the app; the correction is written back with confidence 1.
- `tuning_cents` is how far the recording sits from A = 440 Hz.
- `notes` are in time order. `midi` is a whole semitone. `line` points into `lines`. A word sung over
  several notes has its text on the first one and `–` on the rest.

Syllables are not stored. They follow from the notes, the key and the naming the learner chose, so a
pack serves movable do, fixed do, numbers and letters alike.

## Making one

*Songs, Add a song* in the app, or by hand:

```sh
echo '{"audio": "/path/song.flac", "title": "…", "artist": "…", "out_dir": "/path"}' > job/job.json
uv run --no-project --script tools/forge/build_song.py job
```

`audio` may be a file, a link, or a `.vikingloot`. Optional keys: `stems` (`best` or `fast`),
`lyrics` (`auto` or `none`), `lyrics_text`, `gpu` (`true` or `false`).
