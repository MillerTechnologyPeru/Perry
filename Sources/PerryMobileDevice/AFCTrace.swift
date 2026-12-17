import Glibc

// AFC, the file service of a device, as iTunes 12 reaches it: a connection
// made over a socket, and operations created, submitted and read back. For
// now these only record that iTunes called them and what with, and fail, so a
// run shows the order iTunes uses them in; each is replaced by its real
// implementation once its arguments are known.

private func record(_ name: String, _ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int {
    mobileTrace("\(name)(\(String(a, radix: 16)), \(String(b, radix: 16)), \(String(c, radix: 16)), \(String(d, radix: 16)), \(String(e, radix: 16)), \(String(f, radix: 16)))")
    return 0
}

@c(_AFCConnectionCopyLastErrorInfo)
public func AFCConnectionCopyLastErrorInfo(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCConnectionCopyLastErrorInfo", a, b, c, d, e, f) }






@c(_AFCConnectionProcessOperation)
public func AFCConnectionProcessOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCConnectionProcessOperation", a, b, c, d, e, f) }

@c(_AFCConnectionScheduleWithRunLoop)
public func AFCConnectionScheduleWithRunLoop(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCConnectionScheduleWithRunLoop", a, b, c, d, e, f) }

@c(_AFCConnectionSetCallBack)
public func AFCConnectionSetCallBack(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCConnectionSetCallBack", a, b, c, d, e, f) }

@c(_AFCConnectionSetDisposeSecureContextOnInvalidate)
public func AFCConnectionSetDisposeSecureContextOnInvalidate(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCConnectionSetDisposeSecureContextOnInvalidate", a, b, c, d, e, f) }

@c(_AFCConnectionSetSecureContext)
public func AFCConnectionSetSecureContext(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCConnectionSetSecureContext", a, b, c, d, e, f) }

@c(_AFCConnectionSubmitOperation)
public func AFCConnectionSubmitOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCConnectionSubmitOperation", a, b, c, d, e, f) }

@c(_AFCConnectionUnscheduleFromRunLoop)
public func AFCConnectionUnscheduleFromRunLoop(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCConnectionUnscheduleFromRunLoop", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateCloseOperation)
public func AFCFileDescriptorCreateCloseOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateCloseOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateGetPositionOperation)
public func AFCFileDescriptorCreateGetPositionOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateGetPositionOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateLockOperation)
public func AFCFileDescriptorCreateLockOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateLockOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateReadAtPositionOperation)
public func AFCFileDescriptorCreateReadAtPositionOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateReadAtPositionOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateReadOperation)
public func AFCFileDescriptorCreateReadOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateReadOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateSetImmutableHintOperation)
public func AFCFileDescriptorCreateSetImmutableHintOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateSetImmutableHintOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateSetPositionOperation)
public func AFCFileDescriptorCreateSetPositionOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateSetPositionOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateSetSizeOperation)
public func AFCFileDescriptorCreateSetSizeOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateSetSizeOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateUnlockOperation)
public func AFCFileDescriptorCreateUnlockOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateUnlockOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateWriteAtPositionOperation)
public func AFCFileDescriptorCreateWriteAtPositionOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateWriteAtPositionOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateWriteOperation)
public func AFCFileDescriptorCreateWriteOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateWriteOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorGetTypeID)
public func AFCFileDescriptorGetTypeID(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorGetTypeID", a, b, c, d, e, f) }

@c(_AFCOperationCreateGetDeviceInfo)
public func AFCOperationCreateGetDeviceInfo(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateGetDeviceInfo", a, b, c, d, e, f) }

@c(_AFCOperationCreateGetFileHash)
public func AFCOperationCreateGetFileHash(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateGetFileHash", a, b, c, d, e, f) }

@c(_AFCOperationCreateGetFileHashWithRange)
public func AFCOperationCreateGetFileHashWithRange(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateGetFileHashWithRange", a, b, c, d, e, f) }

@c(_AFCOperationCreateGetFileInfo)
public func AFCOperationCreateGetFileInfo(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateGetFileInfo", a, b, c, d, e, f) }

@c(_AFCOperationCreateGetSizeOfPathContents)
public func AFCOperationCreateGetSizeOfPathContents(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateGetSizeOfPathContents", a, b, c, d, e, f) }

@c(_AFCOperationCreateLinkPath)
public func AFCOperationCreateLinkPath(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateLinkPath", a, b, c, d, e, f) }

@c(_AFCOperationCreateMakeDirectory)
public func AFCOperationCreateMakeDirectory(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateMakeDirectory", a, b, c, d, e, f) }

@c(_AFCOperationCreateOpenFile)
public func AFCOperationCreateOpenFile(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateOpenFile", a, b, c, d, e, f) }

@c(_AFCOperationCreateReadDirectory)
public func AFCOperationCreateReadDirectory(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateReadDirectory", a, b, c, d, e, f) }

@c(_AFCOperationCreateRemovePath)
public func AFCOperationCreateRemovePath(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateRemovePath", a, b, c, d, e, f) }

@c(_AFCOperationCreateRemovePathAndContents)
public func AFCOperationCreateRemovePathAndContents(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateRemovePathAndContents", a, b, c, d, e, f) }

@c(_AFCOperationCreateRenamePath)
public func AFCOperationCreateRenamePath(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateRenamePath", a, b, c, d, e, f) }

@c(_AFCOperationCreateSetModTime)
public func AFCOperationCreateSetModTime(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateSetModTime", a, b, c, d, e, f) }

@c(_AFCOperationGetContext)
public func AFCOperationGetContext(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationGetContext", a, b, c, d, e, f) }

@c(_AFCOperationGetResultObject)
public func AFCOperationGetResultObject(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationGetResultObject", a, b, c, d, e, f) }

@c(_AFCOperationGetResultStatus)
public func AFCOperationGetResultStatus(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationGetResultStatus", a, b, c, d, e, f) }

@c(_AFCOperationSetContext)
public func AFCOperationSetContext(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationSetContext", a, b, c, d, e, f) }
