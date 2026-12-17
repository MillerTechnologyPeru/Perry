import CPerrySCSI
import struct HardwareKit.MassStorageVolume
import PerryObjCInterop

// USB disks, an iPod used as a disk among them. Each is a chain a Mac
// program walks with IORegistryEntryGetParentEntry, shorter than a Mac's:
// an IOUSBDevice, the IOSCSIPeripheralDeviceNub with what the drive's SCSI
// inquiry says (Apple's iPod.framework takes a disk for an iPod by it), an
// IOMedia for the whole disk ("disk13" for sdd) and one for each partition
// ("disk13s1"). libPerrySystem lists the mounted ones with the same names,
// from the same list (Sources/PerrySystem/files.c).

enum USBDisks {
    /// A registry handle says what it is and which disk and partition:
    /// no iterator, hardware or disc handle reaches this high.
    private static let base: Handle = 0x5000_0000

    enum Kind: Handle {
        case device = 1, nub, disk, partition
    }

    private static func handle(_ kind: Kind, _ volume: MassStorageVolume) -> Handle {
        base | kind.rawValue << 16 | Handle(volume.diskIndex) << 8 | Handle(kind == .partition ? volume.partition ?? 0 : 0)
    }

    private static func unit(_ volume: MassStorageVolume) -> Int { 10 + volume.diskIndex }

    /// The handles of one kind, in disk and partition order.
    private static func handles(_ kind: Kind, in volumes: [MassStorageVolume]) -> [Handle] {
        var seen: Set<Handle> = []
        return volumes.filter { kind != .partition || $0.partition != nil }
            .map { handle(kind, $0) }
            .filter { seen.insert($0).inserted }
    }

    private static func all(in volumes: [MassStorageVolume]) -> [Handle] {
        [Kind.device, .nub, .disk, .partition].flatMap { handles($0, in: volumes) }
    }

    static func deviceHandles() -> [Handle] { handles(.device, in: MassStorageVolume.all()) }

    static func children(of parent: Handle) -> [Handle] {
        guard parent & 0xffff_0000 & base != 0, let kind = Kind(rawValue: (parent >> 16) & 0xf) else { return [] }
        let disk = Int((parent >> 8) & 0xff)
        let volumes = MassStorageVolume.all().filter { $0.diskIndex == disk }
        switch kind {
        case .device: return handles(.nub, in: volumes)
        case .nub: return handles(.disk, in: volumes)
        case .disk: return handles(.partition, in: volumes)
        case .partition: return []
        }
    }

    static func entry(_ handle: Handle) -> RegistryEntry? {
        guard handle & 0xfff0_0000 == base, let kind = Kind(rawValue: (handle >> 16) & 0xf) else { return nil }
        let disk = Int((handle >> 8) & 0xff), partition = Int(handle & 0xff)
        let volumes = MassStorageVolume.all()
        guard let volume = volumes.first(where: { $0.diskIndex == disk && (kind != .partition || $0.partition == partition) }) else { return nil }
        switch kind {
        case .device:
            return RegistryEntry(className: "IOUSBDevice", name: volume.usbProduct ?? volume.model, parent: Registry.platformHandle) {
                [("idVendor", NSNumber.make(int64: Int64(volume.usbVendorID))),
                 ("idProduct", NSNumber.make(int64: Int64(volume.usbProductID))),
                 ("USB Product Name", NSObject.string(volume.usbProduct ?? volume.model)),
                 ("USB Vendor Name", NSObject.string(volume.usbManufacturer ?? volume.vendor)),
                 ("USB Serial Number", NSObject.string(volume.usbSerialNumber ?? "")),
                 ("locationID", NSNumber.make(int64: Int64(disk + 1) << 24)),
                 ("IOProviderClass", NSObject.string("IOUSBDevice"))]
            }
        case .nub:
            return RegistryEntry(className: "IOSCSIPeripheralDeviceNub", name: "IOSCSIPeripheralDeviceNub", parent: self.handle(.device, volume)) {
                [("Vendor Identification", NSObject.string(volume.vendor)),
                 ("Product Identification", NSObject.string(volume.model)),
                 ("Product Revision Level", NSObject.string(volume.revision)),
                 ("Peripheral Device Type", NSNumber.make(int64: 0)),
                 ("IOProviderClass", NSObject.string("IOSCSIPeripheralDeviceNub"))]
                    // A disk-mode iPod also takes SCSI commands from
                    // programs, which find it by this.
                    + (isIPod(volume) ? [("SCSITaskDeviceCategory", NSObject.string("iPodUserClientDevice")),
                                         ("USB Serial Number", NSObject.string(volume.usbSerialNumber ?? ""))] : [])
            }
        case .disk:
            let partitioned = volume.partition != nil
            return RegistryEntry(className: "IOMedia", name: "\(volume.vendor) \(volume.model) Media", parent: self.handle(.nub, volume)) {
                media(volume, name: "disk\(unit(volume))", size: volume.diskSize, whole: true, leaf: !partitioned,
                      content: partitioned ? "FDisk_partition_scheme" : content(volume.fileSystem))
            }
        case .partition:
            return RegistryEntry(className: "IOMedia", name: volume.mountPoint.map { String($0.split(separator: "/").last ?? "") } ?? "Untitled",
                                 parent: self.handle(.disk, volume)) {
                media(volume, name: "disk\(unit(volume))s\(partition)", size: volume.size, whole: false, leaf: true,
                      content: content(volume.fileSystem))
                    + [("Partition ID", NSNumber.make(int64: Int64(partition)))]
            }
        }
    }

    /// A media's content hint for a Linux file system.
    private static func content(_ fileSystem: String?) -> String {
        switch fileSystem {
        case "vfat": "DOS_FAT_32"
        case "hfsplus", "hfs": "Apple_HFS"
        default: ""
        }
    }

    private static func media(_ volume: MassStorageVolume, name: String, size: UInt64, whole: Bool, leaf: Bool,
                              content: String) -> [(String, NSObject)] {
        [("BSD Name", NSObject.string(name)),
         ("BSD Unit", NSNumber.make(int64: Int64(unit(volume)))),
         ("BSD Major", NSNumber.make(int64: Int64(volume.major))),
         ("BSD Minor", NSNumber.make(int64: Int64(volume.minor))),
         ("Ejectable", NSNumber.make(bool: true)),
         ("Removable", NSNumber.make(bool: volume.isRemovable)),
         ("Writable", NSNumber.make(bool: !volume.isReadOnly)),
         ("Whole", NSNumber.make(bool: whole)),
         ("Leaf", NSNumber.make(bool: leaf)),
         ("Content", NSObject.string(content)),
         ("Content Hint", NSObject.string(content)),
         ("Preferred Block Size", NSNumber.make(int64: 512)),
         ("Size", NSNumber.make(uint64: size)),
         ("IOProviderClass", NSObject.string("IOMedia"))]
    }

    private static func isIPod(_ volume: MassStorageVolume) -> Bool {
        volume.usbVendorID == 0x05ac && volume.model == "iPod"
    }

    /// The entries whose properties include all of `wanted`.
    static func matching(properties wanted: NSDictionary) -> [Handle] {
        let keys = wanted.keys()
        guard !keys.isEmpty else { return [] }
        return all(in: MassStorageVolume.all()).filter { handle in
            guard let entry = entry(handle) else { return false }
            return keys.allSatisfy { key in
                guard let value = wanted.object(key) else { return false }
                return entry.property(key)?.isEqual(value) ?? false
            }
        }
    }

    /// Whether an entry is of a class: an iPod's SCSI nub is also the classes
    /// of Apple's iPod driver, which Apple's iPod.framework and iTunes look for
    /// among a disk's parents (the one for a disk of flash, SBC, and for a hard
    /// disk's, RBC, and the nub both share).
    static func conforms(_ handle: Handle, to name: String) -> Bool {
        guard handle & 0xffff_0000 == base | Kind.nub.rawValue << 16,
              ["com_apple_driver_iPodNub", "com_apple_driver_iPodSBCNub", "com_apple_driver_iPodRBCNub"].contains(name) else { return false }
        let disk = Int((handle >> 8) & 0xff)
        return MassStorageVolume.all().first(where: { $0.diskIndex == disk }).map(isIPod) ?? false
    }

    /// An iPod's SCSITaskDevice plug-in; nil for anything else.
    static func scsiPlugin(for handle: Handle) -> UnsafeMutableRawPointer? {
        guard handle & 0xffff_0000 == base | Kind.nub.rawValue << 16 else { return nil }
        let disk = Int((handle >> 8) & 0xff)
        guard let volume = MassStorageVolume.all().first(where: { $0.diskIndex == disk }), isIPod(volume),
              let serial = volume.usbSerialNumber else { return nil }
        return perry_scsi_plugin(serial, volume.revision)
    }

    /// The entries of a class, or of a BSD name.
    static func matching(className: String?, bsdName: String?) -> [Handle] {
        let found = all(in: MassStorageVolume.all())
        return found.filter { handle in
            guard let entry = entry(handle) else { return false }
            if let bsdName { return entry.property("BSD Name")?.stringValue == bsdName }
            guard let className else { return false }
            return entry.className == className || className == "IOService"
        }
    }
}
