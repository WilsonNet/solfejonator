---
name: Solfejonator
description: Learn to sing by ear, with notes as birds on wires.
colors:
  ground: "#e4f0d3"
  leaf: "#d4e6bd"
  seam: "#bfd6a8"
  track: "#9dba86"
  paper: "#f8fcf0"
  hedge: "#1f4033"
  hedge-soft: "#2d5545"
  muted: "#486353"
  action: "#f4c430"
  action-hi: "#ffd65a"
  here: "#0b6c98"
  brick: "#a5341a"
  sun: "#ecf5cd"
  dusk: "#daebdc"
  twig: "#6b4a2b"
  robin-do: "#e8622a"
  robin-do-wing: "#ad3f13"
  wagtail-re: "#5d7180"
  wagtail-re-wing: "#3b4b57"
  goldfinch-mi: "#f0b90b"
  goldfinch-mi-wing: "#b3830a"
  greenfinch-fa: "#6d9a1f"
  greenfinch-fa-wing: "#466810"
  kingfisher-sol: "#0b77a8"
  kingfisher-sol-wing: "#07506f"
  starling-la: "#7450a8"
  starling-la-wing: "#4d3178"
  rosefinch-ti: "#d1497c"
  rosefinch-ti-wing: "#962a53"
typography:
  phase:
    fontFamily: "Nunito Sans"
    fontSize: "44px"
    fontWeight: 900
    lineHeight: 1
    letterSpacing: "-0.025em"
  headline:
    fontFamily: "Nunito Sans"
    fontSize: "40px"
    fontWeight: 900
    lineHeight: 1.25
    letterSpacing: "-0.025em"
  title:
    fontFamily: "Nunito Sans"
    fontSize: "24px"
    fontWeight: 900
    letterSpacing: "-0.025em"
  row-title:
    fontFamily: "Nunito Sans"
    fontSize: "21px"
    fontWeight: 800
    lineHeight: 1.25
  body-lg:
    fontFamily: "Nunito Sans"
    fontSize: "18px"
    fontWeight: 500
    lineHeight: 1.375
  body:
    fontFamily: "Nunito Sans"
    fontSize: "16px"
    fontWeight: 500
    lineHeight: 1.5
  label:
    fontFamily: "Nunito Sans"
    fontSize: "16px"
    fontWeight: 700
    lineHeight: 1.5
  label-strong:
    fontFamily: "Nunito Sans"
    fontSize: "16px"
    fontWeight: 800
    lineHeight: 1.5
rounded:
  sm: "4px"
  md: "6px"
  lg: "8px"
  xl: "12px"
  2xl: "16px"
  full: "9999px"
spacing:
  "1": "4px"
  "2": "8px"
  "3": "12px"
  "4": "16px"
  "5": "20px"
  "7": "28px"
  "8": "32px"
  "11": "44px"
components:
  button-main:
    backgroundColor: "{colors.action}"
    textColor: "{colors.hedge}"
    typography: "{typography.label-strong}"
    rounded: "{rounded.lg}"
    padding: "10px 20px"
  button-main-hover:
    backgroundColor: "{colors.action-hi}"
  button-quiet:
    backgroundColor: "{colors.leaf}"
    textColor: "{colors.hedge}"
    typography: "{typography.label}"
    rounded: "{rounded.lg}"
    padding: "10px 16px"
  button-quiet-hover:
    backgroundColor: "{colors.seam}"
  field:
    backgroundColor: "{colors.paper}"
    textColor: "{colors.hedge}"
    typography: "{typography.body}"
    rounded: "{rounded.lg}"
    padding: "10px 12px"
  choice:
    backgroundColor: "{colors.leaf}"
    rounded: "{rounded.lg}"
    padding: "4px"
  choice-option:
    textColor: "{colors.hedge}"
    typography: "{typography.label}"
    rounded: "{rounded.md}"
    padding: "6px 12px"
  choice-option-selected:
    backgroundColor: "{colors.hedge}"
    textColor: "{colors.paper}"
  stepper-button:
    backgroundColor: "{colors.leaf}"
    textColor: "{colors.hedge}"
    rounded: "{rounded.md}"
    padding: "8px"
  stepper-button-hover:
    backgroundColor: "{colors.seam}"
  rail:
    backgroundColor: "{colors.hedge}"
    textColor: "{colors.paper}"
    width: "220px"
  rail-item-hover:
    backgroundColor: "{colors.hedge-soft}"
  rail-item-active:
    backgroundColor: "{colors.action}"
    textColor: "{colors.hedge}"
    rounded: "{rounded.lg}"
  list-row:
    textColor: "{colors.hedge}"
    typography: "{typography.row-title}"
    rounded: "{rounded.xl}"
    padding: "14px 16px"
  list-row-hover:
    backgroundColor: "{colors.leaf}"
  list-row-selected:
    backgroundColor: "{colors.here}"
    textColor: "{colors.paper}"
  review-row:
    textColor: "{colors.hedge}"
    padding: "8px 0"
---

# Design System: Solfejonator

## Overview

**Creative North Star: "Birds on the Wire"**

You learn to sing the way birds do, by ear. Every note is a bird on a sagging wire: a higher bird is a higher note, the wires are the scale, and the thick wire is home. The same picture carries a single note, a two-octave ladder, a phrase of a song and the review of a take, so a learner reads one drawing everywhere.

The world is a pale leaf morning with a dark hedge along one side. Surfaces are flat and quiet; the birds bring the colour. Type is one heavy, friendly sans, set large, in plain short sentences. The mood is light and patient: a drifted note is shown where it landed, next to a pale bird where it should have been, and never as an error.

It refuses the piano roll with a live pitch needle. While the learner sings, the screen says that the microphone hears something, and nothing about whether the pitch is right.

This is a native desktop app in Odin with vinland-ui. Styles are Tailwind-like class strings; there is no HTML or CSS. Tokens live in `src/theme.odin`, the chart in `src/birds.odin`, shared classes and components in `src/ui.odin` and `src/ui_songs.odin`.

**Key Characteristics:**
- Pale leaf ground, one theme, light only.
- Notes as flat birds, seven plumages, one per scale step.
- Height always means semitones.
- Goldfinch yellow for the action to take.
- One type family, weights 500 to 900.
- Flat surfaces, soft corners, two-pixel dividers.
- The whole window changes ground colour when it is the learner's turn.

## Colors

A leafy green field with dark hedge ink, one yellow, one blue, and seven bird colours that belong to the notes alone.

### Primary
- **Goldfinch Yellow** (`action`, #f4c430): the main button on a screen, and the current section in the rail. Always with hedge ink. Hover is **Bright Goldfinch** (`action-hi`, #ffd65a).
- **Hedge** (`hedge`, #1f4033): the rail, the wires and all main text. Also the filled state of the choice control, progress and toggles. **Soft Hedge** (`hedge-soft`, #2d5545) is hover on the rail.

### Secondary
- **Kingfisher Blue** (`here`, #0b6c98): the selected row in a list, a field in focus, a step at work, and the line that announces a new best.

### Tertiary
- **Turn Sun** (`sun`, #ecf5cd): a light, sunlit leaf green, the full window ground while the learner sings, in levels, songs and free singing.
- **Dusk** (`dusk`, #daebdc): the full window ground during the pause to hear the note inside.
- **Brick** (`brick`, #a5341a): a song build that failed. It is not used for sung notes.

### Plumage
Each scale step has a body colour and a darker wing colour. On the chart, a raised note wears the plumage of the step below it and a lowered note that of the step above: Li is a kind of La, Te is a kind of Ti.

- **Robin, Do** (#e8622a, wing #ad3f13)
- **Wagtail, Re** (#5d7180, wing #3b4b57)
- **Goldfinch, Mi** (#f0b90b, wing #b3830a)
- **Greenfinch, Fa** (#6d9a1f, wing #466810)
- **Kingfisher, Sol** (#0b77a8, wing #07506f)
- **Starling, La** (#7450a8, wing #4d3178)
- **Rosefinch, Ti** (#d1497c, wing #962a53)

### Neutral
- **Pale Leaf** (`ground`, #e4f0d3): the window ground.
- **Leaf** (`leaf`, #d4e6bd): quiet buttons, control trays, row hover.
- **Seam** (`seam`, #bfd6a8): dividers, field borders, empty progress, hover on leaf surfaces.
- **Track** (`track`, #9dba86): the unfilled part of toggles and sliders. In the code it is the framework's `surface-hi` token.
- **Paper** (`paper`, #f8fcf0): fields, text on hedge or blue, and the focus outline on those two.
- **Moss Ink** (`muted`, #486353): secondary text and counts.
- **Twig** (`twig`, #6b4a2b): the perch of a note outside the scale. Chart only.

### Named Rules
**The Plumage Rule.** A bird colour means one scale step, the same on every screen. Never use it for status or decoration.

**The Name and Place Rule.** Colour never identifies a note alone. In lists the dot sits beside the syllable; on the chart height tells the notes apart, with the syllable shown unless the learner has turned names off.

**The Whole Ground Rule.** A change of turn is shown by the ground of the whole window, not by a badge or a panel.

## Typography

**Display, Body and Label Font:** Nunito Sans, shipped in weights 500, 700, 800 and 900. A Noto Music subset supplies accidentals, and system fonts cover the remaining characters.

**Character:** Rounded, heavy and friendly. Hierarchy comes from weight and size within one family. Weight 400 resolves to the 500 file, so nothing on screen is thinner than 500.

### Hierarchy
- **Phase** (900, 44px, line height 1, -0.025em): what to do now during a level: "Listen", "Your turn". The song take uses 40px.
- **Headline** (900, 40px, 1.25, -0.025em): the title of a main screen. The review result uses 38px. Below `lg`, the levels title and the review result drop to 34px.
- **Title** (900, 24px, -0.025em): the level or song name at the top of a take. Panels and empty states use 30px.
- **Row title** (800, 21px, 1.25): levels, songs, the daily mix.
- **Body large** (500, 18px, 1.375): introductions under a headline. Advice and level instructions step up to 20px at 700; level instructions stay at 18px below `lg`.
- **Body** (500, 16px, 1.5): hints and explanations, usually in moss ink.
- **Label** (700, 16px; 800 for the main action): buttons, options, counts. Rail items are 18px, or 13px in the narrow rail. Review buttons drop to 15px below `lg`.
- **Chart names** (900, 13 to 30px): scale with the bird, at 0.8 of its size. The note under the name is 700, 12 to 15px. The home name is 800 and the review key 700, both 15px.

### Named Rules
**The Tabular Rule.** Numbers that change or line up (rounds, scores, times) use tabular figures.

**The Sentence Rule.** Text is sentence case in plain words. No uppercase labels and no letterspaced text.

## Layout

The window opens at 1280 by 800 and works down to 860 by 560. There is one breakpoint, `lg` at 1024px.

- **Rail:** 220px wide with icons beside names; below `lg`, 84px with icons above names. It is hidden during a take, a review and in the song room.
- **Levels:** a 490px list with the chart filling the rest. Below `lg` the list is 410px and the chart stays.
- **Review:** a 440px result column (372px below `lg`) beside the chart. The column scrolls; its buttons stay in place.
- **Take, song room and free singing:** heading at the top, chart filling the middle, one row of controls at the bottom that wraps when it runs out of width.
- **Reading width:** the song form and empty state stop at 672px; short centred messages at 576px.

Main screens use 28px side padding (24px in the levels list), 44px from `lg`, and 32px at the top. Takes use 32px sides. Controls in a row sit 12px apart; related parts sit 4 to 8px apart. List rows extend 16px past the text column, so their text lines up with the heading while the fill reaches outside.

### Named Rules
**The Wires Fill Rule.** The chart takes all space the text and controls leave. It is never framed in a card.

## Elevation & Depth

The app is flat. Depth comes from tone: paper above ground, leaf for controls, hedge for the rail. Birds are flat shapes too, with a darker wing and a pale breast.

### Shadow Vocabulary
- **Notice** (`0 10px 15px -3px rgba(0,0,0,0.1), 0 4px 6px -4px rgba(0,0,0,0.1)`): the short message that floats at the bottom of the window for six seconds. It is the only component the app gives a shadow.

The keys sheet has no shadow. It separates itself with a hedge scrim at 60% opacity.

### Named Rules
**The Flat Perch Rule.** Anything in the page is flat. Only a message floating over it casts a shadow.

## Shapes

Corners are soft and grow with the object: progress marks 4px, inner options and icon buttons 6px, buttons and fields 8px, list rows and naming columns 12px, the keys sheet 16px. Dots, toggles and progress bars are fully round.

Lines are 2px in seam: under settings, review rows and key rows, and around fields.

The recurring form is the sagging wire. Each wire is a shallow curve across the full chart width, 1.6px in hedge at 42% opacity. Home is 3.5px at full opacity. The sag is 1.8% of the chart height, at most 12px.

## Components

### Buttons
Plain, sturdy and quick to read. All share 8px corners, a 44px height and a label that never wraps.
- **Main** (`MAIN`): goldfinch yellow with hedge text at 800, padding 10px 20px. Hover is lighter; pressed returns to the base yellow.
- **Quiet** (`QUIET`): leaf with hedge text at 700, padding 10px 16px (12px sides below `lg`). Hover is seam; pressed returns to leaf.
- **Icon button:** a 24 or 28px chevron with 6px padding and 6px corners, no fill at rest, leaf on hover. Used to move between steps, rounds and phrases.
- **Disabled:** 50% opacity; icon buttons 30%.
- **Focus:** a 3px outline, 2px away, only for keyboard focus. It is hedge on light grounds (`FOCUS`) and paper on the rail and inside the blue row (`FOCUS_DARK`).

### Choice
One option out of a few, as a leaf tray with 4px padding and 8px corners. Options have 6px corners. The selected one is hedge with paper text; the others turn seam on hover. Trays wrap when options are many.

### Stepper
A moss label, a minus button, the value in tabular 800, and a plus button. The buttons are leaf squares of 36px with 6px corners. The value keeps a 64px minimum width so the plus button stays put.

### Toggle and slider
Framework controls coloured by the theme: hedge when on or filled, track when off, white thumb. The toggle is 44 by 24px and moves in 150ms. `switch_box` sets its label beside it at 16px, 700, and the label can be pressed too. Keyboard focus is the framework's 2px hedge ring.

### Inputs
A paper field with a 2px seam border, 8px corners and moss placeholder text. In focus the border turns kingfisher blue. The label sits above at 18px, 800; the hint sits below in moss ink.

### Navigation
The hedge rail holds four sections and, at the bottom, Keys. Items have a 20px icon and an 8px corner. The current section is yellow with hedge text at 800; the others are paper at 700 with a soft hedge hover.

### List rows
Levels and songs are open rows on the ground, not cards. The selected row fills kingfisher blue with paper text and reveals its yellow button, "Start", "Again" or "Open". Other rows show time in moss ink and turn leaf on hover. A check marks a passed level. Double-click opens a row.

### Step progress
Ten small columns, 14 by 24px, fill with hedge from the bottom as levels are passed. The current step has a 2px hedge ring. Each one can be pressed.

### Naming a heard note
The bird chart itself is the answer sheet. It shows the level's notes as a ladder, and each bird's full-height column can be pressed; on hover the column lightens (white at 35%, 12px corners). Below it, `queue` seats the answers as 24px birds side by side on one straight wire, so nothing gives the height away. A place still to fill is a seam-coloured silhouette over a question mark.

### Bird chart (signature)
One component, `chart`, draws every pitch picture.
- **Height:** always semitones, fitted to the range in use, with at least seven semitones shown.
- **Wires:** the notes of the scale. The thick one is home: Do in major, La or Do in minor by the learner's setting.
- **Size:** continuous, from 7 to 42px, set by the narrowest note's share of the width and by the height per semitone. A ladder of single notes may use more of each share than a phrase does.
- **Detail:** below 13px a bird loses its wing, breast and eye and keeps its silhouette. The wing is a single drop shape, round at the shoulder.
- **Outside the scale:** the bird stands on a short twig between wires.
- **Octaves:** same colour, with a dot under the name for the octave below and over it for the octave above.
- **Names:** under the bird, or in front of it when a ladder is crowded, on a patch of the ground colour so wires do not cross the letters. In a review the name moves above the bird when the place it missed is right below.
- **Sounding:** the bird stretches up and opens its beak while the app plays its note.
- **Long melodies:** the screen shows one phrase or page at a time.

### Review
The result comes first as a headline, with the level or song name under it, then the advice, then a row for each note: dot, syllable, count in tune, and what happened in plain words, such as "steady", "a touch low" or "twice as Ti". The review never shows cents. Rows run from high to low, like the chart. On the chart, a full bird stands where the voice landed, a pale bird (30% plumage mixed into the ground) stands where the note belongs, and a 3px line in the wing colour at 55% shows the voice itself. A sung note within 25 cents has no pale bird. A key under the chart names the drawings: "where it belongs", "where you sang", "your voice"; a naming exercise says "your answer" and has no voice line.

### Take
The hint sits in the middle of the screen, under the birds, and never moves during a level: the phase word, and one sentence below it. Birds are above it, buttons below it. The only reaction while the learner sings is that sentence, which changes once from "Waiting for your voice" to "The microphone hears you" and then stays. After a missed note it says what comes back, such as "Fa was too high. Only this note now."

**Nothing jumps.** A level changes phase every few seconds, so every change is a slow one. The ground morphs over about a second between colours close in brightness. Hint texts cross over. Birds that stay glide to their new place; the others fade. Buttons keep their place and turn pale when they have no use. "Keep things still" in Options also keeps the ground one colour and stops the gliding.

## Do's and Don'ts

### Do:
- **Do** use the shared `chart` for anything that shows pitch, and keep height equal to semitones.
- **Do** put the syllable beside every plumage dot.
- **Do** pass the current ground to the chart (`sun` or `dusk`) so name patches and pale birds match it.
- **Do** give the next step the yellow button (#f4c430) and its alternatives the leaf button (#d4e6bd).
- **Do** use the hedge focus outline on light grounds and the paper one on hedge or blue.
- **Do** turn the page by phrase when a melody is long.
- **Do** keep 16px as the smallest interface text. The exceptions are the narrow rail (13px), review buttons below `lg` (15px) and lettering drawn in the chart and its key (12 to 15px).

### Don't:
- **Don't** show whether the pitch is right while the learner sings: no needle, trace, colour change or score until the take ends.
- **Don't** use brick (#a5341a) or any warning colour for a sung note. The review says in words which way it went.
- **Don't** use plumage colours for buttons, status or decoration.
- **Don't** put the chart, list rows or settings inside cards.
- **Don't** add shadows to anything in the page.
- **Don't** add a second type family or a weight below 500.
- **Don't** put muted text on the kingfisher row; use paper (#f8fcf0).
