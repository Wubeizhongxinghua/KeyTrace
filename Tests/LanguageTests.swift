import Foundation

@main struct LanguageTests {
    static func main() {
        precondition(!UIStrings.usesEnglish("zh-Hans-CN") && !UIStrings.usesEnglish("zh-Hant"))
        precondition(UIStrings.usesEnglish("en-CA") && UIStrings.usesEnglish("it-IT"))
        let day=Calendar.current.date(from:DateComponents(year:2025,month:5,day:15))!
        for english in [false,true,false] {
            UIStrings.english=english
            precondition(Format.date(day)==(english ? "May 15":"5月15日"))
            precondition(Format.length(97)==(english ? "1 min 37 s":"1 分 37 秒"))
            precondition(Format.date(day,"yyyy年M月d日  EEEE").contains(english ? "Thursday":"星期四"))
            precondition(Format.clock(97)=="01:37")
            precondition(Format.pitch(60)=="C4")
        }
        print("PASS language switching, formatting and stable pitch/time")
    }
}
