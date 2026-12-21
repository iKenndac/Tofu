import Foundation

struct DataImportContext: Identifiable, Hashable, Equatable {
    enum DataType: Hashable, Equatable {
        case migration
        case backup
    }
    let scopedUrl: SecurityScopedURL
    let data: Data
    let type: DataType
    var id: DataImportContext { return self }
}
