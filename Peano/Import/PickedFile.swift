import Foundation
struct PickedFile:Identifiable {
    let id=UUID()
    var data:Data
    var name:String
    var ext:String
    var origin:Origin
    var pages=1
}
