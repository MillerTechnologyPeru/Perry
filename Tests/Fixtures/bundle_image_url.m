// Pass a bundle containing "Tool Icon.png", "Grid.tiff" and "Grid.png"
// in Contents/Resources. The files need not contain image data.
@interface NSString
+ (id)stringWithUTF8String:(const char *)bytes;
- (char)isEqualToString:(id)other;
- (char)hasSuffix:(id)suffix;
@end
@interface NSURL
- (char)isFileURL;
- (id)path;
@end
@interface NSBundle
+ (id)bundleWithPath:(id)path;
- (id)pathForImageResource:(id)name;
- (NSURL *)URLForImageResource:(id)name;
@end

static int matches(NSBundle *bundle, id name, id suffix) {
    NSURL *url = [bundle URLForImageResource:name];
    return [url isFileURL] && [[url path] hasSuffix:suffix]
        && [[url path] isEqualToString:[bundle pathForImageResource:name]];
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    NSBundle *bundle = [NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[1]]];
    if (!bundle) return 2;
    if (!matches(bundle, @"Tool Icon", @"/Tool Icon.png")) return 3;
    if (!matches(bundle, @"Grid", @"/Grid.tiff")) return 4;
    if (!matches(bundle, @"Grid.png", @"/Grid.png")) return 5;
    if ([bundle URLForImageResource:@"Missing"]) return 6;
    return 0;
}
