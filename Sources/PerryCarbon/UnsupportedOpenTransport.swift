// Open Transport's calls. Networking through it isn't offered, so each call fails as unimplemented.

import CPerryCarbon

@c(_OTCreatePortRef) public func OTCreatePortRef() -> Int32 { 0 }
@c(_OTGetDeviceTypeFromPortRef) public func OTGetDeviceTypeFromPortRef() -> Int32 { 0 }
@c(_OTGetBusTypeFromPortRef) public func OTGetBusTypeFromPortRef() -> UInt16 { 0 }
@c(_OTGetSlotFromPortRef) public func OTGetSlotFromPortRef() -> Int32 { 0 }
@c(_OTSetDeviceTypeInPortRef) public func OTSetDeviceTypeInPortRef() -> Int32 { 0 }
@c(_OTSetBusTypeInPortRef) public func OTSetBusTypeInPortRef() -> Int32 { 0 }
@c(_OTGetIndexedPort) public func OTGetIndexedPort() -> UInt8 { 0 }
@c(_OTFindPort) public func OTFindPort() -> UInt8 { 0 }
@c(_OTFindPortByRef) public func OTFindPortByRef() -> UInt8 { 0 }
@c(_InitOpenTransportInContext) public func InitOpenTransportInContext() -> Int32 { -4 }
@c(_CloseOpenTransportInContext) public func CloseOpenTransportInContext() {}
@c(_OTRegisterAsClientInContext) public func OTRegisterAsClientInContext() -> Int32 { -4 }
@c(_OTUnregisterAsClientInContext) public func OTUnregisterAsClientInContext() -> Int32 { -4 }
@c(_OTCreateDeferredTaskInContext) public func OTCreateDeferredTaskInContext() -> Int32 { 0 }
@c(_OTScheduleDeferredTask) public func OTScheduleDeferredTask() -> UInt8 { 0 }
@c(_OTDestroyDeferredTask) public func OTDestroyDeferredTask() -> Int32 { -4 }
@c(_OTCanMakeSyncCall) public func OTCanMakeSyncCall() -> UInt8 { 0 }
@c(_OTCloseProvider) public func OTCloseProvider() -> Int32 { -4 }
@c(_OTIoctl) public func OTIoctl() -> Int32 { 0 }
@c(_OTSetAsynchronous) public func OTSetAsynchronous() -> Int32 { -4 }
@c(_OTSetSynchronous) public func OTSetSynchronous() -> Int32 { -4 }
@c(_OTIsSynchronous) public func OTIsSynchronous() -> UInt8 { 0 }
@c(_OTSetBlocking) public func OTSetBlocking() -> Int32 { -4 }
@c(_OTSetNonBlocking) public func OTSetNonBlocking() -> Int32 { -4 }
@c(_OTIsBlocking) public func OTIsBlocking() -> UInt8 { 0 }
@c(_OTInstallNotifier) public func OTInstallNotifier() -> Int32 { -4 }
@c(_OTUseSyncIdleEvents) public func OTUseSyncIdleEvents() -> Int32 { -4 }
@c(_OTRemoveNotifier) public func OTRemoveNotifier() {}
@c(_OTLeaveNotifier) public func OTLeaveNotifier() {}
@c(_OTEnterNotifier) public func OTEnterNotifier() -> UInt8 { 0 }
@c(_OTAckSends) public func OTAckSends() -> Int32 { -4 }
@c(_OTDontAckSends) public func OTDontAckSends() -> Int32 { -4 }
@c(_OTIsAckingSends) public func OTIsAckingSends() -> UInt8 { 0 }
@c(_OTCancelSynchronousCalls) public func OTCancelSynchronousCalls() -> Int32 { -4 }
@c(_OTOpenEndpointInContext) public func OTOpenEndpointInContext() -> Int32 { 0 }
@c(_OTAsyncOpenEndpointInContext) public func OTAsyncOpenEndpointInContext() -> Int32 { -4 }
@c(_OTGetEndpointInfo) public func OTGetEndpointInfo() -> Int32 { -4 }
@c(_OTGetEndpointState) public func OTGetEndpointState() -> Int32 { -4 }
@c(_OTLook) public func OTLook() -> Int32 { -4 }
@c(_OTCountDataBytes) public func OTCountDataBytes() -> Int32 { -4 }
@c(_OTGetProtAddress) public func OTGetProtAddress() -> Int32 { -4 }
@c(_OTResolveAddress) public func OTResolveAddress() -> Int32 { -4 }
@c(_OTAllocInContext) public func OTAllocInContext() -> UnsafeMutableRawPointer? { nil }
@c(_OTFree) public func OTFree() -> Int32 { -4 }
@c(_OTOptionManagement) public func OTOptionManagement() -> Int32 { -4 }
@c(_OTNextOption) public func OTNextOption() -> Int32 { -4 }
@c(_OTFindOption) public func OTFindOption() -> UnsafeMutableRawPointer? { nil }
@c(_OTBind) public func OTBind() -> Int32 { -4 }
@c(_OTUnbind) public func OTUnbind() -> Int32 { -4 }
@c(_OTConnect) public func OTConnect() -> Int32 { -4 }
@c(_OTRcvConnect) public func OTRcvConnect() -> Int32 { -4 }
@c(_OTListen) public func OTListen() -> Int32 { -4 }
@c(_OTAccept) public func OTAccept() -> Int32 { -4 }
@c(_OTSndDisconnect) public func OTSndDisconnect() -> Int32 { -4 }
@c(_OTSndOrderlyDisconnect) public func OTSndOrderlyDisconnect() -> Int32 { -4 }
@c(_OTRcvDisconnect) public func OTRcvDisconnect() -> Int32 { -4 }
@c(_OTRcvOrderlyDisconnect) public func OTRcvOrderlyDisconnect() -> Int32 { -4 }
@c(_OTRcv) public func OTRcv() -> Int32 { -4 }
@c(_OTSnd) public func OTSnd() -> Int32 { -4 }
@c(_OTSndUData) public func OTSndUData() -> Int32 { -4 }
@c(_OTRcvUData) public func OTRcvUData() -> Int32 { -4 }
@c(_OTRcvUDErr) public func OTRcvUDErr() -> Int32 { -4 }
@c(_OTAsyncOpenMapperInContext) public func OTAsyncOpenMapperInContext() -> Int32 { -4 }
@c(_OTOpenMapperInContext) public func OTOpenMapperInContext() -> Int32 { 0 }
@c(_OTRegisterName) public func OTRegisterName() -> Int32 { -4 }
@c(_OTDeleteName) public func OTDeleteName() -> Int32 { -4 }
@c(_OTDeleteNameByID) public func OTDeleteNameByID() -> Int32 { -4 }
@c(_OTLookupName) public func OTLookupName() -> Int32 { -4 }
@c(_OTCreateConfiguration) public func OTCreateConfiguration() -> Int32 { 0 }
@c(_OTCloneConfiguration) public func OTCloneConfiguration() -> Int32 { 0 }
@c(_OTDestroyConfiguration) public func OTDestroyConfiguration() {}
@c(_OTAllocMemInContext) public func OTAllocMemInContext() -> UnsafeMutableRawPointer? { nil }
@c(_OTFreeMem) public func OTFreeMem() {}
@c(_OTDelay) public func OTDelay() {}
@c(_OTIdle) public func OTIdle() {}
@c(_OTMemcpy) public func OTMemcpy() {}
@c(_OTMemcmp) public func OTMemcmp() -> UInt8 { 0 }
@c(_OTMemmove) public func OTMemmove() {}
@c(_OTMemzero) public func OTMemzero() {}
@c(_OTMemset) public func OTMemset() {}
@c(_OTStrLength) public func OTStrLength() -> Int32 { 0 }
@c(_OTStrCopy) public func OTStrCopy() {}
@c(_OTStrCat) public func OTStrCat() {}
@c(_OTStrEqual) public func OTStrEqual() -> UInt8 { 0 }
@c(_OTGetTimeStamp) public func OTGetTimeStamp() {}
@c(_OTSubtractTimeStamps) public func OTSubtractTimeStamps() -> UnsafeMutableRawPointer? { nil }
@c(_OTTimeStampInMilliseconds) public func OTTimeStampInMilliseconds() -> UInt32 { 0 }
@c(_OTTimeStampInMicroseconds) public func OTTimeStampInMicroseconds() -> UInt32 { 0 }
@c(_OTElapsedMilliseconds) public func OTElapsedMilliseconds() -> UInt32 { 0 }
@c(_OTElapsedMicroseconds) public func OTElapsedMicroseconds() -> UInt32 { 0 }
@c(_OTGetClockTimeInSecs) public func OTGetClockTimeInSecs() -> UInt32 { 0 }
@c(_OTLIFOEnqueue) public func OTLIFOEnqueue() {}
@c(_OTLIFODequeue) public func OTLIFODequeue() -> UnsafeMutableRawPointer? { nil }
@c(_OTLIFOStealList) public func OTLIFOStealList() -> UnsafeMutableRawPointer? { nil }
@c(_OTReverseList) public func OTReverseList() -> UnsafeMutableRawPointer? { nil }
@c(_OTAddFirst) public func OTAddFirst() {}
@c(_OTAddLast) public func OTAddLast() {}
@c(_OTRemoveFirst) public func OTRemoveFirst() -> UnsafeMutableRawPointer? { nil }
@c(_OTRemoveLast) public func OTRemoveLast() -> UnsafeMutableRawPointer? { nil }
@c(_OTGetFirst) public func OTGetFirst() -> UnsafeMutableRawPointer? { nil }
@c(_OTGetLast) public func OTGetLast() -> UnsafeMutableRawPointer? { nil }
@c(_OTIsInList) public func OTIsInList() -> UInt8 { 0 }
@c(_OTFindLink) public func OTFindLink() -> UnsafeMutableRawPointer? { nil }
@c(_OTRemoveLink) public func OTRemoveLink() -> UInt8 { 0 }
@c(_OTFindAndRemoveLink) public func OTFindAndRemoveLink() -> UnsafeMutableRawPointer? { nil }
@c(_OTGetIndexedLink) public func OTGetIndexedLink() -> UnsafeMutableRawPointer? { nil }
@c(_OTEnqueue) public func OTEnqueue() {}
@c(_OTDequeue) public func OTDequeue() -> UnsafeMutableRawPointer? { nil }
@c(_OTAtomicSetBit) public func OTAtomicSetBit() -> UInt8 { 0 }
@c(_OTAtomicClearBit) public func OTAtomicClearBit() -> UInt8 { 0 }
@c(_OTAtomicTestBit) public func OTAtomicTestBit() -> UInt8 { 0 }
@c(_OTCompareAndSwapPtr) public func OTCompareAndSwapPtr() -> UInt8 { 0 }
@c(_OTCompareAndSwap32) public func OTCompareAndSwap32() -> UInt8 { 0 }
@c(_OTCompareAndSwap16) public func OTCompareAndSwap16() -> UInt8 { 0 }
@c(_OTCompareAndSwap8) public func OTCompareAndSwap8() -> UInt8 { 0 }
@c(_OTAtomicAdd8) public func OTAtomicAdd8() -> Int8 { 0 }
@c(_OTInitInetAddress) public func OTInitInetAddress() {}
@c(_OTInitDNSAddress) public func OTInitDNSAddress() -> Int32 { 0 }
@c(_OTInetStringToHost) public func OTInetStringToHost() -> Int32 { -4 }
@c(_OTInetHostToString) public func OTInetHostToString() {}
@c(_OTInetGetSecondaryAddresses) public func OTInetGetSecondaryAddresses() -> Int32 { -4 }
@c(_OTOpenInternetServicesInContext) public func OTOpenInternetServicesInContext() -> Int32 { 0 }
@c(_OTAsyncOpenInternetServicesInContext) public func OTAsyncOpenInternetServicesInContext() -> Int32 { -4 }
@c(_OTInetStringToAddress) public func OTInetStringToAddress() -> Int32 { -4 }
@c(_OTInetAddressToName) public func OTInetAddressToName() -> Int32 { -4 }
@c(_OTInetSysInfo) public func OTInetSysInfo() -> Int32 { -4 }
@c(_OTInetMailExchange) public func OTInetMailExchange() -> Int32 { -4 }
@c(_OTInetQuery) public func OTInetQuery() -> Int32 { -4 }
@c(_OTAsyncOpenAppleTalkServicesInContext) public func OTAsyncOpenAppleTalkServicesInContext() -> Int32 { -4 }
@c(_OTOpenAppleTalkServicesInContext) public func OTOpenAppleTalkServicesInContext() -> Int32 { 0 }
@c(_OTATalkGetMyZone) public func OTATalkGetMyZone() -> Int32 { -4 }
@c(_OTATalkGetLocalZones) public func OTATalkGetLocalZones() -> Int32 { -4 }
@c(_OTATalkGetZoneList) public func OTATalkGetZoneList() -> Int32 { -4 }
@c(_OTATalkGetInfo) public func OTATalkGetInfo() -> Int32 { -4 }
@c(_OTInitDDPAddress) public func OTInitDDPAddress() {}
@c(_OTInitNBPAddress) public func OTInitNBPAddress() -> Int32 { 0 }
@c(_OTInitDDPNBPAddress) public func OTInitDDPNBPAddress() -> Int32 { 0 }
@c(_OTCompareDDPAddresses) public func OTCompareDDPAddresses() -> UInt8 { 0 }
@c(_OTInitNBPEntity) public func OTInitNBPEntity() {}
@c(_OTGetNBPEntityLengthAsAddress) public func OTGetNBPEntityLengthAsAddress() -> Int32 { 0 }
@c(_OTSetAddressFromNBPEntity) public func OTSetAddressFromNBPEntity() -> Int32 { 0 }
@c(_OTSetAddressFromNBPString) public func OTSetAddressFromNBPString() -> Int32 { 0 }
@c(_OTSetNBPEntityFromAddress) public func OTSetNBPEntityFromAddress() -> UInt8 { 0 }
@c(_OTSetNBPName) public func OTSetNBPName() -> UInt8 { 0 }
@c(_OTSetNBPType) public func OTSetNBPType() -> UInt8 { 0 }
@c(_OTSetNBPZone) public func OTSetNBPZone() -> UInt8 { 0 }
@c(_OTExtractNBPName) public func OTExtractNBPName() {}
@c(_OTExtractNBPType) public func OTExtractNBPType() {}
@c(_OTExtractNBPZone) public func OTExtractNBPZone() {}
