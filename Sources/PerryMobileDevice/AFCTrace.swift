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














@c(_AFCFileDescriptorCreateGetPositionOperation)
public func AFCFileDescriptorCreateGetPositionOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateGetPositionOperation", a, b, c, d, e, f) }


@c(_AFCFileDescriptorCreateReadAtPositionOperation)
public func AFCFileDescriptorCreateReadAtPositionOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateReadAtPositionOperation", a, b, c, d, e, f) }


@c(_AFCFileDescriptorCreateSetImmutableHintOperation)
public func AFCFileDescriptorCreateSetImmutableHintOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateSetImmutableHintOperation", a, b, c, d, e, f) }



@c(_AFCFileDescriptorCreateUnlockOperation)
public func AFCFileDescriptorCreateUnlockOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateUnlockOperation", a, b, c, d, e, f) }

@c(_AFCFileDescriptorCreateWriteAtPositionOperation)
public func AFCFileDescriptorCreateWriteAtPositionOperation(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCFileDescriptorCreateWriteAtPositionOperation", a, b, c, d, e, f) }




@c(_AFCOperationCreateGetFileHash)
public func AFCOperationCreateGetFileHash(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateGetFileHash", a, b, c, d, e, f) }

@c(_AFCOperationCreateGetFileHashWithRange)
public func AFCOperationCreateGetFileHashWithRange(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateGetFileHashWithRange", a, b, c, d, e, f) }


@c(_AFCOperationCreateGetSizeOfPathContents)
public func AFCOperationCreateGetSizeOfPathContents(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateGetSizeOfPathContents", a, b, c, d, e, f) }

@c(_AFCOperationCreateLinkPath)
public func AFCOperationCreateLinkPath(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateLinkPath", a, b, c, d, e, f) }







@c(_AFCOperationCreateSetModTime)
public func AFCOperationCreateSetModTime(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { record("AFCOperationCreateSetModTime", a, b, c, d, e, f) }




