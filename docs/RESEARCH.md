# Solfejonator and the research on ear training

What studies say, what the app does, and where the two part. Collected in December 2026 through web
search. It is a reading for design, not a systematic review, and several papers were read as
abstracts or summaries only.

## In short

| Topic | Evidence | The app | Fit |
|---|---|---|---|
| Live pitch display while singing | Two recent studies favour it | None by default or as an option; a review afterwards | **Against** |
| Knowledge of results | Learners without any do poorly | After each take the missed note is named, with its direction; then a review with every note, the voice drawn, playback of both | With |
| 50 cents as "in tune" | Common criterion in studies | Same | With |
| Voice-like model sound | Easier to copy than pure tones | Offered, but the piano is the default | Partly |
| Inner hearing before singing | Vivid imagery goes with accurate singing | A silent phase in every sung round | With, on correlational evidence |
| Syllables over lyrics | More accurate | Names by default, words optional | With |
| Movable or fixed do | Few studies, mixed | Movable by default, fixed as an option | Open |
| Mixed and spaced practice | Good in other fields, some in music | Daily mix; "come back in a few days" | Partly: there is no schedule |
| Hand signs | Mostly no significant effect | Left out | With |
| Order of notes | No comparison found | Tradition | Unknown |
| Ear-training apps as such | No systematic review found | – | Unknown |

## Where we go against the evidence: no live feedback

The app shows nothing about your pitch while you sing. The reasoning is that a learner who watches a
line steers by the line and stops listening. That is a design decision, and the best direct evidence
points the other way:

- [Berglin, Pfordresher and Demorest (2022)](https://journals.sagepub.com/doi/10.1177/03057356211026730)
  compared kinds of training for singing accuracy. Only the group with real-time visual feedback
  improved significantly, most clearly on four-note melodies.
- [Blanco and colleagues (2021)](https://pmc.ncbi.nlm.nih.gov/articles/PMC8297736) trained people on
  single tones. Only the group with visual feedback kept its gains, judged at 50 cents.

There is something on the other side, and it is weaker:

- Welch (1989) found that a live display without knowledge of results did not help.
- Paney and Tharp (2019) found no difference after ten weeks.
- In motor learning at large, a 2007 meta-analysis found that less frequent feedback helps late
  retention. A 2022 meta-analysis found no significant effect.

None of these tests what the app does, which is feedback after each take and practice of the missed
note. So the honest
position is: **for learning to hit a pitch, a live display probably helps, at least at first.**
Whether it helps the inner ear, which is the purpose here, has not been tested as far as we found.
If the app gets a live display, it should be an option for step 1, *Your voice*, where the evidence
is.

## Where we follow it

**What counts as in tune.** Studies commonly use [50 cents, half a semitone](https://pmc.ncbi.nlm.nih.gov/articles/PMC3140645),
and the app does too. Between 50 and 80 cents is reported as near. Octaves are ignored: a bass and a
soprano sing the same level. The review separates a wrong note from a low one, and says so when
everything sat equally low, because then the intervals were right.

**Most people can.** Estimates of poor-pitch singing lie around 10–15 %. The same review reports
that slower tempo helps and longer sequences hurt. Levels grow from one note to seven, and there is
a tempo setting.

**A comfortable range.** Untrained singers have [about 18.5 semitones](https://pmc.ncbi.nlm.nih.gov/articles/PMC3799299)
in reach. The first level finds an easy note and later levels centre on it, as training protocols
in the literature do. The app does not measure the whole range.

**Voices copy voices.** People imitate [voice-like sounds more accurately than pure tones](https://pmc.ncbi.nlm.nih.gov/articles/PMC3140645).
"Soft voice" in Options exists for this. The default is still a piano, since it is what learners
expect. That is taste, not evidence. The app's voice is synthesized, and no study has tested it.

**Imagine first.** People with more vivid auditory imagery
[sing more accurately](https://www.acsu.buffalo.edu/~pqp/pdfs/Pfordresher&Halpern_2013_PBR.pdf).
That is a correlation. It does not show that a pause for imagining trains anything; it makes it a
reasonable bet.

**Correct, then repeat the whole.** A missed note is practised alone and then put back into its
melody, until all of it is right once. This is a common way to practise and a design choice by the
app's author; we have not looked for studies that compare it with going on and reviewing later. Its
known risk is frustration, so a learner can move on after three misses. One right repetition is also
not proof of learning, which is why notes missed on the first try come up more often afterwards.

**Names, not words.** Melodies are sung [more accurately on syllables than on lyrics](https://pmc.ncbi.nlm.nih.gov/articles/PMC3799299).
Songs open in names.

## Where the evidence is thin

**Movable or fixed do.** Movable do ties a name to a function, which suits songs in any key and
adult beginners. It is this app's default for that reason. The studies are few and do not settle it.
One dissertation, [Hung (2012)](https://repository.usfca.edu/diss/38), favoured fixed do among
university music majors, many of whom start young. Numbers, letters, Latin names, and La- or
Do-based minor are all in Options.

**Mixing and spacing.** Mixed practice has [helped music students](https://pmc.ncbi.nlm.nih.gov/articles/PMC4989027),
and spacing [matters for remembering songs](https://link.springer.com/article/10.1186/s41235-021-00345-7).
The daily mix draws on everything met, weak notes first. It does not plan reviews by date, which a
good spaced system would.

**The order of notes.** See [CURRICULUM.md](CURRICULUM.md). It rests on teaching traditions.

## What the app cannot claim

- Nobody has tested whether Solfejonator teaches anything. There are no users and no trial.
- Pitch detection is tested on synthesized voices with vibrato, scoops and errors. It was also
  compared with a neural tracker on 45 seconds of seven separated rock vocals. On the two clearest it
  agreed within 50 cents 93 to 94 % of the time; on rough or layered voices much less. It has not been
  checked on recorded beginners.
- A computer hears pitch. It does not hear tone, breath, tension or taste. A teacher or a choir does.
- Transcribed songs contain mistakes. Harmonies, duets, rap and heavy ornament confuse the
  transcription, and the detected key can be wrong, which is why it can be corrected by ear.

## What would bring it closer

1. An optional live display for single notes, compared with the review alone.
2. Review dates per note and step.
3. A test at the start and after some weeks, on tunes never practised.
4. Checks of the pitch tracker on recorded beginners.
