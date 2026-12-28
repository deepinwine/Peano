import SwiftUI
extension Color {
    static let desk=Color(red:0.948,green:0.956,blue:0.94)
    static let paper=Color(red:1,green:1,blue:0.994)
    static let ink=Color(red:0.092,green:0.18,blue:0.158)
    static let jade=Color(red:0.036,green:0.395,blue:0.337)
    static let glacier=Color(red:0.873,green:0.941,blue:0.909)
    static let quiet=Color(red:0.35,green:0.43,blue:0.398)
    static let hair=Color(red:0.863,green:0.887,blue:0.863)
    static let correction=Color(red:0.766,green:0.238,blue:0.179)
    static let ochre=Color(red:0.662,green:0.365,blue:0.042)
}
extension Signal {
    var color:Color {
        switch self {
        case .neutral:return .quiet
        case .right:return .jade
        case .wrong:return .correction
        case .timing,.uncertain:return .ochre
        }
    }
}
struct BrandMark:View {
    var size:CGFloat=37
    var body:some View {
        ZStack {
            RoundedRectangle(cornerRadius:size*0.29,style:.continuous)
                .fill(LinearGradient(colors:[.jade,Color(red:0.02,green:0.20,blue:0.18)],startPoint:.topLeading,endPoint:.bottomTrailing))
            HStack(alignment:.bottom,spacing:size*0.049) {
                ForEach(0..<3,id:\.self) {i in
                    Capsule().fill(i==2 ? Color(red:0.97,green:0.77,blue:0.51):.white)
                        .frame(width:size*0.156,height:size*(0.405+CGFloat(i)*0.092))
                }
            }
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}
struct DeskButton:ButtonStyle {
    var filled=false
    var selected=false
    var small=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label
            .font(.system(size:small ? 14:16,weight:.semibold))
            .lineLimit(1)
            .foregroundStyle(filled ? Color.white : selected ? Color.jade:Color.ink)
            .padding(.horizontal,small ? 12:16)
            .frame(minWidth:small ? 36:44,minHeight:small ? 36:44)
            .background(filled ? .jade : selected ? .glacier:Color.white,in:RoundedRectangle(cornerRadius:small ? 11:14,style:.continuous))
            .overlay { if !filled && !selected {RoundedRectangle(cornerRadius:small ? 11:14,style:.continuous).strokeBorder(Color.hair,lineWidth:0.8)} }
            .opacity(configuration.isPressed ? 0.72:1)
            .scaleEffect(configuration.isPressed ? 0.98:1)
    }
}
struct Glyph:View {
    var icon:String
    var title:String
    var active=false
    var side:CGFloat=42
    var action:()->Void
    var body:some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:side>38 ? 18:16,weight:.medium))
                .foregroundStyle(active ? Color.jade:Color.ink)
                .frame(width:side,height:side)
                .background(active ? Color.glacier:Color.clear,in:RoundedRectangle(cornerRadius:11))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).help(title)
    }
}
struct Switcher<T:Hashable>:View {
    var selections:[T]
    var current:T
    var compact=false
    var label:(T)->String
    var onSelect:(T)->Void
    var body:some View {
        HStack(spacing:2) {
            ForEach(selections,id:\.self) { option in
                Button {onSelect(option)} label:{
                    Text(label(option)).font(.system(size:compact ? 13:14,weight:option==current ? .semibold:.medium))
                        .lineLimit(1).minimumScaleFactor(0.84)
                        .padding(.horizontal,compact ? 9:15).frame(minHeight:compact ? 30:35)
                        .foregroundStyle(option==current ? Color.jade:.quiet)
                        .background {
                            if current==option {RoundedRectangle(cornerRadius:9,style:.continuous).fill(.white).shadow(color:.black.opacity(0.08),radius:2,y:1)}
                        }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                .accessibilityAddTraits(current==option ? [.isSelected]:[])
            }
        }.padding(3).background(Color.ink.opacity(0.056),in:RoundedRectangle(cornerRadius:12,style:.continuous))
    }
}
extension View {
    func surface(radius:CGFloat=20)->some View {
        background(Color.paper,in:RoundedRectangle(cornerRadius:radius,style:.continuous))
            .overlay {RoundedRectangle(cornerRadius:radius,style:.continuous).strokeBorder(Color.ink.opacity(0.07),lineWidth:0.8)}
            .shadow(color:Color.ink.opacity(0.038),radius:7,y:3)
    }
    func panelTitle(_ title:String,_ dismiss:@escaping ()->Void)->some View {
        navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction){Button("关闭",action:dismiss)} }
    }
}
struct MeterLights:View {
    let index:Int
    let total:Int
    let lit:Bool
    var compact=false
    var body:some View {
        HStack(spacing:compact ? 5:8) {
            ForEach(0..<min(total,9),id:\.self) {i in
                let on=index==i
                Circle().fill(on ? (i==0 ? Color.ochre:Color.jade) : Color.hair)
                    .frame(width:i==0 ? 11:8,height:i==0 ? 11:8)
                    .scaleEffect(on && lit ? 1.22:1)
                    .overlay { if on && lit { Circle().stroke(Color.jade.opacity(0.20),lineWidth:3).padding(-3)} }
            }
        }.frame(height:24).accessibilityElement().accessibilityLabel(index<0 ? "\(total) 拍":"第 \(index+1) 拍")
    }
}
