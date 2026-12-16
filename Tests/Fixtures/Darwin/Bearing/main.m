// Where an app starts: its working directory, and whether one of its files
// opens by its bundle path with the leading slash left off.

#import <Foundation/Foundation.h>

#include <unistd.h>

int main(void) {
    @autoreleasepool {
        char directory[1024] = "";
        getcwd(directory, sizeof(directory));
        printf("directory: %s\n", directory);
        NSString *path = [NSBundle.mainBundle pathForResource:@"Info" ofType:@"plist"];
        const char *slashless = path.length ? path.fileSystemRepresentation + 1 : "";
        printf("resource without a leading slash: %s\n", access(slashless, R_OK) == 0 ? "found" : "missing");
    }
    return 0;
}
