#import "ObjCSafe.h"

id _Nullable SafeValueForKey(id object, NSString *key) {
    @try {
        return [object valueForKey:key];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}
