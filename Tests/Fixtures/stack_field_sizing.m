#import <AppKit/AppKit.h>

static void constrainWidth(NSView *view, NSLayoutRelation relation, CGFloat width) {
    [view addConstraint:[NSLayoutConstraint constraintWithItem:view
        attribute:NSLayoutAttributeWidth relatedBy:relation toItem:nil
        attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:width]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 321, 20)];
    [field setEditable:YES];
    [field setBezeled:NO];
    [field setBordered:YES];
    [field setStringValue:@""];
    NSSize size = [field intrinsicContentSize];
    if (size.width != -1 || size.height <= 2) return 1;
    [field setStringValue:@"Example"];
    if ([field intrinsicContentSize].width != -1) return 2;
    [field setEditable:NO];
    if ([field intrinsicContentSize].width <= 4) return 3;
    [field setEditable:YES];

    NSStackView *row = [[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 422, 22)];
    [row setSpacing:8];
    [row setDistribution:NSStackViewDistributionFill];
    NSView *label = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 104, 20)];
    constrainWidth(label, NSLayoutRelationEqual, 104);
    [row addArrangedSubview:label];
    [row addArrangedSubview:field];
    [row layout];
    if ([label frame].size.width != 104 || [field frame].origin.x != 112 ||
        [field frame].size.width != 310) return 4;

    constrainWidth(field, NSLayoutRelationGreaterThanOrEqual, 305);
    [row setFrame:NSMakeRect(0, 0, 410, 22)];
    [row layout];
    if ([field frame].size.width != 305) return 5;
    return 0;
}
