# /// script
# requires-python = ">=3.11,<3.14"
# dependencies = ["numpy<3"]
# ///
"""uv run tools/forge/test_melody.py: note finding on made-up pitch curves (no models)."""

import unittest

import numpy as np

import melody


def curve(notes, vib=0.35, scoop=1.2):
    out = []
    for m, sec in notes:
        n = int(sec * melody.FPS)
        t = np.arange(n) / melody.FPS
        out.append(np.full(n, np.nan) if m is None else m + vib * np.sin(2 * np.pi * 5.5 * t) * (t > 0.2) - scoop * np.exp(-t * 30))
    return np.concatenate(out)


class Notes(unittest.TestCase):
    def check(self, sung, want=None, starts=()):
        got = [m for _, _, m in melody.notes_of(curve(sung), starts)]
        self.assertEqual(got, want or [m for m, _ in sung if m is not None])

    def test_steps_vibrato_and_scoops(self):
        self.check([(60, 0.5), (62, 0.4), (64, 0.6), (65, 0.25), (64, 0.9)])

    def test_breath_and_leaps(self):
        self.check([(67, 0.5), (None, 0.4), (60, 0.5), (72, 0.7)])

    def test_repeated_note_splits_at_words(self):
        self.check([(67, 1.0)], [67, 67], [0.0, 0.5])
        self.check([(67, 1.0)], [67])

    def test_tuning(self):
        self.assertAlmostEqual(melody.tuning(curve([(60.3, 1), (64.3, 1)], scoop=0)), 30, delta=3)


if __name__ == "__main__":
    unittest.main()
