# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Stack

Odin + vinland-ui (chosen by the user), SDL3 for sound in and out. Song building runs a Python tool on the learner's own computer. Desktop: Linux first, macOS by the same code.

## Users

Beginners who want to sing in tune and learn solfège. No theory is assumed: no notation, no key signatures, no prior instrument. They sit at a desk or stand near it, alone, often with headphones, and sing out loud.

Later audiences (not built for yet): instrumentalists training their ear, and music students who need notation, minor, modal and chromatic work.

## Product Purpose

Solfejonator teaches people to hear and sing the degrees of the scale: first in short training levels, then in real songs with the lead voice taken out. Success is a learner who can find Do in a song they love and sing its melody in syllables without looking at anything.

## Positioning

It trains the ear, so it keeps the eyes out of it. While the learner sings, nothing on screen says whether the pitch is right. Correction comes after the take, by ear.

## Operating Context

- Listen, sing, correct, then review. The microphone records during the take; it is analysed when the take ends.
- Songs are quiet, melodic and voice-led, Simon & Garfunkel being the user's own example.
- Headphones are the normal setup: backing music that leaks into the microphone spoils the review.
- Offline by default. Only building a song from a link, or looking up lyrics, uses the internet.

## Capabilities and Constraints

- **No live pitch feedback.** Confirmed by the user: learners would follow their eyes rather than their ears. The screen may show that the microphone hears something, never whether it is right.
- **Mistakes are corrected on the spot.** Asked for by the user: the first missed note comes back alone until it is right, then the melody starts again from its first note, until all of it is right in one go. After three misses in a round the learner may move on. An option leaves mistakes to the review.
- **Training levels** that start at matching one note and build up the major scale.
- **Songs with the voice removed**, as in the sibling app VikingForge. The original voice can be brought back as a guide.
- **Note detection on the vocal**: the lead voice of a song becomes a melody with syllables, and the learner's own voice is measured against it.
- **Solfège systems**: movable do is the default (Do Re Mi Fa Sol La Ti). Fixed do, do-based and la-based minor, chromatic syllables, scale degree numbers, note names and other spellings of the syllables are options.
- **Song pack**: `.solpak`, a ZIP modelled on VikingForge's `.vikingloot`.
- **Octave-free**: a learner may sing in the octave that suits their voice.
- **Rights**: the repository is public. No commercial recording, melody or lyric may be committed. Learners build packs from recordings they may use.
- Instrument sounds shipped with the app carry a licence that allows it, named in the repository.

## Brand Commitments

- Name: **Solfejonator**. Song pack extension: `.solpak`.
- Sibling of VikingForge, with a lighter mood than that app (user's words: "it should have some lighter vibe").
- Voice: a patient singing teacher. Plain words, short sentences, no jargon before it is taught. A drifted note is information, not a failure.

## Evidence on Hand

- Sibling code: `../vikingforge` (pack format, stem playback, song builder) and `../vinland-ui` (UI framework).
- No testimonials, users or learning-outcome studies exist. Do not claim any.

## Product Principles

1. **Ears first.** Anything that would let the learner sing by looking is left out of the take.
2. **Review teaches.** The report says which syllable moved, in which direction, and what to practise next.
3. **Do before names.** Every exercise makes the tonic audible before it asks for a note.
4. **Small steps, open doors.** Levels suggest an order; they never lock a learner out of a song.
5. **Songs are the goal.** Levels exist to make a real melody singable.

## Accessibility & Inclusion

- Everything works from the keyboard, with visible focus.
- Syllables are always told apart by name and position, never by colour alone.
- No flashes or sudden changes of the whole screen, with or without the reduced motion option.
- Reduced motion is an option.
- Any voice range works: exercises move to the learner's range.
