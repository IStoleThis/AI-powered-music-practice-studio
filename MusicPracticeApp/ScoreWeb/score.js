/*
 * Music Practice: sheet music and tab page.
 *
 * The app hands this page a ScoreDocument (see ScoreBuilder.swift) and its playback clock.
 * The page draws the score with alphaTab and moves alphaTab's cursor along with the app's
 * audio so the notes being played light up. alphaTab runs in "external media" mode: it makes
 * no sound and only follows the song times it is given. Each bar carries sync points that tie
 * its beats to times in the recording, so the cursor follows the real performance even when
 * the tempo drifts.
 *
 * App -> page (evaluateJavaScript):
 *   ScoreBridge.load(doc, {view, zoom})    draw a score
 *   ScoreBridge.setView('both'|'notation'|'tab')
 *   ScoreBridge.setZoom(number)            1 = default size for the screen width
 *   ScoreBridge.sync({time, playing, rate, at})
 *                                          playback clock, sent on every change and every few
 *                                          seconds; `at` (ms since 1970) is when `time` is heard
 *   ScoreBridge.setCalm(true)              cursor steps from note to note instead of gliding, so
 *                                          the screen is only redrawn when a note changes
 * Page -> app (window.webkit.messageHandlers.score):
 *   {type: 'ready'} {type: 'rendered'} {type: 'seek', time} {type: 'error', message}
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
        moments: [],       // when each written beat starts: {time, tick}, plus the end of the score
        moment: NaN,       // index of the one alphaTab was last told about
        retries: 0,
        timer: 0,
        calm: false
    };

    // alphaTab shows a new position two screen refreshes after hearing about it, so it hears about
    // each beat this much early (in seconds) and the note lights up as it sounds.
    var LEAD = 0.03;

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

    function buildScore(doc, settings) {
        var score = new model.Score();
        score.title = doc.title || '';

        var track = new model.Track();
        track.name = 'Guitar';
        track.shortName = 'Gtr.';
        score.addTrack(track);
        track.ensureStaveCount(1);
        var staff = track.staves[0];
        staff.stringTuning = new model.Tuning('Guitar Standard Tuning', doc.tuning.slice(), true);

        var keySignature = Math.max(-7, Math.min(7, doc.keyFifths | 0));
        var keyType = doc.keyMinor ? model.KeySignatureType.Minor : model.KeySignatureType.Major;

        doc.bars.forEach(function (barDoc, index) {
            var master = new model.MasterBar();
            master.timeSignatureNumerator = doc.beatsPerBar;
            master.timeSignatureDenominator = doc.beatUnit || 4;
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
                if (!beatDoc.rest) {
                    beatDoc.notes.forEach(function (noteDoc) {
                        var note = new model.Note();
                        note.string = noteDoc.string;
                        note.fret = noteDoc.fret;
                        note.isTieDestination = !!noteDoc.tied;
                        beat.addNote(note);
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
                list.push({ time: beatDoc.time, tick: beats[beatIndex].absolutePlaybackStart });
            });
        });
        // Then the music stops, and so does the cursor.
        list.push({ time: doc.bars[doc.bars.length - 1].end, tick: 0 });
        return list;
    }

    function syncPoints(doc) {
        var points = [];
        doc.bars.forEach(function (barDoc, index) {
            barDoc.sync.forEach(function (point) {
                points.push({ barIndex: index, barPosition: point.ratio, barOccurence: 0,
                              millisecondOffset: point.time * 1000 });
            });
        });
        var last = doc.bars.length - 1;
        if (last >= 0) {
            points.push({ barIndex: last, barPosition: 1, barOccurence: 0,
                          millisecondOffset: doc.bars[last].end * 1000 });
        }
        return points;
    }

    // MARK: - alphaTab

    // alphaTab asks the "media" for these. The app owns playback, so seeks and play/pause
    // requests coming from alphaTab itself are ignored; taps are handled in onTap.
    var mediaHandler = {
        get backingTrackDuration() { return state.doc ? state.doc.duration * 1000 : 0; },
        get playbackRate() { return state.rate; },
        set playbackRate(value) {},
        get masterVolume() { return 1; },
        set masterVolume(value) {},
        seekTo: function () {},
        play: function () {},
        pause: function () {}
    };

    // Moves alphaTab's cursors: gliding from note to note like its own handler does, or stepping in
    // calm mode.
    var cursorHandler = {
        onAttach: function () {},
        onDetach: function () {},
        placeBarCursor: function (cursor, beatBounds) {
            var bar = beatBounds.barBounds.masterBarBounds.visualBounds;
            cursor.setBounds(bar.x, bar.y, bar.w, bar.h);
        },
        placeBeatCursor: function (cursor, beatBounds, startX) {
            var bar = beatBounds.barBounds.masterBarBounds.visualBounds;
            var x = state.calm ? beatBounds.onNotesX : startX;
            cursor.transitionToX(0, x);
            cursor.setBounds(x, bar.y, 1, bar.h);
        },
        transitionBeatCursor: function (cursor, beatBounds, startX, nextX, duration, mode) {
            if (state.calm) {
                this.placeBeatCursor(cursor, beatBounds, startX);
                return;
            }
            // Aimed past the next note, so the cursor keeps moving should the next step come late.
            var reach = mode === at.midi.MidiTickLookupFindBeatResultCursorMode.ToNextBext ? 2 : 1;
            cursor.transitionToX(duration * reach, startX + (nextX - startX) * reach);
        }
    };

    // The tab-only view draws note stems and beams under the tab so the rhythm stays readable.
    function applyView(settings) {
        settings.display.staveProfile = PROFILES[state.view];
        settings.notation.rhythmMode = state.view === 'tab' ? at.TabRhythmMode.ShowWithBars : at.TabRhythmMode.Hidden;
    }

    // Sixteenth-note bars need room: phones get a smaller default size so a bar fits the width.
    function drawScale() {
        var width = document.documentElement.clientWidth || window.innerWidth || 390;
        var base = Math.max(0.72, Math.min(1, width / 480));
        return Math.round(base * state.zoom * 100) / 100;
    }

    function makeSettings() {
        var settings = new at.Settings();
        settings.core.fontDirectory = 'font/';
        settings.core.useWorkers = false;
        settings.core.enableLazyLoading = true;
        settings.core.logLevel = at.LogLevel.Warning;

        settings.display.layoutMode = at.LayoutMode.Page;
        settings.display.scale = drawScale();
        settings.display.padding = [10, 16];
        settings.display.justifyLastSystem = false;
        var resources = settings.display.resources;
        Object.keys(COLORS).forEach(function (name) {
            resources[name] = model.Color.fromJson(COLORS[name]);
        });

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
        settings.player.scrollElement = document.scrollingElement || document.documentElement;
        settings.player.scrollOffsetY = -24;
        settings.player.nativeBrowserSmoothScroll = true;
        return settings;
    }

    function ensureApi() {
        if (state.api) return state.api;
        var element = document.getElementById('score');
        var api = new at.AlphaTabApi(element, makeSettings());
        api.error.on(function (error) {
            post({ type: 'error', message: String((error && error.message) || error) });
        });
        api.renderStarted.on(function () {
            state.rendered = false;
        });
        api.postRenderFinished.on(function () {
            state.rendered = true;
            showMessage('');
            post({ type: 'rendered', bars: state.doc ? state.doc.bars.length : 0 });
            refresh();
        });
        api.playerReady.on(function () {
            attachMedia();
            refresh();
        });
        element.addEventListener('click', onTap);
        api.customCursorHandler = cursorHandler;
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

    // MARK: - Following playback
    //
    // alphaTab glides its cursor from beat to beat by itself (a CSS animation), so all it needs
    // from us is a nudge when the next beat starts. The page sleeps in between rather than waking
    // up on every screen refresh, which matters over a long practice on a phone.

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
        output.updatePosition(Math.max(state.startMs, Math.min(ms, state.endMs - 30)));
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

    // Brings alphaTab up to date, then sleeps until the next beat is due.
    function follow() {
        window.clearTimeout(state.timer);
        state.timer = 0;
        // While the score is being drawn there is nothing to follow; refresh() runs once it is done.
        if (!state.playing || !state.rendered || state.moments.length === 0) return;
        var now = currentTime();
        var ahead = now + LEAD * state.rate;
        var index = momentAt(ahead);
        var wait = 1000;
        if (index !== state.moment) {
            if (pushMoment(index, now)) {
                state.moment = index;
                state.retries = 0;
            } else {
                state.retries += 1;
                wait = Math.min(250, 8 * state.retries);
            }
        }
        var next = state.moments[index + 1];
        if (next) {
            wait = Math.min(wait, (next.time - ahead) / state.rate * 1000);
        } else if (index === state.moment) {
            return;   // the score is over, though the song may play on
        }
        state.timer = window.setTimeout(follow, Math.max(wait, 1));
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
        var beat = lookup.getBeatAtPos(event.clientX - rect.left, event.clientY - rect.top);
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
            state.doc = doc;
            state.startMs = doc.bars[0].start * 1000;
            state.endMs = doc.bars[doc.bars.length - 1].end * 1000;
            state.moments = [];
            state.moment = NaN;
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
            api.updateSettings();
            api.render();
        },

        setZoom: function (zoom) {
            if (!(zoom > 0) || zoom === state.zoom) return;
            state.zoom = zoom;
            var api = state.api;
            if (!api || !state.doc) return;
            api.settings.display.scale = drawScale();
            api.updateSettings();
            api.render();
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
            refresh();
        },

        setCalm: function (calm) {
            if (!!calm === state.calm) return;
            state.calm = !!calm;
            refresh();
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
                highlighted: document.querySelectorAll('.at-highlight').length
            };
        }
    };

    // Turning the phone changes the width, and with it the size that fits best.
    var resizeTimer = 0;
    window.addEventListener('resize', function () {
        window.clearTimeout(resizeTimer);
        resizeTimer = window.setTimeout(function () {
            var api = state.api;
            if (!api || !state.doc) return;
            var scale = drawScale();
            if (scale === api.settings.display.scale) return;
            api.settings.display.scale = scale;
            api.updateSettings();
            api.render();
        }, 250);
    });

    if (!(window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.score)) {
        document.body.classList.add('standalone');
    }
    post({ type: 'ready' });
})();
