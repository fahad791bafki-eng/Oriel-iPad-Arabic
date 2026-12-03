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
s=s.replace('CURRENT_PROJECT_VERSION: "71"','CURRENT_PROJECT_VERSION: "7102"')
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
