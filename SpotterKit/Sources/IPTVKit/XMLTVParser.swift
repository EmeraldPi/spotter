import Foundation
import SpotterModels

public enum XMLTVParser {
    /// Runs Foundation `XMLParser(stream:)` over the (already inflated) file; keeps only programmes overlapping `window`.
    /// Throws `SourceProblem.guideUnreadable` if the document is not XMLTV or parsing fails before any programme is read;
    /// a parse error after programmes were read returns what was read (truncated files still help).
    public static func parse(fileURL: URL, window: GuideWindow) throws -> XMLTVGuide {
        guard let stream = InputStream(url: fileURL) else { throw SourceProblem.guideUnreadable }
        let parser = XMLParser(stream: stream)
        parser.shouldResolveExternalEntities = false
        let delegate = Delegate(window: window)
        parser.delegate = delegate
        let finished = parser.parse()
        if delegate.notXMLTV { throw SourceProblem.guideUnreadable }
        if !finished && delegate.programmes.isEmpty { throw SourceProblem.guideUnreadable }
        return XMLTVGuide(channels: delegate.channels, programmes: delegate.programmes)
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        private static let textElements: Set<String> = ["display-name", "title", "sub-title", "desc", "category"]

        let window: GuideWindow
        var channels: [GuideChannel] = []
        var programmes: [Programme] = []
        var notXMLTV = false

        private var sawRoot = false
        private var text: String?

        // Current channel.
        private var channelID: String?
        private var displayNames: [String] = []
        private var iconURL: URL?

        // Current programme.
        private var skippingProgramme = false
        private var inProgramme = false
        private var guideChannelID = ""
        private var start = Date.distantPast
        private var stop = Date.distantPast
        private var title: String?
        private var subtitle: String?
        private var summary: String?
        private var categories: [String] = []

        init(window: GuideWindow) { self.window = window }

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            if !sawRoot {
                sawRoot = true
                if element != "tv" { notXMLTV = true; parser.abortParsing() }
                return
            }
            if skippingProgramme { return }
            switch element {
            case "channel":
                let id = attributes["id"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                channelID = id.isEmpty ? nil : id
                displayNames = []
                iconURL = nil
            case "icon":
                if channelID != nil, iconURL == nil, let src = attributes["src"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !src.isEmpty {
                    iconURL = URL(string: src)
                }
            case "programme":
                beginProgramme(attributes)
            default:
                if Self.textElements.contains(element), channelID != nil || inProgramme {
                    text = ""
                }
            }
        }

        private func beginProgramme(_ attributes: [String: String]) {
            let channel = attributes["channel"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !channel.isEmpty, let rawStart = attributes["start"], let start = XMLTVTime.parse(rawStart) else {
                skippingProgramme = true
                return
            }
            var stop = attributes["stop"].flatMap(XMLTVTime.parse) ?? start
            if stop <= start { stop = start.addingTimeInterval(3600) }
            guard window.contains(start: start, stop: stop) else {
                skippingProgramme = true
                return
            }
            inProgramme = true
            guideChannelID = channel
            self.start = start
            self.stop = stop
            title = nil
            subtitle = nil
            summary = nil
            categories = []
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text?.append(string)
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            if text != nil { text?.append(String(decoding: CDATABlock, as: UTF8.self)) }
        }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            if element == "programme" {
                finishProgramme()
                return
            }
            if skippingProgramme { return }
            if element == "channel" {
                if let id = channelID { channels.append(GuideChannel(id: id, displayNames: displayNames, iconURL: iconURL)) }
                channelID = nil
                return
            }
            guard let raw = text else { return }
            text = nil
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { return }
            switch element {
            case "display-name": if channelID != nil { displayNames.append(value) }
            case "title": if inProgramme, title == nil { title = value }
            case "sub-title": if inProgramme, subtitle == nil { subtitle = value }
            case "desc": if inProgramme, summary == nil { summary = value }
            case "category": if inProgramme { categories.append(value) }
            default: break
            }
        }

        private func finishProgramme() {
            defer {
                skippingProgramme = false
                inProgramme = false
                text = nil
            }
            guard inProgramme, let title else { return }
            programmes.append(Programme(
                guideChannelID: guideChannelID, start: start, stop: stop, title: title,
                subtitle: subtitle, summary: summary, categories: categories
            ))
        }
    }
}
