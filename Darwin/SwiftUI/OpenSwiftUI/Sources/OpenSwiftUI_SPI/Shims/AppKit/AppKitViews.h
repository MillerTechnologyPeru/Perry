//
//  AppKitViews.h
//  OpenSwiftUI_SPI
//
//  Status: Perry's declarations
//
//  AppKit's NSResponder, NSView and NSViewController, as much of them as
//  SwiftUI's AppKit integration uses, for the Mac Catalyst build that
//  stands in for a Mac app's SwiftUI: AppKit can't be imported there, and
//  NSHostingView, NSHostingController and NSViewRepresentable subclass or
//  name these classes. The classes are AppKit's, found by name when SwiftUI
//  is loaded into a Mac app.
//
//  The Mac Catalyst build still reads AppKit's own headers, which mark
//  these classes unavailable there, so they are declared under Perry's
//  names (PerryNSView...), with AppKit's names as their runtime names: they
//  are AppKit's classes in the binary and in Swift's runtime type names,
//  and distinct from AppKit's declarations to the compiler.

#ifndef AppKitViews_h
#define AppKitViews_h

#if __has_include(<TargetConditionals.h>)
#include <TargetConditionals.h>
#endif

#if defined(TARGET_OS_MACCATALYST) && TARGET_OS_MACCATALYST

#import <Foundation/Foundation.h>
#import <QuartzCore/CALayer.h>

NS_HEADER_AUDIT_BEGIN(nullability, sendability)

NS_SWIFT_UI_ACTOR
__attribute__((objc_runtime_name("NSResponder")))
@interface PerryNSResponder : NSObject <NSCoding>

- (instancetype)init NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_DESIGNATED_INITIALIZER;

- (void)mouseDown:(id)event;
- (void)mouseDragged:(id)event;
- (void)mouseUp:(id)event;

@end

NS_SWIFT_UI_ACTOR
__attribute__((objc_runtime_name("NSView")))
@interface PerryNSView : PerryNSResponder

- (instancetype)initWithFrame:(CGRect)frameRect NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_DESIGNATED_INITIALIZER;

@property CGRect frame;
@property CGRect bounds;
@property (readonly, getter=isFlipped) BOOL flipped;
@property (getter=isHidden) BOOL hidden;

@property (nullable, readonly, unsafe_unretained) PerryNSView *superview;
@property (copy) NSArray<__kindof PerryNSView *> *subviews;
/// The view's NSWindow.
@property (nullable, readonly, weak) NSObject *window;
- (void)addSubview:(PerryNSView *)view;
- (void)removeFromSuperview;
- (void)didAddSubview:(PerryNSView *)subview;
- (void)viewDidMoveToWindow;

/// The NSAppearance the view draws in: its own, else its superview's or
/// its window's.
@property (readonly, strong) NSObject *effectiveAppearance;
- (void)viewDidChangeEffectiveAppearance;

- (void)setFrameSize:(CGSize)newSize;
- (CGPoint)convertPoint:(CGPoint)point fromView:(nullable PerryNSView *)view;

@property BOOL wantsLayer;
@property (nullable, strong) CALayer *layer;
- (CALayer *)makeBackingLayer;

@property BOOL needsLayout;
@property BOOL needsDisplay;
- (void)layout;
- (void)layoutSubtreeIfNeeded;

@property (readonly) CGSize intrinsicContentSize;
@property (readonly) CGSize fittingSize;
- (void)invalidateIntrinsicContentSize;

@end

NS_SWIFT_UI_ACTOR
__attribute__((objc_runtime_name("NSViewController")))
@interface PerryNSViewController : PerryNSResponder

- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_DESIGNATED_INITIALIZER;

@property (strong) PerryNSView *view;
- (void)loadView;
@property CGSize preferredContentSize;

@end

/// AppKit's NSImage, for Image(nsImage:) and ImageRenderer's nsImage: made
/// from a CGImage, and drawn as one. Swift mangles it by this name, so the
/// build gives the members that take or return it AppKit's names too.
__attribute__((objc_runtime_name("NSImage")))
@interface PerryNSImage : NSObject

- (instancetype)initWithCGImage:(CGImageRef)cgImage size:(CGSize)size;
- (nullable CGImageRef)CGImageForProposedRect:(nullable CGRect *)proposedDestRect
                                      context:(nullable id)referenceContext
                                        hints:(nullable NSDictionary<NSString *, id> *)hints CF_RETURNS_NOT_RETAINED;
@property (readonly) CGSize size;

@end

NS_HEADER_AUDIT_END(nullability, sendability)

#endif /* TARGET_OS_MACCATALYST */

#endif /* AppKitViews_h */
