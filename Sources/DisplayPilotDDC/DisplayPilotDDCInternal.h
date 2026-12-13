#ifndef DISPLAY_PILOT_DDC_INTERNAL_H
#define DISPLAY_PILOT_DDC_INTERNAL_H

#include "DisplayPilotDDC.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>

typedef CFTypeRef IOAVServiceRef;

int32_t displayServicesGetBrightness(uint32_t displayID, float *brightness);
int32_t verifiedDisplayServicesSetBrightness(uint32_t displayID, float brightness);
int32_t verifiedBuiltInBacklightSetBrightness(float brightness);
uint8_t checksumForBytes(const uint8_t *bytes, int count);
io_service_t copyDisplayConnectForDisplayID(uint32_t displayID);
io_service_t copyFramebufferForDisplay(uint32_t vendorID, uint32_t productID, uint32_t serialNumber);
int32_t sendDDCRequestOnInterface(io_service_t interface, uint8_t *payload, uint32_t payloadLength);
int32_t getVCPFeatureOnInterface(
    io_service_t interface,
    uint8_t vcpCode,
    uint16_t *currentValue,
    uint16_t *maximumValue
);
IOAVServiceRef copyAVServiceForDisplay(uint32_t vendorID, uint32_t productID, uint32_t serialNumber);
int32_t setVCPFeatureViaAVService(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint8_t vcpCode,
    uint16_t value
);
int32_t getVCPFeatureViaAVService(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint8_t vcpCode,
    uint16_t *currentValue,
    uint16_t *maximumValue
);

#endif
