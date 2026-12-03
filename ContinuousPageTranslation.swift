import Foundation
import SwiftUI
import WebKit
import Translation
import NaturalLanguage

/// A single foreground worker. It does not retain a tab after it is switched.
@available(iOS 18.0, macOS 15.0, *)
@MainActor
struct ContinuousPageTranslation: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var phase
    @AppStorage("oriel.translate.continuous.v1") private var enabled = false
    @AppStorage("oriel.translate.engine.v3") private var engine = "apple"
    @AppStorage("oriel.translate.source.v2") private var source = "auto"
    @AppStorage("oriel.translate.target.v2") private var target = "ar"
    private let world = WKContentWorld.world(name: "OrielArabicTranslation7102")

    private struct Snapshot: Decodable {
        let token: String
        let language: String
        let texts: [String]
    }

    private var taskID: String {
        "\(enabled)|\(engine)|\(source)|\(target)|\(phase)|\(environment.showTranslate)|\(String(describing: environment.activeTab?.id))|\(environment.activeTab?.navigation.url?.absoluteString ?? "")"
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: taskID) {
                guard enabled, phase == .active, !environment.showTranslate else { return }
                await run()
            }
    }

    private func js(_ code: String, on view: WKWebView) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            view.evaluateJavaScript(code, in: nil, in: world) { result in
                switch result {
                case .success(let value): continuation.resume(returning: value)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
    }

    // Avoid automatically sending private browsing, router/admin and local pages.
    private func eligible(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
              host.contains("."), !host.contains(":"),
              !host.hasSuffix(".local"), !host.hasSuffix(".lan"), !host.hasSuffix(".internal"),
              !host.hasSuffix(".localhost"), !host.hasSuffix(".home.arpa"),
              !host.allSatisfy({ $0.isNumber || $0 == "." }),
              url.user == nil, url.password == nil else { return false }
        let path = url.path.lowercased()
        return !["/login","/signin","/sign-in","/checkout","/password","/account/security","/oauth","/admin"].contains(where: { path.contains($0) })
    }

    private func stillCurrent(_ view: WKWebView, url: URL) -> Bool {
        !Task.isCancelled && enabled && !environment.showTranslate &&
        environment.activeTab?.webView === view && view.url == url
    }

    private func run() async {
        var cache: [String: String] = [:]
        var failures: [String: Date] = [:]
        var quiet = 0
        var lastURL: URL?
        let selectedEngine = engine, selectedSource = source, selectedTarget = target

        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(quiet > 2 ? 3 : 1))
                try Task.checkCancellation()
                guard let tab = environment.activeTab, !tab.isPrivate, !tab.isShowingStartPage,
                      !tab.navigation.isLoading, let view = tab.webView, let url = view.url,
                      eligible(url), !environment.showTranslate else { continue }
                if lastURL != url { cache.removeAll(); failures.removeAll(); quiet = 0; lastURL = url }
                // The observer tracks DOM changes and scrolling, with a periodic rescan for unusual sites.
                let probe = try await js(Self.probeScript, on: view)
                guard stillCurrent(view, url: url), (probe as? Bool) == true else { continue }
                let raw = try await js(ArabicPageTranslationView.collectScript(limit: 180, target: selectedTarget, nearViewportOnly: true), on: view)
                guard stillCurrent(view, url: url), let raw = raw as? String else { continue }
                let snap = try JSONDecoder().decode(Snapshot.self, from: Data(raw.utf8))
                let now = Date()
                failures = failures.filter { $0.value > now }
                let available = snap.texts.filter { failures[$0] == nil }
                let cached = available.filter { cache[$0] != nil }
                if !cached.isEmpty {
                    var map: [String:String] = [:]
                    for key in cached { map[key] = cache[key] }
                    try await apply(map, token: snap.token, view: view, url: url)
                }
                let fresh = Array(available.filter { cache[$0] == nil }.prefix(selectedEngine == "apple" ? 48 : 16))
                guard !fresh.isEmpty else { quiet += 1; continue }
                quiet = 0
                var map: [String:String] = [:]
                if selectedEngine == "google" {
                    // Bounded concurrency: four requests at most; no persistent text storage.
                    for start in stride(from: 0, to: fresh.count, by: 4) {
                        guard stillCurrent(view, url: url) else { return }
                        let batch = Array(fresh[start..<min(start+4,fresh.count)])
                        let from = selectedSource == "auto" ? "auto" : selectedSource
                        let to = selectedTarget
                        let result = await withTaskGroup(of: (String,String?).self, returning: [String:String].self) { group in
                            for text in batch {
                                group.addTask { (text, await ArabicPageTranslationView.google(text, from: from, to: to)) }
                            }
                            var results: [String:String] = [:]
                            for await (text, value) in group { if let value { results[text] = value } }
                            return results
                        }
                        map.merge(result) { _, new in new }
                        try await apply(result, token: snap.token, view: view, url: url)
                        if result.isEmpty { break }
                    }
                } else if #available(iOS 26.0, macOS 26.0, *) {
                    map = try await apple(fresh, source: selectedSource, target: selectedTarget, pageLanguage: snap.language)
                    try await apply(map, token: snap.token, view: view, url: url)
                } else {
                    // Older systems retain the existing manual Apple download workflow.
                    return
                }
                guard stillCurrent(view, url: url) else { return }
                for text in fresh {
                    if let value = map[text], !value.isEmpty {
                        cache[text] = value
                    } else {
                        failures[text] = Date().addingTimeInterval(30)
                    }
                }
                if cache.count > 800 { cache.removeAll(keepingCapacity: true) }
                if failures.count > 600 { failures.removeAll(keepingCapacity: true) }
                // A backlog is drained on the next pass without waiting for a DOM mutation.
                if available.count > fresh.count, !map.isEmpty {
                    _ = try? await js("globalThis.__orielContinuousDirty = true", on: view)
                }
                if map.isEmpty {
                    try await Task.sleep(for: .seconds(8))
                }
            } catch {
                if Task.isCancelled { return }
                quiet += 1
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func apply(_ map: [String:String], token: String, view: WKWebView, url: URL) async throws {
        guard !map.isEmpty, stillCurrent(view, url: url) else { return }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: ["token":token,"map":map]), as: UTF8.self)
        _ = try await js(ArabicPageTranslationView.applyScript(json), on: view)
    }

    @available(iOS 26.0, macOS 26.0, *)
    private func apple(_ texts: [String], source: String, target: String, pageLanguage: String) async throws -> [String:String] {
        let sample = texts.filter { $0.count >= 18 }.prefix(30).joined(separator: " ")
        let guessed = NLLanguageRecognizer.dominantLanguage(for: sample)?.rawValue
        let page = pageLanguage.components(separatedBy: "-").first ?? ""
        let fallback = guessed ?? (!page.isEmpty && page != target ? page : "en")
        var groups: [String:[String]] = [:]
        var output: [String:String] = [:]
        for text in texts {
            let detected = text.count >= 18 ? NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue : nil
            let lang = source == "auto" ? (detected ?? fallback) : source
            if lang == target { output[text] = text; continue }
            groups[lang, default: []].append(text)
        }
        for (lang, batch) in groups {
            try Task.checkCancellation()
            let from = Locale.Language(identifier: lang), to = Locale.Language(identifier: target)
            guard await LanguageAvailability().status(from: from, to: to) == .installed else { continue }
            let session = TranslationSession(installedSource: from, target: to)
            let requests = batch.enumerated().map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset)) }
            do {
                let responses = try await session.translations(from: requests)
                for response in responses {
                    if let id = response.clientIdentifier, let index = Int(id), batch.indices.contains(index), !response.targetText.isEmpty {
                        output[batch[index]] = response.targetText
                    }
                }
            } catch {
                if Task.isCancelled { throw CancellationError() }
            }
        }
        return output
    }

    private static let probeScript = #"""
    (() => {
      if (!document.body) return false;
      if (!globalThis.__orielContinuousObserver) {
        globalThis.__orielContinuousDirty = true;
        globalThis.__orielContinuousObserver = new MutationObserver(() => { globalThis.__orielContinuousDirty = true; });
        globalThis.__orielContinuousObserver.observe(document.documentElement, {childList:true,subtree:true,characterData:true});
        addEventListener('scroll', () => { globalThis.__orielContinuousDirty = true; }, {passive:true,capture:true});
      }
      const now = Date.now();
      if (!globalThis.__orielContinuousDirty && now-(globalThis.__orielContinuousLast||0)<8000) return false;
      globalThis.__orielContinuousDirty = false;
      globalThis.__orielContinuousLast = now;
      return true;
    })();
    """#
}
