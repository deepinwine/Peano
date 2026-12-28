import Foundation

// Only the current import retains a cache. No source images or audio remain here.
actor ScanCache {
    private let cache=OpticalReader.Cache()
    func convert(_ file:PickedFile,config:ScanSettings,progress:@escaping @Sendable (Int,Int)->Void) throws->Score {
        if file.origin == .xml {return try ScoreImport.read(file.data,name:file.name)}
        return try OpticalReader.recognize(file.data,pdf:file.origin == .pdf,name:file.name,config:config,
                                           cache:cache,id:file.id,progress:progress)
    }
}
