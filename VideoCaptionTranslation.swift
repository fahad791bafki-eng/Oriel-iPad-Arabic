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
        var cache: [String:String] = [:]
        var retry: [String:Date] = [:]
        var lastKey = ""
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .milliseconds(250))
                guard let tab = environment.activeTab, !tab.isPrivate, !tab.isShowingStartPage,
                      !tab.navigation.isLoading, let view = tab.webView, isYouTube(view.url) else {
                    try await Task.sleep(for: .seconds(1))
                    continue
                }
                let raw = try await js(Self.probeScript, on: view)
                guard current(view), let raw = raw as? String else { continue }
                let cue = try JSONDecoder().decode(Cue.self, from: Data(raw.utf8))
                guard !cue.text.isEmpty else {
                    lastKey = ""
                    try await Task.sleep(for: .milliseconds(350))
                    continue
                }
                let key = cue.key + "|" + cue.text
                if key == lastKey && cue.rendered { continue }
                if let until = retry[cue.text], until > Date() { continue }
                let translated: String?
                if let hit = cache[cue.text] {
                    translated = hit
                } else if selectedEngine == "google" {
                    translated = await ArabicPageTranslationView.google(cue.text, from: selectedSource, to: selectedTarget)
                } else if #available(iOS 26.0, macOS 26.0, *) {
                    translated = try await apple(cue.text, source: selectedSource, target: selectedTarget)
                } else {
                    translated = nil
                }
                guard current(view) else { continue }
                guard let translated, !translated.isEmpty else {
                    retry[cue.text] = Date().addingTimeInterval(4)
                    if retry.count > 300 { retry.removeAll() }
                    continue
                }
                if cache.count >= 400 { cache.removeAll(keepingCapacity: true) }
                cache[cue.text] = translated
                let payload: [String:Any] = ["key":cue.key,"source":cue.text,"translation":translated,
                                             "target":selectedTarget,"dual":bilingual,"size":size]
                let json = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
                let applied = try await js(Self.renderScript(json), on: view)
                if (applied as? Bool) == true { lastKey = key }
            } catch {
                if Task.isCancelled { return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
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
      const name = '__orielVideo7106';
      let state = globalThis[name];
      if (!state) {
        const normalize = x => (x || '').replace(/\s+/g,' ').trim();
        const player = () => {
          const all = [...document.querySelectorAll('.html5-video-player')];
          return all.filter(p => {
            const v=p.querySelector('video'), r=p.getBoundingClientRect();
            return v && r.width>100 && r.height>80 && r.bottom>0 && r.top<innerHeight;
          }).sort((a,b) => b.clientWidth*b.clientHeight-a.clientWidth*a.clientHeight)[0] || null;
        };
        const read = () => {
          const p=player();
          if (!p || p.classList.contains('ad-showing')) return {p:null,text:'',key:''};
          const v=p.querySelector('video');
          if(v.seeking || v.ended) return {p:null,text:'',key:''};
          const nodes=[...p.querySelectorAll('.ytp-caption-segment')].filter(n=>{
            const r=n.getBoundingClientRect();
            return r.width>0 && r.height>0;
          });
          const text=normalize(nodes.map(n=>n.textContent).join(' '));
          const id=new URL(location.href).searchParams.get('v') || location.pathname;
          return {p,text,key:id+'|'+(v.currentSrc||'')};
        };
        const clear = () => {
          if (state.root) state.root.removeAttribute('data-oriel-caption-translated');
          if (state.box) state.box.remove();
          state.root=null; state.box=null; state.shown=null;
        };
        state={read,clear,root:null,box:null,shown:null,heartbeat:Date.now()};
        globalThis[name]=state;
        const style=document.createElement('style');
        style.id='oriel-video-caption-style';
        style.textContent='[data-oriel-caption-translated="1"] .ytp-caption-window-container{opacity:0!important}';
        (document.head||document.documentElement).appendChild(style);
        const validate=()=>{
          if (Date.now()-state.heartbeat>2500) { if(state.shown) clear(); return; }
          if (!state.shown) return;
          const q=read();
          if (q.p!==state.root || q.key!==state.shown.key || q.text!==state.shown.source) clear();
        };
        let scheduled=false;
        state.observer=new MutationObserver(()=>{if(!scheduled){scheduled=true;requestAnimationFrame(()=>{scheduled=false;validate();});}});
        state.observer.observe(document.documentElement,{subtree:true,childList:true,characterData:true});
        state.timer=setInterval(validate,200);
      }
      state.heartbeat=Date.now();
      const q=state.read();
      if (state.shown && (q.p!==state.root || q.key!==state.shown.key || q.text!==state.shown.source)) state.clear();
      return JSON.stringify({text:q.text,key:q.key,rendered:!!state.shown && state.shown.key===q.key && state.shown.source===q.text});
    })();
    """#

    private static func renderScript(_ json: String) -> String {
        #"""
        (() => {
          const x=\#(json), s=globalThis.__orielVideo7106;
          if (!s) return false;
          const q=s.read();
          if (!q.p || q.key!==x.key || q.text!==x.source) return false;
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
    (() => { const s=globalThis.__orielVideo7106; if(s){s.clear();s.observer.disconnect();clearInterval(s.timer);delete globalThis.__orielVideo7106;} document.getElementById('oriel-video-caption-style')?.remove();return true; })();
    """#
}
