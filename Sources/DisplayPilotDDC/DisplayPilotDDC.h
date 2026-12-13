#ifndef DISPLAY_PILOT_DDC_H
#define DISPLAY_PILOT_DDC_H

#include <stdint.h>
#include "DisplayPilotBacklight.h"

#ifdef __cplusplus
extern "C" {
#endif

enum {
    DPDDCStatusSuccess = 0,
    DPDDCStatusDisplayNotFound = -1001,
    DPDDCStatusFramebufferNotFound = -1002,
    DPDDCStatusNoI2CBus = -1003,
    DPDDCStatusInterfaceOpenFailed = -1004,
    DPDDCStatusSendFailed = -1005,
    DPDDCStatusRequestFailed = -1006,
    DPDDCStatusInvalidArgument = -1007,
    DPDDCStatusAVServiceNotFound = -1008,
    DPDDCStatusAVServiceSendFailed = -1009,
    DPDDCStatusMalformedReply = -1010,
    DPDDCStatusUnsupportedVCP = -1011,
    DPDDCStatusChecksumFailed = -1012,
    DPDDCStatusWorkerTimedOut = -1013,
    DPDDCStatusBusQuarantined = -1014,
    DPDDCStatusWorkerSuspended = -1015,
    DPDDCStatusWorkerUnavailable = -1016,
    DPDDCStatusOperationSuperseded = -1017
};

int32_t DPDDCSetVCPFeature(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint8_t vcpCode,
    uint16_t value
);

int32_t DPDDCGetVCPFeature(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint8_t vcpCode,
    uint16_t *currentValue
);

int32_t DPDDCGetVCPFeatureWithMax(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint8_t vcpCode,
    uint16_t *currentValue,
    uint16_t *maximumValue
);

int32_t DPDDCProbeDisplay(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint32_t *busCount
);

int32_t DPDDCSetInputSource(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint16_t source
);

int32_t DPDDCGetInputSource(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint16_t *source
);

int32_t DPDisplayGetBrightness(
    uint32_t displayID,
    float *brightness
);

int32_t DPDisplaySetBrightness(
    uint32_t displayID,
    float brightness
);

#ifdef __cplusplus
}
#endif

#endif
