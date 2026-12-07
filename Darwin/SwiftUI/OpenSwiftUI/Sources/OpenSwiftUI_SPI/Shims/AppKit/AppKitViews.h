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
@interface NSResponder : NSObject <NSCoding>

- (instancetype)init NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_DESIGNATED_INITIALIZER;

- (void)mouseDown:(id)event;
- (void)mouseDragged:(id)event;
- (void)mouseUp:(id)event;

@end

NS_SWIFT_UI_ACTOR
@interface NSView : NSResponder

- (instancetype)initWithFrame:(CGRect)frameRect NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_DESIGNATED_INITIALIZER;

@property CGRect frame;
@property CGRect bounds;
@property (readonly, getter=isFlipped) BOOL flipped;
@property (getter=isHidden) BOOL hidden;

@property (nullable, readonly, unsafe_unretained) NSView *superview;
@property (copy) NSArray<__kindof NSView *> *subviews;
/// The view's NSWindow.
@property (nullable, readonly, weak) NSObject *window;
- (void)addSubview:(NSView *)view;
- (void)removeFromSuperview;
- (void)didAddSubview:(NSView *)subview;
- (void)viewDidMoveToWindow;

- (void)setFrameSize:(CGSize)newSize;
- (CGPoint)convertPoint:(CGPoint)point fromView:(nullable NSView *)view;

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
@interface NSViewController : NSResponder

- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_DESIGNATED_INITIALIZER;

@property (strong) NSView *view;
- (void)loadView;
@property CGSize preferredContentSize;

@end

NS_HEADER_AUDIT_END(nullability, sendability)

#endif /* TARGET_OS_MACCATALYST */

#endif /* AppKitViews_h */
