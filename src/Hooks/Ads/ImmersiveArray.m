#import <dlfcn.h>
#import <objc/runtime.h>
#import "ImmersiveTimeline.h"

// Make our own structs to represent Swift's internal representation of the video cards
typedef struct {
    void* object;
    const void* witness;
} Card;

typedef struct {
    const void* metadata;
    uintptr_t refCounts;
    NSUInteger count;
    NSUInteger capacityAndFlags;
    Card cards[];
} CardBuffer;

void FilterImmersiveArray(id coordinator, const char* field, BOOL (*isAd)(id)) {
    Ivar ivar = class_getInstanceVariable([coordinator class], field);
    if (!ivar) return;

    CardBuffer** slot = (CardBuffer**)((uint8_t*)(__bridge void*)coordinator +
                                       ivar_getOffset(ivar));
    CardBuffer* source = *slot;
    if (!source || !source->count || source->count > (source->capacityAndFlags >> 1) ||
        source->count > (SIZE_MAX - sizeof(CardBuffer)) / sizeof(Card)) return;

    NSUInteger first = 0;
    while (first < source->count &&
           !isAd((__bridge id)source->cards[first].object)) {
        first++;
    }
    if (first == source->count) return;

    static CardBuffer* (*allocate)(const void*, size_t, size_t);
    static void* (*retainCard)(void*);
    static void (*releaseBuffer)(void*);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        allocate = dlsym(RTLD_DEFAULT, "swift_allocObject");
        retainCard = dlsym(RTLD_DEFAULT, "swift_unknownObjectRetain");
        releaseBuffer = dlsym(RTLD_DEFAULT, "swift_release");
    });
    if (!allocate || !retainCard || !releaseBuffer) return;

    CardBuffer* result = allocate(source->metadata,
                                  sizeof(CardBuffer) + source->count * sizeof(Card),
                                  _Alignof(CardBuffer) - 1);
    result->count = 0;
    result->capacityAndFlags = (source->count << 1) | (source->capacityAndFlags & 1);
    for (NSUInteger i = 0; i < source->count; i++) {
        Card card = source->cards[i];
        if (i == first || (i > first && isAd((__bridge id)card.object))) continue;
        retainCard(card.object);
        result->cards[result->count++] = card;
    }
    *slot = result;
    releaseBuffer(source);
}
