// Keychain Manager, Open Scripting, Print Manager and Toolbox debugging calls of the original Mac OS, which fail as unimplemented.

import CPerryCarbon

@c(_KCGetKeychainManagerVersion) public func KCGetKeychainManagerVersion() -> Int32 { -4 }
@c(_KCSetInteractionAllowed) public func KCSetInteractionAllowed() -> Int32 { -4 }
@c(_KCIsInteractionAllowed) public func KCIsInteractionAllowed() -> UInt8 { 0 }
@c(_KCMakeKCRefFromFSSpec) public func KCMakeKCRefFromFSSpec() -> Int32 { -4 }
@c(_KCMakeKCRefFromFSRef) public func KCMakeKCRefFromFSRef() -> Int32 { -4 }
@c(_KCMakeKCRefFromAlias) public func KCMakeKCRefFromAlias() -> Int32 { -4 }
@c(_KCMakeAliasFromKCRef) public func KCMakeAliasFromKCRef() -> Int32 { -4 }
@c(_KCReleaseKeychain) public func KCReleaseKeychain() -> Int32 { -4 }
@c(_KCGetDefaultKeychain) public func KCGetDefaultKeychain() -> Int32 { -4 }
@c(_KCSetDefaultKeychain) public func KCSetDefaultKeychain() -> Int32 { -4 }
@c(_KCGetStatus) public func KCGetStatus() -> Int32 { -4 }
@c(_KCGetKeychain) public func KCGetKeychain() -> Int32 { -4 }
@c(_KCGetKeychainName) public func KCGetKeychainName() -> Int32 { -4 }
@c(_KCCountKeychains) public func KCCountKeychains() -> UInt16 { 0 }
@c(_KCGetIndKeychain) public func KCGetIndKeychain() -> Int32 { -4 }
@c(_KCFindAppleSharePassword) public func KCFindAppleSharePassword() -> Int32 { -4 }
@c(_KCFindInternetPassword) public func KCFindInternetPassword() -> Int32 { -4 }
@c(_KCFindInternetPasswordWithPath) public func KCFindInternetPasswordWithPath() -> Int32 { -4 }
@c(_KCFindGenericPassword) public func KCFindGenericPassword() -> Int32 { -4 }
@c(_KCAddCallback) public func KCAddCallback() -> Int32 { -4 }
@c(_KCRemoveCallback) public func KCRemoveCallback() -> Int32 { -4 }
@c(_KCNewItem) public func KCNewItem() -> Int32 { -4 }
@c(_KCSetAttribute) public func KCSetAttribute() -> Int32 { -4 }
@c(_KCGetAttribute) public func KCGetAttribute() -> Int32 { -4 }
@c(_KCSetData) public func KCSetData() -> Int32 { -4 }
@c(_KCUpdateItem) public func KCUpdateItem() -> Int32 { -4 }
@c(_KCReleaseItem) public func KCReleaseItem() -> Int32 { -4 }
@c(_KCCopyItem) public func KCCopyItem() -> Int32 { -4 }
@c(_KCFindFirstItem) public func KCFindFirstItem() -> Int32 { -4 }
@c(_KCFindNextItem) public func KCFindNextItem() -> Int32 { -4 }
@c(_KCReleaseSearch) public func KCReleaseSearch() -> Int32 { -4 }
@c(_KCDeleteItem) public func KCDeleteItem() -> Int32 { -4 }
@c(_KCGetData) public func KCGetData() -> Int32 { -4 }
@c(_KCLock) public func KCLock() -> Int32 { -4 }
@c(_kcgetkeychainname) public func kcgetkeychainname() -> Int32 { -4 }
@c(_kcfindapplesharepassword) public func kcfindapplesharepassword() -> Int32 { -4 }
@c(_kcfindinternetpassword) public func kcfindinternetpassword() -> Int32 { -4 }
@c(_kcfindinternetpasswordwithpath) public func kcfindinternetpasswordwithpath() -> Int32 { -4 }
@c(_kcfindgenericpassword) public func kcfindgenericpassword() -> Int32 { -4 }
@c(_CSIdentityGetTypeID) public func CSIdentityGetTypeID() -> Int32 { 0 }
@c(_CSIdentityCreate) public func CSIdentityCreate() -> Int32 { 0 }
@c(_CSIdentityCreateCopy) public func CSIdentityCreateCopy() -> Int32 { 0 }
@c(_CSIdentityGetClass) public func CSIdentityGetClass() -> Int32 { 0 }
@c(_CSIdentityGetAuthority) public func CSIdentityGetAuthority() -> Int32 { 0 }
@c(_CSIdentityGetUUID) public func CSIdentityGetUUID() -> Int32 { 0 }
@c(_CSIdentityGetEmailAddress) public func CSIdentityGetEmailAddress() -> Int32 { 0 }
@c(_CSIdentityGetImageURL) public func CSIdentityGetImageURL() -> Int32 { 0 }
@c(_CSIdentityGetImageData) public func CSIdentityGetImageData() -> Int32 { 0 }
@c(_CSIdentityGetImageDataType) public func CSIdentityGetImageDataType() -> Int32 { 0 }
@c(_CSIdentityGetAliases) public func CSIdentityGetAliases() -> Int32 { 0 }
@c(_CSIdentityIsMemberOfGroup) public func CSIdentityIsMemberOfGroup() -> UInt8 { 0 }
@c(_CSIdentityIsHidden) public func CSIdentityIsHidden() -> UInt8 { 0 }
@c(_CSIdentityCreatePersistentReference) public func CSIdentityCreatePersistentReference() -> Int32 { 0 }
@c(_CSIdentityIsEnabled) public func CSIdentityIsEnabled() -> UInt8 { 0 }
@c(_CSIdentityAuthenticateUsingPassword) public func CSIdentityAuthenticateUsingPassword() -> UInt8 { 0 }
@c(_CSIdentityGetCertificate) public func CSIdentityGetCertificate() -> Int32 { 0 }
@c(_CSIdentityCreateGroupMembershipQuery) public func CSIdentityCreateGroupMembershipQuery() -> Int32 { 0 }
@c(_CSIdentitySetFullName) public func CSIdentitySetFullName() {}
@c(_CSIdentitySetEmailAddress) public func CSIdentitySetEmailAddress() {}
@c(_CSIdentitySetImageURL) public func CSIdentitySetImageURL() {}
@c(_CSIdentitySetImageData) public func CSIdentitySetImageData() {}
@c(_CSIdentityAddAlias) public func CSIdentityAddAlias() {}
@c(_CSIdentityRemoveAlias) public func CSIdentityRemoveAlias() {}
@c(_CSIdentityAddMember) public func CSIdentityAddMember() {}
@c(_CSIdentityRemoveMember) public func CSIdentityRemoveMember() {}
@c(_CSIdentitySetIsEnabled) public func CSIdentitySetIsEnabled() {}
@c(_CSIdentitySetPassword) public func CSIdentitySetPassword() {}
@c(_CSIdentitySetCertificate) public func CSIdentitySetCertificate() {}
@c(_CSIdentityDelete) public func CSIdentityDelete() {}
@c(_CSIdentityCommit) public func CSIdentityCommit() -> UInt8 { 0 }
@c(_CSIdentityCommitAsynchronously) public func CSIdentityCommitAsynchronously() -> UInt8 { 0 }
@c(_CSIdentityIsCommitting) public func CSIdentityIsCommitting() -> UInt8 { 0 }
@c(_CSIdentityRemoveClient) public func CSIdentityRemoveClient() {}
@c(_OSALoad) public func OSALoad() -> Int32 { -4 }
@c(_OSAStore) public func OSAStore() -> Int32 { -4 }
@c(_OSAExecute) public func OSAExecute() -> Int32 { -4 }
@c(_OSADisplay) public func OSADisplay() -> Int32 { -4 }
@c(_OSACopyDisplayString) public func OSACopyDisplayString() -> Int32 { -4 }
@c(_OSAScriptError) public func OSAScriptError() -> Int32 { -4 }
@c(_OSADispose) public func OSADispose() -> Int32 { -4 }
@c(_OSASetScriptInfo) public func OSASetScriptInfo() -> Int32 { -4 }
@c(_OSAGetScriptInfo) public func OSAGetScriptInfo() -> Int32 { -4 }
@c(_OSASetActiveProc) public func OSASetActiveProc() -> Int32 { -4 }
@c(_OSAGetActiveProc) public func OSAGetActiveProc() -> Int32 { -4 }
@c(_OSAScriptingComponentName) public func OSAScriptingComponentName() -> Int32 { -4 }
@c(_OSACompile) public func OSACompile() -> Int32 { -4 }
@c(_OSACopyID) public func OSACopyID() -> Int32 { -4 }
@c(_OSACopyScript) public func OSACopyScript() -> Int32 { -4 }
@c(_OSAGetSource) public func OSAGetSource() -> Int32 { -4 }
@c(_OSACopySourceString) public func OSACopySourceString() -> Int32 { -4 }
@c(_OSACoerceFromDesc) public func OSACoerceFromDesc() -> Int32 { -4 }
@c(_OSACoerceToDesc) public func OSACoerceToDesc() -> Int32 { -4 }
@c(_OSASetSendProc) public func OSASetSendProc() -> Int32 { -4 }
@c(_OSAGetSendProc) public func OSAGetSendProc() -> Int32 { -4 }
@c(_OSASetCreateProc) public func OSASetCreateProc() -> Int32 { -4 }
@c(_OSAGetCreateProc) public func OSAGetCreateProc() -> Int32 { -4 }
@c(_OSASetDefaultTarget) public func OSASetDefaultTarget() -> Int32 { -4 }
@c(_OSAStartRecording) public func OSAStartRecording() -> Int32 { -4 }
@c(_OSAStopRecording) public func OSAStopRecording() -> Int32 { -4 }
@c(_OSALoadExecute) public func OSALoadExecute() -> Int32 { -4 }
@c(_OSACompileExecute) public func OSACompileExecute() -> Int32 { -4 }
@c(_OSADoScript) public func OSADoScript() -> Int32 { -4 }
@c(_OSASetCurrentDialect) public func OSASetCurrentDialect() -> Int32 { -4 }
@c(_OSAGetCurrentDialect) public func OSAGetCurrentDialect() -> Int32 { -4 }
@c(_OSAAvailableDialects) public func OSAAvailableDialects() -> Int32 { -4 }
@c(_OSAGetDialectInfo) public func OSAGetDialectInfo() -> Int32 { -4 }
@c(_OSAAvailableDialectCodeList) public func OSAAvailableDialectCodeList() -> Int32 { -4 }
@c(_OSASetResumeDispatchProc) public func OSASetResumeDispatchProc() -> Int32 { -4 }
@c(_OSAGetResumeDispatchProc) public func OSAGetResumeDispatchProc() -> Int32 { -4 }
@c(_OSAExecuteEvent) public func OSAExecuteEvent() -> Int32 { -4 }
@c(_OSADoEvent) public func OSADoEvent() -> Int32 { -4 }
@c(_OSAMakeContext) public func OSAMakeContext() -> Int32 { -4 }
@c(_OSAGetScriptDataFromURL) public func OSAGetScriptDataFromURL() -> Int32 { -4 }
@c(_OSALoadScriptData) public func OSALoadScriptData() -> Int32 { -4 }
@c(_OSALoadFile) public func OSALoadFile() -> Int32 { -4 }
@c(_OSAStoreFile) public func OSAStoreFile() -> Int32 { -4 }
@c(_OSALoadExecuteFile) public func OSALoadExecuteFile() -> Int32 { -4 }
@c(_OSADoScriptFile) public func OSADoScriptFile() -> Int32 { -4 }
