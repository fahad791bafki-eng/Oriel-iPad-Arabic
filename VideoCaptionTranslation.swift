import Foundation
import SwiftUI
import WebKit
import Translation
import NaturalLanguage

/// Translate only the visible YouTube CC track, never the microphone or video audio.
@available(iOS 18.0, macOS 15.0, *)
@MainActor
struct VideoCaptionTranslation: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var phase
    @AppStorage("oriel.video.captions.v1") private var enabled = false
    @AppStorage("oriel.video.bilingual.v1") private var bilingual = false
    @AppStorage("oriel.video.captionSize.v1") private var size = 22
    @AppStorage("oriel.translate.engine.v3") private var engine = "apple"
    @AppStorage("oriel.translate.source.v2") private var source = "auto"
    @AppStorage("oriel.translate.target.v2") private var target = "ar"

    private let world = WKContentWorld.world(name: "OrielVideoCaptions7106")
    private struct Cue: Decodable {
        let text: String
        let key: String
        let rendered: Bool
        let epoch: String
        let seq: Int
        let time: Double
        let stable: Double
    }
    private struct CaptionResult {
        let cue: Cue
        let translated: String?
    }
    @MainActor private final class Pipeline {
        var tasks: [UUID: Task<Void, Never>] = [:]
        var results: [CaptionResult] = []
        func cancel() {
            for task in tasks.values { task.cancel() }
            tasks.removeAll()
            results.removeAll()
        }
    }
    private var taskID: String {
        "\(enabled)|\(bilingual)|\(size)|\(engine)|\(source)|\(target)|\(phase)|\(String(describing: environment.activeTab?.id))|\(environment.activeTab?.navigation.url?.absoluteString ?? "")"
    }
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .allowsHitTesting(false).accessibilityHidden(true)
            .task(id: taskID) {
                guard enabled, phase == .active else {
                    if let view = environment.activeTab?.webView {
                        _ = try? await js(Self.clearScript, on: view)
                    }
                    return
                }
                await run()
            }
    }

    private func js(_ script: String, on view: WKWebView) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            view.evaluateJavaScript(script, in: nil, in: world) { result in
                switch result {
                case .success(let value): continuation.resume(returning: value)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
    }

    private func isYouTube(_ url: URL?) -> Bool {
        guard url?.scheme == "https", let host = url?.host?.lowercased() else { return false }
        return host == "youtube.com" || host.hasSuffix(".youtube.com")
    }
    private func current(_ view: WKWebView) -> Bool {
        !Task.isCancelled && enabled && phase == .active &&
        environment.activeTab?.isPrivate == false &&
        environment.activeTab?.webView === view && isYouTube(view.url)
    }

    private func run() async {
        let selectedEngine = engine, selectedSource = source, selectedTarget = target
        let pipeline = Pipeline()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 5
        config.httpMaximumConnectionsPerHost = 3
        let network = URLSession(configuration: config)
        defer { pipeline.cancel(); network.invalidateAndCancel() }
        var cache: [String:String] = [:]
        var retry: [String:Date] = [:]
        var submitted = Set<String>()
        var activeEpoch = ""
        var lastSubmit = Date.distantPast
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .milliseconds(180))
                guard let tab = environment.activeTab, !tab.isPrivate, !tab.isShowingStartPage,
                      !tab.navigation.isLoading, let view = tab.webView, isYouTube(view.url) else {
                    pipeline.cancel()
                    submitted.removeAll()
                    activeEpoch = ""
                    try await Task.sleep(for: .seconds(1))
                    continue
                }
                let raw = try await js(Self.probeScript, on: view)
                guard current(view), let raw = raw as? String else { continue }
                let cue = try JSONDecoder().decode(Cue.self, from: Data(raw.utf8))
                if activeEpoch != cue.epoch {
                    pipeline.cancel()
                    submitted.removeAll()
                    retry.removeAll()
                    activeEpoch = cue.epoch
                    lastSubmit = .distantPast
                }
                let completed = pipeline.results
                pipeline.results.removeAll(keepingCapacity: true)
                var ready: [CaptionResult] = []
                for result in completed {
                    submitted.remove(result.cue.text)
                    guard result.cue.epoch == activeEpoch else { continue }
                    if let translated = result.translated, !translated.isEmpty {
                        if cache.count >= 600 { cache.removeAll(keepingCapacity: true) }
                        cache[result.cue.text] = translated
                        ready.append(result)
                    } else {
                        retry[result.cue.text] = Date().addingTimeInterval(3)
                    }
                }
                if retry.count > 400 { retry = retry.filter { $0.value > Date() } }
                if !cue.text.isEmpty, !cue.rendered, let hit = cache[cue.text] {
                    ready.append(CaptionResult(cue: cue, translated: hit))
                }
                for result in ready.sorted(by: { $0.cue.seq > $1.cue.seq }) {
                    guard current(view), let translated = result.translated else { break }
                    let payload: [String:Any] = ["key":result.cue.key,"epoch":result.cue.epoch,
                        "seq":result.cue.seq,"time":result.cue.time,"source":result.cue.text,
                        "translation":translated,"target":selectedTarget,"dual":bilingual,"size":size]
                    let json = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
                    if (try await js(Self.renderScript(json), on: view) as? Bool) == true { break }
                }

                guard !cue.text.isEmpty, !cue.rendered, cache[cue.text] == nil,
                      !submitted.contains(cue.text), pipeline.tasks.count < 3,
                      (retry[cue.text] ?? .distantPast) <= Date(),
                      cue.stable >= 0.28 || Date().timeIntervalSince(lastSubmit) >= 0.95,
                      Date().timeIntervalSince(lastSubmit) >= 0.24 else { continue }
                let requestID = UUID()
                submitted.insert(cue.text)
                lastSubmit = Date()
                pipeline.tasks[requestID] = Task { @MainActor in
                    let translated: String?
                    if selectedEngine == "google" {
                        translated = await Self.google(cue.text, from: selectedSource, to: selectedTarget, session: network)
                    } else if #available(iOS 26.0, macOS 26.0, *) {
                        translated = try? await apple(cue.text, source: selectedSource, target: selectedTarget)
                    } else {
                        translated = nil
                    }
                    guard !Task.isCancelled else { return }
                    pipeline.results.append(CaptionResult(cue: cue, translated: translated))
                    pipeline.tasks.removeValue(forKey: requestID)
                }
            } catch {
                if Task.isCancelled { return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    nonisolated private static func google(_ text: String, from: String, to: String, session: URLSession) async -> String? {
        guard var url = URLComponents(string: "https://translate.googleapis.com/translate_a/single") else { return nil }
        url.queryItems = [URLQueryItem(name:"client",value:"gtx"),URLQueryItem(name:"sl",value:from),
            URLQueryItem(name:"tl",value:to),URLQueryItem(name:"dt",value:"t"),URLQueryItem(name:"q",value:text)]
        guard let endpoint = url.url else { return nil }
        do {
            let (data,response) = try await session.data(from: endpoint)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let array = try JSONSerialization.jsonObject(with: data) as? [Any],
                  let sentences = array.first as? [[Any]] else { return nil }
            let result = sentences.compactMap { $0.first as? String }.joined()
            return result.isEmpty ? nil : result
        } catch { return nil }
    }

    @available(iOS 26.0, macOS 26.0, *)
    private func apple(_ text: String, source: String, target: String) async throws -> String? {
        let guess = text.count >= 15 ? NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue : nil
        let lang = source == "auto" ? (guess ?? "en") : source
        if lang == target { return text }
        let from = Locale.Language(identifier: lang), to = Locale.Language(identifier: target)
        guard await LanguageAvailability().status(from: from, to: to) == .installed else { return nil }
        let session = TranslationSession(installedSource: from, target: to)
        return try await session.translate(text).targetText
    }

    private static let probeScript = #"""
    (() => {
      const name='__orielVideo7106';
      let state=globalThis[name];
      if (!state) {
        const normalize=x=>(x||'').replace(/\s+/g,' ').trim();
        const empty=()=>({p:null,v:null,text:'',key:'',time:0});
        const read=()=>{
          const players=[...document.querySelectorAll('.html5-video-player')].filter(p=>{
            const r=p.getBoundingClientRect();
            return p.querySelector('video') && r.width>100 && r.height>80 && r.bottom>0 && r.top<innerHeight;
          }).sort((a,b)=>b.clientWidth*b.clientHeight-a.clientWidth*a.clientHeight);
          const p=players[0];
          if(!p||p.classList.contains('ad-showing')) return empty();
          const v=p.querySelector('video');
          if(v.seeking||v.ended) return empty();
          const text=normalize([...p.querySelectorAll('.ytp-caption-segment')].filter(n=>{
            const r=n.getBoundingClientRect();return r.width>0&&r.height>0;
          }).map(n=>n.textContent).join(' '));
          const id=new URL(location.href).searchParams.get('v')||location.pathname;
          return {p,v,text,key:id+'|'+(v.currentSrc||''),time:Number.isFinite(v.currentTime)?v.currentTime:0};
        };
        const clear=()=>{
          if(state.root)state.root.removeAttribute('data-oriel-caption-translated');
          if(state.box)state.box.remove();
          state.root=null;state.box=null;state.shown=null;
        };
        const epoch=()=>Date.now()+':'+Math.random();
        const reset=()=>{
          clear();state.epoch=epoch();state.seq=0;state.lastSeq=-1;
          state.text='';state.changed=performance.now();state.cueTime=0;
        };
        const onSeek=()=>{reset();state.key='';};
        const sample=()=>{
          const q=read(), now=performance.now();
          if(q.key!==state.key||q.v!==state.video) {
            if(state.video)state.video.removeEventListener('seeking',onSeek);
            reset();state.key=q.key;state.video=q.v;
            if(q.v)q.v.addEventListener('seeking',onSeek);
          }
          if(q.text!==state.text){
            state.seq++;state.text=q.text;state.changed=now;state.cueTime=q.time;
          }
          return q;
        };
        state={read,sample,clear,reset,onSeek,root:null,box:null,shown:null,video:null,key:'',epoch:epoch(),seq:0,lastSeq:-1,text:'',changed:performance.now(),cueTime:0,heartbeat:Date.now()};
        globalThis[name]=state;
        const style=document.createElement('style');
        style.id='oriel-video-caption-style';
        style.textContent='[data-oriel-caption-translated="1"] .ytp-caption-window-container{opacity:0!important}';
        (document.head||document.documentElement).appendChild(style);
        state.timer=setInterval(()=>{
          if(Date.now()-state.heartbeat>2500){if(state.shown)clear();return;}
          const q=sample(), x=state.shown;
          if(!x)return;
          if(!q.p||q.p!==state.root||q.key!==x.key||state.epoch!==x.epoch||
             (q.text!==x.source && (q.time-x.time>4.5||performance.now()-x.displayed>5500))||
             (!q.text&&performance.now()-state.changed>1400))clear();
        },200);
      }
      state.heartbeat=Date.now();
      const q=state.sample();
      return JSON.stringify({text:q.text,key:q.key,epoch:state.epoch,seq:state.seq,time:state.cueTime,
        stable:(performance.now()-state.changed)/1000,
        rendered:!!state.shown&&state.shown.seq===state.seq&&state.shown.source===q.text});
    })();
    """#

    private static func renderScript(_ json: String) -> String {
        #"""
        (() => {
          const x=\#(json), s=globalThis.__orielVideo7106;
          if (!s) return false;
          const q=s.sample();
          if(!q.p||q.key!==x.key||s.epoch!==x.epoch||x.seq<s.lastSeq)return false;
          const exact=q.text===x.source;
          if(!exact && (!q.text||q.time<x.time-0.25||q.time-x.time>4.5))return false;
          if(!exact&&x.translation.trim()===x.source.trim())return false;
          s.lastSeq=x.seq;x.displayed=performance.now();
          s.heartbeat=Date.now();
          s.clear();
          // If the result is already the original language, leave native captions untouched.
          if (x.translation.trim()===x.source.trim()) {s.root=q.p;s.shown=x;return true;}
          const box=document.createElement('div');
          box.id='oriel-video-caption-overlay';
          box.setAttribute('translate','no');
          box.setAttribute('dir','auto');
          box.setAttribute('aria-hidden','true');
          box.style.cssText='position:absolute;left:5%;right:5%;bottom:13%;z-index:60;pointer-events:none;text-align:center;display:flex;flex-direction:column;align-items:center;gap:3px;font-family:system-ui,-apple-system,Arial,sans-serif;line-height:1.45;color:white;text-shadow:0 1px 3px #000;';
          const line=document.createElement('div');
          line.style.cssText='max-width:96%;white-space:pre-wrap;overflow-wrap:anywhere;padding:3px 9px;border-radius:5px;background:rgba(0,0,0,.82);font-weight:600;';
          line.style.fontSize='clamp(15px, '+Math.max(2,Math.min(5,x.size/8))+'cqw, '+Math.max(16,Math.min(36,x.size))+'px)';
          line.textContent=x.translation;
          if(x.dual) {
            const original=document.createElement('div');
            original.dir='auto';
            original.style.cssText='max-width:96%;background:rgba(0,0,0,.72);border-radius:4px;padding:2px 7px;font-size:14px;white-space:pre-wrap;';
            original.textContent=x.source;
            box.appendChild(original);
          }
          box.appendChild(line);
          s.root=q.p; s.box=box; s.shown=x;
          q.p.appendChild(box);
          q.p.setAttribute('data-oriel-caption-translated','1');
          return true;
        })();
        """#
    }
    private static let clearScript = #"""
    (() => { const s=globalThis.__orielVideo7106; if(s){s.clear();if(s.video)s.video.removeEventListener('seeking',s.onSeek);clearInterval(s.timer);delete globalThis.__orielVideo7106;} document.getElementById('oriel-video-caption-style')?.remove();return true; })();
    """#
}
