#import <Foundation/Foundation.h>

NSArray<NSString *> *sp_entitled_groups(void);
int64_t sp_grant_target(NSString *target, NSString **outSymlinkPath);
void sp_release_grant(int64_t handle);