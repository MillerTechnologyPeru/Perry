// UIKit's SPI that its Swift module and SwiftUI use, which its public
// headers do not declare.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// The vibrancy a trait collection's colors take.
typedef NS_ENUM(NSInteger, _UIUserInterfaceVibrancy) {
    _UIUserInterfaceVibrancyNone = 0,
    _UIUserInterfaceVibrancyVibrant = 1,
};

// Whether a trait collection's content may be brighter than white.
typedef NS_ENUM(NSInteger, _UIHDRHeadroomUsage) {
    _UIHDRHeadroomUsageUnspecified = -1,
    _UIHDRHeadroomUsageDisabled = 0,
    _UIHDRHeadroomUsageEnabled = 1,
};

NS_ASSUME_NONNULL_BEGIN

// Perry's initializers for actions and menus, under their Swift
// initializers: the class methods those stand for are unavailable to Swift.
@interface UIAction (PerryInitializers)
- (instancetype)initWithPerryTitle:(NSString *)title
                              image:(nullable UIImage *)image
                         identifier:(nullable UIActionIdentifier)identifier
                            handler:(UIActionHandler)handler
    NS_SWIFT_NAME(init(_perryTitle:image:identifier:handler:));
@end

@interface UIMenu (PerryInitializers)
- (instancetype)initWithPerryTitle:(NSString *)title
                              image:(nullable UIImage *)image
                         identifier:(nullable UIMenuIdentifier)identifier
                            options:(UIMenuOptions)options
                           children:(NSArray<UIMenuElement *> *)children
    NS_SWIFT_NAME(init(_perryTitle:image:identifier:options:children:));
@end

// The same class methods again, under names Swift may use.
@interface UICommand (PerryInitializers)
+ (instancetype)commandWithTitle:(NSString *)title
                           image:(nullable UIImage *)image
                          action:(SEL)action
                    propertyList:(nullable id)propertyList
    NS_SWIFT_NAME(init(_perryTitle:image:action:propertyList:));
@end

@interface UIEditMenuConfiguration (PerryInitializers)
+ (instancetype)configurationWithIdentifier:(nullable id<NSCopying>)identifier sourcePoint:(CGPoint)sourcePoint
    NS_SWIFT_NAME(init(__perryIdentifier:sourcePoint:));
@end

NS_ASSUME_NONNULL_END
