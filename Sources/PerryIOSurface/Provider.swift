import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryIOSurface: the provider for IOSurface, surfaces of this process's
// memory. libSystem's Mach ports name them, so a port made for a surface
// finds it again; ports don't reach other processes here, so neither do
// surfaces.

private let libobjc = "/usr/lib/libobjc.A.dylib"
private let libSystem = "/usr/lib/libSystem.B.dylib"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    guard ObjCRuntime.load({ symbol(libobjc, $0) }) else {
        let line = "perry: IOSurface: *** IOSurface needs libPerryobjc, which is missing or incomplete\n"
        line.withCString { _ = write(2, $0, strlen($0)) }
        abort()
    }
    MachPorts.allocate = symbol(libSystem, "_mach_port_allocate")
    MachPorts.taskSelf = symbol(libSystem, "_mach_task_self_")
    // The program's page size, which surfaces are laid out in.
    if let pageSize = symbol(libSystem, "_vm_page_size")?.load(as: UInt.self), pageSize.nonzeroBitCount == 1 {
        Pages.size = Int(pageSize)
    }
    return true
}
