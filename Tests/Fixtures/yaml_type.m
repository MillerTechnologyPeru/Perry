// Build for macOS 11 or later with Foundation and UniformTypeIdentifiers.
#import <Foundation/Foundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

int main(void) {
    @autoreleasepool {
        if (![UTTypeYAML.preferredFilenameExtension isEqualToString:@"yml"]) return 1;
        if (![[UTType typeWithFilenameExtension:@"yml"] isEqual:UTTypeYAML]) return 2;
        if (![[UTType typeWithFilenameExtension:@"yaml"] isEqual:UTTypeYAML]) return 3;
        if (![[UTType typeWithMIMEType:@"application/x-yaml"] isEqual:UTTypeYAML]) return 4;
    }
    return 0;
}
