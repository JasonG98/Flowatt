#include "FlowattC.h"
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <IOKit/IOMessage.h>
#include <errno.h>

static io_connect_t root_port;
static IONotificationPortRef notification_port;
static io_object_t notifier;
static FWPowerCallback callback;
void fw_allow_power_change(uint32_t port, intptr_t notification_id) {
    IOAllowPowerChange(port, notification_id);
}
static void power_event(void *context, io_service_t service, natural_t type, void *argument) {
    switch (type) {
        case kIOMessageCanSystemSleep:
            fw_allow_power_change(root_port, (intptr_t)argument);
            break;
        case kIOMessageSystemWillSleep:
            callback(context, root_port, (intptr_t)argument);
            break;
        case kIOMessageSystemHasPoweredOn:
            callback(context, 0, 0);
            break;
    }
}
int fw_observe_power(FWPowerCallback handler, void *context) {
    if (root_port) return EALREADY;
    if (!handler || !context) return EINVAL;
    root_port = IORegisterForSystemPower(context, &notification_port, power_event, &notifier);
    if (!root_port) return -1;
    callback = handler;
    CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(notification_port), kCFRunLoopCommonModes);
    return 0;
}
