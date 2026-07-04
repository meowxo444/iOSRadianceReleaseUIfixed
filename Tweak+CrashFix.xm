// Tweak+CrashFix.xm — app-wide nil-safe wrappers for MediaController.timeElapsed
// and LocalMediaController.timeElapsed.
//
// PROBLEM:
//   MediaController.timeElapsed (base class, imp=0x1007c7fc8) dereferences a Swift
//   class-existential at self+0x20 (the ObjC-named `delegate` ivar) with NO nil check:
//       ldp  x20, x21, [self + 0x20]    ; x20 = existential.object, x21 = witness-table
//       ldr  x23, [x21, #0x48]          ; ← CRASH if x21 == 0 (empty existential)
//       blr  x23                         ; call witness function
//   At track start, the existential is empty → EXC_BAD_ACCESS.
//
//   YLPPlaybackClock already guards against this by reading both words of the existential
//   BEFORE calling timeElapsed. But that only protects the karaoke clock — every OTHER
//   caller of timeElapsed in TIDAL (the native lyrics timer, the progress slider, the
//   elapsed-time label, remote-command handlers, etc.) still hits the crash.
//
//   LocalMediaController overrides timeElapsed (imp=0x100311568) with a different code
//   path that reads __boombox at +0x80 (the BoomBox/SonicPlayer audio engine) and
//   delegates the time query to it. This path doesn't hit the delegate-existential crash,
//   but it CAN crash if __boombox is nil (before the player is fully initialized) — the
//   swift_retain on a nil object is safe, but the subsequent call chain may deref it.
//
// SOLUTION:
//   Hook BOTH implementations:
//     1. MediaController.timeElapsed — read the delegate existential at +0x20; if either
//        word is null, return 0.0 instead of calling %orig (which would crash).
//     2. LocalMediaController.timeElapsed — read __boombox at +0x80; if it's nil or not a
//        valid heap object, return 0.0 instead of calling %orig.
//   Also hook isPlaying on both classes (same latent crash pattern — it derefs the same
//   existential at +0x20 with a different witness offset [+0x58 instead of +0x48]).
//
//   The hooks use the same crash-safe pattern as YLPSafe.h: runtime ivar name lookup
//   first, validated hardcoded offset fallback, malloc_size heap-object validation.

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <malloc/malloc.h>
#import "YLPSafe.h"
#import "YLPDiagnostics.h"

// ============================================================================
#pragma mark - Helpers: read Swift existentials safely
// ============================================================================

// Read the two words of a Swift class-existential at `offset` in `obj`.
// Returns YES if BOTH the object pointer and witness-table pointer are non-null
// (i.e. the existential is populated and safe to dereference).
static BOOL YLPExistentialIsValid(id obj, ptrdiff_t offset) {
    if (!obj) return NO;
    void *raw = (__bridge void *)obj;
    // Validate the offset is within the object's heap allocation.
    size_t allocSize = malloc_size(raw);
    if (allocSize > 0 && (size_t)(offset + 16) > allocSize) return NO;
    void *exObject  = *(void * const *)((uint8_t *)raw + offset);
    void *exWitness = *(void * const *)((uint8_t *)raw + offset + sizeof(void *));
    return exObject != NULL && exWitness != NULL;
}

// Read an object ivar at `offset` and validate it's a heap object.
static BOOL YLPIvarIsHeapObject(id obj, ptrdiff_t offset) {
    if (!obj) return NO;
    void *raw = (__bridge void *)obj;
    size_t allocSize = malloc_size(raw);
    if (allocSize > 0 && (size_t)(offset + 8) > allocSize) return NO;
    id v = (__bridge id)(*(void **)((uint8_t *)raw + offset));
    return YLPIsHeapObject(v);
}

// ============================================================================
#pragma mark - Hook: MediaController (base class — Cast/Sonos/TidalConnect)
// ============================================================================

%hook _TtC4WiMP15MediaController

// timeElapsed → returns Double (d16@0:8)
// The base implementation derefs the `delegate` existential at +0x20.
- (double)timeElapsed {
    // Resolve the delegate offset: runtime ivar name first, fallback 0x20.
    ptrdiff_t off = 0x20;
    Ivar iv = class_getInstanceVariable(object_getClass(self), "delegate");
    if (iv) off = ivar_getOffset(iv);

    // If the existential is empty (nil object or nil witness table), return 0.0
    // instead of calling %orig (which would crash with EXC_BAD_ACCESS).
    if (!YLPExistentialIsValid(self, off)) {
        NSLog(@"[YouLy+] MediaController.timeElapsed: nil delegate existential — returning 0.0 (crash prevented)");
        [[YLPDiagnostics shared] recordCrashPreventionWithClass:@"MediaController"
                                                       selector:@"timeElapsed"
                                                         reason:@"nil delegate existential"];
        return 0.0;
    }
    return %orig;
}

// isPlaying → returns Bool (B16@0:8)
// Same latent crash: derefs the same existential at +0x20 (witness offset +0x58).
- (BOOL)isPlaying {
    ptrdiff_t off = 0x20;
    Ivar iv = class_getInstanceVariable(object_getClass(self), "delegate");
    if (iv) off = ivar_getOffset(iv);
    if (!YLPExistentialIsValid(self, off)) {
        NSLog(@"[YouLy+] MediaController.isPlaying: nil delegate existential — returning NO (crash prevented)");
        [[YLPDiagnostics shared] recordCrashPreventionWithClass:@"MediaController"
                                                       selector:@"isPlaying"
                                                         reason:@"nil delegate existential"];
        return NO;
    }
    return %orig;
}

%end

// ============================================================================
#pragma mark - Hook: LocalMediaController (primary local-playback controller)
// ============================================================================

%hook _TtC4WiMP20LocalMediaController

// timeElapsed → returns Double (d16@0:8)
// LocalMediaController's override reads __boombox at +0x80 (the BoomBox/SonicPlayer
// audio engine) and delegates the time query to it. If __boombox is nil (before the
// player is fully initialized), the call chain can crash.
- (double)timeElapsed {
    // Resolve the __boombox offset: runtime ivar name first, fallback 0x80.
    ptrdiff_t off = 0x80;
    Ivar iv = class_getInstanceVariable(object_getClass(self), "__boombox");
    if (iv) off = ivar_getOffset(iv);

    // If __boombox is nil or not a valid heap object, return 0.0.
    if (!YLPIvarIsHeapObject(self, off)) {
        NSLog(@"[YouLy+] LocalMediaController.timeElapsed: nil __boombox — returning 0.0 (crash prevented)");
        [[YLPDiagnostics shared] recordCrashPreventionWithClass:@"LocalMediaController"
                                                       selector:@"timeElapsed"
                                                         reason:@"nil __boombox"];
        return 0.0;
    }
    return %orig;
}

// isPlaying → returns Bool (B16@0:8)
// LocalMediaController's override has a more complex code path (switch table on
// player state). If the underlying state object is nil, it can crash.
- (BOOL)isPlaying {
    // The isPlaying override reads the same __boombox field indirectly. Guard it.
    ptrdiff_t off = 0x80;
    Ivar iv = class_getInstanceVariable(object_getClass(self), "__boombox");
    if (iv) off = ivar_getOffset(iv);
    if (!YLPIvarIsHeapObject(self, off)) {
        NSLog(@"[YouLy+] LocalMediaController.isPlaying: nil __boombox — returning NO (crash prevented)");
        [[YLPDiagnostics shared] recordCrashPreventionWithClass:@"LocalMediaController"
                                                       selector:@"isPlaying"
                                                         reason:@"nil __boombox"];
        return NO;
    }
    return %orig;
}

%end
