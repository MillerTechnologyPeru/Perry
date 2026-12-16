// Compile with the macOS SDK and run the Mach-O executable with Perry.
#include <CoreMIDI/CoreMIDI.h>
#include <assert.h>
#include <stdatomic.h>
#include <stdio.h>
#include <unistd.h>

int main(void) {
    MIDIClientRef client;
    MIDIPortRef input, output;
    MIDIEndpointRef source, destination;
    __block _Atomic int received = 0;
    int context = 42;

    assert(MIDIClientCreate(CFSTR("Perry MIDI guest"), NULL, NULL, &client) == noErr);
    assert(MIDISourceCreateWithProtocol(client, CFSTR("Guest source"), kMIDIProtocol_2_0, &source) == noErr);
    MIDIReceiveBlock receive = ^(const MIDIEventList *list, void *sourceContext) {
        assert(list->protocol == kMIDIProtocol_2_0 && list->numPackets == 1);
        assert(list->packet[0].wordCount == 2);
        assert(list->packet[0].words[0] == 0x40903c00);
        assert(list->packet[0].words[1] == 0xffff0000);
        if (sourceContext) assert(*(int *)sourceContext == 42);
        atomic_fetch_add(&received, 1);
    };
    assert(MIDIInputPortCreateWithProtocol(client, CFSTR("Guest input"), kMIDIProtocol_2_0, &input, receive) == noErr);
    assert(MIDIDestinationCreateWithProtocol(client, CFSTR("Guest destination"), kMIDIProtocol_2_0, &destination, receive) == noErr);
    assert(MIDIOutputPortCreate(client, CFSTR("Guest output"), &output) == noErr);
    assert(MIDIGetNumberOfExternalDevices() == 0 && MIDIGetExternalDevice(0) == 0);
    assert(CFEqual(kMIDIPropertyAdvanceScheduleTimeMuSec, CFSTR("advanceScheduleTimeMuSec")));
    assert(CFEqual(kMIDIPropertyConnectionUniqueID, CFSTR("connectionUniqueID")));
    assert(CFEqual(kMIDIPropertyImage, CFSTR("image")));
    assert(CFEqual(kMIDIPropertyMaxSysExSpeed, CFSTR("maxSysExSpeed")));
    assert(CFEqual(kMIDIPropertyPrivate, CFSTR("private")));
    assert(CFEqual(kMIDIPropertySingleRealtimeEntity, CFSTR("singleRealtimeEntity")));

    assert(MIDIObjectSetIntegerProperty(destination, kMIDIPropertyPrivate, 1) == noErr);
    assert(MIDIObjectSetStringProperty(destination, kMIDIPropertyName, CFSTR("Renamed")) == noErr);
    assert(MIDIObjectSetStringProperty(destination, kMIDIPropertyPrivate, CFSTR("1")) == kMIDIWrongPropertyType);
    SInt32 hidden = 0;
    assert(MIDIObjectGetIntegerProperty(destination, kMIDIPropertyPrivate, &hidden) == noErr && hidden == 1);
    CFPropertyListRef properties = NULL;
    assert(MIDIObjectGetProperties(destination, &properties, false) == noErr && properties);
    CFStringRef renamed = CFDictionaryGetValue(properties, kMIDIPropertyName);
    assert(renamed && CFEqual(renamed, CFSTR("Renamed")));
    CFRelease(properties);

    CFDataRef data = NULL;
    assert(MIDIObjectGetDataProperty(destination, kMIDIPropertyName, &data) == kMIDIWrongPropertyType && !data);
    assert(MIDIObjectGetDataProperty(destination, kMIDIPropertyConnectionUniqueID, &data) == kMIDIUnknownProperty && !data);
    SInt32 unique = 0;
    assert(MIDIObjectGetIntegerProperty(source, kMIDIPropertyUniqueID, &unique) == noErr);
    assert(MIDIObjectSetIntegerProperty(destination, kMIDIPropertyUniqueID, unique) == kMIDIIDNotUnique);
    assert(MIDIObjectSetIntegerProperty(destination, kMIDIPropertyUniqueID, 0x68314455) == noErr);
    MIDIObjectRef byID = 0;
    MIDIObjectType type = kMIDIObjectType_Other;
    assert(MIDIObjectFindByUniqueID(0x68314455, &byID, &type) == noErr);
    assert(byID == destination && type == kMIDIObjectType_Destination);

    assert(MIDIPortConnectSource(input, source, &context) == noErr);
    MIDIEventList events;
    MIDIEventPacket *packet = MIDIEventListInit(&events, kMIDIProtocol_2_0);
    UInt32 words[] = {0x40903c00, 0xffff0000};
    assert(MIDIEventListAdd(&events, sizeof events, packet, 0, 2, words));
    assert(MIDIReceivedEventList(source, &events) == noErr);
    assert(MIDISendEventList(output, destination, &events) == noErr);
    for (int i = 0; i < 200 && atomic_load(&received) != 2; i++) usleep(10000);
    assert(atomic_load(&received) == 2);
    assert(MIDIPortDisconnectSource(input, source) == noErr);
    assert(MIDIPortDispose(input) == noErr);
    assert(MIDIClientDispose(client) == noErr);
    puts("Guest CoreMIDI UMP input and destination passed");
    return 0;
}
