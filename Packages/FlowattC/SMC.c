// AppleSMC ABI and keys informed by Stats (MIT). See THIRD_PARTY_NOTICES.md.
#include "FlowattC.h"
#include <IOKit/IOKitLib.h>
#include <string.h>
#include <stddef.h>

typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } Version;
typedef struct { uint16_t version, length; uint32_t cpu, gpu, memory; } Limits;
typedef struct { uint32_t size, type; uint8_t attributes; } KeyInfo;
typedef struct {
    uint32_t key;
    Version version;
    Limits limits;
    KeyInfo info;
    uint8_t result, status, command;
    uint32_t index;
    uint8_t bytes[32];
} Message;
_Static_assert(sizeof(Message) == 80, "AppleSMC ABI size");
_Static_assert(offsetof(Message, bytes) == 48, "AppleSMC payload offset");

static uint32_t call(uint32_t connection, Message *input, Message *output) {
    size_t size = sizeof(*output);
    kern_return_t result = IOConnectCallStructMethod(connection, 2, input, sizeof(*input), output, &size);
    if (result != KERN_SUCCESS) return result;
    if (size != sizeof(*output)) return kIOReturnBadArgument;
    if (output->result == 0x84) return kIOReturnNotFound;
    return output->result == 0 ? kIOReturnSuccess : kIOReturnError;
}
uint32_t fw_smc_open(uint32_t *connection) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return kIOReturnNotFound;
    kern_return_t result = IOServiceOpen(service, mach_task_self(), 0, connection);
    IOObjectRelease(service);
    return result;
}
void fw_smc_close(uint32_t connection) { if (connection) IOServiceClose(connection); }
uint32_t fw_smc_read(uint32_t connection, uint32_t key, FWSMCValue *value) {
    Message in = {0}, out = {0};
    in.key = key; in.command = 9;
    uint32_t result = call(connection, &in, &out);
    if (result) return result;
    if (out.info.size < 1 || out.info.size > 32) return kIOReturnBadArgument;
    value->key = key; value->size = out.info.size; value->type = out.info.type;
    return fw_smc_read_payload(connection, value);
}
uint32_t fw_smc_read_payload(uint32_t connection, FWSMCValue *value) {
    if (value->size < 1 || value->size > 32) return kIOReturnBadArgument;
    Message in = {0}, out = {0};
    in.key = value->key; in.info.size = value->size; in.command = 5;
    uint32_t result = call(connection, &in, &out);
    if (!result) memcpy(value->bytes, out.bytes, 32);
    return result;
}
uint32_t fw_smc_write(uint32_t connection, const FWSMCValue *value) {
    if (value->size < 1 || value->size > 32) return kIOReturnBadArgument;
    Message in = {0}, out = {0};
    in.key = value->key; in.info.size = value->size; in.command = 6;
    memcpy(in.bytes, value->bytes, value->size);
    return call(connection, &in, &out);
}
