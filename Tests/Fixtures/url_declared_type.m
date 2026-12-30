// Run as an app with the declarations in url_declared_type.plist.
// Pass a regular .inktest file, a .booktest directory, then a regular
// .booktest file and a directory with the .inktest extension.
#import <Foundation/Foundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

int main(int argc, char **argv) {
    if (argc != 5) return 1;
    NSString *expected[] = {@"org.example.ink", @"org.example.book", @"public.data", @"public.folder"};
    for (int i = 0; i < 4; ++i) {
        NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[i+1]]];
        id identifier = nil, type = nil, package = nil;
        if (![url getResourceValue:&identifier forKey:NSURLTypeIdentifierKey error:0] ||
            ![identifier isEqualToString:expected[i]]) return 10 + i;
        if (![url getResourceValue:&type forKey:NSURLContentTypeKey error:0] ||
            ![[type identifier] isEqualToString:expected[i]]) return 20 + i;
        if (![url getResourceValue:&package forKey:NSURLIsPackageKey error:0] ||
            !package || [package boolValue] != (i == 1)) return 30 + i;
    }
    return 0;
}
