#include "DisplayPilotDDCFrameParser.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failureCount = 0;

static void expectStatus(const char *name, int32_t actual, int32_t expected) {
    if (actual == expected) {
        return;
    }
    fprintf(stderr, "FAIL %s: got %d, expected %d\n", name, actual, expected);
    failureCount++;
}

static uint8_t replyChecksum(const uint8_t *bytes, size_t countWithoutChecksum) {
    uint8_t checksum = 0x50;
    for (size_t index = 0; index < countWithoutChecksum; index++) {
        checksum ^= bytes[index];
    }
    return checksum;
}

static void makeGoldenReply(uint8_t *bytes, size_t capacity) {
    memset(bytes, 0, capacity);
    const uint8_t frame[] = {
        0x6E, 0x88, 0x02, 0x00, 0x10, 0x00,
        0x01, 0x2C, 0x00, 0x96, 0x00
    };
    memcpy(bytes, frame, sizeof(frame));
    bytes[10] = replyChecksum(bytes, 10);
}

static void testGoldenFrame(void) {
    uint8_t bytes[16];
    makeGoldenReply(bytes, sizeof(bytes));
    DPDDCVCPReply reply;
    expectStatus(
        "golden frame",
        DPDDCParseVCPReply(bytes, sizeof(bytes), 0x10, &reply),
        DPDDCFrameParseSuccess
    );
    if (reply.maximumValue != 300 || reply.currentValue != 150 ||
        reply.vcpCode != 0x10 || reply.typeCode != 0 || reply.frameLength != 11) {
        fprintf(stderr, "FAIL golden values\n");
        failureCount++;
    }
}

static void testStructuralFailures(void) {
    uint8_t bytes[16];
    DPDDCVCPReply reply;
    makeGoldenReply(bytes, sizeof(bytes));
    expectStatus(
        "truncated frame",
        DPDDCParseVCPReply(bytes, 10, 0x10, &reply),
        DPDDCFrameParseTruncated
    );

    makeGoldenReply(bytes, sizeof(bytes));
    bytes[0] = 0x50;
    expectStatus(
        "wrong header",
        DPDDCParseVCPReply(bytes, sizeof(bytes), 0x10, &reply),
        DPDDCFrameParseInvalidHeader
    );

    makeGoldenReply(bytes, sizeof(bytes));
    bytes[1] = 0x87;
    expectStatus(
        "wrong length",
        DPDDCParseVCPReply(bytes, sizeof(bytes), 0x10, &reply),
        DPDDCFrameParseInvalidLength
    );

    makeGoldenReply(bytes, sizeof(bytes));
    bytes[2] = 0x03;
    expectStatus(
        "wrong opcode",
        DPDDCParseVCPReply(bytes, sizeof(bytes), 0x10, &reply),
        DPDDCFrameParseInvalidOpcode
    );

    makeGoldenReply(bytes, sizeof(bytes));
    expectStatus(
        "wrong VCP code",
        DPDDCParseVCPReply(bytes, sizeof(bytes), 0x12, &reply),
        DPDDCFrameParseUnexpectedVCPCode
    );

    makeGoldenReply(bytes, sizeof(bytes));
    bytes[3] = 0x01;
    bytes[10] = replyChecksum(bytes, 10);
    expectStatus(
        "display error result",
        DPDDCParseVCPReply(bytes, sizeof(bytes), 0x10, &reply),
        DPDDCFrameParseDisplayError
    );

    makeGoldenReply(bytes, sizeof(bytes));
    bytes[10] ^= 0x01;
    expectStatus(
        "wrong checksum",
        DPDDCParseVCPReply(bytes, sizeof(bytes), 0x10, &reply),
        DPDDCFrameParseInvalidChecksum
    );
}

static uint32_t nextRandom(uint32_t *state) {
    uint32_t value = *state;
    value ^= value << 13;
    value ^= value >> 17;
    value ^= value << 5;
    *state = value;
    return value;
}

static void testRandomBytesAreRejected(void) {
    uint32_t state = 0xD15C0DEu;
    uint8_t bytes[32];
    DPDDCVCPReply reply;
    for (size_t iteration = 0; iteration < 100000; iteration++) {
        size_t count = nextRandom(&state) % (sizeof(bytes) + 1);
        for (size_t index = 0; index < count; index++) {
            bytes[index] = (uint8_t)nextRandom(&state);
        }
        int32_t status = DPDDCParseVCPReply(bytes, count, 0x10, &reply);
        if (status == DPDDCFrameParseSuccess) {
            fprintf(stderr, "FAIL random input accepted at iteration %zu\n", iteration);
            failureCount++;
            return;
        }
    }
}

int main(void) {
    DPDDCVCPReply reply;
    expectStatus(
        "null bytes",
        DPDDCParseVCPReply(NULL, 0, 0x10, &reply),
        DPDDCFrameParseInvalidArgument
    );
    expectStatus(
        "null output",
        DPDDCParseVCPReply((const uint8_t *)"x", 1, 0x10, NULL),
        DPDDCFrameParseInvalidArgument
    );
    testGoldenFrame();
    testStructuralFailures();
    testRandomBytesAreRejected();

    if (failureCount != 0) {
        fprintf(stderr, "%d DDC parser test(s) failed\n", failureCount);
        return EXIT_FAILURE;
    }
    printf("DisplayPilot DDC parser C tests passed (100000 fuzz frames).\n");
    return EXIT_SUCCESS;
}
