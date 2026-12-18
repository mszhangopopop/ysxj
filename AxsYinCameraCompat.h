#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#ifdef __cplusplus
extern "C" {
#endif

Class AxsYinCameraCompatFallbackClientClass(void);

void AxsYinCameraCompatSetDaemonGateActive(BOOL active);
BOOL AxsYinCameraCompatDaemonGateActive(void);

BOOL AxsYinCameraCompatShouldAllow(BOOL enabled, BOOL isSpringBoard);

BOOL AxsYinCameraCompatStatePrewriteEnabled(void);

void AxsYinCameraCompatPrewriteState(void);

void AxsYinCameraCompatClearPrewrittenState(void);

void AxsYinCameraCompatInstallClientProbe(void);

#ifdef __cplusplus
}
#endif
