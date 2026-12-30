// Build against the macOS SDK and run with Perry's rebuilt Foundation.
// Supply an existing local file and optionally a file on a network mount.
import Foundation

let paths = CommandLine.arguments.dropFirst()
precondition((1...2).contains(paths.count))
precondition(URLResourceValues().volumeIsLocal == nil)
for (index, path) in paths.enumerated() {
    let url = URL(fileURLWithPath: path)
    let other = try url.resourceValues(forKeys: [.isDirectoryKey])
    precondition(other.volumeIsLocal == nil)
    let values = try url.resourceValues(forKeys: [.volumeIsLocalKey, .isDirectoryKey])
    precondition(values.volumeIsLocal == (index == 0))
    precondition(values.allValues[.volumeIsLocalKey] as? Bool == values.volumeIsLocal)
    precondition(values.isDirectory == other.isDirectory)
}
