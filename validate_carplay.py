import plistlib, re, sys, json

base = r"C:\Users\Administrator\Desktop\潮音APP\ios\App\App"

def check_plist(p):
    with open(p, "rb") as f:
        d = plistlib.load(f)
    return d

ip = check_plist(base + r"\Info.plist")
print("Info.plist OK, keys:", len(ip))
print("UISceneConfigurations:", json.dumps(ip.get("UISceneConfigurations"), ensure_ascii=False))
print("UIBackgroundModes:", ip.get("UIBackgroundModes"))

en = check_plist(base + r"\App.entitlements")
print("entitlements OK:", en)

pbx = r"C:\Users\Administrator\Desktop\潮音APP\ios\App\App.xcodeproj\project.pbxproj"
src = open(pbx, encoding="utf-8").read()
print("pbx braces:", src.count("{") - src.count("}"), "parens:", src.count("(") - src.count(")"))
for token in ["C1A9000128D1A5F800ABCD01", "C1A9000228D1A5F800ABCD01",
              "C1A9000328D1A5F800ABCD01", "C1A9000428D1A5F800ABCD01",
              "C1A9000528D1A5F800ABCD01", "C1A9000628D1A5F800ABCD01",
              "C1A9000728D1A5F800ABCD01"]:
    print(token, "count", src.count(token))
print("entitlements build setting count:", src.count("CODE_SIGN_ENTITLEMENTS = App/App.entitlements;"))
print("CarPlay.framework ref:", src.count("CarPlay.framework"))

for f in ["CarPlaySceneDelegate.swift", "ChaoyinCarPlayCore.swift"]:
    s = open(base + "\\" + f, encoding="utf-8").read()
    print(f, "lines", s.count("\n"), "braces", s.count("{") - s.count("}"), "brackets", s.count("[") - s.count("]"))
