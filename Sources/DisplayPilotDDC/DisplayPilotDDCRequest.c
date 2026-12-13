#include "DisplayPilotDDCInternal.h"
#include <IOKit/i2c/IOI2CInterface.h>
#include <string.h>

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
