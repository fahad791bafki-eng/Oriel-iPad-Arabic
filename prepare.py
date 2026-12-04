#!/usr/bin/env python3
import json, pathlib, plistlib, re, sys
root=pathlib.Path(sys.argv[1]).resolve(); p=root/'project.yml'; s=p.read_text()
def once(old,new):
 global s
 if s.count(old)!=1: raise SystemExit('Unexpected project.yml structure: '+old)
 s=s.replace(old,new,1)
once('  xcodeVersion: "16.0"','  xcodeVersion: "26.0"')
s, n = re.subn(r'(?m)^( +)INFOPLIST_KEY_UILaunchScreen_Generation: YES\s*$', r'\1INFOPLIST_KEY_UILaunchScreen_Generation: NO', s)
if n != 1: raise SystemExit('Expected one launch-screen generation setting')
once('      - path: Resources/Assets.xcassets','      - path: Resources/Localization\n        buildPhase: resources\n      - path: Resources/Assets.xcassets')
once('      properties:\n        CFBundleURLTypes:', '      properties:\n        UILaunchStoryboardName: LaunchScreen\n        CFBundleLocalizations: [en, ar]\n        CFBundleURLTypes:')
s=s.replace('CURRENT_PROJECT_VERSION: "71"','CURRENT_PROJECT_VERSION: "7108"')
p.write_text(s)
loc=root/'Resources/Localization'; (loc/'Base.lproj').mkdir(parents=True,exist_ok=True)
(loc/'Base.lproj/LaunchScreen.storyboard').write_text('''<?xml version="1.0" encoding="UTF-8"?>
<document type="com.apple.InterfaceBuilder3.CocoaTouch.Storyboard.XIB" version="3.0" toolsVersion="23000" targetRuntime="iOS.CocoaTouch" propertyAccessControl="none" useAutolayout="YES" launchScreen="YES" useTraitCollections="YES" useSafeAreas="YES" colorMatched="YES" initialViewController="VC-01-AAA">
    <device id="ipad11_0" orientation="landscape" appearance="light"/>
    <dependencies>
        <deployment identifier="iOS"/>
        <plugIn identifier="com.apple.InterfaceBuilder.IBCocoaTouchPlugin" version="23000"/>
        <capability name="Safe area layout guides" minToolsVersion="9.0"/>
        <capability name="System colors in document resources" minToolsVersion="11.0"/>
    </dependencies>
    <scenes>
        <scene sceneID="SC-01-AAA">
            <objects>
                <viewController id="VC-01-AAA" sceneMemberID="viewController">
                    <view key="view" contentMode="scaleToFill" id="VW-01-AAA">
                        <rect key="frame" x="0.0" y="0.0" width="1194" height="834"/>
                        <autoresizingMask key="autoresizingMask" widthSizable="YES" heightSizable="YES"/>
                        <viewLayoutGuide key="safeArea" id="SA-01-AAA"/>
                        <color key="backgroundColor" systemColor="systemBackgroundColor"/>
                    </view>
                </viewController>
                <placeholder placeholderIdentifier="IBFirstResponder" id="FR-01-AAA" sceneMemberID="firstResponder"/>
            </objects>
        </scene>
    </scenes>
    <resources><systemColor name="systemBackgroundColor"><color white="1" alpha="1" colorSpace="custom" customColorSpace="genericGamma22GrayColorSpace"/></systemColor></resources>
</document>
''')
translations=json.loads((pathlib.Path(__file__).parent/'ar.json').read_text())
translations.update(json.loads("{\"Controls\":\"التحكم\",\"Built for play. Still private.\":\"أداء سريع وخصوصية دائمًا.\",\"Suggested\":\"مقترحات\",\"SUGGESTED\":\"مقترحات\",\"Recent\":\"الأخيرة\",\"RECENT\":\"الأخيرة\",\"Favorites\":\"المفضلة\",\"Browser\":\"المتصفح\",\"Privacy & media\":\"الخصوصية والوسائط\",\"What Oriel stores\":\"البيانات المحفوظة\",\"Accounts & sync\":\"الحسابات والمزامنة\",\"Default browser\":\"المتصفح الافتراضي\",\"About Oriel\":\"حول Oriel\",\"Active profile\":\"الملف الشخصي النشط\",\"Extension theme\":\"سمة الإضافة\",\"Get extensions\":\"الحصول على الملحقات\",\"Manage Profiles…\":\"إدارة الملفات الشخصية…\",\"New Profile…\":\"ملف شخصي جديد…\",\"Switch profile\":\"تبديل الملف الشخصي\",\"Sign in\":\"تسجيل الدخول\",\"Sign in to Google\":\"تسجيل الدخول إلى Google\",\"Address and search\":\"العنوان والبحث\",\"Clear address\":\"مسح العنوان\",\"Stop loading\":\"إيقاف التحميل\",\"Clear search\":\"مسح البحث\",\"Secure connection\":\"اتصال آمن\",\"Connection security unknown\":\"أمان الاتصال غير معروف\",\"Oriel start page\":\"صفحة Oriel الرئيسية\",\"Translate Page…\":\"ترجمة الصفحة…\",\"Pulse controls\":\"إعدادات الأداء\",\"Performance\":\"الأداء\",\"Live page engines\":\"عدد الصفحات النشطة\",\"Unload idle background tabs sooner\":\"تحرير التبويبات الخاملة مبكرًا\",\"Data Saver (block images)\":\"توفير البيانات (حجب الصور)\",\"Network Saver (block media & fonts)\":\"توفير الشبكة (حجب الوسائط والخطوط)\",\"Lucid Mode (sharpen media)\":\"تحسين حدة الوسائط\",\"Battery Saver (follow Low Power Mode)\":\"توفير البطارية (يتبع وضع الطاقة المنخفضة)\",\"Block media autoplay\":\"منع التشغيل التلقائي للوسائط\",\"Hibernate background tabs\":\"إسبات تبويبات الخلفية\",\"Unmute active tab\":\"إلغاء كتم التبويب النشط\",\"Mute active tab\":\"كتم التبويب النشط\",\"Soundscape\":\"الأصوات المحيطة\",\"Ambience\":\"الصوت المحيط\",\"Show Pulse Corner\":\"إظهار لوحة Pulse\",\"Page engine\":\"محرك عرض الصفحات\",\"Protection off\":\"الحماية متوقفة\",\"Turn Shields on to block trackers\":\"فعّل الحماية لمنع المتتبعات\",\"Dashboard\":\"لوحة المعلومات\",\"Blocked\":\"المحظورة\",\"Cookies blocked\":\"ملفات الارتباط المحظورة\",\"HTTPS upgrades\":\"ترقيات HTTPS\",\"Blocked all time\":\"المحظورة إجمالًا\",\"Cookies all time\":\"ملفات الارتباط إجمالًا\",\"Time saved all time\":\"الوقت الموفر إجمالًا\",\"Private browsing\":\"التصفح الخاص\",\"Open Private Tab\":\"فتح تبويب خاص\",\"Decision\":\"القرار\",\"Disable JavaScript\":\"تعطيل JavaScript\",\"Enable JavaScript\":\"تمكين JavaScript\",\"Focus Mode\":\"وضع التركيز\",\"Exit Focus Mode\":\"إنهاء وضع التركيز\",\"Install as Web App\":\"تثبيت كتطبيق ويب\",\"Autofill Password…\":\"تعبئة كلمة المرور تلقائيًا…\",\"Hide Element…\":\"إخفاء عنصر…\",\"Browse extensions and themes in Oriel Store. Manage installed ones under Extensions.\":\"تصفح الإضافات والسمات في متجر Oriel وأدر المثبت منها من قسم الملحقات.\",\"Install a Chrome, Firefox, or Safari theme package (manifest with a theme key) to see it here.\":\"ثبّت حزمة سمة متوافقة مع Chrome أو Firefox أو Safari لتظهر هنا.\",\"Show images and reload\":\"إظهار الصور وإعادة التحميل\",\"Show images\":\"إظهار الصور\",\"Search or enter a URL\":\"ابحث أو أدخل رابطًا\",\"WebKit-safe limits — not a system CPU/RAM gauge.\":\"حدود متوافقة مع WebKit، وليست مقياسًا لاستهلاك المعالج والذاكرة.\",\"4 (strict)\":\"4 (محدود)\",\"8 (default)\":\"8 (افتراضي)\",\"Local procedural tones only — nothing is uploaded or streamed from a third party.\":\"أصوات محلية فقط، دون رفع أو بث من جهة خارجية.\"}"))
for lang in ('en','ar'):
 d=loc/(lang+'.lproj');d.mkdir(exist_ok=True)
 def write(name, mapping):
  (d/name).write_text(''.join(json.dumps(k,ensure_ascii=False)+' = '+json.dumps(v,ensure_ascii=False)+';\n' for k,v in mapping.items()),encoding='utf-8')
 write('Localizable.strings',translations if lang=='ar' else {k:k for k in translations})
 if lang=='ar': write('InfoPlist.strings',{'NSCameraUsageDescription':'يحتاج Oriel إلى الكاميرا عندما يطلبها الموقع.','NSMicrophoneUsageDescription':'يحتاج Oriel إلى الميكروفون عندما يطلبه الموقع.','NSLocationWhenInUseUsageDescription':'يحتاج Oriel إلى الموقع الجغرافي عندما يطلبه الموقع.'})
keys=set(translations); hits=set()
for f in (root/'Sources').rglob('*.swift'):
 if 'ThirdParty' in f.parts: continue
 text=f.read_text(errors='replace')
 hits.update(k for k in keys if json.dumps(k,ensure_ascii=False) in text)
print(f'Arabic dictionary: {len(keys)} entries; {len(hits)} exact Swift literal candidates (not runtime coverage).')
print('Prepared project.yml, adaptive launch storyboard, Arabic and English resources.')


# Native translation integration. Keep the original view for iOS 17 / macOS 14.
import shutil
source_dir=root/'Sources/PlatformUI'
shutil.copyfile(pathlib.Path(__file__).parent/'ArabicPageTranslationView.swift',source_dir/'ArabicPageTranslationView.swift')
view=source_dir/'TranslatePageView.swift'
v=view.read_text()
assert v.count('struct TranslatePageView: View {')==1
v=v.replace('struct TranslatePageView: View {','private struct LegacyTranslatePageView: View {',1)
v+='''
struct TranslatePageView: View {
    var body: some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            ArabicPageTranslationView()
        } else {
            LegacyTranslatePageView()
        }
    }
}
'''
view.write_text(v)
shell=source_dir/'BrowserShellView.swift'
v=shell.read_text()
anchor='                padTrailingChrome(environment: environment, tab: tab)'
assert v.count(anchor)==1, 'iPad toolbar layout changed'
v=v.replace(anchor,'''                Button {
                    environment.showTranslate = true
                } label: {
                    Image(systemName: "character.bubble")
                        .font(.system(size: 19, weight: .medium))
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel("ترجمة الصفحة")
                .disabled(tab.isShowingStartPage)
'''+anchor)
shell.write_text(v)
print('Build 7102: native Arabic translation, iPad toolbar button, legacy fallback.')


# Build 7103: preserve images even when iPad Low Power Mode is active.
def patch_file(path, old, new, count=1):
 f=root/path
 t=f.read_text()
 actual=t.count(old)
 if actual != count:
  raise SystemExit(f'Unexpected patch anchor {path}: expected {count}, got {actual}: {old[:100]}')
 f.write_text(t.replace(old,new))
 
patch_file('Sources/Settings/BrowserSettings.swift',
'''    /// Effective data-saver flag (manual toggle, or battery auto when enabled).
    var effectiveDataSaver: Bool {
        guard edition.isPulse else { return false }
        if pulseDataSaver { return true }
        return pulseBatterySaver && ProcessInfo.processInfo.isLowPowerModeEnabled
    }''',
'''    /// Image blocking is explicit only. Low Power Mode still limits the live WebView pool.
    var effectiveDataSaver: Bool {
        edition.isPulse && pulseDataSaver
    }''')
patch_file('Sources/Settings/BrowserSettings.swift',
'''        self.defaults = defaults
        if let raw = defaults.string(forKey: searchEngineKey),''',
'''        self.defaults = defaults
        // One-time display repair; retain all browsing data and the battery saver.
        // The user may explicitly turn on media/data saving again later.
        if !defaults.bool(forKey: "oriel.arabic7103MediaRepair") {
            defaults.set(false, forKey: "oriel.pulseDataSaver")
            defaults.set(false, forKey: "oriel.pulseNetworkSaver")
            defaults.set(true, forKey: "oriel.arabic7103MediaRepair")
        }
        if let raw = defaults.string(forKey: searchEngineKey),''')
patch_file('Sources/PlatformUI/BrowserShellView.swift',
'''        Button("Translate Page…") {
            environment.showTranslate = true
        }
        .disabled(tab.isShowingStartPage)''',
'''        Button("Translate Page…") {
            environment.showTranslate = true
        }
        .disabled(tab.isShowingStartPage)
        Button {
            environment.settings.pulseDataSaver = false
            environment.settings.pulseNetworkSaver = false
            environment.syncPulseRuntimeFlags()
            environment.icloudSync.noteLocalChange()
            tab.reload()
        } label: {
            Label("Show images and reload", systemImage: "photo.on.rectangle")
        }
        .disabled(tab.isShowingStartPage)''')
# Match the existing native chrome rather than inventing another button style.
patch_file('Sources/PlatformUI/BrowserShellView.swift',
'''                Button {
                    environment.showTranslate = true
                } label: {
                    Image(systemName: "character.bubble")
                        .font(.system(size: 19, weight: .medium))
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel("ترجمة الصفحة")
                .disabled(tab.isShowingStartPage)''',
'''                chromeIconButton(
                    systemName: "character.bubble",
                    label: "Translate Page",
                    accent: environment.settings.brandColor,
                    size: OrielLayout.navButtonSize
                ) {
                    environment.showTranslate = true
                }
                .disabled(tab.isShowingStartPage)''')
patch_file('Sources/PlatformUI/BrowserShellView.swift',
'''        return HStack(spacing: 8) {
            ProfileSwitcherControl(style: .chip)''',
'''        return HStack(spacing: 6) {
            ProfileSwitcherControl(style: .icon)''')
# Keep URL syntax readable LTR without changing the browser or site's RTL layout.
patch_file('Sources/PlatformUI/AddressBarView.swift',
'''                TextField(searchEngine.addressBarPlaceholder, text: $tab.navigation.addressBarText)
                    .textFieldStyle(.plain)''',
'''                TextField("Search or enter address", text: $tab.navigation.addressBarText)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .environment(\.layoutDirection,
                        tab.navigation.addressBarText.contains("://") ? .leftToRight :
                        (Locale.preferredLanguages.first?.hasPrefix("ar") == true ? .rightToLeft : .leftToRight))''')
# Localize runtime String values as well as literal SwiftUI labels.
for path,old,new in [
 ('Sources/PlatformUI/StartPageView.swift','Text(title)','Text(NSLocalizedString(title, comment: "Start page label"))'),
 ('Sources/PlatformUI/StartPageView.swift','Text(EditionBranding.tagline(for: edition))','Text(NSLocalizedString(EditionBranding.tagline(for: edition), comment: "Edition tagline"))'),
 ('Sources/PlatformUI/SettingsView.swift','Text(title)','Text(NSLocalizedString(title, comment: "Settings label"))'),
 ('Sources/PlatformUI/PrivacyShieldView.swift','Text(title)','Text(NSLocalizedString(title, comment: "Privacy statistic"))')
]:
 f=root/path; t=f.read_text()
 if old not in t: raise SystemExit('Missing runtime localization anchor '+path)
 f.write_text(t.replace(old,new))
patch_file('Sources/PlatformUI/StartPageView.swift',
'''            Label(title, systemImage: systemImage)''',
'''            Label(NSLocalizedString(title, comment: "Start page action"), systemImage: systemImage)''')
patch_file('Sources/PlatformUI/PulsePerformanceView.swift',
'''Oriel Pulse can limit live page engines, block images (Data Saver), react to Low Power Mode, and play local ambience. This is not a system CPU, RAM, or network governor — WebKit does not expose that.''',
'''Oriel Pulse manages live tabs, optional image blocking, and local ambience. Low Power Mode no longer blocks images automatically.''')
patch_file('Sources/PlatformUI/PulsePerformanceView.swift',
'''Data Saver blocks images. Network Saver blocks media and fonts. Lucid Mode is a CSS filter only — not a new GPU engine. Battery Saver tightens the engine cap in Low Power Mode.''',
'''Data Saver blocks images only when enabled manually. Battery Saver limits active tabs without hiding images. Network Saver blocks media and fonts.''')
# Add translated strings to the resource files for the modified help text.
for lang in ('en','ar'):
 path=loc/(lang+'.lproj')/'Localizable.strings'
 more={
  'Oriel Pulse manages live tabs, optional image blocking, and local ambience. Low Power Mode no longer blocks images automatically.':'يدير Pulse التبويبات النشطة وحجب الصور الاختياري والأصوات المحلية. لا يحجب وضع الطاقة المنخفضة الصور تلقائيًا بعد الآن.',
  'Data Saver blocks images only when enabled manually. Battery Saver limits active tabs without hiding images. Network Saver blocks media and fonts.':'يحجب توفير البيانات الصور عند تفعيله يدويًا فقط. يحد توفير البطارية من التبويبات النشطة دون إخفاء الصور. يحجب توفير الشبكة الوسائط والخطوط.'
 }
 with path.open('a',encoding='utf-8') as f:
  for key,val in more.items(): f.write(json.dumps(key,ensure_ascii=False)+' = '+json.dumps(val if lang=='ar' else key,ensure_ascii=False)+';\n')
print('Build 7103: explicit-only image blocking, media settings migration, image recovery action, localized UI and toolbar polish.')

print('Build 7104: content-first language detection, mixed-language filtering, article priority, persistent engine preference.')


# Continuous translation worker lives in the persistent browser shell, not the sheet.
shutil.copyfile(pathlib.Path(__file__).parent/'ContinuousPageTranslation.swift',source_dir/'ContinuousPageTranslation.swift')
patch_file('Sources/PlatformUI/BrowserShellView.swift',
'''        .sheet(isPresented: $environment.showTranslate) {
            TranslatePageView()''',
'''        .overlay(alignment: .topLeading) {
            if #available(iOS 18.0, macOS 15.0, *) {
                ContinuousPageTranslation()
            }
        }
        .sheet(isPresented: $environment.showTranslate) {
            TranslatePageView()''')
print('Build 7105: continuous foreground translation, new DOM text and navigation, opt-in persistent preference.')


# Video captions are handled independently of webpage translation.
shutil.copyfile(pathlib.Path(__file__).parent/'VideoCaptionTranslation.swift',source_dir/'VideoCaptionTranslation.swift')
patch_file('Sources/PlatformUI/BrowserShellView.swift',
'''                ContinuousPageTranslation()
            }
        }
        .sheet(isPresented: $environment.showTranslate)''',
'''                ZStack {
                    ContinuousPageTranslation()
                    VideoCaptionTranslation()
                }
            }
        }
        .sheet(isPresented: $environment.showTranslate)''')
print('Build 7106: YouTube CC translation overlay, synchronized cues, Arabic/bilingual display, and caption size settings.')

print('Build 7107: nonblocking caption pipeline, three concurrent requests, connection reuse, ordered results, bounded caption lag, seek reset.')

print('Build 7108: timed caption prefetch when available, playback-clock display, two-second live fallback window.')
