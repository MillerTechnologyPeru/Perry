import CPerryCarbon
import GraphiteCore

// The File Manager's calls that are a file server's: AppleShare's log-in
// information, users and groups, sharing, folder access, foreign privileges
// and the ProDOS file types of an Apple II's disk. A volume here is a local
// one, which has none of them: paramErr, the result of a call the volume
// can't do, with nothing written to the block.

private func serverCall(_ block: UnsafeMutableRawPointer?, asynchronous: Bool) -> Int16 {
    perform(block?.assumingMemoryBound(to: UInt8.self), asynchronous: asynchronous) { _ in MacError.parameter.osErr }
}

@c(_PBHGetLogInInfoSync) public func PBHGetLogInInfoSync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: false) }
@c(_PBHGetLogInInfoAsync) public func PBHGetLogInInfoAsync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: true) }
@c(_PBHSetDirAccessSync) public func PBHSetDirAccessSync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: false) }
@c(_PBHSetDirAccessAsync) public func PBHSetDirAccessAsync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: true) }
@c(_PBHMapIDSync) public func PBHMapIDSync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: false) }
@c(_PBHMapIDAsync) public func PBHMapIDAsync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: true) }
@c(_PBHMapNameSync) public func PBHMapNameSync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: false) }
@c(_PBHMapNameAsync) public func PBHMapNameAsync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: true) }
@c(_PBGetUGEntrySync) public func PBGetUGEntrySync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: false) }
@c(_PBGetUGEntryAsync) public func PBGetUGEntryAsync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: true) }
@c(_PBShareSync) public func PBShareSync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: false) }
@c(_PBShareAsync) public func PBShareAsync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: true) }
@c(_PBUnshareSync) public func PBUnshareSync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: false) }
@c(_PBUnshareAsync) public func PBUnshareAsync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: true) }
@c(_PBGetForeignPrivsSync) public func PBGetForeignPrivsSync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: false) }
@c(_PBGetForeignPrivsAsync) public func PBGetForeignPrivsAsync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: true) }
@c(_PBSetForeignPrivsSync) public func PBSetForeignPrivsSync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: false) }
@c(_PBSetForeignPrivsAsync) public func PBSetForeignPrivsAsync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: true) }
@c(_PBGetXCatInfoSync) public func PBGetXCatInfoSync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: false) }
@c(_PBGetXCatInfoAsync) public func PBGetXCatInfoAsync(_ block: UnsafeMutableRawPointer?) -> Int16 { serverCall(block, asynchronous: true) }
