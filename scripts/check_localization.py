"""Checks catalogs: en source, all 28 languages present, format specifiers match."""
import json,re,sys,os
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),".."))
LANGS="ar bn da de es fi fr he hi hu id it ja ko nb nl pl pt-BR ru sv ta th tr uk ur vi zh-Hans zh-Hant".split()
bad=0
for t in ["InstaReply","InstaReplyKeyboard"]:
    for cat in ["Localizable","InfoPlist"]:
        d=json.load(open(f"InstaReply/{t}/{cat}.xcstrings")); assert d["sourceLanguage"]=="en"
        for k,v in d["strings"].items():
            if v.get("shouldTranslate") is False: continue
            loc=v["localizations"]
            loc.setdefault("en",{"stringUnit":{"value":k}})
            for l in ["en"]+LANGS:
                if l not in loc: print("missing",t,cat,k,l); bad+=1; continue
                a=sorted(re.findall(r"%[-+0-9.]*l*[dsf@]",loc["en"]["stringUnit"]["value"]))
                b=sorted(re.findall(r"%[-+0-9.]*l*[dsf@]",loc[l]["stringUnit"]["value"]))
                if a!=b: print("fmt",t,k,l); bad+=1
print("problems:",bad); sys.exit(bad>0)
