// BackgroundAssets: its classes and protocols, error domains and codes, and
// the status bits, which need nothing of the app (its manager and downloads
// need a team ID and app groups).
#import <Foundation/Foundation.h>
#import <BackgroundAssets/BackgroundAssets.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        printf("%s %s\n", BAErrorDomain.UTF8String, BAManagedErrorDomain.UTF8String);
        for (NSString *name in @[@"BAAssetPack", @"BAAssetPackManager", @"BAAssetPackManifest", @"BADownload", @"BAURLDownload",
                                 @"BADownloadManager", @"BADownloaderExtension", @"BAAppExtensionInfo"])
            printf("%s %d\n", name.UTF8String, NSClassFromString(name) != nil);
        printf("protocols %d %d %d\n", NSProtocolFromString(@"BADownloadManagerDelegate") != nil,
               NSProtocolFromString(@"BAManagedAssetPackDownloadDelegate") != nil, NSProtocolFromString(@"BADownloaderExtension") != nil);
        printf("status %d %d %d %d %d %d %d\n", (int)BAAssetPackStatusDownloadAvailable, (int)BAAssetPackStatusUpdateAvailable,
               (int)BAAssetPackStatusUpToDate, (int)BAAssetPackStatusOutOfDate, (int)BAAssetPackStatusObsolete,
               (int)BAAssetPackStatusDownloading, (int)BAAssetPackStatusDownloaded);
        printf("codes %d %d %d %d %d\n", (int)BAErrorCodeDownloadInvalid, (int)BAErrorCodeDownloadAlreadyScheduled,
               (int)BAManagedErrorCodeAssetPackNotFound, (int)BAManagedErrorCodeFileNotFound,
               // BAManagedErrorCodeLocalAvailabilityFailure, the third code: the macOS 26.5 SDK, which CI builds with, lacks its name.
               2);
        printf("content requests %d %d\n", (int)BAContentRequestInstall, (int)BAContentRequestUpdate);
    }
    return 0;
}
