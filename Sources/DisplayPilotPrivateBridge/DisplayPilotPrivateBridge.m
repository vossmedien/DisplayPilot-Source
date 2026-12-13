#import "DisplayPilotPrivateBridge.h"

#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

typedef int64_t (*DPPerformOperationFunction)(void *);

static const char *DPPerformOperationSymbol =
    "__ZL54SLSPerformAsynchronousBridgedWindowManagementOperationP47SLSAsynchronousBridgedWindowManagementOperation";

static const struct mach_header_64 *DPFindSkyLightHeader(intptr_t *slide)
{
    uint32_t image_count = _dyld_image_count();
    for (uint32_t index = 0; index < image_count; ++index) {
        const char *name = _dyld_get_image_name(index);
        if (name && strstr(name, "/SkyLight.framework/")) {
            *slide = _dyld_get_image_vmaddr_slide(index);
            return (const struct mach_header_64 *)_dyld_get_image_header(index);
        }
    }
    return NULL;
}

static const struct segment_command_64 *DPFindLinkeditSegment(
    const struct mach_header_64 *header
)
{
    uintptr_t offset = sizeof(struct mach_header_64);
    for (uint32_t index = 0; index < header->ncmds; ++index) {
        const struct load_command *command =
            (const struct load_command *)((const uint8_t *)header + offset);
        if (command->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *segment =
                (const struct segment_command_64 *)command;
            if (strcmp(segment->segname, SEG_LINKEDIT) == 0) {
                return segment;
            }
        }
        offset += command->cmdsize;
    }
    return NULL;
}

static const struct symtab_command *DPFindSymbolTable(
    const struct mach_header_64 *header
)
{
    uintptr_t offset = sizeof(struct mach_header_64);
    for (uint32_t index = 0; index < header->ncmds; ++index) {
        const struct load_command *command =
            (const struct load_command *)((const uint8_t *)header + offset);
        if (command->cmd == LC_SYMTAB) {
            return (const struct symtab_command *)command;
        }
        offset += command->cmdsize;
    }
    return NULL;
}

static void *DPFindSkyLightSymbol(const char *target_symbol)
{
    static void *sky_light_handle;
    if (!sky_light_handle) {
        sky_light_handle = dlopen(
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
            RTLD_LAZY | RTLD_LOCAL
        );
    }

    intptr_t slide = 0;
    const struct mach_header_64 *header = DPFindSkyLightHeader(&slide);
    if (!header) {
        return NULL;
    }

    const struct segment_command_64 *linkedit = DPFindLinkeditSegment(header);
    const struct symtab_command *symbol_table = DPFindSymbolTable(header);
    if (!linkedit || !symbol_table) {
        return NULL;
    }

    uintptr_t linkedit_base = (uintptr_t)slide + linkedit->vmaddr - linkedit->fileoff;
    const char *strings = (const char *)(linkedit_base + symbol_table->stroff);
    const struct nlist_64 *symbols =
        (const struct nlist_64 *)(linkedit_base + symbol_table->symoff);

    for (uint32_t index = 0; index < symbol_table->nsyms; ++index) {
        const char *name = strings + symbols[index].n_un.n_strx;
        if (strcmp(name, target_symbol) == 0) {
            return (void *)((uintptr_t)slide + symbols[index].n_value);
        }
    }
    return NULL;
}

static DPPerformOperationFunction DPPerformOperation(void)
{
    static DPPerformOperationFunction function;
    static dispatch_once_t once_token;
    dispatch_once(&once_token, ^{
        function = (DPPerformOperationFunction)DPFindSkyLightSymbol(
            DPPerformOperationSymbol
        );
    });
    return function;
}

bool DPBridgedWindowSpaceMoveIsAvailable(void)
{
    return DPPerformOperation() != NULL
        && objc_getClass("SLSBridgedMoveWindowsToManagedSpaceOperation") != Nil;
}

bool DPPerformBridgedWindowSpaceMove(uint32_t window_id, uint64_t space_id)
{
    DPPerformOperationFunction perform = DPPerformOperation();
    Class operation_class =
        objc_getClass("SLSBridgedMoveWindowsToManagedSpaceOperation");
    if (!perform || operation_class == Nil) {
        return false;
    }

    CFNumberRef window_number = CFNumberCreate(
        kCFAllocatorDefault,
        kCFNumberSInt32Type,
        &window_id
    );
    const void *values[] = {window_number};
    CFArrayRef windows = CFArrayCreate(
        kCFAllocatorDefault,
        values,
        1,
        &kCFTypeArrayCallBacks
    );

    id operation = ((id (*)(id, SEL))objc_msgSend)(
        (id)operation_class,
        sel_registerName("alloc")
    );
    operation = ((id (*)(id, SEL, id, uint64_t))objc_msgSend)(
        operation,
        sel_registerName("initWithWindows:spaceID:"),
        (__bridge id)windows,
        space_id
    );

    bool success = operation != nil;
    if (operation) {
        perform((__bridge void *)operation);
    }

#if !__has_feature(objc_arc)
    [operation release];
#endif
    CFRelease(windows);
    CFRelease(window_number);
    return success;
}
