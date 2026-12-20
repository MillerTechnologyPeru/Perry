import CoreGraphicsPrivate
import struct Foundation.Data
import PerryObjCInterop

@c(perry_native_CGImageCreateWithContentHeadroom)
public func CGImageCreateWithContentHeadroom(_ headroom: Float, _ width: Int, _ height: Int, _ bits: Int, _ pixelBits: Int,
                                             _ row: Int, _ space: Ref?, _ info: UInt32, _ provider: Ref?,
                                             _ decode: UnsafePointer<CGFloat>?, _ interpolate: Bool, _ intent: Int32) -> Ref? {
    createProviderImage(width: width, height: height, bits: bits, pixelBits: pixelBits, row: row, space: space,
                        info: info, provider: provider, decode: decode, interpolate: interpolate, intent: intent, headroom: headroom)
}

#if arch(arm64)
@c(_CGImageCreateWithContentHeadroom)
public func darwinImageCreateHeadroom(_ headroom: Float, _ width: Int, _ height: Int, _ bits: Int, _ pixelBits: Int,
                                     _ row: Int, _ space: Ref?, _ info: UInt32, _ provider: Ref?,
                                     _ decode: UnsafePointer<CGFloat>?, _ options: UInt64) -> Ref? {
    CGImageCreateWithContentHeadroom(headroom, width, height, bits, pixelBits, row, space, info, provider, decode,
                                     options & 0xff != 0, Int32(bitPattern: UInt32(truncatingIfNeeded: options >> 32)))
}
#else
@c(_CGImageCreateWithContentHeadroom)
public func darwinImageCreateHeadroom(_ headroom: Float, _ width: Int, _ height: Int, _ bits: Int, _ pixelBits: Int,
                                     _ row: Int, _ space: Ref?, _ info: UInt32, _ provider: Ref?,
                                     _ decode: UnsafePointer<CGFloat>?, _ interpolate: Bool, _ intent: Int32) -> Ref? {
    CGImageCreateWithContentHeadroom(headroom, width, height, bits, pixelBits, row, space, info, provider, decode,
                                     interpolate, intent)
}
#endif

@c(_CGImageCreateCopyWithContentHeadroom)
public func CGImageCreateCopyWithContentHeadroom(_ headroom: Float, _ image: Ref?) -> Ref? {
    guard let state = Images.state(image),
          let metadata = ImageMetadata(space: ColorSpaces.state(state.space)?.descriptor, isMask: state.isMask,
                                       headroom: headroom, averageLightLevel: state.metadata.averageLightLevel) else { return nil }
    return makeObject(CGImageObject.objCClass, CGImageObject.states, state.copy(metadata: metadata))
}

@c(_CGImageGetContentHeadroom)
public func CGImageGetContentHeadroom(_ image: Ref?) -> Float { Images.state(image)?.metadata.headroom ?? 0 }

@c(_CGImageShouldToneMap)
public func CGImageShouldToneMap(_ image: Ref?) -> Bool { Images.state(image)?.metadata.shouldToneMap ?? false }

@c(_CGImageContainsImageSpecificToneMappingMetadata)
public func CGImageContainsImageSpecificToneMappingMetadata(_ image: Ref?) -> Bool { false }

@c(_CGImageGetContentAverageLightLevel)
public func CGImageGetContentAverageLightLevel(_ image: Ref?) -> Float { Images.state(image)?.metadata.averageLightLevel ?? 0 }

@c(_CGImageCreateCopyWithContentAverageLightLevel)
public func CGImageCreateCopyWithContentAverageLightLevel(_ image: Ref?, _ level: Float) -> Ref? {
    guard let state = Images.state(image),
          let metadata = ImageMetadata(space: ColorSpaces.state(state.space)?.descriptor, isMask: state.isMask,
                                       headroom: state.metadata.headroom, averageLightLevel: level) else { return nil }
    return makeObject(CGImageObject.objCClass, CGImageObject.states, state.copy(metadata: metadata))
}

private func calculatedStats(_ image: Ref?) -> (headroom: Float, averageLightLevel: Float) {
    guard let state = Images.state(image), let layout = state.layout,
          let bytes = DataProviders.bytes(state.provider) else { return (0, 0) }
    return ImageMetadata.measured(layout: layout, data: Data(bytes), space: ColorSpaces.state(state.space)?.descriptor,
                                  decode: state.decode?.map { Double($0) })
}

@c(_CGImageCalculateContentHeadroom)
public func CGImageCalculateContentHeadroom(_ image: Ref?) -> Float { calculatedStats(image).headroom }

@c(_CGImageCalculateContentAverageLightLevel)
public func CGImageCalculateContentAverageLightLevel(_ image: Ref?) -> Float { calculatedStats(image).averageLightLevel }

@c(_CGImageCreateCopyWithCalculatedHDRStats)
public func CGImageCreateCopyWithCalculatedHDRStats(_ image: Ref?) -> Ref? {
    guard let state = Images.state(image) else { return nil }
    let stats = calculatedStats(image)
    guard let metadata = ImageMetadata(space: ColorSpaces.state(state.space)?.descriptor, isMask: state.isMask,
                                       headroom: max(state.metadata.headroom, stats.headroom),
                                       averageLightLevel: stats.averageLightLevel) else { return nil }
    return makeObject(CGImageObject.objCClass, CGImageObject.states, state.copy(metadata: metadata))
}
