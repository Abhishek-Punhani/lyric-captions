import LyricsCore
import Foundation
import FoundationModels
import NaturalLanguage
import Translation

/// Translates a song into English on this Mac. No text is sent anywhere.
///
/// Two tools that come with macOS share the work. Apple's translator is quick, but only knows some
/// languages in their own alphabet. Apple's language model is slower, one line at a time, and also
/// copes with Hindi typed in English letters and with languages the translator does not know.
@MainActor
final class Translator {
    enum State: Equatable { case idle, notNeeded, working, ready, unavailable(String) }
    enum Route: Equatable, Sendable { case none, apple(String), model }

    var onLine: ((Int) -> Void)?
    var onState: (() -> Void)?
    private(set) var state = State.idle { didSet { if state != oldValue { onState?() } } }
    private var lines: [String] = []
    private var done: [String: String] = [:] // Kept between songs, so a repeated song is instant.
    private var skipped: Set<String> = []
    private var focus = 0
    private var job: Task<Void, Never>?
    private let batch: @Sendable ([String], String) async throws -> [String: String]
    private let single: @Sendable (String) async throws -> String?

    init(batch: @escaping @Sendable ([String], String) async throws -> [String: String] = AppleTools.batch,
         single: @escaping @Sendable (String) async throws -> String? = AppleTools.single) {
        self.batch = batch; self.single = single
    }

    func text(_ line: Int) -> String? { lines.indices.contains(line) ? done[lines[line]] : nil }
    /// The line on screen: the next ones to be sung are translated first.
    func look(at line: Int) { focus = line }

    func load(_ new: [String]) {
        guard new != lines else { return }
        job?.cancel()
        lines = new; focus = 0; skipped = []
        if done.count > 5000 { done = [:] }
        guard !new.isEmpty else { state = .idle; return }
        let route = Self.route(new)
        guard route != .none else { state = .notNeeded; return }
        state = .working
        job = Task { [weak self] in await self?.run(route) }
    }

    private func run(_ route: Route) async {
        if case .apple(let language) = route {
            let wanted = Array(Set(lines.filter { done[$0] == nil && Self.needsWork($0, in: route) }))
            if let got = try? await batch(wanted, language) {
                guard !Task.isCancelled else { return }
                for (k, v) in got { keep(v, for: k) }
            }
        }
        var failures = 0
        while !Task.isCancelled, let i = nextLine(route) {
            let source = lines[i]
            do {
                let answer = try await single(source)
                guard !Task.isCancelled else { return }
                if let answer, Self.isSane(answer, for: source) { keep(answer, for: source) } else { skipped.insert(source) }
                failures = 0
            } catch let e as TranslatorProblem {
                guard !Task.isCancelled else { return }
                state = .unavailable(e.text); return
            } catch {
                guard !Task.isCancelled else { return }
                failures += 1
                // The model can be busy or can refuse a line. Try twice, then leave that line out.
                if failures > 2 { skipped.insert(source); failures = 0 } else { try? await Task.sleep(for: .seconds(2)) }
            }
        }
        if !Task.isCancelled { state = .ready }
    }

    private func nextLine(_ route: Route) -> Int? {
        let open = lines.indices.filter { done[lines[$0]] == nil && !skipped.contains(lines[$0]) && Self.needsWork(lines[$0], in: route) }
        return open.first { $0 >= focus } ?? open.first
    }

    private func keep(_ text: String, for source: String) {
        let clean = LRCParser.cleanText(text)
        guard !clean.isEmpty, clean.lowercased() != source.lowercased() else { skipped.insert(source); return }
        done[source] = clean
        for i in lines.indices where lines[i] == source { onLine?(i) }
    }

    // MARK: Which tool

    /// Words that are common in Hindi typed in English letters and rare in other languages.
    private nonisolated static let hindiWords: Set<String> = ["hai", "hain", "main", "mein", "mera", "meri", "mere", "tera", "teri", "tere", "tujhe", "mujhe", "nahi", "nahin", "kya", "kyun", "kyon", "aur",
        "hoon", "hum", "tum", "tha", "thi", "ka", "ki", "ke", "ko", "se", "pe", "jo", "ye", "yeh", "woh", "dil", "pyaar", "pyar", "ishq", "raha", "rahi", "gaya", "gayi", "jaaye", "bin", "koi", "kuch", "phir", "kabhi", "toh", "bhi", "hona", "hua"]

    nonisolated static func route(_ lines: [String]) -> Route {
        let all = lines.joined(separator: "\n")
        if Romanizer.ease(all) == 2 {
            let words = all.lowercased().split { !$0.isLetter }
            guard !words.isEmpty else { return .none }
            if Double(words.filter { hindiWords.contains(String($0)) }.count) / Double(words.count) > 0.12 { return .model }
            guard let (language, sure) = guess(all) else { return .none }
            if language == "en" { return .none }
            // Hindi in English letters is often taken for Indonesian or Malay.
            return sure > 0.8 && !["id", "ms"].contains(language) ? .apple(language) : .model
        }
        let foreign = lines.filter { Romanizer.ease($0) < 2 }.joined(separator: "\n")
        guard let (language, _) = guess(foreign) else { return .none }
        return .apple(language)
    }

    private nonisolated static func guess(_ s: String) -> (String, Double)? {
        let r = NLLanguageRecognizer()
        r.processString(s)
        return r.languageHypotheses(withMaximum: 1).first.map { ($0.key.rawValue, $0.value) }
    }

    /// Songs mix languages: a line that is already English is left alone.
    nonisolated static func needsWork(_ line: String, in route: Route) -> Bool {
        guard line.contains(where: \.isLetter) else { return false }
        guard Romanizer.ease(line) == 2 else { return true }
        let words = line.lowercased().split { !$0.isLetter }
        if words.contains(where: { hindiWords.contains(String($0)) }), route == .model { return true }
        guard let (language, sure) = guess(line) else { return false }
        return !(language == "en" && sure > 0.6)
    }

    /// A language model can chat instead of translating. A real translation is about as long as its line.
    nonisolated static func isSane(_ answer: String, for source: String) -> Bool {
        let a = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = a.lowercased()
        return !a.isEmpty && !a.contains("\n") && a.count <= source.count * 3 + 30 && Romanizer.ease(a) == 2
            && !["i'm sorry", "i’m sorry", "i cannot", "i can't assist", "as an ai", "here is", "translation:"].contains { low.hasPrefix($0) }
    }
}

struct TranslatorProblem: Error { var text: String }

enum AppleTools {
    static let batch: @Sendable ([String], String) async throws -> [String: String] = { lines, language in
        guard #available(macOS 26, *), !lines.isEmpty else { return [:] }
        let from = Locale.Language(identifier: language), english = Locale.Language(identifier: "en")
        guard await LanguageAvailability().status(from: from, to: english) == .installed else { return [:] }
        let session = TranslationSession(installedSource: from, target: english)
        let answers = try await session.translations(from: lines.map { .init(sourceText: $0) })
        return Dictionary(answers.map { ($0.sourceText, $0.targetText) }, uniquingKeysWith: { a, _ in a })
    }

    static let single: @Sendable (String) async throws -> String? = { line in
        let download = "Download the song's language in System Settings › General › Language & Region › Translation Languages."
        guard #available(macOS 26, *) else { throw TranslatorProblem(text: "Translation needs macOS 26 or later.") }
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        guard case .available = model.availability else { throw TranslatorProblem(text: "Turn on Apple Intelligence, or: " + download) }
        let session = LanguageModelSession(model: model, instructions: """
            Translate this song line into simple English. It may be Hindi, Urdu or Punjabi typed in English letters. \
            Reply with the translation only.
            """)
        do { return try await session.respond(to: line, options: GenerationOptions(temperature: 0)).content }
        catch LanguageModelSession.GenerationError.guardrailViolation { return nil }
        catch LanguageModelSession.GenerationError.refusal { return nil }
    }
}
