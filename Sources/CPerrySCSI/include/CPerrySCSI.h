#ifndef CPERRYSCSI_H
#define CPERRYSCSI_H

// The SCSITaskDevice plug-in of an iPod used as a disk, which libPerryIOKit
// hands out.

/// The plug-in interface (an IOCFPlugInInterface **) of the iPod whose USB
/// serial number is `serial`, with the drive's SCSI revision. It lives as
/// long as the program. NULL if there are too many.
void *perry_scsi_plugin(const char *serial, const char *revision);

#endif
