/*
 * Music Practice: sheet music and tab page.
 *
 * The app hands this page a ScoreDocument (see ScoreBuilder.swift) and its playback clock.
 * The page draws the score with alphaTab and moves alphaTab's cursor along with the app's
 * audio so the notes being played light up. alphaTab runs in "external media" mode: it makes
 * no sound and only follows the song times it is given. Each bar carries sync points that tie
 * its beats to times in the recording, so the score follows the real performance even when
 * the tempo drifts. The line that travels over the notes is moved by this page (see "The
 * traveling line").
 *
 * App -> page (evaluateJavaScript):
 *   ScoreBridge.load(doc, {view, zoom})    draw a score
 *   ScoreBridge.setView('both'|'notation'|'tab')
 *   ScoreBridge.setZoom(number)            1 = default size for the screen width
 *   ScoreBridge.sync({time, playing, rate, at})
 *                                          playback clock, sent on every change and every few
 *                                          seconds; `at` (ms since 1970) is when `time` is heard
 *   ScoreBridge.setMotion('glide'|'calm'|'step')
 *                                          how the line travels: smoothly; with fewer redraws, to
 *                                          save energy; or from note to note, when nobody sees it
 *   ScoreBridge.setCloseUp(true)           draw the music larger while it plays
 *   ScoreBridge.setMarks({first, last})    frame these bars (counted from 0); null for none
 *   ScoreBridge.setRepeat({from, to})      the app plays the song between these times (in seconds)
 *                                          over and over; null when nothing repeats
 *   ScoreBridge.setPicking(true)           taps choose a bar instead of moving the song
 * Page -> app (window.webkit.messageHandlers.score):
 *   {type: 'ready'} {type: 'rendered'} {type: 'seek', time} {type: 'bar', index}
 *   {type: 'error', message}
 */
(function () {
    'use strict';

    var at = window.alphaTab;
    var model = at.model;

    var PROFILES = {
        both: at.StaveProfile.ScoreTab,
        notation: at.StaveProfile.Score,
        tab: at.StaveProfile.Tab
    };

    // Light glyphs on the app's dark background. Staff lines stay clearly visible: they also
    // carry alphaTab's attribution, which its licence requires to remain readable.
    var COLORS = {
        mainGlyphColor: '#eeebf7',
        secondaryGlyphColor: 'rgba(238,235,247,0.55)',
        staffLineColor: '#8d89a3',
        barSeparatorColor: '#a29eb8',
        barNumberColor: '#ff9a6b',
        scoreInfoColor: '#eeebf7'
    };

    // Fret numbers to play harder.
    var ACCENT = '#ffb347';

    var state = {
        api: null,
        doc: null,
        view: 'both',
        zoom: 1,           // the reader's zoom; the drawn scale also depends on the width
        rendered: false,
        startMs: 0,
        endMs: 0,
        playing: false,
        rate: 1,
        anchorTime: 0,     // song time in seconds at anchorStamp
        anchorStamp: 0,    // performance.now() when anchorTime is heard; may be a moment ahead
        moments: [],       // when each written beat starts: {time, tick, bar, beat}, plus the end of the score
        moment: NaN,       // index of the one alphaTab was last told about
        retries: 0,
        timer: 0,
        shift: 0,          // seconds added to song times for alphaTab, which knows none before 0
        motion: 'glide',
        paths: [],         // the way of the traveling line over every line of music
        closeUpOn: false,  // the app wants the music large while it plays
        closeUp: false,    // it is drawn large right now
        horizontal: true,   // every measure stays on one scrollable system
        sizeTimer: 0,
        lineHeight: 0,     // how tall a line of this score is at scale 1; 0 until it has been drawn
        tallest: 0,        // the same for its tallest lines
        barWidth: 0,       // how wide its busiest bar has to be at scale 1
        before: null,      // the bar being played as it was, while the score is drawn at another size
        page: null,        // {top, height}: where the score starts and how long the page is
        lineTop: NaN,      // the line the page last scrolled to
        scrollTimer: 0,
        horizontalFrame: 0,
        horizontalTarget: NaN,
        turnTimer: 0,      // for a jump that has been announced
        handsOff: 0,       // the page doesn't scroll by itself before this moment (performance.now())
        picking: false,
        marks: null,       // {first, last}
        repeat: null       // {from, to}
    };

    // alphaTab shows a new position two screen refreshes after hearing about it, so it hears about
    // each beat this much early (in seconds) and the note lights up as it sounds.
    var LEAD = 0.03;

    // The traveling line may be this far beside a note when it sounds, about half a fret number (at
    // scale 1), and changes its speed over this long before and after (in seconds).
    var REACH = 5, EASE = 0.2;

    // What is moved now shows on the screen about this much later (in seconds).
    var SHOWN = 0.02;

    // Redraws per second of the traveling line in calm motion.
    var CALM_STEPS = 15;

    // How much larger the music is drawn while it plays, when there is room.
    var CLOSE_UP = 1.7;

    // Space left and right of the music, and what stays free above the line being played.
    var PADDING = 10;
    var HEADROOM = 24;

    // How much height the tempo takes above the first line, at scale 1.
    var TEMPO_MARK = 26;

    // How long the page waits before it scrolls again after the reader scrolled by hand (ms).
    var HANDS_ON = 3000;

    // A next line that isn't in view can be read from halfway through the last note of this one, or
    // at least and at most so many seconds before it starts. Scrolling there takes a moment too.
    var AHEAD_LEAST = 0.3, AHEAD_MOST = 0.8, SCROLLING = 0.25;

    // The app may take this long (in seconds) to go back at the end of what repeats. RepeatSpan has
    // the same number.
    var GRACE = 0.5;

    function post(message) {
        var handlers = window.webkit && window.webkit.messageHandlers;
        if (handlers && handlers.score) {
            handlers.score.postMessage(message);
        } else if (window.ScoreBridge && typeof window.ScoreBridge.onMessage === 'function') {
            window.ScoreBridge.onMessage(message);
        }
    }

    window.addEventListener('error', function (event) {
        post({ type: 'error', message: String(event.message || event) });
    });

    function showMessage(text) {
        var element = document.getElementById('message');
        element.textContent = text || '';
        element.hidden = !text;
    }

    // MARK: - Score model

    // How each playing technique is written. `from` is the note before on the same string.
    var TECHNIQUES = {
        legato: function (note, beat, from) { if (from) from.isHammerPullOrigin = true; },
        slide: function (note, beat, from) { if (from) from.slideOutType = model.SlideOutType.Legato; },
        tap: function (note, beat) { beat.tap = true; },
        hammer: function (note) { note.isLeftHandTapped = true; },
        bend: function (note) { bend(note, [[0, 0], [20, 4], [60, 4]]); },
        halfBend: function (note) { bend(note, [[0, 0], [20, 2], [60, 2]]); },
        bendRelease: function (note) { bend(note, [[0, 0], [15, 4], [35, 4], [50, 0], [60, 0]]); },
        halfBendRelease: function (note) { bend(note, [[0, 0], [15, 2], [35, 2], [50, 0], [60, 0]]); },
        preBendRelease: function (note) { bend(note, [[0, 4], [20, 4], [50, 0], [60, 0]]); },
        halfPreBendRelease: function (note) { bend(note, [[0, 2], [20, 2], [50, 0], [60, 0]]); },
        wideBend: function (note) { bend(note, [[0, 0], [20, 6], [60, 6]]); },
        wideBendRelease: function (note) { bend(note, [[0, 0], [15, 6], [35, 6], [50, 0], [60, 0]]); },
        vibrato: function (note) { note.vibrato = model.VibratoType.Slight; },
        palmMute: function (note) { note.isPalmMute = true; },
        dead: function (note) { note.isDead = true; },
        harmonic: function (note) {
            note.harmonicType = model.HarmonicType.Natural;
            note.harmonicValue = note.fret;
        },
        accent: function (note) {
            note.accentuated = model.AccentuationType.Normal;
            // The tab has no sign for accents, so its number stands out instead.
            note.style = new model.NoteStyle();
            note.style.colors.set(model.NoteSubElement.GuitarTabFretNumber, model.Color.fromJson(ACCENT));
        },
        letRing: function (note) { note.isLetRing = true; }
    };

    // Beams join the notes of one group (7/8 as 2+2+3). Every bar says so, because alphaTab carries
    // the last bar's groups on into bars that don't.
    function beaming(meter, groups) {
        var unit = Math.max(8, meter[1]);
        return model.BeamingRules.createSimple(meter[0], meter[1], unit, groups.map(function (count) {
            return count * unit / meter[1];
        }));
    }

    // Writes a chord's name above the staff. Short names get some room on both sides: that way they
    // stand above the stem of the note as well, like longer ones.
    function nameChord(beat, name, staff) {
        if (!staff.hasChord(name)) {
            var chord = new model.Chord();
            var room = name.length < 3 ? '\u00a0\u00a0\u00a0' : '';
            chord.name = room + name + room;
            chord.showDiagram = false;
            chord.showFingering = false;
            staff.addChord(name, chord);
        }
        beat.chordId = name;
    }

    // Points of a bend: where in the note (0 to 60) and how far, in quarter tones.
    function bend(note, points) {
        points.forEach(function (point) { note.addBendPoint(new model.BendPoint(point[0], point[1])); });
    }

    function buildScore(doc, settings) {
        var score = new model.Score();
        score.title = doc.title || '';

        var track = new model.Track();
        track.name = 'Guitar';
        track.shortName = 'Gtr.';
        score.addTrack(track);
        track.ensureStaveCount(1);
        var staff = track.staves[0];
        staff.stringTuning = new model.Tuning(doc.tuningName || 'Guitar Standard Tuning', doc.tuning.slice(), !doc.tuningName);
        // The last note on every string: hammer-ons, pull-offs and slides start there.
        var lastOnString = {};

        var isOdd = doc.bars.some(function (barDoc) { return barDoc.meter && barDoc.meter[1] !== 4; });
        var keySignature = Math.max(-7, Math.min(7, doc.keyFifths | 0));
        var keyType = doc.keyMinor ? model.KeySignatureType.Minor : model.KeySignatureType.Major;
        // The note just below the home note of a minor key is written as a sharp: C♯ in D minor, B♯ in
        // C♯ minor. alphaTab would write D♭ and C.
        var leadingNote = doc.keyMinor ? (((keySignature * 7 + 8) % 12) + 12) % 12 : -1;

        doc.bars.forEach(function (barDoc, index) {
            var master = new model.MasterBar();
            master.timeSignatureNumerator = barDoc.meter ? barDoc.meter[0] : doc.beatsPerBar;
            master.timeSignatureDenominator = barDoc.meter ? barDoc.meter[1] : doc.beatUnit || 4;
            if (isOdd) {
                var beats = Array(master.timeSignatureNumerator).fill(1);
                master.beamingRules = beaming(barDoc.meter, barDoc.meter[1] === 4 ? beats : barDoc.groups || beats);
            }
            // Swung eighth notes are written even, with a sign at the start that says so.
            if (doc.feel === 'swing') master.tripletFeel = model.TripletFeel.Triplet8th;
            if (index === 0) {
                master.tempoAutomations.push(model.Automation.buildTempoAutomation(false, 0, doc.tempo, 2));
            }
            score.addMasterBar(master);

            var bar = new model.Bar();
            // Guitar music is written an octave above how it sounds: treble clef with an 8 below.
            bar.clef = model.Clef.G2;
            bar.clefOttava = model.Ottavia._8vb;
            bar.keySignature = keySignature;
            bar.keySignatureType = keyType;
            staff.addBar(bar);

            var voice = new model.Voice();
            bar.addVoice(voice);
            barDoc.beats.forEach(function (beatDoc) {
                var beat = new model.Beat();
                beat.duration = beatDoc.duration;
                beat.dots = beatDoc.dots;
                if (beatDoc.tuplet) {
                    beat.tupletNumerator = beatDoc.tuplet[0];
                    beat.tupletDenominator = beatDoc.tuplet[1];
                }
                if (beatDoc.chord) nameChord(beat, beatDoc.chord, staff);
                if (beatDoc.pick) beat.pickStroke = beatDoc.pick === 'up' ? model.PickStroke.Up : model.PickStroke.Down;
                if (!beatDoc.rest) {
                    beatDoc.notes.forEach(function (noteDoc) {
                        var note = new model.Note();
                        note.string = noteDoc.string;
                        note.fret = noteDoc.fret;
                        note.isTieDestination = !!noteDoc.tied;
                        if (noteDoc.midi % 12 === leadingNote) note.accidentalMode = model.NoteAccidentalMode.ForceSharp;
                        beat.addNote(note);
                        (noteDoc.technique || []).forEach(function (name) {
                            if (TECHNIQUES[name]) TECHNIQUES[name](note, beat, lastOnString[note.string]);
                        });
                        lastOnString[note.string] = note;
                    });
                }
                voice.addBeat(beat);
            });
            if (voice.beats.length === 0) {
                var rest = new model.Beat();
                rest.duration = model.Duration.Whole;
                voice.addBeat(rest);
            }
        });

        score.finish(settings);
        // Another tuning is written string by string. Its name would run into the first line, and the
        // app shows it anyway.
        if (doc.tuningName) staff.stringTuning.name = '';
        score.applyFlatSyncPoints(syncPoints(doc));
        state.moments = moments(doc, staff);
        return score;
    }

    // The song time and alphaTab's own position (tick) of every written beat, in order.
    function moments(doc, staff) {
        var list = [];
        doc.bars.forEach(function (barDoc, barIndex) {
            var beats = staff.bars[barIndex].voices[0].beats;
            barDoc.beats.forEach(function (beatDoc, beatIndex) {
                list.push({ time: beatDoc.time, tick: beats[beatIndex].absolutePlaybackStart, bar: barIndex, beat: beats[beatIndex] });
            });
        });
        // Then the music stops, and so does the cursor.
        list.push({ time: doc.bars[doc.bars.length - 1].end, tick: 0, bar: doc.bars.length - 1, end: true });
        return list;
    }

    // Roughly how wide a bar has to be at scale 1 for its notes and fret numbers not to touch.
    // alphaTab gives a beat room by the square root of its length, and squeezes a bar that doesn't
    // fit the line. Accidentals take extra room on the staff, though not in the tab.
    function widthNeeded(barDoc, inKey, tabOnly) {
        var room = 0, extra = 12, tightest = 0.6, seen = {};
        barDoc.beats.forEach(function (beat) {
            var sixteenths = 16 / beat.duration * (2 - Math.pow(0.5, beat.dots || 0));
            if (beat.tuplet) sixteenths *= beat.tuplet[1] / beat.tuplet[0];
            var own = 18.75 * Math.sqrt(sixteenths), digits = 1, sign = false;
            (beat.notes || []).forEach(function (note) {
                // Harmonics are written in brackets: <12>.
                var brackets = (note.technique || []).indexOf('harmonic') >= 0 ? 2 : 0;
                digits = Math.max(digits, String(note.fret).length + brackets);
                if (!tabOnly && !note.tied && !inKey[note.midi % 12] && !seen[note.midi]) sign = seen[note.midi] = true;
            });
            room += own;
            if (sign) extra += 6;
            tightest = Math.max(tightest, (digits * 7.3 + (tabOnly ? 1.5 : 3)) / own);
        });
        return room * tightest + extra;
    }

    // The seven notes of the key, as a lookup by pitch class. Any other note gets an accidental.
    function notesInKey(fifths) {
        var inKey = {};
        for (var step = -1; step <= 5; step++) inKey[(((fifths + step) * 7) % 12 + 12) % 12] = true;
        return inKey;
    }

    function syncPoints(doc) {
        var points = [], shift = state.shift;
        doc.bars.forEach(function (barDoc, index) {
            barDoc.sync.forEach(function (point) {
                points.push({ barIndex: index, barPosition: point.ratio, barOccurence: 0,
                              millisecondOffset: (point.time + shift) * 1000 });
            });
        });
        var last = doc.bars.length - 1;
        if (last >= 0) {
            points.push({ barIndex: last, barPosition: 1, barOccurence: 0,
                          millisecondOffset: (doc.bars[last].end + shift) * 1000 });
        }
        return points;
    }

    // MARK: - alphaTab

    // alphaTab asks the "media" for these. The app owns playback, so seeks and play/pause
    // requests coming from alphaTab itself are ignored; taps are handled in onTap.
    var mediaHandler = {
        get backingTrackDuration() { return state.doc ? (state.doc.duration + state.shift) * 1000 : 0; },
        get playbackRate() { return state.rate; },
        set playbackRate(value) {},
        get masterVolume() { return 1; },
        set masterVolume(value) {},
        seekTo: function () {},
        play: function () {},
        pause: function () {}
    };

    // alphaTab only marks the bar being played; the line that travels over the notes is ours.
    var cursorHandler = {
        onAttach: function () {},
        onDetach: function () {},
        placeBarCursor: function (cursor, beatBounds) {
            var bar = beatBounds.barBounds.masterBarBounds.visualBounds;
            cursor.setBounds(bar.x, bar.y, bar.w, bar.h);
        },
        placeBeatCursor: function (cursor) { traveler.meet(cursor); },
        transitionBeatCursor: function (cursor) { traveler.meet(cursor); }
    };

    // The tab-only view draws note stems and beams under the tab so the rhythm stays readable.
    // Chord names get some air between them and the signs below.
    function applyView(settings) {
        var named = !!state.doc && state.doc.bars.some(function (bar) {
            return bar.beats.some(function (beat) { return beat.chord; });
        });
        settings.display.effectBandPaddingBottom = named ? 9 : 5;
        settings.display.staveProfile = PROFILES[state.view];
        settings.notation.rhythmMode = state.view === 'tab' ? at.TabRhythmMode.ShowWithBars : at.TabRhythmMode.Hidden;
    }

    // Sixteenth-note bars need room: phones get a smaller default size so a bar fits the width.
    function drawScale() {
        var width = document.documentElement.clientWidth || window.innerWidth || 390;
        var base = Math.max(0.72, Math.min(1, width / 480));
        var scale = base * state.zoom;
        if (state.closeUp) scale = closeUpScale(scale, width);
        return Math.round(scale * 100) / 100;
    }

    // As large as CLOSE_UP allows while the busiest bar still fits the width, and what comes next
    // stays in view: half of the next line, or on a low screen (a phone on its side) at least the
    // whole line being played. There the music may even have to get a little smaller.
    function closeUpScale(normal, width) {
        var scale = normal * CLOSE_UP, whole = Infinity;
        if (state.barWidth) scale = Math.min(scale, (width - 2 * PADDING) / state.barWidth);
        if (state.lineHeight) {
            var height = window.innerHeight;
            var withNext = (height - HEADROOM) / (state.lineHeight * 1.5 + 18);
            whole = (height - 4) / state.tallest;
            scale = Math.min(scale, withNext > normal * 1.2 ? withNext : whole);
        }
        // A hair larger isn't worth drawing everything again.
        return scale > normal * 1.08 ? scale : Math.min(normal, Math.max(whole, normal * 0.75));
    }

    // Learns from the score as drawn at its normal size how large it can get.
    function measure() {
        var lookup = bounds();
        if (!lookup || lookup.staffSystems.length === 0) return;
        var scale = state.api.settings.display.scale;
        var heights = lookup.staffSystems.map(function (line) { return line.visualBounds.h / scale; });
        // The tempo above the first line may disappear for once.
        if (heights.length > 1) heights[0] -= TEMPO_MARK;
        heights.sort(function (a, b) { return a - b; });
        // What most lines need, not the odd one with very high or low notes.
        state.lineHeight = heights[Math.floor((heights.length - 1) * 0.8)];
        state.tallest = Math.min(heights[heights.length - 1], state.lineHeight * 1.3);
        // Clef and key signature come on top of what the notes need. The first line has the time
        // signature as well, so the second is more typical.
        var line = lookup.staffSystems[Math.min(1, lookup.staffSystems.length - 1)];
        var beat = line.bars[0].bars[0].beats[0];
        var clef = beat ? (beat.onNotesX - line.bars[0].visualBounds.x) / scale : 0;
        var inKey = notesInKey(state.doc.keyFifths | 0);
        state.barWidth = clef + state.doc.bars.reduce(function (widest, bar) {
            return Math.max(widest, widthNeeded(bar, inKey, state.view === 'tab'));
        }, 0);
    }

    function makeSettings() {
        var settings = new at.Settings();
        settings.core.fontDirectory = 'font/';
        settings.core.useWorkers = false;
        settings.core.enableLazyLoading = true;
        settings.core.logLevel = at.LogLevel.Warning;

        // Practice follows one continuous row; the score scrolls sideways instead of wrapping
        // the next measure onto a lower system when zoomed in.
        settings.display.layoutMode = at.LayoutMode.Horizontal;
        settings.display.scale = drawScale();
        settings.display.padding = [PADDING, 16];
        settings.display.justifyLastSystem = false;
        var resources = settings.display.resources;
        Object.keys(COLORS).forEach(function (name) {
            resources[name] = model.Color.fromJson(COLORS[name]);
        });
        // Chord names are read from a distance.
        resources.elementFonts.set(at.NotationElement.EffectChordNames,
            new model.Font('Arial, sans-serif', 14, model.FontStyle.Plain, model.FontWeight.Bold));

        var elements = settings.notation.elements;
        [at.NotationElement.ScoreTitle, at.NotationElement.ScoreSubTitle, at.NotationElement.ScoreArtist,
         at.NotationElement.ScoreAlbum, at.NotationElement.ScoreWords, at.NotationElement.ScoreMusic,
         at.NotationElement.ScoreWordsAndMusic, at.NotationElement.ScoreCopyright,
         at.NotationElement.TrackNames, at.NotationElement.EffectDynamics].forEach(function (element) {
            elements.set(element, false);
        });
        applyView(settings);

        settings.player.playerMode = at.PlayerMode.EnabledExternalMedia;
        settings.player.enableCursor = true;
        settings.player.enableAnimatedBeatCursor = true;
        settings.player.enableElementHighlighting = true;
        settings.player.enableUserInteraction = true;
        settings.player.enableSeekToClick = false;
        settings.player.enablePlaybackRangeSelection = false;
        settings.player.scrollMode = at.ScrollMode.Continuous;
        settings.player.scrollElement = horizontalScroller() || scroller();
        return settings;
    }

    function ensureApi() {
        if (state.api) return state.api;
        var element = document.getElementById('score');
        var api = new at.AlphaTabApi(element, makeSettings());
        // Horizontal layout creates its own viewport. Give alphaTab and our cursor-follow code
        // the same scroll element so the active measure stays in view as the row moves sideways.
        configureHorizontalScrolling(api);
        api.error.on(function (error) {
            post({ type: 'error', message: String((error && error.message) || error) });
        });
        api.renderStarted.on(function () {
            state.rendered = false;
        });
        api.postRenderFinished.on(function () {
            state.rendered = true;
            // alphaTab can recreate its viewport when it renders or changes scale. Rebind the
            // player to the current element rather than retaining a detached scroll container.
            configureHorizontalScrolling(api);
            showMessage('');
            if (!state.closeUp) measure();
            traveler.trace();
            drawMarks();
            // The lines have moved: go straight to the right one, without the page rolling there.
            var before = state.before;
            state.before = null;
            state.page = null;
            state.lineTop = NaN;
            if (state.playing) showLine(reading(currentTime()).line, 'auto');
            else if (before) showLine(lineOf(barNow()), 'auto');
            zoomFrom(before);
            post({ type: 'rendered', bars: state.doc ? state.doc.bars.length : 0 });
            refresh();
            updateCloseUp();
        });
        api.playerReady.on(function () {
            attachMedia();
            refresh();
        });
        element.addEventListener('click', onTap);
        ['touchstart', 'touchmove', 'wheel'].forEach(function (name) {
            window.addEventListener(name, function () { state.handsOff = performance.now() + HANDS_ON; }, { passive: true });
        });
        api.customCursorHandler = cursorHandler;
        api.customScrollHandler = scrollHandler;
        state.api = api;
        attachMedia();
        return api;
    }

    function attachMedia() {
        var player = state.api && state.api.player;
        var output = player && player.output;
        if (output && output.handler !== mediaHandler) output.handler = mediaHandler;
        return output;
    }

    // MARK: - Where things are

    function scroller() { return document.scrollingElement || document.documentElement; }

    // Horizontal alphaTab layout scrolls inside its own viewport, not the document. Keep this
    // separate from scroller(), which is still responsible for vertical page positioning.
    function horizontalScroller() {
        return document.getElementById('score-viewport');
    }

    function configureHorizontalScrolling(api) {
        var viewport = horizontalScroller();
        if (!api || !viewport) return false;
        // Set this before AlphaTabApi is constructed. AlphaTab caches its scroll container,
        // so changing scrollElement after initialization does not replace the cached element.
        if (api.settings.player.scrollElement !== viewport) return false;
        return true;
    }

    function bounds() {
        return state.api && state.rendered && state.api.renderer ? state.api.renderer.boundsLookup : null;
    }

    function barBounds(index) {
        var lookup = bounds();
        return lookup ? lookup.findMasterBarByIndex(index) : null;
    }

    // The line of the drawn score that holds a bar.
    function lineOf(index) {
        var bar = barBounds(index);
        return bar && bar.staffSystemBounds;
    }

    // The bar being played at `time`, or waiting to be.
    function barAtTime(time) {
        var moment = state.moments[Math.max(0, momentAt(time))];
        return moment ? moment.bar : 0;
    }

    function barNow() { return barAtTime(currentTime()); }

    // The bar at a place in the drawn score, or -1 between the lines.
    function barAt(x, y) {
        var lookup = bounds(), found = -1;
        (lookup ? lookup.staffSystems : []).forEach(function (line) {
            var box = line.visualBounds;
            if (y < box.y - 8 || y > box.y + box.h + 8) return;
            line.bars.forEach(function (bar) {
                // Left of the first bar still counts as the first bar, and so on.
                if (found < 0 || bar.visualBounds.x <= x) found = bar.index;
            });
        });
        return found;
    }

    // MARK: - Scrolling
    //
    // The line being played goes to the top, so what comes next is in view below it. Where the next
    // line doesn't fit (a phone on its side), the page turns just before the music gets there.

    var calmMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    // Measured once after drawing: asking on every beat makes the browser work out the whole page.
    function page() {
        if (!state.page) {
            state.page = { top: document.getElementById('score').offsetTop, height: scroller().scrollHeight };
        }
        return state.page;
    }

    // Where the page has to be to show `line` at the top.
    function topFor(line) {
        var box = line.visualBounds;
        // A line that fills the screen sits in the middle of it. If one doesn't fit after all, its lower
        // end counts: that is where the tab is.
        var room = window.innerHeight - box.h;
        var above = room >= 0 ? Math.min(HEADROOM, room / 2) : room;
        var top = Math.max(0, page().top + box.y - above);
        return Math.round(Math.min(top, page().height - window.innerHeight));
    }

    function showLine(line, behavior) {
        if (!line) return;
        if (state.horizontal) {
            configureHorizontalScrolling(state.api);
            var activeBar = barBounds(barNow());
            var viewport = horizontalScroller();
            if (activeBar && viewport) {
                // Compare the active bar's rendered bounds with the visible content window.
                var box = activeBar.visualBounds;
                var left = viewport.scrollLeft;
                var width = viewport.clientWidth || window.innerWidth;
                // Start panning before the current bar reaches the edge. Keeping the
                // active bar near the left fifth leaves substantially more of the
                // upcoming measure visible while it is still being played.
                var barRight = box.x + box.w;
                var target = state.horizontalTarget;
                if (!Number.isFinite(target)) target = left;
                if (barRight > left + width * 0.66 || box.x < left + width * 0.08) {
                    target = Math.max(0, box.x - width * 0.16);
                }
                state.horizontalTarget = target;
                if (Math.abs(target - left) > 1 && !state.horizontalFrame) {
                    var pan = function () {
                        var current = viewport.scrollLeft;
                        var remaining = state.horizontalTarget - current;
                        if (Math.abs(remaining) < 0.65) {
                            viewport.scrollLeft = state.horizontalTarget;
                            state.horizontalFrame = 0;
                            return;
                        }
                        // Exponential ease follows a moving target without restarting
                        // native smooth-scroll animations on every beat. It cannot overshoot,
                        // which removes the visible spring-back at measure boundaries.
                        viewport.scrollLeft = current + remaining * 0.18;
                        state.horizontalFrame = window.requestAnimationFrame(pan);
                    };
                    state.horizontalFrame = window.requestAnimationFrame(pan);
                }
            }
            return;
        }
        var top = topFor(line);
        if (top === state.lineTop) return;
        state.lineTop = top;
        // Rolling past half the song is no help to anyone.
        var far = Math.abs(top - scroller().scrollTop) > 3 * window.innerHeight;
        scroller().scrollTo({ top: top, behavior: calmMotion || far ? 'auto' : behavior });
        // A smooth scroll can get lost when another one is still under way: make sure it arrived.
        window.clearTimeout(state.scrollTimer);
        state.scrollTimer = window.setTimeout(function () {
            var arrived = !(Math.abs(scroller().scrollTop - state.lineTop) > 2);
            if (!arrived && performance.now() >= state.handsOff) scroller().scrollTo({ top: state.lineTop, behavior: 'auto' });
        }, 600);
    }

    // Brings a line into view when it isn't.
    function reveal(line) {
        if (!line) return;
        var box = line.visualBounds, middle = page().top + box.y + box.h / 2 - scroller().scrollTop;
        if (middle > 0 && middle < window.innerHeight) return;
        state.lineTop = NaN;
        showLine(line, 'smooth');
    }

    // Whether all of `other` can be seen while `line` is at the top.
    function inViewWith(line, other) {
        var top = topFor(line), y = page().top + other.visualBounds.y;
        return y >= top && y + other.visualBounds.h * 0.95 <= top + window.innerHeight;
    }

    // When the music leaves the line it is on, and for which bar: the first of the next line, or the
    // one where it starts again. `length` is how long the last beat before that takes. Null when it
    // ends here.
    function wayOut(index) {
        var line = lineOf(state.moments[index].bar), repeat = state.repeat;
        for (var i = index; i < state.moments.length; i++) {
            var time = state.moments[i].time, next = state.moments[i + 1];
            if (repeat && time < repeat.to - 0.01 && !(next && next.time < repeat.to - 0.01)) {
                return { time: repeat.to, length: repeat.to - time, bar: barAtTime(repeat.from + 0.01) };
            }
            if (next && !next.end && lineOf(next.bar) !== line) {
                return { time: next.time, length: next.time - time, bar: next.bar };
            }
        }
        return null;
    }

    // The line that belongs at the top when the song is at `time`, and when that changes while the
    // music is still on this one (Infinity: it doesn't).
    function reading(time) {
        var index = Math.max(0, momentAt(time + LEAD * state.rate)), bar = state.moments[index].bar;
        var line = lineOf(bar), repeat = state.repeat, turn = Infinity;
        if (repeat && line) {
            // When all that repeats fits on the screen, the page can stay where it is.
            var first = barAtTime(repeat.from + 0.01), last = barAtTime(repeat.to - 0.01);
            if (bar >= first && bar <= last && inViewWith(lineOf(first), lineOf(last))) {
                return { line: lineOf(first), turn: turn };
            }
        }
        var out = line && wayOut(index), next = out && lineOf(out.bar);
        if (next && next !== line && !inViewWith(line, next)) {
            var ahead = Math.max(AHEAD_LEAST, Math.min(AHEAD_MOST, out.length / state.rate / 2));
            turn = out.time - (ahead + SCROLLING) * state.rate;
            if (time > turn - 0.005) return { line: next, turn: Infinity };
        }
        return { line: line, turn: turn };
    }

    // Keeps the right line at the top while the song plays. Returns when to look again.
    function scrollAlong(time) {
        var now = reading(time);
        // Leave the page alone while the reader looks around, then catch up.
        if (performance.now() < state.handsOff) state.lineTop = NaN; else showLine(now.line, 'smooth');
        return now.turn;
    }

    // alphaTab would scroll by itself, but it doesn't look ahead.
    var scrollHandler = { forceScrollTo: function () {}, onBeatCursorUpdating: function () {} };
    if (window.Symbol && Symbol.dispose) scrollHandler[Symbol.dispose] = function () {};

    // MARK: - Close-up
    //
    // While the song plays the music is drawn larger, so the bar being played can be read from a
    // music stand. It is laid out again at the larger size instead of being magnified: each line
    // holds fewer bars, nothing is cut off at the sides, and the next line is still in view.

    function updateCloseUp() {
        window.clearTimeout(state.sizeTimer);
        var wanted = state.closeUpOn && state.playing && !state.picking;
        if (wanted === state.closeUp) return;
        if (wanted || state.picking || !state.closeUpOn) {
            setCloseUp(wanted);
        } else {
            // A short pause, or a jump, shouldn't make the page bounce.
            state.sizeTimer = window.setTimeout(function () { setCloseUp(false); }, 700);
        }
    }

    function setCloseUp(closeUp) {
        // While the score is being drawn, wait: it calls updateCloseUp when it is done.
        if (!state.rendered) return;
        state.closeUp = closeUp;
        redraw(true);
    }

    // Draws the score again if it should have another size now. `zooming`: show the change as one
    // smooth motion.
    function redraw(zooming) {
        var api = state.api;
        if (!api || !state.doc) return;
        var scale = drawScale();
        if (scale === api.settings.display.scale) return;
        state.before = zooming && !calmMotion ? spot() : null;
        if (state.before) state.before.picture = picture();
        api.settings.display.scale = scale;
        api.updateSettings();
        api.render();
    }

    // Where the bar being played is on the screen.
    function spot() {
        var bar = barBounds(barNow());
        if (!bar) return null;
        var box = state.api.canvasElement.element.getBoundingClientRect();
        return { x: box.left + bar.visualBounds.x, y: box.top + bar.visualBounds.y, scale: state.api.settings.display.scale };
    }

    // A copy of the score as it looks now, lying exactly over it: only the lines on the screen,
    // with the cursor where it is.
    function picture() {
        var score = document.getElementById('score'), box = score.getBoundingClientRect();
        var surface = state.api.canvasElement.element;
        var copy = document.createElement('div');
        copy.className = 'picture';
        copy.style.left = box.left + 'px';
        copy.style.top = box.top + 'px';
        copy.style.width = box.width + 'px';
        Array.prototype.forEach.call(score.children, function (layer) {
            var twin = layer.cloneNode(layer !== surface);
            Array.prototype.forEach.call(layer.children, function (part, index) {
                if (layer === surface) {
                    var place = part.getBoundingClientRect();
                    if (place.bottom > 0 && place.top < window.innerHeight) twin.appendChild(part.cloneNode(true));
                } else {
                    // The cursor may be halfway to the next note.
                    twin.children[index].style.transition = 'none';
                    twin.children[index].style.transform = window.getComputedStyle(part).transform;
                }
            });
            copy.appendChild(twin);
        });
        return copy;
    }

    // Lets the new drawing grow (or shrink) out of the old one, with the bar being played as the
    // fixed point, while the old one fades away over it.
    function zoomFrom(before) {
        var after = before && spot(), element = document.getElementById('score');
        if (!after || !element.animate) return;
        var ratio = before.scale / after.scale;
        // Filled backwards: the first keyframe also holds for the moment before the motion gets going.
        var timing = { duration: 380, easing: 'cubic-bezier(0.3, 0.1, 0.2, 1)', fill: 'backwards' };
        // The transform that puts the point `from` of `node` at `to`, at `scale` times its size.
        function moved(node, from, to, scale) {
            var box = node.getBoundingClientRect();
            node.style.transformOrigin = '0 0';
            return 'translate(' + (to.x - box.left - scale * (from.x - box.left)) + 'px, '
                + (to.y - box.top - scale * (from.y - box.top)) + 'px) scale(' + scale + ')';
        }
        element.animate([
            { transform: moved(element, after, before, ratio), opacity: 0 },
            { opacity: 1, offset: 0.7 },
            { transform: 'none', opacity: 1 }
        ], timing);
        var old = before.picture;
        document.body.appendChild(old);
        old.animate([
            { transform: 'none', opacity: 1 },
            { opacity: 0, offset: 0.7 },
            { transform: moved(old, before, after, 1 / ratio), opacity: 0 }
        ], timing);
        window.setTimeout(function () { old.remove(); }, timing.duration);
    }

    // MARK: - Repeating bars

    // Frames the bars that repeat, line by line. The frame lies behind the notes.
    function drawMarks() {
        var element = document.getElementById('score');
        var holder = element.querySelector('.repeat-marks');
        if (!holder) {
            holder = document.createElement('div');
            holder.className = 'repeat-marks';
            element.insertBefore(holder, element.firstChild);
        }
        holder.textContent = '';
        var lookup = bounds(), marked = state.marks;
        if (!lookup || !marked) return;
        lookup.staffSystems.forEach(function (line) {
            var bars = line.bars.filter(function (bar) { return bar.index >= marked.first && bar.index <= marked.last; });
            if (bars.length === 0) return;
            var left = bars[0].visualBounds, right = bars[bars.length - 1].visualBounds;
            var mark = document.createElement('div');
            // Open at the side where the marked bars go on in another line.
            mark.className = 'repeat-mark'
                + (bars[0].index === marked.first ? ' starts' : '')
                + (bars[bars.length - 1].index === marked.last ? ' ends' : '');
            mark.style.left = left.x + 'px';
            mark.style.top = (left.y - 4) + 'px';
            mark.style.width = (right.x + right.w - left.x) + 'px';
            mark.style.height = (left.h + 8) + 'px';
            holder.appendChild(mark);
        });
    }

    // MARK: - The traveling line
    //
    // It is over every note when the note sounds. Notes aren't spaced evenly, though: four sixteenths
    // take twice the room of the quarter note they are as long as, and bar lines, sharps and clefs
    // push notes apart. Going straight from note to note, the line would lurch. So its way over a line
    // of music is worked out as a whole: as straight as it can be while it still meets every note, with
    // changes of speed spread over a moment. The browser gets it as a single animation, which stays
    // smooth however busy the page is.

    var traveler = {
        cursor: null,      // alphaTab's element for it
        look: '',          // its transform, but for the place
        animation: null,
        path: null,        // the line of music it is on
        limit: Infinity,
        timer: 0,

        meet: function (cursor) {
            if (cursor === this.cursor) return;
            this.cursor = cursor;
            this.path = null;
            this.go();
        },

        // Works out the ways over the lines of music as they are drawn now.
        trace: function () {
            var lookup = bounds(), paths = [], path = null, scale = state.api.settings.display.scale;
            if (!lookup) return;
            state.moments.forEach(function (moment, index) {
                var line = lineOf(moment.bar);
                if (moment.end || !line) return;
                var box = lookup.findBeat(moment.beat), bar = barBounds(moment.bar).visualBounds;
                if (!box) return;
                if (!path || path.line !== line) {
                    path = { line: line, y: bar.y, height: bar.h, times: [], places: [], first: index };
                    paths.push(path);
                }
                path.times.push(moment.time);
                path.places.push(box.onNotesX);
                // It leaves the line at the end of its last bar, when the next note starts.
                path.leaves = state.moments[index + 1].time;
                path.edge = bar.x + bar.w;
            });
            paths.forEach(function (path) {
                path.times.push(path.leaves);
                path.places.push(Math.max(path.edge, path.places[path.places.length - 1]));
                var way = straightened(path.times, path.places, REACH * scale), ease = EASE;
                // Where notes follow each other quickly after a big gap, less easing keeps it on them.
                do {
                    path.steps = eased(way.times, way.places, ease);
                    ease *= 0.6;
                } while (ease > 0.03 && path.places.some(function (place, index) {
                    return index < path.places.length - 1 && Math.abs(placeOn(path, path.times[index]) - place) > 2.2 * REACH * scale;
                }));
            });
            state.paths = paths;
            this.path = null;
        },

        // The way that holds a time, or the nearest.
        pathAt: function (time) {
            var found = state.paths[0];
            state.paths.forEach(function (path) { if (path.times[0] <= time) found = path; });
            return found;
        },

        // Puts the line where it belongs and sets it off if the song plays. Cheap to call when nothing
        // has changed.
        go: function () {
            if (!this.cursor || !state.rendered || state.paths.length === 0) return;
            var now = currentTime(), lead = SHOWN * state.rate, repeat = state.repeat;
            var limit = repeat && now < repeat.to + GRACE ? repeat.to : Infinity;
            var time = state.playing ? Math.min(now + LEAD * state.rate, limit - 0.001) : now;
            var path = this.pathAt(time);
            if (!state.playing || state.motion !== 'glide' || !this.cursor.element.animate) {
                this.rest();
                this.stand(path, state.playing ? now + lead : now, limit);
                if (state.playing && state.motion !== 'step') {
                    this.timer = window.setTimeout(function () { traveler.go(); }, 1000 / CALM_STEPS);
                }
                return;
            }
            var length = path.steps[path.steps.length - 1].time - path.steps[0].time;
            var due = (now + lead - path.steps[0].time) / state.rate * 1000;
            if (this.animation && this.path === path && this.limit === limit && this.rate === state.rate) {
                // On its way already: only see that it is in time.
                if (Math.abs(this.animation.currentTime - due) > 12) this.animation.currentTime = due;
                return;
            }
            this.stand(path, now + lead, limit);
            this.rest();
            this.path = path;
            this.limit = limit;
            this.rate = state.rate;
            this.animation = this.cursor.element.animate(path.steps.map(function (step) {
                var stop = step.time > limit ? placeOn(path, limit) : step.place;
                return { transform: traveler.at(stop), offset: (step.time - path.steps[0].time) / length };
            }), { duration: length / state.rate * 1000, fill: 'both' });
            this.animation.currentTime = due;
        },

        // Stops where it is.
        rest: function () {
            window.clearTimeout(this.timer);
            if (this.animation) this.animation.cancel();
            this.animation = null;
            this.path = null;
        },

        stand: function (path, time, limit) {
            var element = this.cursor.element, place = placeOn(path, Math.min(time, limit));
            if (state.motion === 'step') {
                // On the last note that has started.
                var index = path.times.length - 2;
                while (index > 0 && path.times[index] > time + 0.001) index--;
                place = path.places[index];
            }
            this.cursor.transitionToX(0, place);
            this.cursor.setBounds(place, path.y, 1, path.height);
            this.look = element.style.transform;
        },

        at: function (place) { return this.look.replace(/^translate\([^,]*,/, 'translate(' + place.toFixed(2) + 'px,'); }
    };

    // The straightest way that is within `reach` of every place on time, like a string pulled tight: it
    // only bends where it has to. It starts at the first place. The last one is the edge of the page: on
    // its way there the line keeps its speed, and may be anywhere after the last note when it is time to
    // go on below.
    function straightened(times, places, reach) {
        var last = times.length - 1, way = { times: [times[0]], places: [places[0]] };
        var from = 0, at = places[0], speed = NaN;
        function highest(i) { return i === last ? places[last] : places[i] + reach; }
        function lowest(i) { return i === last ? places[last - 1] : places[i] - reach; }
        while (from < last) {
            // The fastest and the slowest way on from here, and the places that set them.
            var most = Infinity, least = -Infinity, high = last, low = last, bend = -1, next = 0;
            for (var i = from + 1; i <= last && bend < 0; i++) {
                var time = Math.max(1e-6, times[i] - times[from]);
                var up = (highest(i) - at) / time, down = (lowest(i) - at) / time;
                if (down > most) {
                    bend = high;
                    next = highest(high);
                } else if (up < least) {
                    bend = low;
                    next = lowest(low);
                } else {
                    if (up <= most) { most = up; high = i; }
                    if (down >= least) { least = down; low = i; }
                }
            }
            if (bend < 0) {
                bend = last;
                next = at + (isNaN(speed) ? (least + most) / 2 : Math.max(least, Math.min(most, speed))) * (times[last] - times[from]);
            }
            speed = (next - at) / Math.max(1e-6, times[bend] - times[from]);
            from = bend;
            at = next;
            way.times.push(times[from]);
            way.places.push(at);
        }
        return way;
    }

    // From straight stretches between notes to a way without sudden changes of speed: the average place
    // over a moment before and after. Returns {time, place} close enough together to go straight.
    function eased(times, places, ease) {
        var first = times[0], last = times[times.length - 1];
        ease = Math.min(ease, (last - first) / 2);
        function straight(time) {
            // Beyond the ends it goes on as if mirrored, so both ends stay where they are.
            if (time < first) return 2 * places[0] - straight(Math.min(last, 2 * first - time));
            if (time > last) return 2 * places[places.length - 1] - straight(Math.max(first, 2 * last - time));
            var low = 0, high = times.length - 1;
            while (high - low > 1) {
                var middle = (low + high) >> 1;
                if (times[middle] <= time) low = middle; else high = middle;
            }
            var gap = times[high] - times[low];
            return places[low] + (places[high] - places[low]) * (gap > 0 ? (time - times[low]) / gap : 1);
        }
        var steps = [], count = Math.max(1, Math.ceil((last - first) / 0.05));
        for (var i = 0; i <= count; i++) {
            var time = first + (last - first) * i / count, sum = 0;
            for (var k = -8; k <= 8; k++) sum += straight(time + ease * k / 8) * (Math.abs(k) === 8 ? 0.5 : 1);
            steps.push({ time: time, place: sum / 16 });
        }
        // Leave out what lies on the way anyway.
        var kept = [steps[0]], from = 0;
        for (var to = 2; to < steps.length; to++) {
            var a = steps[from], b = steps[to], off = 0;
            for (var j = from + 1; j < to; j++) {
                var due = a.place + (b.place - a.place) * (steps[j].time - a.time) / (b.time - a.time);
                off = Math.max(off, Math.abs(due - steps[j].place));
            }
            if (off > 0.2) {
                from = to - 1;
                kept.push(steps[from]);
            }
        }
        kept.push(steps[steps.length - 1]);
        return kept;
    }

    // Where the traveling line is at a time on its way over a line of music.
    function placeOn(path, time) {
        var steps = path.steps, low = 0, high = steps.length - 1;
        if (time <= steps[0].time) return steps[0].place;
        if (time >= steps[high].time) return steps[high].place;
        while (high - low > 1) {
            var middle = (low + high) >> 1;
            if (steps[middle].time <= time) low = middle; else high = middle;
        }
        var a = steps[low], b = steps[high];
        return a.place + (b.place - a.place) * (time - a.time) / Math.max(1e-6, b.time - a.time);
    }

    // MARK: - Following playback
    //
    // alphaTab lights up the notes; all it needs from us is a nudge when the next beat starts. The page
    // sleeps in between rather than waking up on every screen refresh, which matters over a long
    // practice on a phone.

    function currentTime() {
        if (!state.playing) return state.anchorTime;
        return state.anchorTime + Math.max(0, performance.now() - state.anchorStamp) / 1000 * state.rate;
    }

    // Tells alphaTab the song is at `time` seconds. False when alphaTab isn't ready for it yet.
    function pushPosition(time) {
        var api = state.api;
        if (!api || !state.doc || !state.rendered) return false;
        var output = attachMedia();
        if (!output || typeof output.updatePosition !== 'function') return false;

        var ms = time * 1000;
        var inside = ms >= state.startMs && ms < state.endMs - 30;
        var ready = true;
        // alphaTab only lights up notes and scrolls while it believes it is playing.
        if (state.playing && inside) {
            if (api.playerState !== 1) {
                if (api.isReadyForPlayback) api.play(); else ready = false;
            }
        } else if (api.playerState === 1) {
            api.pause();
        }
        output.updatePosition(Math.max(state.startMs, Math.min(ms, state.endMs - 30)) + state.shift * 1000);
        return ready;
    }

    // The last beat that has started by `time`, or -1 before the first.
    function momentAt(time) {
        var low = -1, high = state.moments.length - 1;
        while (low < high) {
            var middle = (low + high + 1) >> 1;
            if (state.moments[middle].time <= time) low = middle; else high = middle - 1;
        }
        return low;
    }

    // Brings alphaTab and the page up to date, then sleeps until the next beat is due.
    function follow() {
        window.clearTimeout(state.timer);
        state.timer = 0;
        // While the score is being drawn there is nothing to follow; refresh() runs once it is done.
        if (!state.playing || !state.rendered || state.moments.length === 0) return;
        var now = currentTime(), lead = LEAD * state.rate, repeat = state.repeat;
        // At the end of what repeats the app goes back. Wait there, rather than start the next bar.
        var waiting = !!repeat && now + lead >= repeat.to && now < repeat.to + GRACE;
        var index = momentAt(waiting ? repeat.to - 0.01 : now + lead);
        var wait = 1000;
        if (index !== state.moment) {
            if (pushMoment(index, waiting ? 0 : now)) {
                state.moment = index;
                state.retries = 0;
            } else {
                state.retries += 1;
                wait = Math.min(250, 8 * state.retries);
            }
        }
        traveler.go();
        var next = state.moments[index + 1];
        var due = waiting ? repeat.to + GRACE : Math.min(next ? next.time - lead : Infinity, scrollAlong(now));
        if (due === Infinity && index === state.moment) return;   // the score is over, though the song may play on
        state.timer = window.setTimeout(follow, Math.max(1, Math.min(wait, (due - now) / state.rate * 1000)));
    }

    // Moves alphaTab onto a beat; false if it didn't get there and needs another nudge.
    function pushMoment(index, now) {
        var moment = state.moments[index];
        if (!moment) return pushPosition(now);
        // A touch past the beat's start, so rounding can't leave alphaTab on the one before.
        if (!pushPosition(Math.max(now, moment.time + 0.002))) return false;
        return index === state.moments.length - 1 || state.api.tickPosition >= moment.tick;
    }

    // Shows the current position again after a jump, a change of speed or a redraw.
    function refresh() {
        state.moment = NaN;
        state.retries = 0;
        if (state.playing) {
            follow();
        } else {
            window.clearTimeout(state.timer);
            state.timer = 0;
            pushPosition(state.anchorTime);
            traveler.go();
            reveal(lineOf(barNow()));
        }
    }

    function setRate(rate) {
        if (rate === state.rate) return;
        state.rate = rate;
        // Keeps alphaTab's cursor animation in step; the times we send are already song times.
        if (state.api && state.api.player) state.api.playbackSpeed = rate;
    }

    function onTap(event) {
        var api = state.api;
        if (!api || !state.doc || !state.rendered) return;
        var lookup = api.renderer && api.renderer.boundsLookup;
        var surface = api.canvasElement && api.canvasElement.element;
        if (!lookup || !surface) return;
        var rect = surface.getBoundingClientRect();
        var x = event.clientX - rect.left, y = event.clientY - rect.top;
        if (state.picking) {
            var index = barAt(x, y);
            if (index >= 0) post({ type: 'bar', index: index });
            return;
        }
        var beat = lookup.getBeatAtPos(x, y);
        if (!beat) return;
        var barDoc = state.doc.bars[beat.voice.bar.index];
        var beatDoc = barDoc && barDoc.beats[beat.index];
        if (!beatDoc) return;
        // Jump straight away; the app confirms with its next sync.
        state.anchorTime = beatDoc.time;
        state.anchorStamp = performance.now();
        refresh();
        post({ type: 'seek', time: beatDoc.time });
    }

    // MARK: - Bridge

    window.ScoreBridge = {
        load: function (doc, options) {
            options = options || {};
            if (typeof doc === 'string') doc = JSON.parse(doc);
            if (!doc || !doc.bars || doc.bars.length === 0) {
                showMessage('No notes to show yet.');
                return;
            }
            if (options.view && PROFILES[options.view] !== undefined) state.view = options.view;
            if (options.zoom > 0) state.zoom = options.zoom;
            window.clearTimeout(state.turnTimer);
            state.doc = doc;
            state.startMs = doc.bars[0].start * 1000;
            state.endMs = doc.bars[doc.bars.length - 1].end * 1000;
            // The first bar of a song that starts with an upbeat may begin before the recording.
            state.shift = Math.max(0, -doc.bars[0].start);
            state.moments = [];
            state.paths = [];
            state.moment = NaN;
            state.marks = null;
            state.repeat = null;
            // Another score: draw it at its normal size first to see how large it can get.
            state.closeUp = false;
            state.lineHeight = 0;
            state.barWidth = 0;
            var api = ensureApi();
            applyView(api.settings);
            api.settings.display.scale = drawScale();
            api.updateSettings();
            attachMedia();
            api.renderScore(buildScore(doc, api.settings), [0]);
        },

        setView: function (view) {
            if (PROFILES[view] === undefined || view === state.view) return;
            state.view = view;
            var api = state.api;
            if (!api || !state.doc) return;
            applyView(api.settings);
            // Lines have another height now: back to the normal size to measure them.
            state.closeUp = false;
            api.settings.display.scale = drawScale();
            api.updateSettings();
            api.render();
        },

        setZoom: function (zoom) {
            if (!(zoom > 0) || zoom === state.zoom) return;
            state.zoom = zoom;
            redraw(true);
        },

        sync: function (info) {
            info = info || {};
            var time = Number(info.time) || 0;
            var playing = !!info.playing;
            var rate = Number(info.rate) > 0 ? Number(info.rate) : 1;
            // `at` says when `time` is heard: a little ago (the report took a moment to get here),
            // or just ahead (the tracks start a moment after play is pressed).
            var now = performance.now();
            var age = info.at > 0 ? Math.max(-1000, Math.min(1000, Date.now() - info.at)) : 0;
            window.clearTimeout(state.turnTimer);
            var ahead = -age - LEAD * 1000, repeat = state.repeat;
            if (playing && state.playing && ahead > 5 && repeat && Math.abs(time - repeat.from) < 0.05) {
                // What repeats starts over in a moment. Until then the music goes on to its end.
                state.turnTimer = window.setTimeout(function () { window.ScoreBridge.sync(info); }, ahead);
                return;
            }
            var reported = time + Math.max(0, age) / 1000 * rate;
            var predicted = currentTime();
            if (playing && state.playing && rate === state.rate && Math.abs(predicted - reported) < 0.05) {
                // Still in step: ease out a small difference so the cursor doesn't stutter.
                if (Math.abs(predicted - reported) < 0.005) return;
                state.anchorTime = predicted + (reported - predicted) * 0.5;
                state.anchorStamp = now;
                follow();
                return;
            }
            // Play, pause, a jump or another speed: go straight to the reported time.
            state.anchorTime = time;
            state.anchorStamp = now - age;
            state.playing = playing;
            setRate(rate);
            // Something new to look at: show it even if the reader just scrolled.
            state.handsOff = 0;
            updateCloseUp();
            refresh();
        },

        setMotion: function (motion) {
            if (motion === state.motion) return;
            state.motion = motion;
            refresh();
        },

        setCloseUp: function (on) {
            state.closeUpOn = !!on;
            updateCloseUp();
        },

        setMarks: function (bars) {
            state.marks = bars && bars.last >= bars.first ? bars : null;
            drawMarks();
        },

        setRepeat: function (span) {
            state.repeat = span && span.to > span.from ? span : null;
            follow();
        },

        setPicking: function (on) {
            state.picking = !!on;
            document.body.classList.toggle('picking', state.picking);
            updateCloseUp();
        },

        // For debugging from Web Inspector and for tests.
        debugApi: function () { return state.api; },
        debugState: function () {
            var api = state.api;
            return {
                view: state.view,
                rendered: state.rendered,
                playing: state.playing,
                time: currentTime(),
                alphaTabPlaying: !!api && api.playerState === 1,
                tick: api ? api.tickPosition : 0,
                scale: api ? api.settings.display.scale : 0,
                closeUp: state.closeUp,
                bar: barNow(),
                paths: state.paths.map(function (path) {
                    return { times: path.times, places: path.places, steps: path.steps, y: path.y, height: path.height };
                }),
                scrollTop: scroller().scrollTop,
                lineTop: state.lineTop,
                lineHeight: state.lineHeight,
                barWidth: state.barWidth,
                highlighted: document.querySelectorAll('.at-highlight').length
            };
        }
    };

    // Turning the phone changes the width, and with it the size that fits best.
    var resizeTimer = 0;
    window.addEventListener('resize', function () {
        state.page = null;
        state.horizontalTarget = NaN;
        window.clearTimeout(resizeTimer);
        resizeTimer = window.setTimeout(function () {
            state.lineTop = NaN;
            redraw(false);
        }, 250);
    });

    if (!(window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.score)) {
        document.body.classList.add('standalone');
    }
    post({ type: 'ready' });
})();
