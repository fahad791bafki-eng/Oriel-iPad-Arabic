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
        let now: Double
    }
    private struct TimedCue: Decodable {
        let start: Double
        let end: Double
        let text: String
    }
    private struct TimedTrack: Decodable {
        let key: String
        let cues: [TimedCue]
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

    private func js(_ script: String, on view: WKWebView, page: Bool = false) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            view.evaluateJavaScript(script, in: nil, in: page ? .page : world) { result in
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
        var lastTrackProbe = Date.distantPast
        var track: TimedTrack?
        var timedShown = ""
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .milliseconds(180))
                guard let tab = environment.activeTab, !tab.isPrivate, !tab.isShowingStartPage,
                      !tab.navigation.isLoading, let view = tab.webView, isYouTube(view.url) else {
                    pipeline.cancel()
                    submitted.removeAll()
                    activeEpoch = ""
                    track = nil
                    timedShown = ""
                    lastTrackProbe = .distantPast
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
                    lastTrackProbe = .distantPast
                    track = nil
                    timedShown = ""
                }
                if !cue.key.isEmpty, Date().timeIntervalSince(lastTrackProbe) >= 0.8 {
                    lastTrackProbe = Date()
                    if let rawTrack = try? await js(Self.trackScript, on: view, page: true) as? String,
                       let decoded = try? JSONDecoder().decode(TimedTrack.self, from: Data(rawTrack.utf8)),
                       decoded.key == cue.key {
                        track = decoded
                    } else { track = nil }
                }
                guard current(view) else { continue }
                let completed = pipeline.results
                pipeline.results.removeAll(keepingCapacity: true)
                var ready: [CaptionResult] = []
                for result in completed {
                    submitted.remove(result.cue.text)
                    guard result.cue.epoch == activeEpoch else { continue }
                    if let translated = result.translated, !translated.isEmpty {
                        if cache.count >= 600 { cache.removeAll(keepingCapacity: true) }
                        cache[result.cue.text] = translated
                        if result.cue.seq >= 0 { ready.append(result) }
                    } else {
                        retry[result.cue.text] = Date().addingTimeInterval(3)
                    }
                }
                if retry.count > 400 { retry = retry.filter { $0.value > Date() } }
                let timed = track?.key == cue.key ? (track?.cues ?? []) : []
                let active = timed.last(where: { $0.start <= cue.now + 0.04 && $0.end > cue.now })
                var usingTimed = false
                if let active, let hit = cache[active.text], !hit.isEmpty,
                   hit.trimmingCharacters(in: .whitespacesAndNewlines) != active.text.trimmingCharacters(in: .whitespacesAndNewlines) {
                    let id = "\(cue.epoch)|\(active.start)|\(active.text)"
                    if id == timedShown && cue.rendered { usingTimed = true }
                    else {
                        let payload: [String:Any] = ["key":cue.key,"epoch":cue.epoch,"seq":cue.seq,
                            "time":active.start,"end":active.end,"source":active.text,"translation":hit,
                            "target":selectedTarget,"dual":bilingual,"size":size,"timed":true]
                        let json = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
                        usingTimed = (try await js(Self.renderScript(json), on: view) as? Bool) == true
                        if usingTimed { timedShown = id }
                    }
                }
                if !usingTimed, !cue.text.isEmpty, !cue.rendered, let hit = cache[cue.text] {
                    ready.append(CaptionResult(cue: cue, translated: hit))
                }
                for result in (usingTimed ? [] : ready.sorted(by: { $0.cue.seq > $1.cue.seq })) {
                    guard current(view), let translated = result.translated else { break }
                    let payload: [String:Any] = ["key":result.cue.key,"epoch":result.cue.epoch,
                        "seq":result.cue.seq,"time":result.cue.time,"source":result.cue.text,
                        "translation":translated,"target":selectedTarget,"dual":bilingual,"size":size]
                    let json = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
                    if (try await js(Self.renderScript(json), on: view) as? Bool) == true { break }
                }

                // Prefer upcoming timestamped captions; retain the visible-caption fallback.
                let candidates = timed.filter { $0.end > cue.now && $0.start < cue.now + 20 }
                var next: Cue?
                if let item = candidates.first(where: {
                    cache[$0.text] == nil && !submitted.contains($0.text) &&
                    (retry[$0.text] ?? .distantPast) <= Date()
                }) {
                    next = Cue(text: item.text, key: cue.key, rendered: false, epoch: cue.epoch,
                               seq: -1, time: item.start, stable: 1, now: cue.now)
                } else if !usingTimed && !cue.text.isEmpty && !cue.rendered &&
                          cache[cue.text] == nil && !submitted.contains(cue.text) &&
                          (retry[cue.text] ?? .distantPast) <= Date() {
                    next = cue
                }
                guard let request = next, pipeline.tasks.count < 3,
                      Date().timeIntervalSince(lastSubmit) >= 0.16 else { continue }
                let requestID = UUID()
                submitted.insert(request.text)
                lastSubmit = Date()
                pipeline.tasks[requestID] = Task { @MainActor in
                    let translated: String?
                    if selectedEngine == "google" {
                        translated = await Self.google(request.text, from: selectedSource, to: selectedTarget, session: network)
                    } else if #available(iOS 26.0, macOS 26.0, *) {
                        translated = try? await apple(request.text, source: selectedSource, target: selectedTarget)
                    } else {
                        translated = nil
                    }
                    guard !Task.isCancelled else { return }
                    pipeline.results.append(CaptionResult(cue: request, translated: translated))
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
             (x.timed ? (q.time<x.time-0.1||q.time>=x.end) :
               ((q.text!==x.source && (q.time-x.time>2.0||performance.now()-x.displayed>3000))||
                (!q.text&&performance.now()-state.changed>900))))clear();
        },200);
      }
      state.heartbeat=Date.now();
      const q=state.sample();
      return JSON.stringify({text:q.text,key:q.key,epoch:state.epoch,seq:state.seq,time:state.cueTime,
        stable:(performance.now()-state.changed)/1000,now:q.time,
        rendered:!!state.shown&&(state.shown.timed ? q.time>=state.shown.time-0.1&&q.time<state.shown.end : state.shown.seq===state.seq&&state.shown.source===q.text)});
    })();
    """#

    private static func renderScript(_ json: String) -> String {
        #"""
        (() => {
          const x=\#(json), s=globalThis.__orielVideo7106;
          if (!s) return false;
          const q=s.sample();
          if(!q.p||q.key!==x.key||s.epoch!==x.epoch||(!x.timed&&x.seq<s.lastSeq))return false;
          const exact=q.text===x.source;
          if(x.timed) {
            if(q.time<x.time-0.1||q.time>=x.end)return false;
          } else {
            if(s.shown?.timed&&q.time<s.shown.end)return false;
            if(!exact && (!q.text||q.time<x.time-0.25||q.time-x.time>2.0))return false;
          }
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

    // Use public captions already exposed by the active player, when available.
    // No audio capture, credentials extraction, or forced caption activation.
    private static let trackScript = #"""
    (() => {
      const empty=key=>JSON.stringify({key,cues:[]});
      const p=[...document.querySelectorAll('.html5-video-player')].filter(p=>{
        const r=p.getBoundingClientRect();
        return p.querySelector('video')&&r.width>100&&r.height>80&&r.bottom>0&&r.top<innerHeight;
      }).sort((a,b)=>b.clientWidth*b.clientHeight-a.clientWidth*a.clientHeight)[0];
      if(!p||p.classList.contains('ad-showing'))return empty('');
      const v=p.querySelector('video'), now=v.currentTime;
      const id=new URL(location.href).searchParams.get('v')||location.pathname;
      const key=id+'|'+(v.currentSrc||'');
      if(v.seeking||v.ended||!Number.isFinite(now))return empty(key);
      const clean=t=>(t||'').replace(/\s+/g,' ').trim();
      const visible=!!p.querySelector('.ytp-caption-segment');
      const cc=p.querySelector('.ytp-subtitles-button');
      const pressed=cc?.getAttribute('aria-pressed');
      let on=false;
      try {on=typeof p.isSubtitlesOn==='function'&&p.isSubtitlesOn();}catch{}
      if(pressed==='false'&&!on)return empty(key);
      const native=[...v.textTracks].find(t=>t.mode==='showing'&&(t.kind==='captions'||t.kind==='subtitles'));
      const windowed=rows=>rows.filter(c=>c.end>now-0.3&&c.start<now+25&&c.text).slice(0,40);
      if(native?.cues?.length){
        const rows=[...native.cues].map(c=>({start:c.startTime,end:c.endTime,text:clean(c.text)}));
        return JSON.stringify({key,cues:windowed(rows)});
      }
      if(!visible&&!on&&pressed!=='true')return empty(key);
      let response=null, selected=null;
      try {response=p.getPlayerResponse?.();selected=p.getOption?.('captions','track');}catch{}
      if(!response?.captions && window.ytInitialPlayerResponse?.videoDetails?.videoId===id)response=window.ytInitialPlayerResponse;
      if(response?.videoDetails?.videoId!==id)return empty(key);
      const tracks=response?.captions?.playerCaptionsTracklistRenderer?.captionTracks||[];
      // Never guess a track if the user selected another language.
      const lang=selected?.languageCode;
      const chosen=lang ? (tracks.find(t=>t.languageCode===lang&&(!selected.kind||t.kind===selected.kind))||tracks.find(t=>t.languageCode===lang)) :
          (tracks.length===1?tracks[0]:null);
      if(!chosen?.baseUrl)return empty(key);
      let url;
      try {url=new URL(chosen.baseUrl,location.href);}catch{return empty(key);}
      if(url.protocol!=='https:'||!(url.hostname==='youtube.com'||url.hostname.endsWith('.youtube.com'))||url.pathname!=='/api/timedtext')return empty(key);
      url.searchParams.set('fmt','json3');
      if(selected?.translationLanguage?.languageCode)url.searchParams.set('tlang',selected.translationLanguage.languageCode);
      const signature=key+'|'+url.href;
      let st=globalThis.__orielTimedTrack7108;
      if(st?.signature!==signature) {
        st={signature,rows:[],loading:false,retry:0};
        globalThis.__orielTimedTrack7108=st;
      }
      if(!st.loading&&!st.rows.length&&Date.now()>st.retry){
        st.loading=true;
        st.retry=Date.now()+30000;
        fetch(url.href,{credentials:'same-origin',signal:AbortSignal.timeout(6000)})
          .then(r=>{if(!r.ok)throw Error('captions');return r.json();})
          .then(data=>{
            const rows=(data.events||[]).filter(e=>Array.isArray(e.segs)&&e.dDurationMs>0).map(e=>({
              start:e.tStartMs/1000,end:(e.tStartMs+e.dDurationMs)/1000,
              text:clean(e.segs.map(s=>s.utf8||'').join(''))
            })).filter(e=>Number.isFinite(e.start)&&Number.isFinite(e.end)&&e.text).sort((a,b)=>a.start-b.start);
            if(globalThis.__orielTimedTrack7108===st)st.rows=rows.slice(0,30000);
          }).catch(()=>{}).finally(()=>{st.loading=false;});
      }
      return JSON.stringify({key,cues:windowed(st.rows)});
    })();
    """#

    private static let clearScript = #"""
    (() => { const s=globalThis.__orielVideo7106; if(s){s.clear();if(s.video)s.video.removeEventListener('seeking',s.onSeek);clearInterval(s.timer);delete globalThis.__orielVideo7106;} document.getElementById('oriel-video-caption-style')?.remove();return true; })();
    """#
}
