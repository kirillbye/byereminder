import Foundation
var languageCode = "system"
func L(_ key: String) -> String {
    let code = languageCode == "system" ? (Bundle.main.preferredLocalizations.first ?? "en") : languageCode
    let bundle = Bundle.main.path(forResource:code, ofType:"lproj").flatMap { Bundle(path:$0) } ?? .main
    return bundle.localizedString(forKey:key,value:key,table:nil)
}
