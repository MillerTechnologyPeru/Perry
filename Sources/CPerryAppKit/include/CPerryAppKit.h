// AppKit's variadic functions are in variadic.S, which branches to Swift
// and which a Mac app reaches by name. Its variadic methods' entry points
// are declared here, for Swift to add to their classes.

// - (instancetype)initWithColorsAndLocations:(NSColor *)firstColor, ... of NSGradient
void perry_imp_gradient_init_with_colors_and_locations(void);
