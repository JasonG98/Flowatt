#ifndef FLOWATT_C_H
#define FLOWATT_C_H
#include <stdint.h>
#include <stddef.h>

typedef struct {
    uint32_t key, type, size;
    uint8_t bytes[32];
} FWSMCValue;
uint32_t fw_smc_open(uint32_t *connection);
void fw_smc_close(uint32_t connection);
uint32_t fw_smc_read(uint32_t connection, uint32_t key, FWSMCValue *value);
uint32_t fw_smc_read_payload(uint32_t connection, FWSMCValue *value);
uint32_t fw_smc_write(uint32_t connection, const FWSMCValue *value);

typedef struct {
    char name[16];
    uint64_t received, sent;
    uint8_t is_up;
} FWNetCounter;
int fw_net_counters(FWNetCounter **counters, size_t *count);
void fw_net_free(FWNetCounter *counters);

// Parent pid via libproc, used to group helper processes under their host app.
int32_t fw_parent_pid(int32_t pid);

// Installs a process-lifetime IOKit power observer on the main run loop.
// A nonzero port carries a sleep acknowledgement. Wake has no acknowledgement.
typedef void (*FWPowerCallback)(void *context, uint32_t port, intptr_t notification_id);
int fw_observe_power(FWPowerCallback callback, void *context);
void fw_allow_power_change(uint32_t port, intptr_t notification_id);
#endif
