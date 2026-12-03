import Foundation
import SwiftUI
import WebKit
import Translation
import NaturalLanguage

// A separate content world keeps translation state away from page scripts.
@available(iOS 18.0, macOS 15.0, *)
@MainActor
struct ArabicPageTranslationView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @AppStorage("oriel.translate.target.v2") private var target = "ar"
    @AppStorage("oriel.translate.source.v2") private var source = "auto"
    @State private var engine = "apple"
    @State private var status = "جاهز للترجمة"
    @State private var working = false
    @State private var configuration: TranslationSession.Configuration?
    @State private var webView: WKWebView?
    @State private var snippets: [String] = []
    @State private var token = ""
    @State private var detected = "en"

    private let world = WKContentWorld.world(name: "OrielArabicTranslation7102")
    private let languages = [("ar","العربية"),("en","الإنجليزية"),("fr","الفرنسية"),("de","الألمانية"),("es","الإسبانية"),("it","الإيطالية"),("pt","البرتغالية"),("nl","الهولندية"),("pl","البولندية"),("sv","السويدية"),("da","الدنماركية"),("zh-Hans","الصينية"),("ja","اليابانية"),("ko","الكورية"),("tr","التركية"),("ru","الروسية"),("id","الإندونيسية"),("hi","الهندية"),("uk","الأوكرانية")]

    var body: some View {
        NavigationStack {
            Form {
                Section("إعدادات الترجمة") {
                    Picker("المحرك", selection: $engine) {
                        Text("Apple — على الجهاز").tag("apple")
                        Text("Google — عبر الإنترنت (تجريبي)").tag("google")
                    }
                    Picker("لغة الصفحة", selection: $source) {
                        Text("كشف تلقائي").tag("auto")
                        ForEach(languages, id: \.0) { code, name in Text(name).tag(code) }
                    }
                    Picker("الترجمة إلى", selection: $target) {
                        ForEach(languages, id: \.0) { code, name in Text(name).tag(code) }
                    }
                }
                .disabled(working)
                Section {
                    if working { ProgressView() }
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                    Button("ترجمة الصفحة") { Task { await start() } }
                        .disabled(working || environment.activeTab?.isShowingStartPage != false)
                    Button("استعادة النص الأصلي") { Task { await restore() } }
                        .disabled(working)
                } footer: {
                    Text(engine == "apple"
                         ? "قد يطلب النظام تنزيل اللغات أول مرة. تبقى النصوص على جهازك."
                         : "يرسل هذا الخيار نصوص الصفحة إلى Google عبر واجهة عامة غير مضمونة الاستمرار. لا تستخدمه للصفحات الحساسة. حد 60 مقطعًا في كل دفعة.")
                }
            }
            .navigationTitle("ترجمة المواقع")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("تم") { dismiss() }.disabled(working)
                }
            }
        }
        .interactiveDismissDisabled(working)
        .translationTask(configuration) { session in
            await runApple(session)
        }
    }

    private func js(_ script: String, on view: WKWebView) async throws -> Any? {
        try await withCheckedThrowingContinuation { cont in
            view.evaluateJavaScript(script, in: nil, in: world) { result in
                switch result {
                case .success(let value): cont.resume(returning: value)
                case .failure(let error): cont.resume(throwing: error)
                }
            }
        }
    }

    private struct Snapshot: Decodable {
        let token: String
        let language: String
        let texts: [String]
    }

    private func start() async {
        guard !working, let view = environment.activeTab?.webView else { return }
        working = true
        webView = view
        status = "قراءة النصوص الظاهرة…"
        do {
            let limit = engine == "apple" ? 500 : 60
            let raw = try await js(Self.collectScript(limit: limit, target: target), on: view)
            guard let raw = raw as? String else { throw URLError(.cannotParseResponse) }
            let snap = try JSONDecoder().decode(Snapshot.self, from: Data(raw.utf8))
            snippets = snap.texts
            token = snap.token
            guard !snippets.isEmpty else {
                status = "لا توجد نصوص جديدة للترجمة. يمكنك التمرير أو استعادة الأصل."
                working = false
                return
            }
            let guess = NLLanguageRecognizer.dominantLanguage(for: snippets.prefix(35).joined(separator: " "))?.rawValue
            let pageLang = snap.language.lowercased()
            let pageCode = languages.first(where: { pageLang == $0.0.lowercased() || pageLang.hasPrefix($0.0.lowercased() + "-") })?.0
            detected = source == "auto" ? (pageCode ?? guess ?? "en") : source
            guard detected != target else {
                status = "لغة الصفحة مطابقة للغة المطلوبة. اختر لغة المصدر يدويًا إذا كان الكشف غير صحيح."
                working = false
                return
            }
            if engine == "apple" {
                let from = Locale.Language(identifier: detected)
                let to = Locale.Language(identifier: target)
                let availability = await LanguageAvailability().status(from: from, to: to)
                guard availability != .unsupported else {
                    status = "هذا الزوج غير مدعوم في ترجمة Apple على جهازك. اختر Google يدويًا إن رغبت."
                    working = false
                    return
                }
                status = "تهيئة ترجمة Apple وتنزيل اللغات إذا لزم…"
                configuration = .init(source: from, target: to)
            } else {
                await runGoogle()
            }
        } catch {
            status = "تعذر قراءة الصفحة: \(error.localizedDescription)"
            working = false
        }
    }

    private func runApple(_ session: TranslationSession) async {
        guard working, let view = webView else { return }
        let texts = snippets
        var count = 0
        defer { working = false; configuration = nil }
        do {
            try await session.prepareTranslation()
            for start in stride(from: 0, to: texts.count, by: 24) {
                try Task.checkCancellation()
                let end = min(start + 24, texts.count)
                let requests = (start..<end).map { i in
                    TranslationSession.Request(sourceText: texts[i], clientIdentifier: String(i))
                }
                let results = try await session.translations(from: requests)
                var map: [String: String] = [:]
                for result in results {
                    guard let id = result.clientIdentifier, let i = Int(id),
                          texts.indices.contains(i), !result.targetText.isEmpty else { continue }
                    map[texts[i]] = result.targetText
                }
                count += try await apply(map, on: view)
                status = "تمت ترجمة \(count) مقطعًا — \(end) من \(texts.count)"
            }
            status = "اكتملت الدفعة: \(count) مقطعًا. اضغط ترجمة الصفحة مرة أخرى للمحتوى الجديد."
        } catch {
            status = "توقفت ترجمة Apple بعد \(count) مقطعًا: \(error.localizedDescription). يمكنك تجربة Google."
        }
    }

    private func runGoogle() async {
        guard let view = webView else { working = false; return }
        defer { working = false }
        let texts = snippets
        let from = detected, to = target
        var count = 0
        do {
            for start in stride(from: 0, to: texts.count, by: 4) {
                try Task.checkCancellation()
                let batch = Array(texts[start..<min(start+4,texts.count)])
                let map = await withTaskGroup(of: (String, String?).self, returning: [String:String].self) { group in
                    for text in batch {
                        group.addTask { (text, await Self.google(text, from: from, to: to)) }
                    }
                    var output: [String:String] = [:]
                    for await (text, translated) in group {
                        if let translated, !translated.isEmpty { output[text] = translated }
                    }
                    return output
                }
                count += try await apply(map, on: view)
                status = "تمت ترجمة \(count) مقطعًا"
                if map.isEmpty {
                    status = "لم يستجب Google للدفعة. بقي النص الأصلي ظاهرًا."
                    return
                }
            }
            status = "تمت ترجمة \(count) مقطعًا. اضغط مرة أخرى للمحتوى الجديد."
        } catch {
            status = "توقفت ترجمة Google: \(error.localizedDescription)"
        }
    }

    nonisolated private static func google(_ text: String, from: String, to: String) async -> String? {
        var url = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        url.queryItems = [URLQueryItem(name:"client",value:"gtx"),URLQueryItem(name:"sl",value:from),URLQueryItem(name:"tl",value:to),URLQueryItem(name:"dt",value:"t"),URLQueryItem(name:"q",value:text)]
        guard let endpoint = url.url else { return nil }
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 12
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let array = try JSONSerialization.jsonObject(with: data) as? [Any],
                  let sentences = array.first as? [[Any]] else { return nil }
            let translated = sentences.compactMap { $0.first as? String }.joined()
            return translated.isEmpty ? nil : translated
        } catch { return nil }
    }

    private func apply(_ map: [String:String], on view: WKWebView) async throws -> Int {
        guard !map.isEmpty else { return 0 }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: ["token":token,"map":map]), as: UTF8.self)
        let raw = try await js(Self.applyScript(json), on: view)
        guard let count = raw as? Int, count >= 0 else { throw URLError(.cancelled) }
        return count
    }

    private func restore() async {
        guard let view = environment.activeTab?.webView else { return }
        do {
            let result = try await js(Self.restoreScript, on: view)
            status = "تمت استعادة النصوص: \((result as? Int) ?? 0)"
        } catch { status = "تعذرت الاستعادة. حدّث الصفحة لاستعادة الأصل." }
    }

    private static func collectScript(limit: Int, target: String) -> String {
        let targetJSON = String(decoding: (try? JSONEncoder().encode(target)) ?? Data("\"ar\"".utf8), as: UTF8.self)
        return #"""
        (() => {
          const target = \#(targetJSON);
          const state = globalThis.__orielTranslation ||= {done: new Map(), dirs: new Map(), target: target};
          if (state.target !== target) {
            for (const [n,r] of state.done) if(n.isConnected && n.nodeValue===r.value) n.nodeValue=r.original;
            for (const [e,d] of state.dirs) if(e.isConnected && e.getAttribute('dir')==='auto') d===null ? e.removeAttribute('dir') : e.setAttribute('dir',d);
            state.done.clear(); state.dirs.clear(); state.target=target;
          }
          for (const [n] of state.done) if(!n.isConnected) state.done.delete(n);
          for (const [e] of state.dirs) if(!e.isConnected) state.dirs.delete(e);
          const token = String(Date.now()) + ':' + Math.random();
          state.token = token;
          const out = [];
          const skip = 'script,style,noscript,svg,math,pre,code,kbd,samp,textarea,input,select,option,[contenteditable]:not([contenteditable="false"]),[translate="no"],.notranslate,[hidden],[aria-hidden="true"]';
          const walker = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT);
          let n;
          while ((n=walker.nextNode()) && out.length<12000) {
            const e=n.parentElement, raw=n.nodeValue || '', text=raw.trim();
            if(!e || e.closest(skip) || text.length<2 || text.length>3000 || !/\p{L}/u.test(text) || /^https?:\/\//i.test(text) || /^[\w.-]+@[\w.-]+\.[a-z]+$/i.test(text)) continue;
            if(target==='ar' && !/[A-Za-z]/.test(text) && /\p{Script=Arabic}/u.test(text)) continue;
            const old=state.done.get(n);
            if(old && old.value===raw) continue;
            if(old) state.done.delete(n);
            const rect=e.getBoundingClientRect();
            if(!rect.width || !rect.height) continue;
            const css=getComputedStyle(e);
            if(css.visibility==='hidden' || css.display==='none') continue;
            const visible=rect.bottom>0 && rect.top<innerHeight && rect.right>0 && rect.left<innerWidth;
            out.push({n,raw,text,priority:visible?0:1});
          }
          out.sort((a,b)=>a.priority-b.priority);
          const unique=new Set(), records=[];
          for(const item of out) {
            if(!unique.has(item.text) && unique.size>=\#(limit)) continue;
            unique.add(item.text);records.push(item);
          }
          state.pending=records;
          return JSON.stringify({token,language:document.documentElement.lang || '',texts:[...unique]});
        })();
        """#
    }

    private static func applyScript(_ json: String) -> String {
        #"""
        (() => {
          const payload=\#(json), s=globalThis.__orielTranslation;
          if(!s || s.token!==payload.token) return -1;
          let count=0;
          for (const r of s.pending) {
            if (!Object.prototype.hasOwnProperty.call(payload.map,r.text) || !r.n.isConnected || r.n.nodeValue!==r.raw || s.done.has(r.n)) continue;
            const value=r.raw.replace(r.text,()=>payload.map[r.text]);
            s.done.set(r.n,{original:r.raw,value});
            r.n.nodeValue=value;
            const e=r.n.parentElement;
            if(e && e.childElementCount===0 && !s.dirs.has(e) && s.target==='ar'){
              s.dirs.set(e,e.getAttribute('dir')); e.setAttribute('dir','auto');
            }
            count++;
          }
          return count;
        })();
        """#
    }

    private static let restoreScript = #"""
        (() => {
          const s=globalThis.__orielTranslation;
          if(!s) return 0;
          let count=0;
          for(const [n,r] of s.done) if(n.isConnected && n.nodeValue===r.value) {n.nodeValue=r.original;count++;}
          for(const [e,d] of s.dirs) if(e.isConnected && e.getAttribute('dir')==='auto') d===null?e.removeAttribute('dir'):e.setAttribute('dir',d);
          s.done.clear();s.dirs.clear();s.pending=[];s.token='';
          return count;
        })();
        """#
}
