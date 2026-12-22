import Foundation

/// Levels 11 to 15: legato, bends, fast picking, odd time, harmonics and drop D.
/// Riffs and exercises are original; the pieces with a composer are in the public domain.
extension Curriculum {
    // MARK: - Level 11

    static let level11 = LessonUnit(level: 11, title: "Legato",
                                     summary: "Hammer-ons, pull-offs and slides: two notes or more for every pick.", lessons: [
        Lesson(id: "11-1", title: "Hammer and pull",
               summary: "Climb the pentatonic box picking only every other note.",
               kind: .technique,
               steps: ["Going up, pick the first note and hammer the next finger down hard enough to sound the second.",
                       "Coming down, pick the high note and pull the finger off sideways, so it plucks the string.",
                       "Keep all the notes equally loud: the hammered ones should not disappear."],
               tip: "Hammer with the very tip of the finger, right behind the fret. Speed makes the sound, not force.",
               tempo: 80,
               tab: """
               6:5e h6:8e 5:5e h5:7e 4:5e h4:7e 3:5e h3:7e | 2:5e h2:8e 1:5e h1:8e 1:8e h1:5e 2:8e h2:5e |
               3:7e h3:5e 4:7e h4:5e 5:7e h5:5e 6:8e h6:5e | 5:5e h5:7e h5:5e 6:8e 6:5h
               """, position: 5, key: .aMinor),
        Lesson(id: "11-2", title: "Triplet flurries",
               summary: "Three notes a beat: hammer, pull and the classic repeating rock lick.",
               kind: .technique,
               steps: ["Three even notes per click: say \"tri-po-let\" on every beat.",
                       "Bar 1: pick once, hammer on, pull off. One pick sounds three notes.",
                       "Bars 2 to 4: pick, pull off, then pick the next string. Round and round."],
               tip: "In bars 2 to 4 leave your index finger lying across the strings at fret 5.",
               tempo: 80,
               tab: """
               4:5e3 h4:7e3 h4:5e3 3:5e3 h3:7e3 h3:5e3 2:5e3 h2:8e3 h2:5e3 1:5e3 h1:8e3 h1:5e3 |
               1:8e3 h1:5e3 2:8e3 1:8e3 h1:5e3 2:8e3 1:8e3 h1:5e3 2:8e3 1:8e3 h1:5e3 2:5e3 |
               2:8e3 h2:5e3 3:7e3 2:8e3 h2:5e3 3:7e3 2:8e3 h2:5e3 3:7e3 2:8e3 h2:5e3 3:5e3 |
               3:7e3 h3:5e3 4:7e3 3:7e3 h3:5e3 4:7e3 4:7h
               """, position: 5, key: .aMinor),
        Lesson(id: "11-3", title: "Sliding up the neck",
               summary: "One scale from fret 5 to fret 17, joined by slides.",
               kind: .technique,
               steps: ["Only your index and ring finger play: index low, ring finger high, on every string.",
                       "Pick once, then let the ring finger ride two frets up without letting go of the string.",
                       "Slides carry your whole hand to the next position: the thumb goes with it."],
               tip: "Look at the fret you are sliding to, not at your finger.",
               tempo: 80,
               tab: """
               6:5/1e 6:8/3e s6:10/3e 5:7/1e 5:10/3e 4:7/1e 4:10/3e s4:12/3e |
               3:9/1e 3:12/3e 2:10/1e 2:13/3e s2:15/3e 1:12/1e 1:15/3e s1:17/3e |
               1:17/3e s1:15/3e 1:12/1e 2:15/3e s2:13/3e 2:10/1e 3:12/3e 3:9/1e |
               4:12/3e s4:10/3e 4:7/1e 5:10/3e 5:7/1e 6:8/3e 6:5/1
               """, position: 5, key: .aMinor),
        Lesson(id: "11-4", title: "Silver tongue",
               summary: "A greasy riff where the pull-offs run down to the open strings.",
               kind: .riff,
               steps: ["Put two fingers down at once: middle on fret 3, index on fret 2.",
                       "Pick once and peel them off one after the other, down to the open string.",
                       "Bar 4 strings the pull-offs together: only every third or fourth note is picked."],
               tip: "Pull down towards the floor, not straight up, or the open string stays silent.",
               tempo: 88,
               tab: """
               6:0e 5:3s h5:2s h5:0e 6:3e 6:0e 5:3s h5:2s h5:0e 6:3e |
               6:0e 4:4s h4:2s h4:0e 5:2e 5:3e 5:2s h5:0s 6:3 |
               6:0e 5:3s h5:2s h5:0e 6:3e 6:0e 5:3s h5:2s h5:0e 6:3e |
               4:0s h4:2s h4:0s 5:2s 5:3s h5:2s h5:0s 6:3s 6:0h
               """, position: 2, key: .eMinor),
        Lesson(id: "11-5", title: "First math lick",
               summary: "Sparkling, clean and a little off-center: your first taste of math rock.",
               kind: .riff,
               steps: ["Hold each shape and let everything ring together: no note is damped.",
                       "The quick hammer-ons come back every three eighth notes, across the beat: 3+3+2.",
                       "Tap your foot on the clicks and let the lick dance around it."],
               tip: "Math rock is played clean and bright: pick near the bridge and hit every note evenly.",
               tempo: 92,
               tab: """
               l4:0e l3:2s lh3:4s l1:0e l2:3e l3:2s lh3:4s l1:0e l4:4/4e l2:3e |
               l6:3/2e l3:0s lh3:2s l1:0e l2:3e l3:0s lh3:2s l1:0e l4:0e l2:3e |
               l5:2/1e l3:2/1s lh3:4s l1:0e l2:3e l3:2s lh3:4s l1:0e l4:4/4e l2:3e |
               l5:0e l4:2/1e l3:2/1e l2:3/3e l1:0h
               """, position: 2, key: .dMajor),
    ])

    // MARK: - Level 12

    static let level12 = LessonUnit(level: 12, title: "Bends and vibrato",
                                     summary: "Make single notes sing, cry and shout.", lessons: [
        Lesson(id: "12-1", title: "Hit the target",
               summary: "Bend a string until it matches the note you just heard.",
               kind: .technique,
               steps: ["Play the target note first and remember it.",
                       "Then push string 3 up at fret 7 until it sounds exactly the same: that's a full bend, two frets' worth.",
                       "Line up your middle and index finger behind the ring finger and push with all three."],
               tip: "The strength comes from turning your wrist, not from your fingers.",
               tempo: 70,
               tab: """
               2:5h b3:7/3h | 2:5h b3:7/3h | 1:5h b2:8/3h | 2:5 b3:7/3 1:5 b2:8/3
               """, position: 5, key: .aMinor),
        Lesson(id: "12-2", title: "Up and back",
               summary: "Bend, release, and the half bend that gives the blues its sting.",
               kind: .technique,
               steps: ["Pick once: push the string up, hold it a moment and let it back down, still ringing.",
                       "Keep pressing on the way down or the note dies.",
                       "In bar 4 the arrow says ½: only half as far, one fret's worth."],
               tip: "Mute the strings above with the tip of your index finger while you push.",
               tempo: 70,
               tab: """
               r3:7/3h 3:5h | r2:8/3h 2:5h | r3:7/3 3:5 4:7h | j3:7/3 3:5 4:7e 4:5e 5:7
               """, position: 5, key: .aMinor),
        Lesson(id: "12-3", title: "Shake it",
               summary: "Vibrato: the difference between a note and a voice.",
               kind: .technique,
               steps: ["Let the note sound straight for a moment first.",
                       "Then turn your wrist as if opening a door: the string goes up a little and comes back, again and again.",
                       "Make the shakes slow, wide and even. Six or seven in each long note is plenty."],
               tip: "Always return to the true pitch, or the note sounds out of tune instead of alive.",
               tempo: 70,
               tab: """
               4:5 v4:7/3h. | 3:5 v3:7/3h. | 2:5 v2:8/3h. | 1:5e 1:8/3e v1:5h.
               """, position: 5, key: .aMinor),
        Lesson(id: "12-4", title: "Slow blues solo",
               summary: "Eight bars that use every trick so far.",
               kind: .riff,
               steps: ["The beat is split in three: feel it swing.",
                       "Bend up on the first long note of bar 1 and make it speak.",
                       "Leave the rests empty: silence is part of the solo.",
                       "Learn it two bars at a time with the repeat button."],
               tip: "Sing the solo before you play it. If you can sing it, your hands will follow.",
               tempo: 60,
               tab: """
               -e3 3:5e3 3:7e3 b3:7/3 2:5e3 h2:8e3 h2:5e3 v3:7/3 | r3:7/3 3:5e3 4:7e3 4:5e3 v4:7/3h |
               1:5e3 1:8e3 h1:5e3 b2:8/3 2:5e3 3:7e3 h3:5e3 v4:7/3 |
               3:5e3 h3:7e3 h3:5e3 4:7e3 h4:5e3 5:7e3 v5:7/3h |
               b3:7/3e3 2:5e3 1:5e3 1:8e3 h1:5e3 2:8e3 b2:8/3 v1:5 |
               1:8e3 h1:5e3 2:8e3 2:5e3 h2:8e3 h2:5e3 3:7e3 h3:5e3 4:7e3 v4:5 |
               4:7e3 3:5e3 3:7e3 b3:7/3 r3:7/3 3:5e3 4:7e3 h4:5e3 | 5:7e3 4:5e3 h4:7e3 v4:7/3h.
               """, position: 5, repeats: 1, key: .aMinor),
    ])

    // MARK: - Level 13

    static let level13 = LessonUnit(level: 13, title: "Fast fingers",
                                     summary: "Alternate picking, string skipping and the first real speed.", lessons: [
        Lesson(id: "13-1", title: "The spider",
               summary: "The exercise every fast player has done a thousand times.",
               kind: .technique,
               steps: ["One finger per fret, four notes per string, straight across the neck.",
                       "Pick strictly down, up, down, up, also when you change strings.",
                       "Keep every finger within a hair of the strings: big movements are slow movements."],
               tip: "It isn't music, it's a workout. Five minutes a day changes your hands within weeks.",
               tempo: 90,
               tab: """
               6:5s 6:6s 6:7s 6:8s 5:5s 5:6s 5:7s 5:8s 4:5s 4:6s 4:7s 4:8s 3:5s 3:6s 3:7s 3:8s |
               2:5s 2:6s 2:7s 2:8s 1:5s 1:6s 1:7s 1:8s 1:8s 1:7s 1:6s 1:5s 2:8s 2:7s 2:6s 2:5s |
               3:8s 3:7s 3:6s 3:5s 4:8s 4:7s 4:6s 4:5s 5:8s 5:7s 5:6s 5:5s 6:8s 6:7s 6:6s 6:5s |
               6:5s 6:8s 6:6s 6:7s 5:5s 5:8s 5:6s 5:7s 4:5s 4:8s 4:6s 4:7s 4:7
               """, position: 5, key: .aMinor),
        Lesson(id: "13-2", title: "Pedal to the metal",
               summary: "A melody races along one string while the open E keeps firing.",
               kind: .riff,
               steps: ["Every second note is the open high E: the \"pedal\" that glues it together.",
                       "Down-strokes play the melody, up-strokes play the open string.",
                       "Your hand glides along one string: move early, while the open string rings."],
               tip: "Learn the melody notes alone first, then put the open string in between.",
               tempo: 92,
               tab: """
               @9 1:12s 1:0s 1:10s 1:0s @7 1:8s 1:0s 1:7s 1:0s 1:8s 1:0s 1:7s 1:0s @3 1:5s 1:0s 1:3s 1:0s |
               1:5s 1:0s 1:3s 1:0s @2 1:2s 1:0s 1:3s 1:0s @3 1:5s 1:0s @7 1:7s 1:0s 1:8s 1:0s @9 1:10s 1:0s |
               1:12s 1:0s 1:10s 1:0s @7 1:8s 1:0s 1:7s 1:0s @3 1:5s 1:0s 1:3s 1:0s @2 1:2s 1:0s 1:3s 1:0s |
               @3 1:5s 1:0s 1:3s 1:0s @2 1:2s 1:0s 1:3s 1:0s v1:0h
               """, position: 9, key: .eMinor),
        Lesson(id: "13-3", title: "William Tell",
               summary: "Rossini's cavalry charge: short bursts of very fast picking.",
               kind: .song,
               steps: ["Two sixteenths and an eighth: \"diddy-dum\". Pick down, up, down.",
                       "The open B and E strings do most of the work.",
                       "Bar 7 leaps up to fret 7 and runs back down: practice it alone."],
               tip: "Relax between the bursts. Tension builds up in the short rests, not in the notes.",
               tempo: 120,
               tab: """
               2/4 2:0s 2:0s 2:0e 2:0s 2:0s 2:0e | 2:0s 2:0s 1:0e 1:2e 1:4e | 2:0s 2:0s 2:0e 2:0s 2:0s 1:0e |
               1:4s 1:4s 1:2e 2:4e 2:0e | 2:0s 2:0s 2:0e 2:0s 2:0s 2:0e | 2:0s 2:0s 1:0e 1:2e 1:4e |
               @4 1:0s 1:4s 1:7e. 1:5s 1:4s @2 1:2s | 1:0e 1:4e 1:0
               """, position: 2, repeats: 3, key: .eMajor, credit: "Gioachino Rossini, 1829"),
        Lesson(id: "13-4", title: "Mind the gap",
               summary: "The box you know, jumping over a string every time.",
               kind: .technique,
               steps: ["Two notes on a string, then skip one: 6, 4, 5, 3, 4, 2, 3, 1.",
                       "The pick has to jump over a string without touching it.",
                       "Go slowly enough to never hit the string in between."],
               tip: "Rest the side of your hand on the bridge as an anchor: it always knows where the strings are.",
               tempo: 84,
               tab: """
               6:5s 6:8s 4:5s 4:7s 5:5s 5:7s 3:5s 3:7s 4:5s 4:7s 2:5s 2:8s 3:5s 3:7s 1:5s 1:8s |
               1:8s 1:5s 3:7s 3:5s 2:8s 2:5s 4:7s 4:5s 3:7s 3:5s 5:7s 5:5s 4:7s 4:5s 6:8s 6:5s |
               4:5s 4:7s 2:5s 2:8s 3:5s 3:7s 1:5s 1:8s 4:5s 4:7s 2:5s 2:8s 3:5s 3:7s 1:5s 1:8s |
               1:8s 1:5s 3:7s 3:5s 2:8s 2:5s 4:7s 4:5s v4:7/3h
               """, position: 5, key: .aMinor),
        Lesson(id: "13-5", title: "Mountain King",
               summary: "Grieg wrote it to start as a tiptoe and end as a stampede.",
               kind: .song,
               steps: ["Start slowly: set the speed to 0.5× or 0.6×.",
                       "Turn on Get faster below the music: every time around is a notch quicker.",
                       "Bars 5 to 8 move the same tune up to a new key."],
               tip: "Play the first round as quietly as you can, so there is room to grow.",
               tempo: 116,
               tab: """
               5:2e 5:4e 4:0e 4:2e 4:4e 4:0e 4:4 | 4:3e 5:4e 4:3 4:2e 5:3e 4:2 |
               5:2e 5:4e 4:0e 4:2e 4:4e 4:0e 4:4e 3:4e | 3:2e 4:4e 4:0e 4:4e 3:2h |
               4:4/4e @1 3:1e 3:3e 3:4e 2:2e 3:3e 2:2 | 2:3e 3:3e 2:3 2:2e 3:3e 2:2 |
               4:4e 3:1e 3:3e 3:4e 2:2e 3:3e 2:2 | 2:3e 3:3e 2:3 2:2h
               """, position: 2, key: .bMinor, credit: "Edvard Grieg, 1875"),
    ])

    // MARK: - Level 14

    static let level14 = LessonUnit(level: 14, title: "Odd time",
                                     summary: "Five, seven and nine beats instead of four: the heart of math rock.", lessons: [
        Lesson(id: "14-1", title: "High five",
               summary: "Your first riff with five beats in the bar.",
               kind: .riff,
               steps: ["Count \"ONE two three ONE two\": five beats are a three and a two.",
                       "Orange numbers are accents: pick those harder. They fall on both ONEs.",
                       "Don't wait for a sixth beat. It never comes."],
               tip: "Walk around the room while you count. After a few minutes five feels normal.",
               tempo: 116,
               tab: """
               5/4=3+2 a6:0 6:0e 6:3e 5:0 a5:2e 5:0e 6:3 | a6:0 6:0e 6:3e 5:0 a5:2e 5:3e 5:2 |
               a6:0 6:0e 6:3e 5:0 a5:2e 5:0e 6:3 | {G5}h. {A5}h
               """, key: .eMinor),
        Lesson(id: "14-2", title: "Lucky seven",
               summary: "Seven eighth notes: like 4/4 with the last half beat cut off.",
               kind: .riff,
               steps: ["Count \"ONE two ONE two ONE two three\" along with the clicks. The ONEs are louder.",
                       "Every note is an eighth, so your hand never stops: all down-strokes work well here.",
                       "Say the count out loud until the short bar stops surprising you."],
               tip: "Nod your head on the three ONEs, not on every click.",
               tempo: 104,
               tab: """
               7/8 a6:0e 6:0e a5:2e 6:0e a5:0e 6:3e 5:0e | a6:0e 6:0e a5:2e 6:0e a5:3e 5:2e 5:0e |
               a6:0e 6:0e a5:2e 6:0e a5:0e 6:3e 5:0e | a6:0e 6:0e a5:2e 6:0e a{G5}q.
               """, key: .eMinor),
        Lesson(id: "14-3", title: "One short",
               summary: "A rock riff that trips over its own feet: 4/4, then 7/8.",
               kind: .riff,
               steps: ["Bar 1 is an ordinary bar. Bar 2 is the same length, minus one eighth note.",
                       "The next bar comes in early: land on it as if nothing happened.",
                       "Bar 4 is three chords: short, short, long."],
               tip: "If you get lost, listen for the high click: it is always the first note of a bar.",
               tempo: 108,
               tab: """
               5:0e 5:0e 5:3e 5:0e 4:0e 5:0e 5:3e 5:0e | 7/8 5:0e 5:0e 5:3e 5:0e 4:2e 4:0e 5:3e |
               4/4 5:0e 5:0e 5:3e 5:0e 4:0e 5:0e 5:3e 5:0e | 7/8 {A5} {C5} {D5}q.
               """, key: .aMinor),
        Lesson(id: "14-4", title: "Math rock 101",
               summary: "Glassy chords, open strings and a bar that ends too soon.",
               kind: .riff,
               steps: ["Hold each chord for the whole bar and pick its strings one at a time.",
                       "The open E and B strings ring through all of it: that's the shimmer.",
                       "Three bars of seven, then one of five: 7+7+7+5."],
               tip: "Use a clean, bright sound. Everything should overlap like bells.",
               tempo: 100,
               tab: """
               7/8 l5:0e l4:6/2e l3:6/3e l2:5/1e l3:6/3e l1:0e l2:5/1e |
               l5:5/2e l4:4/1e l3:6/4e l2:5/3e l3:6/4e l1:0e l2:5/3e |
               l6:2/1e l4:2/2e l3:2/3e l2:0e l3:2/3e l1:0e l2:0e | 5/8 l6:0e l5:2/1e l4:4/3e l2:0e l1:0e
               """, position: 5, key: .aMajor),
        Lesson(id: "14-5", title: "Balkan nine",
               summary: "A dance in nine from the mountains of the Balkans: quick, quick, quick, slow.",
               kind: .riff,
               steps: ["Count \"ONE two ONE two ONE two ONE two three\".",
                       "The last group is longer: the dancers hop there.",
                       "The melody uses a scale with a big step from F to G sharp: it's what makes it sound eastern."],
               tip: "People dance to this at weddings, so it can't be that hard. Stamp the quick-quick-quick-slow.",
               tempo: 104,
               tab: """
               9/8=2+2+2+3 4:2e 4:3e 3:1e 4:3e 3:1e 3:2e 2:0e 3:2e 3:1e |
               3:2e 2:0e 2:1e 2:0e 3:2e 3:1e 4:3e 3:1e 4:2e | 4:2e 4:3e 3:1e 4:3e 3:1e 3:2e 2:0e 3:2e 3:1e |
               2:1e 2:0e 3:2e 3:1e 4:3e 3:1e 4:2q.
               """, key: .aMinor),
    ])

    // MARK: - Level 15

    static let level15 = LessonUnit(level: 15, title: "Colors",
                                     summary: "Ringing arpeggios, harmonics, palm mutes and a lower tuning. Then the first boss.", lessons: [
        Lesson(id: "15-1", title: "Prelude in C",
               summary: "Three hundred years old and still the most beautiful arpeggio there is.",
               kind: .song,
               steps: ["Each bar is one chord, picked twice: five notes up, then the top three again.",
                       "Put the whole chord down at once and hold it for the bar, so the notes ring together.",
                       "The bass note leads: pick it a little stronger.",
                       "Bar 5 is a stretch: lay your index finger across fret 2 and your little finger across fret 5."],
               tip: "Practice only the chord changes first: one strum per bar, all the way through.",
               tempo: 66,
               tab: """
               l5:3/3s l4:2/2s l3:0s l2:1/1s l1:0s l3:0s l2:1/1s l1:0s l5:3/3s l4:2/2s l3:0s l2:1/1s l1:0s l3:0s
               l2:1/1s l1:0s |
               l5:3/3s l4:0s l3:2/2s l2:3/4s l1:1/1s l3:2/2s l2:3/4s l1:1/1s l5:3/3s l4:0s l3:2/2s l2:3/4s
               l1:1/1s l3:2/2s l2:3/4s l1:1/1s |
               l5:2/1s l4:0s l3:0s l2:3/3s l1:1/1s l3:0s l2:3/3s l1:1/1s l5:2/1s l4:0s l3:0s l2:3/3s l1:1/1s
               l3:0s l2:3/3s l1:1/1s |
               l5:3/3s l4:2/2s l3:0s l2:1/1s l1:0s l3:0s l2:1/1s l1:0s l5:3/3s l4:2/2s l3:0s l2:1/1s l1:0s l3:0s
               l2:1/1s l1:0s |
               l5:3/2s l4:2/1s l3:2/1s l2:5/4s l1:5/4s l3:2/1s l2:5/4s l1:5/4s l5:3/2s l4:2/1s l3:2/1s l2:5/4s
               l1:5/4s l3:2/1s l2:5/4s l1:5/4s |
               l5:3/2s l4:4/4s l3:2/1s l2:3/3s l1:2/1s l3:2/1s l2:3/3s l1:2/1s l5:3/2s l4:4/4s l3:2/1s l2:3/3s
               l1:2/1s l3:2/1s l2:3/3s l1:2/1s |
               l5:2/1s l4:0s l3:0s l2:3/3s l1:3/4s l3:0s l2:3/3s l1:3/4s l5:2/1s l4:0s l3:0s l2:3/3s l1:3/4s
               l3:0s l2:3/3s l1:3/4s |
               l5:2/2s l4:2/3s l3:0s l2:1/1s l1:0s l3:0s l2:1/1s l1:0s l5:2/2s l4:2/3s l3:0s l2:1/1s l1:0s l3:0s
               l2:1/1s l1:0s |
               l5:0s l4:2/2s l3:0s l2:1/1s l1:0s l3:0s l2:1/1s l1:0s l5:0s l4:2/2s l3:0s l2:1/1s l1:0s l3:0s
               l2:1/1s l1:0s |
               l5:0s l4:0s l3:2/2s l2:1/1s l1:2/3s l3:2/2s l2:1/1s l1:2/3s l5:0s l4:0s l3:2/2s l2:1/1s l1:2/3s
               l3:2/2s l2:1/1s l1:2/3s |
               l6:3/3s l5:2/2s l4:0s l3:0s l2:0s l4:0s l3:0s l2:0s l6:3/3s l5:2/2s l4:0s l3:0s l2:0s l4:0s l3:0s
               l2:0s | {C}w
               """, repeats: 1, key: .cMajor, credit: "Johann Sebastian Bach, 1722, arranged for guitar"),
        Lesson(id: "15-2", title: "Bell tones",
               summary: "Natural harmonics: notes like small bells, floating above the strings.",
               kind: .technique,
               steps: ["Lay a finger on the string right above the metal of fret 12. Don't press at all.",
                       "Pick, and lift the finger the moment it sounds.",
                       "Then the same at frets 7 and 5, where the spot is smaller and the note higher."],
               tip: "Pick close to the bridge: harmonics love a bright attack.",
               tempo: 70,
               tab: """
               n6:12 n5:12 n4:12 n3:12 | n4:7 n3:7 n2:7h | n3:12 n2:12 n1:12 n2:12 | n4:7 n3:7 n2:7 n3:7 |
               n4:5 n3:5 n2:5h | [n4:12 n3:12 n2:12]h [n4:7 n3:7 n2:7]h
               """, position: 5, key: .gMajor),
        Lesson(id: "15-3", title: "Drop D hammer",
               summary: "Tune one string down and play power chords with a single finger.",
               kind: .riff,
               steps: ["First tune string 6 down from E to D. The tuning card plays you the note.",
                       "P.M. means palm mute: rest the edge of your picking hand on the strings at the bridge.",
                       "Lift the hand for the chords, so they burst out between the thuds.",
                       "One finger lies flat across strings 6, 5 and 4 and slides from chord to chord."],
               tip: "The heavier the riff, the lighter your touch should be. Let the tuning do the work.",
               tempo: 100,
               tab: """
               m6:0e m6:0e [6:5/1 5:5/1 4:5/1]e m6:0e [6:3/1 5:3/1 4:3/1]e m6:0e [6:5/1 5:5/1 4:5/1] |
               m6:0e m6:0e [6:3/1 5:3/1 4:3/1]e m6:0e [6:5/1 5:5/1 4:5/1]e [6:3/1 5:3/1 4:3/1]e [6:0 5:0 4:0] |
               m6:0s m6:0s m6:0e [6:5/1 5:5/1 4:5/1]e m6:0e m6:0s m6:0s m6:0e [6:7/1 5:7/1 4:7/1]e m6:0e |
               [6:8/1 5:8/1 4:8/1]e [6:7/1 5:7/1 4:7/1]e [6:5/1 5:5/1 4:5/1]e [6:3/1 5:3/1 4:3/1]e
               a[6:0 5:0 4:0]h
               """, key: .dMinor, tuning: .dropD),
        Lesson(id: "15-4", title: "Rolling chords",
               summary: "Pick and fingers together: flowing rolls with a walking bass.",
               kind: .technique,
               steps: ["Hold the pick with thumb and index as usual: it plays the bass strings.",
                       "Your middle finger plucks string 3, your ring finger string 2, your little finger string 1.",
                       "The bass walks down C, B, A, G, F, E, D: bring it out."],
               tip: "No pick at hand? Your thumb does the same job.",
               tempo: 80,
               tab: """
               l5:3/3s l3:0s l2:1/1s l1:0s l2:1/1s l3:0s l1:0s l2:1/1s l5:2/2s l3:0s l2:0s l1:3/4s l2:0s l3:0s
               l1:3/4s l2:0s |
               l5:0s l3:2/3s l2:1/1s l1:0s l2:1/1s l3:2/3s l1:0s l2:1/1s l6:3/4s l3:2/3s l2:1/1s l1:0s l2:1/1s
               l3:2/3s l1:0s l2:1/1s |
               l4:3/3s l3:2/2s l2:1/1s l1:1/1s l2:1/1s l3:2/2s l1:1/1s l2:1/1s l4:2/2s l3:0s l2:1/1s l1:0s
               l2:1/1s l3:0s l1:0s l2:1/1s |
               l4:0s l3:2/2s l2:3/3s l1:1/1s l2:3/3s l3:2/2s l1:1/1s l2:3/3s l6:3/3s l3:0s l2:0s l1:1/1s l2:0s
               l3:0s l1:1/1s l2:0s
               """, key: .cMajor),
        Lesson(id: "15-5", title: "The Gatekeeper",
               summary: "Everything from this tier in twelve bars. Beat it to open Master.",
               kind: .boss,
               steps: ["Play it at 0.75× or faster to beat it. That opens the Master tier.",
                       "Bars 2 to 5: the riff is in seven, the last bar in four.",
                       "Bars 6 and 7: a bend, triplets and a run down the whole box at fret 12.",
                       "Bars 8 and 9 are in five. Then the riff comes back, and one last harmonic."],
               tip: "Set the repeat to two bars at a time and collect them one by one, like keys.",
               tempo: 108,
               tab: """
               [n4:12 n3:12 n2:12]h [n4:7 n3:7 n2:7]h |
               7/8 m6:0e m6:0e a{G5}e m6:0e @2 a5:2s h5:3s h5:2s h5:0s 6:3e |
               m6:0e m6:0e a{A5}e m6:0e a5:2s h5:3s h5:2s h5:0s 6:3e |
               m6:0e m6:0e a{G5}e m6:0e a5:2s h5:3s h5:2s h5:0s 6:3e |
               4/4 a{D5}e m6:0e a{A5}e m6:0e a{G5}e m6:0e a{E5} |
               @12 b3:14 2:12e3 h2:15e3 h2:12e3 3:14e3 h3:12e3 4:12e3 v4:14 |
               1:15s h1:12s 2:15s h2:12s 3:14s h3:12s 4:14s h4:12s 5:14s h5:12s 6:15s h6:12s 6:0 |
               5/4=3+2 {E5}e {E5}e {G5} {A5} a{C5}h | {E5}e {E5}e {G5} {A5} {D5}e {A5}e {G5} |
               4/4 m6:0s m6:0s m6:0e a{G5}e m6:0e m6:0s m6:0s m6:0e a{A5}e m6:0e |
               7/8 m6:0e m6:0e a{G5}e m6:0e @2 a5:2s h5:3s h5:2s h5:0s 6:3e | 4/4 [n4:12 n3:12 n2:12] a{E5}h.
               """, key: .eMinor),
    ])
}
