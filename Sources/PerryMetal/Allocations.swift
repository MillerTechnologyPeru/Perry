import CPerryMetal
import Glibc
import Synchronization

// The bytes of buffers and textures that are alive, which an app reads as
// the device's currentAllocatedSize to keep within recommendedMaxWorkingSetSize:
// a game that budgets its video memory (Age of Empires II streams textures to
// fit it) sees no pressure while the answer is always 0.
enum Allocations {
    private static let live = Atomic<Int>(0)

    static var bytes: Int { live.load(ordering: .relaxed) }

    static func add(_ count: Int) { live.add(count, ordering: .relaxed) }

    /// What a texture of `descriptor` takes: its texels over every mipmap
    /// level (a third more than the base level), slice and sample.
    static func size(of descriptor: perry_m2v_texture_descriptor) -> Int {
        let slices = Double(max(descriptor.array_length, 1) * max(descriptor.depth, 1) * max(descriptor.sample_count, 1))
        let base = Double(descriptor.width) * Double(rows(format: descriptor.pixel_format, height: descriptor.height))
            * bytesPerTexel(descriptor.pixel_format) * slices
        return Int(descriptor.mipmap_level_count > 1 ? base * 4 / 3 : base)
    }

    /// What an app is told it may use: two thirds of the memory the host has,
    /// as a Mac with unified memory recommends, and no more than a buffer may be.
    static func recommendedMaximum(bufferLimit: UInt64) -> UInt64 {
        let physical = UInt64(max(sysconf(Int32(_SC_PHYS_PAGES)), 0)) * UInt64(max(sysconf(Int32(_SC_PAGESIZE)), 0))
        let share = physical / 3 * 2
        return share == 0 ? bufferLimit : min(share, bufferLimit)
    }
}
