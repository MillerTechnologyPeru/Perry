#ifndef PERRY_CARBON_H
#define PERRY_CARBON_H

// libPerryCarbon: the provider for Carbon.framework (HIToolbox, QuickDraw
// and the rest of what Carbon apps link), for Mac apps built before Cocoa
// took over. Windows are AppKit's NSWindows and events AppKit's NSEvents,
// reached through the Objective-C runtime; QuickDraw's ports and offscreen
// worlds are memory of its own. What it lacks, CoreServices',
// ApplicationServices' and AppKit's providers have: Carbon re-exports them.

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define CARBON_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))

typedef int32_t OSStatus;
typedef int16_t OSErr;
typedef uint32_t OSType;
typedef unsigned char Boolean;
typedef unsigned char Str255[256];
typedef const unsigned char *ConstStr255Param;
typedef char **Handle;
typedef void *id;
typedef void *SEL;

enum {
    noErr = 0,
    paramErr = -50,
    memFullErr = -108,
    nilHandleErr = -109,
    resNotFound = -192,
    eventNotHandledErr = -9874,
    eventLoopTimedOutErr = -9875,
    eventLoopQuitErr = -9876,
    eventParameterNotFoundErr = -9870,
    errUnknownWindowClass = -5605,
    errInvalidWindowRef = -5600,
    unimpErr = -4,
};

// Darwin's i386 Carbon structures are laid out as on the 68000: two-byte
// alignment at most.
#pragma pack(push, 2)

typedef struct { int16_t v, h; } Point;
typedef struct { int16_t top, left, bottom, right; } Rect;
typedef struct { uint16_t red, green, blue; } RGBColor;
typedef struct { int16_t value; RGBColor rgb; } ColorSpec;
typedef struct {
    int32_t ctSeed;
    int16_t ctFlags;
    int16_t ctSize;
    ColorSpec ctTable[1];
} ColorTable, *CTabPtr, **CTabHandle;

typedef struct {
    void *baseAddr;
    int16_t rowBytes;
    Rect bounds;
    int16_t pmVersion;
    int16_t packType;
    int32_t packSize;
    int32_t hRes;
    int32_t vRes;
    int16_t pixelType;
    int16_t pixelSize;
    int16_t cmpCount;
    int16_t cmpSize;
    OSType pixelFormat;
    CTabHandle pmTable;
    void *pmExt;
} PixMap, *PixMapPtr, **PixMapHandle;

typedef struct {
    void *baseAddr;
    int16_t rowBytes;
    Rect bounds;
} BitMap;

typedef struct {
    int16_t gdRefNum;
    int16_t gdID;
    int16_t gdType;
    void *gdITable;
    int16_t gdResPref;
    void *gdSearchProc;
    void *gdCompProc;
    int16_t gdFlags;
    PixMapHandle gdPMap;
    int32_t gdRefCon;
    void *gdNextGD;
    Rect gdRect;
    int32_t gdMode;
    int16_t gdCCBytes;
    int16_t gdCCDepth;
    Handle gdCCXData;
    Handle gdCCXMask;
    Handle gdExt;
} GDevice, *GDPtr, **GDHandle;

typedef struct {
    int16_t patType;
    PixMapHandle patMap;
    Handle patData;
    Handle patXData;
    int16_t patXValid;
    Handle patXMap;
    uint8_t pat1Data[8];
} PixPat, *PixPatPtr, **PixPatHandle;

typedef struct {
    int16_t crsrType;
    PixMapHandle crsrMap;
    Handle crsrData;
    Handle crsrXData;
    int16_t crsrXValid;
    Handle crsrXHandle;
    uint16_t crsr1Data[16];
    uint16_t crsrMask[16];
    Point crsrHotSpot;
    int32_t crsrXTable;
    int32_t crsrID;
} CCrsr, *CCrsrPtr, **CCrsrHandle;

typedef struct {
    int16_t what;
    uint32_t message;
    uint32_t when;
    Point where;
    uint16_t modifiers;
} EventRecord;

typedef struct {
    int16_t ascent, descent, widMax, leading;
} FontInfo;

typedef struct {
    int16_t year, month, day, hour, minute, second, dayOfWeek;
} DateTimeRec;

typedef struct {
    Point pnLoc;
    Point pnSize;
    int16_t pnMode;
    uint8_t pnPat[8];
} PenState;

// A 64-bit number's words in the processor's order: the low word first on
// i386, the high word first on ppc.
typedef struct {
#if defined(__BIG_ENDIAN__) || defined(__powerpc__)
    int32_t hi;
    int32_t lo;
#else
    int32_t lo;
    int32_t hi;
#endif
} UnsignedWide;

// MARK: File Manager

/// An open fork's or resource file's reference number, wider on 64-bit
/// Darwin, which has none of the parameter blocks before FSRef's.
#if defined(__LP64__)
typedef int FSIORefNum;
#else
typedef int16_t FSIORefNum;
#endif

typedef struct {
    int16_t vRefNum;
    int32_t parID;
    unsigned char name[64];
} FSSpec;

typedef struct {
    uint16_t length;
    uint16_t unicode[255];
} HFSUniStr255;

/// CoreServices' own: an FSRef names a path in its table.
typedef struct { uint8_t hidden[80]; } FSRef;

/// Where FSIterateForks is in an item's forks: initialize is 0 before the
/// first call.
typedef struct {
    int32_t initialize;
    int16_t priv[6];
} CatPositionRec;

/// The original File Manager's read and write parameter block.
typedef struct io_block {
    struct io_block *qLink;
    int16_t qType, ioTrap;
    void *ioCmdAddr;
    void (*ioCompletion)(struct io_block *);
    volatile int16_t ioResult;
    unsigned char *ioNamePtr;
    int16_t ioVRefNum, ioRefNum;
    int8_t ioVersNum, ioPermssn;
    void *ioMisc, *ioBuffer;
    int32_t ioReqCount, ioActCount;
    int16_t ioPosMode;
    int32_t ioPosOffset;
} IOParam;

/// The header every other parameter block starts with: qLink, qType,
/// ioTrap, ioCmdAddr, ioCompletion, ioResult, ioNamePtr, ioVRefNum.
typedef struct {
    void *qLink;
    int16_t qType;
    int16_t ioTrap;
    void *ioCmdAddr;
    void *ioCompletion;
    OSErr ioResult;
    unsigned char *ioNamePtr;
    int16_t ioVRefNum;
} ParamHeader;

/// A file's or folder's catalog information: a file's Finder info, then
/// its ID and its forks' sizes; a folder's the same 16 bytes of Finder
/// info, its ID and its count of items.
typedef struct {
    ParamHeader header;
    int16_t ioFRefNum;
    int8_t ioFVersNum;
    int8_t filler1;
    int16_t ioFDirIndex;
    int8_t ioFlAttrib;
    int8_t ioACUser;
    uint8_t ioFlFndrInfo[16];
    int32_t ioDirID;            // ioDrDirID for a folder
    uint16_t ioFlStBlk;         // ioDrNmFls for a folder
    int32_t ioFlLgLen;
    int32_t ioFlPyLen;
    uint16_t ioFlRStBlk;
    int32_t ioFlRLgLen;
    int32_t ioFlRPyLen;
    uint32_t ioFlCrDat;
    uint32_t ioFlMdDat;
    uint32_t ioFlBkDat;
    uint8_t ioFlXFndrInfo[16];
    int32_t ioFlParID;          // ioDrParID for a folder
    int32_t ioFlClpSiz;
} CInfoPB;

typedef struct {
    ParamHeader header;
    int32_t filler1;
    int16_t ioVolIndex;
    uint32_t ioVCrDate;
    uint32_t ioVLsMod;
    int16_t ioVAtrb;
    uint16_t ioVNmFls;
    uint16_t ioVBitMap;
    uint16_t ioAllocPtr;
    uint16_t ioVNmAlBlks;
    uint32_t ioVAlBlkSiz;
    uint32_t ioVClpSiz;
    uint16_t ioAlBlSt;
    uint32_t ioVNxtCNID;
    uint16_t ioVFrBlk;
    uint16_t ioVSigWord;
    int16_t ioVDrvInfo;
    int16_t ioVDRefNum;
    int16_t ioVFSID;
    uint32_t ioVBkUp;
    int16_t ioVSeqNum;
    uint32_t ioVWrCnt;
    uint32_t ioVFilCnt;
    uint32_t ioVDirCnt;
    int32_t ioVFndrInfo[8];
} HVolumeParam;

typedef struct {
    ParamHeader header;
    int16_t ioRefNum;
    int8_t ioVersNum;
    int8_t ioPermssn;
    void *ioMisc;
    void *ioBuffer;
    int32_t ioReqCount;
    int32_t ioActCount;
    int16_t ioPosMode;
    int32_t ioPosOffset;
} HIOParam;

/// A file's parameters by name and folder ID: PBHCreate, PBHOpen, PBHRename,
/// PBHGetFInfo, PBHSetFInfo and the locks. ioPermssn is PBHOpen's, where
/// filler1 is; ioMisc, PBHRename's new name, is where ioFDirIndex is.
typedef struct {
    ParamHeader header;
    int16_t ioFRefNum;
    int8_t ioFVersNum;
    int8_t ioPermssn;
    int16_t ioFDirIndex;
    int8_t ioFlAttrib;
    int8_t ioFlVersNum;
    uint8_t ioFlFndrInfo[16];
    int32_t ioDirID;
    uint16_t ioFlStBlk;
    int32_t ioFlLgLen;
    int32_t ioFlPyLen;
    uint16_t ioFlRStBlk;
    int32_t ioFlRLgLen;
    int32_t ioFlRPyLen;
    uint32_t ioFlCrDat;
    uint32_t ioFlMdDat;
} HFileParam;

/// PBCatMove's and PBHMoveRename's: an item and the folder it is moved to.
typedef struct {
    ParamHeader header;
    int32_t filler1;
    unsigned char *ioNewName;
    int32_t filler2;
    int32_t ioNewDirID;
    int32_t filler3[2];
    int32_t ioDirID;
} CMovePBRec;

/// PBHCopyFile's.
typedef struct {
    ParamHeader header;
    int16_t ioDstVRefNum;
    int16_t filler8;
    unsigned char *ioNewName;
    unsigned char *ioCopyName;
    int32_t ioNewDirID;
    int32_t filler14;
    int32_t filler15;
    int32_t ioDirID;
} CopyParam;

/// PBHMapID's and PBHMapName's.
typedef struct {
    ParamHeader header;
    int16_t filler7;
    int16_t ioObjType;
    unsigned char *ioObjNamePtr;
    int32_t ioObjID;
} ObjParam;

/// An open file's control block: PBGetFCBInfo.
typedef struct {
    ParamHeader header;
    int16_t ioRefNum;
    uint16_t filler;
    int16_t ioFCBIndx;
    int16_t ioFCBobnoxiousfiller;
    int32_t ioFCBFlNm;
    uint16_t ioFCBFlags;
    uint16_t ioFCBStBlk;
    int32_t ioFCBEOF;
    int32_t ioFCBPLen;
    int32_t ioFCBCrPs;
    int16_t ioFCBVRefNum;
    int32_t ioFCBClpSiz;
    int32_t ioFCBParID;
} FCBPBRec;

/// HVolumeParam, with the sizes in bytes: PBXGetVolInfo.
typedef struct {
    ParamHeader header;
    uint32_t ioXVersion;
    int16_t ioVolIndex;
    uint32_t ioVCrDate;
    uint32_t ioVLsMod;
    int16_t ioVAtrb;
    uint16_t ioVNmFls;
    uint16_t ioVBitMap;
    uint16_t ioAllocPtr;
    uint16_t ioVNmAlBlks;
    uint32_t ioVAlBlkSiz;
    uint32_t ioVClpSiz;
    uint16_t ioAlBlSt;
    uint32_t ioVNxtCNID;
    uint16_t ioVFrBlk;
    uint16_t ioVSigWord;
    int16_t ioVDrvInfo;
    int16_t ioVDRefNum;
    int16_t ioVFSID;
    uint32_t ioVBkUp;
    int16_t ioVSeqNum;
    uint32_t ioVWrCnt;
    uint32_t ioVFilCnt;
    uint32_t ioVDirCnt;
    int32_t ioVFndrInfo[8];
    uint64_t ioVTotalBytes;
    uint64_t ioVFreeBytes;
} XVolumeParam;

/// A date as CoreServices keeps it: seconds since 1904 in 48 bits, and a
/// fraction.
typedef struct {
    uint16_t highSeconds;
    uint32_t lowSeconds;
    uint16_t fraction;
} UTCDateTime;

/// A volume's information, FSGetVolumeInfo's.
typedef struct {
    UTCDateTime createDate, modifyDate, backupDate, checkedDate;
    uint32_t fileCount, folderCount;
    uint64_t totalBytes, freeBytes;
    uint32_t blockSize, totalBlocks, freeBlocks, nextAllocation;
    uint32_t rsrcClumpSize, dataClumpSize, nextCatalogID;
    uint8_t finderInfo[32];
    uint16_t flags, filesystemID, signature, driveNumber;
    FSIORefNum driverRefNum;
} FSVolumeInfo;

typedef struct {
    ParamHeader header;
    uint32_t volumeIndex;
    uint32_t whichInfo;
    FSVolumeInfo *volumeInfo;
    HFSUniStr255 *volumeName;
    void *ref;
} FSVolumeInfoParam;

/// A fork's parameters by FSRef and reference number: PBOpenFork and its
/// kin.
typedef struct {
    void *qLink;
    int16_t qType;
    int16_t ioTrap;
    void *ioCmdAddr;
    void *ioCompletion;
    int16_t ioResult;
    void *reserved1;
    int16_t reserved2;
    FSIORefNum forkRefNum;
    uint8_t reserved3;
    int8_t permissions;
    const void *ref;
    void *buffer;
    uint32_t requestCount;
    uint32_t actualCount;
    uint16_t positionMode;
    int64_t positionOffset;
    uint16_t allocationFlags;
    uint64_t allocationAmount;
    unsigned long forkNameLength;
    const uint16_t *forkName;
    CatPositionRec forkIterator;
    HFSUniStr255 *outForkName;
} FSForkIOParam;

/// What an open fork is, as PBGetForkCBInfo gives it.
typedef struct {
    uint8_t flags;
    int8_t permissions;
    int16_t volume;
    uint32_t reserved2;
    uint32_t nodeID;
    uint32_t forkID;
    uint64_t currentPosition;
    uint64_t logicalEOF;
    uint64_t physicalEOF;
    uint64_t process;
} FSForkInfo;

typedef struct {
    void *qLink;
    int16_t qType;
    int16_t ioTrap;
    void *ioCmdAddr;
    void *ioCompletion;
    int16_t ioResult;
    FSIORefNum desiredRefNum;
    int16_t volumeRefNum;
    FSIORefNum iterator;
    int16_t actualRefNum;
    void *ref;
    FSForkInfo *forkInfo;
    HFSUniStr255 *forkName;
} FSForkCBInfoParam;

/// PBCreateFileAndOpenForkUnicode's.
typedef struct {
    void *qLink;
    int16_t qType;
    int16_t ioTrap;
    void *ioCmdAddr;
    void *ioCompletion;
    int16_t ioResult;
    const void *parentRef;
    unsigned long nameLength;
    const uint16_t *name;
    uint32_t whichInfo;
    const void *catInfo;
    unsigned long forkNameLength;
    const uint16_t *forkName;
    int8_t permissions;
    uint8_t reserved1;
    FSIORefNum forkRefNum;
    void *newRef;
} FSRefForkIOParam;

/// The FSRef calls' block: an FSRef, a name, and what is asked of them.
typedef struct {
    void *qLink;
    int16_t qType;
    int16_t ioTrap;
    void *ioCmdAddr;
    void *ioCompletion;
    int16_t ioResult;
    const unsigned char *ioNamePtr;
    int16_t ioVRefNum;
    int16_t reserved1;
    uint8_t reserved2;
    uint8_t reserved3;
    const void *ref;
    uint32_t whichInfo;
    void *catInfo;
    unsigned long nameLength;
    const uint16_t *name;
    uint32_t ioDirID;
    FSSpec *spec;
    void *parentRef;
    void *newRef;
    uint32_t textEncodingHint;
    HFSUniStr255 *outName;
} FSRefParam;

/// PBXLockRange's and PBXUnlockRange's.
typedef struct {
    void *qLink;
    int16_t qType;
    int16_t ioTrap;
    void *ioCmdAddr;
    void *ioCompletion;
    int16_t ioResult;
    FSIORefNum forkRefNum;
    uint64_t requestCount;
    uint16_t positionMode;
    int64_t positionOffset;
    uint64_t rangeStart;
} FSRangeLockParam;

/// File ID calls': PBCreateFileIDRef, PBResolveFileIDRef and PBDeleteFileIDRef.
typedef struct {
    ParamHeader header;
    int32_t filler14;
    unsigned char *ioDestNamePtr;
    int32_t filler15;
    int32_t ioDestDirID;
    int32_t filler16;
    int32_t filler17;
    int32_t ioSrcDirID;
    int16_t filler18;
    int32_t ioFileID;
} FIDParam;

/// PBCatSearch's.
typedef struct {
    ParamHeader header;
    FSSpec *ioMatchPtr;
    int32_t ioReqMatchCount;
    int32_t ioActMatchCount;
    int32_t ioSearchBits;
    CInfoPB *ioSearchInfo1;
    CInfoPB *ioSearchInfo2;
    int32_t ioSearchTime;
    CatPositionRec ioCatPosition;
    void *ioOptBuffer;
    int32_t ioOptBufSize;
} CSParam;

/// PBGetCatalogInfoBulk's.
typedef struct {
    void *qLink;
    int16_t qType;
    int16_t ioTrap;
    void *ioCmdAddr;
    void *ioCompletion;
    int16_t ioResult;
    uint8_t containerChanged;
    uint8_t reserved;
    uint32_t iteratorFlags;
    void *iterator;
    const void *container;
    unsigned long maximumItems;
    unsigned long actualItems;
    uint32_t whichInfo;
    void *catalogInfo;
    void *refs;
    FSSpec *specs;
    HFSUniStr255 *names;
    const void *searchParams;
} FSCatalogBulkParam;

typedef struct {
    ParamHeader header;
    int16_t ioDTRefNum;
    int16_t ioIndex;
    int32_t ioTagInfo;
    void *ioDTBuffer;
    int32_t ioDTReqCount;
    int32_t ioDTActCount;
    int8_t ioFiller1;
    uint8_t ioIconType;
    int16_t ioFiller2;
    int32_t ioDirID;
    OSType ioFileCreator;
    OSType ioFileType;
    int32_t ioFiller3;
    int32_t ioDTLgLen;
    int32_t ioDTPyLen;
    int16_t ioFiller4[14];
    int32_t ioAPPLParID;
} DTPB;

/// A working directory's parameters, for PBHSetVol and PBHGetVol.
typedef struct {
    ParamHeader header;
    int16_t filler1;
    int16_t ioWDIndex;
    int32_t ioWDProcID;
    int16_t ioWDVRefNum;
    int16_t filler2[7];
    int32_t reserved1;
    int32_t ioWDDirID;
    int32_t reserved2;
} WDPBRec;

/// A shared folder's access rights: AccessParam's fields after the header.
typedef struct {
    ParamHeader header;
    int16_t ioRefNum;
    int16_t ioDenyModes;
    int16_t filler4;
    int8_t filler5;
    int8_t ioACUser;
    int32_t filler6;
    int32_t ioACOwnerID;
    int32_t ioACGroupID;
    int32_t ioACAccess;
    int32_t ioDirID;
} AccessParam;

/// The volume's parameters, version 4's GetVolParmsInfoBuffer.
typedef struct {
    int16_t vMVersion;
    int32_t vMAttrib;
    void *vMLocalHand;
    int32_t vMServerAdr;
    int32_t vMVolumeGrade;
    int16_t vMForeignPrivID;
    int32_t vMExtendedAttributes;
    void *vMDeviceID;
    uint32_t vMMaxNameLength;
} GetVolParmsInfoBuffer;

#pragma pack(pop)

// AppKit's geometry: CGFloat is a float on 32-bit Darwin.
#if defined(__LP64__)
typedef double CGFloat;
#else
typedef float CGFloat;
#endif
typedef struct { CGFloat x, y; } NSPoint;
typedef struct { CGFloat width, height; } NSSize;
typedef struct { NSPoint origin; NSSize size; } NSRect;

// MARK: - The Appearance Manager and HITheme

// Their structures, for Appearance.swift and HITheme.swift. The headers pack
// them to 2 bytes, on 64-bit Darwin too.
// carbon_hi_rect is an HIRect, a CGRect, whose CGFloat goes by another name
// here: Swift keeps that one for Foundation's.
#if defined(__LP64__)
typedef double carbon_float;
#else
typedef float carbon_float;
#endif
typedef struct { carbon_float x, y; } carbon_hi_point;
typedef struct { carbon_float width, height; } carbon_hi_size;
typedef struct { carbon_hi_point origin; carbon_hi_size size; } carbon_hi_rect;

#pragma pack(push, 2)

typedef union {
    struct { int32_t viewsize; uint8_t pressState; } scrollbar;
    struct { uint8_t thumbDir, pressState; } slider;
    struct { uint8_t phase; } progress;
} ThemeTrackInfo;

typedef struct {
    uint16_t kind;
    Rect bounds;
    int32_t min, max, value;
    uint32_t reserved;
    uint16_t attributes;
    uint8_t enableState, filler1;
    ThemeTrackInfo trackInfo;
} ThemeTrackDrawInfo;

typedef struct {
    uint32_t state;
    uint16_t value, adornment;
} ThemeButtonDrawInfo;

typedef struct {
    uint16_t metricSize;
    int16_t titleHeight, titleWidth, popupTabOffset, popupTabWidth;
    uint16_t popupTabPosition;
} ThemeWindowMetrics;

typedef struct {
    uint32_t version;
    uint8_t enableState, pressState;
    carbon_float viewsize;
} HIScrollBarTrackInfo;

typedef struct {
    uint32_t version;
    uint16_t kind;
    carbon_hi_rect bounds;
    int32_t min, max, value;
    uint32_t reserved;
    uint16_t attributes;
    uint8_t enableState, filler1;
    ThemeTrackInfo trackInfo;
} HIThemeTrackDrawInfo;

typedef struct {
    uint32_t version, state;
    uint16_t kind, value, adornment;
    union { struct { double start, current; } time; uint32_t frame; } animation;
} HIThemeButtonDrawInfo;

typedef struct { uint32_t version, state; } HIThemeStateDrawInfo;   // a grabber's, placard's, separator's, tick mark's
typedef struct { uint32_t version, state, kind; } HIThemeKindDrawInfo;   // a group box's, header's, background's; a splitter's adornment, chasing arrows' index

typedef struct {
    uint32_t version;
    uint16_t style, direction;
    uint32_t size, adornment, kind, position;   // the last two from version 1
} HIThemeTabDrawInfo;

typedef struct {
    uint32_t version, state;
    uint16_t direction;
    uint32_t size, kind, adornment;             // the last two from version 1
} HIThemeTabPaneDrawInfo;

typedef struct { uint32_t version; uint16_t menuType; } HIThemeMenuDrawInfo;
typedef struct { uint32_t version; uint16_t itemType, state; } HIThemeMenuItemDrawInfo;
typedef struct { uint32_t version, kind, state; uint8_t isFocused; } HIThemeFrameDrawInfo;
typedef struct { uint32_t version; uint16_t state; uint32_t attributes; } HIThemeMenuBarDrawInfo;
typedef struct { uint32_t version; uint16_t state; uint32_t attributes; carbon_float condensedTitleExtra; } HIThemeMenuTitleDrawInfo;

typedef struct {
    uint32_t version, state;
    uint16_t windowType;
    uint32_t attributes;
    carbon_float titleHeight, titleWidth;
} HIThemeWindowDrawInfo;

typedef struct {
    uint32_t version, widgetState;
    uint16_t widgetType;
    uint32_t windowState;
    uint16_t windowType;
    uint32_t attributes;
    carbon_float titleHeight, titleWidth;
} HIThemeWindowWidgetDrawInfo;

typedef struct { uint32_t version, state; uint16_t orientation, size; } HIThemePopupArrowDrawInfo;
typedef struct { uint32_t version, state, kind; uint16_t direction; uint32_t size; } HIThemeGrowBoxDrawInfo;
typedef struct { uint32_t version, state; uint16_t value; uint32_t size, kind, position, adornment; } HIThemeSegmentDrawInfo;

typedef struct {
    uint32_t version, state;
    uint16_t fontID;
    uint32_t horizontalFlushness, verticalFlushness, options, truncationPosition, truncationMaxLines;
    uint8_t truncationHappened, filler1;
    const void *font;                           // from version 1
} HIThemeTextInfo;

#pragma pack(pop)

/// Sets the cursor NSCursor has by a name ("IBeamCursor").
void carbon_cursor_named(const char *name);
/// Adds an item to a collection: AddCollectionItem.
int16_t carbon_collection_add(void *collection, uint32_t tag, int32_t id, int32_t size, const void *data);

// MARK: - Regions

// A MacRegion: its size in bytes and its bounding box, followed, for a region
// that isn't a rectangle, by its scanlines. PerryCarbon's Swift keeps them.
typedef struct carbon_region {
    uint16_t rgnSize;
    Rect rgnBBox;
} carbon_region, **RgnHandle;

void carbon_UnionRgn(RgnHandle, RgnHandle, RgnHandle) CARBON_SYMBOL(UnionRgn);
void carbon_DiffRgn(RgnHandle, RgnHandle, RgnHandle) CARBON_SYMBOL(DiffRgn);
void carbon_SectRgn(RgnHandle, RgnHandle, RgnHandle) CARBON_SYMBOL(SectRgn);
Boolean carbon_EmptyRgn(RgnHandle) CARBON_SYMBOL(EmptyRgn);
RgnHandle carbon_region_new(const Rect *bounds);
void carbon_region_dispose(RgnHandle region);
void carbon_region_recording_free(void *recording);

/// Icon Services (IconRefs.swift, icons.c): an IconRef's family as .icns
/// bytes, malloc'd, for PlotIconRefInContext; the .icns file a file's icon is
/// in, its own or its bundle's.
bool carbon_icon_ref_icns(void *icon, uint8_t **bytes, size_t *size);
bool carbon_icon_path(const char *path, char *out, size_t size);
void carbon_region_set(RgnHandle region, const Rect *bounds);
void carbon_region_copy(RgnHandle source, RgnHandle destination);
void carbon_region_offset(RgnHandle region, int16_t dh, int16_t dv);
/// The rectangles a region is made of, for the caller to free.
Rect *carbon_region_rects(RgnHandle region, int32_t *count);

// MARK: - Ports

// A port, a window's or an offscreen world's: QuickDraw draws into its
// pixels, a window's is shown in its content view.
typedef struct carbon_port {
    uint32_t magic;
    struct carbon_window *window;
    PixMapHandle pixmap;
    Rect portRect;
    RGBColor foreground, background;
    Point pen, penSize;
    int16_t penMode, penVisibility;
    uint8_t penPattern[8];
    RgnHandle clip, visible;
    void *recording;   // what OpenRgn has gathered, PerryCarbon's Swift's
    int16_t textFont, textSize, textFace, textMode;
    GDHandle device;
    bool ownsPixels;
    // What SetPort* calls keep for the port.
    RGBColor opColor, hiliteColor;
    int16_t chExtra, fracHPenLocation;
    int32_t spExtra;
    void *grafProcs;
    void *picSaveHandle, *polySaveHandle, *regionSaveHandle;
    Point patternOrigin;
    uint8_t backPattern[8];
    PixPatHandle penPixPat, backPixPat, fillPixPat;
    void *customXFerProc;
    uint32_t customXFerFlags, customXFerRefCon;
    id quickDrawView;  // The AppKit view owns the port.
    bool drawn;        // drawn into since it was last shown
} carbon_port, *CGrafPtr;

#define CARBON_PORT_MAGIC 0x50525450u   // 'PRTP'

/// In Swift: plays a picture's opcodes into the current port, scaled to the rectangle.
bool carbon_picture_play(const void *bytes, size_t length, const Rect *frame);
// The calls of the Carbon API by their C names, for Swift: their own names are the API's symbols.
CTabHandle carbon_ctable_new(int16_t identifier);
void carbon_ctable_dispose(CTabHandle table);
const BitMap *carbon_port_copybits_bitmap(CGrafPtr port);
OSStatus carbon_port_context(CGrafPtr port, void **context);
OSStatus carbon_port_rows(CGrafPtr port, int top, int bottom, void **context);
void carbon_cursor_arrow(void);
bool carbon_named_cursor_exists(const char *name);
CGrafPtr carbon_port_new(int width, int height, int depth, void *pixels, long rowBytes);
void carbon_port_resize(CGrafPtr port, int width, int height);
void carbon_port_free(CGrafPtr port);
CGrafPtr carbon_current_port(void);
void carbon_clear_window_pixels(CGrafPtr port);

// ATSUI's styles and layouts, for ATSUI.swift, which keeps what they are set
// to (Graphite's ATSUStyle and ATSUTextLayout) and writes here what fonts.c
// lays out and draws from.
#define CARBON_ATSU_STYLE_MAGIC 0x41545359u    // 'ATSY'
#define CARBON_ATSU_LAYOUT_MAGIC 0x4154534cu   // 'ATSL'

typedef struct {
    uint32_t magic;
    uint32_t font;     // ATSUFontID: an FMFont
    uint32_t refcon;
    int32_t size;      // Fixed
    int32_t imposed_width, after_shift;
    float red, green, blue, alpha;
    bool bold, italic;
    bool has_imposed_width, has_after_shift;
} atsu_style;

#pragma pack(push, 2)
typedef struct {
    uint16_t glyphID;
    uint32_t flags;
    uint32_t originalOffset;
    int32_t realPos;
} ATSLayoutRecord;
#pragma pack(pop)

typedef struct {
    int32_t position;
    uint32_t type;
} atsu_tab;

typedef struct {
    uint32_t magic;
    const uint16_t *text;
    const uint16_t **text_handle;   // the text is a handle's, if not NULL
    uint32_t offset, length, total;
    atsu_style *style;
    int32_t width, line_width;
    uint32_t line_start;
    uint32_t soft_break_start, soft_break_end;
    bool transient_matching;
    atsu_tab *tabs;
    size_t tab_count;
    void *context;
    bool context_color;         // draw in the context's fill color, not the style's
    ATSLayoutRecord *records;   // the last laid out, for the direct access
    bool adjusted;              // the program's post-layout override has run
} atsu_layout;

// Fonts, for QuickDrawFonts.swift. A font number of the Font Manager's has its
// font's data and its face's number in it; a name has such a number, or 0.
bool carbon_font_data(int16_t family, const uint8_t **data, size_t *length, int *face);
int16_t carbon_family_number(const char *name);
// In Swift: the name of a classic font number (3 is Geneva), or an empty string.
void carbon_classic_font_name(int16_t family, unsigned char *name);
bool carbon_family_instance_font(int16_t family, int16_t style, uint32_t *font, int16_t *intrinsic);
uint32_t carbon_font_reference(const char *path, int face);
bool carbon_font_file(uint32_t reference, char *path, size_t size);
bool carbon_font_family(uint32_t reference, char *name, size_t size);
bool carbon_font_tables(uint32_t reference, const uint8_t **data, size_t *length, uint32_t *directory);
uint32_t carbon_family_font(int16_t family);
int16_t carbon_font_family_number(uint32_t reference);
void *carbon_font_cgfont(uint32_t reference);
// For ATSUIMeasuring.swift: fonts.c draws a layout's characters, with the
// first line's baseline at a Fixed point of the port.
OSStatus carbon_atsu_draw_text(void *layout, uint32_t offset, uint32_t length, int32_t x, int32_t y);
/// A Float32Point, as ATSUDrawGlyphInfo is given one.
typedef struct {
    float x, y;
} carbon_float32_point;
GDHandle carbon_main_device(void);
/// Shows what QuickDraw drew into a window's port in its content view.
void carbon_port_flush(CGrafPtr port);
/// Shows the windows drawn into since they were last shown, as the event
/// loop does on a Mac. A program polling for events (a timeout of 0) has them
/// shown at most 60 times a second.
void carbon_show_drawn_windows(double timeout);

// MARK: - Windows

typedef struct carbon_window {
    uint32_t magic;
    id nswindow;
    id view;
    carbon_port *port;
    /// The content's, in global coordinates.
    Rect bounds;
    uint32_t windowClass;
    uint32_t attributes;
    int16_t kind;
    long refCon;
    bool visible;
    struct carbon_window_group *group;
    struct carbon_target *target;
    struct carbon_window *next;
    // What the rest of the Window Manager's calls keep for a window.
    int retains;
    int16_t variant;
    int8_t hilite;                 // -1 as its place in the list says, else HiliteWindow's
    bool collapsed, toolbarVisible, hasProxySpec, hasProxyRef, hasIdealUserState, wasVisible;
    uint32_t attributesHigh, modality, activationScope, availability;
    uint64_t featuresSet, featuresCleared;
    Rect userState, standardState, idealUserState;
    NSSize minimumSize, maximumSize;
    struct carbon_window_property *properties;
    id alternateTitle, colorSpace;
    Handle proxyAlias;
    FSSpec proxySpec;
    FSRef proxyRef;
    void *proxyIcon, *toolbar, *toolbarView, *paintProc, *paintRefCon, *definition;
    Handle picture;
    PixPatHandle contentPattern;
    struct carbon_control *defaultButton, *cancelButton;
    struct carbon_window *unavailable, *sheetParent, *drawerParent;
    uint32_t drawerPreferredEdge, drawerEdge, drawerState, paintOptions;
    CGFloat drawerLeading, drawerTrailing;
    struct carbon_menu *dockMenu;
    int16_t themeBrush;
    CGFloat border[4];
    int32_t sharingType, backingLocation, depth;
    struct carbon_port *dockPort;
    bool accessibilityIgnored;
    void *helpCallback, *dragTracking, *dragTrackingData, *dragReceive, *dragReceiveData;
    RgnHandle updateRegion, savedVisible;
    bool updateDelivered;
    bool drawingViews;
    /// Its root view and the one its controls are in, and whether the Control
    /// Manager has been given it (CreateRootControl, or a control made).
    struct carbon_control *rootView, *contentView;
    bool hasRootControl;
} carbon_window, *WindowRef;

/// The window whose own menu bar, above its content, is at a point.
WindowRef carbon_menu_bar_window(Point global);

#define CARBON_WINDOW_COMPOSITES (1u << 19)

/// One step of following the mouse while its button is down: takes what
/// AppKit has, gives the mouse in global coordinates, and says whether the
/// button is still down.
bool carbon_track_mouse(Point *global);

/// An AppKit event Carbon's handlers are being given, after which AppKit has
/// it as well: whether one is, and whether a handler typed it (TXNKeyDown).
typedef struct { bool dispatching, typed; } carbon_text_dispatch;
extern carbon_text_dispatch carbon_text_events;
bool carbon_text_focused(void);
bool carbon_text_wants_key(uint16_t unit);

#define CARBON_WINDOW_MAGIC 0x57494e44u   // 'WIND'

WindowRef carbon_window_from(void *pointer);
WindowRef carbon_window_for_nswindow(id nswindow);
WindowRef carbon_front_window(void);

OSStatus carbon_CreateNewWindow(uint32_t windowClass, uint32_t attributes, const Rect *bounds, WindowRef *out)
    CARBON_SYMBOL(CreateNewWindow);
OSStatus carbon_SetWindowTitleWithCFString(WindowRef window, id title) CARBON_SYMBOL(SetWindowTitleWithCFString);
OSStatus carbon_RepositionWindow(WindowRef window, WindowRef parent, uint32_t method) CARBON_SYMBOL(RepositionWindow);
void carbon_OffsetRect(Rect *rect, int16_t dh, int16_t dv) CARBON_SYMBOL(OffsetRect);
void carbon_SetPort(CGrafPtr port) CARBON_SYMBOL(SetPort);
void carbon_GlobalToLocal(Point *point) CARBON_SYMBOL(GlobalToLocal);
void carbon_LocalToGlobal(Point *point) CARBON_SYMBOL(LocalToGlobal);
void carbon_ShowWindow(WindowRef window) CARBON_SYMBOL(ShowWindow);
bool ui_menu_bar_visible(void);

// MARK: - Controls

typedef struct carbon_target carbon_target;
// Swift takes a type called ControlRef for Core Foundation's, which it isn't here.
typedef struct carbon_control carbon_control, *carbon_control_ref;
#define ControlRef carbon_control_ref
struct carbon_menu;

typedef struct { OSType signature; int32_t id; } ControlID;
typedef struct { OSType signature, kind; } ControlKind;

/// A control, and an HIView, which are one. What it is in, where, and its
/// state are its model's, a Graphite View (Views.swift), and are copied here
/// as they change: `bounds` is where it is in its window's content.
struct carbon_control {
    uint32_t magic;
    uint32_t retains;
    WindowRef window;
    ControlRef parent;
    id view;
    bool accessibilityIgnored;
    Rect bounds;
    Point origin;      // the top left of its own coordinates
    OSType kind;
    bool unicodeText;   // whether a field is of the newer kind, 'eutx'
    OSType signature;
    int32_t identifier;
    uint32_t command;
    long refCon;
    bool visible, active, enabled;
    /// A window's root view or its content view, which AppKit places.
    bool isRoot;
    int32_t value, minimum, maximum;
    struct carbon_menu *menu;      // a pop-up button's
    id *radios;        // a radio group's buttons
    int radio_count;
    carbon_target *target;
    ControlRef next;   // all there are, the last made first
    // The original Control Manager's.
    int16_t procID;
    void *pane;
    uint8_t hilite;
    bool dragTracking, custom, needsDisplay;
    RgnHandle damage;  // View-local. NULL with needsDisplay means the whole view.
    int32_t viewSize;
    void *action, *definition, *colorProc, *keyFilter;
    Handle dataHandle;
    ControlRef supervisor;
    struct control_property *properties;
    void *model;
};

#define CARBON_CONTROL_MAGIC 0x434e544cu   // 'CNTL'

/// An HIObject that isn't a view.
typedef struct carbon_object {
    uint32_t magic;
    uint32_t retains;
    carbon_target *target;
} carbon_object;

#define CARBON_OBJECT_MAGIC 0x48494f42u   // 'HIOB'

/// The control a pointer is, or NULL.
ControlRef carbon_control_from(void *pointer);
/// The control for an object of a class: one of AppKit's for those of the
/// Toolbox's that are, and a view that draws nothing for others.
ControlRef carbon_control_for_class(const char *identifier);
/// Puts a control's view of AppKit's where the control is, in its window or
/// out of it, and shows what it is set to.
void carbon_control_attach(ControlRef control, WindowRef window);
void carbon_control_show_place(ControlRef control);
void carbon_control_show_state(ControlRef control, bool hidden, bool enabled);
void carbon_control_show_value(ControlRef control);
void carbon_control_show_hilite(ControlRef control);
/// Has AppKit draw a control of its own again.
void carbon_control_redisplay(ControlRef control);
/// Stacks AppKit's views as the controls are, given back to front.
void carbon_controls_stack(WindowRef window, const ControlRef *controls, int count);
/// Frees a control nothing refers to any more.
void carbon_control_free(ControlRef control);
/// Whether a control is one a program defines, which is sent its events.
bool carbon_control_is_custom(ControlRef control);
int16_t carbon_control_part(ControlRef control, Point point);
/// The text and images of the controls AppKit draws; false for another.
bool carbon_control_set_text(ControlRef control, id text);
id carbon_control_copy_text(ControlRef control);
bool carbon_control_set_flush(ControlRef control, int alignment, int truncation);
bool carbon_control_set_font(ControlRef control, void *font);
bool carbon_control_set_image(ControlRef control, void *image, bool isNSImage);
bool carbon_control_best_size(ControlRef control, int *width, int *height, int *baseline);
/// Focuses a text field, or asks whether its text is being edited.
bool carbon_control_edit(ControlRef control);
bool carbon_control_is_editing(ControlRef control);
void carbon_window_end_editing(WindowRef window);
/// Tells a control's handlers a part of it was chosen, and sends its command
/// if none took that.
OSStatus carbon_control_hit(ControlRef control, int16_t part, uint32_t modifiers);
int16_t carbon_control_track(ControlRef control, Point start);
OSStatus carbon_retain_control(void *object);
OSStatus carbon_release_control(void *object);
unsigned long carbon_control_retain_count(void *object);
ControlRef carbon_control_make_root(WindowRef window, OSType kind);
void *carbon_image_from_nsimage(id image);

/// Events, for Swift.
void *carbon_event_make(uint32_t eventClass, uint32_t kind);
void carbon_event_put(void *event, uint32_t name, uint32_t type, size_t size, const void *data);
/// A parameter if the event has it: its type, and as much of it as fits.
uint32_t carbon_event_take(void *event, uint32_t name, uint32_t desired, size_t size, void *data);
void carbon_event_drop(void *event);
OSStatus carbon_event_send(void *event, carbon_target *target);
/// Calls one handler, which has none after it.
OSStatus carbon_event_call(void *event, void *procedure, void *userData, carbon_target *target);
OSStatus carbon_target_install(carbon_target *target, void *procedure, size_t count, const uint32_t *types, void *userData);
void *carbon_target_owner(carbon_target *target);
/// Whether a target has no handlers, so needn't be sent what nobody sees.
bool carbon_target_is_idle(carbon_target *target);
/// The target of the handler running in a call.
carbon_target *carbon_call_target(void *call);
extern bool carbon_has_delegates __attribute__((swift_attr("nonisolated(unsafe)")));

/// What AppKit's buttons and menu items do when chosen: their command to
/// the window's target, or the focus's.
void carbon_action_register(id sender, uint32_t command, WindowRef window, void *menu, uint16_t item);
id carbon_action_target(void);
/// The control a window's others are in, made the first time it's asked for:
/// its content view if it composites, else its root.
ControlRef carbon_root_control(WindowRef window);
OSStatus carbon_attach_window_frame(WindowRef window, ControlRef frame);
/// A control over a view of AppKit's, in the window's content, at bounds
/// in the window's coordinates.
ControlRef carbon_control_new(WindowRef window, ControlRef parent, id view, const Rect *bounds, OSType kind);
void carbon_control_set_id(ControlRef control, OSType signature, int32_t identifier);
id carbon_control_view(ControlRef control);
void carbon_control_revert(ControlRef control);
NSRect carbon_view_frame(WindowRef window, const Rect *bounds);
/// A label's view, and a push button's that sends its command.
id carbon_label_view(id text, bool small);
id carbon_button_view(id title, uint32_t command, WindowRef window, int type);

// MARK: - Menus

typedef struct carbon_menu *MenuRef;
MenuRef carbon_menu_new(int16_t identifier, id title);
/// An item, or a separator for no title: its NSMenuItem.
id carbon_menu_add(MenuRef menu, id title, uint32_t command, const char *key, uint32_t modifiers);
void carbon_menu_set_submenu(MenuRef menu, id item, MenuRef submenu);
void carbon_menu_set_plain(MenuRef menu);
id carbon_menu_object(MenuRef menu);
id carbon_pascal_string(const unsigned char *text);
/// Mac OS Roman's upper half, as Unicode.
extern const uint16_t carbon_mac_roman[128];
ControlRef carbon_popup_control(WindowRef window, const Rect *bounds, MenuRef menu, int32_t value, uint32_t command, id title);
void carbon_label_fit(id field, const Rect *bounds, bool small);
ControlRef carbon_checkbox_control(WindowRef window, const Rect *bounds, id title, int32_t value, uint32_t command, bool small);
ControlRef carbon_radio_group_control(WindowRef window, const Rect *bounds, id *titles, int count, int rows, int spacing,
                                      int32_t value, uint32_t command, bool small);
ControlRef carbon_group_box_control(WindowRef window, const Rect *bounds, id title, bool small);
ControlRef carbon_edit_text_control(WindowRef window, const Rect *bounds, id text, bool small);
void carbon_menu_bar_set(MenuRef bar);
/// An item of a menu was chosen: what MenuChoice and the pop-up calls report.
void carbon_menu_chosen(void *menu, uint16_t item);
/// Whether the program's handlers took the command of the item chosen.
void carbon_menu_command_sent(OSStatus status);
/// Gives AppKit the last mouse down, whose menu bar then tracks the mouse
/// until a menu closes. False if it wasn't in a window's menu bar.
bool carbon_menu_bar_track(void);

// MARK: - Event targets

carbon_target *carbon_application_target(void);
carbon_target *carbon_target_new(void *owner);
void carbon_target_free(carbon_target *target);

/// Sends a command (a menu item's, a control's) to a target: the user
/// focus's when NULL.
OSStatus carbon_process_command(uint32_t command, void *control, void *menu, uint16_t item, carbon_target *target);

/// Whether the command is a Dialog Manager dialog's button's, which ends
/// that dialog's ModalDialog with the button's item.
bool carbon_dialog_command(uint32_t command);

/// The application is asked to quit (Quit in its menu).
OSStatus carbon_quit_requested(void);

// MARK: - Places

/// The main bundle's folder and its executable's path, NULL if there is no
/// bundle: programs find their data beside them.
const char *carbon_bundle_path(void);
const char *carbon_executable_path(void);
/// The main bundle's Localized.rsrc, using the bundle's language search.
const char *carbon_localized_resource_path(void);
/// The disc mounted at `index` (from 0): its name and mount point. Returns
/// the count of discs mounted, so a disc is there if `index` is below it.
int carbon_disc_volume(int index, char *name, size_t name_size, char *mount, size_t mount_size);
/// Its BSD name; 1 if it is locked, 0 if it can be written, -1 if unknown.
int carbon_disc_device(int index, char *device, size_t device_size);
/// Where the startup volume's space is counted: the home's file system.
const char *carbon_startup_volume_path(void);

// MARK: - Apple events

/// Sends the application its 'oapp' event, once, as it starts its loop.
/// Sends a view kEventControlDraw. `bounds` is where it is in the window's
/// content, `origin` its own coordinates there, and `damage` in those. It
/// draws in the window's port, or in `context` if there is one.
void carbon_draw_control_event(WindowRef window, carbon_target *target, ControlRef control, Rect bounds, Point origin,
                               RgnHandle damage, void *context);
void carbon_display_views(void);
void carbon_present_views(void);
bool carbon_yield_for_events(void);
WindowRef carbon_pending_update(void);
OSStatus carbon_InvalWindowRect(WindowRef, const Rect *) CARBON_SYMBOL(InvalWindowRect);
bool carbon_launch_pending(void);
void carbon_apple_event_open(void);
/// Sends it 'quit': false if it has no handler for it.
bool carbon_apple_event_quit(void);

// MARK: - The runtime

extern id (*objc_send)(id, SEL, ...);
/// The send for a method returning a structure: on 32-bit PowerPC every
/// structure returns through memory, so the loader's stret send; elsewhere
/// objc_send, as the structures sent for here return in registers.
extern id (*objc_send_stret)(id, SEL, ...);
/// The send for a method returning an NSRect, which is through memory on
/// 32-bit and 64-bit Intel too.
extern id (*objc_send_rect)(id, SEL, ...);
extern SEL (*objc_selector)(const char *);
extern id (*objc_class)(const char *);
extern void *(*carbon_lookup)(const char *library, const char *name);

// Each place keeps the one it found, so the name there can only be a literal:
// one chosen as it runs is objc_selector's or objc_class's.
#define SELECTOR(name) ({ static SEL selector_; if (!selector_) selector_ = objc_selector("" name); selector_; })
#define CLASS(name) ({ static id class_; if (!class_) class_ = objc_class("" name); class_; })
#define SEND(object, name) objc_send((id)(object), SELECTOR(name))
/// A message with one object argument (a sender, nil for none).
#define SEND1(object, name, argument) ((id (*)(id, SEL, id))objc_send)((id)(object), SELECTOR(name), (id)(argument))

/// A function of another library: CoreFoundation's, AppKit's.
OSStatus carbon_CoreEndianFlipData(OSType domain, OSType type, int16_t resourceID, void *data, size_t length, uint8_t currentlyNative)
    CARBON_SYMBOL(CoreEndianFlipData);
void *carbon_function(const char *library, const char *name);
/// What Carbon's code calls for a procedure an application gave it: on
/// 32-bit PowerPC the loader's stub, which calls Darwin code from a frame
/// laid out as a Darwin caller's (whose parameter area the procedure may
/// store its arguments in) and keeps r2; Carbon's own functions, and every
/// function elsewhere, as they are.
void *carbon_darwin_function(void *function);
#define CARBON_DARWIN(function) ((__typeof__(function))carbon_darwin_function((void *)(function)))
#define COREFOUNDATION "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
#define APPKIT "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit"
#define CORESERVICES "/System/Library/Frameworks/CoreServices.framework/CoreServices"

/// The application, made and launched the first time it's needed.
id carbon_application(void);
/// A UTF-8 string as an autoreleased NSString.
id carbon_string(const char *utf8);
/// A UTF-8 string as an NSString the caller owns, as a CFStringRef a Copy
/// function gives.
void *carbon_copy_string(const char *utf8);
double carbon_now(void);

void carbon_warn(const char *format, ...) __attribute__((format(printf, 1, 2)));
bool carbon_trace_enabled(void);
#define CARBON_TRACE(...) do { if (carbon_trace_enabled()) carbon_warn(__VA_ARGS__); } while (0)

#endif
