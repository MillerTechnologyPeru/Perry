#ifndef BITPAINT_FIXTURE_CARBON_H
#define BITPAINT_FIXTURE_CARBON_H

/* Fixture-only declarations for the classic i386 Carbon ABI removed from
 * Apple's current SDK. These let the original upstream C file build without
 * redistributing an old Apple SDK. */
typedef unsigned char Boolean;
typedef unsigned char UInt8;
typedef unsigned short UInt16;
typedef unsigned long UInt32;
typedef signed long SInt32;
typedef signed short OSErr;
typedef signed long OSStatus;
typedef unsigned long OSType;
typedef unsigned char Str255[256];
typedef const unsigned char *ConstStr255Param;
typedef char *Ptr;
typedef char **Handle;
typedef struct OpaqueWindow *WindowPtr;
typedef struct OpaqueGrafPort *CGrafPtr;
typedef struct OpaqueMenu *MenuRef;
typedef MenuRef MenuHandle;

#define nil ((void *)0)
#define true 1
#define false 0
#define pascal
#define HiWord(value) ((short)(((unsigned long)(value) >> 16) & 0xFFFF))
#define LoWord(value) ((short)((unsigned long)(value) & 0xFFFF))

#pragma pack(push, 2)
typedef struct { short v, h; } Point;
typedef struct { short top, left, bottom, right; } Rect;
typedef struct { unsigned char pat[8]; } Pattern;
typedef struct { Ptr baseAddr; short rowBytes; Rect bounds; } BitMap;
typedef struct {
    UInt16 what;
    UInt32 message;
    UInt32 when;
    Point where;
    UInt16 modifiers;
} EventRecord;
typedef struct { OSType descriptorType; Handle dataHandle; } AppleEvent;
#pragma pack(pop)

typedef OSErr (*AEEventHandlerUPP)(const AppleEvent *, AppleEvent *, UInt32);
#define NewAEEventHandlerUPP(procedure) (procedure)

enum {
    noErr = 0,
    mouseDown = 1, mouseUp = 2, keyDown = 3, autoKey = 5, updateEvt = 6, activateEvt = 8,
    everyEvent = 0xFFFF, charCodeMask = 0xFF, activeFlag = 1, cmdKey = 1 << 8,
    inMenuBar = 1, inSysWindow = 2, inContent = 3, inDrag = 4,
    noGrowDocProc = 4, gestaltMenuMgrAttr = 'menu', gestaltMenuMgrAquaLayoutMask = 1 << 1,
    kCoreEventClass = 'aevt', kAEQuitApplication = 'quit'
};

Rect *GetWindowPortBounds(WindowPtr window, Rect *bounds);
BitMap *GetQDGlobalsScreenBits(BitMap *bits);
Pattern *GetQDGlobalsBlack(Pattern *pattern);
void EraseRect(const Rect *rect);
void FillRect(const Rect *rect, const Pattern *pattern);
void SetRect(Rect *rect, short left, short top, short right, short bottom);
Ptr NewPtr(long size);
short Alert(short resource, void *filter);
void HiliteMenu(short menu);
Boolean GetNextEvent(UInt16 mask, EventRecord *record);
short FindWindow(Point where, WindowPtr *window);
long MenuSelect(Point where);
void DragWindow(WindowPtr window, Point where, const Rect *bounds);
WindowPtr FrontWindow(void);
void SelectWindow(WindowPtr window);
long MenuKey(short character);
void BeginUpdate(WindowPtr window);
void EndUpdate(WindowPtr window);
void GlobalToLocal(Point *point);
UInt32 TickCount(void);
MenuRef GetMenu(short resource);
MenuRef GetMenuHandle(short menu);
void InsertMenu(MenuRef menu, short before);
void DeleteMenuItem(MenuRef menu, short item);
void DrawMenuBar(void);
OSErr Gestalt(OSType selector, SInt32 *result);
void FlushEvents(UInt16 mask, UInt16 stopMask);
void InitCursor(void);
OSErr AEInstallEventHandler(OSType eventClass, OSType eventID, AEEventHandlerUPP handler, UInt32 refcon, Boolean systemHandler);
void ExitToShell(void);
WindowPtr NewWindow(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible,
                    short procID, WindowPtr behind, Boolean closeBox, long refCon);
CGrafPtr GetWindowPort(WindowPtr window);
void SetPort(CGrafPtr port);
#endif
