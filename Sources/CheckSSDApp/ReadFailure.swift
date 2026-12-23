import Foundation

enum ReadFailure: Equatable {
    case inaccessible
    case cloudOnly
    case readError

    init(_ error: Error) {
        switch posixErrno(of: error) {
        case EACCES, EPERM, ENOENT:
            self = .inaccessible
        case EDEADLK:
            // What reading a dataless file returns while materialization is off.
            self = .cloudOnly
        default:
            self = .readError
        }
    }
}

func posixErrno(of error: Error) -> Int32? {
    let error = error as NSError

    if error.domain == NSPOSIXErrorDomain {
        return Int32(error.code)
    }

    if let underlying = error.userInfo[NSUnderlyingErrorKey] as? Error,
       let code = posixErrno(of: underlying) {
        return code
    }

    guard error.domain == NSCocoaErrorDomain else {
        return nil
    }

    switch error.code {
    case NSFileReadNoPermissionError:
        return EACCES
    case NSFileReadNoSuchFileError:
        return ENOENT
    default:
        return nil
    }
}

func errorDetail(_ error: Error) -> String {
    let names: [Int32: String] = [
        EPERM: "EPERM", ENOENT: "ENOENT", EIO: "EIO", ENXIO: "ENXIO", EACCES: "EACCES", EDEADLK: "EDEADLK"
    ]
    let code = posixErrno(of: error)
    let posix = code.map { "\(names[$0] ?? "errno") (\($0)) \(String(cString: strerror($0)))" } ?? "errno 不明"
    let cocoa = error as NSError
    return "\(posix) [\(cocoa.domain) \(cocoa.code)]"
}
