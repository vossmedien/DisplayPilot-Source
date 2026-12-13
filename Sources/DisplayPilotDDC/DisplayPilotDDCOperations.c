#include "DisplayPilotDDCInternal.h"

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <IOKit/graphics/IOGraphicsLib.h>
#include <IOKit/i2c/IOI2CInterface.h>

int32_t DPDDCSetVCPFeature(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint8_t vcpCode,
    uint16_t value
) {
    if (vendorID == 0 || productID == 0) {
        return DPDDCStatusInvalidArgument;
    }

    io_service_t framebuffer = copyFramebufferForDisplay(vendorID, productID, serialNumber);
    if (framebuffer == IO_OBJECT_NULL) {
        int32_t avStatus = setVCPFeatureViaAVService(vendorID, productID, serialNumber, vcpCode, value);
        if (avStatus == DPDDCStatusSuccess) {
            return avStatus;
        }

        return DPDDCStatusDisplayNotFound;
    }

    IOItemCount busCount = 0;
    IOReturn countResult = IOFBGetI2CInterfaceCount(framebuffer, &busCount);
    if (countResult != kIOReturnSuccess || busCount == 0) {
        IOObjectRelease(framebuffer);
        int32_t avStatus = setVCPFeatureViaAVService(vendorID, productID, serialNumber, vcpCode, value);
        if (avStatus == DPDDCStatusSuccess) {
            return avStatus;
        }

        return DPDDCStatusNoI2CBus;
    }

    uint8_t payload[7];
    payload[0] = 0x51;
    payload[1] = 0x84;
    payload[2] = 0x03;
    payload[3] = vcpCode;
    payload[4] = (uint8_t)((value >> 8) & 0xFF);
    payload[5] = (uint8_t)(value & 0xFF);
    uint8_t checksumInput[7] = {0x6E, payload[0], payload[1], payload[2], payload[3], payload[4], payload[5]};
    payload[6] = checksumForBytes(checksumInput, 7);

    int32_t lastStatus = DPDDCStatusNoI2CBus;
    for (IOOptionBits bus = 0; bus < busCount; bus++) {
        io_service_t interface = IO_OBJECT_NULL;
        IOReturn copyResult = IOFBCopyI2CInterfaceForBus(framebuffer, bus, &interface);
        if (copyResult != kIOReturnSuccess || interface == IO_OBJECT_NULL) {
            continue;
        }

        lastStatus = sendDDCRequestOnInterface(interface, payload, sizeof(payload));
        IOObjectRelease(interface);

        if (lastStatus == DPDDCStatusSuccess) {
            break;
        }
    }

    IOObjectRelease(framebuffer);
    return lastStatus;
}

int32_t DPDDCGetVCPFeature(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint8_t vcpCode,
    uint16_t *currentValue
) {
    return DPDDCGetVCPFeatureWithMax(
        vendorID,
        productID,
        serialNumber,
        vcpCode,
        currentValue,
        NULL
    );
}

int32_t DPDDCGetVCPFeatureWithMax(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint8_t vcpCode,
    uint16_t *currentValue,
    uint16_t *maximumValue
) {
    if (vendorID == 0 || productID == 0 || currentValue == NULL) {
        return DPDDCStatusInvalidArgument;
    }

    *currentValue = 0;
    if (maximumValue != NULL) {
        *maximumValue = 0;
    }

    io_service_t framebuffer = copyFramebufferForDisplay(vendorID, productID, serialNumber);
    if (framebuffer == IO_OBJECT_NULL) {
        return getVCPFeatureViaAVService(vendorID, productID, serialNumber, vcpCode, currentValue, maximumValue);
    }

    IOItemCount busCount = 0;
    IOReturn countResult = IOFBGetI2CInterfaceCount(framebuffer, &busCount);
    if (countResult != kIOReturnSuccess || busCount == 0) {
        IOObjectRelease(framebuffer);
        return getVCPFeatureViaAVService(vendorID, productID, serialNumber, vcpCode, currentValue, maximumValue);
    }

    int32_t lastStatus = DPDDCStatusNoI2CBus;
    for (IOOptionBits bus = 0; bus < busCount; bus++) {
        io_service_t interface = IO_OBJECT_NULL;
        IOReturn copyResult = IOFBCopyI2CInterfaceForBus(framebuffer, bus, &interface);
        if (copyResult != kIOReturnSuccess || interface == IO_OBJECT_NULL) {
            continue;
        }

        lastStatus = getVCPFeatureOnInterface(interface, vcpCode, currentValue, maximumValue);
        IOObjectRelease(interface);

        if (lastStatus == DPDDCStatusSuccess) {
            break;
        }
    }

    IOObjectRelease(framebuffer);
    return lastStatus;
}

int32_t DPDDCProbeDisplay(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint32_t *busCount
) {
    if (busCount != NULL) {
        *busCount = 0;
    }

    if (vendorID == 0 || productID == 0) {
        return DPDDCStatusInvalidArgument;
    }

    io_service_t framebuffer = copyFramebufferForDisplay(vendorID, productID, serialNumber);
    if (framebuffer == IO_OBJECT_NULL) {
        IOAVServiceRef avService = copyAVServiceForDisplay(vendorID, productID, serialNumber);
        if (avService != NULL) {
            CFRelease(avService);
            if (busCount != NULL) {
                *busCount = 1;
            }
            return DPDDCStatusSuccess;
        }

        return DPDDCStatusDisplayNotFound;
    }

    IOItemCount count = 0;
    IOReturn countResult = IOFBGetI2CInterfaceCount(framebuffer, &count);
    IOObjectRelease(framebuffer);

    if (countResult != kIOReturnSuccess || count == 0) {
        IOAVServiceRef avService = copyAVServiceForDisplay(vendorID, productID, serialNumber);
        if (avService != NULL) {
            CFRelease(avService);
            if (busCount != NULL) {
                *busCount = 1;
            }
            return DPDDCStatusSuccess;
        }

        return DPDDCStatusNoI2CBus;
    }

    if (busCount != NULL) {
        *busCount = count;
    }

    return DPDDCStatusSuccess;
}

int32_t DPDDCSetInputSource(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint16_t source
) {
    return DPDDCSetVCPFeature(vendorID, productID, serialNumber, 0x60, source);
}

int32_t DPDDCGetInputSource(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint16_t *source
) {
    return DPDDCGetVCPFeature(vendorID, productID, serialNumber, 0x60, source);
}

int32_t DPDisplayGetBrightness(
    uint32_t displayID,
    float *brightness
) {
    if (displayID == 0 || brightness == NULL) {
        return DPDDCStatusInvalidArgument;
    }

    *brightness = 1.0f;

    if (CGDisplayIsBuiltin((CGDirectDisplayID)displayID)) {
        float displayServicesBrightness = 1.0f;
        int32_t displayServicesStatus = displayServicesGetBrightness(displayID, &displayServicesBrightness);
        if (displayServicesStatus == DPDDCStatusSuccess) {
            *brightness = displayServicesBrightness;
            return displayServicesStatus;
        }

        float backlightBrightness = 1.0f;
        int32_t backlightStatus = DPBacklightGetBrightness(&backlightBrightness);
        if (backlightStatus == DPDDCStatusSuccess) {
            *brightness = backlightBrightness;
            return backlightStatus;
        }

        return displayServicesStatus != DPDDCStatusDisplayNotFound ? displayServicesStatus : backlightStatus;
    }

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    io_service_t service = CGDisplayIOServicePort((CGDirectDisplayID)displayID);
#pragma clang diagnostic pop
    int shouldReleaseService = 0;
    if (service == IO_OBJECT_NULL) {
        service = copyDisplayConnectForDisplayID(displayID);
        shouldReleaseService = service != IO_OBJECT_NULL;
    }

    if (service == IO_OBJECT_NULL) {
        return DPDDCStatusDisplayNotFound;
    }

    IOReturn result = IODisplayGetFloatParameter(
        service,
        kNilOptions,
        CFSTR("brightness"),
        brightness
    );

    if (result != kIOReturnSuccess) {
        if (shouldReleaseService) {
            IOObjectRelease(service);
        }
        return DPDDCStatusRequestFailed;
    }

    if (shouldReleaseService) {
        IOObjectRelease(service);
    }

    if (*brightness < 0.0f) {
        *brightness = 0.0f;
    } else if (*brightness > 1.0f) {
        *brightness = 1.0f;
    }

    return DPDDCStatusSuccess;
}

int32_t DPDisplaySetBrightness(
    uint32_t displayID,
    float brightness
) {
    if (displayID == 0) {
        return DPDDCStatusInvalidArgument;
    }

    if (brightness < 0.0f) {
        brightness = 0.0f;
    } else if (brightness > 1.0f) {
        brightness = 1.0f;
    }

    if (CGDisplayIsBuiltin((CGDirectDisplayID)displayID)) {
        int32_t displayServicesStatus = verifiedDisplayServicesSetBrightness(displayID, brightness);
        if (displayServicesStatus == DPDDCStatusSuccess) {
            return displayServicesStatus;
        }

        int32_t backlightStatus = verifiedBuiltInBacklightSetBrightness(brightness);
        if (backlightStatus == DPDDCStatusSuccess) {
            return backlightStatus;
        }

        return displayServicesStatus != DPDDCStatusDisplayNotFound ? displayServicesStatus : backlightStatus;
    }

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    io_service_t service = CGDisplayIOServicePort((CGDirectDisplayID)displayID);
#pragma clang diagnostic pop
    int shouldReleaseService = 0;
    if (service == IO_OBJECT_NULL) {
        service = copyDisplayConnectForDisplayID(displayID);
        shouldReleaseService = service != IO_OBJECT_NULL;
    }

    if (service == IO_OBJECT_NULL) {
        return DPDDCStatusDisplayNotFound;
    }

    IOReturn result = IODisplaySetFloatParameter(
        service,
        kNilOptions,
        CFSTR("brightness"),
        brightness
    );

    if (shouldReleaseService) {
        IOObjectRelease(service);
    }

    if (result != kIOReturnSuccess) {
        return DPDDCStatusRequestFailed;
    }

    return DPDDCStatusSuccess;
}
