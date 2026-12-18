import SwiftUI

let accent = Color(red:0.97,green:0.19,blue:0.23)
let palette: [Color] = [.blue,.indigo,.orange,.green,accent,.purple,.gray,.pink,.teal,.brown]
let symbols = ["bell.fill","book.fill","briefcase.fill","person.fill","cart.fill","heart.fill","gift.fill","tag.fill","phone.fill","pills.fill","house.fill","car.fill","star.fill","flag.fill","clock.fill","checkmark.circle.fill"]
let delays = [5,10,15,30,60]
func tone(_ index: Int?) -> Color {
    guard let index, palette.indices.contains(index) else { return accent }
    return palette[index]
}
extension Folder {
    var label: String { builtin ? L(name) : name }
}
struct AppearanceGrid: View {
    @Binding var color: Int?
    @Binding var icon: String
    var automatic = true
    var body: some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:34))],spacing:10) {
            ForEach(palette.indices,id:\.self) { i in
                Button { color = i } label: {
                    Circle().fill(palette[i]).frame(width:30,height:30).overlay {
                        if color == i { Image(systemName:"checkmark").foregroundStyle(.white) }
                    }
                }.accessibilityLabel(L("Color") + " \(i+1)")
            }
        }.buttonStyle(.plain)
        LazyVGrid(columns:[GridItem(.adaptive(minimum:36))],spacing:8) {
            ForEach(symbols,id:\.self) { s in
                Button { icon = s } label: {
                    Image(systemName:s).frame(width:34,height:34)
                        .foregroundStyle(icon == s ? tone(color) : Color.secondary)
                        .background(icon == s ? tone(color).opacity(0.13) : Color.clear,in:Circle())
                }
            }
        }.buttonStyle(.plain)
        if automatic { Button(L("Use category style")) { color = nil; icon = "" } }
    }
}
struct SoundPicker: View {
    @Binding var choice: String
    @EnvironmentObject var vm: ReminderManager
    var body: some View {
        HStack {
            Picker(L("Sound"),selection:$choice) {
                ForEach(SoundManager.options,id:\.self) { s in Text(L(s)).tag(s) }
            }
            Button { do { try SoundManager.play(choice) } catch { vm.message = error.localizedDescription } }
            label: { Image(systemName:"play.circle").font(.title2) }.buttonStyle(.borderless).disabled(choice == "Silent")
        }
    }
}
struct AlertsEditor: View {
    @Binding var snooze: Int
    @Binding var advance: Int
    @Binding var nag: Int
    @Binding var attempts: Int
    var body: some View {
        MinutePicker(title:"Snooze",value:$snooze,options:delays)
        MinutePicker(title:"In advance",value:$advance,options:[0,5,10,15,30,60,120,1440,10080])
        Stepper(L("Extra alerts") + " · \(attempts)",value:$attempts,in:0...60)
        if attempts > 0 {
            MinutePicker(title:"Interval",value:$nag,options:[1]+delays)
            Stepper(L("Custom") + " · \(nag) " + L("min"),value:$nag,in:1...1440)
        }
    }
}
struct MinutePicker: View {
    let title: String
    @Binding var value: Int
    let options: [Int]
    var body: some View {
        Picker(L(title),selection:$value) {
            ForEach(Array(Set(options+[value])).sorted(),id:\.self) { i in
                Text(i == 0 ? L("Off") : "\(i) " + L("min")).tag(i)
            }
        }
    }
}
struct ErrorNote: ViewModifier {
    @EnvironmentObject var vm: ReminderManager
    func body(content: Content) -> some View {
        content.alert("Bye Reminder",isPresented:Binding(get:{ vm.message != nil },set:{ if !$0 { vm.message = nil } })) {
            Button("OK") { vm.message = nil }
        } message: { Text(vm.message ?? "") }
    }
}
