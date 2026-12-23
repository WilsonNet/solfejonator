package solfejonator

// ---------------------------------------------------------------------------
// Names for notes: movable do, fixed do, both ways of singing minor, chromatic syllables,
// numbers and letters.
// ---------------------------------------------------------------------------

Do_Mode :: enum u8 {
	Movable, // Do is home, in every key
	Fixed,   // Do is always C
}

Minor_Mode :: enum u8 {
	La_Based, // minor starts on La: the half steps stay between Mi-Fa and Ti-Do
	Do_Based, // minor starts on Do: Do Re Me Fa Sol Le Te
}

Spelling :: enum u8 {
	Ti,      // Do Re Mi Fa Sol La Ti
	So_Ti,   // Do Re Mi Fa So La Ti
	Romance, // Dó Ré Mi Fá Sol Lá Si
	Numbers, // 1 2 3 4 5 6 7
	Letters, // C D E F G A B
}

Naming :: struct {
	do_mode:  Do_Mode,
	minor:    Minor_Mode,
	spelling: Spelling,
}

Key :: struct {
	tonic: int, // pitch class of home, 0 = C
	minor: bool,
}

DIATONIC := [7]int{0, 2, 4, 5, 7, 9, 11}

@(private = "file")
RAISED := [12]string{"Do", "Di", "Re", "Ri", "Mi", "Fa", "Fi", "Sol", "Si", "La", "Li", "Ti"}
@(private = "file")
LOWERED := [12]string{"Do", "Ra", "Re", "Me", "Mi", "Fa", "Se", "Sol", "Le", "La", "Te", "Ti"}
// Without a direction to go by: the names met most often
@(private = "file")
USUAL := [12]string{"Do", "Di", "Re", "Me", "Mi", "Fa", "Fi", "Sol", "Si", "La", "Te", "Ti"}
@(private = "file")
USUAL_DO_MINOR := [12]string{"Do", "Ra", "Re", "Me", "Mi", "Fa", "Fi", "Sol", "Le", "La", "Te", "Ti"}

@(private = "file")
ROMANCE_SHARP := [12]string{"Dó", "Dó♯", "Ré", "Ré♯", "Mi", "Fá", "Fá♯", "Sol", "Sol♯", "Lá", "Lá♯", "Si"}
@(private = "file")
ROMANCE_FLAT := [12]string{"Dó", "Ré♭", "Ré", "Mi♭", "Mi", "Fá", "Sol♭", "Sol", "Lá♭", "Lá", "Si♭", "Si"}
@(private = "file")
NUMBER_SHARP := [12]string{"1", "♯1", "2", "♯2", "3", "4", "♯4", "5", "♯5", "6", "♯6", "7"}
@(private = "file")
NUMBER_FLAT := [12]string{"1", "♭2", "2", "♭3", "3", "4", "♭5", "5", "♭6", "6", "♭7", "7"}

LETTER_SHARP := [12]string{"C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"}
LETTER_FLAT := [12]string{"C", "D♭", "D", "E♭", "E", "F", "G♭", "G", "A♭", "A", "B♭", "B"}

// White-key letter a spelled note belongs to, as an index into DIATONIC
@(private = "file")
STEP_SHARP := [12]int{0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6}
@(private = "file")
STEP_FLAT := [12]int{0, 1, 1, 2, 2, 3, 4, 4, 5, 5, 6, 6}

mod12 :: proc "contextless" (n: int) -> int {
	return ((n % 12) + 12) % 12
}

key_uses_flats :: proc "contextless" (key: Key) -> bool {
	switch key.minor ? mod12(key.tonic + 3) : mod12(key.tonic) {
	case 1, 3, 5, 8, 10:
		return true
	}
	return false
}

// The pitch class that is called Do
do_pitch_class :: proc "contextless" (key: Key, n: Naming) -> int {
	if n.do_mode == .Fixed {
		return 0
	}
	return key.minor && n.minor == .La_Based ? mod12(key.tonic + 3) : mod12(key.tonic)
}

// Name of a note. `going` is the direction of the melody after it: chromatic notes on the way up
// are raised (Fi), on the way down lowered (Te). 0 = unknown.
note_name :: proc(midi: int, key: Key, n: Naming, going := 0) -> string {
	pc := mod12(midi)
	flats := key_uses_flats(key)
	if n.spelling == .Letters {
		return flats ? LETTER_FLAT[pc] : LETTER_SHARP[pc]
	}
	if n.do_mode == .Fixed {
		// Fixed do sings the written note and leaves the accidental to the ear: F sharp is Fa
		step := flats ? STEP_FLAT[pc] : STEP_SHARP[pc]
		return degree_name(DIATONIC[step], n.spelling)
	}
	return degree_name(mod12(pc - do_pitch_class(key, n)), n.spelling, going, key.minor && n.minor == .Do_Based)
}

// Name of a distance above Do, 0..11
degree_name :: proc(semis: int, sp: Spelling, going := 0, do_minor := false) -> string {
	d := mod12(semis)
	switch sp {
	case .Romance:
		return going < 0 || d == 10 || d == 3 && going == 0 || do_minor && going == 0 ? ROMANCE_FLAT[d] : ROMANCE_SHARP[d]
	case .Numbers:
		return going < 0 || d == 10 || d == 3 && going == 0 || do_minor && going == 0 ? NUMBER_FLAT[d] : NUMBER_SHARP[d]
	case .Letters:
		return LETTER_SHARP[d]
	case .Ti, .So_Ti:
		name := going > 0 ? RAISED[d] : going < 0 ? LOWERED[d] : do_minor ? USUAL_DO_MINOR[d] : USUAL[d]
		if sp == .So_Ti && d == 7 {
			return "So"
		}
		return name
	}
	return ""
}

// Which of the seven scale steps a distance above Do belongs to: gives every syllable its colour
degree_step :: proc "contextless" (semis: int) -> int {
	return STEP_SHARP[mod12(semis)]
}

is_diatonic :: proc "contextless" (semis: int) -> bool {
	d := mod12(semis)
	for x in DIATONIC {
		if x == d {
			return true
		}
	}
	return false
}
