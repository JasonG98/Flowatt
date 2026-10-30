#include "FlowattC.h"
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <IOKit/IOMessage.h>

static io_connect_t root_port;
static IONotificationPortRef notification_port;
static io_object_t notifier;
static FWPowerCallback callback;
static void *callback_context;
static void power_event(void *unused, io_service_t service, natural_t type, void *argument) {
    if (type == kIOMessageSystemWillSleep || type == kIOMessageSystemHasPoweredOn) {
        if (callback) callback(callback_context);
    }
    if (type == kIOMessageCanSystemSleep || type == kIOMessageSystemWillSleep)
        IOAllowPowerChange(root_port, (intptr_t)argument);
}
int fw_observe_power(FWPowerCallback handler, void *context) {
    if (root_port) return 0;
    callback = handler; callback_context = context;
    root_port = IORegisterForSystemPower(NULL, &notification_port, power_event, &notifier);
    if (!root_port) return -1;
    CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(notification_port), kCFRunLoopCommonModes);
    return 0;
}
