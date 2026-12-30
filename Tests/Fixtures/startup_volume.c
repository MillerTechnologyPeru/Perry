// Intel macOS. Link CoreServices. Look up the boot volume via its root.
#include <CoreServices/CoreServices.h>

int main(void) {
    FSRef root, returned;
    FSCatalogInfo catalog;
    HFSUniStr255 name;
    FSVolumeRefNum actual;
    if (FSFindFolder(kOnSystemDisk, kRootFolderType, 0, &root)) return 1;
    if (FSGetCatalogInfo(&root, kFSCatInfoVolume, &catalog, NULL, NULL, NULL)) return 2;
    if (FSGetVolumeInfo(catalog.volume, 0, &actual, 0, NULL, &name, &returned)) return 3;
    if (!name.length || actual != catalog.volume || FSCompareFSRefs(&root, &returned)) return 4;
    if (FSFindFolder(actual, kRootFolderType, 1, &returned) || FSCompareFSRefs(&root, &returned)) return 5;
    return 0;
}
