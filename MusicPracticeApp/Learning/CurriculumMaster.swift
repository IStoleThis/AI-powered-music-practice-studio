import Foundation

/// Levels 16 to 20: tapping, math rock, sweeps, polyrhythms and showpieces.
/// Riffs and exercises are original; the pieces with a composer are in the public domain.
extension Curriculum {
    // MARK: - Level 16

    static let level16 = LessonUnit(level: 16, title: "Two-hand tapping",
                                     summary: "Your picking hand joins in on the neck.", lessons: [
        Lesson(id: "16-1", title: "First taps",
               summary: "Tap, pull off, hammer on: three notes a beat without a pick.",
               kind: .technique,
               steps: ["Tap fret 12 with the middle finger of your picking hand (T in the tab).",
                       "Pull that finger off sideways: the note your index finger holds at fret 5 sounds.",
                       "Hammer your little finger onto fret 8. That's one round: tap, pull, hammer.",
                       "Each bar moves the tapped note, and with it the chord."],
               tip: "Rest your picking hand's thumb on top of the neck, and mute the other strings with its palm.",
               tempo: 84,
               tab: """
               @5 t1:12e3 h1:5e3 h1:8e3 t1:12e3 h1:5e3 h1:8e3 t1:12e3 h1:5e3 h1:8e3 t1:12e3 h1:5e3 h1:8e3 |
               t1:13e3 h1:5e3 h1:8e3 t1:13e3 h1:5e3 h1:8e3 t1:13e3 h1:5e3 h1:8e3 t1:13e3 h1:5e3 h1:8e3 |
               @7 t1:15e3 h1:7e3 h1:10e3 t1:15e3 h1:7e3 h1:10e3 t1:15e3 h1:7e3 h1:10e3 t1:15e3 h1:7e3 h1:10e3 |
               @8 t1:17e3 h1:8e3 h1:12e3 t1:17e3 h1:8e3 h1:12e3 v1:12/4h
               """, key: .aMinor),
        Lesson(id: "16-2", title: "Tapping two strings",
               summary: "Whole chords from two strings and three fingers.",
               kind: .technique,
               steps: ["Three notes on string 1, then three on string 2: the pattern never changes.",
                       "Four chords go by: A minor, F, G and A minor.",
                       "Land the left hand on the new string before the tap arrives there."],
               tip: "Lay a hair tie loosely around the neck at fret 1: it keeps the open strings quiet.",
               tempo: 104,
               tab: """
               @5 t1:12e3 h1:5e3 h1:8e3 t2:13e3 h2:5e3 h2:8e3 t1:12e3 h1:5e3 h1:8e3 t2:13e3 h2:5e3 h2:8e3 |
               t1:13e3 h1:5e3 h1:8e3 t2:13e3 h2:6/2e3 h2:10/4e3 t1:13e3 h1:5e3 h1:8e3 t2:13e3 h2:6/2e3 h2:10/4e3
               |
               @7 t1:15e3 h1:7e3 h1:10e3 t2:15e3 h2:8/1e3 h2:12/4e3 t1:15e3 h1:7e3 h1:10e3 t2:15e3 h2:8/1e3
               h2:12/4e3 | @8 t1:17e3 h1:8e3 h1:12e3 t2:17e3 h2:10/2e3 h2:13/4e3 v1:12/4h
               """, key: .aMinor),
        Lesson(id: "16-3", title: "Ode to Joy, tapped",
               summary: "One of your first songs, now with the melody tapped and a whole chord underneath.",
               kind: .song,
               steps: ["The taps are the melody you already know from level 3.",
                       "In between, the left hand flickers between fret 3 and the open string.",
                       "Tap a little harder than you hammer, so the tune stands out."],
               tip: "Say the melody notes as you tap them. The rest is only decoration.",
               tempo: 92,
               tab: """
               t1:12s h1:3/3s h1:0s h1:3/3s t1:12s h1:3/3s h1:0s h1:3/3s t1:13s h1:3/3s h1:0s h1:3/3s t1:15s
               h1:3/3s h1:0s h1:3/3s |
               t1:15s h1:3/3s h1:0s h1:3/3s t1:13s h1:3/3s h1:0s h1:3/3s t1:12s h1:3/3s h1:0s h1:3/3s t1:10s
               h1:3/3s h1:1s h1:3/3s |
               t1:8s h1:3/3s h1:0s h1:3/3s t1:8s h1:3/3s h1:0s h1:3/3s t1:10s h1:3/3s h1:1s h1:3/3s t1:12s
               h1:3/3s h1:0s h1:3/3s | t1:12s h1:3/3s h1:0s h1:3/3s h1:0s h1:3/3s t1:10s h1:3/3s t1:10h |
               t1:12s h1:3/3s h1:0s h1:3/3s t1:12s h1:3/3s h1:0s h1:3/3s t1:13s h1:3/3s h1:0s h1:3/3s t1:15s
               h1:3/3s h1:0s h1:3/3s |
               t1:15s h1:3/3s h1:0s h1:3/3s t1:13s h1:3/3s h1:0s h1:3/3s t1:12s h1:3/3s h1:0s h1:3/3s t1:10s
               h1:3/3s h1:1s h1:3/3s |
               t1:8s h1:3/3s h1:0s h1:3/3s t1:8s h1:3/3s h1:0s h1:3/3s t1:10s h1:3/3s h1:1s h1:3/3s t1:12s
               h1:3/3s h1:0s h1:3/3s | t1:10s h1:3/3s h1:1/1s h1:3/3s h1:1/1s h1:3/3s t1:8s h1:3/3s t1:8h
               """, repeats: 1, key: .cMajor, credit: "Ludwig van Beethoven, 1824"),
        Lesson(id: "16-4", title: "Tapping in seven",
               summary: "Groups of three notes tumbling through bars of seven.",
               kind: .riff,
               steps: ["Four groups of three, then a group of two: that adds up to a bar of 7/8.",
                       "The tapped notes make a little tune of their own: G, F sharp, E, F sharp, E.",
                       "Bar 2 does the same on string 2."],
               tip: "Forget the count and follow the taps: they tell you where you are.",
               tempo: 84,
               tab: """
               7/8 @7 t1:15s h1:7s h1:10s t1:14s h1:7s h1:10s t1:12s h1:7s h1:10s t1:14s h1:7s h1:10s t1:12s
               h1:7s |
               @5 t2:13s h2:5s h2:8s t2:12s h2:5s h2:8s t2:10s h2:5s h2:8s t2:12s h2:5s h2:8s t2:10s h2:5s |
               @7 t1:15s h1:7s h1:10s t1:14s h1:7s h1:10s t1:12s h1:7s h1:10s t1:14s h1:7s h1:10s t1:12s h1:7s |
               @3 t1:12s h1:7s h1:3s t1:12s h1:7s h1:3s t1:12s h1:7s v1:3/1q.
               """, key: .eMinor),
    ])

    // MARK: - Level 17

    static let level17 = LessonUnit(level: 17, title: "Math rock",
                                     summary: "Open tunings, changing bars and riffs that never sit still.", lessons: [
        Lesson(id: "17-1", title: "The FACGCE trick",
               summary: "The famous open tuning: strum nothing at all and it already sounds like a song.",
               kind: .riff,
               steps: ["Retune three strings first: 6 up to F, 4 down to C, 2 up to C. The tuning card plays you the notes.",
                       "Your left hand only adds a finger here and there: the open strings are the chord.",
                       "Hammer from the open string onto fret 4: that little sparkle is the style."],
               tip: "Leave the guitar tuned like this for the next two lessons.",
               tempo: 84,
               tab: """
               l6:0e l4:0s lh4:4/3s l3:0e l2:0e l1:0e l2:0s lh2:2/1s l3:2/1e l3:0e |
               l5:0e l4:0s lh4:4/3s l3:0e l2:0e l1:0e l2:0s lh2:2/1s l3:4/3e l3:0e |
               l6:2/1e l4:2/1s lh4:4/3s l3:0e l2:2/1e l1:0e l2:2/1s h2:0s l3:4/3e l3:0e |
               l6:0e l4:0s lh4:4/3s l3:0e l2:0e l1:0h
               """, key: .cMajor, tuning: .facgce),
        Lesson(id: "17-2", title: "Porch light",
               summary: "Bars of five that feel like a summer evening.",
               kind: .riff,
               steps: ["Five beats per bar, and one bar of four at the end to turn it around.",
                       "In bars 3 and 4 one finger lies across all the strings: in this tuning that's a full chord.",
                       "Let every note ring until its string is needed again."],
               tip: "Play it softly. This style is loud in feeling, not in volume.",
               tempo: 96,
               tab: """
               5/4=3+2 l6:0e l3:2/1s lh3:4/3s l2:0e l1:0e l1:3/2e l1:0e l2:4/3e l2:0e l3:4/3e l3:2/1e |
               l5:0e l3:2/1s lh3:4/3s l2:0e l1:0e l1:3/2e l1:0e l2:4/3e l2:0e l3:4/3e l3:0e |
               l5:5/1e l3:5/1s lh3:7/3s l2:5/1e l1:5/1e l1:8/4e l1:5/1e l2:7/3e l2:5/1e l3:7/3e l3:5/1e |
               4/4 l6:7/1e l4:7/1e l3:7/1e l2:7/1e l1:7/1 l1:0
               """, key: .cMajor, tuning: .facgce),
        Lesson(id: "17-3", title: "Fireflies",
               summary: "Taps that fall down to the open strings, in seven.",
               kind: .riff,
               steps: ["Two low notes start each bar, then the tapped runs begin.",
                       "Each run goes tap, pull, pull: down to the open string without picking.",
                       "Bar 4: three harmonic chords, at frets 12, 12 and 7."],
               tip: "Tap with your middle finger and keep the pick tucked under your index finger.",
               tempo: 84,
               tab: """
               7/8 l6:0e l1:0e t1:12s h1:3/2s h1:0s l2:0s t2:12s h2:4/3s h2:2/1s h2:0s l3:2/1s lh3:4/3s |
               l5:0e l1:0e t1:12s h1:3/2s h1:0s l2:0s t2:12s h2:4/3s h2:2/1s h2:0s l3:4/3s h3:0s |
               l4:5/1e l1:0e t1:12s h1:5/1s h1:0s l2:5/1s t2:12s h2:7/3s h2:5/1s h2:0s l3:5/1s h3:0s |
               [n6:12 n5:12 n4:12] [n3:12 n2:12 n1:12] [n3:7 n2:7 n1:7]q.
               """, key: .cMajor, tuning: .facgce),
        Lesson(id: "17-4", title: "Broken bicycle",
               summary: "Clicks, stabs and hammer-ons, always one pedal stroke ahead of you.",
               kind: .riff,
               steps: ["Back to standard tuning. An x is a dead note: touch the strings, don't press, and pick.",
                       "Seven sixteenths, twice per bar: chord, click, then five quick notes.",
                       "Bar 4 is in four, but the chords land everywhere except where you expect them."],
               tip: "Keep the picking hand moving in steady sixteenths, even when it hits nothing.",
               tempo: 92,
               tab: """
               7/8 a[3:6/2 2:5/1]s x[3:5/1 2:5/1]s 1:5/1s h1:7/3s h1:5/1s 2:7/3s h2:5/1s a[3:6/2 2:5/1]s
               x[3:5/1 2:5/1]s 1:5/1s h1:7/3s h1:9/4s h1:7/3s h1:5/1s |
               a[3:7/3 2:7/3]s x[3:5/1 2:5/1]s 1:5/1s h1:7/3s h1:5/1s 2:7/3s h2:5/1s a[3:7/3 2:7/3]s
               x[3:5/1 2:5/1]s 1:5/1s h1:7/3s h1:5/1s 2:7/3s h2:5/1s |
               a[4:7/3 3:6/2]s x[4:5/1 3:5/1]s 2:5/1s h2:7/3s h2:5/1s 3:6/2s 4:7/3s a[4:7/3 3:6/2]s
               x[4:5/1 3:5/1]s 2:5/1s h2:7/3s h2:5/1s 1:5/1s 2:7/3s |
               4/4 a[3:4/1 2:5/2 1:4/1]s x[3:4/1 2:4/1 1:4/1]s x[3:4/1 2:4/1 1:4/1]s a[3:4/1 2:5/2 1:4/1]s -s
               a[3:4/1 2:5/2 1:4/1]s x[3:4/1 2:4/1 1:4/1]s x[3:4/1 2:4/1 1:4/1]s a[3:4/1 2:5/2 1:4/1]e -e
               a[3:4/1 2:5/2 1:4/1]
               """, position: 5, key: .aMajor),
        Lesson(id: "17-5", title: "The staircase",
               summary: "Every bar is one note longer than the last. Then they shrink again.",
               kind: .riff,
               steps: ["Hold E major 7 for four bars: 5, 6, 7 and 8 notes long.",
                       "Then C sharp minor 7, on the way back down: 8, 7, 6 and 5.",
                       "The low note marks the start of every bar: hit it with confidence."],
               tip: "Don't count, listen: the bass note tells you when a new step begins.",
               tempo: 116,
               tab: """
               5/8 l5:7/1e l4:9/3e l3:8/2e l2:9/4e l1:7/1e |
               6/8 l5:7/1e l4:9/3e l3:8/2e l2:9/4e l1:7/1e l2:9/4e |
               7/8 l5:7/1e l4:9/3e l3:8/2e l2:9/4e l1:7/1e l2:9/4e l3:8/2e |
               8/8 l5:7/1e l4:9/3e l3:8/2e l2:9/4e l1:7/1e l2:9/4e l3:8/2e l4:9/3e |
               l5:4/1e l4:6/3e l3:4/1e l2:5/2e l1:4/1e l2:5/2e l3:4/1e l4:6/3e |
               7/8 l5:4/1e l4:6/3e l3:4/1e l2:5/2e l1:4/1e l2:5/2e l3:4/1e |
               6/8 l5:4/1e l4:6/3e l3:4/1e l2:5/2e l1:4/1e l2:5/2e | 5/8 l5:4/1e l4:6/3e l3:4/1e l2:5/2e l1:4/1e
               """, position: 7, key: .eMajor),
    ])

    // MARK: - Level 18

    static let level18 = LessonUnit(level: 18, title: "Sweep picking",
                                     summary: "One long stroke, a whole chord of notes.", lessons: [
        Lesson(id: "18-1", title: "Three-string sweeps",
               summary: "Drag the pick through three strings in a single motion.",
               kind: .technique,
               steps: ["One long down-stroke falls through strings 3, 2 and 1, one note at a time.",
                       "Hammer the little finger down at the top, pull it off, and come back with one up-stroke.",
                       "Lift each finger right after its note, so they don't ring together as a chord."],
               tip: "Think of pushing the pick through the strings, not of three separate strokes.",
               tempo: 60,
               tab: """
               2/4 d3:5/1s6 d2:5/1s6 d1:5/1s6 h1:8/4s6 h1:5/1s6 u2:5/1s6 d3:5/1s6 d2:5/1s6 d1:5/1s6 h1:8/4s6
               h1:5/1s6 u2:5/1s6 |
               d3:5/1s6 d2:6/2s6 d1:5/1s6 h1:8/4s6 h1:5/1s6 u2:6/2s6 d3:5/1s6 d2:6/2s6 d1:5/1s6 h1:8/4s6
               h1:5/1s6 u2:6/2s6 |
               d3:7/1s6 d2:8/2s6 d1:7/1s6 h1:10/4s6 h1:7/1s6 u2:8/2s6 d3:7/1s6 d2:8/2s6 d1:7/1s6 h1:10/4s6
               h1:7/1s6 u2:8/2s6 |
               d3:9/2s6 d2:8/1s6 d1:8/1s6 h1:12/4s6 h1:8/1s6 u2:8/1s6 d3:9/2s6 d2:8/1s6 d1:8/1s6 h1:12/4s6
               h1:8/1s6 u2:8/1s6 |
               d3:5/1s6 d2:5/1s6 d1:5/1s6 h1:8/4s6 h1:5/1s6 u2:5/1s6 d3:5/1s6 d2:5/1s6 d1:5/1s6 h1:8/4s6
               h1:5/1s6 u2:5/1s6 |
               d3:5/1s6 d2:6/2s6 d1:5/1s6 h1:8/4s6 h1:5/1s6 u2:6/2s6 d3:5/1s6 d2:6/2s6 d1:5/1s6 h1:8/4s6
               h1:5/1s6 u2:6/2s6 |
               d3:4/1s6 d2:5/2s6 d1:4/1s6 h1:7/4s6 h1:4/1s6 u2:5/2s6 d3:4/1s6 d2:5/2s6 d1:4/1s6 h1:7/4s6
               h1:4/1s6 u2:5/2s6 | v1:5/1h
               """, position: 5, key: .aMinor),
        Lesson(id: "18-2", title: "Five-string sweeps",
               summary: "The full arpeggio, from string 5 to string 1 and back.",
               kind: .technique,
               steps: ["Start with a pick and a hammer-on on string 5, then sweep down through the rest.",
                       "Your ring finger covers two or three strings: roll it, don't lay it flat.",
                       "Four chords, one shape: E minor, D, C and D."],
               tip: "At slow speed a sweep must sound like single, separate notes. If it blurs, slow down.",
               tempo: 72,
               tab: """
               3/4 d5:7/1s h5:10/4s d4:9/3s d3:9/3s d2:8/2s d1:7/1s h1:12/4s h1:7/1s u2:8/2s u3:9/3s u4:9/3s
               u5:10/4s |
               d5:5/1s h5:9/4s d4:7/3s d3:7/3s d2:7/3s d1:5/1s h1:10/4s h1:5/1s u2:7/3s u3:7/3s u4:7/3s u5:9/4s |
               d5:3/1s h5:7/4s d4:5/3s d3:5/3s d2:5/3s d1:3/1s h1:8/4s h1:3/1s u2:5/3s u3:5/3s u4:5/3s u5:7/4s |
               d5:5/1s h5:9/4s d4:7/3s d3:7/3s d2:7/3s d1:5/1s h1:10/4s h1:5/1s u2:7/3s u3:7/3s u4:7/3s u5:9/4s |
               d5:7/1s h5:10/4s d4:9/3s d3:9/3s d2:8/2s d1:7/1s h1:12/4s h1:7/1s u2:8/2s u3:9/3s u4:9/3s
               u5:10/4s |
               d5:5/1s h5:9/4s d4:7/3s d3:7/3s d2:7/3s d1:5/1s h1:10/4s h1:5/1s u2:7/3s u3:7/3s u4:7/3s u5:9/4s |
               d5:3/1s h5:7/4s d4:5/3s d3:5/3s d2:5/3s d1:3/1s h1:8/4s h1:3/1s u2:5/3s u3:5/3s u4:5/3s u5:7/4s |
               v4:2/1h.
               """, position: 7, key: .eMinor),
        Lesson(id: "18-3", title: "Sweep and tap",
               summary: "The arpeggio goes one step higher than your left hand can reach.",
               kind: .technique,
               steps: ["Sweep up through three strings and hammer the little finger down.",
                       "Then the picking hand jumps onto the neck and taps the highest note.",
                       "Pull off twice and catch string 2 with an up-stroke."],
               tip: "Tuck the pick into your palm for the tap, or tap with its edge.",
               tempo: 80,
               tab: """
               d3:5/1s d2:5/1s d1:5/1s h1:8/4s t1:12s h1:8/4s h1:5/1s u2:5/1s d3:5/1s d2:5/1s d1:5/1s h1:8/4s
               t1:13s h1:8/4s h1:5/1s u2:5/1s |
               d3:5/1s d2:6/2s d1:5/1s h1:8/4s t1:13s h1:8/4s h1:5/1s u2:6/2s d3:5/1s d2:6/2s d1:5/1s h1:8/4s
               t1:12s h1:8/4s h1:5/1s u2:6/2s |
               d3:7/1s d2:8/2s d1:7/1s h1:10/4s t1:15s h1:10/4s h1:7/1s u2:8/2s d3:7/1s d2:8/2s d1:7/1s h1:10/4s
               t1:14s h1:10/4s h1:7/1s u2:8/2s |
               d3:9/2s d2:10/3s d1:8/1s h1:12/4s t1:17s h1:12/4s h1:8/1s u2:10/3s v1:12/4h
               """, position: 5, key: .aMinor),
        Lesson(id: "18-4", title: "Slalom",
               summary: "Four-string sweeps in tiny bars of seven sixteenths.",
               kind: .riff,
               steps: ["Down through four strings, hammer, pull, and one up-stroke: exactly seven notes.",
                       "The next bar starts before you're ready. That's the point.",
                       "Four chords, two bars each: A major 7, B minor 7, F sharp minor and E."],
               tip: "Count \"ONE two ONE two ONE two three\", but twice as fast as in 7/8.",
               tempo: 72,
               tab: """
               7/16 d4:7/4s d3:6/3s d2:5/2s d1:4/1s h1:7/4s h1:4/1s u2:5/2s |
               d4:7/4s d3:6/3s d2:5/2s d1:4/1s h1:7/4s h1:4/1s u2:5/2s |
               d4:9/4s d3:7/2s d2:7/3s d1:5/1s h1:9/4s h1:5/1s u2:7/3s |
               d4:9/4s d3:7/2s d2:7/3s d1:5/1s h1:9/4s h1:5/1s u2:7/3s |
               d4:7/3s d3:6/2s d2:7/4s d1:5/1s h1:9/4s h1:5/1s u2:7/4s |
               d4:7/3s d3:6/2s d2:7/4s d1:5/1s h1:9/4s h1:5/1s u2:7/4s |
               d4:6/3s d3:4/1s d2:5/2s d1:4/1s h1:7/4s h1:4/1s u2:5/2s |
               d4:6/3s d3:4/1s d2:5/2s d1:4/1s h1:7/4s h1:4/1s u2:5/2s
               """, position: 4, repeats: 3, key: .aMajor),
    ])

    // MARK: - Level 19

    static let level19 = LessonUnit(level: 19, title: "Polyrhythms",
                                     summary: "Two rhythms at once: three against two, four against three, fives.", lessons: [
        Lesson(id: "19-1", title: "Three against two",
               summary: "Your thumb plays two notes while your fingers play three.",
               kind: .technique,
               steps: ["Both parts start together. Then: finger, thumb, finger.",
                       "Say \"not dif-fi-cult\": \"not\" is both, \"dif\" the finger, \"fi\" the thumb, \"cult\" the finger.",
                       "Listen to the melody in triplets on top, and to the steady bass below."],
               tip: "Tap it on the table first: left hand two, right hand three.",
               tempo: 76,
               tab: """
               [l5:0 2:1/1]q3 2:3/4e3 l5:0e3 1:0q3 [l5:0 1:0]q3 2:3/4e3 l5:0e3 2:1/1q3 |
               [l4:3/3 2:1/1]q3 2:3/4e3 l4:3/3e3 1:1/1q3 [l4:3/3 1:1/1]q3 1:0e3 l4:3/3e3 2:1/1q3 |
               [l5:3/3 1:0]q3 2:3/4e3 l5:3/3e3 2:1/1q3 [l5:3/3 3:0]q3 2:1/1e3 l5:3/3e3 1:0q3 |
               [l6:3/3 2:0]q3 2:1/1e3 l6:3/3e3 2:3/4q3 [l6:3/3 2:3/4]q3 2:1/1e3 l6:3/3e3 2:0q3
               """, key: .aMinor),
        Lesson(id: "19-2", title: "Four against three",
               summary: "Three bass notes and four melody notes, squeezed into the same bar.",
               kind: .technique,
               steps: ["The sentence for this one is \"pass the gol-den but-ter\".",
                       "\"Pass\" is both together; then melody, bass, melody, bass, melody.",
                       "Learn it as one rhythm at half speed before you hear it as two."],
               tip: "Once it clicks, you can listen to either part and the other one keeps going by itself.",
               tempo: 72,
               tab: """
               3/4 [l6:0 3:0]e. 3:2/2s l6:0e 2:0e l6:0s 2:3/4e. |
               [l5:3/3 2:3/4]e. 2:1/1s l5:3/3e 2:0e l5:3/3s 3:0e. |
               [l4:0 3:2/1]e. 2:3/4s l4:0e 1:2/2e l4:0s 1:0e. | [l6:0 2:0]e. 3:0s l6:0e 3:2/2e l6:0s 2:0e. |
               [l6:0 3:0]e. 3:2/2s l6:0e 2:0e l6:0s 2:3/4e. |
               [l5:3/3 1:0]e. 2:3/4s l5:3/3e 2:1/1e l5:3/3s 2:0e. |
               [l5:2/1 3:2/2]e. 2:0s l5:2/1e 2:3/4e l5:2/1s 3:2/2e. | [6:0 2:0 1:0]h.
               """, key: .eMinor),
        Lesson(id: "19-3", title: "Threes in fours",
               summary: "Accents every three, five or seven notes over a plain rock beat.",
               kind: .riff,
               steps: ["Your hand plays steady sixteenths the whole time: only the accents (orange) move.",
                       "Bar 1 goes in threes, bar 2 in fives, bar 4 in sevens.",
                       "Keep your foot on the four clicks and let the riff pull against it."],
               tip: "This is how heavy math riffs work: a simple beat, and guitars that refuse to agree with it.",
               tempo: 100,
               tab: """
               a{E5}s m6:0s m6:0s a{G5}s m6:0s m6:0s a{A5}s m6:0s m6:0s a{G5}s m6:0s m6:0s a{E5}s m6:0s a{E5}s
               m6:0s |
               a{E5}s m6:0s m6:0s m6:0s m6:0s a{A5}s m6:0s m6:0s m6:0s m6:0s a{G5}s m6:0s m6:0s a{E5}s m6:0s
               m6:0s |
               a{E5}s m6:0s m6:0s a{G5}s m6:0s m6:0s a{A5}s m6:0s m6:0s a{G5}s m6:0s m6:0s a{E5}s m6:0s a{E5}s
               m6:0s |
               a{C5}s m6:0s m6:0s m6:0s m6:0s m6:0s m6:0s a{D5}s m6:0s m6:0s m6:0s m6:0s m6:0s m6:0s a{E5}e
               """, key: .eMinor),
        Lesson(id: "19-4", title: "Fives",
               summary: "Five even notes in every beat. Not four, not six.",
               kind: .technique,
               steps: ["Say \"hip-po-pot-a-mus\" on every click: five equal syllables.",
                       "Only the first note of each five falls on the click.",
                       "If it sounds like four plus one, slow down and even it out."],
               tip: "Tap quintuplets with one finger while you wait for the bus. It's the best practice there is.",
               tempo: 66,
               tab: """
               2/4 5:7/1s5 h5:10/4s5 4:7/1s5 h4:9/3s5 3:7/1s5 4:7/1s5 h4:9/3s5 3:7/1s5 h3:9/3s5 2:8/2s5 |
               3:7/1s5 h3:9/3s5 2:8/2s5 h2:10/4s5 1:7/1s5 2:8/2s5 h2:10/4s5 1:7/1s5 h1:10/4s5 1:7/1s5 |
               1:10/4s5 h1:7/1s5 2:10/4s5 h2:8/2s5 3:9/3s5 1:7/1s5 2:10/4s5 h2:8/2s5 3:9/3s5 h3:7/1s5 |
               2:8/2s5 3:9/3s5 h3:7/1s5 4:9/3s5 h4:7/1s5 v5:7/1 |
               5:7/1s5 h5:10/4s5 4:7/1s5 h4:9/3s5 3:7/1s5 6:7/1s5 h6:10/4s5 5:7/1s5 h5:10/4s5 4:7/1s5 |
               5:7/1s5 h5:10/4s5 4:7/1s5 h4:9/3s5 3:7/1s5 h3:9/3s5 2:8/2s5 h2:10/4s5 1:7/1s5 h1:10/4s5 |
               1:12/4s5 h1:7/1s5 2:10/3s5 h2:8/1s5 3:9/3s5 1:12/4s5 h1:7/1s5 2:10/3s5 h2:8/1s5 3:9/3s5 | v3:9/3h
               """, position: 7, key: .eMinor),
    ])

    // MARK: - Level 20

    static let level20 = LessonUnit(level: 20, title: "Showpieces",
                                     summary: "Three famous pieces to show off with, and the Master boss.", lessons: [
        Lesson(id: "20-1", title: "Canon in D",
               summary: "Pachelbel's quick variation, the one every electric guitarist has tried.",
               kind: .song,
               steps: ["Long, short, short: then the sixteenths run without a stop.",
                       "Bar 1 falls from fret 17 all the way to string 3 and climbs back.",
                       "Alternate picking throughout; in fast crossings a light hammer-on is allowed."],
               tip: "Learn each bar as two halves. The seams between them are the hard part.",
               tempo: 84,
               tab: """
               @14 1:17e 1:14s 1:15s 1:17e 1:14s 1:15s 1:17s @12 3:14s 2:12s 2:14s 2:15s 1:12s 1:14s 1:15s |
               1:14e 2:15s 1:12s 1:14e 3:11s 3:12s 3:14s 2:12s 3:14s 3:12s 3:14s 3:11s 3:12s 3:14s |
               3:12e 2:12s 3:14s 3:12e 3:11s 4:14s 3:11s 4:14s 4:12s 4:14s 3:11s 3:12s 3:14s 2:12s |
               3:12e 2:12s 3:14s 2:12e 2:14s 2:15s 3:14s 2:12s 2:14s 2:15s 1:12s 1:14s 1:15s @14 1:17s |
               [2:15/2 1:14/1]w
               """, position: 12, key: .dMajor, credit: "Johann Pachelbel, about 1680"),
        Lesson(id: "20-2", title: "Cello Suite No. 1",
               summary: "The most famous solo in the cello world fits on a guitar as if it was written for it.",
               kind: .song,
               steps: ["The first note of each half bar is the bass: let it carry the others.",
                       "Your hand stays in one place, but the pick jumps over strings all the time.",
                       "Play it like breathing: a little louder on the way up, softer on the way down."],
               tip: "Three-string jumps are easier with pick and fingers than with the pick alone.",
               tempo: 76,
               tab: """
               6:3s 4:0s 2:0s 3:2/1s 2:0s 4:0s 2:0s 4:0s 6:3s 4:0s 2:0s 3:2/1s 2:0s 4:0s 2:0s 4:0s |
               6:3s 4:2/2s 2:1/1s 2:0s 2:1/1s 4:2/2s 2:1/1s 4:2/2s 6:3s 4:2/2s 2:1/1s 2:0s 2:1/1s 4:2/2s 2:1/1s
               4:2/2s |
               6:3s 4:4/4s 2:1/1s 2:0s 2:1/1s 4:4/4s 2:1/1s 4:4/4s 6:3s 4:4/4s 2:1/1s 2:0s 2:1/1s 4:4/4s 2:1/1s
               4:4/4s | 6:3s 3:0s 2:0s 3:2/1s 2:0s 3:0s 2:0s 3:0s 6:3s 3:0s 2:0s 3:2/1s 2:0s 3:0s 2:0s 4:4/4s |
               6:3s 4:2/1s 2:0s 3:2/2s 2:0s 3:0s 4:4/4s 3:0s 4:2/1s 3:0s 4:4/4s 3:0s 5:2/1s 4:0s 5:4/3s 5:2/1s |
               5:4/3s 3:0s 3:2/1s 3:0s 3:2/1s 3:0s 3:2/1s 3:0s 5:4/3s 3:0s 3:2/1s 3:0s 3:2/1s 3:0s 3:2/1s 3:0s |
               4:4/4s 3:2/1s 2:3/3s 2:2/2s 2:3/3s 3:2/1s 3:0s 3:2/1s 4:4/4s 3:2/1s 3:0s 3:2/1s 4:0s 4:4/4s
               4:2/2s 4:0s |
               6:0s 5:2/1s 3:0s 4:4/4s 3:0s 5:2/1s 3:0s 5:2/1s 6:0s 5:2/1s 3:0s 4:4/4s 3:0s 5:2/1s 3:0s 5:2/1s |
               [6:3 4:0 3:0 2:0]w
               """, position: 2, repeats: 1, key: .gMajor, credit: "Johann Sebastian Bach, about 1720"),
        Lesson(id: "20-3", title: "Toccata and Fugue",
               summary: "The scariest piece of organ music ever written, on six strings.",
               kind: .song,
               steps: ["Bars 1 and 2 are free: hold the long notes and let them hang in the air.",
                       "Then the fugue: every second note is the same high A, on string 1.",
                       "The pick swings outside the two strings: down on the lower one, up on the higher one."],
               tip: "Mute lightly with your palm in the fugue, so each note is as clear as an organ pipe.",
               tempo: 88,
               tab: """
               @3 1:5s h1:3s h1:5h -e -q | 1:3s 1:1/1s 1:0s 2:3/3s 2:2/2h 2:3/3 |
               @5 -s 1:5s 2:8s 1:5s 2:6s 1:5s 2:5/2s 1:5s 3:7s 1:5s 3:6s 1:5s 3:7s 1:5s 2:5/2s 1:5s |
               2:6s 1:5s 4:7s 1:5s 4:9s 1:5s 3:6s 1:5s 3:7s 1:5s 4:7s 1:5s 4:9s 1:5s 3:6s 1:5s |
               3:7s 1:5s 3:6s 1:5s 3:7s 1:5s 2:5/2s 1:5s 2:6s 1:5s 2:5/2s 1:5s 3:7s 1:5s 3:6s 1:5s |
               [4:7/3 3:7/4 2:6/2 1:5/1]w
               """, position: 5, repeats: 1, key: .dMinor, credit: "Johann Sebastian Bach, about 1704"),
        Lesson(id: "20-4", title: "The Architect",
               summary: "Seven sections, five time signatures, one hand too few. Beat it to open the God tier.",
               kind: .boss,
               steps: ["Play it at 0.75× or faster to beat it. That opens the God tier.",
                       "Taps in seven, accents in threes and fives, four sweeps, a staircase, quintuplets, harmonics.",
                       "Each section comes from a lesson in this tier: go back and polish the weak one.",
                       "The hard part is the joins. Repeat the last bar of one section with the first of the next."],
               tip: "Write the time signatures on a sticky note and put it on your guitar.",
               tempo: 96,
               tab: """
               7/8 @7 t1:15s h1:7s h1:10s t1:14s h1:7s h1:10s t1:12s h1:7s h1:10s t1:14s h1:7s h1:10s t1:12s
               h1:7s |
               @5 t2:13s h2:5s h2:8s t2:12s h2:5s h2:8s t2:10s h2:5s h2:8s t2:12s h2:5s h2:8s t2:10s h2:5s |
               4/4 @1 a{E5}s m6:0s m6:0s a{G5}s m6:0s m6:0s a{A5}s m6:0s m6:0s a{G5}s m6:0s m6:0s a{E5}s m6:0s
               a{E5}s m6:0s |
               a{E5}s m6:0s m6:0s m6:0s m6:0s a{A5}s m6:0s m6:0s m6:0s m6:0s a{G5}s m6:0s m6:0s a{E5}s m6:0s
               m6:0s |
               3/4 d5:7/1s h5:10/4s d4:9/3s d3:9/3s d2:8/2s d1:7/1s h1:12/4s h1:7/1s u2:8/2s u3:9/3s u4:9/3s
               u5:10/4s |
               d5:5/1s h5:9/4s d4:7/3s d3:7/3s d2:7/3s d1:5/1s h1:10/4s h1:5/1s u2:7/3s u3:7/3s u4:7/3s u5:9/4s |
               d5:3/1s h5:7/4s d4:5/3s d3:5/3s d2:5/3s d1:3/1s h1:8/4s h1:3/1s u2:5/3s u3:5/3s u4:5/3s u5:7/4s |
               d5:5/1s h5:9/4s d4:7/3s d3:7/3s d2:7/3s d1:5/1s h1:10/4s h1:5/1s u2:7/3s u3:7/3s u4:7/3s u5:9/4s |
               5/8 l5:3/1e l4:5/3e l3:4/2e l2:5/4e l1:3/1e |
               6/8 l5:3/1e l4:5/3e l3:4/2e l2:5/4e l1:3/1e l2:5/4e |
               7/8 l5:3/1e l4:5/3e l3:4/2e l2:5/4e l1:3/1e l2:5/4e l3:4/2e |
               4/4 5:7/1s5 h5:10/4s5 4:7/1s5 h4:9/3s5 3:7/1s5 4:7/1s5 h4:9/3s5 3:7/1s5 h3:9/3s5 2:8/2s5 b2:10/3
               v1:7/1 | 7/8 [n6:12 n5:12 n4:12] [n3:12 n2:12 n1:12] [n3:7 n2:7 n1:7]q. |
               4/4 a{E5}s m6:0s m6:0s a{G5}s m6:0s m6:0s a{A5}s m6:0s a{E5}h
               """, key: .eMinor),
    ])
}
