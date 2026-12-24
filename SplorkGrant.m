#import "SplorkGrant.h"
#import <dlfcn.h>
#import <xpc/xpc.h>
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>

typedef void *(*fn_create)(void);
typedef void (*fn_set_u64)(void *, uint64_t);
typedef void (*fn_set_obj)(void *, xpc_object_t);
typedef void *(*fn_get_one)(void *);
typedef char *(*fn_copy_str)(void *);
typedef void (*fn_free)(void *);
typedef int64_t (*fn_consume)(const char *);
typedef int64_t (*fn_release)(int64_t);

static fn_create p_create;
static fn_set_u64 p_set_class;
static fn_set_obj p_set_group_ids;
static fn_set_u64 p_set_flags;
static fn_set_u64 p_set_part;
static fn_get_one p_get_one;
static fn_copy_str p_copy_token;
static fn_free p_query_free;
static fn_consume p_consume;
static fn_release p_release;
static xpc_object_t (*p_xpc_string_create)(const char *);
static void (*p_xpc_release)(xpc_object_t);

static dispatch_once_t g_load_once;
static void load_mcm(void) {
    dispatch_once(&g_load_once, ^{
        void *h = dlopen("/usr/lib/system/libsystem_containermanager.dylib", RTLD_NOW | RTLD_LOCAL);
        if (!h) return;
        p_create = (fn_create)dlsym(h, "container_query_create");
        p_set_class = (fn_set_u64)dlsym(h, "container_query_set_class");
        p_set_group_ids = (fn_set_obj)dlsym(h, "container_query_set_group_identifiers");
        p_set_flags = (fn_set_u64)dlsym(h, "container_query_operation_set_flags");
        if (!p_set_flags) p_set_flags = (fn_set_u64)dlsym(h, "container_query_set_flags");
        p_set_part = (fn_set_u64)dlsym(h, "container_query_operation_set_part");
        if (!p_set_part) p_set_part = (fn_set_u64)dlsym(h, "container_query_set_part");
        p_get_one = (fn_get_one)dlsym(h, "container_query_get_single_result");
        p_copy_token = (fn_copy_str)dlsym(h, "container_copy_sandbox_token");
        p_query_free = (fn_free)dlsym(h, "container_query_free");
        p_consume = (fn_consume)dlsym(RTLD_DEFAULT, "sandbox_extension_consume");
        p_release = (fn_release)dlsym(RTLD_DEFAULT, "sandbox_extension_release");
        p_xpc_string_create = (xpc_object_t (*)(const char *))dlsym(RTLD_DEFAULT, "xpc_string_create");
        p_xpc_release = (void (*)(xpc_object_t))dlsym(RTLD_DEFAULT, "xpc_release");
    });
}

// SecTask via dlsym — same approach as BQGroupID() in Gestalt's BQCore.m.
NSArray<NSString *> *sp_entitled_groups(void) {
    NSMutableArray *out = [NSMutableArray array];
    void *sec = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW);
    typedef CFTypeRef (*create_fn)(CFAllocatorRef);
    typedef CFTypeRef (*copy_ent_fn)(CFTypeRef, CFStringRef, CFErrorRef *);
    create_fn create = (create_fn)dlsym(RTLD_DEFAULT, "SecTaskCreateFromSelf");
    if (!create && sec) create = (create_fn)dlsym(sec, "SecTaskCreateFromSelf");
    copy_ent_fn copy = (copy_ent_fn)dlsym(RTLD_DEFAULT, "SecTaskCopyValueForEntitlement");
    if (!copy && sec) copy = (copy_ent_fn)dlsym(sec, "SecTaskCopyValueForEntitlement");
    if (!create || !copy) return out;

    CFTypeRef task = create(kCFAllocatorDefault);
    if (!task) return out;

    CFTypeRef val = copy(task, CFSTR("com.apple.security.application-groups"), NULL);
    if (val) {
        if (CFGetTypeID(val) == CFArrayGetTypeID()) {
            CFArrayRef arr = (CFArrayRef)val;
            for (CFIndex i = 0; i < CFArrayGetCount(arr); i++) {
                CFTypeRef x = CFArrayGetValueAtIndex(arr, i);
                if (x && CFGetTypeID(x) == CFStringGetTypeID()) {
                    [out addObject:[(__bridge NSString *)x copy]];
                }
            }
        } else if (CFGetTypeID(val) == CFStringGetTypeID()) {
            [out addObject:[(__bridge NSString *)val copy]];
        }
        CFRelease(val);
    }
    CFRelease(task);
    return out;
}

static BOOL sp_swap(NSString *path, NSString *target, NSString *bak) {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:bak error:nil];
    if ([fm fileExistsAtPath:path]) {
        struct stat st;
        if (lstat(path.fileSystemRepresentation, &st) == 0 && S_ISLNK(st.st_mode)) {
            unlink(path.fileSystemRepresentation);
        } else {
            NSError *e = nil;
            if (![fm moveItemAtPath:path toPath:bak error:&e]) return NO;
        }
    }
    unlink(path.fileSystemRepresentation);
    int r = symlink(target.fileSystemRepresentation, path.fileSystemRepresentation);
    if (r != 0) {
        if ([fm fileExistsAtPath:bak]) [fm moveItemAtPath:bak toPath:path error:nil];
        return NO;
    }
    return YES;
}

static void sp_restore(NSString *path, NSString *bak) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:bak]) return;
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) == 0) {
        if (S_ISLNK(st.st_mode)) unlink(path.fileSystemRepresentation);
        else [fm removeItemAtPath:path error:nil];
    }
    [fm moveItemAtPath:bak toPath:path error:nil];
}

int64_t sp_grant_target(NSString *target, NSString **outSymlinkPath) {
    load_mcm();
    if (!p_create || !p_get_one || !p_copy_token || !p_consume) return -2;

    NSArray<NSString *> *groups = sp_entitled_groups();
    if (!groups.count) return -1;

    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *gid in groups) {
        NSURL *u = [fm containerURLForSecurityApplicationGroupIdentifier:gid];
        NSString *groot = u.path;
        if (!groot.length) continue;

        NSString *lib = [groot stringByAppendingPathComponent:@"Library"];
        NSString *caches = [lib stringByAppendingPathComponent:@"Caches"];
        NSString *bak = [lib stringByAppendingPathComponent:@"Caches.sp_bak"];

        [fm createDirectoryAtPath:lib withIntermediateDirectories:YES attributes:nil error:nil];

        // Recover stale state from a previous session
        struct stat st;
        if (lstat(caches.fileSystemRepresentation, &st) == 0 && S_ISLNK(st.st_mode)) {
            unlink(caches.fileSystemRepresentation);
        }
        if ([fm fileExistsAtPath:bak]) {
            [fm moveItemAtPath:bak toPath:caches error:nil];
        }
        if (![fm fileExistsAtPath:caches]) {
            [fm createDirectoryAtPath:caches withIntermediateDirectories:YES attributes:nil error:nil];
        }

        if (!sp_swap(caches, target, bak)) {
            sp_restore(caches, bak);
            continue;
        }

        void *q = p_create();
        if (!q) {
            sp_restore(caches, bak);
            continue;
        }
        p_set_class(q, 7);
        xpc_object_t x = p_xpc_string_create ? p_xpc_string_create(gid.UTF8String) : NULL;
        if (p_set_group_ids) p_set_group_ids(q, x);
        p_set_part(q, 3);
        p_set_flags(q, 0x8100000000ULL);
        if (x && p_xpc_release) p_xpc_release(x);

        void *res = p_get_one(q);
        if (!res) {
            p_query_free(q);
            sp_restore(caches, bak);
            continue;
        }
        char *tok = p_copy_token(res);
        int64_t handle = (tok && p_consume) ? p_consume(tok) : -6;
        if (tok) free(tok);
        p_query_free(q);

        if (handle >= 0) {
            // KEEP the symlink in place — extension is scoped to this path.
            if (outSymlinkPath) *outSymlinkPath = caches;
            return handle;
        }

        sp_restore(caches, bak);
    }
    return -5;
}

void sp_release_grant(int64_t handle) {
    if (handle >= 0 && p_release) p_release(handle);
    load_mcm();
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *gid in sp_entitled_groups()) {
        NSURL *u = [fm containerURLForSecurityApplicationGroupIdentifier:gid];
        if (!u.path.length) continue;
        NSString *caches = [u.path stringByAppendingPathComponent:@"Library/Caches"];
        NSString *bak = [caches stringByAppendingString:@".sp_bak"];
        if ([fm fileExistsAtPath:bak]) sp_restore(caches, bak);
    }
}