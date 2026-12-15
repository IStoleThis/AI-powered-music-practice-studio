import Foundation

enum MusicXMLExporter {
    static func writeFile(for arrangement: SheetMusicArrangement, songTitle: String) throws -> URL {
        let xml = makeDocument(for: arrangement, songTitle: songTitle)
        let safeSong = safeFileComponent(songTitle)
        let name = "\(safeSong)-\(safeFileComponent(arrangement.instrument.title))-score.musicxml"
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MusicPracticeExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try Data(xml.utf8).write(to: url, options: .atomic)
        return url
    }

    static func makeDocument(for arrangement: SheetMusicArrangement, songTitle: String) -> String {
        let measures = SheetMusicComposer.measures(for: arrangement)
        let divisions = SheetMusicComposer.divisionsPerQuarter
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="no"?>
        <!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
        <score-partwise version="4.0">
          <work><work-title>\(escape(songTitle)) — \(escape(arrangement.instrument.title))</work-title></work>
          <movement-title>\(escape(songTitle)) — \(escape(arrangement.instrument.title))</movement-title>
          <identification><encoding><software>Music Practice</software></encoding></identification>
          <part-list>
            <score-part id="P1"><part-name>\(escape(arrangement.instrument.title))</part-name>
        """

        if arrangement.instrument == .drums {
            xml += """
                <score-instrument id="P1-I1"><instrument-name>Drum set</instrument-name></score-instrument>
            """
        }
        xml += """
          </score-part>
          </part-list>
          <part id="P1">
        """

        for (measureIndex, measure) in measures.enumerated() {
            xml += "<measure number=\"\(measure.number)\">\n"
            if measureIndex == 0 {
                xml += """
                    <attributes>
                      <divisions>\(divisions)</divisions>
                      <key><fifths>\(arrangement.instrument == .drums ? 0 : arrangement.keySignatureFifths)</fifths><mode>major</mode></key>
                      <time><beats>\(arrangement.timeNumerator)</beats><beat-type>\(arrangement.timeDenominator)</beat-type></time>
                      \(arrangement.instrument == .piano ? "<staves>2</staves>" : "")
                      \(clefXML(for: arrangement.instrument))
                      \(transposeXML(for: arrangement.instrument))
                    </attributes>
                    <direction placement="above"><direction-type><metronome><beat-unit>quarter</beat-unit><per-minute>\(arrangement.tempoBPM)</per-minute></metronome></direction-type><sound tempo="\(arrangement.tempoBPM)"/></direction>
                    """
            }

            var accidentalState: [String: Int] = [:]
            let groups = Dictionary(grouping: measure.events, by: { $0.startBeat })
            for start in groups.keys.sorted() {
                guard let events = groups[start] else { continue }
                for event in events {
                    let duration = max(1, Int((event.durationBeats * Double(divisions)).rounded()))
                    let rhythm = SheetMusicComposer.rhythm(for: event.durationBeats)
                    if event.isRest {
                        xml += "<note><rest/><duration>\(duration)</duration><voice>1</voice><type>\(rhythm.type)</type>\(String(repeating: "<dot/>", count: rhythm.dots))<staff>1</staff></note>\n"
                        continue
                    }

                    if arrangement.instrument == .drums {
                        let displayed = drumDisplay(for: event.midiPitch ?? 38)
                        let notehead = (event.midiPitch == 42) ? "<notehead>x</notehead>" : ""
                        let chord = event.chordTone ? "<chord/>" : ""
                        let ties = tieTags(fromPrevious: event.tieFromPrevious, toNext: event.tieToNext)
                        let notations = tiedNotations(fromPrevious: event.tieFromPrevious, toNext: event.tieToNext)
                        xml += "<note>\(chord)<unpitched><display-step>\(displayed.step)</display-step><display-octave>\(displayed.octave)</display-octave></unpitched><duration>\(duration)</duration>\(ties)<instrument id=\"P1-I1\"/><voice>1</voice><type>\(rhythm.type)</type>\(String(repeating: "<dot/>", count: rhythm.dots))\(notehead)<staff>1</staff>\(notations)</note>\n"
                        continue
                    }

                    let soundingPitch = event.midiPitch ?? 60
                    let writtenPitch = SheetMusicComposer.writtenMIDI(soundingPitch, for: arrangement.instrument)
                    let pitch = SheetMusicComposer.spell(writtenPitch, keyFifths: arrangement.keySignatureFifths)
                    let staff = arrangement.instrument == .piano && soundingPitch < 60 ? 2 : 1
                    let accidentalKey = "\(pitch.step)\(pitch.octave)"
                    let signatureAlteration = SheetMusicComposer.keyAlteration(for: pitch.staffLetterIndex, fifths: arrangement.keySignatureFifths)
                    let previousAlteration = accidentalState[accidentalKey] ?? signatureAlteration
                    var accidental = ""
                    if pitch.alter != previousAlteration {
                        accidental = "<accidental>\(pitch.alter == signatureAlteration ? "natural" : (pitch.accidentalName ?? "natural"))</accidental>"
                    }
                    accidentalState[accidentalKey] = pitch.alter

                    let chord = event.chordTone ? "<chord/>" : ""
                    let alter = pitch.alter == 0 ? "" : "<alter>\(pitch.alter)</alter>"
                    let ties = tieTags(fromPrevious: event.tieFromPrevious, toNext: event.tieToNext)
                    let notations = tiedNotations(fromPrevious: event.tieFromPrevious, toNext: event.tieToNext)
                    xml += "<note>\(chord)<pitch><step>\(pitch.step)</step>\(alter)<octave>\(pitch.octave)</octave></pitch><duration>\(duration)</duration>\(ties)<voice>1</voice><type>\(rhythm.type)</type>\(String(repeating: "<dot/>", count: rhythm.dots))\(accidental)<staff>\(staff)</staff>\(notations)</note>\n"
                }
            }
            if measureIndex == measures.count - 1 {
                xml += "<barline location=\"right\"><bar-style>light-heavy</bar-style></barline>\n"
            }
            xml += "</measure>\n"
        }
        xml += "</part>\n</score-partwise>\n"
        return xml
    }

    private static func clefXML(for instrument: InstrumentStem) -> String {
        switch instrument {
        case .bass: return "<clef><sign>F</sign><line>4</line></clef>"
        case .drums: return "<clef><sign>percussion</sign><line>2</line></clef>"
        case .piano: return "<clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef>"
        default: return "<clef><sign>G</sign><line>2</line></clef>"
        }
    }

    private static func transposeXML(for instrument: InstrumentStem) -> String {
        guard instrument == .guitar || instrument == .bass else { return "" }
        return "<transpose><diatonic>0</diatonic><chromatic>0</chromatic><octave-change>-1</octave-change></transpose>"
    }

    private static func drumDisplay(for midi: Int) -> (step: String, octave: Int) {
        switch midi {
        case 36: return ("E", 4) // Kick: bottom staff line.
        case 42: return ("F", 5) // Closed hi-hat: top staff line.
        default: return ("B", 4) // Snare: middle staff line.
        }
    }

    private static func tieTags(fromPrevious: Bool, toNext: Bool) -> String {
        var output = ""
        if fromPrevious { output += "<tie type=\"stop\"/>" }
        if toNext { output += "<tie type=\"start\"/>" }
        return output
    }

    private static func tiedNotations(fromPrevious: Bool, toNext: Bool) -> String {
        guard fromPrevious || toNext else { return "" }
        var output = "<notations>"
        if fromPrevious { output += "<tied type=\"stop\"/>" }
        if toNext { output += "<tied type=\"start\"/>" }
        output += "</notations>"
        return output
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func safeFileComponent(_ value: String) -> String {
        let valid = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let stripped = value.unicodeScalars.filter { valid.contains($0) }
        return String(String.UnicodeScalarView(stripped)).replacingOccurrences(of: " ", with: "-")
    }
}
