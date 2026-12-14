#include "DisplayPilotDDC.h"
#include "DisplayPilotDDCInternal.h"
#include "DisplayPilotBacklight.h"
#include "DisplayPilotDDCFrameParser.h"

#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/graphics/IOGraphicsLib.h>
#include <IOKit/graphics/IOGraphicsTypes.h>
#include <IOKit/i2c/IOI2CInterface.h>
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <string.h>
#include <unistd.h>

typedef int (*DisplayServicesGetBrightnessFn)(CGDirectDisplayID displayID, float *brightness);
typedef int (*DisplayServicesSetBrightnessFn)(CGDirectDisplayID displayID, float brightness);
typedef CFDictionaryRef (*CoreDisplayCreateInfoDictionaryFn)(CGDirectDisplayID displayID);
typedef IOAVServiceRef (*IOAVServiceCreateWithServiceFn)(CFAllocatorRef allocator, io_service_t service);
typedef IOReturn (*IOAVServiceWriteI2CFn)(
    IOAVServiceRef service,
    uint32_t chipAddress,
    uint32_t dataAddress,
    void *inputBuffer,
    uint32_t inputBufferSize
);
typedef IOReturn (*IOAVServiceReadI2CFn)(
    IOAVServiceRef service,
    uint32_t chipAddress,
    uint32_t dataAddress,
    void *outputBuffer,
    uint32_t outputBufferSize
);

static pthread_once_t privateSymbolsOnce = PTHREAD_ONCE_INIT;
static DisplayServicesGetBrightnessFn displayServicesGetBrightnessSymbol = NULL;
static DisplayServicesSetBrightnessFn displayServicesSetBrightnessSymbol = NULL;
static CoreDisplayCreateInfoDictionaryFn coreDisplayCreateInfoDictionarySymbol = NULL;
static IOAVServiceCreateWithServiceFn ioAVServiceCreateWithServiceSymbol = NULL;
static IOAVServiceWriteI2CFn ioAVServiceWriteI2CSymbol = NULL;
static IOAVServiceReadI2CFn ioAVServiceReadI2CSymbol = NULL;

static void loadPrivateDisplaySymbols(void) {
    void *displayServices = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
        RTLD_LAZY | RTLD_LOCAL
    );
    if (displayServices != NULL) {
        displayServicesGetBrightnessSymbol = (DisplayServicesGetBrightnessFn)dlsym(
            displayServices,
            "DisplayServicesGetBrightness"
        );
        displayServicesSetBrightnessSymbol = (DisplayServicesSetBrightnessFn)dlsym(
            displayServices,
            "DisplayServicesSetBrightness"
        );
    }

    void *coreDisplay = dlopen(
        "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay",
        RTLD_LAZY | RTLD_LOCAL
    );
    if (coreDisplay != NULL) {
        coreDisplayCreateInfoDictionarySymbol = (CoreDisplayCreateInfoDictionaryFn)dlsym(
            coreDisplay,
            "CoreDisplay_DisplayCreateInfoDictionary"
        );
    }

    void *ioKit = dlopen(
        "/System/Library/Frameworks/IOKit.framework/IOKit",
        RTLD_LAZY | RTLD_LOCAL
    );
    if (ioKit != NULL) {
        ioAVServiceCreateWithServiceSymbol = (IOAVServiceCreateWithServiceFn)dlsym(
            ioKit,
            "IOAVServiceCreateWithService"
        );
        ioAVServiceWriteI2CSymbol = (IOAVServiceWriteI2CFn)dlsym(ioKit, "IOAVServiceWriteI2C");
        ioAVServiceReadI2CSymbol = (IOAVServiceReadI2CFn)dlsym(ioKit, "IOAVServiceReadI2C");
    }
}
static void ensurePrivateDisplaySymbolsLoaded(void) {
    pthread_once(&privateSymbolsOnce, loadPrivateDisplaySymbols);
}

int32_t displayServicesGetBrightness(uint32_t displayID, float *brightness) {
    ensurePrivateDisplaySymbolsLoaded();
    DisplayServicesGetBrightnessFn getBrightness = displayServicesGetBrightnessSymbol;
    if (getBrightness == NULL) {
        return DPDDCStatusDisplayNotFound;
    }

    int result = getBrightness((CGDirectDisplayID)displayID, brightness);
    return result == 0 ? DPDDCStatusSuccess : DPDDCStatusRequestFailed;
}

static int32_t displayServicesSetBrightness(uint32_t displayID, float brightness) {
    ensurePrivateDisplaySymbolsLoaded();
    DisplayServicesSetBrightnessFn setBrightness = displayServicesSetBrightnessSymbol;
    if (setBrightness == NULL) {
        return DPDDCStatusDisplayNotFound;
    }

    int result = setBrightness((CGDirectDisplayID)displayID, brightness);
    return result == 0 ? DPDDCStatusSuccess : DPDDCStatusRequestFailed;
}

static int brightnessApproximatelyMatches(float actualBrightness, float expectedBrightness) {
    return fabsf(actualBrightness - expectedBrightness) <= 0.025f;
}

int32_t verifiedDisplayServicesSetBrightness(uint32_t displayID, float brightness) {
    int32_t status = displayServicesSetBrightness(displayID, brightness);
    if (status != DPDDCStatusSuccess) {
        return status;
    }

    usleep(80000);

    float currentBrightness = 1.0f;
    int32_t displayServicesStatus = displayServicesGetBrightness(displayID, &currentBrightness);
    if (displayServicesStatus == DPDDCStatusSuccess) {
        return brightnessApproximatelyMatches(currentBrightness, brightness)
            ? DPDDCStatusSuccess
            : DPDDCStatusRequestFailed;
    }

    return DPDDCStatusSuccess;
}

int32_t verifiedBuiltInBacklightSetBrightness(float brightness) {
    int32_t status = DPBacklightSetBrightness(brightness);
    if (status != DPDDCStatusSuccess) {
        return status;
    }

    usleep(20000);

    float currentBrightness = 1.0f;
    status = DPBacklightGetBrightness(&currentBrightness);
    if (status != DPDDCStatusSuccess) {
        return status;
    }

    return brightnessApproximatelyMatches(currentBrightness, brightness)
        ? DPDDCStatusSuccess
        : DPDDCStatusRequestFailed;
}

uint8_t checksumForBytes(const uint8_t *bytes, int count) {
    uint8_t checksum = 0;
    for (int index = 0; index < count; index++) {
        checksum ^= bytes[index];
    }
    return checksum;
}

static uint32_t dictionaryUInt32(CFDictionaryRef dictionary, const char *key) {
    CFStringRef keyString = CFStringCreateWithCString(kCFAllocatorDefault, key, kCFStringEncodingUTF8);
    if (keyString == NULL) {
        return 0;
    }

    CFTypeRef value = CFDictionaryGetValue(dictionary, keyString);
    CFRelease(keyString);

    if (value == NULL || CFGetTypeID(value) != CFNumberGetTypeID()) {
        return 0;
    }

    uint32_t result = 0;
    CFNumberGetValue((CFNumberRef)value, kCFNumberSInt32Type, &result);
    return result;
}

static CFStringRef dictionaryStringCopy(CFDictionaryRef dictionary, CFStringRef key) {
    if (dictionary == NULL || key == NULL) {
        return NULL;
    }

    CFTypeRef value = CFDictionaryGetValue(dictionary, key);
    if (value == NULL || CFGetTypeID(value) != CFStringGetTypeID()) {
        return NULL;
    }

    return CFRetain(value);
}

static int displayMatches(io_service_t displayService, uint32_t vendorID, uint32_t productID, uint32_t serialNumber) {
    CFDictionaryRef info = IODisplayCreateInfoDictionary(displayService, kIODisplayMatchingInfo);
    if (info == NULL) {
        return 0;
    }

    uint32_t candidateVendorID = dictionaryUInt32(info, kDisplayVendorID);
    uint32_t candidateProductID = dictionaryUInt32(info, kDisplayProductID);
    uint32_t candidateSerialNumber = dictionaryUInt32(info, kDisplaySerialNumber);
    CFRelease(info);

    return candidateVendorID == vendorID &&
        candidateProductID == productID &&
        candidateSerialNumber == serialNumber;
}

io_service_t copyDisplayConnectForDisplayID(uint32_t displayID) {
    uint32_t vendorID = CGDisplayVendorNumber((CGDirectDisplayID)displayID);
    uint32_t productID = CGDisplayModelNumber((CGDirectDisplayID)displayID);
    uint32_t serialNumber = CGDisplaySerialNumber((CGDirectDisplayID)displayID);
    if (vendorID == 0 && productID == 0) {
        return IO_OBJECT_NULL;
    }

    CFMutableDictionaryRef matching = IOServiceMatching("IODisplayConnect");
    if (matching == NULL) {
        return IO_OBJECT_NULL;
    }

    io_iterator_t iterator = IO_OBJECT_NULL;
    kern_return_t result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator);
    if (result != KERN_SUCCESS) {
        return IO_OBJECT_NULL;
    }

    io_service_t displayService = IO_OBJECT_NULL;
    while ((displayService = IOIteratorNext(iterator)) != IO_OBJECT_NULL) {
        if (displayMatches(displayService, vendorID, productID, serialNumber)) {
            IOObjectRelease(iterator);
            return displayService;
        }

        IOObjectRelease(displayService);
    }

    IOObjectRelease(iterator);
    return IO_OBJECT_NULL;
}

io_service_t copyFramebufferForDisplay(uint32_t vendorID, uint32_t productID, uint32_t serialNumber) {
    CFMutableDictionaryRef framebufferMatching = IOServiceMatching("IOFramebuffer");
    if (framebufferMatching != NULL) {
        io_iterator_t framebufferIterator = IO_OBJECT_NULL;
        kern_return_t framebufferResult = IOServiceGetMatchingServices(kIOMainPortDefault, framebufferMatching, &framebufferIterator);
        if (framebufferResult == KERN_SUCCESS) {
            io_service_t framebuffer = IO_OBJECT_NULL;
            while ((framebuffer = IOIteratorNext(framebufferIterator)) != IO_OBJECT_NULL) {
                if (displayMatches(framebuffer, vendorID, productID, serialNumber)) {
                    IOObjectRelease(framebufferIterator);
                    return framebuffer;
                }

                IOObjectRelease(framebuffer);
            }

            IOObjectRelease(framebufferIterator);
        }
    }

    CFMutableDictionaryRef matching = IOServiceMatching("IODisplayConnect");
    if (matching == NULL) {
        return IO_OBJECT_NULL;
    }

    io_iterator_t iterator = IO_OBJECT_NULL;
    kern_return_t result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator);
    if (result != KERN_SUCCESS) {
        return IO_OBJECT_NULL;
    }

    io_service_t framebuffer = IO_OBJECT_NULL;
    io_service_t displayService = IO_OBJECT_NULL;

    while ((displayService = IOIteratorNext(iterator)) != IO_OBJECT_NULL) {
        if (displayMatches(displayService, vendorID, productID, serialNumber)) {
            io_registry_entry_t parent = IO_OBJECT_NULL;
            result = IORegistryEntryGetParentEntry(displayService, kIOServicePlane, &parent);
            if (result == KERN_SUCCESS && parent != IO_OBJECT_NULL) {
                framebuffer = parent;
                IOObjectRelease(displayService);
                break;
            }
        }

        IOObjectRelease(displayService);
    }

    IOObjectRelease(iterator);
    return framebuffer;
}

int32_t sendDDCRequestOnInterface(io_service_t interface, uint8_t *payload, uint32_t payloadLength) {
    IOI2CConnectRef connect = NULL;
    IOReturn openResult = IOI2CInterfaceOpen(interface, kNilOptions, &connect);
    if (openResult != kIOReturnSuccess || connect == NULL) {
        return DPDDCStatusInterfaceOpenFailed;
    }

    IOI2CRequest request;
    memset(&request, 0, sizeof(request));
    request.sendTransactionType = kIOI2CSimpleTransactionType;
    request.replyTransactionType = kIOI2CNoTransactionType;
    request.sendAddress = 0x6E;
    request.replyAddress = 0x6F;
    request.sendBuffer = (vm_address_t)payload;
    request.sendBytes = payloadLength;

    IOReturn sendResult = IOI2CSendRequest(connect, kNilOptions, &request);
    IOI2CInterfaceClose(connect, kNilOptions);

    if (sendResult != kIOReturnSuccess) {
        return DPDDCStatusSendFailed;
    }

    if (request.result != kIOReturnSuccess) {
        return DPDDCStatusRequestFailed;
    }

    return DPDDCStatusSuccess;
}

static int32_t copyVCPReplyValues(
    const uint8_t *reply,
    uint32_t replyLength,
    uint8_t vcpCode,
    uint16_t *currentValue,
    uint16_t *maximumValue
) {
    DPDDCVCPReply parsedReply;
    int32_t parseStatus = DPDDCParseVCPReply(
        reply,
        (size_t)replyLength,
        vcpCode,
        &parsedReply
    );
    if (parseStatus == DPDDCFrameParseDisplayError) {
        return DPDDCStatusUnsupportedVCP;
    }
    if (parseStatus == DPDDCFrameParseInvalidChecksum) {
        return DPDDCStatusChecksumFailed;
    }
    if (parseStatus != DPDDCFrameParseSuccess) {
        return DPDDCStatusMalformedReply;
    }

    *currentValue = parsedReply.currentValue;
    if (maximumValue != NULL) {
        *maximumValue = parsedReply.maximumValue;
    }
    return DPDDCStatusSuccess;
}

int32_t getVCPFeatureOnInterface(
    io_service_t interface,
    uint8_t vcpCode,
    uint16_t *currentValue,
    uint16_t *maximumValue
) {
    IOI2CConnectRef connect = NULL;
    IOReturn openResult = IOI2CInterfaceOpen(interface, kNilOptions, &connect);
    if (openResult != kIOReturnSuccess || connect == NULL) {
        return DPDDCStatusInterfaceOpenFailed;
    }

    uint8_t payload[5];
    payload[0] = 0x51;
    payload[1] = 0x82;
    payload[2] = 0x01;
    payload[3] = vcpCode;
    uint8_t checksumInput[5] = {0x6E, payload[0], payload[1], payload[2], payload[3]};
    payload[4] = checksumForBytes(checksumInput, 5);

    uint8_t reply[16];
    memset(reply, 0, sizeof(reply));

    IOI2CRequest request;
    memset(&request, 0, sizeof(request));
    request.sendTransactionType = kIOI2CSimpleTransactionType;
    request.replyTransactionType = kIOI2CSimpleTransactionType;
    request.sendAddress = 0x6E;
    request.replyAddress = 0x6F;
    request.sendBuffer = (vm_address_t)payload;
    request.sendBytes = sizeof(payload);
    request.replyBuffer = (vm_address_t)reply;
    request.replyBytes = sizeof(reply);

    IOReturn sendResult = IOI2CSendRequest(connect, kNilOptions, &request);
    IOI2CInterfaceClose(connect, kNilOptions);

    if (sendResult != kIOReturnSuccess) {
        return DPDDCStatusSendFailed;
    }

    if (request.result != kIOReturnSuccess) {
        return DPDDCStatusRequestFailed;
    }

    return copyVCPReplyValues(reply, sizeof(reply), vcpCode, currentValue, maximumValue);
}

static io_service_t copyDCPAVServiceProxyForLocation(CFStringRef displayLocation) {
    if (displayLocation == NULL) {
        return IO_OBJECT_NULL;
    }

    char targetPath[4096];
    if (!CFStringGetCString(displayLocation, targetPath, sizeof(targetPath), kCFStringEncodingUTF8)) {
        return IO_OBJECT_NULL;
    }

    const char *atSign = strrchr(targetPath, '@');
    const char *portStart = NULL;
    if (atSign != NULL) {
        const char *cursor = atSign;
        while (cursor > targetPath && *(cursor - 1) != '/') {
            cursor--;
        }
        portStart = cursor;
    }

    if (atSign == NULL || atSign == portStart) {
        return IO_OBJECT_NULL;
    }

    char portName[64];
    size_t portNameLength = (size_t)(atSign - portStart);
    if (portNameLength >= sizeof(portName)) {
        return IO_OBJECT_NULL;
    }
    memcpy(portName, portStart, portNameLength);
    portName[portNameLength] = '\0';

    char serviceMarker[128];
    snprintf(serviceMarker, sizeof(serviceMarker), "/%s:dcpav-service-epic:", portName);

    CFMutableDictionaryRef matching = IOServiceMatching("DCPAVServiceProxy");
    if (matching == NULL) {
        return IO_OBJECT_NULL;
    }

    io_iterator_t iterator = IO_OBJECT_NULL;
    kern_return_t iteratorResult = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator);
    if (iteratorResult != KERN_SUCCESS || iterator == IO_OBJECT_NULL) {
        return IO_OBJECT_NULL;
    }

    io_service_t result = IO_OBJECT_NULL;
    io_service_t service = IO_OBJECT_NULL;

    while ((service = IOIteratorNext(iterator)) != IO_OBJECT_NULL) {
        io_string_t servicePath;
        kern_return_t pathResult = IORegistryEntryGetPath(service, kIOServicePlane, servicePath);
        if (pathResult != KERN_SUCCESS) {
            IOObjectRelease(service);
            continue;
        }

        if (strstr(servicePath, serviceMarker) != NULL) {
            result = service;
            break;
        }

        IOObjectRelease(service);
    }

    IOObjectRelease(iterator);
    return result;
}

IOAVServiceRef copyAVServiceForDisplay(uint32_t vendorID, uint32_t productID, uint32_t serialNumber) {
    CGDisplayCount displayCount = 0;
    if (CGGetOnlineDisplayList(0, NULL, &displayCount) != kCGErrorSuccess || displayCount == 0) {
        return NULL;
    }

    CGDirectDisplayID displayIDs[32];
    if (displayCount > 32) {
        displayCount = 32;
    }

    if (CGGetOnlineDisplayList(displayCount, displayIDs, &displayCount) != kCGErrorSuccess) {
        return NULL;
    }

    for (CGDisplayCount index = 0; index < displayCount; index++) {
        CGDirectDisplayID displayID = displayIDs[index];
        if (CGDisplayVendorNumber(displayID) != vendorID ||
            CGDisplayModelNumber(displayID) != productID ||
            CGDisplaySerialNumber(displayID) != serialNumber) {
            continue;
        }

        ensurePrivateDisplaySymbolsLoaded();
        if (coreDisplayCreateInfoDictionarySymbol == NULL) {
            return NULL;
        }
        CFDictionaryRef displayInfo = coreDisplayCreateInfoDictionarySymbol(displayID);
        if (displayInfo == NULL) {
            continue;
        }

        CFStringRef displayLocation = dictionaryStringCopy(displayInfo, CFSTR("IODisplayLocation"));
        CFRelease(displayInfo);

        if (displayLocation == NULL) {
            continue;
        }

        io_service_t service = copyDCPAVServiceProxyForLocation(displayLocation);
        CFRelease(displayLocation);

        if (service == IO_OBJECT_NULL) {
            continue;
        }

        ensurePrivateDisplaySymbolsLoaded();
        if (ioAVServiceCreateWithServiceSymbol == NULL) {
            IOObjectRelease(service);
            return NULL;
        }
        IOAVServiceRef avService = ioAVServiceCreateWithServiceSymbol(kCFAllocatorDefault, service);
        IOObjectRelease(service);

        if (avService != NULL) {
            return avService;
        }
    }

    return NULL;
}

static int32_t sendDDCRequestOnAVService(
    IOAVServiceRef avService,
    uint8_t vcpCode,
    uint16_t value
) {
    if (avService == NULL) {
        return DPDDCStatusAVServiceNotFound;
    }

    uint8_t payload[6] = {0};
    payload[0] = 0x84;
    payload[1] = 0x03;
    payload[2] = vcpCode;
    payload[3] = (uint8_t)((value >> 8) & 0xFF);
    payload[4] = (uint8_t)(value & 0xFF);
    payload[5] = 0x6E ^ 0x51 ^ payload[0] ^ payload[1] ^ payload[2] ^ payload[3] ^ payload[4];

    ensurePrivateDisplaySymbolsLoaded();
    if (ioAVServiceWriteI2CSymbol == NULL) {
        return DPDDCStatusAVServiceNotFound;
    }

    IOReturn lastResult = kIOReturnError;
    for (int attempt = 0; attempt < 3; attempt++) {
        usleep(50000);
        lastResult = ioAVServiceWriteI2CSymbol(avService, 0x37, 0x51, payload, sizeof(payload));
        if (lastResult == kIOReturnSuccess) {
            return DPDDCStatusSuccess;
        }
    }

    return DPDDCStatusAVServiceSendFailed;
}

int32_t setVCPFeatureViaAVService(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint8_t vcpCode,
    uint16_t value
) {
    IOAVServiceRef avService = copyAVServiceForDisplay(vendorID, productID, serialNumber);
    if (avService == NULL) {
        return DPDDCStatusAVServiceNotFound;
    }

    int32_t status = sendDDCRequestOnAVService(avService, vcpCode, value);
    CFRelease(avService);
    return status;
}

int32_t getVCPFeatureViaAVService(
    uint32_t vendorID,
    uint32_t productID,
    uint32_t serialNumber,
    uint8_t vcpCode,
    uint16_t *currentValue,
    uint16_t *maximumValue
) {
    IOAVServiceRef avService = copyAVServiceForDisplay(vendorID, productID, serialNumber);
    if (avService == NULL) {
        return DPDDCStatusAVServiceNotFound;
    }

    uint8_t payload[4] = {0};
    payload[0] = 0x82;
    payload[1] = 0x01;
    payload[2] = vcpCode;
    payload[3] = 0x6E ^ payload[0] ^ payload[1] ^ payload[2];

    uint8_t reply[16];
    memset(reply, 0, sizeof(reply));

    ensurePrivateDisplaySymbolsLoaded();
    if (ioAVServiceWriteI2CSymbol == NULL || ioAVServiceReadI2CSymbol == NULL) {
        CFRelease(avService);
        return DPDDCStatusAVServiceNotFound;
    }

    IOReturn writeResult = ioAVServiceWriteI2CSymbol(avService, 0x37, 0x51, payload, sizeof(payload));
    if (writeResult != kIOReturnSuccess) {
        CFRelease(avService);
        return DPDDCStatusAVServiceSendFailed;
    }

    usleep(50000);
    IOReturn readResult = ioAVServiceReadI2CSymbol(avService, 0x37, 0x51, reply, sizeof(reply));
    CFRelease(avService);

    if (readResult != kIOReturnSuccess) {
        return DPDDCStatusAVServiceSendFailed;
    }

    return copyVCPReplyValues(reply, sizeof(reply), vcpCode, currentValue, maximumValue);
}
