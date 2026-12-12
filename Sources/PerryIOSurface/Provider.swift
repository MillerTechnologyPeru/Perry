import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryIOSurface: the provider for IOSurface, surfaces of this process's
// memory, in files that processes share: libSystem's Mach ports name them,
// and a port made for a surface carries its file, so another process that
// gets the port finds the surface.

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
    MachPorts.setFile = symbol(libSystem, "perry_mach_port_set_fd")
    MachPorts.file = symbol(libSystem, "perry_mach_port_fd")
    // The program's page size, which surfaces are laid out in.
    if let pageSize = symbol(libSystem, "_vm_page_size")?.load(as: UInt.self), pageSize.nonzeroBitCount == 1 {
        Pages.size = Int(pageSize)
    }
    return true
}
