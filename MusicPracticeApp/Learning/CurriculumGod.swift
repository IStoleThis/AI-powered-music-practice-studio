import Foundation

/// Levels 21 to 25: shred, shape-shifting time, two-handed counterpoint and virtuoso pieces.
/// Riffs and exercises are original; the pieces with a composer are in the public domain.
extension Curriculum {
    // MARK: - Level 21

    static let level21 = LessonUnit(level: 21, title: "Shred",
                                     summary: "More notes per second than you can count.", lessons: [
        Lesson(id: "21-1", title: "Three per string",
               summary: "A major scale across the whole neck, six notes on every click.",
               kind: .technique,
               steps: ["Three notes on every string, always index, middle or ring, little finger.",
                       "Pick strictly alternate: because of the odd number, every new string starts with the other stroke.",
                       "Accent the first of each six and let your hands run on their own in between."],
               tip: "Learn it at half speed until it is boring. Boring is the feeling of being ready.",
               tempo: 84,
               tab: """
               2/4 6:3/1s6 6:5/2s6 6:7/4s6 5:3/1s6 5:5/2s6 5:7/4s6 4:4/1s6 4:5/2s6 4:7/4s6 3:4/1s6 3:5/2s6
               3:7/4s6 |
               2:5/1s6 2:7/3s6 2:8/4s6 1:5/1s6 1:7/3s6 1:8/4s6 1:8/4s6 1:7/3s6 1:5/1s6 2:8/4s6 2:7/3s6 2:5/1s6 |
               3:7/4s6 3:5/2s6 3:4/1s6 4:7/4s6 4:5/2s6 4:4/1s6 5:7/4s6 5:5/2s6 5:3/1s6 6:7/4s6 6:5/2s6 6:3/1s6 |
               6:3/1h
               """, position: 3, repeats: 4, key: .gMajor),
        Lesson(id: "21-2", title: "Legato waterfall",
               summary: "Pick once per string and let the notes pour down the neck.",
               kind: .technique,
               steps: ["Only the first note on each string is picked: everything else is pull-offs and hammer-ons.",
                       "Each string goes high, middle, low, middle, low before you drop to the next.",
                       "Bars 3 and 4 climb back up, and end on a bend."],
               tip: "If the notes fade, your fingers are lifting instead of pulling. Every pull-off is a tiny pluck.",
               tempo: 88,
               tab: """
               2/4 1:15/4s6 h1:14/3s6 h1:12/1s6 h1:14/3s6 h1:12/1s6 2:15/4s6 h2:13/2s6 h2:12/1s6 h2:13/2s6
               h2:12/1s6 3:14/4s6 h3:12/2s6 |
               h3:11/1s6 h3:12/2s6 h3:11/1s6 4:14/4s6 h4:12/3s6 h4:10/1s6 h4:12/3s6 h4:10/1s6 5:14/4s6 h5:12/3s6
               h5:10/1s6 6:14/4s6 |
               h6:12/3s6 h6:10/1s6 h6:12/3s6 h6:14/4s6 5:10/1s6 h5:12/3s6 h5:14/4s6 4:10/1s6 h4:12/3s6 h4:14/4s6
               3:11/1s6 h3:12/2s6 | h3:14/4s6 2:12/1s6 h2:13/2s6 h2:15/4s6 1:12/1s6 h1:14/3s6 b1:15/4
               """, position: 12, repeats: 3, key: .eMinor),
        Lesson(id: "21-3", title: "Machine gun",
               summary: "One string, one melody, four strokes on every note.",
               kind: .riff,
               steps: ["Every melody note is picked four times: down, up, down, up.",
                       "The motion is tiny and comes from the wrist. Your forearm should stay soft.",
                       "Change the fret exactly on the click, together with a down-stroke."],
               tip: "Use only the last two millimeters of the pick.",
               tempo: 136,
               tab: """
               @9 1:12/4s 1:12/4s 1:12/4s 1:12/4s 1:11/3s 1:11/3s 1:11/3s 1:11/3s 1:12/4s 1:12/4s 1:12/4s
               1:12/4s 1:10/2s 1:10/2s 1:10/2s 1:10/2s |
               @7 1:8/2s 1:8/2s 1:8/2s 1:8/2s 1:7/1s 1:7/1s 1:7/1s 1:7/1s 1:8/2s 1:8/2s 1:8/2s 1:8/2s 1:10/4s
               1:10/4s 1:10/4s 1:10/4s |
               @5 1:7/3s 1:7/3s 1:7/3s 1:7/3s 1:5/1s 1:5/1s 1:5/1s 1:5/1s @3 1:3/1s 1:3/1s 1:3/1s 1:3/1s 1:5/3s
               1:5/3s 1:5/3s 1:5/3s | @2 1:3/2s 1:3/2s 1:3/2s 1:3/2s 1:2/1s 1:2/1s 1:2/1s 1:2/1s v1:0h
               """, position: 9, repeats: 3, key: .eMinor),
        Lesson(id: "21-4", title: "Fury in A minor",
               summary: "Violins of the 18th century, strings of steel.",
               kind: .riff,
               steps: ["The scale is A harmonic minor: the G sharp gives it that classical bite.",
                       "Bar 1 rolls all the way down and back up like a wheel.",
                       "Bar 2 keeps returning to E on string 2 while the melody moves on string 1."],
               tip: "Practice in bursts: four notes at full speed, stop, breathe, four more.",
               tempo: 116,
               tab: """
               1:8/4s 1:7/3s 1:5/2s 1:4/1s 2:6/3s 2:5/2s 3:7/4s 3:5/2s 3:4/1s 3:5/2s 3:7/4s 2:5/2s 2:6/3s 1:4/1s
               1:5/2s 1:7/3s |
               1:8/4s 2:5/1s 1:7/3s 2:5/1s 1:5/1s 2:5/1s 1:4/1s 2:5/2s 1:5/2s 2:5/2s 1:7/3s 2:5/2s 1:8/4s 2:5/2s
               1:7/3s 2:5/2s |
               1:8/4s 1:7/3s 1:5/2s 1:4/1s 2:6/3s 2:5/2s 3:7/4s 3:5/2s 3:4/1s 3:5/2s 3:7/4s 2:5/2s 2:6/3s 1:4/1s
               1:5/2s 1:7/3s |
               1:8/4s 1:7/3s 1:5/2s 1:4/1s 2:6/3s 2:5/2s 3:7/4s 3:5/2s 3:4/1s 4:7/4s 4:6/3s 3:4/1s v4:7/3
               """, position: 4, repeats: 3, key: .aMinor),
    ])

    // MARK: - Level 22

    static let level22 = LessonUnit(level: 22, title: "Shape-shifting time",
                                     summary: "Eleven, thirteen and fifteen: bars that change size while you play.", lessons: [
        Lesson(id: "22-1", title: "Eleven",
               summary: "Three waltz steps and a stumble: 3+3+3+2.",
               kind: .riff,
               steps: ["Count \"ONE two three ONE two three ONE two three ONE two\".",
                       "The orange notes are your handrail: hit all four of them.",
                       "The next bar always comes one eighth earlier than your body wants."],
               tip: "Dance it: three slow steps and one short one.",
               tempo: 126,
               tab: """
               11/8=3+3+3+2 a6:0e 5:2/1e 4:2/2e a6:0e 5:3/2e 4:2/1e a6:0e 5:2/1e 4:0e a6:3/3e 5:0e |
               a6:0e 5:2/1e 4:2/2e a6:0e 5:3/2e 4:2/1e a5:0e 4:2/2e 3:0e a5:2/1e 5:0e |
               a6:0e 5:2/1e 4:2/2e a6:0e 5:3/2e 4:2/1e a6:0e 5:2/1e 4:0e a6:3/3e 5:0e |
               a{C5}q. a{D5}q. a{G5}q. a{A5}
               """, key: .eMinor),
        Lesson(id: "22-2", title: "Thirteen sixteenths",
               summary: "A bar of 4/4 with three sixteenths missing.",
               kind: .riff,
               steps: ["Two groups of four, a group of three, a group of two.",
                       "The clicks fall only on the groups: long, long, shorter, short.",
                       "Loop bar 1 until the limp turns into a groove."],
               tip: "Say \"mis-sis-sip-pi, mis-sis-sip-pi, tri-po-let, tock-tick\".",
               tempo: 92,
               tab: """
               13/16=4+4+3+2 a6:0s 6:0s 5:2s 6:0s a5:0s 6:0s 5:2s 6:0s a{G5}s m6:0s m6:0s a5:2s h5:0s |
               a6:0s 6:0s 5:2s 6:0s a5:3s h5:2s h5:0s 6:3s a{A5}s m6:0s m6:0s a6:3s h6:0s |
               a6:0s 6:0s 5:2s 6:0s a5:0s 6:0s 5:2s 6:0s a{G5}s m6:0s m6:0s a5:2s h5:0s |
               a{E5} a{G5} a{A5}e. a{D5}e
               """, key: .eMinor),
        Lesson(id: "22-3", title: "Fifteen",
               summary: "An endless circle with one tooth missing: it never quite closes.",
               kind: .riff,
               steps: ["Up five strings and back down, over and over, in sixteenths.",
                       "The bar ends one sixteenth before the circle is complete.",
                       "So every bar starts a hair too soon. Let it fall forward."],
               tip: "Relax into the bass notes: they are the only thing to hold on to.",
               tempo: 88,
               tab: """
               15/16=4+4+4+3 l5:0s l4:6/2s l3:6/3s l2:5/1s l1:0s l2:5/1s l3:6/3s l4:6/2s l5:0s l4:6/2s l3:6/3s
               l2:5/1s l1:0s l2:5/1s l3:6/3s |
               l5:5/2s l4:4/1s l3:6/4s l2:5/3s l1:0s l2:5/3s l3:6/4s l4:4/1s l5:5/2s l4:4/1s l3:6/4s l2:5/3s
               l1:0s l2:5/3s l3:6/4s |
               l6:2/1s l4:2/2s l3:2/3s l2:0s l1:0s l2:0s l3:2/3s l4:2/2s l6:2/1s l4:2/2s l3:2/3s l2:0s l1:0s
               l2:0s l3:2/3s |
               l6:0s l5:2/1s l4:4/3s l2:0s l1:0s l2:0s l4:4/3s l5:2/1s l6:0s l5:2/1s l4:4/3s l2:0s
               [n3:12 n2:12 n1:12]e.
               """, position: 5, key: .aMajor),
        Lesson(id: "22-4", title: "Shape-shifter",
               summary: "A new time signature in every single bar.",
               kind: .riff,
               steps: ["7/16, 5/8, 11/16, 4/4, 7/16, 9/16, 13/16, 3/4. Yes, really.",
                       "The sixteenth note never changes speed. That's your only friend here.",
                       "Learn the bars as shapes, not as numbers: short, medium, long, plain."],
               tip: "Play it with two bars on repeat and add one bar a day.",
               tempo: 96,
               tab: """
               7/16 a6:0s 6:0s a5:2s 6:0s a5:3s h5:2s h5:0s | 5/8 a6:0s 6:0s 5:2s 6:0s a5:0s 6:0s a{G5}e a{A5}e |
               11/16 a6:0s 6:0s 5:2s a6:0s 6:0s 5:3s a6:0s 6:0s 5:2s a5:0s 6:3s |
               4/4 a{E5}e m6:0s m6:0s a{G5}e m6:0s m6:0s a{A5}e m6:0s m6:0s a{D5}e a{A5}e |
               7/16 a6:0s 6:0s a5:2s 6:0s a5:3s h5:2s h5:0s |
               9/16 a6:0s 6:0s a5:2s 6:0s a5:0s 6:0s a5:3s h5:2s h5:0s |
               13/16 a6:0s 6:0s 5:2s 6:0s a6:0s 6:0s 5:3s 6:0s a5:2s 5:0s 6:3s a6:0s 6:0s | 3/4 a{G5} a{A5} a{E5}
               """, key: .eMinor),
        Lesson(id: "22-5", title: "Clockwork illusions",
               summary: "The tempo seems to change in every bar. The click proves it doesn't.",
               kind: .riff,
               steps: ["Bar 1 is normal. In bar 2 the accents come every three notes: it sounds faster.",
                       "Bar 3 has triplets grouped in fours: it sounds slower. Bar 4: six even hits over four clicks.",
                       "Bar 5 is quintuplets, bar 6 dotted notes. The click never moves."],
               tip: "Record yourself with the click. If the click sounds wrong, you did it right.",
               tempo: 88,
               tab: """
               a6:0s m6:0s m6:0s m6:0s a5:2s m6:0s m6:0s m6:0s a6:0s m6:0s m6:0s m6:0s a5:2s m6:0s m6:0s m6:0s |
               a6:0s m6:0s m6:0s a5:2s m6:0s m6:0s a6:0s m6:0s m6:0s a5:2s m6:0s m6:0s a6:0s m6:0s m6:0s a5:2s |
               a6:0e3 m6:0e3 m6:0e3 m6:0e3 a5:2e3 m6:0e3 m6:0e3 m6:0e3 a6:0e3 m6:0e3 m6:0e3 m6:0e3 |
               a6:0q3 a5:2q3 a6:0q3 a5:2q3 a6:0q3 a5:2q3 |
               a6:0s5 m6:0s5 m6:0s5 m6:0s5 m6:0s5 a5:2s5 m6:0s5 m6:0s5 m6:0s5 m6:0s5 a{G5}h |
               a{A5}e. a{A5}e. a{G5}e. a{G5}e. a{E5}
               """, key: .eMinor),
    ])

    // MARK: - Level 23

    static let level23 = LessonUnit(level: 23, title: "Two hands, two voices",
                                     summary: "Both hands on the neck: play bass and melody like a piano.", lessons: [
        Lesson(id: "23-1", title: "Left hand alone",
               summary: "The whole pentatonic box without your picking hand.",
               kind: .technique,
               steps: ["Put your picking hand in your pocket. Really.",
                       "Hammer each new string from nowhere: a quick, hard drop of the fingertip.",
                       "Then hammer or pull off as you know it. No note may be weaker than the rest."],
               tip: "Unplug, or play very quietly, and make the hammers loud. That trains the right muscles.",
               tempo: 84,
               tab: """
               k6:5/1e h6:8/4e k5:5/1e h5:7/3e k4:5/1e h4:7/3e k3:5/1e h3:7/3e |
               k2:5/1e h2:8/4e k1:5/1e h1:8/4e h1:5/1e k2:8/4e h2:5/1e k3:7/3e |
               h3:5/1e k4:7/3e h4:5/1e k5:7/3e h5:5/1e k6:8/4e h6:5/1 |
               k6:5/1s h6:8/4s k5:5/1s h5:7/3s k4:5/1s h4:7/3s k3:5/1s h3:7/3s k2:5/1s h2:8/4s k1:5/1s h1:8/4s
               v1:5/1
               """, position: 5, key: .aMinor),
        Lesson(id: "23-2", title: "Four chords, two hands",
               summary: "Bass in the left hand, chords in the right.",
               kind: .technique,
               steps: ["The left hand hammers a root and its octave (or fifth) on the thick strings.",
                       "The right hand taps three notes on the thin ones: ring, middle and index finger.",
                       "The pattern is 3+3+2: bass, tap, tap, bass, tap, tap, bass, tap."],
               tip: "Practice each hand alone first, then let them meet.",
               tempo: 80,
               tab: """
               k5:7/1s t3:12s t2:12s k4:9/3s t1:12s t2:12s k5:7/1s t3:12s k5:7/1s t3:12s t2:12s k4:9/3s t1:12s
               t2:12s k5:7/1s t3:12s |
               k5:3/1s t3:12s t2:13s k4:5/3s t1:12s t2:13s k5:3/1s t3:12s k5:3/1s t3:12s t2:13s k4:5/3s t1:12s
               t2:13s k5:3/1s t3:12s |
               k6:3/1s t3:12s t2:12s k5:5/3s t1:10s t2:12s k6:3/1s t3:12s k6:3/1s t3:12s t2:12s k5:5/3s t1:10s
               t2:12s k6:3/1s t3:12s |
               k5:5/1s t3:11s t2:10s k4:7/3s t1:10s t2:10s k5:5/1s t3:11s k5:5/1s t3:11s t2:10s k4:7/3s t1:10s
               t2:10s k5:5/1s t3:11s
               """, position: 5, key: .eMinor),
        Lesson(id: "23-3", title: "Minuet for two hands",
               summary: "The minuet from level 9 again, this time with both of its voices.",
               kind: .song,
               steps: ["The right hand taps the melody you know, on strings 1, 2 and 3.",
                       "The left hand hammers the bass line on strings 6 and 5 and holds each note.",
                       "Learn the bass alone: G A, B, C, B, A, G, then D B G and D."],
               tip: "Think of two people playing. Each hand has its own story.",
               tempo: 84,
               tab: """
               3/4 [lk6:3/1 t1:10] t2:8e t2:10e [lk6:5/3 t2:12]e t2:13e | [lk6:7/4 t1:10] t2:8 t2:8 |
               [lk6:8/4 t1:12] t2:13e t1:10e t1:12e t1:14e | [lk6:7/4 t1:15] t2:8 t2:8 |
               [lk6:5/2 t2:13] t1:10e t2:13e t2:12e t2:10e | [lk6:3/1 t2:12] t2:13e t2:12e t2:10e t2:8e |
               [lk5:5/2 t3:11] [lk6:7/4 t2:8]e t2:10e [lk6:3/1 t2:12]e t2:8e | [lk5:5/2 t2:10]h.
               """, position: 3, key: .gMajor, credit: "Christian Petzold, about 1725"),
        Lesson(id: "23-4", title: "Eight-finger cascade",
               summary: "Two fingers of each hand on every string: a waterfall of notes.",
               kind: .riff,
               steps: ["Right hand: ring and index finger tap the two high notes.",
                       "Left hand: little and index finger catch the two low ones.",
                       "Down four strings, then up again with hammers from nowhere."],
               tip: "Set your right hand like a pianist's: curved fingers, falling from above.",
               tempo: 80,
               tab: """
               t1:15s t1:12s h1:8/4s h1:5/1s t2:17s t2:13s h2:8/4s h2:5/1s t3:14s t3:12s h3:9/4s h3:5/1s t4:14s
               t4:10s h4:7/3s h4:5/1s |
               k4:5/1s h4:7/3s t4:10s t4:14s k3:5/1s h3:9/4s t3:12s t3:14s k2:5/1s h2:8/4s t2:13s t2:17s k1:5/1s
               h1:8/4s t1:12s t1:15s |
               t1:13s t1:12s h1:8/4s h1:5/1s t2:13s t2:10s h2:6/2s h2:5/1s t3:14s t3:10s h3:9/4s h3:5/1s t4:15s
               t4:14s h4:10/4s h4:7/1s |
               k4:7/1s h4:10/4s t4:14s t4:15s k3:5/1s h3:9/4s t3:10s t3:14s k2:5/1s h2:8/4s t2:12s t2:15s v1:12/4
               """, position: 5, key: .aMinor),
    ])

    // MARK: - Level 24

    static let level24 = LessonUnit(level: 24, title: "Virtuoso",
                                     summary: "Pieces that made audiences whisper about deals with the devil.", lessons: [
        Lesson(id: "24-1", title: "Turkish March",
               summary: "Mozart's finger-twister, one string short of a piano.",
               kind: .song,
               steps: ["The little turns of four sixteenths are the whole piece: get them even.",
                       "Start each turn with a down-stroke.",
                       "Bar 4 is two turns in a row, high up: that's where most people crash."],
               tip: "Tap your foot in slow half notes, not in quarters. It calms the hands down.",
               tempo: 112,
               tab: """
               2/4 -q 3:4/4s 3:2/2s 3:1/1s 3:2/2s | 2:1/1e -e 2:3/3s 2:1/1s 2:0s 2:1/1s |
               1:0e -e 1:1/1s 1:0s 2:4/4s 1:0s | @4 1:7/4s 1:5/2s 1:4/1s 1:5/2s 1:7/4s 1:5/2s 1:4/1s 1:5/2s |
               1:8/4 1:5/1e 1:8/4e | @3 1:7/4e 1:5/3e 1:3/1e 1:5/3e | 1:7/4e 1:5/3e 1:3/1e 1:5/3e |
               1:7/4e 1:5/3e 1:3/1e @2 1:2/1e | 1:0h
               """, repeats: 3, key: .aMinor, credit: "Wolfgang Amadeus Mozart, 1783"),
        Lesson(id: "24-2", title: "Caprice No. 24",
               summary: "Paganini's most famous theme, and two variations to break your fingers on.",
               kind: .song,
               steps: ["Bars 1 to 4: the theme. Bar 2 drops a whole octave after the first note.",
                       "Bars 5 to 8: the first variation turns it into arpeggios, A minor and E.",
                       "Bars 9 to 12: the second one races through the A harmonic minor scale."],
               tip: "Paganini practiced until he dropped, they say. Take a break every twenty minutes instead.",
               tempo: 96,
               tab: """
               2/4 @5 1:5/1e. 1:5/1s 1:5/1s 1:8/4s 1:7/3s 1:5/1s | 1:12/4e. 2:5/2s 2:5/2s 1:4/1s 2:7/4s 2:5/2s |
               1:5/1e. 1:5/1s 1:5/1s 1:8/4s 1:7/3s 1:5/1s | 1:12/4 - |
               4:7/3s 3:5/1s 2:5/1s 1:5/1s 1:8/4s 1:5/1s 2:5/1s 3:5/1s |
               4:6/3s 3:4/1s 2:5/2s 1:4/1s 1:7/4s 1:4/1s 2:5/2s 3:4/1s |
               4:7/3s 3:5/1s 2:5/1s 1:5/1s 1:8/4s 1:5/1s 2:5/1s 3:5/1s |
               4:6/3s 3:4/1s 2:5/2s 1:4/1s 1:7/4s 1:4/1s 2:5/2s 3:4/1s |
               4:7/4s 3:4/1s 3:5/2s 3:7/4s 2:5/2s 2:6/3s 1:4/1s 1:5/2s |
               1:7/4s 1:5/2s 1:4/1s 2:6/3s 2:5/2s 3:7/4s 3:5/2s 3:4/1s |
               4:7/4s 3:4/1s 3:5/2s 3:7/4s 2:5/2s 2:6/3s 1:4/1s 1:5/2s | [4:7/3 3:5/1 2:5/1 1:5/1]h
               """, position: 5, key: .aMinor, credit: "Theme by Niccolò Paganini, 1817"),
        Lesson(id: "24-3", title: "Moonlight storm",
               summary: "The third movement of the Moonlight Sonata: thunder in C sharp minor.",
               kind: .song,
               steps: ["Four arpeggios climb the neck, each one starting higher than the last.",
                       "Sweep every group of four with down-strokes and let the last note be a hammer-on.",
                       "Two crashing chords at the top, then the bass answers from below."],
               tip: "Let your left hand jump while the previous high note is still ringing.",
               tempo: 112,
               tab: """
               d4:6/3s d3:6/4s d2:5/2s d1:4/1s d4:11/3s d3:9/1s d2:9/1s d1:9/1s d3:9/1s d2:9/1s d1:9/1s h1:12/4s
               d3:13/2s d2:14/3s d1:12/1s h1:16/4s |
               a[3:13/1 2:14/2 1:16/4]e a[3:13/1 2:14/2 1:16/4]e -e m5:4/1e m5:4/1e m5:4/1e m6:4/1e m6:4/1e |
               d4:6/3s d3:5/2s d2:4/1s d1:4/1s d4:10/4s d3:8/2s d2:7/1s d1:8/3s d3:8/2s d2:7/1s d1:8/3s h1:11/4s
               d3:11/1s d2:13/3s d1:11/1s h1:14/4s |
               a[3:11/1 2:13/3 1:14/4]e a[3:11/1 2:13/3 1:14/4]e -e m6:4/1e m6:4/1e m6:4/1e m5:4/1e m5:4/1e |
               d4:6/3s d3:6/4s d2:5/2s d1:4/1s d4:11/3s d3:9/1s d2:9/1s d1:9/1s d3:9/1s d2:9/1s d1:9/1s h1:12/4s
               d3:13/2s d2:14/3s d1:12/1s h1:16/4s | [5:4/1 4:6/3 3:6/4 2:5/2 1:4/1]h -h
               """, position: 4, key: .cSharpMinor, credit: "Ludwig van Beethoven, 1801, arranged for guitar"),
        Lesson(id: "24-4", title: "Flight of the Bumblebee",
               summary: "Nine notes a second, all of them neighbors. The ultimate speed test.",
               kind: .song,
               steps: ["One finger per fret: the bee never needs a stretch, only speed.",
                       "Bars 1 and 2 buzz around the open E, bars 3 and 4 do the same from A.",
                       "Bars 5 and 6 fly down the neck and back up through every single note."],
               tip: "Start at 0.5× and use Get faster. Most people need months for this one, and that's fine.",
               tempo: 132,
               tab: """
               1:0s 2:4/4s 2:3/3s 2:2/2s 2:1/1s 1:1/1s 1:0s 2:4/4s 1:0s 2:4/4s 2:3/3s 2:2/2s 2:1/1s 2:2/2s
               2:3/3s 2:4/4s |
               1:0s 2:4/4s 2:3/3s 2:2/2s 2:1/1s 1:1/1s 1:0s 2:4/4s 1:0s 2:4/4s 2:3/3s 2:2/2s 2:1/1s 2:2/2s
               2:3/3s 2:4/4s |
               @3 1:5/3s 1:4/2s 1:3/1s 1:2/1s 2:6/4s 1:6/4s 1:5/3s 1:4/2s 1:5/3s 1:4/2s 1:3/1s 1:2/1s 2:6/4s
               1:2/1s 1:3/1s 1:4/2s |
               @3 1:5/3s 1:4/2s 1:3/1s 1:2/1s 2:6/4s 1:6/4s 1:5/3s 1:4/2s 1:5/3s 1:4/2s 1:3/1s 1:2/1s 2:6/4s
               1:2/1s 1:3/1s 1:4/2s |
               @2 1:5/4s 1:4/3s 1:3/2s 1:2/1s 1:1/1s 1:0s 2:4/4s 2:3/3s 2:2/2s 2:1/1s 2:0s 3:3/3s 3:2/2s 3:1/1s
               3:0s 4:4/4s |
               @1 4:3/3s 4:4/4s 3:0s 3:1/1s 3:2/2s 3:3/3s 2:0s 2:1/1s 2:2/2s 2:3/3s 2:4/4s 1:0s 1:1/1s 1:2/2s
               1:3/3s 1:4/4s |
               @3 1:5/3s 1:4/2s 1:3/1s 1:2/1s 2:6/4s 1:6/4s 1:5/3s 1:4/2s 1:5/3s 1:4/2s 1:3/1s 1:2/1s 2:6/4s
               1:2/1s 1:3/1s 1:4/2s | @1 1:0s 2:4/4s 2:3/3s 2:2/2s 2:1/1s 2:2/2s 2:3/3s 2:4/4s 1:0h
               """, key: .aMinor, credit: "Nikolai Rimsky-Korsakov, 1900, shortened"),
    ])

    // MARK: - Level 25

    static let level25 = LessonUnit(level: 25, title: "God mode",
                                     summary: "Three trials and a final boss. Nobody will ask you what you practice again.", lessons: [
        Lesson(id: "25-1", title: "Trial of time",
               summary: "Ten bars, eight time signatures, and not a single place to rest.",
               kind: .riff,
               steps: ["Everything from Math rock and Shape-shifting time, stitched together.",
                       "The sixteenth note is your clock: it never slows down, whatever the bar says.",
                       "Bars 5 to 8 are a staircase in sixteenths: 5, 6, 7 and then 9."],
               tip: "Close your eyes and play it with Click drops out on. If you land together, you own it.",
               tempo: 96,
               tab: """
               11/16=4+4+3 l5:0s l4:6/2s l3:6/3s l2:5/1s a[3:6/2 2:5/1]s x[3:5/1 2:5/1]s 1:5/1s h1:7/3s h1:5/1s
               2:7/3s h2:5/1s |
               13/16=4+4+3+2 l5:5/2s l4:4/1s l3:6/4s l2:5/3s a[3:7/3 2:7/3]s x[3:5/1 2:5/1]s 1:5/1s h1:7/3s
               h1:9/4s h1:7/3s h1:5/1s 2:7/3s h2:5/1s |
               11/16=4+4+3 l4:9/4s l3:7/2s l2:7/3s l1:5/1s a[3:7/3 2:7/3]s x[3:5/1 2:5/1]s 1:5/1s h1:7/3s
               h1:5/1s 2:7/3s h2:5/1s |
               4/4 a[3:4/1 2:5/2 1:4/1]s x[3:4/1 2:4/1 1:4/1]s x[3:4/1 2:4/1 1:4/1]s a[3:4/1 2:5/2 1:4/1]s -s
               a[3:4/1 2:5/2 1:4/1]s x[3:4/1 2:4/1 1:4/1]s x[3:4/1 2:4/1 1:4/1]s a[3:4/1 2:5/2 1:4/1]e -e
               a[3:4/1 2:5/2 1:4/1] | 5/16 l5:7/1s l4:9/3s l3:8/2s l2:9/4s l1:7/1s |
               6/16 l5:7/1s l4:9/3s l3:8/2s l2:9/4s l1:7/1s l2:9/4s |
               7/16 l5:7/1s l4:9/3s l3:8/2s l2:9/4s l1:7/1s l2:9/4s l3:8/2s |
               9/16 l5:4/1s l4:6/3s l3:4/1s l2:5/2s l1:4/1s l2:5/2s l3:4/1s l4:6/3s l5:4/1s |
               15/16 l5:0s l4:6/2s l3:6/3s l2:5/1s l1:0s l2:5/1s l3:6/3s l4:6/2s l5:0s l4:6/2s l3:6/3s l2:5/1s
               l1:5/1s h1:7/3s h1:9/4s | 4/4 [n6:7 n5:7 n4:7] [n3:7 n2:7 n1:7] {A5}h
               """, position: 5, key: .aMajor),
        Lesson(id: "25-2", title: "Trial of speed",
               summary: "Every fast thing you know, back to back, at 128.",
               kind: .riff,
               steps: ["Four strokes per note, a run up and down, gallops, sweeps, the harmonic minor wheel, the bee.",
                       "There is one rest: your fretting hand's, in bar 5. Use it.",
                       "Aim for relaxed at 0.7×, then let Get faster do its work."],
               tip: "Shake out both hands between rounds. Pain is a stop sign, not a challenge.",
               tempo: 128,
               tab: """
               @9 1:12/4s 1:12/4s 1:12/4s 1:12/4s 1:11/3s 1:11/3s 1:11/3s 1:11/3s 1:12/4s 1:12/4s 1:12/4s
               1:12/4s @8 1:8/1s 1:8/1s 1:8/1s 1:8/1s |
               @7 1:7/1s 1:7/1s 1:7/1s 1:7/1s 1:8/2s 1:8/2s 1:8/2s 1:8/2s 1:10/4s 1:10/4s 1:10/4s 1:10/4s 1:7/1s
               1:7/1s 1:7/1s 1:7/1s |
               6:7/1s 6:8/2s 6:10/4s 5:7/1s 5:9/3s 5:10/4s 4:7/1s 4:9/3s 4:10/4s 3:7/1s 3:9/2s 3:11/4s 2:8/1s
               2:10/2s 2:12/4s 1:8/1s |
               1:10/2s 1:12/4s 1:10/2s 1:8/1s 2:12/4s 2:10/2s 2:8/1s 3:11/4s 3:9/2s 3:7/1s 4:10/4s 4:9/3s 4:7/1s
               5:10/4s 5:9/3s 5:7/1s |
               a[6:0 5:7/1]e m6:0s m6:0s a{G5}e m6:0s m6:0s a[6:5/1 5:7/3]e m6:0s m6:0s a{G5}e m6:0s m6:0s |
               d3:5/2s d2:5/3s d1:3/1s h1:8/4s h1:3/1s u2:5/3s u3:5/2s u2:5/3s d3:7/2s d2:7/3s d1:5/1s h1:10/4s
               h1:5/1s u2:7/3s u3:7/2s u2:7/3s |
               d3:9/3s d2:8/2s d1:7/1s h1:12/4s h1:7/1s u2:8/2s u3:9/3s u2:8/2s d3:11/1s d2:12/2s d1:11/1s
               h1:14/4s h1:11/1s u2:12/2s u3:11/1s u2:12/2s |
               1:15/4s 1:14/3s 1:12/2s 1:11/1s 2:13/3s 2:12/2s 3:14/4s 3:12/2s 3:11/1s 3:12/2s 3:14/4s 2:12/2s
               2:13/3s 1:11/1s 1:12/2s 1:14/3s |
               1:15/4s 1:14/3s 1:12/2s 1:11/1s 2:13/3s 2:12/2s 3:14/4s 3:12/2s 3:11/1s 3:12/2s 3:14/4s 2:12/2s
               2:13/3s 1:11/1s 1:12/2s 1:14/3s |
               1:12/4s 1:11/3s 1:10/2s 1:9/1s 2:13/4s 2:12/3s 2:11/2s 2:10/1s 3:13/4s 3:12/3s 3:11/2s 3:10/1s
               4:14/4s 4:13/3s 4:12/2s 4:11/1s | a[6:0 2:0 1:0]e a[6:0 2:0 1:0]e a{E5}h.
               """, position: 9, key: .eMinor),
        Lesson(id: "25-3", title: "Trial of two hands",
               summary: "Bass, chords, melody and a cascade. There is no picking hand anymore.",
               kind: .riff,
               steps: ["Bars 1 to 4: the two-handed pattern through A minor, D minor, G and C.",
                       "Bars 5 and 6: eight fingers down and up four strings.",
                       "Bars 7 and 8: the right hand plays three against the left hand's two.",
                       "The last chord is hammered by both hands at once."],
               tip: "Learn it bar by bar like a pianist: left alone, right alone, both, faster.",
               tempo: 84,
               tab: """
               k6:5/1s t3:14s t2:13s k5:7/3s t1:12s t2:13s k6:5/1s t3:14s k6:5/1s t3:14s t2:13s k5:7/3s t1:12s
               t2:13s k6:5/1s t3:14s |
               k5:5/1s t3:14s t2:15s k4:7/3s t1:13s t2:15s k5:5/1s t3:14s k5:5/1s t3:14s t2:15s k4:7/3s t1:13s
               t2:15s k5:5/1s t3:14s |
               k6:3/1s t3:12s t2:12s k5:5/3s t1:10s t2:12s k6:3/1s t3:12s k6:3/1s t3:12s t2:12s k5:5/3s t1:10s
               t2:12s k6:3/1s t3:12s |
               k5:3/1s t3:12s t2:13s k4:5/3s t1:12s t2:13s k5:3/1s t3:12s k5:3/1s t3:12s t2:13s k4:5/3s t1:12s
               t2:13s k5:3/1s t3:12s |
               t1:15s t1:12s h1:8/4s h1:5/1s t2:17s t2:13s h2:8/4s h2:5/1s t3:14s t3:12s h3:9/4s h3:5/1s t4:14s
               t4:10s h4:7/3s h4:5/1s |
               k4:5/1s h4:7/3s t4:10s t4:14s k3:5/1s h3:9/4s t3:12s t3:14s k2:5/1s h2:8/4s t2:13s t2:17s k1:5/1s
               h1:8/4s t1:12s t1:15s |
               [k6:5/1 t1:12]q3 t1:13e3 k5:7/3e3 t1:12q3 [k6:5/1 t1:10]q3 t1:8e3 k5:7/3e3 t2:12q3 |
               [k6:3/1 t1:10]q3 t1:12e3 k5:5/3e3 t1:10q3 [k6:3/1 t1:8]q3 t2:12e3 k5:5/3e3 t2:10q3 |
               k5:7/1s t3:13s t2:12s k4:9/3s t1:12s t2:12s k5:7/1s t3:13s k5:7/1s t3:13s t2:12s k4:9/3s t1:12s
               t2:12s k5:7/1s t3:13s | [k6:5/1 k5:7/3 t3:14 t2:13 t1:12]w
               """, position: 5, key: .aMinor),
        Lesson(id: "25-4", title: "Ascension",
               summary: "The last lesson. Everything, everywhere, all at tempo.",
               kind: .boss,
               steps: ["Play it at 0.75× or faster to beat it. Play it at full speed to be able to say so.",
                       "Harmonics, thirteen, fives, the wheel, the bee, taps in seven, sweeps, both hands, quintuplets, a climb to fret 19.",
                       "Collect it four bars at a time. There are twenty.",
                       "When you're done: write your own. That's what the riff generator can't teach you."],
               tip: "Remember the first open string you played in level 1. Look where you are now.",
               tempo: 108,
               tab: """
               5/4=3+2 [n6:12 n5:12 n4:12]h. [n3:12 n2:12 n1:12]h |
               13/16=4+4+3+2 a6:0s 6:0s 5:2s 6:0s a5:0s 6:0s 5:2s 6:0s a{G5}s m6:0s m6:0s a5:2s h5:0s |
               a6:0s 6:0s 5:2s 6:0s a5:3s h5:2s h5:0s 6:3s a{A5}s m6:0s m6:0s a6:3s h6:0s |
               4/4 a{E5}s m6:0s m6:0s m6:0s m6:0s a{A5}s m6:0s m6:0s m6:0s m6:0s a{G5}s m6:0s m6:0s a{E5}s m6:0s
               m6:0s |
               1:15/4s 1:14/3s 1:12/2s 1:11/1s 2:13/3s 2:12/2s 3:14/4s 3:12/2s 3:11/1s 3:12/2s 3:14/4s 2:12/2s
               2:13/3s 1:11/1s 1:12/2s 1:14/3s |
               1:12/4s 1:11/3s 1:10/2s 1:9/1s 2:13/4s 2:12/3s 2:11/2s 2:10/1s 3:13/4s 3:12/3s 3:11/2s 3:10/1s
               4:14/4s 4:13/3s 4:12/2s 4:11/1s |
               7/8 @7 t1:15s h1:7s h1:10s t1:14s h1:7s h1:10s t1:12s h1:7s h1:10s t1:14s h1:7s h1:10s t1:12s
               h1:7s |
               @5 t2:13s h2:5s h2:8s t2:12s h2:5s h2:8s t2:10s h2:5s h2:8s t2:12s h2:5s h2:8s t2:10s h2:5s |
               3/4 d5:7/1s h5:10/4s d4:9/3s d3:9/3s d2:8/2s d1:7/1s h1:12/4s h1:7/1s u2:8/2s u3:9/3s u4:9/3s
               u5:10/4s |
               d5:5/1s h5:9/4s d4:7/3s d3:7/3s d2:7/3s d1:5/1s h1:10/4s h1:5/1s u2:7/3s u3:7/3s u4:7/3s u5:9/4s |
               d5:3/1s h5:7/4s d4:5/3s d3:5/3s d2:5/3s d1:3/1s h1:8/4s h1:3/1s u2:5/3s u3:5/3s u4:5/3s u5:7/4s |
               d5:2/1s h5:6/4s d4:4/3s d3:4/3s d2:4/3s d1:2/1s h1:7/4s h1:2/1s u2:4/3s u3:4/3s u4:4/3s u5:6/4s |
               4/4 k5:3/1s t3:12s t2:13s k4:5/3s t1:12s t2:13s k5:3/1s t3:12s k5:3/1s t3:12s t2:13s k4:5/3s
               t1:12s t2:13s k5:3/1s t3:12s |
               k5:7/1s t3:12s t2:12s k4:9/3s t1:12s t2:12s k5:7/1s t3:12s k5:7/1s t3:12s t2:12s k4:9/3s t1:12s
               t2:12s k5:7/1s t3:12s |
               5:7/1s5 h5:10/4s5 4:7/1s5 h4:9/3s5 3:7/1s5 4:7/1s5 h4:9/3s5 3:7/1s5 h3:9/3s5 2:8/2s5 b2:10/3
               v1:7/1 | 11/16 a6:0s 6:0s 5:2s a6:0s 6:0s 5:3s a6:0s 6:0s 5:2s a5:0s 6:3s |
               7/16 a6:0s 6:0s a5:2s 6:0s a5:3s h5:2s h5:0s |
               4/4 @7 1:7/1s 1:7/1s 1:7/1s 1:7/1s 1:8/2s 1:8/2s 1:8/2s 1:8/2s 1:10/4s 1:10/4s 1:10/4s 1:10/4s
               1:11/4s 1:11/4s 1:11/4s 1:11/4s |
               @12 1:12/1s 1:12/1s 1:12/1s 1:12/1s 1:14/3s 1:14/3s 1:14/3s 1:14/3s 1:15/4s 1:15/4s 1:15/4s
               1:15/4s @17 1:19/3s 1:19/3s 1:19/3s 1:19/3s | b1:15/3h v1:12/1 a{E5}
               """, position: 5, repeats: 1, key: .eMinor),
    ])
}
